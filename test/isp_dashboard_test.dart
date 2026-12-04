import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:apace_isp/core/models/isp_dashboard.dart';
import 'package:apace_isp/core/models/tenant.dart';
import 'package:apace_isp/core/models/user_context.dart';
import 'package:apace_isp/core/services/app_state.dart';
import 'package:apace_isp/core/services/portal_service.dart';
import 'package:apace_isp/core/services/snapshot_repository.dart';
import 'package:apace_isp/core/services/tenant_session.dart';
import 'package:apace_isp/features/dashboard/isp_dashboard_screen.dart';
import 'package:apace_isp/navigation/app_navigation.dart';
import 'package:apace_isp/navigation/route_guard.dart';

// Reuses the shared mock Supabase harness, tenant constants and admission
// fixtures from the phase-6 suite so both files exercise one backend
// contract (no production credentials anywhere).
import 'phase6_test.dart';

/// Tables the dashboard aggregates. Used to prove both that real loads are
/// tenant-pinned and that denied loads never reach the backend at all.
const dashboardTables = [
  'customers',
  'bills',
  'payments',
  'packages',
  'support_tickets',
  'service_requests',
];

Iterable<http.Request> tableReads(
  Harness h, {
  List<String> tables = dashboardTables,
}) => h.requests.where((r) => tables.any((t) => r.url.path.endsWith('/$t')));

/// Session stub serving constructed snapshots — no live credentials and no
/// timers, so widget tests stay inside the fake-async zone safely.
class FakeIspSession extends UnconnectedPortalService implements TenantSession {
  FakeIspSession(this.loader, {UserContext? context})
    : _context =
          context ??
          UserContext.resolve(
            rawRole: 'isp_admin',
            userId: 'user-1',
            tenantId: 'tenant-1',
          );

  final Future<IspDashboardSnapshot> Function() loader;
  int calls = 0;
  final UserContext? _context;

  @override
  UserContext? get userContext => _context;
  @override
  TenantConfig? get tenant => null;
  @override
  Map<String, dynamic> get platformBranding => const {
    'app_name': 'Fixture ISP',
  };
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

  @override
  Future<IspDashboardSnapshot> loadIspDashboard() {
    calls++;
    return loader();
  }
}

IspDashboardSnapshot sampleSnapshot({
  int total = 12,
  int? openTickets = 3,
  int? pendingRequests = 2,
}) => IspDashboardSnapshot(
  generatedAt: DateTime.now(),
  totalCustomers: total,
  activeCustomers: total - 2,
  suspendedCustomers: 1,
  inactiveCustomers: 1,
  billedThisMonth: 1200,
  collectedThisMonth: 900,
  outstandingDue: 300,
  overdueAmount: 50,
  collectionRate: 75.0,
  activePackages: 4,
  newCustomersThisMonth: 2,
  openTickets: openTickets,
  pendingServiceRequests: pendingRequests,
  recentPayments: [
    IspRecentPayment(
      amount: 500,
      method: 'Cash',
      date: DateTime.now(),
      customerId: 'customer-9',
      customerName: 'Recent Payer',
      status: 'Successful',
    ),
  ],
  recentCustomers: [
    IspRecentCustomer(
      id: 'customer-8',
      name: 'Recent Joiner',
      status: 'active',
      joined: DateTime.now(),
      packageName: 'Starter',
    ),
  ],
);

