import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:apace_isp/core/models/isp_billing.dart';
import 'package:apace_isp/core/models/isp_customers.dart';
import 'package:apace_isp/core/models/models.dart';
import 'package:apace_isp/core/models/tenant.dart';
import 'package:apace_isp/core/models/user_context.dart';
import 'package:apace_isp/core/services/app_state.dart';
import 'package:apace_isp/core/services/portal_service.dart';
import 'package:apace_isp/core/services/snapshot_repository.dart';
import 'package:apace_isp/core/services/tenant_session.dart';
import 'package:apace_isp/core/widgets/components.dart';
import 'package:apace_isp/features/billing/isp_billing_screen.dart';
import 'package:apace_isp/features/billing/isp_invoice_detail_screen.dart';
import 'package:apace_isp/features/customers/customer_detail_screen.dart';
import 'package:apace_isp/navigation/app_navigation.dart';
import 'package:apace_isp/navigation/route_guard.dart';

// Shared fixtures: the mock Supabase harness (phase-6), the constructed
// context builders and the AppScope host (navigation). No production
// credentials anywhere.
import 'customers_module_test.dart' show customerRow;
import 'navigation_test.dart';
import 'phase6_test.dart';

/// Session stub serving constructed invoice pages/details — no live
/// credentials and no real timers, so widget tests stay fake-async safe.
class FakeBillingSession extends UnconnectedPortalService
    implements TenantSession {
  FakeBillingSession({
    UserContext? context,
    this.invoicesLoader,
    this.detailLoader,
    this.customerDetailLoader,
  }) : _context =
           context ??
           UserContext.resolve(
             rawRole: 'isp_admin',
             userId: 'user-1',
             tenantId: 'tenant-1',
           );

  final Future<IspInvoicePage> Function(IspInvoiceQuery query)?
  invoicesLoader;
  final Future<IspInvoiceDetail> Function(String invoiceId)? detailLoader;
  final Future<IspCustomerDetail> Function(String customerId)?
  customerDetailLoader;
  final queries = <IspInvoiceQuery>[];
  final detailIds = <String>[];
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
  Future<IspInvoicePage> loadIspInvoices(IspInvoiceQuery query) {
    queries.add(query);
    final loader = invoicesLoader;
    if (loader == null) {
      return Future<IspInvoicePage>.error(const ServiceUnavailable());
    }
    return loader(query);
  }

  @override
  Future<IspInvoiceDetail> loadIspInvoiceDetail(String invoiceId) {
    detailIds.add(invoiceId);
    final loader = detailLoader;
    if (loader == null) {
      return Future<IspInvoiceDetail>.error(const ServiceUnavailable());
    }
    return loader(invoiceId);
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

/// One backend `bills` row. [dueDate] is always a present key (null when
/// unset) so `eq`/`lt` date filters behave like real PostgREST, which never
/// returns rows whose filtered column is NULL.
Map<String, dynamic> billRow(
  String id, {
  String? customerId = 'c1',
  num amount = 100,
  num paid = 0,
  String status = 'unpaid',
  String billingMonth = '2026-09-01',
  String? dueDate = '2099-12-20',
  String tenant = tenantId,
}) => {
  'id': id,
  'tenant_id': tenant,
  'customer_id': customerId,
  'amount': amount,
  'paid': paid,
  'status': status,
  'billing_month': billingMonth,
  'due_date': dueDate,
};

String isoDate(DateTime value) =>
    '${value.year.toString().padLeft(4, '0')}-'
    '${value.month.toString().padLeft(2, '0')}-'
    '${value.day.toString().padLeft(2, '0')}';

IspInvoice invoice({
  String id = 'inv-1',
  String customerId = 'c1',
  num amount = 100,
  num paidAmount = 0,
  String rawStatus = 'unpaid',
  DateTime? billingMonth,
  DateTime? dueDate,
  String? customerName = 'Alice Rahman',
  String? customerPhone = '01711000111',
}) => IspInvoice(
  id: id,
  customerId: customerId,
  amount: amount,
  paidAmount: paidAmount,
  rawStatus: rawStatus,
  billingMonth: billingMonth ?? DateTime(2026, 9, 1),
  dueDate: dueDate ?? DateTime(2099, 12, 20),
  customerName: customerName,
  customerPhone: customerPhone,
);

IspInvoicePage invoicePage({
  List<IspInvoice>? invoices,
  int total = 1,
  bool hasMore = false,
}) => IspInvoicePage(
  invoices: invoices ?? [invoice()],
  total: total,
  offset: 0,
  hasMore: hasMore,
);

/// Detail fixture with long values in every slot (320 px coverage) and all
/// optional sections present.
IspInvoiceDetail sampleInvoiceDetail() => IspInvoiceDetail(
  invoice: invoice(
    id: 'bill-00000000-0000-4000-8000-000000000001',
    customerId: customerId,
    amount: 500,
    paidAmount: 200,
    rawStatus: 'partial',
    billingMonth: DateTime(2026, 9, 1),
    dueDate: DateTime(2099, 12, 20),
    customerName: 'Md. Abdul Rahman Chowdhury (Special Account Holder)',
    customerPhone: '01711000111',
  ),
  package: const Plan('Starter 10', 10, 5, 500, id: 'pkg-1'),
  recentPayments: [
    Payment(DateTime(2026, 9, 28), 200, 'bKash', status: 'Successful'),
  ],
);

IspCustomerDetail customerDetailFixture() => IspCustomerDetail(
  id: 'c-1',
  name: 'Alice Rahman',
  status: 'active',
  phone: '01711000111',
  outstandingDue: 60,
  latestBill: Invoice(
    'b1',
    DateTime(2026, 9, 1),
    500,
    false,
    status: 'Unpaid',
    due: DateTime(2099, 12, 20),
    paidAmount: 440,
  ),
  recentPayments: [
    Payment(DateTime(2026, 9, 28), 440, 'bKash', status: 'Successful'),
  ],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  // ---------------------------------------------------------------------
  // Access & security (spec items 1–6).
  // ---------------------------------------------------------------------
  test('1. ISP Admin with a valid tenant can load the invoice list', () async {
    final h =
        Harness()
          ..role = 'isp_admin'
          ..customerRows = [
            customerRow('c1', name: 'Alice Rahman', phone: '01711'),
            customerRow('c2', name: 'Sabbir Ahmed', phone: '01722'),
          ]
          ..billRows = [
            billRow('b1', customerId: 'c1', amount: 500, paid: 200, status: 'partial'),
            billRow('b2', customerId: 'c2', amount: 300, paid: 300, status: 'paid'),
          ];
    await h.login();
    expect(
      RouteGuard.decideById(h.api.userContext, 'tenant.billing').allowed,
      isTrue,
    );
    expect(allowedIds(h.api.userContext), contains('tenant.billing'));

    final page = await h.api.loadIspInvoices(const IspInvoiceQuery());
    expect(page.invoices, hasLength(2));
    expect(page.total, 2);
    expect(page.hasMore, isFalse);

    final partial = page.invoices.firstWhere((i) => i.id == 'b1');
    expect(partial.customerName, 'Alice Rahman');
    expect(partial.customerPhone, '01711');
    expect(partial.amount, 500);
    expect(partial.paidAmount, 200);
    expect(partial.remaining, 300);
    expect(partial.billingMonth, isNotNull);
    expect(partial.dueDate, isNotNull);
    expect(partial.statusLabel(), 'Partial'); // due in the far future
    final paid = page.invoices.firstWhere((i) => i.id == 'b2');
    expect(paid.remaining, 0);
    expect(paid.statusLabel(), 'Paid');
    await h.client.dispose();
  });

  test('2. ISP Employee with billing.view can load the list', () async {
    final h =
        Harness()
          ..role = 'isp_employee'
          ..permissions = const ['billing.view'];
    await h.login();
    final context = h.api.userContext!;
    expect(context.can('billing.view'), isTrue);
    expect(RouteGuard.decideById(context, 'tenant.billing').allowed, isTrue);
    expect(allowedIds(context), contains('tenant.billing'));

    final page = await h.api.loadIspInvoices(const IspInvoiceQuery());
    expect(page.invoices, hasLength(1));
    expect(page.total, 1);
    await h.client.dispose();
  });

  test('3. ISP Employee without the permission is denied', () async {
    final h = Harness()..role = 'isp_employee'; // backend grants nothing
    await h.login();
    final context = h.api.userContext!;
    expect(
      RouteGuard.decideById(context, 'tenant.billing').denial,
      AccessDenial.missingPermission,
    );
    expect(allowedIds(context), isNot(contains('tenant.billing')));
    final before = h.requests.length;
    await expectLater(
      h.api.loadIspInvoices(const IspInvoiceQuery()),
      throwsA(
        isA<PortalFailure>().having(
          (e) => e.message,
          'message',
          contains('permission'),
        ),
      ),
    );
    await expectLater(
      h.api.loadIspInvoiceDetail('b1'),
      throwsA(isA<PortalFailure>()),
    );
    expect(h.requests.length, before); // zero backend requests
    await h.client.dispose();
  });

  test('4. Customer cannot access the admin Billing module', () async {
    final h = Harness(); // fixture role: customer
    await h.login();
    expect(
      RouteGuard.decideById(h.api.userContext, 'tenant.billing').denial,
      AccessDenial.missingRole,
    );
    expect(RoleNavigationConfig.allowedFor(h.api.userContext), isEmpty);
    final before = h.requests.length;
    await expectLater(
      h.api.loadIspInvoices(const IspInvoiceQuery()),
      throwsA(isA<PortalFailure>()),
    );
    await expectLater(
      h.api.loadIspInvoiceDetail('b1'),
      throwsA(isA<PortalFailure>()),
    );
    expect(h.requests.length, before); // fail closed before any query
    expect(h.requests.where((r) => r.url.path.endsWith('/bills')), isEmpty);
    await h.client.dispose();
  });

  test('5. Missing tenant fails closed with zero invoice requests', () async {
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

  test('6. List, detail and supporting queries are pinned to the tenant', () async {
    final h =
        Harness()
          ..role = 'isp_admin'
          ..customerRows = [
            customerRow('c1', name: 'Alice Rahman', packageId: 'pkg-1'),
            customerRow('c2', name: 'Sabbir Ahmed'),
          ]
          ..billRows = [
            billRow('b1', customerId: 'c1'),
            billRow('b2', customerId: 'c2'),
          ];
    await h.login();
    await h.api.loadIspInvoices(const IspInvoiceQuery());
    await h.api.loadIspInvoiceDetail('b1');

    final reads =
        h.requests
            .where(
              (r) => ['bills', 'customers', 'packages', 'payments'].any(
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
    // The detail read verifies id AND tenant together.
    final detailRead = reads
        .where(
          (r) =>
              r.url.path.endsWith('/bills') &&
              r.url.queryParameters.containsKey('id'),
        )
        .single;
    expect(detailRead.url.queryParameters['id'], 'eq.b1');
    expect(detailRead.url.queryParameters['tenant_id'], 'eq.$tenantId');
    await h.client.dispose();
  });

  // ---------------------------------------------------------------------
  // Search & filters (spec items 7–10, plus due-date filters).
  // ---------------------------------------------------------------------
  test('7. Search runs server-side through customer resolution', () async {
    final h =
        Harness()
          ..role = 'isp_admin'
          ..customerRows = [
            customerRow('c1', name: 'Alice Rahman', phone: '01711'),
            customerRow('c2', name: 'Sabbir Ahmed', phone: '01722'),
          ]
          ..billRows = [
            billRow('b1', customerId: 'c1'),
            billRow('b2', customerId: 'c2'),
          ];
    await h.login();
    final page = await h.api.loadIspInvoices(
      const IspInvoiceQuery(search: "ali%,('"),
    );
    expect(page.invoices, hasLength(1));
    expect(page.invoices.single.id, 'b1');
    expect(page.invoices.single.customerName, 'Alice Rahman');

    // The resolution ran in PostgREST with a sanitized `or()` payload…
    final resolution = h.requests.firstWhere(
      (r) =>
          r.url.path.endsWith('/customers') &&
          r.url.queryParameters.containsKey('or'),
    );
    final orFilter = resolution.url.queryParameters['or']!;
    expect(orFilter, contains('name.ilike'));
    expect(orFilter, contains('%ali%'));
    expect(orFilter, isNot(contains("'")));
    expect(orFilter, isNot(contains('%(')));
    // …and the invoices query was narrowed by the resolved ids — no
    // client-side scanning of an unbounded bills table.
    final billsRead = h.requests.where((r) => r.url.path.endsWith('/bills')).last;
    // postgrest quotes `inFilter` elements: `customer_id=in.("c1")`.
    expect(billsRead.url.queryParameters['customer_id'], 'in.("c1")');
    await h.client.dispose();
  });

  test('8. Paid filter pushes the real backend status down', () async {
    final h =
        Harness()
          ..role = 'isp_admin'
          ..billRows = [
            billRow('b1', status: 'paid', paid: 100),
            billRow('b2', status: 'partial', paid: 40),
            billRow('b3', status: 'unpaid'),
          ];
    await h.login();
    final page = await h.api.loadIspInvoices(
      const IspInvoiceQuery(filter: IspInvoiceFilter.paid),
    );
    expect(page.invoices.map((i) => i.id), ['b1']);
    expect(
      h.requests.where((r) => r.url.path.endsWith('/bills')).last.url
          .queryParameters['status'],
      'eq.paid',
    );
    await h.client.dispose();
  });

  test('9. Partial filter pushes the real backend status down', () async {
    final h =
        Harness()
          ..role = 'isp_admin'
          ..billRows = [
            billRow('b1', status: 'paid', paid: 100),
            billRow('b2', status: 'partial', paid: 40),
            billRow('b3', status: 'unpaid'),
          ];
    await h.login();
    final page = await h.api.loadIspInvoices(
      const IspInvoiceQuery(filter: IspInvoiceFilter.partial),
    );
    expect(page.invoices.map((i) => i.id), ['b2']);
    expect(
      h.requests.where((r) => r.url.path.endsWith('/bills')).last.url
          .queryParameters['status'],
      'eq.partial',
    );
    await h.client.dispose();
  });

  test('10. Unpaid filter pushes the real backend status down', () async {
    final h =
        Harness()
          ..role = 'isp_admin'
          ..billRows = [
            billRow('b1', status: 'paid', paid: 100),
            billRow('b2', status: 'partial', paid: 40),
            billRow('b3', status: 'unpaid'),
          ];
    await h.login();
    final page = await h.api.loadIspInvoices(
      const IspInvoiceQuery(filter: IspInvoiceFilter.unpaid),
    );
    expect(page.invoices.map((i) => i.id), ['b3']);
    expect(
      h.requests.where((r) => r.url.path.endsWith('/bills')).last.url
          .queryParameters['status'],
      'eq.unpaid',
    );
    await h.client.dispose();
  });

  test('Overdue filter pushes the due-date bound down and stays owing-only',
      () async {
    final h =
        Harness()
          ..role = 'isp_admin'
          ..billRows = [
            billRow('b1', status: 'unpaid', dueDate: '2000-01-10'),
            billRow('b2', status: 'unpaid', dueDate: '2099-12-20'),
            billRow('b3', status: 'cancelled', dueDate: '2000-01-10'),
          ];
    await h.login();
    final page = await h.api.loadIspInvoices(
      const IspInvoiceQuery(filter: IspInvoiceFilter.overdue),
    );
    // Past due + still owing + collectible: only b1. A future due date and
    // a cancelled invoice never qualify.
    expect(page.invoices.map((i) => i.id), ['b1']);
    expect(
      h.requests.where((r) => r.url.path.endsWith('/bills')).last.url
          .queryParameters['due_date'],
      startsWith('lt.'),
    );
    await h.client.dispose();
  });

  test('Due today filter keeps only owing invoices of today', () async {
    final today = isoDate(DateTime.now());
    final h =
        Harness()
          ..role = 'isp_admin'
          ..billRows = [
            billRow('b1', status: 'unpaid', dueDate: today),
            // Fully paid but due today: the backend date filter cannot see
            // remaining-due, so the bounded refine must drop it.
            billRow('b2', status: 'paid', paid: 100, dueDate: today),
            billRow('b3', status: 'unpaid', dueDate: '2099-12-20'),
          ];
    await h.login();
    final page = await h.api.loadIspInvoices(
      const IspInvoiceQuery(filter: IspInvoiceFilter.dueToday),
    );
    expect(page.invoices.map((i) => i.id), ['b1']);
    expect(
      h.requests.where((r) => r.url.path.endsWith('/bills')).last.url
          .queryParameters['due_date'],
      'eq.$today',
    );
    await h.client.dispose();
  });

  test('Customer scope narrows the invoice query (customer → billing)', () async {
    final h =
        Harness()
          ..role = 'isp_admin'
          ..billRows = [
            billRow('b1', customerId: 'c1'),
            billRow('b2', customerId: 'c2'),
          ];
    await h.login();
    final page = await h.api.loadIspInvoices(
      const IspInvoiceQuery(customerId: 'c2'),
    );
    expect(page.invoices.map((i) => i.id), ['b2']);
    expect(
      h.requests.where((r) => r.url.path.endsWith('/bills')).last.url
          .queryParameters['customer_id'],
      'eq.c2',
    );
    await h.client.dispose();
  });

  // ---------------------------------------------------------------------
  // Due/overdue/status calculations (spec items 11–16) — one centralized
  // source in IspInvoiceStatus, exercised directly.
  // ---------------------------------------------------------------------
  test('11. Overdue calculation works correctly', () {
    final now = DateTime(2026, 10, 7);
    final overdue = invoice(
      amount: 100,
      paidAmount: 40,
      rawStatus: 'unpaid',
      dueDate: DateTime(2000, 1, 10),
    );
    expect(overdue.remaining, 60);
    expect(overdue.isOverdue(now), isTrue);
    expect(overdue.statusLabel(now), 'Overdue');
    // Partial payment with a past due date is still overdue (and not
    // double-counted: remaining is computed once).
    expect(
      invoice(
        amount: 100,
        paidAmount: 40,
        rawStatus: 'partial',
        dueDate: DateTime(2000, 1, 10),
      ).statusLabel(DateTime(2026, 10, 7)),
      'Overdue',
    );
  });

  test('12. Future due date is not overdue', () {
    final now = DateTime(2026, 10, 7);
    final future = invoice(
      amount: 100,
      paidAmount: 0,
      rawStatus: 'unpaid',
      dueDate: DateTime(2099, 12, 20),
    );
    expect(future.isOverdue(now), isFalse);
    expect(future.statusLabel(now), 'Unpaid');
    // Due today itself is not overdue either (grace through the day).
    final today = DateTime(2026, 10, 7);
    expect(
      invoice(
        amount: 100,
        paidAmount: 0,
        rawStatus: 'unpaid',
        dueDate: DateTime(2026, 10, 7),
      ).isOverdue(today),
      isFalse,
    );
  });

  test('13. Fully paid invoice is not overdue', () {
    final now = DateTime(2026, 10, 7);
    final paid = invoice(
      amount: 100,
      paidAmount: 100,
      rawStatus: 'paid',
      dueDate: DateTime(2000, 1, 10),
    );
    expect(paid.remaining, 0);
    expect(paid.isOverdue(now), isFalse);
    expect(paid.statusLabel(now), 'Paid');
  });

  test('14. Cancelled/void/waived invoices are never overdue', () {
    final now = DateTime(2026, 10, 7);
    for (final (raw, expected) in [
      ('cancelled', 'Cancelled'),
      ('canceled', 'Cancelled'),
      ('void', 'Void'),
      ('waived', 'Waived'),
    ]) {
      final dead = invoice(
        amount: 100,
        paidAmount: 0,
        rawStatus: raw,
        dueDate: DateTime(2000, 1, 10),
      );
      expect(dead.isOverdue(now), isFalse, reason: raw);
      expect(dead.statusLabel(now), expected, reason: raw);
    }
  });

  test('15. Remaining due handles partial payments exactly once', () async {
    expect(invoice(amount: 100, paidAmount: 40).remaining, 60);
    expect(invoice(amount: 100, paidAmount: 0).remaining, 100);
    // Overpayment clamps at zero — the due can never go negative.
    expect(invoice(amount: 100, paidAmount: 150).remaining, 0);
    expect(invoice(amount: 100, paidAmount: 100).remaining, 0);

    // …and the service maps the authoritative columns straight through.
    final h =
        Harness()
          ..role = 'isp_admin'
          ..billRows = [
            billRow('b1', amount: 100, paid: 40, status: 'partial'),
          ];
    await h.login();
    final page = await h.api.loadIspInvoices(const IspInvoiceQuery());
    expect(page.invoices.single.remaining, 60);
    expect(page.invoices.single.statusLabel(), 'Partial');
    await h.client.dispose();
  });

  test('16. Summary totals never double-count payments', () {
    final summary = IspBillingSummary.of([
      invoice(id: 'b1', amount: 100, paidAmount: 40, rawStatus: 'partial'),
      invoice(id: 'b2', amount: 50, paidAmount: 50, rawStatus: 'paid'),
      invoice(
        id: 'b3',
        amount: 30,
        paidAmount: 0,
        rawStatus: 'unpaid',
        dueDate: DateTime(2000, 1, 1),
      ),
    ]);
    expect(summary.count, 3);
    expect(summary.billed, 180);
    expect(summary.collected, 90);
    expect(summary.outstanding, 90); // 60 + 0 + 30
    // Each paid taka reduces the outstanding exactly once.
    expect(summary.outstanding, summary.billed - summary.collected);
    expect(summary.overdueAmount, 30); // only b3 is past due and owing

    // Non-collectible rows never inflate the sums.
    final withVoid = IspBillingSummary.of([
      ...[
        invoice(id: 'b1', amount: 100, paidAmount: 40, rawStatus: 'partial'),
        invoice(id: 'b2', amount: 50, paidAmount: 50, rawStatus: 'paid'),
      ],
      invoice(id: 'b4', amount: 999, paidAmount: 0, rawStatus: 'void'),
    ]);
    expect(withVoid.billed, 150);
    expect(withVoid.collected, 90);
    expect(withVoid.outstanding, 60);
  });

  // ---------------------------------------------------------------------
  // Pagination (spec item 17).
  // ---------------------------------------------------------------------
  test('17. Pagination windows never duplicate invoices', () async {
    final h =
        Harness()
          ..role = 'isp_admin'
          ..billRows = [
            for (var i = 0; i < 8; i++)
              billRow(
                'b$i',
                customerId: 'c1',
                billingMonth:
                    '2026-09-${(8 - i).toString().padLeft(2, '0')}',
                status: i.isEven ? 'paid' : 'unpaid',
                paid: i.isEven ? 100 : 0,
              ),
          ];
    await h.login();
    final pageOne = await h.api.loadIspInvoices(
      const IspInvoiceQuery(limit: 5),
    );
    expect(pageOne.invoices, hasLength(5));
    expect(pageOne.total, 8);
    expect(pageOne.hasMore, isTrue);

    final pageTwo = await h.api.loadIspInvoices(
      const IspInvoiceQuery(offset: 5, limit: 5),
    );
    expect(pageTwo.invoices, hasLength(3));
    expect(pageTwo.hasMore, isFalse);

    final idsOne = {for (final i in pageOne.invoices) i.id};
    final idsTwo = {for (final i in pageTwo.invoices) i.id};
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
  // Screen states (spec items 18–20, 23b, 25).
  // ---------------------------------------------------------------------
  testWidgets('18. load-more appends and pull-to-refresh resets to page 1', (
    tester,
  ) async {
    final session = FakeBillingSession(
      invoicesLoader: (query) {
        if (query.offset == 0) {
          return Future.value(
            IspInvoicePage(
              invoices: [
                invoice(id: 'b1', customerName: 'First Customer'),
                invoice(id: 'b2', customerName: 'Second Customer'),
              ],
              total: 3,
              offset: 0,
              hasMore: true,
            ),
          );
        }
        return Future.value(
          IspInvoicePage(
            invoices: [invoice(id: 'b3', customerName: 'Third Customer')],
            total: 3,
            offset: query.offset,
            hasMore: false,
          ),
        );
      },
    );
    final state = AppState(SnapshotRepository(), service: session);
    await tester.pumpWidget(host(state, const IspBillingScreen()));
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
    expect(find.text('Third Customer'), findsNothing);
    expect(find.text('First Customer'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('19. Empty backend renders the empty state', (tester) async {
    final session = FakeBillingSession(
      invoicesLoader: (_) =>
          Future.value(invoicePage(invoices: const [], total: 0)),
    );
    final state = AppState(SnapshotRepository(), service: session);
    await tester.pumpWidget(host(state, const IspBillingScreen()));
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('No invoices yet'), findsOneWidget);
    expect(find.text('0 invoices'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('20. Error state renders retry that reloads', (tester) async {
    // No loader: every load fails with ServiceUnavailable.
    final session = FakeBillingSession();
    final state = AppState(SnapshotRepository(), service: session);
    await tester.pumpWidget(host(state, const IspBillingScreen()));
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

  test('23. Unknown status is never shown as Paid', () {
    // Known raw states resolve from the money columns…
    expect(
      IspInvoiceStatus.labelOf(
        rawStatus: 'paid',
        remaining: 0,
        paidAmount: 100,
      ),
      'Paid',
    );
    // …but an unknown or blank status is always Other — even when the
    // amounts happen to balance to zero.
    expect(
      IspInvoiceStatus.labelOf(
        rawStatus: 'weird_status',
        remaining: 0,
        paidAmount: 100,
      ),
      'Other',
    );
    expect(
      IspInvoiceStatus.labelOf(rawStatus: '', remaining: 0, paidAmount: 0),
      'Other',
    );
    expect(
      IspInvoiceStatus.labelOf(rawStatus: '   ', remaining: 0, paidAmount: 0),
      'Other',
    );
    expect(IspInvoiceStatus.otherLabel, 'Other');
  });

  testWidgets('23b. Unknown status renders an Other badge, never Paid', (
    tester,
  ) async {
    final session = FakeBillingSession(
      invoicesLoader: (_) => Future.value(
        invoicePage(
          invoices: [
            invoice(
              id: 'b9',
              amount: 100,
              paidAmount: 100, // balances — but the raw status is unknown
              rawStatus: 'weird_status',
              customerName: 'Odd Status',
            ),
          ],
          total: 1,
        ),
      ),
    );
    final state = AppState(SnapshotRepository(), service: session);
    await tester.pumpWidget(host(state, const IspBillingScreen()));
    await tester.pump();
    await tester.pump();
    expect(find.widgetWithText(StatusBadge, 'Other'), findsOneWidget);
    expect(find.widgetWithText(StatusBadge, 'Paid'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('25. List and detail fit 320px without horizontal overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    // List with long values in every slot (incl. the summary card).
    final listSession = FakeBillingSession(
      invoicesLoader: (_) => Future.value(
        invoicePage(
          invoices: [
            invoice(
              id: 'bill-very-long-identifier-000001',
              amount: 12345,
              paidAmount: 0,
              rawStatus: 'unpaid',
              customerName:
                  'Md. Abdul Rahman Chowdhury (Special Account Holder)',
              customerPhone: '01711000111',
            ),
            invoice(
              id: 'b2',
              amount: 999,
              paidAmount: 0,
              rawStatus: 'weird_status',
              customerName: 'Second Customer',
            ),
          ],
          total: 2,
        ),
      ),
    );
    final listState = AppState(SnapshotRepository(), service: listSession);
    await tester.pumpWidget(host(listState, const IspBillingScreen()));
    await tester.pump();
    await tester.pump();
    expect(find.text('2 invoices'), findsOneWidget);
    expect(find.text('Billing Summary'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    listState.dispose();

    // Detail with long customer/billing values.
    final detailSession = FakeBillingSession(
      detailLoader: (_) => Future.value(sampleInvoiceDetail()),
    );
    final detailState = AppState(SnapshotRepository(), service: detailSession);
    await tester.pumpWidget(
      host(detailState, const IspInvoiceDetailScreen(invoiceId: 'b1')),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('Financial'), findsOneWidget);
    expect(find.text('Payment History'), findsOneWidget);
    expect(detailSession.detailIds, ['b1']);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    detailState.dispose();
  });

  // ---------------------------------------------------------------------
  // Invoice detail (spec items 21–22).
  // ---------------------------------------------------------------------
  test('21. Same-tenant invoice detail loads with full context', () async {
    final now = DateTime.now().toUtc().toIso8601String();
    final h =
        Harness()
          ..role = 'isp_admin'
          ..customerRows = [
            customerRow(
              customerId,
              name: 'Customer A',
              phone: '0123',
              packageId: 'pkg-1',
            ),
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
          ..billRows = [
            billRow(
              'b1',
              customerId: customerId,
              amount: 100,
              paid: 40,
              status: 'partial',
              dueDate: '2099-12-20',
            ),
          ]
          ..paymentRows = [
            {
              'id': 'p1',
              'customer_id': customerId,
              'amount': 40,
              'method': 'cash',
              'status': 'successful',
              'created_at': now,
              'tenant_id': tenantId,
            },
          ];
    await h.login();
    final detail = await h.api.loadIspInvoiceDetail('b1');
    expect(detail.invoice.id, 'b1');
    expect(detail.invoice.customerName, 'Customer A');
    expect(detail.invoice.customerPhone, '0123');
    expect(detail.invoice.amount, 100);
    expect(detail.invoice.paidAmount, 40);
    expect(detail.invoice.remaining, 60);
    expect(detail.invoice.statusLabel(), 'Partial');
    expect(detail.invoice.dueDate, isNotNull);
    expect(detail.package?.name, 'Starter 10');
    expect(detail.package?.price, 500);
    expect(detail.recentPayments, hasLength(1));
    expect(detail.recentPayments.single.amount, 40);

    // Every supporting read is tenant-pinned too.
    for (final read in h.requests.where(
      (r) => ['bills', 'customers', 'packages', 'payments'].any(
        (t) => r.url.path.endsWith('/$t'),
      ),
    )) {
      expect(
        read.url.queryParameters['tenant_id'],
        'eq.$tenantId',
        reason: read.url.path,
      );
    }
    await h.client.dispose();
  });

  test('22. Cross-tenant and forged invoice ids fail closed', () async {
    final h =
        Harness()
          ..role = 'isp_admin'
          ..billRows = [
            billRow(
              'foreign',
              tenant: '99999999-9999-4999-8999-999999999999',
            ),
          ];
    await h.login();
    await expectLater(
      h.api.loadIspInvoiceDetail('foreign'),
      throwsA(
        isA<PortalFailure>().having(
          (e) => e.message,
          'message',
          contains('not found'),
        ),
      ),
    );
    await expectLater(
      h.api.loadIspInvoiceDetail('does-not-exist'),
      throwsA(isA<PortalFailure>()),
    );
    // Both attempts were pinned to the session tenant — never to the row's
    // tenant and never to whatever id the route supplied.
    final detailReads =
        h.requests
            .where(
              (r) =>
                  r.url.path.endsWith('/bills') &&
                  r.url.queryParameters.containsKey('id'),
            )
            .toList();
    expect(detailReads, hasLength(2));
    for (final read in detailReads) {
      expect(read.url.queryParameters['tenant_id'], 'eq.$tenantId');
    }
    await h.client.dispose();
  });

  // ---------------------------------------------------------------------
  // Feature flag (spec item 24).
  // ---------------------------------------------------------------------
  test('24. Disabled billing feature prevents access and data calls', () async {
    // Route level: the disabled plan feature closes the route.
    final context = ispAdminContext(features: {
      ...allFeatures,
      'billing': false,
    });
    expect(
      RouteGuard.decideById(context, 'tenant.billing').denial,
      AccessDenial.missingFeature,
    );
    expect(allowedIds(context), isNot(contains('tenant.billing')));
    // Service level: the load fails before any backend data request.
    final h = Harness()..role = 'isp_admin';
    h.featureFlags['billing'] = false;
    await h.login();
    await expectLater(
      h.api.loadIspInvoices(const IspInvoiceQuery()),
      throwsA(isA<PortalFailure>()),
    );
    await expectLater(
      h.api.loadIspInvoiceDetail('b1'),
      throwsA(isA<PortalFailure>()),
    );
    // The guard's membership re-check may run, but no billing DATA table
    // is ever touched when the plan feature is disabled.
    expect(
      h.requests.where(
        (r) => ['bills', 'customers', 'packages', 'payments'].any(
          (t) => r.url.path.endsWith('/$t'),
        ),
      ),
      isEmpty,
    );
    await h.client.dispose();
  });

  // ---------------------------------------------------------------------
  // Customer → billing link (spec item 12).
  // ---------------------------------------------------------------------
  testWidgets('Customer detail links into the billing module pre-scoped', (
    tester,
  ) async {
    final session = FakeBillingSession(
      context: ispAdminContext(),
      customerDetailLoader: (_) => Future.value(customerDetailFixture()),
      invoicesLoader: (_) => Future.value(
        invoicePage(invoices: [invoice(id: 'b1', customerId: 'c-1')]),
      ),
    );
    final state = AppState(SnapshotRepository(), service: session);
    await tester.pumpWidget(
      host(state, const CustomerDetailScreen(customerId: 'c-1')),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('View invoices'), findsOneWidget);

    // Phase 12 added the mutation-actions card and extended profile fields
    // above the billing section, so the link can start below the fold.
    await tester.ensureVisible(find.text('View invoices'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('View invoices'));
    await tester.pumpAndSettle();
    expect(find.byType(IspBillingScreen), findsOneWidget);
    expect(session.queries, hasLength(1));
    expect(session.queries.single.customerId, 'c-1');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });
}
