import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:apace_isp/core/models/isp_reports.dart';
import 'package:apace_isp/core/models/tenant.dart';
import 'package:apace_isp/core/models/user_context.dart';
import 'package:apace_isp/core/services/app_state.dart';
import 'package:apace_isp/core/services/portal_service.dart';
import 'package:apace_isp/core/services/snapshot_repository.dart';
import 'package:apace_isp/core/services/tenant_session.dart';
import 'package:apace_isp/core/widgets/async_panel.dart';
import 'package:apace_isp/features/reports/platform_reports_screen.dart';
import 'package:apace_isp/features/dashboard/platform_dashboard_screen.dart';
import 'package:apace_isp/features/reports/report_screens.dart';
import 'package:apace_isp/features/reports/reports_home_screen.dart';
import 'package:apace_isp/navigation/app_navigation.dart';
import 'package:apace_isp/navigation/route_guard.dart';

import 'customers_module_test.dart' show screenHost;
import 'navigation_test.dart'
    show
        allFeatures,
        allowedIds,
        customerContext,
        ispAdminContext,
        ispStaffContext,
        stateFor,
        superAdminContext,
        superAdminStaffContext;
import 'phase6_test.dart' show Harness;

// ---------------------------------------------------------------------------
// Phase 16 — Reports & Analytics.
//
// Three layers, one rule throughout: every number on screen is parsed from
// a fixture envelope or derived from it. Nothing is stubbed into a KPI,
// and a caller without the reports permission issues ZERO report calls.
// ---------------------------------------------------------------------------

// --------------------------- fixtures -------------------------------------

final _collection = IspCollectionReport(
  total: 1500,
  count: 3,
  average: 500,
  methods: [
    IspReportSlice(label: 'cash', value: 600, count: 1),
    IspReportSlice(label: 'bkash', value: 900, count: 2),
  ],
  daily: [
    IspReportSlice(label: '06 Oct', value: 600, count: 1),
    IspReportSlice(label: '07 Oct', value: 900, count: 2),
  ],
  rows: [
    IspCollectionRow(
      id: 'pay-1',
      customerId: 'c-1',
      customer: 'Customer A',
      amount: 600,
      method: 'cash',
      status: 'paid',
      collector: 'Ops Admin',
      createdAt: DateTime.utc(2026, 10, 6, 10),
    ),
  ],
  rowsTotal: 3,
);

const _emptyCollection = IspCollectionReport(
  total: 0,
  count: 0,
  average: 0,
  methods: [],
  daily: [],
  rows: [],
  rowsTotal: 0,
);

const _billing = IspBillingReport(
  invoiceCount: 6,
  totalBilled: 5000,
  paidCount: 3,
  partialCount: 1,
  unpaidCount: 2,
  overdueCount: 1,
  overdueAmount: 800,
  collected: 3500,
  remainingDue: 1500,
  monthly: [
    IspMonthlyBucket(label: 'Sep', billed: 2000, paid: 1500),
    IspMonthlyBucket(label: 'Oct', billed: 3000, paid: 2000),
  ],
);

final _payment = IspPaymentReport(
  collectedTotal: 1500,
  collectedCount: 3,
  failedTotal: 100,
  failedCount: 1,
  methods: [
    IspReportSlice(label: 'cash', value: 600, count: 1),
    IspReportSlice(label: 'bkash', value: 900, count: 2),
  ],
  statuses: [
    IspReportSlice(label: 'paid', value: 1500, count: 3),
    IspReportSlice(label: 'failed', value: 100, count: 1),
  ],
  collectors: [
    IspReportSlice(label: 'Ops Admin', value: 1000, count: 2),
    IspReportSlice(label: 'Field Rider', value: 500, count: 1),
  ],
  rows: [
    IspPaymentReportRow(
      id: 'pay-1',
      customerId: 'c-1',
      customer: 'Customer A',
      amount: 600,
      method: 'cash',
      status: 'paid',
      transactionId: 'tx-1',
      createdAt: DateTime.utc(2026, 10, 6, 10),
    ),
  ],
  rowsTotal: 4,
);

PlatformReportOverview platformFixture() => const PlatformReportOverview(
  metrics: [
    PlatformMetric(label: 'Total ISP tenants', value: 12),
    PlatformMetric(label: 'Active tenants', value: 9),
    PlatformMetric(label: 'Monthly recurring value', value: 48000),
  ],
  automation: [
    PlatformAutomationRow(
      tenantId: 't-1',
      name: 'Fixture ISP',
      networkFeature: true,
      billingFeature: true,
      dryRun: false,
      maintenanceMode: false,
      failedJobs: 2,
      pendingJobs: 1,
    ),
    PlatformAutomationRow(
      tenantId: 't-2',
      name: 'Healthy ISP',
      networkFeature: true,
      billingFeature: false,
      dryRun: false,
      maintenanceMode: false,
      failedJobs: 0,
      pendingJobs: 0,
    ),
  ],
);

