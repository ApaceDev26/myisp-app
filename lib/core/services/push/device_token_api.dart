import 'dart:convert';

import 'package:http/http.dart' as http;

/// Outcome of one device-token call. Only [retryable] failures are retried;
/// authorization and validation failures are terminal for the session.
enum DeviceTokenResult {
  registered,
  removed,
  unauthorized,
  forbidden,
  rejected,
  unavailable,
  retryable;

  bool get ok =>
      this == DeviceTokenResult.registered || this == DeviceTokenResult.removed;
}

/// Typed client for `POST/DELETE /v1/devices` (`backend/src/api.ts`).
/// The backend routes customer and authorized tenant-staff tokens to separate
/// ownership tables; DELETE sends only the token, matching its strict schema.
///
/// The server derives tenant, customer and actor from the bearer token; the
/// client never sends them. Only the FCM token and platform are transmitted.
class DeviceTokenApi {
  DeviceTokenApi({
    required this.baseUrl,
    required this.accessToken,
    http.Client? client,
    this.timeout = const Duration(seconds: 10),
  }) : _client = client ?? http.Client();

  final Uri baseUrl;
  final Future<String?> Function() accessToken;
  final http.Client _client;
  final Duration timeout;

  Uri get _endpoint {
    final path = baseUrl.path.endsWith('/')
        ? baseUrl.path.substring(0, baseUrl.path.length - 1)
        : baseUrl.path;
    return baseUrl.replace(path: '$path/v1/devices');
  }

  Future<DeviceTokenResult> register(String token) => _send(
    method: 'POST',
    token: token,
    success: DeviceTokenResult.registered,
  );

  Future<DeviceTokenResult> remove(String token) =>
      _send(method: 'DELETE', token: token, success: DeviceTokenResult.removed);

  Future<DeviceTokenResult> _send({
    required String method,
    required String token,
    required DeviceTokenResult success,
  }) async {
    if (token.trim().isEmpty) return DeviceTokenResult.rejected;
    try {
      final bearer = await accessToken();
      if (bearer == null || bearer.isEmpty) {
        return DeviceTokenResult.unauthorized;
      }
      final request = http.Request(method, _endpoint)
        ..headers.addAll({
          'authorization': 'Bearer $bearer',
          'content-type': 'application/json',
          'accept': 'application/json',
        })
        ..body = jsonEncode(
          method == 'DELETE'
              ? {'token': token}
              : {'token': token, 'platform': 'android'},
        );
      final response = await http.Response.fromStream(
        await _client.send(request).timeout(timeout),
      );
      if (response.statusCode >= 200 && response.statusCode < 300) {
        return success;
      }
      if (response.statusCode == 401) return DeviceTokenResult.unauthorized;
      if (response.statusCode == 403) return DeviceTokenResult.forbidden;
      if (response.statusCode == 400 || response.statusCode == 422) {
        return DeviceTokenResult.rejected;
      }
      if (response.statusCode == 429 || response.statusCode >= 500) {
        return DeviceTokenResult.retryable;
      }
      return DeviceTokenResult.rejected;
    } catch (_) {
      // Timeouts, DNS and socket failures are temporary; retry bounded.
      return DeviceTokenResult.retryable;
    }
  }

  void close() => _client.close();
}
