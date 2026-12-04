import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:apace_isp/core/models/platform_plan_subscriptions.dart';
import 'package:apace_isp/core/models/tenant.dart';

import 'phase6_test.dart';

const _planId = '00000000-0000-4000-8000-000000000301';
const _subscriptionId = '00000000-0000-4000-8000-000000000302';
const _tenantId = '00000000-0000-4000-8000-000000000303';

Map<String, dynamic> _planRow() => {
  'id': _planId,
  'name': 'Growth',
  'slug': 'growth',
  'description': 'Growing providers',
  'status': 'active',
  'monthly_price': 1200.50,
  'yearly_price': 12000,
  'max_customers': 5000,
  'max_staff': 20,
  'max_branches': 5,
  'max_storage_mb': 10240,
  'max_monthly_notifications': 5000,
  'max_api_requests': 100000,
  // The mapper deliberately does not expose raw compatibility flags.
  'api_access_enabled': true,
};

Map<String, dynamic> _subscriptionRow() => {
  'id': _subscriptionId,
  'tenant_id': _tenantId,
  'plan_id': _planId,
  'tenant': 'North ISP',
  'plan': 'Growth',
  'billing_cycle': 'yearly',
  'amount': 12000.00,
  'starts_at': '2026-01-01T00:00:00Z',
  'ends_at': '2027-01-01T00:00:00Z',
  'trial_ends_at': null,
  'status': 'active',
  'payment_status': 'paid',
  'created_at': '2026-01-01T00:00:00Z',
  'updated_at': '2026-01-01T00:00:00Z',
  'extra_secret': 'must-not-map',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});

  group('platform plan and subscription service contracts', () {
    test('plans require exact plans grant and preserve server page', () async {
      final allowed = Harness()
        ..role = 'super_admin_employee'
        ..omitTenant = true
        ..permissions = ['plans']
        ..platformPlanRows = [_planRow()]
        ..platformPlanTotal = 26;
      await allowed.login();
      final page = await allowed.api.loadPlatformPlans(
        const PlatformPlansQuery(page: 2),
      );
      expect(page.total, 26);
      expect(page.page, 2);
      expect(page.rows.single.monthlyPrice, 1200.5);
      expect(page.rows.single.maxCustomers, 5000);
      expect(
        page.rows.single.toString(),
        isNot(contains('api_access_enabled')),
      );
      expect(allowed.rpcParams['platform_read'], {
        'section': 'plans',
        'filters': {'page': '2'},
      });
      expect(allowed.rpcCount('platform_read'), 1);
      await allowed.client.dispose();

      final wrongGrant = Harness()
        ..role = 'super_admin_employee'
        ..omitTenant = true
        ..permissions = ['plans.view'];
      await wrongGrant.login();
      await expectLater(
        wrongGrant.api.loadPlatformPlans(const PlatformPlansQuery()),
        throwsA(isA<PortalFailure>()),
      );
      expect(wrongGrant.rpcCount('platform_read'), 0);
      await wrongGrant.client.dispose();
    });

    test('subscriptions require separate exact grant and supported upcoming filter', () async {
      final h = Harness()
        ..role = 'super_admin_employee'
        ..omitTenant = true
        ..permissions = ['subscriptions']
        ..platformSubscriptionRows = [_subscriptionRow()]
        ..platformSubscriptionTotal = 51;
      await h.login();
      final page = await h.api.loadPlatformSubscriptions(
        const PlatformSubscriptionsQuery(page: 2, upcomingOnly: true),
      );
      final subscription = page.rows.single;
      expect(page.total, 51);
      expect(page.page, 2);
      expect(subscription.tenantName, 'North ISP');
      expect(subscription.planName, 'Growth');
      expect(subscription.status, 'active');
      expect(subscription.paymentStatus, 'paid');
      expect(subscription.amount, 12000);
      expect(subscription.endsAt, DateTime.utc(2027));
      expect(subscription.toString(), isNot(contains('must-not-map')));
      expect(h.rpcParams['platform_read'], {
        'section': 'subscriptions',
        'filters': {'page': '2', 'upcoming': 'true'},
      });
      await h.client.dispose();
    });

    test(
      'tenants and reports grants do not authorize plans or subscriptions',
      () async {
        for (final permissions in [
          ['tenants'],
          ['reports.view'],
          ['plans.view', 'subscriptions.view'],
        ]) {
          final h = Harness()
            ..role = 'super_admin_employee'
            ..omitTenant = true
            ..permissions = permissions;
          await h.login();
          await expectLater(
            h.api.loadPlatformPlans(const PlatformPlansQuery()),
            throwsA(isA<PortalFailure>()),
          );
          await expectLater(
            h.api.loadPlatformSubscriptions(const PlatformSubscriptionsQuery()),
            throwsA(isA<PortalFailure>()),
          );
          expect(h.rpcCount('platform_read'), 0);
          await h.client.dispose();
        }
      },
    );

    test(
      'ISP staff with platform grants are denied before platform read',
      () async {
        final h = Harness()
          ..role = 'isp_employee'
          ..permissions = ['plans', 'subscriptions'];
        await h.login();
        await expectLater(
          h.api.loadPlatformPlans(const PlatformPlansQuery()),
          throwsA(isA<PortalFailure>()),
        );
        await expectLater(
          h.api.loadPlatformSubscriptions(const PlatformSubscriptionsQuery()),
          throwsA(isA<PortalFailure>()),
        );
        expect(h.rpcCount('platform_read'), 0);
        await h.client.dispose();
      },
    );

    test(
      'backend grant revocation is rechecked before platform data RPC',
      () async {
        final h = Harness()
          ..role = 'super_admin_employee'
          ..omitTenant = true
          ..permissions = ['subscriptions'];
        await h.login();
        h.permissions = [];
        await expectLater(
          h.api.loadPlatformSubscriptions(const PlatformSubscriptionsQuery()),
          throwsA(isA<PortalFailure>()),
        );
        expect(h.rpcCount('platform_read'), 0);
        await h.client.dispose();
      },
    );

    test('backend authorization errors become safe failures', () async {
      final h = Harness()
        ..role = 'super_admin_employee'
        ..omitTenant = true
        ..permissions = ['plans']
        ..platformReadError = '42501';
      await h.login();
      await expectLater(
        h.api.loadPlatformPlans(const PlatformPlansQuery()),
        throwsA(isA<PortalFailure>()),
      );
      await h.client.dispose();
    });

    test('optional fields remain unavailable instead of invented defaults', () {
      final plans = PlatformPlanPage.fromJson({
        'rows': [
          {'id': _planId, 'name': 'Basic', 'slug': 'basic', 'status': 'active'},
        ],
        'total': 1,
      }, page: 1);
      expect(plans.rows.single.monthlyPrice, isNull);
      expect(plans.rows.single.maxCustomers, isNull);

      final subscriptions = PlatformSubscriptionPage.fromJson({
        'rows': [
          {
            'id': _subscriptionId,
            'tenant_id': _tenantId,
            'plan_id': _planId,
            'tenant': 'North ISP',
            'plan': 'Growth',
            'billing_cycle': 'lifetime',
            'status': 'active',
          },
        ],
        'total': 1,
      }, page: 1);
      expect(subscriptions.rows.single.amount, isNull);
      expect(subscriptions.rows.single.endsAt, isNull);
    });
  });
}
