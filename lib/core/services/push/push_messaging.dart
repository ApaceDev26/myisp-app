import 'push_payload.dart';

enum PushPermission { authorized, denied, notDetermined, unsupported }

/// Minimal push boundary. Firebase is one adapter; tests use a fake and the
/// app keeps working when Firebase configuration is absent.
abstract interface class PushMessaging {
  /// Whether the OS currently allows notifications. Never prompts.
  Future<PushPermission> permissionStatus();

  /// Shows the OS permission prompt (Android 13+ POST_NOTIFICATIONS).
  Future<PushPermission> requestPermission();

  Future<String?> token();

  Stream<String> get tokenRefreshes;

  Stream<PushMessage> get foregroundMessages;

  /// Messages that opened or can open the app (cold start plus taps).
  Stream<PushMessage> get openedMessages;

  /// Removes the FCM token from this device. Used on explicit sign-out.
  Future<void> deleteToken();
}

/// Fail-closed default: no permission, no token, no streams.
class UnavailablePushMessaging implements PushMessaging {
  const UnavailablePushMessaging();

  @override
  Future<PushPermission> permissionStatus() async => PushPermission.unsupported;

  @override
  Future<PushPermission> requestPermission() async =>
      PushPermission.unsupported;

  @override
  Future<String?> token() async => null;

  @override
  Stream<String> get tokenRefreshes => const Stream.empty();

  @override
  Stream<PushMessage> get foregroundMessages => const Stream.empty();

  @override
  Stream<PushMessage> get openedMessages => const Stream.empty();

  @override
  Future<void> deleteToken() async {}
}
