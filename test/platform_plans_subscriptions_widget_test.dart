import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:apace_isp/core/models/platform_plan_subscriptions.dart';
import 'package:apace_isp/core/models/tenant.dart';
import 'package:apace_isp/core/models/user_context.dart';
import 'package:apace_isp/core/services/app_state.dart';
import 'package:apace_isp/core/services/portal_service.dart';
import 'package:apace_isp/core/services/snapshot_repository.dart';
import 'package:apace_isp/core/services/tenant_session.dart';
import 'package:apace_isp/features/plans/platform_plans_screen.dart';
import 'package:apace_isp/features/plans/platform_subscriptions_screen.dart';

const _planId = '00000000-0000-4000-8000-000000000301';
const _subscriptionId = '00000000-0000-4000-8000-000000000302';
const _tenantId = '00000000-0000-4000-8000-000000000303';

UserContext _context(String role, {List<String> permissions = const []}) =>
    UserContext.resolve(
      rawRole: role,
      userId: 'user-1',
      rawPermissions: permissions,
      tenantId: role.startsWith('isp_') ? 'tenant-1' : null,
      customerId: role == 'customer' ? 'customer-1' : null,
    );

class _CatalogSession extends UnconnectedPortalService
    implements TenantSession {
  _CatalogSession(this.context);
  UserContext? context;
  final planQueries = <PlatformPlansQuery>[];
  final subscriptionQueries = <PlatformSubscriptionsQuery>[];
  var planCalls = 0;
  var subscriptionCalls = 0;
  var failPlans = false;
  var failSubscriptions = false;

  @override
  UserContext? get userContext => context;
  @override
  TenantConfig? get tenant => null;
  @override
  Map<String, dynamic> get platformBranding => const {};
  @override
  Map<String, bool> get features => const {};
  @override
  Stream<bool> get sessionChanges => const Stream.empty();
  @override
  Future<bool> restore() async => true;
  @override
  Future<void> discover(String identifier) async {}
  @override
  Future<void> changeTenant() async {}

  @override
  Future<PlatformPlanPage> loadPlatformPlans(PlatformPlansQuery query) async {
    planCalls++;
    planQueries.add(query);
    if (failPlans) throw const ServiceUnavailable();
    return PlatformPlanPage(
      rows: query.page == 2
          ? []
          : [
              const PlatformPlanSummary(
                id: _planId,
                name: 'Growth',
                slug: 'growth',
                description: 'Growing providers',
                status: 'active',
                monthlyPrice: 1200.5,
                yearlyPrice: 12000,
                maxCustomers: 5000,
                maxStaff: 20,
                maxBranches: 5,
              ),
            ],
      total: 26,
      page: query.page,
    );
  }

  @override
  Future<PlatformSubscriptionPage> loadPlatformSubscriptions(
    PlatformSubscriptionsQuery query,
  ) async {
    subscriptionCalls++;
    subscriptionQueries.add(query);
    if (failSubscriptions) throw const ServiceUnavailable();
    return PlatformSubscriptionPage(
      rows: [
        PlatformSubscriptionSummary(
          id: _subscriptionId,
          tenantId: _tenantId,
          tenantName: 'North ISP',
          planId: _planId,
          planName: 'Growth',
          billingCycle: 'yearly',
          status: 'active',
          amount: 12000,
          paymentStatus: 'paid',
          startsAt: DateTime.utc(2026),
          endsAt: DateTime.utc(2027),
        ),
      ],
      total: 51,
      page: query.page,
    );
  }
}

Widget _app(AppState state, Widget screen) => AppScope(
  state: state,
  child: MaterialApp(home: screen),
);

