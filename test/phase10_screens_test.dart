import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:apace_isp/core/models/models.dart';
import 'package:apace_isp/core/models/tenant.dart';
import 'package:apace_isp/core/models/portal_models.dart';
import 'package:apace_isp/core/services/app_state.dart';
import 'package:apace_isp/core/services/portal_service.dart';
import 'package:apace_isp/core/services/snapshot_repository.dart';
import 'package:apace_isp/core/theme/app_theme.dart';
import 'package:apace_isp/core/widgets/async_panel.dart';
import 'package:apace_isp/features/billing/billing_screen.dart';
import 'package:apace_isp/features/home/home_screen.dart';
import 'package:apace_isp/features/invoices/invoices_screen.dart';
import 'package:apace_isp/features/self_service/profile_menu.dart';
import 'package:apace_isp/features/support/support_screen.dart';

/// Hosted-contract fixture shaped like the QA tenant data used in Step 16.
DashboardData fixture({
  List<Invoice> invoices = const [],
  List<Payment> payments = const [],
  bool hasBill = true,
  bool hasPlan = true,
}) => DashboardData(
  customer: const Customer(
    'QA Customer',
    'cust-1',
    'conn-1',
    '01712345678',
    'qa-customer-0@myisp.local',
    'Dhaka',
    accountStatus: 'active',
  ),
  plan: const Plan('QA TEST Basic', 20, 20, 500, id: 'pkg-1'),
  bill: Bill(
    500,
    0,
    DateTime(2026, 10, 10),
    id: 'bill-1',
    paidAmount: 0,
    billingMonth: DateTime(2026, 10, 1),
  ),
  usage: const Usage([], 0),
  invoices: invoices,
  payments: payments,
  hasBill: hasBill,
  hasPlan: hasPlan,
  connection: const ConnectionDetails(status: ConnectionStatus.online),
);

/// Live-mode portal stub: real reads, no backend, deterministic failures.
class LivePortalService extends UnconnectedPortalService {
  LivePortalService(this.data);
  DashboardData data;
  int dashboardCalls = 0;
  bool failNextDashboard = false;
  Completer<DashboardData>? pendingDashboard;
  @override
  Future<DashboardData> dashboard() {
    dashboardCalls++;
    if (failNextDashboard) {
      failNextDashboard = false;
      return Future.error(const PortalFailure('Service unreachable.'));
    }
    final pending = pendingDashboard;
    if (pending != null) {
      pendingDashboard = null;
      return pending.future;
    }
    return Future.value(data);
  }

  @override
  Future<List<MaintenanceNotice>> maintenance() async => const [];
  @override
  Future<List<Offer>> offers() async => const [];
  @override
  Future<List<NotificationItem>> notifications() async => const [];
  @override
  Future<Customer> profile() async => data.customer;
  @override
  Future<Plan> currentPackage() async => data.plan;
  @override
  Future<List<Plan>> packages() async => const [];
  @override
  Future<List<Invoice>> bills() async => data.invoices;
  @override
  Future<List<Payment>> payments() async => data.payments;
}

Widget host(Widget child, AppState state) => AppScope(
  state: state,
  child: MaterialApp(
    theme: appTheme(),
    home: Scaffold(body: child),
  ),
);

