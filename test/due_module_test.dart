import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:apace_isp/core/models/isp_billing.dart';
import 'package:apace_isp/core/models/isp_customers.dart';
import 'package:apace_isp/core/models/isp_due.dart';
import 'package:apace_isp/core/models/tenant.dart';
import 'package:apace_isp/core/models/user_context.dart';
import 'package:apace_isp/core/services/app_state.dart';
import 'package:apace_isp/core/services/portal_service.dart';
import 'package:apace_isp/core/services/snapshot_repository.dart';
import 'package:apace_isp/core/services/tenant_session.dart';
import 'package:apace_isp/features/billing/isp_invoice_detail_screen.dart';
import 'package:apace_isp/features/customers/customer_detail_screen.dart';
import 'package:apace_isp/features/due/isp_due_screen.dart';
import 'package:apace_isp/navigation/app_navigation.dart';
import 'package:apace_isp/navigation/route_guard.dart';

// Shared fixtures: the mock Supabase harness (phase-6), the bills-row and
// date helpers (billing), the customer row fixture and the constructed
// context builders + AppScope host (navigation). No production credentials.
import 'billing_module_test.dart' show billRow, isoDate;
import 'customers_module_test.dart' show customerRow;
import 'navigation_test.dart';
import 'phase6_test.dart';

/// Session stub serving constructed due pages — no live credentials and no
/// real timers, so widget tests stay fake-async safe.
class FakeDueSession extends UnconnectedPortalService
    implements TenantSession {
  FakeDueSession({
    UserContext? context,
    this.duesLoader,
    this.customerDetailLoader,
  }) : _context = context ?? ispAdminContext();

  final Future<IspDuePage> Function(IspDueQuery query)? duesLoader;
  final Future<IspCustomerDetail> Function(String customerId)?
  customerDetailLoader;
  final queries = <IspDueQuery>[];
  final customerDetailIds = <String>[];
  final UserContext? _context;

  @override
  UserContext? get userContext => _context;
  @override
  TenantConfig? get tenant => null;
  @override
  Map<String, dynamic> get platformBranding => const {'app_name': 'Fixture ISP'};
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
  Future<IspDuePage> loadIspDues(IspDueQuery query) {
    queries.add(query);
    final loader = duesLoader;
    if (loader == null) {
      return Future<IspDuePage>.error(const ServiceUnavailable());
    }
    return loader(query);
  }

  @override
  Future<IspCustomerDetail> loadIspCustomerDetail(String customerId) {
    customerDetailIds.add(customerId);
    final loader = customerDetailLoader;
    if (loader == null) {
      return Future<IspCustomerDetail>.error(const ServiceUnavailable());
    }
    return loader(customerId);
  }
}

/// Calendar date [days] from today (negative = the past), as the backend
/// stores `due_date`.
String dateFromToday(int days) {
  final now = DateTime.now();
  return isoDate(DateTime(now.year, now.month, now.day + days));
}

/// Calendar day [days] from today as a DateTime (negative = the past).
DateTime dayFromToday(int days) {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day + days);
}

IspDueItem dueItem({
  String invoiceId = 'inv-1',
  String customerId = 'c1',
  num invoiceTotal = 500,
  num paidAmount = 200,
  String rawStatus = 'partial',
  DateTime? dueDate,
  String? customerName = 'Alice Rahman',
  String? customerPhone = '01711000111',
  String? customerStatus = 'active',
  String? packageName = 'Starter 10',
}) => IspDueItem(
  invoiceId: invoiceId,
  customerId: customerId,
  invoiceTotal: invoiceTotal,
  paidAmount: paidAmount,
  rawStatus: rawStatus,
  dueDate: dueDate ?? dayFromToday(-12),
  customerName: customerName,
  customerPhone: customerPhone,
  customerStatus: customerStatus,
  packageName: packageName,
);

