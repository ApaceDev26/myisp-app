import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:apace_isp/core/models/isp_billing.dart';
import 'package:apace_isp/core/models/isp_customers.dart';
import 'package:apace_isp/core/models/isp_dashboard.dart';
import 'package:apace_isp/core/models/isp_due.dart';
import 'package:apace_isp/core/models/isp_payments.dart';
import 'package:apace_isp/core/models/isp_record_payment.dart';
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
import 'package:apace_isp/features/dashboard/isp_dashboard_screen.dart';
import 'package:apace_isp/features/due/isp_due_screen.dart';
import 'package:apace_isp/features/payments/isp_payments_screen.dart';
import 'package:apace_isp/features/payments/record_payment_screen.dart';

// Shared fixtures: the mock Supabase harness (phase-6, now atomic-RPC
// aware), the bills-row/invoice helpers, the customer row fixture, the
// constructed context builders + AppScope host (navigation) and the
// dashboard snapshot. No production credentials anywhere.
import 'billing_module_test.dart' show billRow, invoice;
import 'customers_module_test.dart' show customerRow;
import 'due_module_test.dart' show dueItem, duePage;
import 'isp_dashboard_test.dart' show sampleSnapshot;
import 'navigation_test.dart';
import 'phase6_test.dart';

// ---------------------------------------------------------------------------
// Service-level fixtures (real SupabasePortalService against the mock HTTP
// harness, so the actual single atomic RPC flow is exercised end to end).
// ---------------------------------------------------------------------------

/// One admin session pinned to a single unpaid invoice (default:
/// total ৳1000, already paid ৳300 → remaining ৳700).
Harness recordHarness({
  num amount = 1000,
  num paid = 300,
  String status = 'partial',
  String role = 'isp_admin',
  List<String>? permissions,
  List<Map<String, dynamic>>? payments,
}) {
  final h = Harness()
    ..role = role
    ..customerRows = [
      customerRow('c1', name: 'Alice Rahman', phone: '01711000111'),
    ]
    ..billRows = [
      billRow(
        'b1',
        customerId: 'c1',
        amount: amount,
        paid: paid,
        status: status,
      ),
    ];
  if (permissions != null) h.permissions = permissions;
  h.paymentRows = [...?payments];
  return h;
}

/// One record-payment attempt through the real service contract.
Future<RecordPaymentResult> record(
  Harness h, {
  String invoiceId = 'b1',
  String customerId = 'c1',
  num amount = 400,
  IspPaymentMethod method = IspPaymentMethod.cash,
  String? ref,
  String idempotencyKey = '00000000-0000-4000-8000-000000000abc',
}) => h.api.recordPayment(
  RecordPaymentRequest(
    invoiceId: invoiceId,
    customerId: customerId,
    amount: amount,
    method: method,
    idempotencyKey: idempotencyKey,
    transactionId: ref,
  ),
);

/// Every DIRECT table write (invoice UPDATE / payment INSERT). Phase 11:
/// the client must never issue one — all mutation flows through the
/// atomic RPC — so this set stays empty on every path, success included.
List<http.Request> writes(Harness h) => [
  for (final r in h.requests)
    if ((r.method == 'PATCH' || r.method == 'POST') &&
        (r.url.path.endsWith('/bills') || r.url.path.endsWith('/payments')))
      r,
];

/// The single atomic mutation the record-payment flow may issue — the
/// security-critical set that must contain EXACTLY ONE entry per attempt
/// (and nothing at all before any client-side rejection).
List<http.Request> rpcCalls(Harness h) => [
  for (final r in h.requests)
    if (r.method == 'POST' && r.url.path.endsWith('/record_tenant_payment')) r,
];

// ---------------------------------------------------------------------------
// Widget-level fixtures (no HTTP at all: a scripted session stub).
// ---------------------------------------------------------------------------

/// Session stub serving the record-payment contract with scripted results —
/// counts every load and every mutation attempt, so tests can prove both
/// "canonical refresh happened" and "denied flows issued ZERO requests".
class FakeRecordSession extends UnconnectedPortalService
    implements TenantSession {
  FakeRecordSession({
    required UserContext? context,
    this.detail,
    this.onRecord,
    this.invoices,
    this.paymentPage,
    this.dues,
    this.dashboardSnapshot,
    this.customerDetail,
  }) : sessionContext = context;

  final UserContext? sessionContext;
  IspInvoiceDetail? detail;
  FutureOr<RecordPaymentResult> Function(RecordPaymentRequest request)?
  onRecord;
  IspInvoicePage? invoices;
  IspPaymentPage? paymentPage;
  IspDuePage? dues;
  IspDashboardSnapshot? dashboardSnapshot;
  IspCustomerDetail? customerDetail;

  int detailLoads = 0;
  int invoiceLoads = 0;
  int paymentLoads = 0;
  int dueLoads = 0;
  int dashboardLoads = 0;
  int customerDetailLoads = 0;
  final recordRequests = <RecordPaymentRequest>[];

  @override
  UserContext? get userContext => sessionContext;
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
  Future<IspInvoiceDetail> loadIspInvoiceDetail(String invoiceId) {
    detailLoads++;
    final loaded = detail;
    if (loaded == null) {
      return Future<IspInvoiceDetail>.error(const ServiceUnavailable());
    }
    return Future<IspInvoiceDetail>.value(loaded);
  }

  @override
  Future<RecordPaymentResult> recordPayment(RecordPaymentRequest request) {
    recordRequests.add(request);
    final callback = onRecord;
    if (callback == null) {
      return Future<RecordPaymentResult>.error(const ServiceUnavailable());
    }
    return Future<RecordPaymentResult>.value(callback(request));
  }

  @override
  Future<IspInvoicePage> loadIspInvoices(IspInvoiceQuery query) {
    invoiceLoads++;
    return Future<IspInvoicePage>.value(
      invoices ??
          const IspInvoicePage(
            invoices: [],
            total: 0,
            offset: 0,
            hasMore: false,
          ),
    );
  }

  @override
  Future<IspPaymentPage> loadIspPayments(IspPaymentQuery query) {
    paymentLoads++;
    return Future<IspPaymentPage>.value(
      paymentPage ??
          const IspPaymentPage(
            payments: [],
            total: 0,
            offset: 0,
            hasMore: false,
          ),
    );
  }

  @override
  Future<IspDuePage> loadIspDues(IspDueQuery query) {
    dueLoads++;
    return Future<IspDuePage>.value(dues ?? duePage(items: const []));
  }

  @override
  Future<IspDashboardSnapshot> loadIspDashboard() {
    dashboardLoads++;
    return Future<IspDashboardSnapshot>.value(
      dashboardSnapshot ?? sampleSnapshot(),
    );
  }

  @override
  Future<IspCustomerDetail> loadIspCustomerDetail(String customerId) {
    customerDetailLoads++;
    final loaded = customerDetail;
    if (loaded == null) {
      return Future<IspCustomerDetail>.error(const ServiceUnavailable());
    }
    return Future<IspCustomerDetail>.value(loaded);
  }
}

