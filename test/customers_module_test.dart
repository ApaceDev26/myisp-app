import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:apace_isp/core/models/isp_customers.dart';
import 'package:apace_isp/core/models/models.dart';
import 'package:apace_isp/core/models/tenant.dart';
import 'package:apace_isp/core/models/user_context.dart';
import 'package:apace_isp/core/services/app_state.dart';
import 'package:apace_isp/core/services/portal_service.dart';
import 'package:apace_isp/core/services/snapshot_repository.dart';
import 'package:apace_isp/core/services/tenant_session.dart';
import 'package:apace_isp/features/customers/customer_detail_screen.dart';
import 'package:apace_isp/features/customers/customers_screen.dart';
import 'package:apace_isp/core/widgets/components.dart';
import 'package:apace_isp/navigation/app_navigation.dart';
import 'package:apace_isp/navigation/route_guard.dart';

// Shared fixtures: the mock Supabase harness (phase-6) and the constructed
// context builders (navigation). No production credentials anywhere.
import 'navigation_test.dart';
import 'phase6_test.dart';

/// Session stub serving constructed customer pages/details — no live
/// credentials and no real timers, so widget tests stay fake-async safe.
class FakeCustomersSession extends UnconnectedPortalService
    implements TenantSession {
  FakeCustomersSession({
    UserContext? context,
    this.customersLoader,
    this.detailLoader,
  }) : _context =
           context ??
           UserContext.resolve(
             rawRole: 'isp_admin',
             userId: 'user-1',
             tenantId: 'tenant-1',
           );

  final Future<IspCustomerPage> Function(IspCustomerQuery query)?
  customersLoader;
  final Future<IspCustomerDetail> Function(String customerId)? detailLoader;
  final queries = <IspCustomerQuery>[];
  final detailIds = <String>[];
  UserContext? _context;

  void updateContext(UserContext? value) => _context = value;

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
  Future<IspCustomerPage> loadIspCustomers(IspCustomerQuery query) {
    queries.add(query);
    final loader = customersLoader;
    if (loader == null) {
      return Future<IspCustomerPage>.error(const ServiceUnavailable());
    }
    return loader(query);
  }

  @override
  Future<IspCustomerDetail> loadIspCustomerDetail(String customerId) {
    detailIds.add(customerId);
    final loader = detailLoader;
    if (loader == null) {
      return Future<IspCustomerDetail>.error(const ServiceUnavailable());
    }
    return loader(customerId);
  }
}

Widget screenHost(AppState state, Widget screen) => AppScope(
  state: state,
  child: MaterialApp(home: screen),
);

Map<String, dynamic> customerRow(
  String id, {
  required String name,
  String status = 'active',
  String? phone = '01711000000',
  String? email,
  String? address,
  String? packageId,
  DateTime? created,
  String tenant = tenantId,
}) => {
  'id': id,
  'name': name,
  'status': status,
  'tenant_id': tenant,
  'phone': phone,
  'email': email,
  'address': address,
  // Always present (null when unassigned) so `eq` filters behave like real
  // PostgREST, which never returns rows whose filtered column is NULL.
  'package_id': packageId,
  'created_at': (created ?? DateTime.now()).toUtc().toIso8601String(),
};

IspCustomerSummary summary({
  String id = 'c-1',
  String name = 'Alice Rahman',
  String status = 'active',
  String? phone = '01711000111',
  String? packageName = 'Starter 10',
  num? monthlyCharge = 500,
  num? outstandingDue = 60,
  DateTime? joinedAt,
}) => IspCustomerSummary(
  id: id,
  name: name,
  status: status,
  phone: phone,
  packageName: packageName,
  monthlyCharge: monthlyCharge,
  outstandingDue: outstandingDue,
  joinedAt: joinedAt ?? DateTime.now(),
);

IspCustomerPage samplePage({
  List<IspCustomerSummary>? customers,
  int total = 1,
  bool hasMore = false,
  List<Plan>? packages,
}) => IspCustomerPage(
  customers: customers ?? [summary()],
  total: total,
  offset: 0,
  hasMore: hasMore,
  packages: packages,
);

