import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/services.dart';

import 'push_messaging.dart';
import 'push_payload.dart';

/// Background isolate entry point. The OS renders the notification; the app
/// only ensures Firebase is initialised and deliberately logs nothing.
@pragma('vm:entry-point')
Future<void> firebaseBackgroundMessageHandler(RemoteMessage message) async {
  try {
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp();
    }
  } catch (_) {
    // Never surface background failures through logs: payloads may contain
    // customer identifiers.
  }
}

/// Firebase adapter. [initialize] returns false when this build has no
/// Firebase options; that is a provisioning gap, not a crash.
class FirebasePushMessaging implements PushMessaging {
  FirebasePushMessaging({this.options, this.backgroundHandler});

  final FirebaseOptions? options;
  final Future<void> Function(RemoteMessage)? backgroundHandler;
  final PushPayloadParser _parser = const PushPayloadParser();
  final StreamController<PushMessage> _foreground =
      StreamController<PushMessage>.broadcast();
  final StreamController<PushMessage> _opened =
      StreamController<PushMessage>.broadcast();
  StreamSubscription<RemoteMessage>? _foregroundSub;
  StreamSubscription<RemoteMessage>? _openedSub;
  Future<bool>? _initializing;
  bool _ready = false;

  bool get isReady => _ready;

  Future<bool> initialize() async {
    if (_ready) return true;
    return _initializing ??= _start();
  }

  Future<bool> _start() async {
    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp(options: options);
      }
      final messaging = FirebaseMessaging.instance;
      if (backgroundHandler != null) {
        FirebaseMessaging.onBackgroundMessage(backgroundHandler!);
      }
      _foregroundSub = FirebaseMessaging.onMessage.listen(
        (message) => _foreground.add(_map(message)),
        onError: (_) {},
      );
      _openedSub = FirebaseMessaging.onMessageOpenedApp.listen(
        (message) => _opened.add(_map(message)),
        onError: (_) {},
      );
      final initial = await messaging.getInitialMessage();
      if (initial != null) _opened.add(_map(initial));
      _ready = true;
      return true;
    } on FirebaseException {
      return false;
    } on PlatformException {
      return false;
    } catch (_) {
      return false;
    }
  }

  PushMessage _map(RemoteMessage message) => _parser.parse(
    messageId: message.messageId,
    notification: message.notification == null
        ? null
        : {
            'title': message.notification!.title,
            'body': message.notification!.body,
          },
    data: Map<String, dynamic>.from(message.data),
  );

  @override
  Future<PushPermission> permissionStatus() async {
    if (!_ready) return PushPermission.unsupported;
    try {
      final settings = await FirebaseMessaging.instance
          .getNotificationSettings();
      return switch (settings.authorizationStatus) {
        AuthorizationStatus.authorized ||
        AuthorizationStatus.provisional => PushPermission.authorized,
        AuthorizationStatus.denied ||
        AuthorizationStatus.deniedPermanently => PushPermission.denied,
        AuthorizationStatus.notDetermined => PushPermission.notDetermined,
      };
    } catch (_) {
      return PushPermission.unsupported;
    }
  }

  @override
  Future<PushPermission> requestPermission() async {
    if (!_ready) return PushPermission.unsupported;
    try {
      final settings = await FirebaseMessaging.instance.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );
      return switch (settings.authorizationStatus) {
        AuthorizationStatus.authorized ||
        AuthorizationStatus.provisional => PushPermission.authorized,
        AuthorizationStatus.denied ||
        AuthorizationStatus.deniedPermanently => PushPermission.denied,
        AuthorizationStatus.notDetermined => PushPermission.notDetermined,
      };
    } catch (_) {
      return PushPermission.unsupported;
    }
  }

  @override
  Future<String?> token() async {
    if (!_ready) return null;
    try {
      // The backend `FcmDispatcher` targets FCM registration tokens
      // (`messages:send` + token), so the FID-only `register()` API is not a
      // drop-in replacement for this contract.
      // ignore: deprecated_member_use
      return await FirebaseMessaging.instance.getToken();
    } catch (_) {
      return null;
    }
  }

  @override
  Stream<String> get tokenRefreshes => _ready
      // ignore: deprecated_member_use
      ? FirebaseMessaging.instance.onTokenRefresh
      : const Stream.empty();

  @override
  Stream<PushMessage> get foregroundMessages => _foreground.stream;

  @override
  Stream<PushMessage> get openedMessages => _opened.stream;

  @override
  Future<void> deleteToken() async {
    if (!_ready) return;
    try {
      // ignore: deprecated_member_use
      await FirebaseMessaging.instance.deleteToken();
    } catch (_) {
      // A failed local delete must not block sign-out; the next session
      // re-registers or removes the token server-side.
    }
  }

  Future<void> dispose() async {
    await _foregroundSub?.cancel();
    await _openedSub?.cancel();
    await _foreground.close();
    await _opened.close();
  }
}
