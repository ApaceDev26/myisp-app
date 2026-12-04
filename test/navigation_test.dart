import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:apace_isp/core/models/tenant.dart';
import 'package:apace_isp/core/models/user_context.dart';
import 'package:apace_isp/core/services/app_state.dart';
import 'package:apace_isp/core/services/portal_service.dart';
import 'package:apace_isp/core/services/snapshot_repository.dart';
import 'package:apace_isp/core/services/tenant_session.dart';
import 'package:apace_isp/navigation/access_screens.dart';
import 'package:apace_isp/navigation/admin_shell.dart';
import 'package:apace_isp/navigation/app_navigation.dart';
import 'package:apace_isp/navigation/app_shell.dart';
import 'package:apace_isp/navigation/landing.dart';
import 'package:apace_isp/navigation/placeholder_screen.dart';
import 'package:apace_isp/navigation/route_guard.dart';
import 'package:apace_isp/features/dashboard/platform_dashboard_screen.dart';

/// Every tracked plan feature enabled.
const allFeatures = <String, bool>{
  'customer_app': true,
  'customers': true,
  'billing': true,
  'payments': true,
  'packages': true,
  'support_tickets': true,
  'service_requests': true,
  'notifications': true,
  'offers': true,
};

UserContext superAdminContext() =>
    UserContext.resolve(rawRole: 'super_admin', userId: 'user-1');

UserContext superAdminStaffContext({
  List<String> permissions = const ['dashboard.view', 'tenants'],
}) => UserContext.resolve(
  rawRole: 'super_admin_employee',
  userId: 'user-1',
  rawPermissions: permissions,
);

UserContext ispAdminContext({Map<String, bool> features = allFeatures}) =>
    UserContext.resolve(
      rawRole: 'isp_admin',
      userId: 'user-1',
      tenantId: 'tenant-1',
      features: features,
    );

UserContext ispStaffContext({
  List<String> permissions = const ['customers.view', 'payments.view'],
}) => UserContext.resolve(
  rawRole: 'isp_employee',
  userId: 'user-1',
  tenantId: 'tenant-1',
  rawPermissions: permissions,
  features: allFeatures,
);

UserContext customerContext() => UserContext.resolve(
  rawRole: 'customer',
  userId: 'user-1',
  tenantId: 'tenant-1',
  customerId: 'customer-1',
  features: allFeatures,
);

List<String> allowedIds(UserContext? context) => [
  for (final item in RoleNavigationConfig.allowedFor(context)) item.id,
];

/// Session stub that exposes a constructed [UserContext] without any live
/// Supabase credentials.
class StubSession extends UnconnectedPortalService implements TenantSession {
  StubSession(this.context);

  final UserContext? context;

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
  Future<bool> restore() async => false;
  @override
  Future<void> discover(String identifier) async {}
  @override
  Future<void> changeTenant() async {}
}

AppState stateFor(UserContext? context) =>
    AppState(SnapshotRepository(), service: StubSession(context));

Widget host(AppState state, Widget home) => AppScope(
  state: state,
  child: MaterialApp(home: home),
);

