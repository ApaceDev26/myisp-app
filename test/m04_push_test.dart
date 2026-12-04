import 'dart:async';
import 'dart:convert';

import 'package:apace_isp/core/models/user_context.dart';
import 'package:apace_isp/core/services/push/device_token_api.dart';
import 'package:apace_isp/core/services/push/push_coordinator.dart';
import 'package:apace_isp/core/services/push/push_messaging.dart';
import 'package:apace_isp/core/services/push/push_payload.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class FakeMessaging implements PushMessaging {
  FakeMessaging({
    this.permission = PushPermission.authorized,
    this.deviceToken = 'token-abcdefghijklmnopqrstuvwxyz',
  });

  PushPermission permission;
  String? deviceToken;
  int permissionRequests = 0;
  int deleted = 0;
  final refreshes = StreamController<String>.broadcast();
  final foreground = StreamController<PushMessage>.broadcast();
  final opened = StreamController<PushMessage>.broadcast();

  @override
  Future<PushPermission> permissionStatus() async => permission;

  @override
  Future<PushPermission> requestPermission() async {
    permissionRequests++;
    return permission;
  }

  @override
  Future<String?> token() async => deviceToken;

  @override
  Stream<String> get tokenRefreshes => refreshes.stream;

  @override
  Stream<PushMessage> get foregroundMessages => foreground.stream;

  @override
  Stream<PushMessage> get openedMessages => opened.stream;

  @override
  Future<void> deleteToken() async => deleted++;
}

class RecordingApi {
  RecordingApi(this.responses);
  final List<int> responses;
  final List<String> methods = [];
  final List<String> bodies = [];
  final List<String> auth = [];

  late final DeviceTokenApi api = DeviceTokenApi(
    baseUrl: Uri.parse('https://api.example.test'),
    accessToken: () async => 'access-token',
    client: MockClient((request) async {
      methods.add(request.method);
      bodies.add(request.body);
      auth.add(request.headers['authorization'] ?? '');
      final status = responses.isEmpty ? 200 : responses.removeAt(0);
      return http.Response('{}', status);
    }),
  );
}

UserContext customer() => UserContext.resolve(
  rawRole: 'customer',
  userId: 'user-1',
  tenantId: 'tenant-1',
  customerId: 'customer-1',
);

UserContext staff() => UserContext.resolve(
  rawRole: 'isp_admin',
  userId: 'user-1',
  tenantId: 't',
  rawPermissions: const ['notifications.view'],
);

UserContext platform() =>
    UserContext.resolve(rawRole: 'super_admin_employee', userId: 'platform-1');

