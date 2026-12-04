import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:apace_isp/core/models/platform_settings.dart';
import 'package:apace_isp/core/models/tenant.dart';

import 'phase6_test.dart';

Map<String, dynamic> _settings({Map<String, dynamic>? extra}) => {
  'name': 'My ISP',
  'logo_url': 'https://example.test/logo.png',
  'support_email': 'support@example.test',
  'support_phone': '+8801700000000',
  'currency': 'BDT',
  'trial_days': 14,
  'registration_enabled': false,
  'maintenance_mode': true,
  'privacy_url': 'https://example.test/privacy',
  'terms_url': 'https://example.test/terms',
  'subscription_grace_days': 7,
  ...?extra,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});

  group('platform settings service contract', () {
    test('owner uses exact existing settings read contract', () async {
      final h = Harness()
        ..role = 'super_admin'
        ..omitTenant = true
        ..platformSettings = _settings(
          extra: {'sms_api_token': 'must-not-leave-mapper'},
        );
      await h.login();
      final settings = await h.api.loadPlatformSettings();
      expect(settings?.name, 'My ISP');
      expect(settings?.trialDays, 14);
      expect(settings?.registrationEnabled, isFalse);
      expect(settings?.maintenanceMode, isTrue);
      expect(settings?.subscriptionGraceDays, 7);
      expect(settings.toString(), isNot(contains('must-not-leave-mapper')));
      expect(h.rpcParams['platform_read'], {
        'section': 'settings',
        'filters': <String, dynamic>{},
      });
      expect(h.rpcCount('platform_read'), 1);
      await h.client.dispose();
    });

    test('platform staff requires exact settings permission', () async {
      final denied = Harness()
        ..role = 'super_admin_employee'
        ..omitTenant = true
        ..permissions = ['settings.view'];
      await denied.login();
      await expectLater(
        denied.api.loadPlatformSettings(),
        throwsA(isA<PortalFailure>()),
      );
      expect(denied.rpcCount('platform_read'), 0);
      await denied.client.dispose();

      final allowed = Harness()
        ..role = 'super_admin_employee'
        ..omitTenant = true
        ..permissions = ['settings']
        ..platformSettings = _settings();
      await allowed.login();
      expect((await allowed.api.loadPlatformSettings())?.currency, 'BDT');
      expect(allowed.rpcCount('platform_read'), 1);
      await allowed.client.dispose();
    });

    test(
      'ISP staff, ISP owner, and customer are denied before settings read',
      () async {
        for (final role in ['isp_employee', 'isp_admin', 'customer']) {
          final h = Harness()
            ..role = role
            ..permissions = ['settings'];
          await h.login();
          await expectLater(
            h.api.loadPlatformSettings(),
            throwsA(isA<PortalFailure>()),
          );
          expect(h.rpcCount('platform_read'), 0);
          await h.client.dispose();
        }
      },
    );

    test('permission revocation is checked before settings data RPC', () async {
      final h = Harness()
        ..role = 'super_admin_employee'
        ..omitTenant = true
        ..permissions = ['settings'];
      await h.login();
      h.permissions = [];
      await expectLater(
        h.api.loadPlatformSettings(),
        throwsA(isA<PortalFailure>()),
      );
      expect(h.rpcCount('platform_read'), 0);
      await h.client.dispose();
    });

    test(
      'null row is unavailable and malformed allowlisted values fail closed',
      () async {
        final h = Harness()
          ..role = 'super_admin'
          ..omitTenant = true;
        await h.login();
        expect(await h.api.loadPlatformSettings(), isNull);
        h.platformSettings = _settings(
          extra: {'registration_enabled': 'false'},
        );
        await expectLater(
          h.api.loadPlatformSettings(),
          throwsA(isA<PortalFailure>()),
        );
        await h.client.dispose();
      },
    );
  });

  group('platform settings safe mapping', () {
    test(
      'omitted fields stay unavailable and unknown sensitive keys are ignored',
      () {
        final settings = PlatformSettingsSnapshot.fromJson({
          'currency': 'BDT',
          'service_role_key': 'private',
        });
        expect(settings.currency, 'BDT');
        expect(settings.name, isNull);
        expect(settings.trialDays, isNull);
        expect(settings.toString(), isNot(contains('private')));
      },
    );

    test('fractional integer and wrong field types fail closed', () {
      expect(
        () => PlatformSettingsSnapshot.fromJson({'trial_days': 1.5}),
        throwsFormatException,
      );
      expect(
        () => PlatformSettingsSnapshot.fromJson({'maintenance_mode': 'false'}),
        throwsFormatException,
      );
    });
  });
}