void main() {
  testWidgets('1. customer receives existing customer navigation', (
    tester,
  ) async {
    final state = stateFor(customerContext());
    await tester.pumpWidget(host(state, resolveLanding(state)));
    await tester.pumpAndSettle();
    expect(find.byType(AppShell), findsOneWidget);
    expect(find.byType(RoleAppShell), findsNothing);
    expect(RoleNavigationConfig.allowedFor(customerContext()), isEmpty);
    final bar = tester.widget<NavigationBar>(find.byType(NavigationBar));
    expect(bar.destinations.length, 5);
    expect(
      bar.destinations.map((d) => (d as NavigationDestination).label).toList(),
      ['Home', 'Bills', 'Payments', 'Support', 'Profile'],
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('2. super admin receives super admin navigation', (tester) async {
    final state = stateFor(superAdminContext());
    await tester.pumpWidget(host(state, resolveLanding(state)));
    await tester.pumpAndSettle();
    expect(find.byType(RoleAppShell), findsOneWidget);
    expect(find.byType(AppShell), findsNothing);
    expect(find.byType(PlatformDashboardScreen), findsOneWidget);
    expect(find.byType(ModulePlaceholderScreen), findsNothing);
    expect(allowedIds(superAdminContext()), [
      'platform.dashboard',
      'platform.tenants',
      'platform.plans',
      'platform.subscriptions',
      'platform.staff',
      'platform.reports',
      'platform.settings',
      'platform.profile',
    ]);
    final bar = tester.widget<NavigationBar>(find.byType(NavigationBar));
    expect(
      bar.destinations.map((d) => (d as NavigationDestination).label).toList(),
      ['Dashboard', 'ISPs / Tenants', 'Plans', 'Reports', 'More'],
    );
    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('System Settings'),
      250,
      scrollable: find
          .descendant(
            of: find.byType(Drawer),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    final tiles = tester
        .widgetList<ListTile>(find.byType(ListTile))
        .map((tile) => (tile.title as Text?)?.data)
        .toList();
    expect(tiles, contains('Platform Staff'));
    expect(tiles, contains('System Settings'));
    expect(tiles, contains('Reports'));
    expect(tiles, contains('Subscriptions'));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('3. super admin employee navigation respects permissions', (
    tester,
  ) async {
    final state = stateFor(superAdminStaffContext());
    await tester.pumpWidget(host(state, resolveLanding(state)));
    await tester.pumpAndSettle();
    expect(allowedIds(superAdminStaffContext()), [
      'platform.dashboard',
      'platform.tenants',
      'platform.profile',
    ]);
    final bar = tester.widget<NavigationBar>(find.byType(NavigationBar));
    expect(
      bar.destinations.map((d) => (d as NavigationDestination).label).toList(),
      ['Dashboard', 'ISPs / Tenants', 'More'],
    );
    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    final tiles = tester
        .widgetList<ListTile>(find.byType(ListTile))
        .map((tile) => (tile.title as Text?)?.data)
        .toList();
    expect(tiles, isNotEmpty);
    expect(tiles, contains('Dashboard'));
    expect(tiles, isNot(contains('Plans')));
    expect(tiles, isNot(contains('Subscriptions')));
    expect(tiles, isNot(contains('Platform Staff')));
    expect(tiles, isNot(contains('System Settings')));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('4. ISP admin receives ISP admin navigation', (tester) async {
    final state = stateFor(ispAdminContext());
    await tester.pumpWidget(host(state, resolveLanding(state)));
    await tester.pumpAndSettle();
    expect(find.byType(RoleAppShell), findsOneWidget);
    expect(allowedIds(ispAdminContext()), [
      'tenant.dashboard',
      'tenant.customers',
      'tenant.packages',
      'tenant.billing',
      'tenant.payments',
      'tenant.due',
      'tenant.expenses',
      'tenant.staff',
      'tenant.support',
      // Finance: owner/admin are admitted by role itself (like the
      // backend's owner/admin authority); employees additionally need the
      // exact `income.view` grant, so the staff fixture below stays
      // finance-free.
      'tenant.finance',
      'tenant.reports',
      'tenant.notifications',
      'tenant.settings',
      'tenant.profile',
    ]);
    final bar = tester.widget<NavigationBar>(find.byType(NavigationBar));
    expect(
      bar.destinations.map((d) => (d as NavigationDestination).label).toList(),
      ['Dashboard', 'Customers', 'Billing & Invoices', 'Payments', 'More'],
    );
    // Wide/tablet layout: rail for primary modules, no crowded bottom bar.
    tester.view.physicalSize = const Size(900, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(host(state, resolveLanding(state)));
    await tester.pumpAndSettle();
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('5. ISP employee navigation respects permissions', (
    tester,
  ) async {
    final state = stateFor(ispStaffContext());
    await tester.pumpWidget(host(state, resolveLanding(state)));
    await tester.pumpAndSettle();
    expect(allowedIds(ispStaffContext()), [
      'tenant.customers',
      'tenant.payments',
      'tenant.profile',
    ]);
    final bar = tester.widget<NavigationBar>(find.byType(NavigationBar));
    expect(
      bar.destinations.map((d) => (d as NavigationDestination).label).toList(),
      ['Customers', 'Payments', 'More'],
    );
    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    final tiles = tester
        .widgetList<ListTile>(find.byType(ListTile))
        .map((tile) => (tile.title as Text?)?.data)
        .toList();
    expect(tiles, contains('Customers'));
    expect(tiles, isNot(contains('Staff')));
    expect(tiles, isNot(contains('ISP Settings')));
    expect(tiles, isNot(contains('Reports')));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('6. unknown role receives no privileged navigation', (
    tester,
  ) async {
    final unknown = UserContext.resolve(rawRole: 'root', userId: 'user-1');
    expect(unknown.isResolved, isFalse);
    expect(RoleNavigationConfig.allowedFor(unknown), isEmpty);
    final state = stateFor(unknown);
    await tester.pumpWidget(host(state, resolveLanding(state)));
    await tester.pumpAndSettle();
    expect(find.byType(ContextUnresolvedScreen), findsOneWidget);
    expect(find.byType(RoleAppShell), findsNothing);
    expect(find.byType(AppShell), findsNothing);
    expect(find.byType(NavigationBar), findsNothing);
    expect(
      find.text(
        'Your account is not configured for this app yet. Contact your ISP '
        'to finish setup.',
      ),
      findsOneWidget,
    );
    expect(find.text('Sign out'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('7. unresolved context receives no privileged navigation', (
    tester,
  ) async {
    final unresolved = UserContext.resolve(
      rawRole: 'isp_admin',
      userId: 'user-1',
    );
    expect(unresolved.isResolved, isFalse);
    expect(unresolved.unresolvedReason, 'missing_tenant');
    expect(RoleNavigationConfig.allowedFor(unresolved), isEmpty);
    final state = stateFor(unresolved);
    await tester.pumpWidget(host(state, resolveLanding(state)));
    await tester.pumpAndSettle();
    expect(find.byType(ContextUnresolvedScreen), findsOneWidget);
    expect(find.byType(RoleAppShell), findsNothing);
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.textContaining('not linked to an ISP'), findsOneWidget);
    expect(find.text('Sign out'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('8. missing permission hides protected navigation', (
    tester,
  ) async {
    final staff = ispStaffContext(permissions: const ['customers.view']);
    final ids = allowedIds(staff);
    expect(ids, contains('tenant.customers'));
    expect(ids, isNot(contains('tenant.payments')));
    expect(
      RouteGuard.decideById(staff, 'tenant.payments').denial,
      AccessDenial.missingPermission,
    );
    final state = stateFor(staff);
    await tester.pumpWidget(
      host(
        state,
        const Scaffold(body: GuardedModule(itemId: 'tenant.payments')),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('You do not have permission to open this section.'),
      findsOneWidget,
    );
    expect(find.byType(ModulePlaceholderScreen), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  test('9. disabled feature hides feature-gated navigation', () {
    final admin = ispAdminContext(
      features: {...allFeatures, 'payments': false},
    );
    final ids = allowedIds(admin);
    expect(ids, contains('tenant.customers'));
    expect(ids, isNot(contains('tenant.payments')));
    expect(
      RouteGuard.decideById(admin, 'tenant.payments').denial,
      AccessDenial.missingFeature,
    );
  });

  testWidgets('10. direct protected route is denied when unauthorized', (
    tester,
  ) async {
    final staff = superAdminStaffContext();
    expect(
      RouteGuard.decideById(staff, 'platform.settings').denial,
      AccessDenial.missingPermission,
    );
    final state = stateFor(staff);
    await tester.pumpWidget(
      host(
        state,
        const Scaffold(body: GuardedModule(itemId: 'platform.settings')),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('You do not have permission to open this section.'),
      findsOneWidget,
    );
    expect(find.byType(ModulePlaceholderScreen), findsNothing);
    expect(find.byType(RoleAppShell), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  test('11. ISP employee cannot open Super Admin routes', () {
    final staff = ispStaffContext();
    for (final id in [
      'platform.dashboard',
      'platform.tenants',
      'platform.staff',
      'platform.settings',
    ]) {
      expect(
        RouteGuard.decideById(staff, id).denial,
        AccessDenial.missingRole,
        reason: id,
      );
    }
  });

  testWidgets('12. customer cannot open admin routes', (tester) async {
    final customer = customerContext();
    expect(
      RouteGuard.decideById(customer, 'tenant.dashboard').denial,
      AccessDenial.missingRole,
    );
    expect(
      RouteGuard.decideById(customer, 'platform.settings').denial,
      AccessDenial.missingRole,
    );
    expect(RoleNavigationConfig.allowedFor(customer), isEmpty);
    final state = stateFor(customer);
    await tester.pumpWidget(
      host(
        state,
        const Scaffold(body: GuardedModule(itemId: 'tenant.dashboard')),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('You do not have access to this section.'),
      findsOneWidget,
    );
    expect(find.byType(ModulePlaceholderScreen), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  test('13. super admin route does not require ISP tenant', () {
    final admin = superAdminContext();
    expect(admin.isResolved, isTrue);
    expect(admin.hasTenant, isFalse);
    expect(RouteGuard.decideById(admin, 'platform.dashboard').allowed, isTrue);
    expect(RouteGuard.decideById(admin, 'platform.tenants').allowed, isTrue);
  });

  test('platform plans and subscriptions use separate exact grants', () {
    final plansOnly = superAdminStaffContext(permissions: const ['plans']);
    expect(RouteGuard.decideById(plansOnly, 'platform.plans').allowed, isTrue);
    expect(
      RouteGuard.decideById(plansOnly, 'platform.subscriptions').denial,
      AccessDenial.missingPermission,
    );
    final subscriptionsOnly = superAdminStaffContext(
      permissions: const ['subscriptions'],
    );
    expect(
      RouteGuard.decideById(
        subscriptionsOnly,
        'platform.subscriptions',
      ).allowed,
      isTrue,
    );
    expect(
      RouteGuard.decideById(subscriptionsOnly, 'platform.plans').denial,
      AccessDenial.missingPermission,
    );
    for (final permissions in [
      const ['tenants'],
      const ['reports.view'],
      const ['plans.view', 'subscriptions.view'],
    ]) {
      final unrelated = superAdminStaffContext(permissions: permissions);
      expect(
        RouteGuard.decideById(unrelated, 'platform.plans').allowed,
        isFalse,
      );
      expect(
        RouteGuard.decideById(unrelated, 'platform.subscriptions').allowed,
        isFalse,
      );
    }
  });

  test('platform settings uses its exact backend settings grant', () {
    final settingsStaff = superAdminStaffContext(
      permissions: const ['settings'],
    );
    expect(
      RouteGuard.decideById(settingsStaff, 'platform.settings').allowed,
      isTrue,
    );
    final wrongGrant = superAdminStaffContext(
      permissions: const ['settings.view'],
    );
    expect(
      RouteGuard.decideById(wrongGrant, 'platform.settings').denial,
      AccessDenial.missingPermission,
    );
  });

  test('14. tenant-scoped role with missing tenant remains blocked', () {
    const admin = UserContext(role: AppRole.ispAdmin, userId: 'user-1');
    expect(admin.isResolved, isTrue);
    expect(admin.hasTenant, isFalse);
    expect(
      RouteGuard.decideById(admin, 'tenant.dashboard').denial,
      AccessDenial.missingTenant,
    );
    expect(
      RouteGuard.decideById(admin, 'tenant.customers').denial,
      AccessDenial.missingTenant,
    );
    final ids = allowedIds(admin);
    expect(ids, isNot(contains('tenant.dashboard')));
    expect(ids, isNot(contains('tenant.customers')));
  });

  testWidgets('15. existing customer navigation remains green', (tester) async {
    for (final size in [const Size(320, 700), const Size(430, 932)]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      final state = stateFor(customerContext());
      await tester.pumpWidget(host(state, resolveLanding(state)));
      await tester.pumpAndSettle();
      expect(find.byType(AppShell), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Support').last);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('Home').last);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      state.dispose();
    }
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}