void main() {
  test('payload parsing sanitises, routes and identifies duplicates', () {
    const parser = PushPayloadParser();
    final message = parser.parse(
      messageId: 'm1',
      notification: {'title': 'Bill  due\u0000 now', 'body': 'x' * 700},
      data: {'event_id': 'evt-1', 'route': 'billing', 'entity_id': 'inv-1'},
    );
    expect(message.id, 'evt-1');
    expect(message.title, 'Bill due now');
    expect(message.body.length, 500);
    expect(message.destination, 'billing');
    expect(message.entityId, 'inv-1');

    final unknown = parser.parse(
      messageId: 'm2',
      data: {'route': 'https://evil.example'},
    );
    expect(unknown.destination, 'notifications');
    expect(unknown.isEmpty, isTrue);
    expect(parser.parse(messageId: 'm3').id, isNotEmpty);
  });

  test('deduplicator is bounded and first-wins', () {
    final dedupe = PushDeduplicator(capacity: 3);
    expect(dedupe.first('a'), isTrue);
    expect(dedupe.first('a'), isFalse);
    expect(dedupe.first('b'), isTrue);
    expect(dedupe.first('c'), isTrue);
    expect(dedupe.first('d'), isTrue);
    expect(dedupe.first('a'), isTrue, reason: 'oldest evicted');
  });

  test(
    'registers an authorized customer token with the backend contract',
    () async {
      final messaging = FakeMessaging();
      final recording = RecordingApi([200]);
      final coordinator = PushCoordinator(
        messaging: messaging,
        deviceApi: recording.api,
      );
      await coordinator.beginSession(
        context: customer(),
        demo: false,
        accessToken: () async => 'access-token',
      );
      expect(coordinator.status, PushStatus.registered);
      expect(recording.methods, ['POST']);
      expect(recording.auth.single, 'Bearer access-token');
      expect(jsonDecode(recording.bodies.single), {
        'token': messaging.deviceToken,
        'platform': 'android',
      });
      await coordinator.endSession();
      expect(recording.methods, ['POST', 'DELETE']);
      expect(jsonDecode(recording.bodies.last), {
        'token': messaging.deviceToken,
      });
      expect(messaging.deleted, 1);
      expect(coordinator.status, PushStatus.inactive);
    },
  );

  test('permission is requested only by explicit user action', () async {
    final messaging = FakeMessaging(permission: PushPermission.notDetermined);
    final recording = RecordingApi([200]);
    final coordinator = PushCoordinator(
      messaging: messaging,
      deviceApi: recording.api,
    );
    await coordinator.beginSession(
      context: customer(),
      demo: false,
      accessToken: () async => 'access-token',
    );
    expect(coordinator.status, PushStatus.notDetermined);
    expect(recording.methods, isEmpty);
    expect(messaging.permissionRequests, 0);

    messaging.permission = PushPermission.authorized;
    await coordinator.enable(accessToken: () async => 'access-token');
    expect(messaging.permissionRequests, 1);
    expect(recording.methods, ['POST']);
    expect(coordinator.status, PushStatus.registered);
  });

  test('denied permission and platform identities never register', () async {
    final denied = FakeMessaging(permission: PushPermission.denied);
    final deniedApi = RecordingApi([200]);
    final deniedCoordinator = PushCoordinator(
      messaging: denied,
      deviceApi: deniedApi.api,
    );
    await deniedCoordinator.beginSession(
      context: customer(),
      demo: false,
      accessToken: () async => 'access-token',
    );
    expect(deniedCoordinator.status, PushStatus.permissionDenied);
    expect(deniedApi.methods, isEmpty);

    final platformApi = RecordingApi([200]);
    final platformCoordinator = PushCoordinator(
      messaging: FakeMessaging(),
      deviceApi: platformApi.api,
    );
    await platformCoordinator.beginSession(
      context: platform(),
      demo: false,
      accessToken: () async => 'access-token',
    );
    expect(platformCoordinator.status, PushStatus.unsupportedRole);
    expect(platformApi.methods, isEmpty);
  });

  test(
    'authorized tenant staff registers and forbidden roles fail closed',
    () async {
      final staffApi = RecordingApi([200]);
      final staffCoordinator = PushCoordinator(
        messaging: FakeMessaging(),
        deviceApi: staffApi.api,
      );
      await staffCoordinator.beginSession(
        context: staff(),
        demo: false,
        accessToken: () async => 'access-token',
      );
      expect(staffCoordinator.status, PushStatus.registered);
      expect(staffApi.methods, ['POST']);

      final deniedApi = RecordingApi([403]);
      final deniedCoordinator = PushCoordinator(
        messaging: FakeMessaging(),
        deviceApi: deniedApi.api,
      );
      await deniedCoordinator.beginSession(
        context: staff(),
        demo: false,
        accessToken: () async => 'access-token',
      );
      expect(deniedCoordinator.status, PushStatus.accessDenied);
    },
  );

  test(
    'missing backend configuration is explicit, not a fake success',
    () async {
      final coordinator = PushCoordinator(messaging: FakeMessaging());
      await coordinator.beginSession(
        context: customer(),
        demo: false,
        accessToken: () async => 'access-token',
      );
      expect(coordinator.status, PushStatus.backendNotConfigured);
    },
  );

  test('temporary failures retry, then register', () async {
    final recording = RecordingApi([503, 500, 200]);
    final coordinator = PushCoordinator(
      messaging: FakeMessaging(),
      deviceApi: recording.api,
      retryDelay: Duration.zero,
    );
    await coordinator.beginSession(
      context: customer(),
      demo: false,
      accessToken: () async => 'access-token',
    );
    expect(recording.methods, ['POST', 'POST', 'POST']);
    expect(coordinator.status, PushStatus.registered);
  });

  test('token refresh re-registers the same device', () async {
    final messaging = FakeMessaging();
    final recording = RecordingApi([200, 200]);
    final coordinator = PushCoordinator(
      messaging: messaging,
      deviceApi: recording.api,
    );
    await coordinator.beginSession(
      context: customer(),
      demo: false,
      accessToken: () async => 'access-token',
    );
    messaging.refreshes.add('refreshed');
    await Future<void>.delayed(Duration.zero);
    await Future<void>.delayed(Duration.zero);
    expect(recording.methods.where((m) => m == 'POST').length, 2);
  });

  test('duplicate foreground deliveries are shown once', () async {
    final messaging = FakeMessaging();
    final coordinator = PushCoordinator(
      messaging: messaging,
      deviceApi: RecordingApi([200]).api,
    );
    final received = <PushMessage>[];
    final sub = coordinator.foregroundMessages.listen(received.add);
    await coordinator.beginSession(
      context: customer(),
      demo: false,
      accessToken: () async => 'access-token',
    );
    const message = PushMessage(
      id: 'evt-9',
      title: 'Bill',
      body: 'Due',
      destination: 'notifications',
    );
    messaging.foreground.add(message);
    messaging.foreground.add(message);
    await Future<void>.delayed(Duration.zero);
    expect(received, hasLength(1));
    await sub.cancel();
  });
}