void main() {
  group('platform plans and subscriptions', () {
    testWidgets(
      'owner sees plan prices and supported limits, not invented features',
      (tester) async {
        final session = _CatalogSession(_context('super_admin'));
        final state = AppState(SnapshotRepository(), service: session);
        await tester.pumpWidget(_app(state, const PlatformPlansScreen()));
        await tester.pumpAndSettle();

        expect(find.text('Growth'), findsOneWidget);
        expect(find.textContaining('BDT 1200.50'), findsOneWidget);
        expect(find.text('Customers: 5000'), findsOneWidget);
        expect(find.text('Monthly notifications'), findsNothing);
        expect(find.text('Page 1 of 2'), findsOneWidget);
        await tester.tap(find.byTooltip('Next page'));
        await tester.pumpAndSettle();
        expect(session.planQueries.last.page, 2);
        expect(find.text('Page 2 of 2'), findsOneWidget);
        expect(
          find.text('No platform plans are available on this page.'),
          findsOneWidget,
        );
        state.dispose();
      },
    );

    testWidgets(
      'staff permissions are distinct and tabs only show authorized section',
      (tester) async {
        final plansOnly = _CatalogSession(
          _context('super_admin_employee', permissions: ['plans']),
        );
        final plansState = AppState(SnapshotRepository(), service: plansOnly);
        await tester.pumpWidget(_app(plansState, const PlatformPlansScreen()));
        await tester.pumpAndSettle();
        expect(find.text('Growth'), findsOneWidget);
        expect(find.text('Subscriptions'), findsNothing);
        expect(plansOnly.planCalls, 1);
        expect(plansOnly.subscriptionCalls, 0);

        final subscriptionsOnly = _CatalogSession(
          _context('super_admin_employee', permissions: ['subscriptions']),
        );
        final subscriptionState = AppState(
          SnapshotRepository(),
          service: subscriptionsOnly,
        );
        await tester.pumpWidget(
          _app(subscriptionState, const PlatformSubscriptionsScreen()),
        );
        await tester.pumpAndSettle();
        expect(find.text('North ISP'), findsOneWidget);
        expect(find.text('Plans'), findsNothing);
        expect(subscriptionsOnly.subscriptionCalls, 1);
        expect(subscriptionsOnly.planCalls, 0);
        plansState.dispose();
        subscriptionState.dispose();
      },
    );

    testWidgets('ISP roles are denied and issue no catalog loads', (
      tester,
    ) async {
      for (final role in ['isp_admin', 'isp_employee', 'customer', 'unknown']) {
        final session = _CatalogSession(
          _context(role, permissions: ['plans', 'subscriptions']),
        );
        final state = AppState(SnapshotRepository(), service: session);
        await tester.pumpWidget(_app(state, const PlatformPlansScreen()));
        await tester.pumpAndSettle();
        expect(
          find.text('You do not have permission to view platform plans.'),
          findsOneWidget,
        );
        expect(session.planCalls, 0);
        state.dispose();
      }
    });

    testWidgets(
      'upcoming filter and pagination follow supported server filters',
      (tester) async {
        final session = _CatalogSession(_context('super_admin'));
        final state = AppState(SnapshotRepository(), service: session);
        await tester.pumpWidget(
          _app(state, const PlatformSubscriptionsScreen()),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Expiring within 30 days'));
        await tester.pumpAndSettle();
        expect(session.subscriptionQueries.last.upcomingOnly, isTrue);
        await tester.tap(find.byTooltip('Next page'));
        await tester.pumpAndSettle();
        expect(session.subscriptionQueries.last.page, 2);
        expect(session.subscriptionQueries.last.upcomingOnly, isTrue);
        state.dispose();
      },
    );

    testWidgets(
      'subscription detail uses mapped list row and has no mutation controls',
      (tester) async {
        final session = _CatalogSession(_context('super_admin'));
        final state = AppState(SnapshotRepository(), service: session);
        await tester.pumpWidget(
          _app(state, const PlatformSubscriptionsScreen()),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('North ISP').first);
        await tester.pumpAndSettle();
        expect(find.text('Subscription details'), findsOneWidget);
        expect(find.text('BDT 12000.00'), findsOneWidget);
        expect(find.text('Yearly'), findsOneWidget);
        expect(find.byType(ElevatedButton), findsNothing);
        expect(session.subscriptionCalls, 1);
        state.dispose();
      },
    );

    testWidgets('retry, refresh and session permission changes clear data', (
      tester,
    ) async {
      final session = _CatalogSession(_context('super_admin'))
        ..failPlans = true;
      final state = AppState(SnapshotRepository(), service: session);
      await tester.pumpWidget(_app(state, const PlatformPlansScreen()));
      await tester.pumpAndSettle();
      expect(find.textContaining('could not be loaded'), findsOneWidget);
      session.failPlans = false;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('Growth'), findsOneWidget);
      await tester.tap(find.byTooltip('Refresh'));
      await tester.pumpAndSettle();
      expect(session.planCalls, 3);
      session.context = _context(
        'super_admin_employee',
        permissions: ['subscriptions'],
      );
      state.notifyListeners();
      await tester.pumpAndSettle();
      expect(find.text('Growth'), findsNothing);
      expect(
        find.text('You do not have permission to view platform plans.'),
        findsOneWidget,
      );
      state.dispose();
    });

    testWidgets('subscription detail clears after identity change', (
      tester,
    ) async {
      final session = _CatalogSession(_context('super_admin'));
      final state = AppState(SnapshotRepository(), service: session);
      await tester.pumpWidget(_app(state, const PlatformSubscriptionsScreen()));
      await tester.pumpAndSettle();
      await tester.tap(find.text('North ISP').first);
      await tester.pumpAndSettle();
      expect(find.text('BDT 12000.00'), findsOneWidget);
      session.context = _context(
        'super_admin_employee',
        permissions: ['subscriptions'],
      );
      state.notifyListeners();
      await tester.pumpAndSettle();
      expect(find.text('BDT 12000.00'), findsNothing);
      expect(find.textContaining('Access changed.'), findsOneWidget);
      state.dispose();
    });

    testWidgets('subscription error and unavailable amount remain honest', (
      tester,
    ) async {
      final session = _CatalogSession(_context('super_admin'))
        ..failSubscriptions = true;
      final state = AppState(SnapshotRepository(), service: session);
      await tester.pumpWidget(_app(state, const PlatformSubscriptionsScreen()));
      await tester.pumpAndSettle();
      expect(find.textContaining('could not be loaded'), findsOneWidget);
      session.failSubscriptions = false;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('North ISP'), findsOneWidget);
      expect(find.text('0.00'), findsNothing);
      state.dispose();
    });

    testWidgets('catalog navigation reaches subscriptions for an owner', (
      tester,
    ) async {
      final session = _CatalogSession(_context('super_admin'));
      final state = AppState(SnapshotRepository(), service: session);
      await tester.pumpWidget(_app(state, const PlatformPlansScreen()));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Subscriptions'));
      await tester.pumpAndSettle();
      expect(find.text('North ISP'), findsOneWidget);
      expect(session.subscriptionCalls, 1);
      state.dispose();
    });

    testWidgets('narrow layout fits a compact phone', (tester) async {
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1;
      final session = _CatalogSession(_context('super_admin'));
      final state = AppState(SnapshotRepository(), service: session);
      await tester.pumpWidget(_app(state, const PlatformPlansScreen()));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      state.dispose();
    });
  });
}
