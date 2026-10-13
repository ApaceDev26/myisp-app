import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:apace_isp/core/models/isp_due.dart';
import 'package:apace_isp/core/models/user_context.dart';
import 'package:apace_isp/core/services/app_state.dart';
import 'package:apace_isp/core/services/snapshot_repository.dart';
import 'package:apace_isp/core/widgets/async_panel.dart';
import 'package:apace_isp/core/widgets/components.dart';
import 'package:apace_isp/features/account/account_screen.dart';
import 'package:apace_isp/features/due/due_status_style.dart';
import 'package:apace_isp/features/home/home_screen.dart';
import 'package:apace_isp/features/invoices/invoices_screen.dart';
import 'package:apace_isp/navigation/admin_shell.dart';
import 'package:apace_isp/navigation/app_shell.dart';
import 'package:apace_isp/navigation/landing.dart';
import 'package:apace_isp/navigation/placeholder_screen.dart';

import 'isp_dashboard_test.dart' as dash;
import 'navigation_test.dart';
import 'phase10_screens_test.dart' as p10;

/// Session stub with tenant branding so the shell header line can be
/// asserted against a real (non-fallback) workspace name.
class BrandedSession extends StubSession {
  BrandedSession(super.context);
  @override
  Map<String, dynamic> get platformBranding => const {'app_name': 'Nova Fibre'};
}