IspDuePage duePage({List<IspDueItem>? items, bool hasMore = false}) =>
    IspDuePage(items: items ?? [dueItem()], offset: 0, hasMore: hasMore);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  // ---------------------------------------------------------------------
  // Access & security (spec items 1–7).
  // ---------------------------------------------------------------------
  test('1. ISP Admin with a valid tenant can load the Due workspace', () async {
    final h =
        Harness()
          ..role = 'isp_admin'
          ..customerRows = [
            customerRow('c1', name: 'Alice Rahman', phone: '01711'),
            customerRow('c2', name: 'Sabbir Ahmed', phone: '01722'),
          ]
          ..billRows = [
            billRow(
              'b1',
              customerId: 'c1',
              amount: 500,
              paid: 200,
              status: 'partial',
              dueDate: dateFromToday(-1),
            ),
            // Settled invoice: never part of the due workspace.
            billRow(
              'b2',
              customerId: 'c2',
              amount: 300,
              paid: 300,
              status: 'paid',
              dueDate: '2099-12-20',
            ),
          ];
    await h.login();
    expect(
      RouteGuard.decideById(h.api.userContext, 'tenant.due').allowed,
      isTrue,
    );
    expect(allowedIds(h.api.userContext), contains('tenant.due'));

    final page = await h.api.loadIspDues(const IspDueQuery());
    expect(page.items, hasLength(1));
    expect(page.hasMore, isFalse);

    final item = page.items.single;
    expect(item.invoiceId, 'b1');
    expect(item.customerName, 'Alice Rahman');
    expect(item.customerPhone, '01711');
    expect(item.customerStatus, 'active');
    expect(item.invoiceTotal, 500);
    expect(item.paidAmount, 200);
    expect(item.remainingDue, 300);
    expect(item.daysOverdue, 1);
    expect(item.bucket().label, '1–6 days overdue');
    expect(item.statusLabel(), 'Overdue');

    // Priority ordering: oldest obligation first (server-side), undated
    // invoices last — never sorted by an invented due date.
    final read = h.requests.where((r) => r.url.path.endsWith('/bills')).last;
    expect(read.url.queryParameters['order'], 'due_date.asc.nullslast');
    await h.client.dispose();
  });

  test('2. ISP Employee with billing.view can access the workspace', () async {
    final h =
        Harness()
          ..role = 'isp_employee'
          ..permissions = const ['billing.view'];
    await h.login();
    final context = h.api.userContext!;
    expect(context.can('billing.view'), isTrue);
    expect(RouteGuard.decideById(context, 'tenant.due').allowed, isTrue);
    expect(allowedIds(context), contains('tenant.due'));

    final page = await h.api.loadIspDues(const IspDueQuery());
    // The default fixture bill still owes 100.25 − 25.10 and is due far in
    // the future: it belongs to the due workspace, but is not overdue.
    expect(page.items, hasLength(1));
    expect(page.items.single.invoiceTotal, 100.25);
    expect(page.items.single.paidAmount, 25.10);
    expect(page.items.single.daysOverdue, isNull);
    await h.client.dispose();
  });

  test('3. ISP Employee without the permission is denied', () async {
    final h = Harness()..role = 'isp_employee'; // backend grants nothing
    await h.login();
    final context = h.api.userContext!;
    expect(
      RouteGuard.decideById(context, 'tenant.due').denial,
      AccessDenial.missingPermission,
    );
    expect(allowedIds(context), isNot(contains('tenant.due')));
    final before = h.requests.length;
    await expectLater(
      h.api.loadIspDues(const IspDueQuery()),
      throwsA(
        isA<PortalFailure>().having(
          (e) => e.message,
          'message',
          contains('permission'),
        ),
      ),
    );
    expect(h.requests.length, before); // zero backend requests
    await h.client.dispose();
  });

  test('4. Customer cannot access the tenant Due workspace', () async {
    final h = Harness(); // fixture role: customer
    await h.login();
    expect(
      RouteGuard.decideById(h.api.userContext, 'tenant.due').denial,
      AccessDenial.missingRole,
    );
    expect(RoleNavigationConfig.allowedFor(h.api.userContext), isEmpty);
    final before = h.requests.length;
    await expectLater(
      h.api.loadIspDues(const IspDueQuery()),
      throwsA(isA<PortalFailure>()),
    );
    expect(h.requests.length, before); // fail closed before any query
    expect(h.requests.where((r) => r.url.path.endsWith('/bills')), isEmpty);
    await h.client.dispose();
  });

  test('5. Missing tenant fails closed with zero due/backend calls', () async {
    final h =
        Harness()
          ..role = 'isp_admin'
          ..omitTenant = true;
    await h.api.discover('ISPA');
    await expectLater(
      h.api.authenticate('customer@example.test', 'password'),
      throwsA(isA<PortalFailure>()),
    );
    expect(h.api.userContext, isNull);
    expect(h.requests.where((r) => r.url.path.endsWith('/bills')), isEmpty);
    await h.client.dispose();
  });

  test('6. Disabled billing feature prevents access and data calls', () async {
    // Route level: the disabled plan feature closes the route.
    final context = ispAdminContext(features: {
      ...allFeatures,
      'billing': false,
    });
    expect(
      RouteGuard.decideById(context, 'tenant.due').denial,
      AccessDenial.missingFeature,
    );
    expect(allowedIds(context), isNot(contains('tenant.due')));
    // Service level: the load fails before any backend data request.
    final h = Harness()..role = 'isp_admin';
    h.featureFlags['billing'] = false;
    await h.login();
    await expectLater(
      h.api.loadIspDues(const IspDueQuery()),
      throwsA(isA<PortalFailure>()),
    );
    // The guard's membership re-check may run, but no billing DATA table
    // is ever touched when the plan feature is disabled.
    expect(
      h.requests.where(
        (r) => ['bills', 'customers', 'packages'].any(
          (t) => r.url.path.endsWith('/$t'),
        ),
      ),
      isEmpty,
    );
    await h.client.dispose();
  });

  test('7. Due, customer and package queries are all tenant-pinned', () async {
    final h =
        Harness()
          ..role = 'isp_admin'
          ..customerRows = [
            customerRow('c1', name: 'Alice Rahman', packageId: 'pkg-1'),
          ]
          ..packageRows = [
            {
              'id': 'pkg-1',
              'name': 'Starter 10',
              'monthly_price': 500,
              'download_speed': 10,
              'upload_speed': 5,
              'tenant_id': tenantId,
            },
          ]
          ..billRows = [billRow('b1', customerId: 'c1', status: 'partial')];
    await h.login();
    final page = await h.api.loadIspDues(const IspDueQuery());
    expect(page.items, hasLength(1));
    // One batched customer read + one batched package read (no N+1).
    expect(
      h.requests.where((r) => r.url.path.endsWith('/customers')),
      hasLength(1),
    );
    expect(
      h.requests.where((r) => r.url.path.endsWith('/packages')),
      hasLength(1),
    );
    expect(page.items.single.packageName, 'Starter 10');

    final reads =
        h.requests
            .where(
              (r) => ['bills', 'customers', 'packages'].any(
                (t) => r.url.path.endsWith('/$t'),
              ),
            )
            .toList();
    expect(reads, isNotEmpty);
    for (final read in reads) {
      expect(
        read.url.queryParameters['tenant_id'],
        'eq.$tenantId',
        reason: read.url.path,
      );
    }
    await h.client.dispose();
  });

  // ---------------------------------------------------------------------
  // Money & overdue rules (spec items 8–16, 11b) — centralized in
  // IspInvoiceStatus / IspDueItem, never widget-side maths.
  // ---------------------------------------------------------------------
  test('8. Fully paid invoice is excluded from outstanding due', () async {
    final h =
        Harness()
          ..role = 'isp_admin'
          ..customerRows = [customerRow('c1', name: 'Alice Rahman')]
          ..billRows = [
            billRow(
              'b1',
              amount: 100,
              paid: 100,
              status: 'paid',
              dueDate: dateFromToday(-3),
            ),
            billRow(
              'b2',
              amount: 80,
              paid: 0,
              status: 'unpaid',
              dueDate: dateFromToday(-3),
            ),
          ];
    await h.login();
    final page = await h.api.loadIspDues(const IspDueQuery());
    expect(page.items.map((i) => i.invoiceId), ['b2']);
    // Settled and non-collectible invoices never even reach the client.
    final read = h.requests.where((r) => r.url.path.endsWith('/bills')).last;
    expect(
      read.url.queryParameters['status'],
      'not.in.("paid","waived","cancelled","canceled","void")',
    );
    // The summary never counts a settled invoice either.
    final summary = IspDueSummary.of([
      dueItem(
        invoiceId: 'settled',
        invoiceTotal: 100,
        paidAmount: 100,
        rawStatus: 'paid',
      ),
      dueItem(invoiceId: 'b2', invoiceTotal: 80, paidAmount: 0),
    ]);
    expect(summary.outstanding, 80);
    await h.client.dispose();
  });

  test('9. Partially paid invoice shows the correct remaining due', () async {
    final h =
        Harness()
          ..role = 'isp_admin'
          ..customerRows = [customerRow('c1', name: 'Alice Rahman')]
          ..billRows = [
            billRow(
              'b1',
              amount: 500,
              paid: 200,
              status: 'partial',
              dueDate: dateFromToday(-2),
            ),
          ];
    await h.login();
    final page = await h.api.loadIspDues(const IspDueQuery());
    final item = page.items.single;
    expect(item.remainingDue, 300); // authoritative columns, computed once
    expect(item.statusLabel(), 'Overdue'); // past due and still owing
    // Overpayment never goes negative.
    expect(
      dueItem(invoiceTotal: 100, paidAmount: 150).remainingDue,
      0,
    );
    await h.client.dispose();
  });

  test('10. Future unpaid invoice is due but not overdue', () async {
    final h =
        Harness()
          ..role = 'isp_admin'
          ..customerRows = [customerRow('c1', name: 'Alice Rahman')]
          ..billRows = [
            billRow(
              'b1',
              amount: 100,
              paid: 0,
              status: 'unpaid',
              dueDate: dateFromToday(9),
            ),
          ];
    await h.login();
    final page = await h.api.loadIspDues(const IspDueQuery());
    final item = page.items.single;
    expect(item.remainingDue, 100);
    expect(item.daysOverdue, isNull); // no positive overdue days
    expect(item.isOverdue, isFalse);
    expect(item.bucket().label, 'Due in future');
    expect(item.statusLabel(), 'Unpaid');
    await h.client.dispose();
  });

  test('11. Due-today invoice is categorized as due today', () async {
    final h =
        Harness()
          ..role = 'isp_admin'
          ..customerRows = [customerRow('c1', name: 'Alice Rahman')]
          ..billRows = [
            billRow(
              'b1',
              amount: 100,
              paid: 0,
              status: 'unpaid',
              dueDate: dateFromToday(0),
            ),
          ];
    await h.login();
    final page = await h.api.loadIspDues(
      const IspDueQuery(filter: IspDueFilter.dueToday),
    );
    final item = page.items.single;
    expect(item.bucket().label, 'Due today');
    expect(item.daysOverdue, isNull); // still in grace on the due day
    expect(item.isOverdue, isFalse);
    expect(item.statusLabel(), 'Unpaid');
    final read = h.requests.where((r) => r.url.path.endsWith('/bills')).last;
    expect(read.url.queryParameters['due_date'], 'eq.${dateFromToday(0)}');
    await h.client.dispose();
  });

  test('12. One-day overdue calculation is correct', () async {
    final h =
        Harness()
          ..role = 'isp_admin'
          ..customerRows = [customerRow('c1', name: 'Alice Rahman')]
          ..billRows = [
            billRow(
              'b1',
              amount: 100,
              paid: 40,
              status: 'partial',
              dueDate: dateFromToday(-1),
            ),
          ];
    await h.login();
    final page = await h.api.loadIspDues(
      const IspDueQuery(filter: IspDueFilter.overdue),
    );
    final item = page.items.single;
    expect(item.daysOverdue, 1);
    expect(item.bucket().label, '1–6 days overdue');
    expect(item.statusLabel(), 'Overdue');
    final read = h.requests.where((r) => r.url.path.endsWith('/bills')).last;
    expect(read.url.queryParameters['due_date'], 'lt.${dateFromToday(0)}');
    await h.client.dispose();
  });

  test('13. 7+ days overdue filter keeps only 7+ day items', () async {
    final h =
        Harness()
          ..role = 'isp_admin'
          ..customerRows = [customerRow('c1', name: 'Alice Rahman')]
          ..billRows = [
            billRow('old', amount: 100, dueDate: dateFromToday(-10)),
            billRow('mid', amount: 50, dueDate: dateFromToday(-3)),
            billRow('fresh', amount: 30, dueDate: dateFromToday(0)),
            billRow('future', amount: 20, dueDate: dateFromToday(5)),
          ];
    await h.login();
    final page = await h.api.loadIspDues(
      const IspDueQuery(filter: IspDueFilter.over7),
    );
    expect(page.items.map((i) => i.invoiceId), ['old']);
    expect(page.items.single.daysOverdue, 10);
    expect(page.items.single.bucket().label, '7–29 days overdue');
    // Server bound: due_date <= today − 7 (strict `lt.` on today − 6).
    final read = h.requests.where((r) => r.url.path.endsWith('/bills')).last;
    expect(
      read.url.queryParameters['due_date'],
      'lt.${dateFromToday(-6)}',
    );
    await h.client.dispose();
  });

  test('14. 30+ days overdue filter keeps only 30+ day items', () async {
    final h =
        Harness()
          ..role = 'isp_admin'
          ..customerRows = [customerRow('c1', name: 'Alice Rahman')]
          ..billRows = [
            billRow('ancient', amount: 100, dueDate: dateFromToday(-45)),
            billRow('old', amount: 50, dueDate: dateFromToday(-10)),
            billRow('recent', amount: 30, dueDate: dateFromToday(-2)),
          ];
    await h.login();
    final page = await h.api.loadIspDues(
      const IspDueQuery(filter: IspDueFilter.over30),
    );
    expect(page.items.map((i) => i.invoiceId), ['ancient']);
    expect(page.items.single.daysOverdue, 45);
    expect(page.items.single.bucket().label, '30+ days overdue');
    final read = h.requests.where((r) => r.url.path.endsWith('/bills')).last;
    expect(
      read.url.queryParameters['due_date'],
      'lt.${dateFromToday(-29)}',
    );
    await h.client.dispose();
  });

  test('15. Cancelled and void invoices are excluded', () async {
    final h =
        Harness()
          ..role = 'isp_admin'
          ..customerRows = [customerRow('c1', name: 'Alice Rahman')]
          ..billRows = [
            billRow('gone', amount: 100, status: 'cancelled', dueDate: dateFromToday(-5)),
            billRow('voided', amount: 90, status: 'void', dueDate: dateFromToday(-5)),
            billRow('kept', amount: 70, status: 'unpaid', dueDate: dateFromToday(-5)),
          ];
    await h.login();
    final page = await h.api.loadIspDues(
      const IspDueQuery(filter: IspDueFilter.overdue),
    );
    expect(page.items.map((i) => i.invoiceId), ['kept']);
    await h.client.dispose();
  });

  test('16. Unknown invoice status is never treated as paid', () async {
    final h =
        Harness()
          ..role = 'isp_admin'
          ..customerRows = [customerRow('c1', name: 'Alice Rahman')]
          ..billRows = [
            billRow(
              'odd',
              amount: 100,
              paid: 40,
              status: 'mystery_status',
              dueDate: dateFromToday(-4),
            ),
          ];
    await h.login();
    final page = await h.api.loadIspDues(const IspDueQuery());
    final item = page.items.single;
    expect(item.remainingDue, 60); // amounts are authoritative
    expect(item.statusLabel(), 'Other'); // never displayed as Paid
    expect(item.statusLabel(), isNot('Paid'));
    expect(item.daysOverdue, 4);
    await h.client.dispose();
  });

  test('Days overdue is centralized and date-boundary safe', () {
    final now = DateTime(2026, 10, 7, 15, 30);
    int? days({num remaining = 60, DateTime? due, String raw = 'unpaid'}) =>
        IspInvoiceStatus.daysOverdue(
          rawStatus: raw,
          remaining: remaining,
          dueDate: due,
          now: now,
        );
    expect(days(due: DateTime(2026, 10, 6)), 1);
    expect(days(due: DateTime(2026, 10, 1)), 6);
    expect(days(due: DateTime(2026, 9, 7)), 30);
    // Due today is still in grace — never a positive overdue day.
    expect(days(due: DateTime(2026, 10, 7)), isNull);
    expect(days(due: DateTime(2026, 10, 20)), isNull);
    // Settled, non-collectible and undated invoices are never overdue.
    expect(days(remaining: 0, due: DateTime(2026, 10, 1)), isNull);
    expect(days(raw: 'cancelled', due: DateTime(2026, 10, 1)), isNull);
    expect(days(raw: 'void', due: DateTime(2026, 10, 1)), isNull);
    expect(days(due: null), isNull);
    // isOverdue is the same single rule.
    expect(
      IspInvoiceStatus.isOverdue(
        rawStatus: 'unpaid',
        remaining: 60,
        dueDate: DateTime(2026, 10, 6),
        now: now,
      ),
      isTrue,
    );
    expect(
      IspInvoiceStatus.isOverdue(
        rawStatus: 'unpaid',
        remaining: 60,
        dueDate: DateTime(2026, 10, 7),
        now: now,
      ),
      isFalse,
    );
  });

  test('Summary KPIs are computed from the shown rows only', () {
    final summary = IspDueSummary.of([
      dueItem(
        invoiceId: 'i1',
        customerId: 'c1',
        invoiceTotal: 100,
        paidAmount: 40,
        dueDate: dayFromToday(-40),
      ), // 60 outstanding, 40+ days overdue
      dueItem(
        invoiceId: 'i2',
        customerId: 'c2',
        invoiceTotal: 80,
        paidAmount: 0,
        dueDate: dayFromToday(-10),
      ), // 80 outstanding, 7–29 days
      dueItem(
        invoiceId: 'i3',
        customerId: 'c1',
        invoiceTotal: 50,
        paidAmount: 0,
        dueDate: dayFromToday(0),
      ), // 50 due today, same customer as i1
    ]);
    expect(summary.count, 3);
    expect(summary.outstanding, 190);
    expect(summary.overdueAmount, 140); // i1 + i2
    expect(summary.dueTodayAmount, 50);
    expect(summary.over7Amount, 140);
    expect(summary.over30Amount, 60);
    expect(summary.customersWithDue, 2); // c1 counted once
    expect(summary.overdueCustomers, 2);
  });

  // ---------------------------------------------------------------------
  // Search (spec items 17–18).
  // ---------------------------------------------------------------------
  test('17. Customer search runs server-side through resolution', () async {
    final h =
        Harness()
          ..role = 'isp_admin'
          ..customerRows = [
            customerRow('c1', name: 'Alice Rahman', phone: '01711'),
            customerRow('c2', name: 'Sabbir Ahmed', phone: '01722'),
          ]
          ..billRows = [
            billRow('b1', customerId: 'c1', status: 'partial'),
            billRow('b2', customerId: 'c2', status: 'unpaid'),
          ];
    await h.login();
    final page = await h.api.loadIspDues(
      const IspDueQuery(search: "ali%,('"),
    );
    expect(page.items.map((i) => i.invoiceId), ['b1']);
    expect(page.items.single.customerName, 'Alice Rahman');

    final resolution = h.requests.firstWhere(
      (r) =>
          r.url.path.endsWith('/customers') &&
          r.url.queryParameters.containsKey('or'),
    );
    final orFilter = resolution.url.queryParameters['or']!;
    expect(orFilter, contains('name.ilike'));
    expect(orFilter, contains('%ali%'));
    expect(orFilter, isNot(contains("'")));
    // The bills read was narrowed by the resolved ids — no table scan.
    final billsRead = h.requests
        .where((r) => r.url.path.endsWith('/bills'))
        .last;
    expect(billsRead.url.queryParameters['customer_id'], 'in.("c1")');
    await h.client.dispose();
  });

  test('18. Invoice-number (uuid) search works', () async {
    const invoiceUuid = '55555555-5555-4555-8555-555555555555';
    final h =
        Harness()
          ..role = 'isp_admin'
          ..customerRows = [customerRow('c1', name: 'Alice Rahman')]
          ..billRows = [
            billRow(invoiceUuid, customerId: 'c1', status: 'partial'),
            billRow('b2', customerId: 'c1', status: 'unpaid'),
          ];
    await h.login();
    final page = await h.api.loadIspDues(
      const IspDueQuery(search: invoiceUuid),
    );
    expect(page.items.map((i) => i.invoiceId), [invoiceUuid]);
    final billsRead = h.requests
        .where((r) => r.url.path.endsWith('/bills'))
        .last;
    expect(
      billsRead.url.queryParameters['or'],
      contains('id.eq.$invoiceUuid'),
    );
    await h.client.dispose();
  });

  // ---------------------------------------------------------------------
  // Pagination (spec item 19).
  // ---------------------------------------------------------------------
  test('19. Pagination windows never duplicate due items', () async {
    final h =
        Harness()
          ..role = 'isp_admin'
          ..customerRows = [customerRow('c1', name: 'Alice Rahman')]
          ..billRows = [
            for (var i = 0; i < 8; i++)
              billRow(
                'b$i',
                customerId: 'c1',
                status: i.isEven ? 'partial' : 'unpaid',
                dueDate: dateFromToday(-(i + 1)),
              ),
          ];
    await h.login();
    final pageOne = await h.api.loadIspDues(const IspDueQuery(limit: 5));
    expect(pageOne.items, hasLength(5));
    expect(pageOne.hasMore, isTrue);

    final pageTwo = await h.api.loadIspDues(
      const IspDueQuery(offset: 5, limit: 5),
    );
    expect(pageTwo.items, hasLength(3));
    expect(pageTwo.hasMore, isFalse);

    final idsOne = {for (final item in pageOne.items) item.invoiceId};
    final idsTwo = {for (final item in pageTwo.items) item.invoiceId};
    expect(idsOne.intersection(idsTwo), isEmpty);
    expect({...idsOne, ...idsTwo}.length, 8);

    final secondRead = h.requests
        .where((r) => r.url.path.endsWith('/bills'))
        .last;
    expect(secondRead.url.queryParameters['offset'], '5');
    expect(secondRead.url.queryParameters['limit'], '5');
    await h.client.dispose();
  });

  // ---------------------------------------------------------------------
  // Screen states (spec items 20–23, 26–28).
  // ---------------------------------------------------------------------
  testWidgets('20. Load more appends and pull-to-refresh resets to page 1', (
    tester,
  ) async {
    // A taller surface keeps the footer and appended rows onstage (the
    // workspace header with its KPI card is taller than a bare list).
    tester.view.physicalSize = const Size(800, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final session = FakeDueSession(
      duesLoader: (query) {
        if (query.offset == 0) {
          return Future.value(
            IspDuePage(
              items: [
                dueItem(invoiceId: 'b1', customerName: 'First Customer'),
                dueItem(invoiceId: 'b2', customerName: 'Second Customer'),
              ],
              offset: 0,
              hasMore: true,
            ),
          );
        }
        return Future.value(
          IspDuePage(
            items: [dueItem(invoiceId: 'b3', customerName: 'Third Customer')],
            offset: query.offset,
            hasMore: false,
          ),
        );
      },
    );
    final state = AppState(SnapshotRepository(), service: session);
    await tester.pumpWidget(host(state, const IspDueScreen()));
    await tester.pump();
    await tester.pump();
    expect(find.text('First Customer'), findsOneWidget);
    expect(find.text('Third Customer'), findsNothing);
    expect(session.queries.single.offset, 0);

    await tester.ensureVisible(find.text('Load more'));
    await tester.tap(find.text('Load more'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Third Customer'), findsOneWidget);
    expect(session.queries.last.offset, 2);

    await tester.fling(find.byType(ListView), const Offset(0, 320), 1000);
    await tester.pumpAndSettle();
    expect(session.queries.last.offset, 0); // restart at page 1
    expect(session.queries.last, session.queries.first); // same query, reloaded
    expect(find.text('Third Customer'), findsNothing);
    expect(find.text('First Customer'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('21. Empty "No outstanding dues" state renders', (
    tester,
  ) async {
    final session = FakeDueSession(
      duesLoader: (_) => Future.value(duePage(items: const [])),
    );
    final state = AppState(SnapshotRepository(), service: session);
    await tester.pumpWidget(host(state, const IspDueScreen()));
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('No outstanding dues'), findsOneWidget);
    expect(find.text('Showing 0 due invoices'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('22. Empty "No overdue accounts" state for the overdue filter', (
    tester,
  ) async {
    final session = FakeDueSession(
      duesLoader: (_) => Future.value(duePage(items: const [])),
    );
    final state = AppState(SnapshotRepository(), service: session);
    await tester.pumpWidget(host(state, const IspDueScreen()));
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('No outstanding dues'), findsOneWidget);

    await tester.tap(find.text('Overdue'));
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('No overdue accounts'), findsOneWidget);
    expect(session.queries.last.filter, IspDueFilter.overdue);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('23. Error state shows retry that reloads', (tester) async {
    // No loader: every load fails with ServiceUnavailable.
    final session = FakeDueSession();
    final state = AppState(SnapshotRepository(), service: session);
    await tester.pumpWidget(host(state, const IspDueScreen()));
    await tester.pump();
    await tester.pump();
    expect(
      find.text(
        'Your ISP has not connected this service yet. Please try again later.',
      ),
      findsOneWidget,
    );
    expect(find.text('Retry'), findsOneWidget);
    expect(session.queries, hasLength(1));

    await tester.tap(find.text('Retry'));
    await tester.pump();
    await tester.pump();
    expect(session.queries, hasLength(2)); // the retry really reloaded
    expect(find.text('Retry'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('24. Customer link opens the existing customer detail screen', (
    tester,
  ) async {
    final session = FakeDueSession(
      context: ispAdminContext(),
      duesLoader: (_) => Future.value(duePage()),
    );
    final state = AppState(SnapshotRepository(), service: session);
    await tester.pumpWidget(host(state, const IspDueScreen()));
    await tester.pump();
    await tester.pump();
    expect(find.text('Customer'), findsOneWidget);

    await tester.tap(find.text('Customer'));
    await tester.pumpAndSettle();
    expect(find.byType(CustomerDetailScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('25. Row opens the existing invoice detail screen', (
    tester,
  ) async {
    final session = FakeDueSession(
      context: ispAdminContext(),
      duesLoader: (_) => Future.value(duePage()),
    );
    final state = AppState(SnapshotRepository(), service: session);
    await tester.pumpWidget(host(state, const IspDueScreen()));
    await tester.pump();
    await tester.pump();
    expect(find.text('Alice Rahman'), findsOneWidget);

    await tester.tap(find.text('Alice Rahman'));
    await tester.pumpAndSettle();
    expect(find.byType(IspInvoiceDetailScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('26. View Payments appears only when the route is allowed', (
    tester,
  ) async {
    // Allowed: ISP admin holds payments.view + the payments feature.
    final allowed = FakeDueSession(
      context: ispAdminContext(),
      duesLoader: (_) => Future.value(duePage()),
    );
    final allowedState = AppState(SnapshotRepository(), service: allowed);
    await tester.pumpWidget(host(allowedState, const IspDueScreen()));
    await tester.pump();
    await tester.pump();
    expect(find.text('Payments'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    allowedState.dispose();

    // Denied: a staff member with billing.view but no payments.view.
    final denied = FakeDueSession(
      context: ispStaffContext(permissions: const ['billing.view']),
      duesLoader: (_) => Future.value(duePage()),
    );
    final deniedState = AppState(SnapshotRepository(), service: denied);
    await tester.pumpWidget(host(deniedState, const IspDueScreen()));
    await tester.pump();
    await tester.pump();
    expect(find.text('Payments'), findsNothing);
    expect(find.text('Customer'), findsNothing); // customers.view missing too
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    deniedState.dispose();
  });

  testWidgets('27. No payment mutation action is exposed', (tester) async {
    final session = FakeDueSession(
      context: ispAdminContext(),
      duesLoader: (_) => Future.value(duePage()),
    );
    final state = AppState(SnapshotRepository(), service: session);
    await tester.pumpWidget(host(state, const IspDueScreen()));
    await tester.pump();
    await tester.pump();
    for (final action in [
      'Record Payment',
      'Mark Paid',
      'Waive Due',
      'Change Invoice',
      'Suspend Customer',
      'Reconnect Customer',
      'Delete Invoice',
      'Refund',
    ]) {
      expect(find.text(action), findsNothing, reason: action);
    }
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('28. Narrow 320px layout has no horizontal overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final session = FakeDueSession(
      context: ispAdminContext(),
      duesLoader: (_) => Future.value(
        IspDuePage(
          items: [
            dueItem(
              invoiceId: 'bill-very-long-identifier-000001',
              invoiceTotal: 12345,
              paidAmount: 0,
              rawStatus: 'unpaid',
              customerName:
                  'Md. Abdul Rahman Chowdhury (Special Account Holder)',
              customerPhone: '01711000111',
              packageName: 'Enterprise Fibre 100 Mbps Dedicated Line',
              dueDate: dayFromToday(-30),
            ),
            dueItem(
              invoiceId: 'b2',
              customerId: 'c2',
              invoiceTotal: 999,
              paidAmount: 0,
              rawStatus: 'mystery_status',
              customerName: 'Second Customer',
              customerStatus: null,
              packageName: null,
              dueDate: dayFromToday(0),
            ),
          ],
          offset: 0,
          hasMore: false,
        ),
      ),
    );
    final state = AppState(SnapshotRepository(), service: session);
    await tester.pumpWidget(host(state, const IspDueScreen()));
    await tester.pump();
    await tester.pump();
    expect(find.text('Due Summary'), findsOneWidget);
    expect(find.text('Showing 2 due invoices'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });
}
