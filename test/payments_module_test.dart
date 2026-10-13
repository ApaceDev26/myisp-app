import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:apace_isp/core/models/isp_billing.dart';
import 'package:apace_isp/core/models/isp_customers.dart';
import 'package:apace_isp/core/models/isp_payments.dart';
import 'package:apace_isp/core/models/models.dart';
import 'package:apace_isp/core/models/tenant.dart';
import 'package:apace_isp/core/models/user_context.dart';
import 'package:apace_isp/core/services/app_state.dart';
import 'package:apace_isp/core/services/portal_service.dart';
import 'package:apace_isp/core/services/snapshot_repository.dart';
import 'package:apace_isp/core/services/tenant_session.dart';
import 'package:apace_isp/core/widgets/components.dart';
import 'package:apace_isp/features/customers/customer_detail_screen.dart';
import 'package:apace_isp/features/payments/isp_payment_detail_screen.dart';
import 'package:apace_isp/features/payments/isp_payments_screen.dart';
import 'package:apace_isp/navigation/app_navigation.dart';
import 'package:apace_isp/navigation/route_guard.dart';

// Shared fixtures: the mock Supabase harness (phase-6), the constructed
// context builders and the AppScope host (navigation), the customer row
// fixture and the bills-row builder. No production credentials anywhere.
import 'billing_module_test.dart' show billRow;
import 'customers_module_test.dart' show customerRow;
import 'navigation_test.dart';
import 'phase6_test.dart';