void main() {
  void narrow(WidgetTester t, {double width = 430, double height = 932}) {
    t.view.physicalSize = Size(width, height);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
  }

  // ---------------------------------------------------------------------
  // Role header: brand + workspace context replace the plain workspace
  // title in the shell app bar.
  // ---------------------------------------------------------------------
  testWidgets('1. platform role header shows brand and context line', (
    tester,
  ) async {
    final state = stateFor(superAdminContext());
    await tester.pumpWidget(host(state, resolveLanding(state)));
    await tester.pumpAndSettle();
    expect(find.byType(RoleAppShell), findsOneWidget);
    // Brand line and platform context live in the shell app bar title.
    expect(find.text('My ISP'), findsOneWidget);
    expect(find.text('Platform Control'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('2. tenant header falls back to ISP Workspace', (tester) async {
    // StubSession has no branding → TenantBranding.name == 'My ISP' →
    // the context line must fall back to 'ISP Workspace'.
    final state = stateFor(ispAdminContext());
    await tester.pumpWidget(host(state, resolveLanding(state)));
    await tester.pumpAndSettle();
    expect(find.byType(RoleAppShell), findsOneWidget);
    expect(find.text('ISP Workspace'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('3. tenant header uses the real branding name when present', (
    tester,
  ) async {
    final state = AppState(
      SnapshotRepository(),
      service: BrandedSession(ispAdminContext()),
    );
    await tester.pumpWidget(host(state, resolveLanding(state)));
    await tester.pumpAndSettle();
    expect(find.text('ISP Workspace'), findsNothing);
    expect(find.text('Nova Fibre'), findsWidgets);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  // ---------------------------------------------------------------------
  // Header actions: notifications + profile avatar.
  // ---------------------------------------------------------------------
  testWidgets('4. notifications without a module shows a status snackbar', (
    tester,
  ) async {
    // Super Admin has no notifications navigation item at all.
    final state = stateFor(superAdminContext());
    await tester.pumpWidget(host(state, resolveLanding(state)));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Notifications'));
    await tester.pumpAndSettle();
    expect(find.text('No new notifications.'), findsOneWidget);
    expect(tester.takeException(), isNull);
    // Drain the snackbar timer so the test ends without pending timers.
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('5. notifications with a module opens the notifications module', (
    tester,
  ) async {
    final state = stateFor(ispAdminContext());
    await tester.pumpWidget(host(state, resolveLanding(state)));
    await tester.pumpAndSettle();
    expect(find.byType(ModulePlaceholderScreen), findsNothing);
    await tester.tap(find.byTooltip('Notifications'));
    await tester.pumpAndSettle();
    final screen = find.byType(ModulePlaceholderScreen);
    expect(screen, findsOneWidget);
    expect(
      find.descendant(of: screen, matching: find.text('Notifications')),
      findsOneWidget,
    );
    expect(find.text('No new notifications.'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('6. profile avatar action selects the profile module', (
    tester,
  ) async {
    final state = stateFor(superAdminContext());
    await tester.pumpWidget(host(state, resolveLanding(state)));
    await tester.pumpAndSettle();
    final bar = tester.widget<NavigationBar>(find.byType(NavigationBar));
    expect(bar.selectedIndex, 0);
    await tester.tap(find.byIcon(Icons.person));
    await tester.pumpAndSettle();
    // Profile is secondary: selection maps to the "More" slot, and the
    // profile module (off-bar) becomes the onstage screen.
    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      4,
    );
    final screen = find.byType(ModulePlaceholderScreen);
    expect(screen, findsOneWidget);
    expect(
      find.descendant(of: screen, matching: find.text('Profile / Account')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  // ---------------------------------------------------------------------
  // Drawer brand header: brand + context + role label.
  // ---------------------------------------------------------------------
  testWidgets('7. drawer header carries brand, context and role label', (
    tester,
  ) async {
    final state = stateFor(superAdminStaffContext());
    await tester.pumpWidget(host(state, resolveLanding(state)));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    final header = find.byType(DrawerHeader);
    expect(header, findsOneWidget);
    expect(
      find.descendant(of: header, matching: find.text('My ISP')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: header, matching: find.text('Platform Control')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: header, matching: find.text('Super Admin Staff')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  // ---------------------------------------------------------------------
  // Customer shell: feature-disabled tabs are removed, not greyed out.
  // ---------------------------------------------------------------------
  testWidgets('8. customer shell drops feature-disabled tabs', (tester) async {
    final cases = <(String, List<String>)>[
      ('billing', ['Home', 'Payments', 'Support', 'Profile']),
      ('payments', ['Home', 'Bills', 'Support', 'Profile']),
      ('packages', ['Home', 'Bills', 'Payments', 'Support', 'Profile']),
    ];
    for (final (disabled, expected) in cases) {
      final features = {...allFeatures, disabled: false};
      final ctx = UserContext.resolve(
        rawRole: 'customer',
        userId: 'user-1',
        tenantId: 'tenant-1',
        customerId: 'customer-1',
        features: features,
      );
      final state = stateFor(ctx);
      await tester.pumpWidget(host(state, resolveLanding(state)));
      await tester.pumpAndSettle();
      final bar = tester.widget<NavigationBar>(find.byType(NavigationBar));
      final labels = [
        for (final d in bar.destinations) (d as NavigationDestination).label,
      ];
      expect(labels, expected, reason: 'disabled=$disabled');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      state.dispose();
    }
  });

  // ---------------------------------------------------------------------
  // Home redesign: brand line, explicit bill labels, pay action, tiles.
  // ---------------------------------------------------------------------
  testWidgets('9. home redesign shows brand, bill labels and action tiles', (
    tester,
  ) async {
    narrow(tester);
    final state = AppState(
      SnapshotRepository(),
      service: p10.LivePortalService(p10.fixture()),
    );
    await tester.pumpWidget(
      p10.host(DashboardGate(child: HomeScreen(onSupport: () {})), state),
    );
    await tester.pumpAndSettle();
    expect(find.text('My ISP'), findsOneWidget);
    expect(find.text('Current Bill'), findsOneWidget);
    expect(find.text('Amount due'), findsOneWidget);
    expect(find.text('Pay Bill'), findsOneWidget);
    expect(find.text('Bills'), findsOneWidget);
    expect(find.text('Payment History'), findsOneWidget);
    expect(find.text('Usage'), findsOneWidget);
    expect(find.byIcon(Icons.person), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('10. home avatar reports the profile tab id', (tester) async {
    narrow(tester);
    String? tab;
    final state = AppState(
      SnapshotRepository(),
      service: p10.LivePortalService(p10.fixture()),
    );
    await tester.pumpWidget(
      p10.host(
        DashboardGate(
          child: HomeScreen(onSupport: () {}, onGoToTab: (id) => tab = id),
        ),
        state,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.person));
    await tester.pumpAndSettle();
    expect(tab, 'profile');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('11. customer shell tab switching via home tiles and avatar', (
    tester,
  ) async {
    narrow(tester);
    final state = AppState(
      SnapshotRepository(),
      service: p10.LivePortalService(p10.fixture()),
    );
    await tester.pumpWidget(host(state, const AppShell()));
    await tester.pumpAndSettle();
    NavigationBar barOf(WidgetTester t) =>
        t.widget<NavigationBar>(find.byType(NavigationBar));
    expect(barOf(tester).selectedIndex, 0);

    // Home tile → Bills tab.
    final bills = find.descendant(
      of: find.byType(HomeScreen),
      matching: find.text('Bills'),
    );
    expect(bills, findsOneWidget);
    await tester.ensureVisible(bills);
    await tester.pumpAndSettle();
    await tester.tap(bills);
    await tester.pumpAndSettle();
    expect(barOf(tester).selectedIndex, 1);

    // Back home, then avatar → Profile tab. The earlier tile scroll left
    // the header above the viewport, so bring the avatar back on screen.
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Home'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byIcon(Icons.person));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.person));
    await tester.pumpAndSettle();
    expect(barOf(tester).selectedIndex, 4);
    expect(find.byType(AccountScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  // ---------------------------------------------------------------------
  // ISP dashboard quick actions follow the existing access model.
  // ---------------------------------------------------------------------
  testWidgets('12. ISP admin sees all gated quick actions', (tester) async {
    final state = AppState(
      SnapshotRepository(),
      service: dash.FakeIspSession(
        () async => dash.sampleSnapshot(),
        context: ispAdminContext(),
      ),
    );
    await tester.pumpWidget(dash.host(state));
    await tester.pumpAndSettle();
    expect(find.text('Quick Actions'), findsOneWidget);
    expect(find.text('Add Customer'), findsOneWidget);
    expect(find.text('Record Payment'), findsOneWidget);
    expect(find.text('View Due'), findsOneWidget);
    // Design system: shared KPI tiles + accented section headers.
    expect(find.byType(StatCard), findsWidgets);
    expect(find.byType(SectionTitle), findsWidgets);
    expect(find.text('Welcome back'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('13. staff without grants sees no quick actions', (tester) async {
    // No customers.create / payments.create / billing.view grants.
    final state = AppState(
      SnapshotRepository(),
      service: dash.FakeIspSession(
        () async => dash.sampleSnapshot(),
        context: ispStaffContext(),
      ),
    );
    await tester.pumpWidget(dash.host(state));
    await tester.pumpAndSettle();
    expect(find.text('Quick Actions'), findsNothing);
    expect(find.text('Add Customer'), findsNothing);
    expect(find.text('Record Payment'), findsNothing);
    expect(find.text('View Due'), findsNothing);
    // KPIs still render — only the actions are withheld.
    expect(find.text('Total Customers'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  // ---------------------------------------------------------------------
  // Due severity palette: amber attention, red overdue, neutral future.
  // ---------------------------------------------------------------------
  test('14. due severity colors follow the phase-13 palette', () {
    expect(dueStatusStyle(IspDueBucket.dueToday).$2, AppColors.amber);
    expect(dueStatusStyle(IspDueBucket.dueToday).$1, 'Due today');
    expect(dueStatusStyle(IspDueBucket.overdue1to6).$2, AppColors.red);
    expect(dueStatusStyle(IspDueBucket.overdue7to29).$2, AppColors.red);
    expect(dueStatusStyle(IspDueBucket.overdue30plus).$2, AppColors.red);
    expect(dueStatusStyle(IspDueBucket.upcoming).$2, AppColors.navy);
    expect(dueStatusStyle(IspDueBucket.noDueDate).$2, AppColors.muted);
  });

  // ---------------------------------------------------------------------
  // Embedded payment history: shell tab has no app bar of its own.
  // ---------------------------------------------------------------------
  testWidgets('14b. payment history omits its app bar only when embedded', (
    tester,
  ) async {
    final repo = SnapshotRepository()..data = p10.fixture();
    final state = AppState(repo);

    await tester.pumpWidget(
      host(state, const PaymentHistoryScreen(embedded: true)),
    );
    await tester.pumpAndSettle();
    expect(find.byType(AppBar), findsNothing);
    expect(find.text('No payments found'), findsOneWidget);

    await tester.pumpWidget(host(state, const PaymentHistoryScreen()));
    await tester.pumpAndSettle();
    expect(find.byType(AppBar), findsOneWidget);
    expect(find.text('Payment History'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  // ---------------------------------------------------------------------
  // Wide layout: rail shows the primary modules incl. the new Reports
  // primary, with the drawer reachable through the trailing action.
  // ---------------------------------------------------------------------
  testWidgets('15. wide platform layout uses a rail with Reports primary', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final state = stateFor(superAdminContext());
    await tester.pumpWidget(host(state, resolveLanding(state)));
    await tester.pumpAndSettle();
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.text('Reports'), findsOneWidget);
    // The rail trailing action and the drawer's auto leading button share
    // this tooltip — at least the rail's copy must be present.
    expect(find.byTooltip('Open navigation menu'), findsWidgets);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });
}