/// Authoritative invoice context: total ৳1000, paid ৳300 → remaining ৳700.
IspInvoiceDetail recordDetail({
  String id = 'b1',
  num amount = 1000,
  num paid = 300,
  String customerName = 'Alice Rahman',
}) => IspInvoiceDetail(
  invoice: invoice(
    id: id,
    customerId: 'c1',
    amount: amount,
    paidAmount: paid,
    rawStatus: 'partial',
    customerName: customerName,
    customerPhone: '01711000111',
  ),
);

/// Canned canonical success: the numbers come from a supposed backend
/// re-read (paid ৳700 → remaining ৳300), never from the typed amount.
RecordPaymentResult successFor(RecordPaymentRequest request) =>
    RecordPaymentResult(
      state: RecordPaymentState.success,
      message: 'Payment recorded successfully.',
      invoice: invoice(
        id: request.invoiceId,
        customerId: request.customerId,
        amount: 1000,
        paidAmount: 700,
        rawStatus: 'partial',
        customerName: 'Alice Rahman',
      ),
      payment: Payment(
        DateTime.now(),
        request.amount,
        request.method.backendValue,
      ),
    );

/// Two frames: a load resolves on a microtask, its setState needs the
/// next frame.
Future<void> pumps(WidgetTester tester) async {
  await tester.pump();
  await tester.pump();
}