/// Session stub serving constructed payment pages/details — no live
/// credentials and no real timers, so widget tests stay fake-async safe.
class FakePaymentsSession extends UnconnectedPortalService
    implements TenantSession {
  FakePaymentsSession({
    UserContext? context,
    this.paymentsLoader,
    this.detailLoader,
    this.customerDetailLoader,
  }) : _context =
           context ??
           UserContext.resolve(
             rawRole: 'isp_admin',
             userId: 'user-1',
             tenantId: 'tenant-1',
           );

  final Future<IspPaymentPage> Function(IspPaymentQuery query)? paymentsLoader;
  final Future<IspPaymentDetail> Function(String paymentId)? detailLoader;
  final Future<IspCustomerDetail> Function(String customerId)?
  customerDetailLoader;
  final paymentQueries = <IspPaymentQuery>[];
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
  Future<IspPaymentPage> loadIspPayments(IspPaymentQuery query) {
    paymentQueries.add(query);
    final loader = paymentsLoader;
    if (loader == null) {
      return Future<IspPaymentPage>.error(const ServiceUnavailable());
    }
    return loader(query);
  }

  @override
  Future<IspPaymentDetail> loadIspPaymentDetail(String paymentId) {
    detailIds.add(paymentId);
    final loader = detailLoader;
    if (loader == null) {
      return Future<IspPaymentDetail>.error(const ServiceUnavailable());
    }
    return loader(paymentId);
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

/// One backend `payments` row.
Map<String, dynamic> paymentRow(
  String id, {
  String? customerId = 'c1',
  num amount = 100,
  String status = 'successful',
  String method = 'cash',
  String createdAt = '2026-09-28T10:00:00Z',
  String? transactionId,
  String tenant = tenantId,
}) => {
  'id': id,
  'tenant_id': tenant,
  'customer_id': customerId,
  'amount': amount,
  'method': method,
  'status': status,
  'created_at': createdAt,
  'transaction_id': ?transactionId,
};

IspPayment payment({
  String id = 'pay-1',
  String customerId = 'c1',
  num amount = 100,
  String rawStatus = 'successful',
  String method = 'bKash',
  DateTime? createdAt,
  String? transactionId,
  String? customerName = 'Alice Rahman',
  String? customerPhone = '01711000111',
}) => IspPayment(
  id: id,
  customerId: customerId,
  amount: amount,
  rawStatus: rawStatus,
  method: method,
  createdAt: createdAt ?? DateTime(2026, 9, 28, 10),
  transactionId: transactionId,
  customerName: customerName,
  customerPhone: customerPhone,
);

IspPaymentPage paymentPage({
  List<IspPayment>? payments,
  int total = 1,
  bool hasMore = false,
}) => IspPaymentPage(
  payments: payments ?? [payment()],
  total: total,
  offset: 0,
  hasMore: hasMore,
);

/// Detail fixture with long values in every slot (320 px coverage) and all
/// optional sections present.
IspPaymentDetail samplePaymentDetail() => IspPaymentDetail(
  payment: payment(
    id: 'pay-00000000-0000-4000-8000-000000000001',
    customerId: customerId,
    amount: 12345,
    rawStatus: 'refunded',
    method: 'bKash Mobile Banking Wallet',
    transactionId: 'TXN-99887766554433221100',
    customerName: 'Md. Abdul Rahman Chowdhury (Special Account Holder)',
    customerPhone: '01711000111',
  ),
  recentInvoices: [
    IspInvoice(
      id: 'b1',
      customerId: customerId,
      amount: 500,
      paidAmount: 200,
      rawStatus: 'partial',
      billingMonth: DateTime(2026, 9, 1),
      dueDate: DateTime(2099, 12, 20),
      customerName: 'Md. Abdul Rahman Chowdhury (Special Account Holder)',
      customerPhone: '01711000111',
    ),
    IspInvoice(
      id: 'b2',
      customerId: customerId,
      amount: 300,
      paidAmount: 300,
      rawStatus: 'paid',
      billingMonth: DateTime(2026, 8, 1),
      dueDate: DateTime(2099, 11, 20),
      customerName: 'Md. Abdul Rahman Chowdhury (Special Account Holder)',
      customerPhone: '01711000111',
    ),
  ],
);

IspCustomerDetail customerDetailFixture() => IspCustomerDetail(
  id: 'c-1',
  name: 'Alice Rahman',
  status: 'active',
  phone: '01711000111',
  outstandingDue: 60,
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
  test('1. ISP Admin with a valid tenant can load the payments list', () async {
    final h =
        Harness()
          ..role = 'isp_admin'
          ..customerRows = [
            customerRow('c1', name: 'Alice Rahman', phone: '01711'),
            customerRow('c2', name: 'Sabbir Ahmed', phone: '01722'),
          ]
          ..paymentRows = [
            paymentRow(
              'p1',
              customerId: 'c1',
              amount: 40,
              status: 'successful',
              createdAt: '2026-09-28T10:00:00Z',
            ),
            paymentRow(
              'p2',
              customerId: 'c2',
              amount: 60,
              status: 'failed',
              createdAt: '2026-09-27T10:00:00Z',
            ),
          ];
    await h.login();
    expect(
      RouteGuard.decideById(h.api.userContext, 'tenant.payments').allowed,
      isTrue,
    );
    expect(allowedIds(h.api.userContext), contains('tenant.payments'));

    final page = await h.api.loadIspPayments(const IspPaymentQuery());
    expect(page.payments, hasLength(2));
    expect(page.total, 2);
    expect(page.hasMore, isFalse);
    // Newest first (created_at desc).
    expect(page.payments.map((p) => p.id), ['p1', 'p2']);

    final success = page.payments.first;
    expect(success.customerName, 'Alice Rahman');
    expect(success.customerPhone, '01711');
    expect(success.amount, 40);
    expect(success.method, 'cash');
    expect(success.createdAt, isNotNull);
    expect(success.isCollected(), isTrue);
    expect(success.statusLabel(), 'Successful');
    final failed = page.payments.last;
    expect(failed.amount, 60);
    expect(failed.isCollected(), isFalse);
    expect(failed.statusLabel(), 'Failed');
    await h.client.dispose();
  });

  test('2. ISP Employee with payments.view can load the list', () async {
    final h =
        Harness()
          ..role = 'isp_employee'
          ..permissions = const ['payments.view'];
    await h.login();
    final context = h.api.userContext!;
    expect(context.can('payments.view'), isTrue);
    expect(RouteGuard.decideById(context, 'tenant.payments').allowed, isTrue);
    expect(allowedIds(context), contains('tenant.payments'));

    final page = await h.api.loadIspPayments(const IspPaymentQuery());
    expect(page.payments, isEmpty);
    expect(page.total, 0);
    await h.client.dispose();
  });

  test('3. ISP Employee without the permission is denied', () async {
    final h = Harness()..role = 'isp_employee'; // backend grants nothing
    await h.login();
    final context = h.api.userContext!;
    expect(
      RouteGuard.decideById(context, 'tenant.payments').denial,
      AccessDenial.missingPermission,
    );
    expect(allowedIds(context), isNot(contains('tenant.payments')));
    final before = h.requests.length;
    await expectLater(
      h.api.loadIspPayments(const IspPaymentQuery()),
      throwsA(
        isA<PortalFailure>().having(
          (e) => e.message,
          'message',
          contains('permission'),
        ),
      ),
    );
    await expectLater(
      h.api.loadIspPaymentDetail('p1'),
      throwsA(isA<PortalFailure>()),
    );
    expect(h.requests.length, before); // zero backend requests
    await h.client.dispose();
  });

  test('4. Customer cannot access the admin Payments module', () async {
    final h = Harness(); // fixture role: customer
    await h.login();
    expect(
      RouteGuard.decideById(h.api.userContext, 'tenant.payments').denial,
      AccessDenial.missingRole,
    );
    expect(RoleNavigationConfig.allowedFor(h.api.userContext), isEmpty);
    final before = h.requests.length;
    await expectLater(
      h.api.loadIspPayments(const IspPaymentQuery()),
      throwsA(isA<PortalFailure>()),
    );
    await expectLater(
      h.api.loadIspPaymentDetail('p1'),
      throwsA(isA<PortalFailure>()),
    );
    expect(h.requests.length, before); // fail closed before any query
    expect(h.requests.where((r) => r.url.path.endsWith('/payments')), isEmpty);
    await h.client.dispose();
  });

  test('5. Missing tenant fails closed with zero payment requests', () async {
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
    expect(h.requests.where((r) => r.url.path.endsWith('/payments')), isEmpty);
    await h.client.dispose();
  });

  test('6. List, detail and supporting queries are pinned to the tenant', () async {
    final h =
        Harness()
          ..role = 'isp_admin'
          ..customerRows = [customerRow(customerId, name: 'Customer A')]
          ..paymentRows = [paymentRow('p1', customerId: customerId)]
          ..billRows = [billRow('b1', customerId: customerId)];
    await h.login();
    await h.api.loadIspPayments(const IspPaymentQuery());
    await h.api.loadIspPaymentDetail('p1');

    final reads =
        h.requests
            .where(
              (r) => ['payments', 'customers', 'bills', 'packages'].any(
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
              r.url.path.endsWith('/payments') &&
              r.url.queryParameters.containsKey('id'),
        )
        .single;
    expect(detailRead.url.queryParameters['id'], 'eq.p1');
    expect(detailRead.url.queryParameters['tenant_id'], 'eq.$tenantId');
    await h.client.dispose();
  });

  // ---------------------------------------------------------------------
  // Search & filters (spec items 7–10).
  // ---------------------------------------------------------------------
  test('7. Search runs server-side through customer resolution', () async {
    final h =
        Harness()
          ..role = 'isp_admin'
          ..customerRows = [
            customerRow('c1', name: 'Alice Rahman', phone: '01711'),
            customerRow('c2', name: 'Sabbir Ahmed', phone: '01722'),
          ]
          ..paymentRows = [
            paymentRow('p1', customerId: 'c1', amount: 40),
            paymentRow('p2', customerId: 'c2', amount: 60),
          ];
    await h.login();
    final page = await h.api.loadIspPayments(
      const IspPaymentQuery(search: "ali%,('"),
    );
    expect(page.payments, hasLength(1));
    expect(page.payments.single.id, 'p1');
    expect(page.payments.single.customerName, 'Alice Rahman');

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
    // …and the payments query was narrowed by the resolved ids — no
    // client-side scanning of an unbounded payments table.
    final paymentsRead = h.requests
        .where((r) => r.url.path.endsWith('/payments'))
        .last;
    expect(paymentsRead.url.queryParameters['customer_id'], 'in.("c1")');
    await h.client.dispose();
  });

  test('8. A search that cannot match skips the payments request', () async {
    final h =
        Harness()
          ..role = 'isp_admin'
          ..customerRows = [customerRow('c1', name: 'Alice Rahman')]
          ..paymentRows = [paymentRow('p1', customerId: 'c1')];
    await h.login();
    final page = await h.api.loadIspPayments(
      const IspPaymentQuery(search: 'zzz-nothing'),
    );
    expect(page.payments, isEmpty);
    expect(page.total, 0);
    expect(page.hasMore, isFalse);
    // The resolution ran, the payments table was never read.
    expect(
      h.requests.where((r) => r.url.path.endsWith('/customers')),
      isNotEmpty,
    );
    expect(h.requests.where((r) => r.url.path.endsWith('/payments')), isEmpty);
    await h.client.dispose();
  });

  test('9. Successful filter pushes the failed-set exclusion down', () async {
    final h =
        Harness()
          ..role = 'isp_admin'
          ..paymentRows = [
            paymentRow('p1', status: 'successful', createdAt: '2026-09-28T10:00:00Z'),
            paymentRow('p2', status: 'failed', createdAt: '2026-09-27T10:00:00Z'),
            paymentRow('p3', status: 'refunded', createdAt: '2026-09-26T10:00:00Z'),
            paymentRow('p4', status: 'void', createdAt: '2026-09-25T10:00:00Z'),
            // An unknown status still counts as collected (dashboard
            // parity) — it is simply never DISPLAYED as Successful.
            paymentRow('p5', status: 'weird_status', createdAt: '2026-09-24T10:00:00Z'),
          ];
    await h.login();
    final page = await h.api.loadIspPayments(
      const IspPaymentQuery(filter: IspPaymentFilter.successful),
    );
    expect(page.payments.map((p) => p.id).toSet(), {'p1', 'p5'});
    expect(page.total, 2);
    expect(
      h.requests.where((r) => r.url.path.endsWith('/payments')).last.url
          .queryParameters['status'],
      'not.in.("failed","cancelled","canceled","void","refunded","reversed")',
    );
    await h.client.dispose();
  });

  test('10. Failed filter pushes the failed-only set down', () async {
    final h =
        Harness()
          ..role = 'isp_admin'
          ..paymentRows = [
            paymentRow('p1', status: 'failed'),
            paymentRow('p2', status: 'void'),
            paymentRow('p3', status: 'cancelled'),
            paymentRow('p4', status: 'refunded'),
            paymentRow('p5', status: 'successful'),
          ];
    await h.login();
    final page = await h.api.loadIspPayments(
      const IspPaymentQuery(filter: IspPaymentFilter.failed),
    );
    expect(page.payments.map((p) => p.id).toSet(), {'p1', 'p2', 'p3'});
    expect(
      h.requests.where((r) => r.url.path.endsWith('/payments')).last.url
          .queryParameters['status'],
      'in.("failed","cancelled","canceled","void")',
    );
    await h.client.dispose();
  });

  test('11. Refunded filter pushes the returned set down', () async {
    final h =
        Harness()
          ..role = 'isp_admin'
          ..paymentRows = [
            paymentRow('p1', status: 'refunded'),
            paymentRow('p2', status: 'reversed'),
            paymentRow('p3', status: 'failed'),
            paymentRow('p4', status: 'successful'),
          ];
    await h.login();
    final page = await h.api.loadIspPayments(
      const IspPaymentQuery(filter: IspPaymentFilter.refunded),
    );
    expect(page.payments.map((p) => p.id).toSet(), {'p1', 'p2'});
    expect(
      h.requests.where((r) => r.url.path.endsWith('/payments')).last.url
          .queryParameters['status'],
      'in.("refunded","reversed")',
    );
    await h.client.dispose();
  });

  test('Customer scope narrows the payment query (customer → payments)', () async {
    final h =
        Harness()
          ..role = 'isp_admin'
          ..paymentRows = [
            paymentRow('p1', customerId: 'c1'),
            paymentRow('p2', customerId: 'c2'),
          ];
    await h.login();
    final page = await h.api.loadIspPayments(
      const IspPaymentQuery(customerId: 'c2'),
    );
    expect(page.payments.map((p) => p.id), ['p2']);
    expect(
      h.requests.where((r) => r.url.path.endsWith('/payments')).last.url
          .queryParameters['customer_id'],
      'eq.c2',
    );
    await h.client.dispose();
  });

  test('A uuid search term falls back to an exact payment id match', () async {
    final h =
        Harness()
          ..role = 'isp_admin'
          ..customerRows = [customerRow('c1', name: 'Alice Rahman')]
          ..paymentRows = [paymentRow('p1', customerId: 'c1')];
    await h.login();
    final page = await h.api.loadIspPayments(
      const IspPaymentQuery(search: reference),
    );
    // No customer carries this id, but a uuid term may still be the payment
    // id itself — so the payments read still runs with an exact `id.eq.`.
    expect(page.payments, isEmpty);
    expect(page.total, 0);
    final paymentsRead = h.requests
        .where((r) => r.url.path.endsWith('/payments'))
        .last;
    expect(paymentsRead.url.queryParameters['or'], contains('id.eq.$reference'));
    await h.client.dispose();
  });

  // ---------------------------------------------------------------------
  // Status & money rules (spec items 11–16) — one centralized source in
  // IspPaymentStatus, exercised directly.
  // ---------------------------------------------------------------------
  test('11b. Known payment states map to their labels, unknown to Other', () {
    expect(IspPaymentStatus.labelOf('successful'), 'Successful');
    expect(IspPaymentStatus.labelOf('Successful'), 'Successful');
    expect(IspPaymentStatus.labelOf('  FAILED '), 'Failed');
    expect(IspPaymentStatus.labelOf('cancelled'), 'Cancelled');
    expect(IspPaymentStatus.labelOf('canceled'), 'Cancelled');
    expect(IspPaymentStatus.labelOf('void'), 'Void');
    expect(IspPaymentStatus.labelOf('refunded'), 'Refunded');
    expect(IspPaymentStatus.labelOf('reversed'), 'Reversed');
    // An unknown or blank status is never dressed up as a positive state.
    expect(IspPaymentStatus.labelOf('weird_status'), 'Other');
    expect(IspPaymentStatus.labelOf(''), 'Other');
    expect(IspPaymentStatus.labelOf('   '), 'Other');
    expect(IspPaymentStatus.otherLabel, 'Other');
    expect(IspPaymentStatus.labelOf('weird_status'), isNot('Successful'));
  });

  test('12b. Failed/collected classification matches the dashboard rule', () {
    for (final raw in [
      'failed',
      'cancelled',
      'canceled',
      'void',
      'refunded',
      'reversed',
    ]) {
      expect(IspPaymentStatus.isFailed(raw), isTrue, reason: raw);
      expect(IspPaymentStatus.isCollected(raw), isFalse, reason: raw);
    }
    for (final raw in ['successful', '', 'weird_status']) {
      expect(IspPaymentStatus.isFailed(raw), isFalse, reason: raw);
      expect(IspPaymentStatus.isCollected(raw), isTrue, reason: raw);
    }
    expect(IspPaymentStatus.returned, {'refunded', 'reversed'});
    expect(
      IspPaymentStatus.failedOnly,
      IspPaymentStatus.failed.difference(IspPaymentStatus.returned),
    );
  });

  test('13b. Summary buckets are disjoint and add up to the shown rows', () {
    final summary = IspPaymentsSummary.of([
      payment(id: 'p1', amount: 100, rawStatus: 'successful'),
      payment(id: 'p2', amount: 40, rawStatus: 'failed'),
      payment(id: 'p3', amount: 60, rawStatus: 'refunded'),
      payment(id: 'p4', amount: 10, rawStatus: 'reversed'),
      payment(id: 'p5', amount: 7, rawStatus: 'weird_status'),
    ]);
    expect(summary.count, 5);
    expect(summary.collected, 107); // successful + the unknown status
    expect(summary.failed, 40);
    expect(summary.refunded, 70);
    // Disjoint: no taka is counted twice, none goes missing.
    expect(summary.collected + summary.failed + summary.refunded, 217);
    // Refunded rows are never also counted as failed.
    expect(
      IspPaymentsSummary.of([
        payment(id: 'p1', amount: 50, rawStatus: 'refunded'),
      ]).failed,
      0,
    );
  });

  // ---------------------------------------------------------------------
  // Pagination (spec item 17).
  // ---------------------------------------------------------------------
  test('17. Pagination windows never duplicate payments', () async {
    final h =
        Harness()
          ..role = 'isp_admin'
          ..paymentRows = [
            for (var i = 0; i < 8; i++)
              paymentRow(
                'p$i',
                customerId: 'c1',
                status: i.isEven ? 'successful' : 'failed',
                createdAt:
                    '2026-09-${(8 - i).toString().padLeft(2, '0')}T10:00:00Z',
              ),
          ];
    await h.login();
    final pageOne = await h.api.loadIspPayments(
      const IspPaymentQuery(limit: 5),
    );
    expect(pageOne.payments, hasLength(5));
    expect(pageOne.total, 8);
    expect(pageOne.hasMore, isTrue);

    final pageTwo = await h.api.loadIspPayments(
      const IspPaymentQuery(offset: 5, limit: 5),
    );
    expect(pageTwo.payments, hasLength(3));
    expect(pageTwo.hasMore, isFalse);

    final idsOne = {for (final p in pageOne.payments) p.id};
    final idsTwo = {for (final p in pageTwo.payments) p.id};
    expect(idsOne.intersection(idsTwo), isEmpty);
    expect({...idsOne, ...idsTwo}.length, 8);

    final secondRead = h.requests
        .where((r) => r.url.path.endsWith('/payments'))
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
    final session = FakePaymentsSession(
      paymentsLoader: (query) {
        if (query.offset == 0) {
          return Future.value(
            IspPaymentPage(
              payments: [
                payment(id: 'p1', customerName: 'First Customer'),
                payment(id: 'p2', customerName: 'Second Customer'),
              ],
              total: 3,
              offset: 0,
              hasMore: true,
            ),
          );
        }
        return Future.value(
          IspPaymentPage(
            payments: [payment(id: 'p3', customerName: 'Third Customer')],
            total: 3,
            offset: query.offset,
            hasMore: false,
          ),
        );
      },
    );
    final state = AppState(SnapshotRepository(), service: session);
    await tester.pumpWidget(host(state, const IspPaymentsScreen()));
    await tester.pump();
    await tester.pump();
    expect(find.text('First Customer'), findsOneWidget);
    expect(find.text('Third Customer'), findsNothing);
    expect(session.paymentQueries.single.offset, 0);

    await tester.ensureVisible(find.text('Load more'));
    await tester.tap(find.text('Load more'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Third Customer'), findsOneWidget);
    expect(session.paymentQueries.last.offset, 2);

    await tester.fling(find.byType(ListView), const Offset(0, 320), 1000);
    await tester.pumpAndSettle();
    expect(session.paymentQueries.last.offset, 0); // restart at page 1
    expect(find.text('Third Customer'), findsNothing);
    expect(find.text('First Customer'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('19. Empty backend renders the empty state', (tester) async {
    final session = FakePaymentsSession(
      paymentsLoader: (_) =>
          Future.value(paymentPage(payments: const [], total: 0)),
    );
    final state = AppState(SnapshotRepository(), service: session);
    await tester.pumpWidget(host(state, const IspPaymentsScreen()));
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('No payments yet'), findsOneWidget);
    expect(find.text('0 payments'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('20. Error state renders retry that reloads', (tester) async {
    // No loader: every load fails with ServiceUnavailable.
    final session = FakePaymentsSession();
    final state = AppState(SnapshotRepository(), service: session);
    await tester.pumpWidget(host(state, const IspPaymentsScreen()));
    await tester.pump();
    await tester.pump();
    expect(
      find.text(
        'Your ISP has not connected this service yet. Please try again later.',
      ),
      findsOneWidget,
    );
    expect(find.text('Retry'), findsOneWidget);
    expect(session.paymentQueries, hasLength(1));

    await tester.tap(find.text('Retry'));
    await tester.pump();
    await tester.pump();
    expect(session.paymentQueries, hasLength(2)); // the retry really reloaded
    expect(find.text('Retry'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('23b. Unknown status renders an Other badge, never Successful', (
    tester,
  ) async {
    final session = FakePaymentsSession(
      paymentsLoader: (_) => Future.value(
        paymentPage(
          payments: [
            payment(
              id: 'p9',
              amount: 100,
              rawStatus: 'weird_status',
              customerName: 'Odd Status',
            ),
          ],
          total: 1,
        ),
      ),
    );
    final state = AppState(SnapshotRepository(), service: session);
    await tester.pumpWidget(host(state, const IspPaymentsScreen()));
    await tester.pump();
    await tester.pump();
    expect(find.widgetWithText(StatusBadge, 'Other'), findsOneWidget);
    expect(find.widgetWithText(StatusBadge, 'Successful'), findsNothing);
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
    final listSession = FakePaymentsSession(
      paymentsLoader: (_) => Future.value(
        paymentPage(
          payments: [
            payment(
              id: 'pay-very-long-identifier-000001',
              amount: 12345,
              rawStatus: 'successful',
              customerName:
                  'Md. Abdul Rahman Chowdhury (Special Account Holder)',
              customerPhone: '01711000111',
              transactionId: 'TXN-99887766554433221100',
            ),
            payment(
              id: 'p2',
              amount: 999,
              rawStatus: 'weird_status',
              customerName: 'Second Customer',
            ),
          ],
          total: 2,
        ),
      ),
    );
    final listState = AppState(SnapshotRepository(), service: listSession);
    await tester.pumpWidget(host(listState, const IspPaymentsScreen()));
    await tester.pump();
    await tester.pump();
    expect(find.text('2 payments'), findsOneWidget);
    expect(find.text('Collections Summary'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    listState.dispose();

    // Detail with long customer/payment values.
    final detailSession = FakePaymentsSession(
      detailLoader: (_) => Future.value(samplePaymentDetail()),
    );
    final detailState = AppState(SnapshotRepository(), service: detailSession);
    await tester.pumpWidget(
      host(detailState, const IspPaymentDetailScreen(paymentId: 'p1')),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('Customer'), findsOneWidget);
    expect(find.text('Recent Invoices'), findsOneWidget);
    expect(detailSession.detailIds, ['p1']);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    detailState.dispose();
  });

  // ---------------------------------------------------------------------
  // Payment detail (spec items 21–22).
  // ---------------------------------------------------------------------
  test('21. Same-tenant payment detail loads with full context', () async {
    final h =
        Harness()
          ..role = 'isp_admin'
          ..customerRows = [
            customerRow(customerId, name: 'Customer A', phone: '0123'),
          ]
          ..billRows = [
            billRow(
              'b1',
              customerId: customerId,
              amount: 100,
              paid: 40,
              status: 'partial',
            ),
          ]
          ..paymentRows = [
            paymentRow(
              'p1',
              customerId: customerId,
              amount: 40,
              status: 'successful',
              method: 'bkash',
              createdAt: '2026-09-28T10:00:00Z',
              transactionId: 'TXN-42',
            ),
          ];
    await h.login();
    final detail = await h.api.loadIspPaymentDetail('p1');
    expect(detail.payment.id, 'p1');
    expect(detail.payment.amount, 40);
    expect(detail.payment.method, 'bkash');
    expect(detail.payment.rawStatus, 'successful');
    expect(detail.payment.statusLabel(), 'Successful');
    expect(detail.payment.createdAt, DateTime.parse('2026-09-28T10:00:00Z'));
    expect(detail.payment.transactionId, 'TXN-42');
    expect(detail.payment.customerName, 'Customer A');
    expect(detail.payment.customerPhone, '0123');
    // Account context: the customer's newest invoices (no invoice↔payment
    // column exists, so they are shown as context only).
    expect(detail.recentInvoices, hasLength(1));
    expect(detail.recentInvoices.single.id, 'b1');
    expect(detail.recentInvoices.single.remaining, 60);
    expect(detail.recentInvoices.single.statusLabel(), 'Partial');
    expect(detail.recentInvoices.single.customerName, 'Customer A');

    // Every supporting read is tenant-pinned too.
    for (final read in h.requests.where(
      (r) => ['payments', 'customers', 'bills', 'packages'].any(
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

  test('22. Cross-tenant and forged payment ids fail closed', () async {
    final h =
        Harness()
          ..role = 'isp_admin'
          ..paymentRows = [
            paymentRow(
              'foreign',
              tenant: '99999999-9999-4999-8999-999999999999',
            ),
          ];
    await h.login();
    await expectLater(
      h.api.loadIspPaymentDetail('foreign'),
      throwsA(
        isA<PortalFailure>().having(
          (e) => e.message,
          'message',
          contains('not found'),
        ),
      ),
    );
    await expectLater(
      h.api.loadIspPaymentDetail('does-not-exist'),
      throwsA(isA<PortalFailure>()),
    );
    // Both attempts were pinned to the session tenant — never to the row's
    // tenant and never to whatever id the route supplied.
    final detailReads =
        h.requests
            .where(
              (r) =>
                  r.url.path.endsWith('/payments') &&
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
  test('24. Disabled payments feature prevents access and data calls', () async {
    // Route level: the disabled plan feature closes the route.
    final context = ispAdminContext(features: {
      ...allFeatures,
      'payments': false,
    });
    expect(
      RouteGuard.decideById(context, 'tenant.payments').denial,
      AccessDenial.missingFeature,
    );
    expect(allowedIds(context), isNot(contains('tenant.payments')));
    // Service level: the load fails before any backend data request.
    final h = Harness()..role = 'isp_admin';
    h.featureFlags['payments'] = false;
    await h.login();
    await expectLater(
      h.api.loadIspPayments(const IspPaymentQuery()),
      throwsA(isA<PortalFailure>()),
    );
    await expectLater(
      h.api.loadIspPaymentDetail('p1'),
      throwsA(isA<PortalFailure>()),
    );
    // The guard's membership re-check may run, but no payments DATA table
    // is ever touched when the plan feature is disabled.
    expect(
      h.requests.where(
        (r) => ['payments', 'customers', 'bills', 'packages'].any(
          (t) => r.url.path.endsWith('/$t'),
        ),
      ),
      isEmpty,
    );
    await h.client.dispose();
  });

  // ---------------------------------------------------------------------
  // Customer → payments link (spec item 12).
  // ---------------------------------------------------------------------
  testWidgets('Customer detail links into the payments module pre-scoped', (
    tester,
  ) async {
    final session = FakePaymentsSession(
      context: ispAdminContext(),
      customerDetailLoader: (_) => Future.value(customerDetailFixture()),
      paymentsLoader: (_) => Future.value(
        paymentPage(payments: [payment(id: 'p1', customerId: 'c-1')]),
      ),
    );
    final state = AppState(SnapshotRepository(), service: session);
    await tester.pumpWidget(
      host(state, const CustomerDetailScreen(customerId: 'c-1')),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('View payments'), findsOneWidget);

    await tester.tap(find.text('View payments'));
    await tester.pumpAndSettle();
    expect(find.byType(IspPaymentsScreen), findsOneWidget);
    expect(session.paymentQueries, hasLength(1));
    expect(session.paymentQueries.single.customerId, 'c-1');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });
}