// --------------------------- fake session ---------------------------------

/// Session stub serving the report screens: scripted fixtures per report,
/// call counters per kind and an optional gate to observe loading states.
/// A missing fixture fails exactly like the unconnected service — never a
/// fabricated zero report.
class FakeReportSession extends UnconnectedPortalService
    implements TenantSession {
  FakeReportSession({UserContext? context})
    : _context = context ?? ispAdminContext();

  UserContext? _context;

  void updateContext(UserContext? value) => _context = value;

  IspCollectionReport? collection;
  IspDueReport? due;
  IspCustomerReport? customer;
  IspBillingReport? billing;
  IspPaymentReport? payment;
  IspPackageReport? packageReport;
  IspActivityReport? activity;
  PlatformReportOverview? platform;

  /// When set, every load waits here — the loading state under test.
  Completer<void>? gate;

  final loads = <IspReportKind, int>{};
  final ranges = <IspReportKind, IspReportRange>{};
  int platformLoads = 0;

  Future<T> _serve<T>(
    IspReportKind kind,
    T? value, {
    IspReportRange? range,
  }) async {
    loads[kind] = (loads[kind] ?? 0) + 1;
    final selected = range;
    if (selected != null) ranges[kind] = selected;
    final waiting = gate;
    if (waiting != null) await waiting.future;
    final resolved = value;
    if (resolved == null) throw const ServiceUnavailable();
    return resolved;
  }

  @override
  Future<IspCollectionReport> loadIspCollectionReport(IspReportRange range) =>
      _serve(IspReportKind.collection, collection, range: range);

  @override
  Future<IspDueReport> loadIspDueReport({String filter = 'all'}) =>
      _serve(IspReportKind.due, due);

  @override
  Future<IspCustomerReport> loadIspCustomerReport(IspReportRange range) =>
      _serve(IspReportKind.customer, customer, range: range);

  @override
  Future<IspBillingReport> loadIspBillingReport(IspReportRange range) =>
      _serve(IspReportKind.billing, billing, range: range);

  @override
  Future<IspPaymentReport> loadIspPaymentReport(IspReportRange range) =>
      _serve(IspReportKind.payment, payment, range: range);

  @override
  Future<IspPackageReport> loadIspPackageReport() =>
      _serve(IspReportKind.package, packageReport);

  @override
  Future<IspActivityReport> loadIspActivityReport(IspReportRange range) =>
      _serve(IspReportKind.activity, activity, range: range);

  @override
  Future<PlatformReportOverview> loadPlatformReportOverview() async {
    platformLoads++;
    final waiting = gate;
    if (waiting != null) await waiting.future;
    final resolved = platform;
    if (resolved == null) throw const ServiceUnavailable();
    return resolved;
  }

  @override
  UserContext? get userContext => _context;
  @override
  TenantConfig? get tenant => null;
  @override
  Map<String, dynamic> get platformBranding => const {'app_name': 'Fixture'};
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

AppState stateWith(FakeReportSession session) =>
    AppState(SnapshotRepository(), service: session);

Future<void> settle(WidgetTester tester, [int pumps = 3]) async {
  for (var i = 0; i < pumps; i++) {
    await tester.pump();
  }
}

Future<void> teardownState(WidgetTester tester, AppState state) async {
  await tester.pumpWidget(const SizedBox());
  state.dispose();
}

void main() {
  // The service-layer tests drive the real SupabasePortalService, whose
  // sign-in caches branding in SharedPreferences — mocked for tests.
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  // -------------------------------------------------------------------------
  // 16.1 — model derivations.
  // -------------------------------------------------------------------------
  group('16.1 report models', () {
    test('Last 7 Days covers exactly the trailing seven local days', () {
      final range = IspReportRange.of(
        IspReportRangePreset.last7Days,
        now: DateTime(2026, 10, 9, 15, 30),
      );
      expect(range.preset, IspReportRangePreset.last7Days);
      expect(range.start, DateTime(2026, 10, 3));
      expect(range.end, DateTime(2026, 10, 10));
      expect(range.end.difference(range.start), const Duration(days: 7));
      expect(range.label, 'Last 7 Days');
      expect(IspReportRange.presets, contains(IspReportRangePreset.last7Days));
      // Local midnights on both ends: no timezone-dependent drift.
      expect(range.start.minute, 0);
      expect(range.end.hour, 0);
    });

    test(
      'cash vs online split derives from methods, never misfiles legacy',
      () {
        final report = IspCollectionReport.fromEnvelope(const {
          'total': 1150,
          'count': 3,
          'average': 383.33,
          'methods': [
            {'label': 'cash', 'amount': 600, 'count': 1},
            {'label': 'bkash', 'amount': 400, 'count': 1},
            {'label': 'manual', 'amount': 150, 'count': 1},
          ],
          'daily': [],
          'rows': [],
          'rows_total': 0,
        });
        final channels = {
          for (final slice in report.channels) slice.label: slice.value,
        };
        expect(channels['cash'], 600);
        expect(channels['online'], 400);
        // The legacy label lands in `other` — visible, never counted online.
        expect(channels['other'], 150);

        // A clean split offers no `other` slice at all.
        final clean = IspCollectionReport.fromEnvelope(const {
          'total': 1000,
          'count': 2,
          'average': 500,
          'methods': [
            {'label': 'cash', 'amount': 600, 'count': 1},
            {'label': 'bkash', 'amount': 400, 'count': 1},
          ],
          'daily': [],
          'rows': [],
          'rows_total': 0,
        });
        expect(clean.channels.map((s) => s.label), ['cash', 'online']);

        // All-zero methods render no channel row instead of a fake split.
        final zero = IspCollectionReport.fromEnvelope(const {
          'total': 0,
          'count': 0,
          'average': 0,
          'methods': [],
          'daily': [],
          'rows': [],
          'rows_total': 0,
        });
        expect(zero.channels, isEmpty);
      },
    );

    test('platform overview parses metrics and degrades health gracefully', () {
      final full = PlatformReportOverview.fromEnvelopes(
        overview: const {
          'Total ISP tenants': 12,
          'Monthly recurring value': 48000,
          'Broken label': 'not-a-number',
        },
        // Raw RPC payload — exactly what `platform_automation_health`
        // returns, parsed into rows by the envelope factory.
        automation: const [
          {
            'tenant_id': 't-1',
            'name': 'Fixture ISP',
            'network_feature': true,
            'billing_feature': true,
            'dry_run': false,
            'maintenance_mode': false,
            'failed_jobs': 2,
            'pending_jobs': 1,
          },
          {
            'tenant_id': 't-2',
            'name': 'Healthy ISP',
            'network_feature': true,
            'billing_feature': false,
            'dry_run': false,
            'maintenance_mode': false,
            'failed_jobs': 0,
            'pending_jobs': 0,
          },
        ],
      );
      expect(full.metrics.map((m) => m.label), [
        'Total ISP tenants',
        'Monthly recurring value',
      ]);
      expect(full.metrics.last.value, 48000);
      expect(full.automation, hasLength(2));
      // Only the tenant needing attention is an exception.
      expect(full.automationExceptions.map((r) => r.name), ['Fixture ISP']);
      expect(full.automationExceptions.single.needsAttention, isTrue);

      final degraded = PlatformReportOverview.fromEnvelopes(
        overview: const {'Total ISP tenants': 12},
        automation: null,
      );
      expect(degraded.hasMetrics, isTrue);
      expect(degraded.automation, isNull);
      expect(degraded.automationExceptions, isEmpty);
    });
  });

  // -------------------------------------------------------------------------
  // 16.2 — access gates (UI mirrors of the service + backend guards).
  // -------------------------------------------------------------------------
  group('16.2 report access', () {
    test('tenant report visibility follows role + reports.view', () {
      expect(IspReportAccess.canView(ispAdminContext()), isTrue);
      expect(
        IspReportAccess.canView(
          ispStaffContext(permissions: const ['reports.view']),
        ),
        isTrue,
      );
      // Deny-all staff, customers and unresolved contexts stay out.
      expect(IspReportAccess.canView(ispStaffContext()), isFalse);
      expect(IspReportAccess.canView(customerContext()), isFalse);
      expect(IspReportAccess.canView(null), isFalse);
    });

    test('off-feature reports are closed even for an admin', () {
      final noBilling = ispAdminContext(
        features: {...allFeatures, 'billing': false},
      );
      expect(
        IspReportAccess.canOpen(noBilling, IspReportKind.billing),
        isFalse,
      );
      expect(
        IspReportAccess.canOpen(noBilling, IspReportKind.collection),
        isTrue,
      );
      expect(
        IspReportAccess.visibleKinds(noBilling),
        isNot(contains(IspReportKind.billing)),
      );
    });

    test('staff breakdowns additionally require staff.view', () {
      expect(IspReportAccess.canViewStaffBreakdown(ispAdminContext()), isTrue);
      expect(
        IspReportAccess.canViewStaffBreakdown(
          ispStaffContext(permissions: const ['reports.view']),
        ),
        isFalse,
      );
      expect(
        IspReportAccess.canViewStaffBreakdown(
          ispStaffContext(permissions: const ['reports.view', 'staff.view']),
        ),
        isTrue,
      );
      expect(IspReportAccess.canViewStaffBreakdown(customerContext()), isFalse);
    });

    test('platform reports open for super admins and permitted staff only', () {
      expect(PlatformReportAccess.canOpen(superAdminContext()), isTrue);
      expect(
        PlatformReportAccess.canOpen(
          superAdminStaffContext(permissions: const ['reports.view']),
        ),
        isTrue,
      );
      expect(PlatformReportAccess.canOpen(superAdminStaffContext()), isFalse);
      expect(PlatformReportAccess.canOpen(ispAdminContext()), isFalse);
      expect(PlatformReportAccess.canOpen(customerContext()), isFalse);
      expect(PlatformReportAccess.canOpen(null), isFalse);
    });

    test('route guard decides both reports routes', () {
      expect(
        RouteGuard.decideById(customerContext(), 'tenant.reports').denial,
        AccessDenial.missingRole,
      );
      expect(
        RouteGuard.decideById(customerContext(), 'platform.reports').denial,
        AccessDenial.missingRole,
      );
      expect(
        RouteGuard.decideById(ispAdminContext(), 'tenant.reports').allowed,
        isTrue,
      );
      expect(
        RouteGuard.decideById(ispStaffContext(), 'tenant.reports').denial,
        AccessDenial.missingPermission,
      );
      expect(
        RouteGuard.decideById(
          ispStaffContext(permissions: const ['reports.view']),
          'tenant.reports',
        ).allowed,
        isTrue,
      );
      expect(
        RouteGuard.decideById(superAdminContext(), 'platform.reports').allowed,
        isTrue,
      );
      expect(
        RouteGuard.decideById(
          superAdminStaffContext(),
          'platform.reports',
        ).denial,
        AccessDenial.missingPermission,
      );
      expect(
        RouteGuard.decideById(
          superAdminStaffContext(permissions: const ['reports.view']),
          'platform.reports',
        ).allowed,
        isTrue,
      );
      // The platform Reports entry is a real screen for every role that
      // may see it — never a module placeholder.
      final item = RoleNavigationConfig.all.firstWhere(
        (entry) => entry.id == 'platform.reports',
      );
      expect(item.requiresTenant, isFalse);
      expect(item.requiredPermission, 'reports.view');
      expect(allowedIds(superAdminContext()), contains('platform.reports'));
      expect(allowedIds(ispAdminContext()), contains('tenant.reports'));
    });
  });

  // -------------------------------------------------------------------------
  // 16.3 — service layer over the mock Supabase harness: exact params,
  // zero calls for denied callers, platform overview + degradation.
  // -------------------------------------------------------------------------
  group('16.3 report service', () {
    test(
      'report loads send the exact range params, billing uses local dates',
      () async {
        final h = Harness()..role = 'isp_admin';
        await h.login();
        final range = IspReportRange.of(IspReportRangePreset.last7Days);

        final collection = await h.api.loadIspCollectionReport(range);
        expect(collection.total, 1500);
        expect(h.rpcCount('tenant_collection_report'), 1);
        final collectionParams = h.rpcParams['tenant_collection_report']!;
        expect(collectionParams['p_from'], range.fromUtcIso);
        expect(collectionParams['p_to'], range.toUtcIso);
        expect(collectionParams['p_offset_minutes'], range.offsetMinutes);
        expect(collectionParams['p_from'], contains('T')); // instants

        final due = await h.api.loadIspDueReport();
        expect(due.invoiceCount, 2);
        final dueParams = h.rpcParams['tenant_due_report']!;
        expect(dueParams['p_as_of'], IspReportRange.localToday());
        expect(dueParams['p_filter'], 'all');

        final billing = await h.api.loadIspBillingReport(range);
        expect(billing.paidCount, 3);
        expect(h.rpcCount('tenant_billing_report'), 1);
        final billingParams = h.rpcParams['tenant_billing_report']!;
        expect(billingParams['p_from'], range.fromDate);
        expect(billingParams['p_to'], range.toDate);
        expect(billingParams['p_as_of'], IspReportRange.localToday());
        // Billing is date-anchored: plain local calendar dates, never UTC.
        expect(
          billingParams['p_from'],
          matches(RegExp(r'^\d{4}-\d{2}-\d{2}$')),
        );

        final activity = await h.api.loadIspActivityReport(range);
        expect(activity.rowsTotal, 2);
        expect(h.rpcParams['tenant_activity_report']!['p_limit'], 50);
        await h.client.dispose();
      },
    );

    test('a caller without reports.view issues ZERO report calls', () async {
      final h = Harness()..role = 'isp_employee'; // deny-all permissions
      await h.login();
      await expectLater(
        h.api.loadIspCollectionReport(IspReportRange.today()),
        throwsA(isA<PortalFailure>()),
      );
      await expectLater(
        h.api.loadIspBillingReport(IspReportRange.today()),
        throwsA(isA<PortalFailure>()),
      );
      expect(h.rpcCount('tenant_collection_report'), 0);
      expect(h.rpcCount('tenant_billing_report'), 0);
      await h.client.dispose();
    });

    test('a customer never reaches a report endpoint', () async {
      final h = Harness(); // default role: customer
      await h.login();
      await expectLater(
        h.api.loadIspCollectionReport(IspReportRange.today()),
        throwsA(isA<PortalFailure>()),
      );
      expect(h.rpcCount('tenant_collection_report'), 0);
      await h.client.dispose();
    });

    test(
      'super admin loads the platform overview in one platform call',
      () async {
        final h = Harness()
          ..role = 'super_admin'
          ..omitTenant = true;
        await h.login();
        final overview = await h.api.loadPlatformReportOverview();
        expect(
          overview.metrics.map((m) => m.label),
          contains('Total ISP tenants'),
        );
        expect(
          overview.metrics
              .firstWhere((m) => m.label == 'Monthly recurring value')
              .value,
          48000,
        );
        expect(overview.automation, hasLength(2));
        expect(overview.automationExceptions, hasLength(1));
        expect(h.rpcCount('platform_read'), 1);
        expect(h.rpcParams['platform_read'], {
          'section': 'overview',
          'filters': <String, dynamic>{},
        });
        expect(h.rpcCount('platform_automation_health'), 1);
        await h.client.dispose();
      },
    );

    test(
      'a missing optional health RPC degrades to an omitted section',
      () async {
        final h = Harness()
          ..role = 'super_admin'
          ..omitTenant = true
          ..platformAutomationMissing = true;
        await h.login();
        final overview = await h.api.loadPlatformReportOverview();
        expect(overview.automation, isNull);
        expect(overview.hasMetrics, isTrue);
        expect(overview.automationExceptions, isEmpty);
        await h.client.dispose();
      },
    );

    test(
      'platform staff without reports.view issues ZERO platform calls',
      () async {
        final h = Harness()
          ..role = 'super_admin_employee'
          ..omitTenant = true
          ..permissions = const ['tenants.view'];
        await h.login();
        await expectLater(
          h.api.loadPlatformReportOverview(),
          throwsA(isA<PortalFailure>()),
        );
        expect(h.rpcCount('platform_read'), 0);
        expect(h.rpcCount('platform_automation_health'), 0);
        await h.client.dispose();
      },
    );
  });

  // -------------------------------------------------------------------------
  // 16.4 — tenant report screens.
  // -------------------------------------------------------------------------
  group('16.4 report screens', () {
    testWidgets(
      'the range selector offers Last 7 Days and switches the range',
      (tester) async {
        final state = stateFor(ispAdminContext());
        await tester.pumpWidget(
          screenHost(state, const Scaffold(body: ReportRangeSelector())),
        );
        expect(find.text('Last 7 Days'), findsOneWidget);
        expect(state.reportRange.preset, IspReportRangePreset.thisMonth);

        await tester.tap(find.text('Last 7 Days'));
        await tester.pump();
        expect(state.reportRange.preset, IspReportRangePreset.last7Days);
        expect(state.reportRange.label, 'Last 7 Days');
        expect(
          state.reportRange.end.difference(state.reportRange.start),
          const Duration(days: 7),
        );
        await teardownState(tester, state);
      },
    );

    testWidgets(
      'collection screen shows cash/online, invoices and staff split',
      (tester) async {
        final session = FakeReportSession()
          ..collection = _collection
          ..billing = _billing
          ..payment = _payment;
        final state = stateWith(session);
        await tester.pumpWidget(
          screenHost(state, const CollectionReportScreen()),
        );
        await settle(tester);

        // KPIs from the collection envelope.
        expect(find.text('Total Collected'), findsOneWidget);
        expect(find.text('৳ 1500'), findsWidgets);

        // Cash vs online — derived from the methods breakdown only. ('Cash'
        // is labeled in BOTH the channel split and the method breakdown.)
        expect(find.text('Cash vs Online'), findsOneWidget);
        expect(find.text('Cash'), findsWidgets);
        expect(find.text('Online'), findsOneWidget);
        expect(find.text('By Method'), findsOneWidget);
        expect(find.text('Daily Trend'), findsOneWidget);

        // Invoice summary of the same window (nested billing report).
        expect(find.text('Invoices In Range'), findsOneWidget);
        expect(find.text('Partial'), findsOneWidget);
        expect(find.text('Unpaid'), findsOneWidget);

        // Staff-wise collection from the payment report's server aggregate.
        expect(find.text('By Staff'), findsOneWidget);
        expect(find.text('Ops Admin'), findsOneWidget);
        expect(find.text('Field Rider'), findsOneWidget);

        expect(find.text('Payments (3)'), findsOneWidget);
        expect(find.text('Customer A'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await teardownState(tester, state);
      },
    );

    testWidgets('every chart bar carries a label + value tooltip', (
      tester,
    ) async {
      final session = FakeReportSession()..collection = _collection;
      final state = stateWith(session);
      await tester.pumpWidget(
        screenHost(state, const CollectionReportScreen()),
      );
      await settle(tester);

      // 'Cash: ৳ 600' appears in the channel split AND the method
      // breakdown — both are real charts over the same fixture.
      expect(
        find.byWidgetPredicate(
          (widget) => widget is Tooltip && widget.message == 'Cash: ৳ 600',
        ),
        findsWidgets,
      );
      expect(
        find.byWidgetPredicate(
          (widget) => widget is Tooltip && widget.message == 'Online: ৳ 900',
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await teardownState(tester, state);
    });

    testWidgets(
      'switching the range issues exactly one fresh collection load',
      (tester) async {
        final session = FakeReportSession()
          ..collection = _collection
          ..billing = _billing
          ..payment = _payment;
        final state = stateWith(session);
        await tester.pumpWidget(
          screenHost(state, const CollectionReportScreen()),
        );
        await settle(tester);
        expect(session.loads[IspReportKind.collection], 1);

        await tester.tap(find.text('Last 7 Days'));
        await settle(tester, 4);
        expect(state.reportRange.preset, IspReportRangePreset.last7Days);
        expect(session.loads[IspReportKind.collection], 2);
        expect(session.ranges[IspReportKind.collection], state.reportRange);
        expect(tester.takeException(), isNull);
        await teardownState(tester, state);
      },
    );

    testWidgets('loading state shows the skeleton, then the real data', (
      tester,
    ) async {
      final session = FakeReportSession()
        ..collection = _collection
        ..gate = Completer<void>();
      final state = stateWith(session);
      await tester.pumpWidget(
        screenHost(state, const CollectionReportScreen()),
      );
      await settle(tester);
      expect(find.byType(LoadingCards), findsOneWidget);
      expect(find.text('Cash vs Online'), findsNothing);

      session.gate!.complete();
      await settle(tester, 4);
      expect(find.text('Cash vs Online'), findsOneWidget);
      expect(find.byType(LoadingCards), findsNothing);
      expect(tester.takeException(), isNull);
      await teardownState(tester, state);
    });

    testWidgets('a failed report load offers a retry that really reloads', (
      tester,
    ) async {
      final session = FakeReportSession(); // no fixture → ServiceUnavailable
      final state = stateWith(session);
      await tester.pumpWidget(
        screenHost(state, const CollectionReportScreen()),
      );
      await settle(tester);
      expect(
        find.text(
          'Your ISP has not connected this service yet. Please try again later.',
        ),
        findsOneWidget,
      );
      expect(find.text('Retry'), findsOneWidget);
      expect(session.loads[IspReportKind.collection], 1);

      await tester.tap(find.text('Retry'));
      await settle(tester, 4);
      expect(session.loads[IspReportKind.collection], 2);
      expect(find.text('Retry'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await teardownState(tester, state);
    });

    testWidgets('an empty range renders honest empties, never a fake chart', (
      tester,
    ) async {
      final session = FakeReportSession()..collection = _emptyCollection;
      final state = stateWith(session);
      await tester.pumpWidget(
        screenHost(state, const CollectionReportScreen()),
      );
      await settle(tester);

      expect(
        find.text('No payments were received in this range.'),
        findsOneWidget,
      );
      expect(find.text('Payments (0)'), findsOneWidget);
      // With zero methods and a single (absent) day there is nothing to
      // chart — the sections are omitted, not rendered as zeros.
      expect(find.text('Cash vs Online'), findsNothing);
      expect(find.text('By Method'), findsNothing);
      expect(find.text('Daily Trend'), findsNothing);
      expect(find.text('By Staff'), findsNothing);
      expect(tester.takeException(), isNull);
      await teardownState(tester, state);
    });

    testWidgets('employee without staff.view never sees staff breakdowns', (
      tester,
    ) async {
      final session =
          FakeReportSession(
              context: ispStaffContext(
                permissions: const [
                  'reports.view',
                  'billing.view',
                  'payments.view',
                ],
              ),
            )
            ..collection = _collection
            ..billing = _billing
            ..payment = _payment;
      final state = stateWith(session);

      await tester.pumpWidget(
        screenHost(state, const CollectionReportScreen()),
      );
      await settle(tester);
      expect(find.text('Invoices In Range'), findsOneWidget);
      expect(find.text('By Staff'), findsNothing);
      await teardownState(tester, state);

      final paymentSession = FakeReportSession(
        context: ispStaffContext(
          permissions: const ['reports.view', 'payments.view'],
        ),
      )..payment = _payment;
      final paymentState = stateWith(paymentSession);
      await tester.pumpWidget(
        screenHost(paymentState, const PaymentReportScreen()),
      );
      await settle(tester);
      expect(find.text('By Collector'), findsNothing);
      await teardownState(tester, paymentState);
    });

    testWidgets('the very same employee WITH staff.view sees the breakdown', (
      tester,
    ) async {
      final session = FakeReportSession(
        context: ispStaffContext(
          permissions: const ['reports.view', 'payments.view', 'staff.view'],
        ),
      )..payment = _payment;
      final state = stateWith(session);
      await tester.pumpWidget(screenHost(state, const PaymentReportScreen()));
      await settle(tester);
      expect(find.text('By Collector'), findsOneWidget);
      expect(find.text('Ops Admin'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await teardownState(tester, state);
    });

    testWidgets('the full report screen fits a 320 px phone', (tester) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final session = FakeReportSession()
        ..collection = _collection
        ..billing = _billing
        ..payment = _payment;
      final state = stateWith(session);
      await tester.pumpWidget(
        screenHost(state, const CollectionReportScreen()),
      );
      await settle(tester, 4);
      expect(find.text('Cash vs Online'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await teardownState(tester, state);
    });
  });

  // -------------------------------------------------------------------------
  // 16.5 — Super Admin platform Reports screen.
  // -------------------------------------------------------------------------
  group('16.5 platform reports screen', () {
    testWidgets('renders overview metrics and the automation exception list', (
      tester,
    ) async {
      final session = FakeReportSession(context: superAdminContext())
        ..platform = platformFixture();
      final state = stateWith(session);
      await tester.pumpWidget(screenHost(state, const PlatformReportsScreen()));
      await settle(tester);

      expect(find.text('Overview'), findsOneWidget);
      expect(find.text('Total ISP tenants'), findsOneWidget);
      expect(find.text('12'), findsWidgets);
      expect(find.text('Monthly recurring value'), findsOneWidget);
      expect(find.text('৳ 48000'), findsOneWidget);

      expect(find.text('Automation Health'), findsOneWidget);
      expect(find.text('Tenants Checked'), findsOneWidget);
      expect(find.text('Need Attention'), findsOneWidget);
      expect(find.text('Fixture ISP'), findsOneWidget);
      expect(find.text('Healthy ISP'), findsNothing); // exceptions only
      expect(find.text('2 failed'), findsOneWidget);
      expect(find.text('1 pending'), findsOneWidget);

      expect(
        find.text('Platform-wide aggregates — no tenant data.'),
        findsOneWidget,
      );
      expect(session.platformLoads, 1);
      expect(tester.takeException(), isNull);
      await teardownState(tester, state);
    });

    testWidgets('an unavailable health RPC omits the section, keeps metrics', (
      tester,
    ) async {
      final overview = PlatformReportOverview(
        metrics: platformFixture().metrics,
        automation: null,
      );
      final session = FakeReportSession(context: superAdminContext())
        ..platform = overview;
      final state = stateWith(session);
      await tester.pumpWidget(screenHost(state, const PlatformReportsScreen()));
      await settle(tester);

      expect(find.text('Total ISP tenants'), findsOneWidget);
      expect(find.text('Automation Health'), findsNothing);
      expect(find.text('No report data is available yet.'), findsNothing);
      expect(tester.takeException(), isNull);
      await teardownState(tester, state);
    });

    testWidgets(
      'platform staff without reports.view is denied with zero calls',
      (tester) async {
        final session = FakeReportSession(
          context: superAdminStaffContext(permissions: const ['tenants.view']),
        )..platform = platformFixture();
        final state = stateWith(session);
        await tester.pumpWidget(
          screenHost(state, const PlatformReportsScreen()),
        );
        await settle(tester);

        expect(
          find.text('You do not have permission to view platform reports.'),
          findsOneWidget,
        );
        expect(session.platformLoads, 0);
        expect(find.text('Total ISP tenants'), findsNothing);
        expect(tester.takeException(), isNull);
        await teardownState(tester, state);
      },
    );
  });

  group('16.6 platform dashboard', () {
    testWidgets('Super Admin sees only mapped backend metrics and alerts', (
      tester,
    ) async {
      final session = FakeReportSession(context: superAdminContext())
        ..platform = platformFixture();
      final state = stateWith(session);
      await tester.pumpWidget(
        screenHost(state, const PlatformDashboardScreen()),
      );
      await tester.pumpAndSettle();

      expect(find.text('Total ISP tenants'), findsOneWidget);
      expect(find.text('12'), findsOneWidget);
      expect(find.text('Monthly recurring value'), findsOneWidget);
      expect(
        find.text('48,000'),
        findsNothing,
      ); // No client-side money inference.
      expect(find.text('Fixture ISP'), findsOneWidget);
      expect(find.text('2 failed'), findsOneWidget);
      expect(session.platformLoads, 1);
      expect(find.text('Recent registrations'), findsNothing);
      state.dispose();
    });

    testWidgets('ISP role is denied before platform data load', (tester) async {
      final session = FakeReportSession(context: ispAdminContext())
        ..platform = platformFixture();
      final state = stateWith(session);
      await tester.pumpWidget(
        screenHost(state, const PlatformDashboardScreen()),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('You do not have permission to view the platform dashboard.'),
        findsOneWidget,
      );
      expect(session.platformLoads, 0);
      state.dispose();
    });

    testWidgets('unavailable data has a clear retry state, never zero tiles', (
      tester,
    ) async {
      final session = FakeReportSession(context: superAdminContext());
      final state = stateWith(session);
      await tester.pumpWidget(
        screenHost(state, const PlatformDashboardScreen()),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('not connected'), findsOneWidget);
      expect(find.text('0'), findsNothing);
      expect(find.text('Retry'), findsOneWidget);
      state.dispose();
    });

    testWidgets('loading and backend error states are presented', (
      tester,
    ) async {
      final session = FakeReportSession(context: superAdminContext())
        ..platform = platformFixture()
        ..gate = Completer<void>();
      final state = stateWith(session);
      await tester.pumpWidget(
        screenHost(state, const PlatformDashboardScreen()),
      );
      await tester.pump();
      expect(find.byType(LinearProgressIndicator), findsOneWidget);

      session.gate!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Total ISP tenants'), findsOneWidget);
      state.dispose();
    });

    testWidgets('dashboard tiles fit narrow phone layouts', (tester) async {
      tester.view.physicalSize = const Size(320, 700);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final session = FakeReportSession(context: superAdminContext())
        ..platform = platformFixture();
      final state = stateWith(session);
      await tester.pumpWidget(
        screenHost(state, const PlatformDashboardScreen()),
      );
      await tester.pumpAndSettle();

      expect(find.text('Total ISP tenants'), findsOneWidget);
      expect(tester.takeException(), isNull);
      state.dispose();
    });

    testWidgets('retry clears cached platform dashboard failure', (
      tester,
    ) async {
      final session = FakeReportSession(context: superAdminContext());
      final state = stateWith(session);
      await tester.pumpWidget(
        screenHost(state, const PlatformDashboardScreen()),
      );
      await tester.pumpAndSettle();
      expect(find.text('Retry'), findsOneWidget);
      expect(session.platformLoads, 1);

      session.platform = platformFixture();
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();

      expect(session.platformLoads, 2);
      expect(find.text('Total ISP tenants'), findsOneWidget);
      state.dispose();
    });

    test('role change invalidates cached platform dashboard data', () async {
      final session = FakeReportSession(context: superAdminContext())
        ..platform = platformFixture();
      final state = stateWith(session);
      await state.loadPlatformReportOverview();
      session.updateContext(superAdminStaffContext());
      await state.loadPlatformReportOverview();
      expect(session.platformLoads, 2);
      state.dispose();
    });
  });
}