IspCustomerDetail sampleDetail({String status = 'active'}) => IspCustomerDetail(
  id: 'c-1',
  name: 'Md. Abdul Rahman Chowdhury (Special Account)',
  status: status,
  phone: '01711000111',
  email: 'alice@example.test',
  address: 'House 12, Road 4, Mirpur DOHS, Dhaka 1216',
  joinedAt: DateTime(2025, 1, 15),
  expiry: DateTime(2026, 12, 31),
  package: const Plan('Starter 10', 10, 5, 500, id: 'pkg-1'),
  outstandingDue: 60,
  latestBill: Invoice(
    'bill-1',
    DateTime(2026, 10, 1),
    500,
    false,
    status: 'Unpaid',
    due: DateTime(2026, 10, 20),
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
  // Access & security (spec 10, 14, 18 items 1–6).
  // ---------------------------------------------------------------------
  test('1. ISP Admin with a valid tenant loads the customer list', () async {
    final now = DateTime.now();
    final h = Harness()
      ..role = 'isp_admin'
      ..customerRows = [
        customerRow(
          'c1',
          name: 'Alice Rahman',
          status: 'active',
          phone: '01711',
          packageId: 'pkg-1',
          created: now,
        ),
        customerRow(
          'c2',
          name: 'Bob Chowdhury',
          status: 'suspended',
          phone: '01722',
          packageId: 'pkg-2',
          created: now.subtract(const Duration(minutes: 1)),
        ),
      ]
      ..packageRows = [
        {
          'id': 'pkg-1',
          'name': 'Starter 10',
          'monthly_price': 500,
          'tenant_id': tenantId,
        },
        {
          'id': 'pkg-2',
          'name': 'Pro 50',
          'monthly_price': 900,
          'tenant_id': tenantId,
        },
      ]
      ..billRows = [
        {
          'customer_id': 'c1',
          'amount': 100,
          'paid': 40,
          'billing_month': '2026-09-01',
          'status': 'partial',
          'tenant_id': tenantId,
        },
      ];
    await h.login();
    expect(
      RouteGuard.decideById(h.api.userContext, 'tenant.customers').allowed,
      isTrue,
    );

    final page = await h.api.loadIspCustomers(const IspCustomerQuery());
    expect(page.customers, hasLength(2));
    expect(page.total, 2);
    expect(page.hasMore, isFalse);
    expect(page.packages, hasLength(2));
    final alice = page.customers.firstWhere((c) => c.id == 'c1');
    expect(alice.name, 'Alice Rahman');
    expect(alice.status, 'active');
    expect(alice.phone, '01711');
    expect(alice.packageName, 'Starter 10');
    expect(alice.monthlyCharge, 500);
    expect(alice.outstandingDue, 60);
    expect(alice.joinedAt, isNotNull);
    await h.client.dispose();
  });

  test('2. ISP Employee with customers.view can load the list', () async {
    final h = Harness()
      ..role = 'isp_employee'
      ..permissions = const ['customers.view'];
    await h.login();
    final context = h.api.userContext!;
    expect(context.can('customers.view'), isTrue);
    expect(RouteGuard.decideById(context, 'tenant.customers').allowed, isTrue);
    expect(allowedIds(context), contains('tenant.customers'));

    final page = await h.api.loadIspCustomers(const IspCustomerQuery());
    expect(page.customers, hasLength(1));
    expect(page.total, 1);
    await h.client.dispose();
  });

  test('3. ISP Employee without the permission is denied', () async {
    final h = Harness()..role = 'isp_employee'; // backend grants nothing
    await h.login();
    final context = h.api.userContext!;
    expect(
      RouteGuard.decideById(context, 'tenant.customers').denial,
      AccessDenial.missingPermission,
    );
    final before = h.requests.length;
    await expectLater(
      h.api.loadIspCustomers(const IspCustomerQuery()),
      throwsA(
        isA<PortalFailure>().having(
          (e) => e.message,
          'message',
          contains('permission'),
        ),
      ),
    );
    await expectLater(
      h.api.loadIspCustomerDetail(customerId),
      throwsA(isA<PortalFailure>()),
    );
    expect(h.requests.length, before); // zero backend requests
    await h.client.dispose();
  });

  test('4. Customer role cannot access the admin Customers module', () async {
    final h = Harness(); // fixture role: customer
    await h.login();
    expect(
      RouteGuard.decideById(h.api.userContext, 'tenant.customers').denial,
      AccessDenial.missingRole,
    );
    expect(RoleNavigationConfig.allowedFor(h.api.userContext), isEmpty);
    final before = h.requests.length;
    await expectLater(
      h.api.loadIspCustomers(const IspCustomerQuery()),
      throwsA(isA<PortalFailure>()),
    );
    await expectLater(
      h.api.loadIspCustomerDetail(customerId),
      throwsA(isA<PortalFailure>()),
    );
    expect(h.requests.length, before); // both fail closed before any query
    await h.client.dispose();
  });

  test('5. Missing tenant fails closed with zero customer requests', () async {
    final h = Harness()
      ..role = 'isp_admin'
      ..omitTenant = true;
    await h.api.discover('ISPA');
    await expectLater(
      h.api.authenticate('customer@example.test', 'password'),
      throwsA(isA<PortalFailure>()),
    );
    expect(h.api.userContext, isNull);
    expect(h.requests.where((r) => r.url.path.endsWith('/customers')), isEmpty);
    await h.client.dispose();
  });

  test('6. List and detail queries are pinned to the session tenant', () async {
    final h = Harness()..role = 'isp_admin';
    await h.login();
    await h.api.loadIspCustomers(const IspCustomerQuery());
    await h.api.loadIspCustomerDetail(customerId);

    final customerReads = h.requests
        .where((r) => r.url.path.endsWith('/customers'))
        .toList();
    expect(customerReads, hasLength(2)); // one list + one detail read
    for (final read in customerReads) {
      expect(read.url.queryParameters['tenant_id'], 'eq.$tenantId');
    }
    // The detail read verifies id AND tenant together.
    final detailRead = customerReads.singleWhere(
      (r) => r.url.queryParameters.containsKey('id'),
    );
    expect(detailRead.url.queryParameters['id'], 'eq.$customerId');
    expect(detailRead.url.queryParameters['tenant_id'], 'eq.$tenantId');
    await h.client.dispose();
  });

  test('customers feature flag denies the module centrally', () async {
    // Route level: the disabled plan feature closes the route.
    final context = ispAdminContext(
      features: {...allFeatures, 'customers': false},
    );
    expect(
      RouteGuard.decideById(context, 'tenant.customers').denial,
      AccessDenial.missingFeature,
    );
    // Service level: the load fails before any backend request.
    final h = Harness()..role = 'isp_admin';
    h.featureFlags['customers'] = false;
    await h.login();
    await expectLater(
      h.api.loadIspCustomers(const IspCustomerQuery()),
      throwsA(isA<PortalFailure>()),
    );
    // The guard's membership re-check may run, but no customer DATA table
    // is ever touched when the plan feature is disabled.
    expect(
      h.requests.where(
        (r) => [
          'customers',
          'packages',
          'bills',
          'payments',
        ].any((t) => r.url.path.endsWith('/$t')),
      ),
      isEmpty,
    );
    await h.client.dispose();
  });

  // ---------------------------------------------------------------------
  // Search, filters, pagination (spec 4–6, 18 items 7–10).
  // ---------------------------------------------------------------------
  test('7. Search runs server-side and is grammar-sanitized', () async {
    final h = Harness()
      ..role = 'isp_admin'
      ..customerRows = [
        customerRow('c1', name: 'Alice Rahman', phone: '01711'),
        customerRow('c2', name: 'Sabbir Ahmed', phone: '01722'),
      ];
    await h.login();
    final page = await h.api.loadIspCustomers(
      const IspCustomerQuery(search: "ali%,('"),
    );
    expect(page.customers, hasLength(1));
    expect(page.customers.single.id, 'c1');
    // The filter was pushed down to PostgREST, not applied client-side,
    // and grammar characters never reach the `or()` payload.
    final read = h.requests
        .where((r) => r.url.path.endsWith('/customers'))
        .last;
    final orFilter = read.url.queryParameters['or']!;
    expect(orFilter, contains('name.ilike'));
    expect(orFilter, contains('%ali%'));
    expect(orFilter, isNot(contains("'")));
    expect(orFilter, isNot(contains('%(')));
    await h.client.dispose();
  });

  test('8. Status and package filters use actual backend values', () async {
    final h = Harness()
      ..role = 'isp_admin'
      ..customerRows = [
        customerRow('c1', name: 'Active One', status: 'active'),
        customerRow('c2', name: 'Suspended One', status: 'suspended'),
        customerRow(
          'c3',
          name: 'Pro One',
          status: 'active',
          packageId: 'pkg-2',
        ),
      ];
    await h.login();

    final suspended = await h.api.loadIspCustomers(
      const IspCustomerQuery(status: 'suspended'),
    );
    expect(suspended.customers, hasLength(1));
    expect(suspended.customers.single.id, 'c2');
    expect(
      h.requests
          .where((r) => r.url.queryParameters.containsKey('status'))
          .last
          .url
          .queryParameters['status'],
      'eq.suspended',
    );

    final pro = await h.api.loadIspCustomers(
      const IspCustomerQuery(packageId: 'pkg-2'),
    );
    expect(pro.customers, hasLength(1));
    expect(pro.customers.single.id, 'c3');
    expect(
      h.requests
          .where((r) => r.url.queryParameters.containsKey('package_id'))
          .last
          .url
          .queryParameters['package_id'],
      'eq.pkg-2',
    );
    await h.client.dispose();
  });

  test('9. Page dues come from ONE batched bills query (no N+1)', () async {
    final h = Harness()
      ..role = 'isp_admin'
      ..customerRows = [
        customerRow('c1', name: 'Partial Payer'),
        customerRow('c2', name: 'Paid Payer'),
      ]
      ..billRows = [
        {
          'customer_id': 'c1',
          'amount': 100,
          'paid': 40,
          'billing_month': '2026-09-01',
          'status': 'partial',
        },
        {
          'customer_id': 'c2',
          'amount': 50,
          'paid': 50,
          'billing_month': '2026-09-01',
          'status': 'paid',
        },
        {
          'customer_id': 'stranger',
          'amount': 999,
          'paid': 0,
          'billing_month': '2026-09-01',
          'status': 'unpaid',
        },
      ];
    await h.login();
    final page = await h.api.loadIspCustomers(const IspCustomerQuery());
    expect(page.customers.firstWhere((c) => c.id == 'c1').outstandingDue, 60);
    expect(page.customers.firstWhere((c) => c.id == 'c2').outstandingDue, 0);
    expect(page.customers.any((c) => c.id == 'stranger'), isFalse);
    expect(
      h.requests.where((r) => r.url.path.endsWith('/bills')),
      hasLength(1),
    );
    await h.client.dispose();
  });

  test('10. Pagination windows never duplicate customers', () async {
    final now = DateTime.now();
    final h = Harness()
      ..role = 'isp_admin'
      ..customerRows = [
        for (var i = 0; i < 8; i++)
          customerRow(
            'c$i',
            name: 'Customer $i',
            created: now.subtract(Duration(minutes: i)),
          ),
      ];
    await h.login();
    final pageOne = await h.api.loadIspCustomers(
      const IspCustomerQuery(limit: 5),
    );
    expect(pageOne.customers, hasLength(5));
    expect(pageOne.total, 8);
    expect(pageOne.hasMore, isTrue);

    final pageTwo = await h.api.loadIspCustomers(
      const IspCustomerQuery(offset: 5, limit: 5),
    );
    expect(pageTwo.customers, hasLength(3));
    expect(pageTwo.hasMore, isFalse);

    final idsOne = {for (final c in pageOne.customers) c.id};
    final idsTwo = {for (final c in pageTwo.customers) c.id};
    expect(idsOne.intersection(idsTwo), isEmpty);
    expect({...idsOne, ...idsTwo}.length, 8);

    final secondRead = h.requests
        .where(
          (r) =>
              r.url.path.endsWith('/customers') &&
              r.url.queryParameters.containsKey('offset'),
        )
        .last;
    expect(secondRead.url.queryParameters['offset'], '5');
    expect(secondRead.url.queryParameters['limit'], '5');
    await h.client.dispose();
  });

  // ---------------------------------------------------------------------
  // Customer detail (spec 7–8, 18 items 14–15).
  // ---------------------------------------------------------------------
  test('14. Customer detail loads for a same-tenant customer', () async {
    final h = Harness()
      ..role = 'isp_admin'
      ..customerRows = [
        customerRow(
          customerId,
          name: 'Customer A',
          phone: '0123',
          email: 'customer@example.test',
          address: 'House 5, Road 2, Uttara',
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
        {
          'id': 'b1',
          'customer_id': customerId,
          'amount': 100.20,
          'paid': 40.05,
          'billing_month': '2026-09-01',
          // Keep this partial-but-not-overdue fixture future-dated so the
          // derived invoice status stays deterministic across calendar days.
          'due_date': '2026-12-20',
          'status': 'partial',
          'tenant_id': tenantId,
        },
        {
          'id': 'b0',
          'customer_id': customerId,
          'amount': 500,
          'paid': 500,
          'billing_month': '2026-08-01',
          'due_date': '2026-09-20',
          'status': 'paid',
          'tenant_id': tenantId,
        },
      ]
      ..paymentRows = [
        {
          'id': 'p1',
          'customer_id': customerId,
          'amount': 900,
          'method': 'cash',
          'status': 'refunded',
          'payment_date': '2026-10-22',
          'created_at': '2026-10-20T00:00:00Z',
          'tenant_id': tenantId,
        },
      ];
    await h.login();
    final detail = await h.api.loadIspCustomerDetail(customerId);
    expect(detail.name, 'Customer A');
    expect(detail.phone, '0123');
    expect(detail.email, 'customer@example.test');
    expect(detail.address, 'House 5, Road 2, Uttara');
    expect(detail.status, 'active');
    expect(detail.package?.name, 'Starter 10');
    expect(detail.package?.price, 500);
    expect(detail.outstandingDue, closeTo(60.15, 0.000001));
    expect(detail.billingUnavailable, isFalse);
    expect(detail.latestBill?.amount, 100.20);
    expect(detail.latestBill?.paid, isFalse);
    expect(detail.latestBill?.paidAmount, 40.05);
    expect(detail.latestBill?.status, 'Partial');
    expect(detail.recentPayments, hasLength(1));
    expect(detail.recentPayments.single.amount, 900);
    expect(detail.recentPayments.single.status, 'Refunded');
    expect(detail.recentPayments.single.date, DateTime(2026, 10, 22));
    expect(h.rpcParams['customer_outstanding'], {'target': customerId});

    // Every supporting read is tenant-pinned too.
    for (final read in h.requests.where(
      (r) => [
        'packages',
        'bills',
        'payments',
      ].any((t) => r.url.path.endsWith('/$t')),
    )) {
      expect(
        read.url.queryParameters['tenant_id'],
        'eq.$tenantId',
        reason: read.url.path,
      );
    }
    await h.client.dispose();
  });

  test(
    '14b. missing financial permission issues no bill or payment reads',
    () async {
      final h = Harness()
        ..role = 'isp_employee'
        ..permissions = ['customers.view'];
      await h.login();

      final detail = await h.api.loadIspCustomerDetail(customerId);

      expect(detail.outstandingDue, isNull);
      expect(detail.latestBill, isNull);
      expect(detail.recentPayments, isEmpty);
      expect(detail.billingUnavailable, isFalse);
      expect(h.rpcCount('customer_outstanding'), 0);
      expect(
        h.requests.where(
          (request) =>
              request.url.path.endsWith('/bills') ||
              request.url.path.endsWith('/payments'),
        ),
        isEmpty,
      );
      await h.client.dispose();
    },
  );

  test(
    '14c. billing feature disabled issues no outstanding or invoice read',
    () async {
      final h = Harness()
        ..role = 'isp_admin'
        ..featureFlags['billing'] = false;
      await h.login();

      final detail = await h.api.loadIspCustomerDetail(customerId);

      expect(detail.outstandingDue, isNull);
      expect(detail.latestBill, isNull);
      expect(h.rpcCount('customer_outstanding'), 0);
      expect(
        h.requests.where((request) => request.url.path.endsWith('/bills')),
        isEmpty,
      );
      await h.client.dispose();
    },
  );

  test(
    '14c2. billing permission does not grant payment history access',
    () async {
      final h = Harness()
        ..role = 'isp_employee'
        ..permissions = ['customers.view', 'billing.view'];
      await h.login();

      final detail = await h.api.loadIspCustomerDetail(customerId);

      expect(detail.outstandingDue, isNotNull);
      expect(h.rpcCount('customer_outstanding'), 1);
      expect(
        h.requests.where((request) => request.url.path.endsWith('/bills')),
        hasLength(1),
      );
      expect(
        h.requests.where((request) => request.url.path.endsWith('/payments')),
        isEmpty,
      );
      await h.client.dispose();
    },
  );

  test(
    '14d. failed balance RPC stays unavailable instead of becoming zero',
    () async {
      final h = Harness()
        ..role = 'isp_admin'
        ..customerOutstandingError = 'XX000';
      await h.login();

      final detail = await h.api.loadIspCustomerDetail(customerId);

      expect(detail.outstandingDue, isNull);
      expect(detail.billingUnavailable, isTrue);
      await h.client.dispose();
    },
  );

  test('15. Cross-tenant and forged detail ids fail closed', () async {
    final h = Harness()
      ..role = 'isp_admin'
      ..customerRows = [
        customerRow(
          'foreign',
          name: 'Other Tenant Customer',
          tenant: '99999999-9999-4999-8999-999999999999',
        ),
      ];
    await h.login();
    await expectLater(
      h.api.loadIspCustomerDetail('foreign'),
      throwsA(
        isA<PortalFailure>().having(
          (e) => e.message,
          'message',
          contains('not found'),
        ),
      ),
    );
    await expectLater(
      h.api.loadIspCustomerDetail('does-not-exist'),
      throwsA(isA<PortalFailure>()),
    );
    // Both attempts were pinned to the session tenant — never to the row's
    // tenant and never to whatever id the route supplied.
    final detailReads = h.requests
        .where(
          (r) =>
              r.url.path.endsWith('/customers') &&
              r.url.queryParameters.containsKey('id'),
        )
        .toList();
    expect(detailReads, hasLength(2));
    for (final read in detailReads) {
      expect(read.url.queryParameters['tenant_id'], 'eq.$tenantId');
    }
    await h.client.dispose();
  });

  test('16. Unknown status never becomes Active', () async {
    expect(IspCustomerStatus.labelOf('active'), 'Active');
    expect(IspCustomerStatus.labelOf('pending'), 'Pending');
    expect(IspCustomerStatus.labelOf('offline'), 'Offline');
    expect(IspCustomerStatus.labelOf('inactive'), 'Inactive');
    expect(IspCustomerStatus.labelOf('suspended'), 'Suspended');
    expect(IspCustomerStatus.labelOf('expired'), 'Expired');
    expect(IspCustomerStatus.labelOf('disconnected'), 'Disconnected');
    expect(IspCustomerStatus.labelOf('weird_status'), 'Other');
    expect(IspCustomerStatus.labelOf(''), 'Other');
    expect(IspCustomerStatus.labelOf('   '), 'Other');
    expect(IspCustomerStatus.isActive('weird_status'), isFalse);
    expect(IspCustomerStatus.isActive('active'), isTrue);

    final h = Harness()
      ..role = 'isp_admin'
      ..customerRows = [
        customerRow('c9', name: 'Odd Status', status: 'weird_status'),
      ];
    await h.login();
    final page = await h.api.loadIspCustomers(const IspCustomerQuery());
    expect(page.customers.single.status, 'weird_status'); // raw kept
    expect(
      IspCustomerStatus.labelOf(page.customers.single.status),
      'Other', // and it displays as Other
    );
    await h.client.dispose();
  });

  // ---------------------------------------------------------------------
  // Screen states (spec 12, 16, 18 items 11–13, 16b, 17).
  // ---------------------------------------------------------------------
  testWidgets('11. load-more appends and pull-to-refresh resets to page 1', (
    tester,
  ) async {
    final session = FakeCustomersSession(
      customersLoader: (query) {
        if (query.offset == 0) {
          return Future.value(
            IspCustomerPage(
              customers: [
                summary(id: 'c-1', name: 'First Customer'),
                summary(id: 'c-2', name: 'Second Customer'),
              ],
              total: 3,
              offset: 0,
              hasMore: true,
              packages: const [],
            ),
          );
        }
        return Future.value(
          IspCustomerPage(
            customers: [summary(id: 'c-3', name: 'Third Customer')],
            total: 3,
            offset: query.offset,
            hasMore: false,
            packages: const [],
          ),
        );
      },
    );
    final state = AppState(SnapshotRepository(), service: session);
    await tester.pumpWidget(screenHost(state, const IspCustomersScreen()));
    await tester.pump();
    await tester.pump();
    expect(find.text('First Customer'), findsOneWidget);
    expect(find.text('Third Customer'), findsNothing);

    await tester.ensureVisible(find.text('Load more'));
    await tester.tap(find.text('Load more'));
    await tester.pump();
    await tester.pump();
    expect(find.text('Third Customer'), findsOneWidget);
    expect(session.queries.last.offset, 2);

    await tester.fling(find.byType(ListView), const Offset(0, 320), 1000);
    await tester.pumpAndSettle();
    expect(session.queries.last.offset, 0); // refresh restarted at page 1
    expect(find.text('Third Customer'), findsNothing);
    expect(find.text('First Customer'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('12. empty backend renders the empty state', (tester) async {
    final session = FakeCustomersSession(
      customersLoader: (_) =>
          Future.value(samplePage(customers: const [], total: 0)),
    );
    final state = AppState(SnapshotRepository(), service: session);
    await tester.pumpWidget(screenHost(state, const IspCustomersScreen()));
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('No customers yet'), findsOneWidget);
    expect(find.text('0 customers'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('13. error state shows retry that reloads', (tester) async {
    // No loader: every load fails with ServiceUnavailable.
    final session = FakeCustomersSession();
    final state = AppState(SnapshotRepository(), service: session);
    await tester.pumpWidget(screenHost(state, const IspCustomersScreen()));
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

  testWidgets('16b. unknown status renders an Other badge, never Active', (
    tester,
  ) async {
    final session = FakeCustomersSession(
      customersLoader: (_) => Future.value(
        samplePage(
          customers: [
            summary(id: 'c9', name: 'Odd Status', status: 'weird_status'),
          ],
          total: 1,
        ),
      ),
    );
    final state = AppState(SnapshotRepository(), service: session);
    await tester.pumpWidget(screenHost(state, const IspCustomersScreen()));
    await tester.pump();
    await tester.pump();
    expect(find.widgetWithText(StatusBadge, 'Other'), findsOneWidget);
    expect(find.widgetWithText(StatusBadge, 'Active'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('16c. connection overview always shows the real service status', (
    tester,
  ) async {
    final session = FakeCustomersSession(
      detailLoader: (_) => Future.value(
        const IspCustomerDetail(
          id: 'c-10',
          name: 'Disconnected customer',
          status: 'disconnected',
        ),
      ),
    );
    final state = AppState(SnapshotRepository(), service: session);
    await tester.pumpWidget(
      screenHost(state, const CustomerDetailScreen(customerId: 'c-10')),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('Connection'), findsOneWidget);
    expect(find.text('Service status'), findsOneWidget);
    expect(find.text('Disconnected'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets(
    '16d. billing overview displays authoritative due and invoice facts',
    (tester) async {
      final session = FakeCustomersSession(
        context: ispAdminContext(),
        detailLoader: (_) => Future.value(
          IspCustomerDetail(
            id: 'c-billing',
            name: 'Billing customer',
            status: 'active',
            outstandingDue: 60.25,
            latestBill: Invoice(
              'bill-current',
              DateTime(2026, 10, 1),
              100.50,
              false,
              status: 'Partial',
              due: DateTime(2026, 10, 20),
              paidAmount: 40.25,
            ),
            recentPayments: [
              Payment(
                DateTime(2026, 10, 22),
                40.25,
                'bKash',
                status: 'Successful',
              ),
            ],
          ),
        ),
      );
      final state = AppState(SnapshotRepository(), service: session);
      await tester.pumpWidget(
        screenHost(state, const CustomerDetailScreen(customerId: 'c-billing')),
      );
      await tester.pump();
      await tester.pump();

      expect(find.text('Billing Summary'), findsOneWidget);
      expect(find.text('৳ 60.25'), findsOneWidget);
      expect(find.text('Partial'), findsOneWidget);
      expect(find.text('৳ 100.50'), findsOneWidget);
      expect(find.text('৳ 40.25'), findsWidgets);
      expect(find.textContaining('Last payment summary'), findsOneWidget);
      expect(find.text('View payments'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      state.dispose();
    },
  );

  testWidgets('16e. unavailable billing balance is never rendered as zero', (
    tester,
  ) async {
    final session = FakeCustomersSession(
      context: ispAdminContext(),
      detailLoader: (_) => Future.value(
        const IspCustomerDetail(
          id: 'c-unavailable',
          name: 'Unknown balance',
          status: 'active',
          billingUnavailable: true,
        ),
      ),
    );
    final state = AppState(SnapshotRepository(), service: session);
    await tester.pumpWidget(
      screenHost(
        state,
        const CustomerDetailScreen(customerId: 'c-unavailable'),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.text('Unavailable'), findsOneWidget);
    expect(
      find.text('Billing balance could not be loaded. Retry customer details.'),
      findsOneWidget,
    );
    expect(find.text('৳ 0'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('16f. employee without billing permission sees no finances', (
    tester,
  ) async {
    final session = FakeCustomersSession(
      context: ispStaffContext(permissions: ['customers.view']),
      detailLoader: (_) => Future.value(sampleDetail()),
    );
    final state = AppState(SnapshotRepository(), service: session);
    await tester.pumpWidget(
      screenHost(state, const CustomerDetailScreen(customerId: 'c-1')),
    );
    await tester.pump();
    await tester.pump();

    expect(find.text('Billing Summary'), findsNothing);
    expect(find.text('Recent Payments'), findsNothing);
    expect(find.text('View invoices'), findsNothing);
    expect(find.text('View payments'), findsNothing);
    expect(find.text('Outstanding due'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets(
    '16g. financial detail is hidden after permission context changes',
    (tester) async {
      final session = FakeCustomersSession(
        context: ispAdminContext(),
        detailLoader: (_) => Future.value(sampleDetail()),
      );
      final state = AppState(SnapshotRepository(), service: session);
      await tester.pumpWidget(
        screenHost(state, const CustomerDetailScreen(customerId: 'c-1')),
      );
      await tester.pump();
      await tester.pump();
      expect(find.text('Billing Summary'), findsOneWidget);
      expect(find.text('৳ 60'), findsOneWidget);

      session.updateContext(ispStaffContext(permissions: ['customers.view']));
      state.notifyListeners();
      await tester.pump();
      await tester.pump();
      await tester.pump();

      expect(session.detailIds, hasLength(2));
      expect(find.text('Billing Summary'), findsNothing);
      expect(find.text('৳ 60'), findsNothing);
      expect(find.text('Recent Payments'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      state.dispose();
    },
  );

  testWidgets('17. list and detail fit 320px without horizontal overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    // List with long values in every slot.
    final listSession = FakeCustomersSession(
      customersLoader: (_) => Future.value(
        samplePage(
          customers: [
            summary(
              id: 'c-very-long-identifier-0001',
              name: 'Md. Abdul Rahman Chowdhury (Special Account Holder)',
              status: 'suspended',
              outstandingDue: 12345,
            ),
            summary(id: 'c2', name: 'Second Customer', status: 'expired'),
          ],
          total: 2,
        ),
      ),
    );
    final listState = AppState(SnapshotRepository(), service: listSession);
    await tester.pumpWidget(screenHost(listState, const IspCustomersScreen()));
    await tester.pump();
    await tester.pump();
    expect(find.text('2 customers'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    listState.dispose();

    // Detail with long profile/billing values.
    final detailSession = FakeCustomersSession(
      context: ispAdminContext(),
      detailLoader: (_) => Future.value(sampleDetail()),
    );
    final detailState = AppState(SnapshotRepository(), service: detailSession);
    await tester.pumpWidget(
      screenHost(detailState, const CustomerDetailScreen(customerId: 'c-1')),
    );
    await tester.pump();
    await tester.pump();
    expect(find.text('Billing Summary'), findsOneWidget);
    expect(find.text('Recent Payments'), findsOneWidget);
    expect(detailSession.detailIds, ['c-1']);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    detailState.dispose();
  });
}
