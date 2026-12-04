// The two private dependencies keep their constructor names readable while
// staying immutable fields.
// ignore_for_file: prefer_initializing_formals
import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../models/user_context.dart';
import 'device_token_api.dart';
import 'push_messaging.dart';
import 'push_payload.dart';

enum PushStatus {
  /// Demo build or no session.
  inactive,

  /// This build has no Firebase configuration.
  unconfigured,

  /// The backend base URL is not configured.
  backendNotConfigured,

  /// Platform identities have no tenant staff row on the device contract.
  unsupportedRole,

  /// The signed-in tenant staff role lacks notifications.view.
  accessDenied,

  permissionDenied,
  notDetermined,
  registering,
  registered,
  failed,
}

/// Owns the push lifecycle for the authenticated session:
/// permission → token → authenticated registration → refresh → sign-out
/// cleanup. It never invents success: every failure maps to a [PushStatus].
class PushCoordinator extends ChangeNotifier {
  PushCoordinator({
    required PushMessaging messaging,
    DeviceTokenApi? deviceApi,
    this.maxAttempts = 3,
    this.retryDelay = const Duration(seconds: 1),
    PushDeduplicator? deduplicator,
  }) : _messaging = messaging,
       _deviceApi = deviceApi,
       _dedupe = deduplicator ?? PushDeduplicator();

  final PushMessaging _messaging;
  final DeviceTokenApi? _deviceApi;
  final int maxAttempts;
  final Duration retryDelay;
  final PushDeduplicator _dedupe;
  final PushPayloadParser _parser = const PushPayloadParser();
  final StreamController<PushMessage> _opened =
      StreamController<PushMessage>.broadcast();
  final StreamController<PushMessage> _foreground =
      StreamController<PushMessage>.broadcast();

  StreamSubscription<PushMessage>? _openedSub;
  StreamSubscription<PushMessage>? _foregroundSub;
  StreamSubscription<String>? _refreshSub;
  PushStatus _status = PushStatus.inactive;
  String? _registeredToken;
  String? _userId;
  bool _disposed = false;

  PushStatus get status => _status;
  bool get isRegistered => _registeredToken != null;
  Stream<PushMessage> get openedMessages => _opened.stream;
  Stream<PushMessage> get foregroundMessages => _foreground.stream;

  void _set(PushStatus next) {
    if (_disposed || _status == next) return;
    _status = next;
    notifyListeners();
  }

  Future<void> beginSession({
    required UserContext context,
    required bool demo,
    required Future<String?> Function() accessToken,
  }) async {
    if (_disposed) return;
    await _teardownSession();
    _userId = context.userId;
    if (demo) {
      _set(PushStatus.inactive);
      return;
    }
    if (_deviceApi == null) {
      _set(PushStatus.backendNotConfigured);
      return;
    }
    // Tenant customers and staff both have device ownership; platform
    // identities do not have a tenant staff row on this contract.
    if (context.role == AppRole.superAdmin ||
        context.role == AppRole.superAdminEmployee) {
      _set(PushStatus.unsupportedRole);
      return;
    }
    final permission = await _messaging.permissionStatus();
    if (permission == PushPermission.unsupported) {
      _set(PushStatus.unconfigured);
      return;
    }
    if (permission == PushPermission.denied) {
      _set(PushStatus.permissionDenied);
      return;
    }
    _listenLive(accessToken);
    if (permission == PushPermission.notDetermined) {
      _set(PushStatus.notDetermined);
      return;
    }
    await _register(accessToken);
  }

  /// Explicit user action from Settings/Profile: explains and prompts for the
  /// Android 13+ notification permission, then registers if granted.
  Future<void> enable({required Future<String?> Function() accessToken}) async {
    if (_userId == null || _deviceApi == null) return;
    final result = await _messaging.requestPermission();
    if (result == PushPermission.authorized) {
      await _register(accessToken);
      return;
    }
    _set(
      result == PushPermission.denied
          ? PushStatus.permissionDenied
          : PushStatus.notDetermined,
    );
  }

  void _listenLive(Future<String?> Function() accessToken) {
    _refreshSub ??= _messaging.tokenRefreshes.listen((_) {
      // A rotated token is the same device; re-register, never duplicate
      // locally because the backend upserts on token.
      _register(accessToken);
    });
    _openedSub ??= _messaging.openedMessages.listen((message) {
      if (message.isEmpty) return;
      if (_dedupe.first('open:${message.id}')) _opened.add(message);
    });
    _foregroundSub ??= _messaging.foregroundMessages.listen((message) {
      if (message.isEmpty) return;
      if (!_dedupe.first('show:${message.id}')) return;
      _foreground.add(message);
    });
  }

  Future<void> _register(Future<String?> Function() accessToken) async {
    final api = _deviceApi;
    if (api == null) return;
    _set(PushStatus.registering);
    final token = await _messaging.token();
    if (token == null || token.isEmpty) {
      _set(PushStatus.failed);
      return;
    }
    var attempt = 0;
    while (attempt < maxAttempts) {
      attempt++;
      final result = await api.register(token);
      if (result == DeviceTokenResult.registered) {
        _registeredToken = token;
        _set(PushStatus.registered);
        return;
      }
      if (result == DeviceTokenResult.retryable && attempt < maxAttempts) {
        await Future<void>.delayed(retryDelay * attempt);
        continue;
      }
      _set(switch (result) {
        DeviceTokenResult.forbidden => PushStatus.accessDenied,
        DeviceTokenResult.unauthorized => PushStatus.permissionDenied,
        _ => PushStatus.failed,
      });
      return;
    }
    _set(PushStatus.failed);
  }

  /// Removes the device token while the session is still authentic; the caller
  /// must await this BEFORE clearing credentials.
  Future<void> endSession() async {
    final token = _registeredToken;
    final api = _deviceApi;
    _registeredToken = null;
    _userId = null;
    await _teardownSession();
    if (token != null && api != null) {
      // One bounded attempt on sign-out; a failure is not surfaced to the
      // user and the token is re-registered or invalidated server-side later.
      await api.remove(token);
    }
    await _messaging.deleteToken();
    _set(PushStatus.inactive);
  }

  Future<void> _teardownSession() async {
    await _refreshSub?.cancel();
    await _openedSub?.cancel();
    await _foregroundSub?.cancel();
    _refreshSub = null;
    _openedSub = null;
    _foregroundSub = null;
  }

  /// Called by the app for foreground messages: parses raw maps so the UI can
  /// show a banner without importing Firebase types.
  PushMessage messageFrom({
    String? messageId,
    Map<String, dynamic>? notification,
    Map<String, dynamic>? data,
  }) => _parser.parse(
    messageId: messageId,
    notification: notification,
    data: data,
  );

  @override
  void dispose() {
    _disposed = true;
    unawaited(_teardownSession());
    unawaited(_opened.close());
    unawaited(_foreground.close());
    super.dispose();
  }
}
