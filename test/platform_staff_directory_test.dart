import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:apace_isp/core/models/platform_staff_directory.dart';
import 'package:apace_isp/core/models/tenant.dart';
import 'package:apace_isp/core/models/user_context.dart';
import 'package:apace_isp/features/staff/platform_staff_screen.dart';

import 'phase6_test.dart';

const _staffId = '00000000-0000-4000-8000-000000000777';

Map<String, dynamic> _staffRow({Map<String, dynamic>? extra}) => {
  'id': _staffId,
  'email': 'staff@example.test',
  'name': 'Example Staff',
  'active': true,
  'permissions': ['tenants', 'reports', 'plans'],
  ...?extra,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});

  group('platform staff directory service', () {
    test('owner reads mapped allow-listed directory data', () async {
      final h = Harness()
        ..role = 'super_admin'
        ..omitTenant = true
        ..platformStaffRows = [
          _staffRow(extra: {'password_hash': 'never-return-this'}),
        ];
      await h.login();
      final rows = await h.api.loadPlatformStaffDirectory();
      expect(rows.single.name, 'Example Staff');
      expect(rows.single.email, 'staff@example.test');
      expect(rows.single.active, isTrue);
      expect(rows.single.permissions, ['plans', 'reports', 'tenants']);
      expect(h.rpcCount('platform_staff_list'), 1);
      expect(h.rpcParams.containsKey('platform_staff_list'), isFalse);
      expect(rows.single.toString(), isNot(contains('never-return-this')));
      await h.client.dispose();
    });

    test(
      'platform staff is denied even with unrelated platform grants',
      () async {
        final h = Harness()
          ..role = 'super_admin_employee'
          ..omitTenant = true
          ..permissions = ['tenants', 'plans', 'subscriptions', 'reports'];
        await h.login();
        await expectLater(
          h.api.loadPlatformStaffDirectory(),
          throwsA(isA<PortalFailure>()),
        );
        expect(h.rpcCount('platform_staff_list'), 0);
        await h.client.dispose();
      },
    );

    test('ISP staff is rejected before platform staff RPC', () async {
      final h = Harness()
        ..role = 'isp_employee'
        ..permissions = ['staff.view'];
      await h.login();
      await expectLater(
        h.api.loadPlatformStaffDirectory(),
        throwsA(isA<PortalFailure>()),
      );
      expect(h.rpcCount('platform_staff_list'), 0);
      await h.client.dispose();
    });

    test(
      'tenant owner, customer and unresolved roles cannot read directory',
      () async {
        for (final role in ['isp_admin', 'customer']) {
          final h = Harness()..role = role;
          await h.login();
          await expectLater(
            h.api.loadPlatformStaffDirectory(),
            throwsA(isA<PortalFailure>()),
          );
          expect(h.rpcCount('platform_staff_list'), 0);
          await h.client.dispose();
        }
      },
    );

    test(
      'empty list is supported and malformed identity fails closed',
      () async {
        final h = Harness()
          ..role = 'super_admin'
          ..omitTenant = true;
        await h.login();
        expect(await h.api.loadPlatformStaffDirectory(), isEmpty);
        h.platformStaffRows = [
          _staffRow(extra: {'email': null}),
        ];
        await expectLater(
          h.api.loadPlatformStaffDirectory(),
          throwsA(isA<PortalFailure>()),
        );
        await h.client.dispose();
      },
    );
  });

  group('platform staff directory access and mapping', () {
    test(
      'only resolved owner is admitted; no staff permission is invented',
      () {
        final owner = UserContext.resolve(
          rawRole: 'super_admin',
          userId: 'owner',
        );
        final staff = UserContext.resolve(
          rawRole: 'super_admin_employee',
          userId: 'staff',
          rawPermissions: ['staff.view'],
        );
        expect(canReadPlatformStaff(owner), isTrue);
        expect(canReadPlatformStaff(staff), isFalse);
        expect(canReadPlatformStaff(null), isFalse);
      },
    );

    test('missing status or malformed permission field fails closed', () {
      expect(
        () => PlatformStaffSummary.fromJson({..._staffRow()..remove('active')}),
        throwsFormatException,
      );
      expect(
        () => PlatformStaffSummary.fromJson(
          _staffRow(extra: {'permissions': 'tenants'}),
        ),
        throwsFormatException,
      );
    });
  });
}
