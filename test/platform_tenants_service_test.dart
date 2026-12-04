import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:apace_isp/core/models/tenant.dart';
import 'package:apace_isp/core/models/platform_tenants.dart';

import 'phase6_test.dart';

const tenantFixtureId = '00000000-0000-4000-8000-000000000201';

Map<String, dynamic> tenantRow({String id = tenantFixtureId}) => {
  'id': id,
  'name': 'North ISP',
  'slug': 'north-isp',
  'email': 'hello@north.example',
  'phone': '+8801700000000',
  'status': 'active',
  'created_at': '2026-01-02T00:00:00Z',
  'trial_ends_at': null,
  'subscription_ends_at': '2027-01-02T00:00:00Z',
  'plan': 'Growth',
  'subscription_status': 'active',
};

Map<String, dynamic> tenantDetailRow() => {
  'id': tenantFixtureId,
  'name': 'North ISP',
  'business_name': 'North Broadband Ltd',
  'slug': 'north-isp',
  'email': 'hello@north.example',
  'phone': '+8801700000000',
  'address': '12 Example Road',
  'city': 'Dhaka',
  'country': 'Bangladesh',
  'status': 'active',
  'created_at': '2026-01-02T00:00:00Z',
  'updated_at': '2026-02-02T00:00:00Z',
  'trial_ends_at': null,
  'subscription_starts_at': '2026-01-02T00:00:00Z',
  'subscription_ends_at': '2027-01-02T00:00:00Z',
  'plan': {
    'name': 'Growth',
    'description': 'Growth plan',
    'status': 'active',
    'monthly_price': 1200.50,
    'yearly_price': 12000,
  },
  // These must be ignored by the typed allow-list mapper.
  'password': 'must-not-render',
  'provider_secret': 'must-not-render',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});
  group('platform tenant service contract', () {
    test('platform owner reads server-filtered tenant page', () async {
      final h = Harness()
        ..role = 'super_admin'
        ..omitTenant = true
        ..platformTenantRows = [tenantRow()];
      await h.login();

      final page = await h.api.loadPlatformTenants(
        const PlatformTenantQuery(search: ' north ', status: 'active', page: 2),
      );

      expect(page.total, 1);
      expect(page.page, 2);
      expect(page.rows.single.slug, 'north-isp');
      expect(page.rows.single.subscriptionStatus, 'active');
      expect(h.rpcParams['platform_read'], {
        'section': 'tenants',
        'filters': {
          'q': 'north',
          'status': 'active',
          'sort': 'newest',
          'page': '2',
        },
      });
      expect(h.rpcCount('platform_access_context'), greaterThanOrEqualTo(2));
      await h.client.dispose();
    });

    test('platform staff needs exact backend tenants permission', () async {
      final denied = Harness()
        ..role = 'super_admin_employee'
        ..omitTenant = true
        ..permissions = ['tenants.view'];
      await denied.login();
      await expectLater(
        denied.api.loadPlatformTenants(const PlatformTenantQuery()),
        throwsA(isA<PortalFailure>()),
      );
      expect(denied.rpcCount('platform_read'), 0);
      await denied.client.dispose();

      final allowed = Harness()
        ..role = 'super_admin_employee'
        ..omitTenant = true
        ..permissions = ['tenants']
        ..platformTenantRows = [tenantRow()];
      await allowed.login();
      final page = await allowed.api.loadPlatformTenants(
        const PlatformTenantQuery(),
      );
      expect(page.rows.single.name, 'North ISP');
      expect(allowed.rpcCount('platform_read'), 1);
      await allowed.client.dispose();
    });

    test(
      'ISP staff with similarly named grant is rejected before platform read',
      () async {
        final h = Harness()
          ..role = 'isp_employee'
          ..permissions = ['tenants'];
        await h.login();
        await expectLater(
          h.api.loadPlatformTenants(const PlatformTenantQuery()),
          throwsA(isA<PortalFailure>()),
        );
        expect(h.rpcCount('platform_read'), 0);
        await h.client.dispose();
      },
    );

    test(
      'detail uses the existing tenant RPC and allow-listed fields',
      () async {
        final h = Harness()
          ..role = 'super_admin'
          ..omitTenant = true
          ..platformTenantDetail = tenantDetailRow();
        await h.login();
        final detail = await h.api.loadPlatformTenantDetail(tenantFixtureId);

        expect(detail?.businessName, 'North Broadband Ltd');
        expect(detail?.planName, 'Growth');
        expect(detail?.monthlyPrice, 1200.50);
        expect(h.rpcParams['platform_read'], {
          'section': 'tenant',
          'filters': {'id': tenantFixtureId},
        });
        expect(detail!.toString(), isNot(contains('must-not-render')));
        await h.client.dispose();
      },
    );

    test(
      'forged identifier is rejected before an RPC and missing detail is null',
      () async {
        final h = Harness()
          ..role = 'super_admin'
          ..omitTenant = true;
        await h.login();
        await expectLater(
          h.api.loadPlatformTenantDetail('not-a-uuid'),
          throwsA(isA<PortalFailure>()),
        );
        expect(h.rpcCount('platform_read'), 0);
        expect(await h.api.loadPlatformTenantDetail(tenantFixtureId), isNull);
        await h.client.dispose();
      },
    );

    test(
      'permission revocation is rechecked before tenant data read',
      () async {
        final h = Harness()
          ..role = 'super_admin_employee'
          ..omitTenant = true
          ..permissions = ['tenants'];
        await h.login();
        h.permissions = [];

        await expectLater(
          h.api.loadPlatformTenants(const PlatformTenantQuery()),
          throwsA(isA<PortalFailure>()),
        );
        expect(h.rpcCount('platform_read'), 0);
        await h.client.dispose();
      },
    );
  });

  group('platform tenant value mapping', () {
    test(
      'empty optional fields remain unavailable, not zero or blank data',
      () {
        final page = PlatformTenantPage.fromJson({
          'rows': [
            {
              'id': tenantFixtureId,
              'name': 'A',
              'slug': 'a',
              'status': 'trial',
            },
          ],
          'total': 1,
        }, page: 1);
        expect(page.rows.single.email, isNull);
        expect(page.rows.single.planName, isNull);
        expect(page.rows.single.subscriptionStatus, isNull);
        expect(page.rows.single.createdAt, isNull);
      },
    );
  });
}
