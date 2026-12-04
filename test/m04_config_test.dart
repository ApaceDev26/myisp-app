import 'dart:convert';

import 'package:apace_isp/core/config/app_config.dart';
import 'package:flutter_test/flutter_test.dart';

String _jwt(Map<String, dynamic> payload) {
  final body = base64Url
      .encode(utf8.encode(jsonEncode(payload)))
      .replaceAll('=', '');
  return 'eyJhbGciOiJIUzI1NiJ9.$body.signature';
}

void main() {
  test('production config accepts https endpoints and classifies them', () {
    final config = AppConfig.parse(
      environment: 'production',
      supabaseUrl: 'https://db.example.test',
      publishableKey: 'sb_publishable_abc123',
      apiBaseUrl: 'https://api.example.test/base',
      deepLinkScheme: 'myisp',
    );
    expect(config.environment, AppEnvironment.production);
    expect(config.isProduction, isTrue);
    expect(config.apiBaseUrl.toString(), 'https://api.example.test/base');
    expect(config.authBase.path, '/auth/v1');
    expect(config.storageBase.path, '/storage/v1');
    expect(config.hasBackend, isTrue);
  });

  test('missing or malformed required values fail closed', () {
    expect(
      () => AppConfig.parse(
        environment: 'production',
        supabaseUrl: '',
        publishableKey: 'sb_publishable_x',
      ),
      throwsA(isA<AppConfigError>()),
    );
    expect(
      () => AppConfig.parse(
        environment: 'production',
        supabaseUrl: 'http://db.example.test',
        publishableKey: 'sb_publishable_x',
      ),
      throwsA(isA<AppConfigError>()),
    );
    expect(
      () => AppConfig.parse(
        environment: 'production',
        supabaseUrl: 'https://db.example.test',
        publishableKey: 'not-a-key',
      ),
      throwsA(isA<AppConfigError>()),
    );
    expect(
      () => AppConfig.parse(
        environment: 'production',
        supabaseUrl: 'https://user:pass@db.example.test',
        publishableKey: 'sb_publishable_x',
      ),
      throwsA(isA<AppConfigError>()),
    );
    expect(
      () => AppConfig.parse(
        environment: 'production',
        supabaseUrl: 'https://db.example.test?x=1',
        publishableKey: 'sb_publishable_x',
      ),
      throwsA(isA<AppConfigError>()),
    );
  });

  test('service-role and secret keys are refused', () {
    expect(
      () => AppConfig.parse(
        environment: 'production',
        supabaseUrl: 'https://db.example.test',
        publishableKey: _jwt({'role': 'service_role'}),
      ),
      throwsA(isA<AppConfigError>()),
    );
    expect(
      () => AppConfig.parse(
        environment: 'production',
        supabaseUrl: 'https://db.example.test',
        publishableKey: 'sb_secret_123',
      ),
      throwsA(isA<AppConfigError>()),
    );
    final legacyAnon = AppConfig.parse(
      environment: 'production',
      supabaseUrl: 'https://db.example.test',
      publishableKey: _jwt({'role': 'anon'}),
    );
    expect(legacyAnon.publishableKey, startsWith('eyJ'));
  });

  test('local builds only accept loopback endpoints', () {
    final local = AppConfig.parse(
      environment: 'local',
      supabaseUrl: 'http://127.0.0.1:54321',
      publishableKey: 'sb_publishable_local',
      apiBaseUrl: 'http://localhost:8787',
    );
    expect(local.environment, AppEnvironment.local);
    expect(
      () => AppConfig.parse(
        environment: 'local',
        supabaseUrl: 'https://db.example.test',
        publishableKey: 'sb_publishable_local',
      ),
      throwsA(isA<AppConfigError>()),
    );
    expect(
      () => AppConfig.parse(
        environment: 'local',
        supabaseUrl: 'http://127.0.0.1:54321',
        publishableKey: 'sb_publishable_local',
        allowProductionEndpoints: true,
      ),
      returnsNormally,
    );
  });

  test('unknown environment and invalid scheme are rejected', () {
    expect(
      () => AppConfig.parse(
        environment: 'qa',
        supabaseUrl: 'https://db.example.test',
        publishableKey: 'sb_publishable_x',
      ),
      throwsA(isA<AppConfigError>()),
    );
    expect(
      () => AppConfig.parse(
        environment: 'production',
        supabaseUrl: 'https://db.example.test',
        publishableKey: 'sb_publishable_x',
        deepLinkScheme: 'http',
      ),
      throwsA(isA<AppConfigError>()),
    );
  });
}