void main() {
  void narrow(WidgetTester t, {double height = 844}) {
    t.view.physicalSize = Size(390, height);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
  }

  testWidgets('Home loads live data and pull-to-refresh reloads it', (t) async {
    narrow(t);
    final api = LivePortalService(fixture());
    final repo = SnapshotRepository();
    final state = AppState(repo, service: api);
    await t.pumpWidget(
      host(DashboardGate(child: HomeScreen(onSupport: () {})), state),
    );
    await t.pumpAndSettle();
    expect(find.byType(RefreshIndicator), findsOneWidget);
    expect(find.text('QA Customer'), findsOneWidget);
    expect(find.text('01712345678'), findsOneWidget);
    expect(api.dashboardCalls, 1);
    await t.fling(
      find.byType(SingleChildScrollView).first,
      const Offset(0, 400),
      1000,
    );
    await t.pumpAndSettle();
    expect(api.dashboardCalls, 2);
    expect(find.text('QA Customer'), findsOneWidget);
    state.dispose();
  });

  testWidgets('Home failure shows retry, not a stuck spinner', (t) async {
    narrow(t);
    final api = LivePortalService(fixture())..failNextDashboard = true;
    final state = AppState(SnapshotRepository(), service: api);
    await t.pumpWidget(
      host(DashboardGate(child: HomeScreen(onSupport: () {})), state),
    );
    await t.pumpAndSettle();
    expect(find.text('Unable to load data. Please try again.'), findsOneWidget);
    expect(find.text('QA Customer'), findsNothing);
    await t.tap(find.text('Retry'));
    await t.pumpAndSettle();
    expect(find.text('Unable to load data. Please try again.'), findsNothing);
    expect(find.text('QA Customer'), findsOneWidget);
    expect(api.dashboardCalls, 2);
    state.dispose();
  });

  testWidgets('Bills shows loading, empty state and live invoice rows', (
    t,
  ) async {
    narrow(t, height: 600);
    final pending = Completer<DashboardData>();
    final emptyApi = LivePortalService(fixture(hasBill: false))
      ..pendingDashboard = pending;
    final emptyState = AppState(SnapshotRepository(), service: emptyApi);
    await t.pumpWidget(
      host(
        const FeatureGate(
          'billing',
          child: DashboardGate(child: BillsScreen()),
        ),
        emptyState,
      ),
    );
    await t.pump();
    expect(find.byType(LoadingCards), findsOneWidget);
    pending.complete(emptyApi.data);
    await t.pumpAndSettle();
    expect(find.text('No current bill available'), findsOneWidget);
    expect(find.text('No Bills Found'), findsOneWidget);

    final api = LivePortalService(
      fixture(
        invoices: [
          Invoice(
            'INV-2026-10',
            DateTime(2026, 10, 1),
            500,
            false,
            due: DateTime(2026, 10, 10),
            paidAmount: 0,
          ),
        ],
      ),
    );
    final state = AppState(SnapshotRepository(), service: api);
    await t.pumpWidget(
      host(
        const FeatureGate(
          'billing',
          child: DashboardGate(child: BillsScreen()),
        ),
        state,
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('No Bills Found'), findsNothing);
    expect(find.text('INV-2026-10'), findsOneWidget);
    expect(find.text('৳ 500'), findsWidgets);
    expect(find.byType(RefreshIndicator), findsOneWidget);
    await t.fling(
      find.byType(SingleChildScrollView).first,
      const Offset(0, 400),
      1000,
    );
    await t.pumpAndSettle();
    expect(api.dashboardCalls, 2);
    state.dispose();
    emptyState.dispose();
  });

  testWidgets('Invoice detail computes remaining due from server values', (
    t,
  ) async {
    final repo = SnapshotRepository()..data = fixture();
    final state = AppState(repo, service: LivePortalService(fixture()));
    await t.pumpWidget(
      host(
        InvoiceDetails(
          Invoice(
            'INV-2026-10',
            DateTime(2026, 10, 1),
            500,
            false,
            due: DateTime(2026, 10, 10),
            paidAmount: 200,
          ),
        ),
        state,
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Paid amount: ৳ 200'), findsOneWidget);
    expect(find.text('Remaining due: ৳ 300'), findsOneWidget);
    state.dispose();
  });

  testWidgets('Payment history shows empty state and receipt detail', (
    t,
  ) async {
    final emptyRepo = SnapshotRepository()..data = fixture();
    final emptyState = AppState(
      emptyRepo,
      service: LivePortalService(fixture()),
    );
    await t.pumpWidget(host(const PaymentHistoryScreen(), emptyState));
    await t.pumpAndSettle();
    expect(find.text('No payments found'), findsOneWidget);

    final api = LivePortalService(
      fixture(
        payments: [
          Payment(
            DateTime(2026, 10, 2),
            500,
            'bKash',
            id: 'pay-1',
            transactionId: 'TXN-9',
            billId: 'bill-1',
          ),
        ],
      ),
    );
    final repo = SnapshotRepository()..data = api.data;
    final state = AppState(repo, service: api);
    await t.pumpWidget(host(const PaymentHistoryScreen(), state));
    await t.pumpAndSettle();
    expect(find.text('৳ 500'), findsOneWidget);
    await t.tap(find.text('৳ 500'));
    await t.pumpAndSettle();
    expect(find.text('Receipt Details'), findsOneWidget);
    expect(find.text('Payment method'), findsOneWidget);
    expect(find.text('Related invoice'), findsOneWidget);
    expect(
      find.byWidgetPredicate((w) => w is SelectableText && w.data == 'TXN-9'),
      findsOneWidget,
    );
    state.dispose();
    emptyState.dispose();
  });

  testWidgets('Support screen keeps empty states for its live lists', (
    t,
  ) async {
    final api = LivePortalService(fixture());
    final repo = SnapshotRepository()..data = api.data;
    final state = AppState(repo, service: api)..dashboard = api.data;
    await t.pumpWidget(host(const SupportScreen(), state));
    await t.pumpAndSettle();
    expect(find.text('Support & Account'), findsOneWidget);
    expect(find.text('No Bills Found'), findsOneWidget);
    expect(find.text('No payments found'), findsOneWidget);
    state.dispose();
  });

  testWidgets('Profile loads own record and logout clears cached data', (
    t,
  ) async {
    narrow(t);
    final api = LivePortalService(fixture());
    final repo = SnapshotRepository();
    final state = AppState(repo, service: api);
    final data = await state.loadDashboard();
    expect(repo.data, isNotNull);
    expect(data.customer.name, 'QA Customer');
    await t.pumpWidget(host(const LiveProfile(), state));
    await t.pumpAndSettle();
    expect(find.text('QA Customer'), findsOneWidget);
    expect(find.text('Current package: QA TEST Basic'), findsOneWidget);
    await t.ensureVisible(find.text('Log out'));
    await t.tap(find.text('Log out'));
    await t.pumpAndSettle();
    await t.tap(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.text('Log out'),
      ),
    );
    await t.pumpAndSettle();
    expect(state.signedIn, isFalse);
    expect(state.dashboard, isNull);
    expect(repo.data, isNull);
    expect(state.tickets, isEmpty);
    state.dispose();
  });

  test('Live mode never pretends local demo mutations succeeded', () async {
    final api = LivePortalService(fixture());
    final state = AppState(SnapshotRepository(), service: api);
    expect(() => state.signIn(), throwsA(isA<ServiceUnavailable>()));
    expect(
      () => state.requestPackage('QA TEST Basic'),
      throwsA(isA<ServiceUnavailable>()),
    );
    expect(
      () => state.addTicket('Subject', 'Message'),
      throwsA(isA<ServiceUnavailable>()),
    );
    state.dispose();
  });

  testWidgets('Portal failures surface their safe customer message', (t) async {
    final api = LivePortalService(fixture());
    final state = AppState(SnapshotRepository(), service: api);
    await t.pumpWidget(
      host(
        AsyncPanel<String>(
          load: () => Future.error(const PortalFailure('Sign-in expired.')),
          builder: (v) => Text(v),
        ),
        state,
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('Sign-in expired.'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    state.dispose();
  });

  testWidgets('Unexpected backend errors never leak raw details', (t) async {
    final api = LivePortalService(fixture());
    final state = AppState(SnapshotRepository(), service: api);
    await t.pumpWidget(
      host(
        AsyncPanel<String>(
          load: () => Future.error(
            StateError('relation "secret_table" does not exist'),
          ),
          builder: (v) => Text(v),
        ),
        state,
      ),
    );
    await t.pumpAndSettle();
    expect(
      find.text(
        'Unable to connect or access this data. Check your connection and retry.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('secret_table'), findsNothing);
    expect(find.text('Retry'), findsOneWidget);
    state.dispose();
  });
}