AppState sessionState(FakeRecordSession session) =>
    AppState(SnapshotRepository(), service: session);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  // =========================================================================
  // Access, permissions and feature gate (spec items 1–6, 23, 32).
  // =========================================================================
  test('5. Missing tenant fails with zero mutation calls', () async {
    final h = Harness()
      ..role = 'isp_admin'
      ..omitTenant = true;
    await h.api.discover('ISPA');
    await expectLater(
      h.api.authenticate('customer@example.test', 'password'),
      throwsA(isA<PortalFailure>()),
    );
    expect(h.api.userContext, isNull);
    final before = h.requests.length;
    final result = await record(h);
    expect(result.state, RecordPaymentState.unauthorized);
    expect(result.isSuccess, isFalse);
    expect(h.requests.length, before); // zero backend calls of any kind
    expect(writes(h), isEmpty);
    await h.client.dispose();
  });

  test('4. Customer role can never run the admin mutation', () async {
    final h = Harness()..role = 'customer';
    await h.login();
    final before = h.requests.length;
    final result = await record(h);
    expect(result.state, RecordPaymentState.unauthorized);
    expect(h.requests.length, before); // denied before any data request
    expect(writes(h), isEmpty);
    await h.client.dispose();
  });

  test(
    '3. Employee without payments.create is denied before any request',
    () async {
      final h = recordHarness(
        role: 'isp_employee',
        permissions: const ['billing.view'],
      );
      await h.login();
      final before = h.requests.length;
      final result = await record(h);
      expect(result.state, RecordPaymentState.unauthorized);
      expect(result.message, contains('permission'));
      expect(h.requests.length, before); // thrown before the membership check
      expect(writes(h), isEmpty);
      await h.client.dispose();
    },
  );

  test('2. Employee with explicit payments.create can record', () async {
    final h = recordHarness(
      role: 'isp_employee',
      permissions: const ['billing.view', 'payments.create'],
    );
    await h.login();
    expect(h.api.userContext!.can('payments.create'), isTrue);
    final result = await record(h, amount: 400);
    expect(result.isSuccess, isTrue);
    expect(h.billRows.single['paid'], 700);
    await h.client.dispose();
  });

  test(
    '6. Payments feature disabled → featureDisabled, zero data writes',
    () async {
      final h = recordHarness();
      h.featureFlags['payments'] = false;
      await h.login();
      final result = await record(h, amount: 400);
      expect(result.state, RecordPaymentState.featureDisabled);
      expect(writes(h), isEmpty);
      expect(rpcCalls(h), isEmpty); // the RPC never fires when the gate is off
      // No invoice or ledger table is touched when the plan feature is off.
      expect(h.requests.where((r) => r.url.path.endsWith('/bills')), isEmpty);
      expect(
        h.requests.where((r) => r.url.path.endsWith('/payments')),
        isEmpty,
      );
      await h.client.dispose();
    },
  );

  // =========================================================================
  // Tenant / customer / invoice revalidation (spec items 5, 7–9).
  // =========================================================================
  test(
    '7. One atomic RPC carries invoice identity; no table reads or writes',
    () async {
      final h = recordHarness(amount: 1000, paid: 300);
      await h.login();
      final result = await record(h, amount: 400);
      expect(result.isSuccess, isTrue);

      // Exactly ONE mutation, carrying the full validated payload.
      final rpc = rpcCalls(h);
      expect(rpc, hasLength(1));
      final params = jsonDecode(rpc.single.body) as Map<String, dynamic>;
      expect(params['p_invoice_id'], 'b1');
      expect(params['p_customer_id'], 'c1');
      expect(params['p_amount_cents'], 40000); // integer cents, never float
      expect(params['p_method'], 'cash');
      expect(
        RecordPaymentRules.isUuid(params['p_idempotency_key'].toString()),
        isTrue,
      );

      // The canonical invoice arrives INSIDE the envelope: the client does
      // no pre-read, no canonical re-read and never writes a table itself.
      expect(
        h.requests.where(
          (r) => r.method == 'GET' && r.url.path.endsWith('/bills'),
        ),
        isEmpty,
      );
      expect(writes(h), isEmpty);
      await h.client.dispose();
    },
  );

  test('8. Cross-tenant invoice fails closed with zero writes', () async {
    final h = recordHarness();
    h.billRows = [
      billRow(
        'b1',
        customerId: 'c1',
        amount: 1000,
        paid: 300,
        tenant: '99999999-9999-4999-8999-999999999999',
      ),
    ];
    await h.login();
    final result = await record(h, amount: 400);
    expect(result.state, RecordPaymentState.invoiceNotFound);
    expect(result.isSuccess, isFalse);
    expect(writes(h), isEmpty);
    await h.client.dispose();
  });

  test('9. Customer/invoice relation mismatch is rejected', () async {
    final h = recordHarness(); // invoice belongs to c1
    await h.login();
    final result = await record(h, customerId: 'c2', amount: 400);
    expect(result.state, RecordPaymentState.validationFailed);
    expect(result.message, contains('different customer'));
    expect(writes(h), isEmpty);
    await h.client.dispose();
  });

  // =========================================================================
  // Amount validation (spec items 6, 10–14).
  // =========================================================================
  test('10. Zero amount fails before any backend request', () async {
    final h = recordHarness();
    await h.login();
    final before = h.requests.length;
    final result = await record(h, amount: 0);
    expect(result.state, RecordPaymentState.validationFailed);
    expect(result.message, 'Payment amount must be greater than zero.');
    expect(h.requests.length, before); // fail closed before ANY request
    expect(writes(h), isEmpty);
    await h.client.dispose();
  });

  test('11. Negative amount fails before any backend request', () async {
    final h = recordHarness();
    await h.login();
    final before = h.requests.length;
    final result = await record(h, amount: -5);
    expect(result.state, RecordPaymentState.validationFailed);
    expect(h.requests.length, before);
    expect(writes(h), isEmpty);
    await h.client.dispose();
  });

  test('12. Amount above the fresh remaining due is rejected', () async {
    final h = recordHarness(amount: 1000, paid: 300); // remaining 700
    await h.login();
    final result = await record(h, amount: 700.01);
    expect(result.state, RecordPaymentState.amountExceedsDue);
    expect(result.message, contains('৳ 700'));
    expect(result.invoice!.remaining, 700); // canonical state attached
    expect(writes(h), isEmpty);
    await h.client.dispose();
  });

  test('13. Exact remaining due is accepted and settles the invoice', () async {
    final h = recordHarness(amount: 1000, paid: 300); // remaining 700
    await h.login();
    final result = await record(h, amount: 700);
    expect(result.isSuccess, isTrue);
    // The overpayment guard lives server-side (row lock + due check inside
    // the RPC): no conditional client UPDATE exists anymore.
    expect(rpcCalls(h), hasLength(1));
    expect(writes(h), isEmpty); // the client never PATCHes bills
    expect(h.billRows.single['paid'], 1000); // no rounding residue
    expect(h.billRows.single['status'], 'paid');
    expect(result.invoice!.remaining, 0);
    await h.client.dispose();
  });

  test(
    '14/15. Partial payment lands cumulatively with remaining > 0',
    () async {
      // Spec example: total 1000, paid 300, new 400 → 700 paid / 300 left.
      final h = recordHarness(amount: 1000, paid: 300);
      await h.login();
      final result = await record(h, amount: 400);
      expect(result.isSuccess, isTrue);
      expect(h.billRows.single['paid'], 700);
      expect(h.billRows.single['status'], 'partial');
      expect(result.invoice!.paidAmount, 700);
      expect(result.invoice!.remaining, 300);
      expect(result.invoice!.statusLabel(), 'Partial');
      await h.client.dispose();
    },
  );

  test('16. Full settlement reaches exactly zero remaining', () async {
    // Spec example: total 1000, paid 700, new 300 → 1000 / 0 / Paid.
    final h = recordHarness(amount: 1000, paid: 700, status: 'partial');
    await h.login();
    final result = await record(h, amount: 300);
    expect(result.isSuccess, isTrue);
    expect(h.billRows.single['paid'], 1000);
    expect(h.billRows.single['status'], 'paid');
    expect(result.invoice!.paidAmount, 1000);
    expect(result.invoice!.remaining, 0);
    expect(result.invoice!.statusLabel(), 'Paid');
    await h.client.dispose();
  });

  // =========================================================================
  // Ledger integrity, idempotency and concurrency (spec items 11, 14, 17–20).
  // =========================================================================
  test('17. Historical payments are preserved; paid is cumulative', () async {
    final h = recordHarness(
      amount: 1000,
      paid: 300,
      payments: [
        {
          'id': 'p0',
          'tenant_id': tenantId,
          'customer_id': 'c1',
          'amount': 300,
          'method': 'cash',
          'status': 'successful',
          'created_at': '2026-09-01T10:00:00Z',
        },
      ],
    );
    await h.login();
    final result = await record(h, amount: 400);
    expect(result.isSuccess, isTrue);
    expect(h.paymentRows, hasLength(2));
    expect(h.paymentRows.first['id'], 'p0');
    expect(h.paymentRows.first['amount'], 300); // untouched
    expect(h.billRows.single['paid'], 700); // 300 + 400 — never just 400
    await h.client.dispose();
  });

  test(
    '18b. Duplicate reference comes back as a typed refusal, no rows',
    () async {
      final h = recordHarness(amount: 1000, paid: 300)
        ..rpcForceCode = 'duplicate_reference';
      await h.login();
      final result = await record(h, amount: 400, ref: 'TXN-DUP');
      expect(result.state, RecordPaymentState.duplicate);
      expect(result.isSuccess, isFalse);
      expect(result.message, contains('already recorded'));
      expect(h.paymentRows, isEmpty); // no ledger row created
      expect(h.billRows.single['paid'], 300); // no credit either — atomic
      expect(writes(h), isEmpty);
      await h.client.dispose();
    },
  );

  test(
    '19. Rival collector that committed first is refused canonically',
    () async {
      // Staff A loads ৳700 remaining; before A submits, staff B pushes paid
      // to ৳900. The RPC re-checks against the LOCKED row, so ৳400 no longer
      // fits the ৳100 due: nothing is written and the canonical state comes
      // back attached — the race the old conditional UPDATE used to own.
      final h = recordHarness(amount: 1000, paid: 300);
      await h.login();
      h.billRows.single['paid'] = 900; // the rival's committed write
      final result = await record(h, amount: 400);
      expect(result.state, RecordPaymentState.amountExceedsDue);
      expect(result.message, contains('৳ 100'));
      expect(result.invoice!.paidAmount, 900); // canonical rival state
      expect(result.invoice!.remaining, 100);
      expect(h.paymentRows, isEmpty); // nothing was invented
      expect(h.billRows.single['paid'], 900); // only the rival's write stands
      expect(h.billRows.single['status'], 'partial');
      expect(writes(h), isEmpty);
      await h.client.dispose();
    },
  );

  test('20. Already-settled invoice rejects another payment', () async {
    final h = recordHarness(amount: 1000, paid: 1000, status: 'paid');
    await h.login();
    final result = await record(h, amount: 50);
    expect(result.state, RecordPaymentState.alreadySettled);
    expect(result.invoice!.remaining, 0);
    expect(writes(h), isEmpty);
    await h.client.dispose();
  });

  // =========================================================================
  // Method / reference contract and canonical result (spec items 9, 21–23).
  // =========================================================================
  test('21. Only contract-supported payment methods are ever sent', () async {
    expect(
      {for (final m in IspPaymentMethod.values) m.backendValue},
      {'cash', 'bkash', 'nagad', 'rocket', 'bank', 'card'},
    );
    // Unknown input falls back to the safe default — never a foreign value.
    expect(IspPaymentMethod.parse('bitcoin'), IspPaymentMethod.cash);
    expect(IspPaymentMethod.parse(null), IspPaymentMethod.cash);

    final h = recordHarness(amount: 1000, paid: 700);
    await h.login();
    final result = await record(h, amount: 300, method: IspPaymentMethod.bkash);
    expect(result.isSuccess, isTrue);
    expect(h.paymentRows.single['method'], 'bkash');
    await h.client.dispose();
  });

  test(
    '22. Reference is optional by contract and stored when supplied',
    () async {
      // No required-reference rule exists in the current contract: an empty
      // reference is a valid manual collection…
      final h = recordHarness(amount: 1000, paid: 700);
      await h.login();
      final plain = await record(h, amount: 300);
      expect(plain.isSuccess, isTrue);
      expect(h.paymentRows.single.containsKey('transaction_id'), isFalse);

      // …and a supplied one is persisted on the ledger row.
      final h2 = recordHarness(amount: 1000, paid: 700);
      await h2.login();
      final withRef = await record(h2, amount: 300, ref: 'TXN-2026-001');
      expect(withRef.isSuccess, isTrue);
      expect(h2.paymentRows.single['transaction_id'], 'TXN-2026-001');
      // The ledger status a recorded admin collection writes: `verified`.
      expect(h2.paymentRows.single['status'], 'verified');
      await h.client.dispose();
      await h2.client.dispose();
    },
  );

  test(
    '23. Success returns canonical backend state, not optimistic values',
    () async {
      final h = recordHarness(amount: 1000, paid: 700);
      await h.login();
      final result = await record(h, amount: 300);
      expect(result.isSuccess, isTrue);
      expect(result.payment, isNotNull);
      expect(result.payment!.amount, 300);
      expect(result.payment!.method, 'cash');
      expect(result.payment!.status, 'Verified'); // ledger status `verified`
      expect(result.invoice!.paidAmount, 1000);
      expect(result.invoice!.remaining, 0);
      // The canonical invoice is carried by the SAME response — there is no
      // post-write bills re-read anymore.
      expect(
        h.requests.where(
          (r) => r.method == 'GET' && r.url.path.endsWith('/bills'),
        ),
        isEmpty,
      );
      expect(rpcCalls(h), hasLength(1));
      expect(writes(h), isEmpty);
      // The ledger insert echoed into the harness store exactly once.
      expect(h.paymentRows, hasLength(1));
      expect(h.paymentRows.single['amount'], 300);
      await h.client.dispose();
    },
  );

  // =========================================================================
  // Atomic RPC failure handling, idempotency and code mapping
  // (spec items 12, 17–20, 30–31, 34–37).
  // =========================================================================
  test(
    '30. Transport-level RPC failure: backendError, nothing written',
    () async {
      // A failed transaction rolls the WHOLE attempt back server-side, so
      // the client reports a plain retryable failure — there is no longer a
      // half-written state to compensate for.
      final h = recordHarness(amount: 1000, paid: 300)..rpcError = 'XX000';
      await h.login();
      final result = await record(h, amount: 400);
      expect(result.state, RecordPaymentState.backendError);
      expect(result.isSuccess, isFalse);
      expect(result.message, contains('Please try again'));
      expect(h.paymentRows, isEmpty);
      expect(h.billRows.single['paid'], 300); // no credit without a ledger row
      expect(writes(h), isEmpty);
      await h.client.dispose();
    },
  );

  test(
    '31. Typed backend_error carries the no-changes message; still atomic',
    () async {
      final h = recordHarness(amount: 1000, paid: 300)
        ..rpcForceCode = 'backend_error';
      await h.login();
      final result = await record(h, amount: 400);
      expect(result.state, RecordPaymentState.backendError);
      expect(result.isSuccess, isFalse);
      expect(result.message, contains('No changes were saved'));
      expect(result.payment, isNull);
      expect(h.paymentRows, isEmpty);
      expect(
        h.billRows.single['paid'],
        300,
      ); // credit can never outlive the insert
      expect(writes(h), isEmpty);
      await h.client.dispose();
    },
  );

  test(
    '34. Idempotent replay: a retried landed attempt succeeds exactly once',
    () async {
      final h = recordHarness(amount: 1000, paid: 300);
      await h.login();
      final first = await record(h, amount: 400);
      expect(first.isSuccess, isTrue);
      expect(first.idempotentReplay, isFalse);

      // Same key + same payload: the RPC replays the applied envelope
      // instead of collecting a second time (the retry-after-timeout case).
      final retry = await record(h, amount: 400);
      expect(retry.isSuccess, isTrue);
      expect(retry.idempotentReplay, isTrue);
      expect(retry.message, 'Payment already recorded.');
      expect(retry.payment!.id, first.payment!.id); // the same ledger row
      expect(h.paymentRows, hasLength(1)); // never a second collection
      expect(h.billRows.single['paid'], 700); // credited exactly once
      expect(rpcCalls(h), hasLength(2));
      expect(writes(h), isEmpty);
      await h.client.dispose();
    },
  );

  test(
    '35. Same key with a changed payload conflicts, never a second write',
    () async {
      final h = recordHarness(amount: 1000, paid: 300);
      await h.login();
      final first = await record(h, amount: 400);
      expect(first.isSuccess, isTrue);

      final clash = await record(h, amount: 300); // same key, new payload
      expect(clash.state, RecordPaymentState.duplicate);
      expect(clash.isSuccess, isFalse);
      expect(clash.message, contains('idempotency key'));
      expect(h.paymentRows, hasLength(1)); // only the first write stands
      expect(h.billRows.single['paid'], 700);
      expect(writes(h), isEmpty);
      await h.client.dispose();
    },
  );

  test('36. SQLSTATE 42501 from the RPC maps to unauthorized', () async {
    final h = recordHarness()..rpcError = '42501';
    await h.login();
    final result = await record(h, amount: 400);
    expect(result.state, RecordPaymentState.unauthorized);
    expect(result.isSuccess, isFalse);
    expect(writes(h), isEmpty);
    await h.client.dispose();
  });

  test(
    '37. Subscription-restricted maps to the gate, server message verbatim',
    () async {
      final h = recordHarness()..rpcForceCode = 'restricted';
      await h.login();
      final result = await record(h, amount: 400);
      expect(result.state, RecordPaymentState.featureDisabled);
      expect(result.message, contains('Subscription restricted'));
      expect(h.paymentRows, isEmpty);
      expect(h.billRows.single['paid'], 300); // refused before any write
      expect(writes(h), isEmpty);
      await h.client.dispose();
    },
  );

  // =========================================================================
  // Entry points & UI admission (spec items 1–4, 6, 18, 21, 32).
  // =========================================================================
  testWidgets('1. ISP Admin opens Record Payment from Invoice Detail', (
    tester,
  ) async {
    final fake = FakeRecordSession(
      context: ispAdminContext(),
      detail: recordDetail(),
      onRecord: successFor,
    );
    final state = sessionState(fake);
    await tester.pumpWidget(
      host(state, const IspInvoiceDetailScreen(invoiceId: 'b1')),
    );
    await pumps(tester);
    expect(
      find.widgetWithText(PrimaryButton, 'Record Payment'),
      findsOneWidget,
    );

    await tester.ensureVisible(
      find.widgetWithText(PrimaryButton, 'Record Payment'),
    );
    await tester.tap(find.widgetWithText(PrimaryButton, 'Record Payment'));
    await tester.pumpAndSettle();

    expect(find.byType(RecordPaymentScreen), findsOneWidget);
    expect(find.text('Alice Rahman'), findsOneWidget); // locked context
    expect(find.text('৳ 700'), findsOneWidget); // remaining due, read-only
    expect(fake.recordRequests, isEmpty); // opening writes nothing
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('Settled invoice shows no dead Record Payment action', (
    tester,
  ) async {
    final fake = FakeRecordSession(
      context: ispAdminContext(),
      detail: recordDetail(amount: 1000, paid: 1000),
      onRecord: successFor,
    );
    final state = sessionState(fake);
    await tester.pumpWidget(
      host(state, const IspInvoiceDetailScreen(invoiceId: 'b1')),
    );
    await pumps(tester);
    expect(find.widgetWithText(PrimaryButton, 'Record Payment'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('2. Authorized ISP Employee gets the entry point', (
    tester,
  ) async {
    final fake = FakeRecordSession(
      context: ispStaffContext(
        permissions: const ['billing.view', 'payments.create'],
      ),
      detail: recordDetail(),
      onRecord: successFor,
    );
    final state = sessionState(fake);
    await tester.pumpWidget(
      host(state, const IspInvoiceDetailScreen(invoiceId: 'b1')),
    );
    await pumps(tester);
    expect(
      find.widgetWithText(PrimaryButton, 'Record Payment'),
      findsOneWidget,
    );
    await tester.ensureVisible(
      find.widgetWithText(PrimaryButton, 'Record Payment'),
    );
    await tester.tap(find.widgetWithText(PrimaryButton, 'Record Payment'));
    await tester.pumpAndSettle();
    expect(find.byType(RecordPaymentScreen), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets(
    '3. Employee without payments.create: hidden action, denied route, zero requests',
    (tester) async {
      final fake = FakeRecordSession(
        context: ispStaffContext(permissions: const ['billing.view']),
        detail: recordDetail(),
        onRecord: successFor,
      );
      final state = sessionState(fake);
      await tester.pumpWidget(
        host(state, const IspInvoiceDetailScreen(invoiceId: 'b1')),
      );
      await pumps(tester);
      expect(
        find.widgetWithText(PrimaryButton, 'Record Payment'),
        findsNothing,
      );
      final loadsBefore = fake.detailLoads; // loaded once by the DETAIL screen

      // Direct (forged) route to the screen fails closed…
      await tester.pumpWidget(
        host(state, const RecordPaymentScreen(invoiceId: 'b1')),
      );
      await pumps(tester);
      expect(
        find.textContaining('You do not have permission to record payments'),
        findsOneWidget,
      );
      // …with ZERO backend requests of any kind from this screen.
      expect(fake.detailLoads, loadsBefore);
      expect(fake.recordRequests, isEmpty);
      await tester.pumpWidget(const SizedBox());
      state.dispose();
    },
  );

  testWidgets('4. Customer cannot access the admin mutation', (tester) async {
    final fake = FakeRecordSession(
      context: customerContext(),
      detail: recordDetail(),
      onRecord: successFor,
    );
    final state = sessionState(fake);
    await tester.pumpWidget(
      host(state, const IspInvoiceDetailScreen(invoiceId: 'b1')),
    );
    await pumps(tester);
    expect(find.widgetWithText(PrimaryButton, 'Record Payment'), findsNothing);
    final loadsBefore = fake.detailLoads;
    await tester.pumpWidget(
      host(state, const RecordPaymentScreen(invoiceId: 'b1')),
    );
    await pumps(tester);
    expect(
      find.textContaining('You do not have permission to record payments'),
      findsOneWidget,
    );
    expect(fake.detailLoads, loadsBefore);
    expect(fake.recordRequests, isEmpty);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets(
    '6b. Payments feature off hides the action and denies the route',
    (tester) async {
      final fake = FakeRecordSession(
        context: ispAdminContext(features: {...allFeatures, 'payments': false}),
        detail: recordDetail(),
        onRecord: successFor,
      );
      final state = sessionState(fake);
      await tester.pumpWidget(
        host(state, const IspInvoiceDetailScreen(invoiceId: 'b1')),
      );
      await pumps(tester);
      expect(
        find.widgetWithText(PrimaryButton, 'Record Payment'),
        findsNothing,
      );
      final loadsBefore = fake.detailLoads;
      await tester.pumpWidget(
        host(state, const RecordPaymentScreen(invoiceId: 'b1')),
      );
      await pumps(tester);
      expect(find.textContaining('do not have permission'), findsOneWidget);
      expect(fake.detailLoads, loadsBefore);
      expect(fake.recordRequests, isEmpty);
      await tester.pumpWidget(const SizedBox());
      state.dispose();
    },
  );

  testWidgets('32. Missing UserContext on a forged route fails closed', (
    tester,
  ) async {
    final fake = FakeRecordSession(
      context: null, // no session / unresolved context at all
      detail: recordDetail(),
      onRecord: successFor,
    );
    final state = sessionState(fake);
    await tester.pumpWidget(
      host(state, const RecordPaymentScreen(invoiceId: 'b1')),
    );
    await pumps(tester);
    expect(find.textContaining('do not have permission'), findsOneWidget);
    expect(fake.detailLoads, 0);
    expect(fake.recordRequests, isEmpty);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets(
    'Due workspace row opens Record Payment only for authorized staff',
    (tester) async {
      final fake = FakeRecordSession(
        context: ispAdminContext(),
        detail: recordDetail(),
        dues: duePage(
          items: [dueItem(invoiceId: 'b1', customerId: 'c1')],
        ),
        onRecord: successFor,
      );
      final state = sessionState(fake);
      await tester.pumpWidget(host(state, const IspDueScreen()));
      await pumps(tester);
      expect(find.text('Record payment'), findsOneWidget);

      await tester.ensureVisible(find.text('Record payment'));
      await tester.tap(find.text('Record payment'));
      await tester.pumpAndSettle();
      expect(find.byType(RecordPaymentScreen), findsOneWidget);
      expect(fake.detailLoads, 1);
      expect(fake.recordRequests, isEmpty);
      await tester.pumpWidget(const SizedBox());
      state.dispose();

      // The same row for staff without payments.create: action hidden.
      final denied = FakeRecordSession(
        context: ispStaffContext(permissions: const ['billing.view']),
        detail: recordDetail(),
        dues: duePage(
          items: [dueItem(invoiceId: 'b1', customerId: 'c1')],
        ),
        onRecord: successFor,
      );
      final deniedState = sessionState(denied);
      await tester.pumpWidget(host(deniedState, const IspDueScreen()));
      await pumps(tester);
      expect(find.text('Record payment'), findsNothing);
      expect(denied.detailLoads, 0);
      await tester.pumpWidget(const SizedBox());
      deniedState.dispose();
    },
  );

  testWidgets('21b. Method dropdown lists exactly the contract values', (
    tester,
  ) async {
    final fake = FakeRecordSession(
      context: ispAdminContext(),
      detail: recordDetail(amount: 1000, paid: 700),
      onRecord: successFor,
    );
    final state = sessionState(fake);
    await tester.pumpWidget(
      host(state, const RecordPaymentScreen(invoiceId: 'b1')),
    );
    await pumps(tester);

    await tester.tap(find.text('Cash'));
    await tester.pumpAndSettle();
    for (final label in const [
      'Cash',
      'bKash',
      'Nagad',
      'Rocket',
      'Bank',
      'Card',
    ]) {
      expect(find.text(label), findsWidgets);
    }
    expect(
      find.byType(DropdownMenuItem<IspPaymentMethod>),
      findsWidgets, // closed field + open menu both host items
    );
    expect(
      {
        for (final item
            in tester.widgetList<DropdownMenuItem<IspPaymentMethod>>(
              find.byType(DropdownMenuItem<IspPaymentMethod>),
            ))
          (item.child as Text).data,
      },
      {for (final m in IspPaymentMethod.values) m.label},
    );
    await tester.tap(find.text('bKash').last);
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byType(TextFormField).first);
    await tester.enterText(find.byType(TextFormField).first, '300');
    await tester.ensureVisible(
      find.widgetWithText(PrimaryButton, 'Record payment'),
    );
    await tester.tap(find.widgetWithText(PrimaryButton, 'Record payment'));
    await tester.pumpAndSettle();
    expect(fake.recordRequests, hasLength(1));
    expect(fake.recordRequests.single.method, IspPaymentMethod.bkash);
    expect(find.text('Payment recorded successfully'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  // =========================================================================
  // Form rules and UX states (spec items 6, 10–12, 16–18, 30–31, 33).
  // =========================================================================
  testWidgets('Amount above the loaded remaining due never submits', (
    tester,
  ) async {
    final fake = FakeRecordSession(
      context: ispAdminContext(),
      detail: recordDetail(amount: 1000, paid: 300), // remaining 700
      onRecord: successFor,
    );
    final state = sessionState(fake);
    await tester.pumpWidget(
      host(state, const RecordPaymentScreen(invoiceId: 'b1')),
    );
    await pumps(tester);

    await tester.ensureVisible(find.byType(TextFormField).first);
    await tester.enterText(find.byType(TextFormField).first, '700.01');
    await tester.ensureVisible(
      find.widgetWithText(PrimaryButton, 'Record payment'),
    );
    await tester.tap(find.widgetWithText(PrimaryButton, 'Record payment'));
    await tester.pump();
    expect(fake.recordRequests, isEmpty); // rejected by the form, no write
    expect(find.textContaining('exceeds the remaining due'), findsOneWidget);

    // Zero is rejected the same way.
    await tester.enterText(find.byType(TextFormField).first, '0');
    await tester.tap(find.widgetWithText(PrimaryButton, 'Record payment'));
    await tester.pump();
    expect(fake.recordRequests, isEmpty);
    expect(find.textContaining('greater than zero'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('18. Rapid double submit sends exactly one payment', (
    tester,
  ) async {
    final completer = Completer<RecordPaymentResult>();
    final fake = FakeRecordSession(
      context: ispAdminContext(),
      detail: recordDetail(),
      onRecord: (_) => completer.future,
    );
    final state = sessionState(fake);
    await tester.pumpWidget(
      host(state, const RecordPaymentScreen(invoiceId: 'b1')),
    );
    await pumps(tester);

    await tester.ensureVisible(find.byType(TextFormField).first);
    await tester.enterText(find.byType(TextFormField).first, '400');
    await tester.ensureVisible(
      find.widgetWithText(PrimaryButton, 'Record payment'),
    );
    final button = find.widgetWithText(PrimaryButton, 'Record payment');
    await tester.tap(button);
    await tester.tap(button); // no frame in between — the lock must absorb it
    expect(fake.recordRequests, hasLength(1)); // one UI submission, one write
    await tester.pump();
    expect(find.text('Recording payment…'), findsOneWidget);

    completer.complete(successFor(fake.recordRequests.single));
    await tester.pumpAndSettle();
    expect(find.text('Payment recorded successfully'), findsOneWidget);
    expect(fake.recordRequests, hasLength(1)); // no automatic resubmission
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets(
    '17b/23. Success shows amount received, new remaining and state',
    (tester) async {
      final fake = FakeRecordSession(
        context: ispAdminContext(),
        detail: recordDetail(amount: 1000, paid: 700),
        onRecord: successFor,
      );
      final state = sessionState(fake);
      await tester.pumpWidget(
        host(state, const RecordPaymentScreen(invoiceId: 'b1')),
      );
      await pumps(tester);
      expect(find.text('Remaining due'), findsOneWidget);
      expect(find.text('৳ 300'), findsOneWidget); // authoritative context

      await tester.ensureVisible(find.byType(TextFormField).first);
      await tester.enterText(find.byType(TextFormField).first, '250');
      await tester.ensureVisible(
        find.widgetWithText(PrimaryButton, 'Record payment'),
      );
      await tester.tap(find.widgetWithText(PrimaryButton, 'Record payment'));
      await tester.pumpAndSettle();

      expect(find.text('Payment recorded successfully'), findsOneWidget);
      expect(find.text('Amount received'), findsOneWidget);
      expect(find.text('৳ 250'), findsOneWidget); // from the canonical payment
      expect(find.text('New remaining due'), findsOneWidget);
      expect(find.text('৳ 300'), findsOneWidget); // canonical re-read
      expect(find.text('Invoice state'), findsOneWidget);
      expect(find.text('Partial'), findsOneWidget);
      expect(fake.recordRequests, hasLength(1));
      await tester.pumpWidget(const SizedBox());
      state.dispose();
    },
  );

  testWidgets('30b. Backend failure renders no false success and can retry', (
    tester,
  ) async {
    final fake = FakeRecordSession(
      context: ispAdminContext(),
      detail: recordDetail(),
      onRecord: (_) => const RecordPaymentResult(
        state: RecordPaymentState.backendError,
        message:
            'The payment could not be recorded. No changes were saved. '
            'Please try again.',
      ),
    );
    final state = sessionState(fake);
    await tester.pumpWidget(
      host(state, const RecordPaymentScreen(invoiceId: 'b1')),
    );
    await pumps(tester);

    await tester.ensureVisible(find.byType(TextFormField).first);
    await tester.enterText(find.byType(TextFormField).first, '400');
    await tester.ensureVisible(
      find.widgetWithText(PrimaryButton, 'Record payment'),
    );
    await tester.tap(find.widgetWithText(PrimaryButton, 'Record payment'));
    await tester.pumpAndSettle();

    expect(find.text('Payment not recorded'), findsOneWidget);
    expect(find.text('Payment recorded successfully'), findsNothing);
    expect(find.text('Try again'), findsOneWidget);

    // Retry returns to the form with a FRESH canonical context load.
    await tester.ensureVisible(find.text('Try again'));
    await tester.tap(find.text('Try again'));
    await pumps(tester);
    expect(find.text('Payment amount'), findsOneWidget);
    expect(fake.detailLoads, 2);
    expect(fake.recordRequests, hasLength(1)); // retry did not resubmit
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets(
    'Attempt key: reused on an unchanged retry, rotated after an edit',
    (tester) async {
      var failuresLeft = 2;
      final fake = FakeRecordSession(
        context: ispAdminContext(),
        detail: recordDetail(),
        onRecord: (request) {
          if (failuresLeft > 0) {
            failuresLeft--;
            return const RecordPaymentResult(
              state: RecordPaymentState.backendError,
              message:
                  'The payment could not be recorded. No changes were saved. '
                  'Please try again.',
            );
          }
          return successFor(request);
        },
      );
      final state = sessionState(fake);
      await tester.pumpWidget(
        host(state, const RecordPaymentScreen(invoiceId: 'b1')),
      );
      await pumps(tester);

      // First attempt fails.
      await tester.ensureVisible(find.byType(TextFormField).first);
      await tester.enterText(find.byType(TextFormField).first, '400');
      await tester.ensureVisible(
        find.widgetWithText(PrimaryButton, 'Record payment'),
      );
      await tester.tap(find.widgetWithText(PrimaryButton, 'Record payment'));
      await tester.pumpAndSettle();
      expect(find.text('Payment not recorded'), findsOneWidget);
      final firstKey = fake.recordRequests.single.idempotencyKey;
      expect(RecordPaymentRules.isUuid(firstKey), isTrue);

      // "Try again" with the form UNCHANGED reuses the key: if the first
      // attempt actually landed server-side, the RPC replays it instead of
      // collecting the same money twice.
      await tester.ensureVisible(find.text('Try again'));
      await tester.tap(find.text('Try again'));
      await pumps(tester);
      await tester.ensureVisible(
        find.widgetWithText(PrimaryButton, 'Record payment'),
      );
      await tester.tap(find.widgetWithText(PrimaryButton, 'Record payment'));
      await tester.pumpAndSettle();
      expect(fake.recordRequests, hasLength(2));
      expect(fake.recordRequests[1].idempotencyKey, firstKey);
      expect(find.text('Payment not recorded'), findsOneWidget);

      // Editing a field starts a NEW logical attempt: the next submit must
      // carry a fresh key (the backend dedups on the full payload).
      await tester.ensureVisible(find.text('Try again'));
      await tester.tap(find.text('Try again'));
      await pumps(tester);
      await tester.ensureVisible(find.byType(TextFormField).first);
      await tester.enterText(find.byType(TextFormField).first, '450');
      await tester.ensureVisible(
        find.widgetWithText(PrimaryButton, 'Record payment'),
      );
      await tester.tap(find.widgetWithText(PrimaryButton, 'Record payment'));
      await tester.pumpAndSettle();
      expect(fake.recordRequests, hasLength(3));
      final rotatedKey = fake.recordRequests[2].idempotencyKey;
      expect(RecordPaymentRules.isUuid(rotatedKey), isTrue);
      expect(rotatedKey, isNot(firstKey));
      expect(find.text('Payment recorded successfully'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      state.dispose();
    },
  );

  testWidgets('31b. Partial multi-write failure shows reconciliation warning', (
    tester,
  ) async {
    final fake = FakeRecordSession(
      context: ispAdminContext(),
      detail: recordDetail(),
      onRecord: (_) => const RecordPaymentResult(
        state: RecordPaymentState.partialFailure,
        message:
            'The invoice was updated but the payment record could not be '
            'created. Contact your ISP — this entry needs reconciliation.',
      ),
    );
    final state = sessionState(fake);
    await tester.pumpWidget(
      host(state, const RecordPaymentScreen(invoiceId: 'b1')),
    );
    await pumps(tester);

    await tester.ensureVisible(find.byType(TextFormField).first);
    await tester.enterText(find.byType(TextFormField).first, '400');
    await tester.ensureVisible(
      find.widgetWithText(PrimaryButton, 'Record payment'),
    );
    await tester.tap(find.widgetWithText(PrimaryButton, 'Record payment'));
    await tester.pumpAndSettle();

    expect(find.text('Payment not recorded'), findsOneWidget);
    expect(find.text('Payment recorded successfully'), findsNothing);
    expect(
      find.textContaining('do not collect the amount again'),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('33. Record Payment fits 320px without horizontal overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final fake = FakeRecordSession(
      context: ispAdminContext(),
      detail: recordDetail(
        customerName: 'Md. Abdul Rahman Chowdhury (Special Account Holder)',
      ),
      onRecord: successFor,
    );
    final state = sessionState(fake);
    await tester.pumpWidget(
      host(state, const RecordPaymentScreen(invoiceId: 'b1')),
    );
    await pumps(tester);
    expect(tester.takeException(), isNull);

    await tester.ensureVisible(find.byType(TextFormField).first);
    await tester.enterText(find.byType(TextFormField).first, '400');
    await tester.ensureVisible(
      find.widgetWithText(PrimaryButton, 'Record payment'),
    );
    await tester.tap(find.widgetWithText(PrimaryButton, 'Record payment'));
    await tester.pumpAndSettle();
    expect(find.text('Payment recorded successfully'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  // =========================================================================
  // Cache / refresh invalidation (spec items 19–20, 24–29).
  // =========================================================================
  testWidgets('24. Invoice detail reloads after a recorded payment', (
    tester,
  ) async {
    final fake = FakeRecordSession(
      context: ispAdminContext(),
      detail: recordDetail(),
      onRecord: successFor,
    );
    final state = sessionState(fake);
    await tester.pumpWidget(
      host(state, const IspInvoiceDetailScreen(invoiceId: 'b1')),
    );
    await pumps(tester);
    expect(fake.detailLoads, 1);
    expect(state.financialRevision, 0);

    final result = await state.recordPayment(
      const RecordPaymentRequest(
        invoiceId: 'b1',
        customerId: 'c1',
        amount: 400,
        method: IspPaymentMethod.cash,
        idempotencyKey: '00000000-0000-4000-8000-000000000042',
      ),
    );
    expect(result.isSuccess, isTrue);
    expect(state.financialRevision, 1);

    await pumps(tester);
    expect(fake.detailLoads, 2); // canonical re-read, not a stale screen
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('25. Payments list refetches after a recorded payment', (
    tester,
  ) async {
    final fake = FakeRecordSession(
      context: ispAdminContext(),
      onRecord: successFor,
    );
    final state = sessionState(fake);
    await tester.pumpWidget(host(state, const IspPaymentsScreen()));
    await pumps(tester);
    expect(fake.paymentLoads, 1);

    await state.recordPayment(
      const RecordPaymentRequest(
        invoiceId: 'b1',
        customerId: 'c1',
        amount: 400,
        method: IspPaymentMethod.cash,
        idempotencyKey: '00000000-0000-4000-8000-000000000042',
      ),
    );
    await pumps(tester);
    expect(fake.paymentLoads, 2);
    expect(state.financialRevision, 1);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('26. Billing list refetches after a recorded payment', (
    tester,
  ) async {
    final fake = FakeRecordSession(
      context: ispAdminContext(),
      onRecord: successFor,
    );
    final state = sessionState(fake);
    await tester.pumpWidget(host(state, const IspBillingScreen()));
    await pumps(tester);
    expect(fake.invoiceLoads, 1);

    await state.recordPayment(
      const RecordPaymentRequest(
        invoiceId: 'b1',
        customerId: 'c1',
        amount: 400,
        method: IspPaymentMethod.cash,
        idempotencyKey: '00000000-0000-4000-8000-000000000042',
      ),
    );
    await pumps(tester);
    expect(fake.invoiceLoads, 2);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('27. Due workspace refetches after a recorded payment', (
    tester,
  ) async {
    final fake = FakeRecordSession(
      context: ispAdminContext(),
      dues: duePage(
        items: [dueItem(invoiceId: 'b1', customerId: 'c1')],
      ),
      onRecord: successFor,
    );
    final state = sessionState(fake);
    await tester.pumpWidget(host(state, const IspDueScreen()));
    await pumps(tester);
    expect(fake.dueLoads, 1);

    await state.recordPayment(
      const RecordPaymentRequest(
        invoiceId: 'b1',
        customerId: 'c1',
        amount: 400,
        method: IspPaymentMethod.cash,
        idempotencyKey: '00000000-0000-4000-8000-000000000042',
      ),
    );
    await pumps(tester);
    expect(fake.dueLoads, 2);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('28. Dashboard financial snapshot refetches after a payment', (
    tester,
  ) async {
    final fake = FakeRecordSession(
      context: ispAdminContext(),
      dashboardSnapshot: sampleSnapshot(),
      onRecord: successFor,
    );
    final state = sessionState(fake);
    await tester.pumpWidget(host(state, const IspDashboardScreen()));
    await pumps(tester);
    expect(fake.dashboardLoads, 1);

    await state.recordPayment(
      const RecordPaymentRequest(
        invoiceId: 'b1',
        customerId: 'c1',
        amount: 400,
        method: IspPaymentMethod.cash,
        idempotencyKey: '00000000-0000-4000-8000-000000000042',
      ),
    );
    await pumps(tester);
    expect(fake.dashboardLoads, 2); // canonical metrics, not local arithmetic
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('29. Customer detail reloads after a recorded payment', (
    tester,
  ) async {
    final fake = FakeRecordSession(
      context: ispAdminContext(),
      customerDetail: const IspCustomerDetail(
        id: 'c1',
        name: 'Alice Rahman',
        status: 'active',
        outstandingDue: 300,
      ),
      onRecord: successFor,
    );
    final state = sessionState(fake);
    await tester.pumpWidget(
      host(state, const CustomerDetailScreen(customerId: 'c1')),
    );
    await pumps(tester);
    expect(fake.customerDetailLoads, 1);

    final result = await state.recordPayment(
      const RecordPaymentRequest(
        invoiceId: 'b1',
        customerId: 'c1',
        amount: 400,
        method: IspPaymentMethod.cash,
        idempotencyKey: '00000000-0000-4000-8000-000000000042',
      ),
    );
    expect(result.isSuccess, isTrue);
    await pumps(tester);
    expect(fake.customerDetailLoads, 2);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  test(
    'AppState invalidation clears every financial cache and bumps the revision',
    () async {
      final fake = FakeRecordSession(
        context: ispAdminContext(),
        detail: recordDetail(),
        onRecord: successFor,
      );
      final state = sessionState(fake);
      // Prime every financial cache.
      await state.loadIspInvoices(const IspInvoiceQuery());
      await state.loadIspPayments(const IspPaymentQuery());
      await state.loadIspDues(const IspDueQuery());
      await state.loadIspDashboard();
      expect(fake.invoiceLoads, 1);
      expect(fake.paymentLoads, 1);
      expect(fake.dueLoads, 1);
      expect(fake.dashboardLoads, 1);

      final before = state.financialRevision;
      final result = await state.recordPayment(
        const RecordPaymentRequest(
          invoiceId: 'b1',
          customerId: 'c1',
          amount: 400,
          method: IspPaymentMethod.cash,
          idempotencyKey: '00000000-0000-4000-8000-000000000042',
        ),
      );
      expect(result.isSuccess, isTrue);
      expect(state.financialRevision, before + 1);

      // Every cached read re-fetches canonical data afterwards.
      await state.loadIspInvoices(const IspInvoiceQuery());
      await state.loadIspPayments(const IspPaymentQuery());
      await state.loadIspDues(const IspDueQuery());
      await state.loadIspDashboard();
      expect(fake.invoiceLoads, 2);
      expect(fake.paymentLoads, 2);
      expect(fake.dueLoads, 2);
      expect(fake.dashboardLoads, 2);

      // A rejected attempt leaves the revision untouched (nothing changed).
      fake.onRecord = (_) => const RecordPaymentResult(
        state: RecordPaymentState.validationFailed,
        message: 'Payment amount must be greater than zero.',
      );
      final rejected = await state.recordPayment(
        const RecordPaymentRequest(
          invoiceId: 'b1',
          customerId: 'c1',
          amount: 0,
          method: IspPaymentMethod.cash,
          idempotencyKey: '00000000-0000-4000-8000-000000000042',
        ),
      );
      expect(rejected.isSuccess, isFalse);
      expect(state.financialRevision, before + 1); // unchanged
      state.dispose();
    },
  );
}