Widget host(AppState state) => AppScope(
  state: state,
  child: const MaterialApp(home: IspDashboardScreen()),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  // ---------------------------------------------------------------------
  // Access / security (spec 15): customer, super admin, employee without
  // permission and missing tenant are all denied — at the route guard and
  // at the data layer, before any backend query runs.
  // ---------------------------------------------------------------------
  test(
    '1. ISP Admin with a valid tenant loads a tenant-scoped dashboard',
    () async {
      final now = DateTime.now();
      final h = Harness()
        ..role = 'isp_admin'
        ..billRows = [
          {
            'id': 'b1',
            'amount': 500,
            'paid': 200,
            'billing_month': DateTime(now.year, now.month, 1).toIso8601String(),
            'due_date': now.add(const Duration(days: 40)).toIso8601String(),
            'status': 'unpaid',
          },
        ]
        ..paymentRows = [
          {
            'id': 'p1',
            'amount': 200,
            'method': 'cash',
            'status': 'successful',
            'created_at': DateTime.now().toUtc().toIso8601String(),
          },
        ];
      await h.login();
      final context = h.api.userContext!;
      expect(
        RouteGuard.decideById(context, 'tenant.dashboard').allowed,
        isTrue,
      );

      final snapshot = await h.api.loadIspDashboard();
      expect(snapshot.totalCustomers, 1);
      expect(snapshot.activeCustomers, 1);
      expect(snapshot.suspendedCustomers, 0);
      expect(snapshot.billedThisMonth, 500);
      expect(snapshot.collectedThisMonth, 200);
      expect(snapshot.outstandingDue, 300);
      expect(snapshot.overdueAmount, 0);
      expect(snapshot.collectionRate, 40.0);
      expect(snapshot.activePackages, 0);
      expect(snapshot.openTickets, 0);
      expect(snapshot.pendingServiceRequests, 0);
      expect(snapshot.recentCustomers, hasLength(1));
      expect(snapshot.recentPayments, hasLength(1));
      expect(snapshot.hasData, isTrue);

      // Every dashboard read is pinned to the signed-in tenant — no other
      // tenant id ever appears in a query string.
      final tenantParams = [
        for (final r in h.requests) r.url.queryParameters['tenant_id'],
      ].whereType<String>();
      expect(tenantParams, isNotEmpty);
      expect(tenantParams.toSet(), {'eq.$tenantId'});
      await h.client.dispose();
    },
  );

  test('2. ISP Employee with the dashboard permission can load it', () async {
    final h = Harness()
      ..role = 'isp_employee'
      ..permissions = const ['dashboard.view', 'customers.view'];
    await h.login();
    final context = h.api.userContext!;
    expect(context.can('dashboard.view'), isTrue);
    expect(RouteGuard.decideById(context, 'tenant.dashboard').allowed, isTrue);

    final snapshot = await h.api.loadIspDashboard();
    expect(snapshot.totalCustomers, 1);
    expect(snapshot.activeCustomers, 1);
    await h.client.dispose();
  });

  test(
    '2b. Dashboard staff without support.view do not read ticket rows',
    () async {
      final h = Harness()
        ..role = 'isp_employee'
        ..permissions = const ['dashboard.view'];
      await h.login();

      final snapshot = await h.api.loadIspDashboard();

      expect(snapshot.openTickets, isNull);
      expect(tableReads(h, tables: const ['support_tickets']), isEmpty);
      await h.client.dispose();
    },
  );

  test('3. ISP Employee without the permission stays denied', () async {
    final h = Harness()..role = 'isp_employee'; // backend grants nothing
    await h.login();
    final context = h.api.userContext!;
    expect(context.permissions, isEmpty);
    expect(
      RouteGuard.decideById(context, 'tenant.dashboard').denial,
      AccessDenial.missingPermission,
    );
    // The data layer fails closed too — before a single backend request.
    final before = h.requests.length;
    await expectLater(
      h.api.loadIspDashboard(),
      throwsA(
        isA<PortalFailure>().having(
          (e) => e.message,
          'message',
          contains('permission'),
        ),
      ),
    );
    expect(h.requests.length, before);
    await h.client.dispose();
  });

  test('4. Customer cannot access the ISP Admin dashboard', () async {
    final h = Harness(); // default fixture role: customer
    await h.login();
    expect(
      RouteGuard.decideById(h.api.userContext, 'tenant.dashboard').denial,
      AccessDenial.missingRole,
    );
    expect(RoleNavigationConfig.allowedFor(h.api.userContext), isEmpty);
    final before = h.requests.length;
    await expectLater(h.api.loadIspDashboard(), throwsA(isA<PortalFailure>()));
    expect(h.requests.length, before);
    await h.client.dispose();
  });

  test('5. Missing tenant context fails closed', () async {
    // Route level: an ISP admin without a verified tenant is unresolved…
    final unresolved = UserContext.resolve(rawRole: 'isp_admin', userId: 'u');
    expect(
      RouteGuard.decideById(unresolved, 'tenant.dashboard').denial,
      AccessDenial.unresolvedContext,
    );
    // …and an explicit tenant-less context is denied by the tenant rule.
    const tenantless = UserContext(role: AppRole.ispAdmin, userId: 'u');
    expect(
      RouteGuard.decideById(tenantless, 'tenant.dashboard').denial,
      AccessDenial.missingTenant,
    );
    // Service level: admission never establishes such a session at all.
    final h = Harness()
      ..role = 'isp_admin'
      ..omitTenant = true;
    await h.api.discover('ISPA');
    await expectLater(
      h.api.authenticate('customer@example.test', 'password'),
      throwsA(isA<PortalFailure>()),
    );
    expect(h.api.userContext, isNull);
    expect(tableReads(h), isEmpty);
    await h.client.dispose();
  });

  test('super admin is never routed into the ISP dashboard', () async {
    final superAdmin = UserContext.resolve(rawRole: 'super_admin', userId: 'u');
    expect(
      RouteGuard.decideById(superAdmin, 'tenant.dashboard').denial,
      AccessDenial.missingRole,
    );
    expect([
      for (final item in RoleNavigationConfig.allowedFor(superAdmin)) item.id,
    ], isNot(contains('tenant.dashboard')));
    // The service refuses platform-level sessions before any query as well.
    final h = Harness()
      ..role = 'super_admin'
      ..omitTenant = true;
    await h.login(); // admitted without a tenant by the admission policy
    expect(h.api.userContext!.hasTenant, isFalse);
    final before = h.requests.length;
    await expectLater(h.api.loadIspDashboard(), throwsA(isA<PortalFailure>()));
    expect(h.requests.length, before);
    await h.client.dispose();
  });

  // ---------------------------------------------------------------------
  // Widget states: loading, error + retry, omission of unavailable data,
  // pull-to-refresh (spec 6, 7, 13, 14).
  // ---------------------------------------------------------------------
  testWidgets('6. loading state renders until the snapshot arrives', (
    tester,
  ) async {
    final completer = Completer<IspDashboardSnapshot>();
    final session = FakeIspSession(() => completer.future);
    final state = AppState(SnapshotRepository(), service: session);
    await tester.pumpWidget(host(state));
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.text('Total Customers'), findsNothing);

    completer.complete(sampleSnapshot());
    await tester.pump();
    await tester.pump();
    expect(find.text('Total Customers'), findsOneWidget);
    expect(session.calls, 1); // resolving never triggers a second load
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('7. error state renders a retry action that reloads', (
    tester,
  ) async {
    var calls = 0;
    final session = FakeIspSession(() {
      calls++;
      return Future<IspDashboardSnapshot>.error(const ServiceUnavailable());
    });
    final state = AppState(SnapshotRepository(), service: session);
    await tester.pumpWidget(host(state));
    await tester.pump();
    expect(
      find.text(
        'Your ISP has not connected this service yet. Please try again later.',
      ),
      findsOneWidget,
    );
    expect(find.text('Retry'), findsOneWidget);
    expect(calls, 1);

    await tester.tap(find.text('Retry'));
    await tester.pump();
    await tester.pump();
    expect(calls, 2);
    expect(find.text('Retry'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('13b. unavailable optional metrics are omitted from the UI', (
    tester,
  ) async {
    final session = FakeIspSession(
      () => Future.value(
        sampleSnapshot(openTickets: null, pendingRequests: null),
      ),
    );
    final state = AppState(SnapshotRepository(), service: session);
    await tester.pumpWidget(host(state));
    await tester.pump();
    expect(find.text('Total Customers'), findsOneWidget);
    expect(find.text('Open Support Tickets'), findsNothing);
    expect(find.text('Pending Service Requests'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('14. pull-to-refresh reloads and updates the dashboard', (
    tester,
  ) async {
    var calls = 0;
    final session = FakeIspSession(() {
      final first = calls++ == 0;
      return Future.value(sampleSnapshot(total: first ? 20 : 30));
    });
    final state = AppState(SnapshotRepository(), service: session);
    await tester.pumpWidget(host(state));
    await tester.pump();
    expect(find.text('20'), findsOneWidget);

    await tester.fling(
      find.byType(SingleChildScrollView),
      const Offset(0, 320),
      1000,
    );
    await tester.pumpAndSettle();
    expect(calls, 2);
    expect(state.ispDashboard!.totalCustomers, 30);
    expect(find.text('30'), findsOneWidget);
    expect(find.text('20'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  // ---------------------------------------------------------------------
  // Aggregation correctness: partial rows, financial math, list caps and
  // feature flags (spec 8, 9, 10, 11, 12, 13).
  // ---------------------------------------------------------------------
  test(
    '8. empty and partial backend rows never crash the aggregation',
    () async {
      final now = DateTime.now();
      final h = Harness()
        ..role = 'isp_admin'
        ..customerRows = [
          {
            'id': 'c1',
            'name': 'Active One',
            'status': 'active',
            'created_at': now.toUtc().toIso8601String(),
          },
          {
            'id': 'c2',
            'name': 'Null Status',
            'status': null,
            'created_at': 'not-a-date',
          },
          {'id': 'c3', 'name': 'Weird Status', 'status': 'weird_status'},
          {'name': 'No Id Row', 'status': 'suspended'},
        ]
        ..billRows = [
          {
            'amount': 'not-a-number',
            'paid': null,
            'billing_month': 'bad-date',
            'due_date': null,
            'status': 'mystery',
          },
        ]
        ..paymentRows = [
          {'amount': 'oops', 'created_at': 'bad-date', 'status': null},
        ];
      await h.login();
      final snapshot = await h.api.loadIspDashboard();
      expect(snapshot.totalCustomers, 4);
      expect(snapshot.activeCustomers, 1); // unknown/null never count as active
      expect(snapshot.suspendedCustomers, 1);
      expect(snapshot.inactiveCustomers, 0);
      expect(snapshot.outstandingDue, 0);
      expect(snapshot.billedThisMonth, 0);
      expect(snapshot.collectionRate, isNull);
      expect(snapshot.recentCustomers, hasLength(4));
      final nullDateRow = snapshot.recentCustomers!.firstWhere(
        (c) => c.id == 'c2',
      );
      expect(nullDateRow.joined, isNull); // preserved, never fabricated
      expect(snapshot.recentPayments!.single.date, isNull);
      await h.client.dispose();
    },
  );

  test('8b. an empty tenant renders safe zeros, not a crash', () async {
    final h = Harness()
      ..role = 'isp_admin'
      ..customerRows = []
      ..billRows = []
      ..paymentRows = []
      ..packageRows = []
      ..ticketRows = []
      ..serviceRequestRows = [];
    await h.login();
    final snapshot = await h.api.loadIspDashboard();
    expect(snapshot.totalCustomers, 0);
    expect(snapshot.billedThisMonth, 0);
    expect(snapshot.collectedThisMonth, 0);
    expect(snapshot.collectionRate, isNull);
    expect(snapshot.recentCustomers, isEmpty);
    expect(snapshot.recentPayments, isEmpty);
    expect(snapshot.hasData, isTrue); // zeros are real data, not "unavailable"
    await h.client.dispose();
  });

  test('9. collection rate equals collected divided by billed', () {
    expect(
      IspDashboardSnapshot.computeCollectionRate(collected: 250, billed: 500),
      50.0,
    );
    expect(
      IspDashboardSnapshot.computeCollectionRate(collected: 1, billed: 3)!,
      closeTo(33.333, 0.001),
    );
    expect(
      IspDashboardSnapshot.computeCollectionRate(collected: 100, billed: 100),
      100.0,
    );
  });

  test('10. zero billed amount never divides by zero', () async {
    expect(
      IspDashboardSnapshot.computeCollectionRate(collected: 0, billed: 0),
      isNull,
    );
    expect(
      IspDashboardSnapshot.computeCollectionRate(collected: 50, billed: 0),
      isNull,
    );
    expect(
      IspDashboardSnapshot.computeCollectionRate(collected: null, billed: 100),
      isNull,
    );
    expect(
      IspDashboardSnapshot.computeCollectionRate(collected: 50, billed: null),
      isNull,
    );
    // Service level: an empty billing period yields a null rate, no crash.
    final h = Harness()
      ..role = 'isp_admin'
      ..billRows = []
      ..paymentRows = [];
    await h.login();
    final snapshot = await h.api.loadIspDashboard();
    expect(snapshot.billedThisMonth, 0);
    expect(snapshot.collectionRate, isNull);
    await h.client.dispose();
  });

  test('11. partial payments are never double-counted', () async {
    final now = DateTime.now();
    final h = Harness()
      ..role = 'isp_admin'
      ..billRows = [
        {
          'id': 'b1',
          'amount': 100,
          'paid': 40,
          'billing_month': DateTime(now.year, now.month, 1).toIso8601String(),
          'due_date': now.add(const Duration(days: 40)).toIso8601String(),
          'status': 'partial',
        },
      ]
      ..paymentRows = [
        {
          'id': 'p1',
          'amount': 40,
          'method': 'bkash',
          'status': 'successful',
          'created_at': DateTime.now().toUtc().toIso8601String(),
        },
      ];
    await h.login();
    final snapshot = await h.api.loadIspDashboard();
    expect(snapshot.billedThisMonth, 100);
    expect(snapshot.collectedThisMonth, 40); // once, from the payment ledger
    expect(snapshot.outstandingDue, 60); // from the invoice's paid column
    expect(snapshot.collectionRate, 40.0);
    // Overpayment never yields a negative due.
    expect(IspDashboardSnapshot.outstandingOf(100, 150), 0);
    expect(IspDashboardSnapshot.outstandingOf(100, 40), 60);
    await h.client.dispose();
  });

  test('12. recent customer and payment lists are capped at five', () async {
    final h = Harness()
      ..role = 'isp_admin'
      ..customerRows = [
        for (var i = 0; i < 8; i++)
          {
            'id': 'cust-$i',
            'name': 'Customer $i',
            'status': 'active',
            'created_at': DateTime.now()
                .toUtc()
                .subtract(Duration(seconds: i))
                .toIso8601String(),
          },
      ]
      ..paymentRows = [
        for (var i = 0; i < 8; i++)
          {
            'id': 'pay-$i',
            'amount': 10,
            'method': 'cash',
            'status': 'successful',
            'created_at': DateTime.now()
                .toUtc()
                .subtract(Duration(seconds: i))
                .toIso8601String(),
          },
      ];
    await h.login();
    final snapshot = await h.api.loadIspDashboard();
    expect(snapshot.totalCustomers, 8); // counts still cover every row
    expect(snapshot.collectedThisMonth, 80); // month sum ignores the cap
    expect(snapshot.recentCustomers, hasLength(5));
    expect(snapshot.recentPayments, hasLength(5));
    expect(snapshot.recentCustomers!.first.id, 'cust-0'); // newest first
    await h.client.dispose();
  });

  test('13. disabled plan features hide their dashboard sections', () async {
    final h = Harness()..role = 'isp_admin';
    h.featureFlags['support_tickets'] = false;
    h.featureFlags['service_requests'] = false;
    h.featureFlags['payments'] = false;
    await h.login();
    final snapshot = await h.api.loadIspDashboard();
    expect(snapshot.openTickets, isNull);
    expect(snapshot.pendingServiceRequests, isNull);
    expect(snapshot.collectedThisMonth, isNull);
    expect(snapshot.recentPayments, isNull);
    expect(snapshot.collectionRate, isNull); // needs the payments ledger
    // Their tables are never even queried.
    expect(
      tableReads(
        h,
        tables: const ['support_tickets', 'service_requests', 'payments'],
      ),
      isEmpty,
    );
    // Core modules stay available.
    expect(snapshot.totalCustomers, isNotNull);
    expect(snapshot.billedThisMonth, isNotNull);
    await h.client.dispose();
  });

  testWidgets('16. dashboard fits a 320px phone without horizontal overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final session = FakeIspSession(() => Future.value(sampleSnapshot()));
    final state = AppState(SnapshotRepository(), service: session);
    await tester.pumpWidget(host(state));
    await tester.pump();
    // Full content (header, KPI grid, both activity sections) renders on the
    // smallest common phone width without a single layout exception.
    expect(find.text('Total Customers'), findsOneWidget);
    expect(find.text('Current Month Collected'), findsOneWidget);
    expect(find.text('Recent Payments'), findsOneWidget);
    expect(find.text('Recent Customers'), findsOneWidget);
    expect(tester.takeException(), isNull);
    // Still scrollable rather than clipped.
    expect(find.byType(SingleChildScrollView), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });
}
