import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:apace_isp/core/models/isp_billing.dart';
import 'package:apace_isp/core/models/user_context.dart';
import 'package:apace_isp/core/services/app_state.dart';
import 'package:apace_isp/core/services/snapshot_repository.dart';
import 'package:apace_isp/core/widgets/components.dart';
import 'package:apace_isp/features/billing/isp_billing_screen.dart';
import 'package:apace_isp/features/billing/isp_invoice_detail_screen.dart';
import 'package:apace_isp/features/customers/customer_detail_screen.dart';
import 'package:apace_isp/features/customers/customers_screen.dart';
import 'package:apace_isp/features/dashboard/isp_dashboard_screen.dart';
import 'package:apace_isp/features/due/isp_due_screen.dart';
import 'package:apace_isp/features/payments/isp_payments_screen.dart';
import 'package:apace_isp/features/payments/record_payment_screen.dart';
import 'package:apace_isp/features/payments/record_payment_selector_screen.dart';
import 'package:apace_isp/navigation/admin_shell.dart';
import 'package:apace_isp/navigation/app_shell.dart';
import 'package:apace_isp/navigation/landing.dart';
import 'package:apace_isp/navigation/route_guard.dart';

// Shared fixtures: constructed contexts/host (navigation), scripted session
// stubs (billing / customers / dashboard / record payment) and the mock
// Supabase harness (phase 6) — no production credentials anywhere.
import 'billing_module_test.dart' as bm;
import 'customers_module_test.dart' as cm;
import 'isp_dashboard_test.dart' as dash;
import 'navigation_test.dart';
import 'phase6_test.dart' as p6;
import 'record_payment_test.dart' as rp;

/// Phase 14 — final navigation/shell polish + smart quick actions.
///
/// Maps to spec §16: single header per shell screen (1–4), detail/form back
/// navigation (5–7), the smart Record Payment selector flow (8–15), guards
/// (16–17), role isolation (18–19), More-menu grouping (20), 320 px layouts
/// (21–22) and tab state preservation (23). Items 24–26 are the existing
/// record-payment security, role-shell and full suites — they run
/// unchanged alongside this file.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  void narrow(WidgetTester t, {double width = 320, double height = 900}) {
    t.view.physicalSize = Size(width, height);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
  }

  Future<AppState> pumpShell(WidgetTester tester, UserContext context) async {
    final state = stateFor(context);
    await tester.pumpWidget(host(state, resolveLanding(state)));
    await tester.pumpAndSettle();
    expect(find.byType(RoleAppShell), findsOneWidget);
    return state;
  }

  Future<void> selectTab(WidgetTester tester, String label) async {
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text(label),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// Scripted session serving BOTH the dashboard snapshot and invoice
  /// pages, so the whole Dashboard → selector → form flow runs on one
  /// authoritative stub (no HTTP, fake-async safe).
  rp.FakeRecordSession flowSession({List<IspInvoice>? invoices}) =>
      rp.FakeRecordSession(
        context: ispAdminContext(),
        invoices: bm.invoicePage(invoices: invoices ?? [bm.invoice()]),
        detail: rp.recordDetail(),
      );

  // =========================================================================
  // 1–4. ONE header per shell screen: the shell owns the only AppBar; the
  // root module contributes a compact inline page header instead of a
  // second stacked AppBar.
  // =========================================================================
  testWidgets('1. root Customers shows one shell AppBar and its own title', (
    tester,
  ) async {
    final state = await pumpShell(tester, ispAdminContext());
    await selectTab(tester, 'Customers');
    expect(find.byType(IspCustomersScreen), findsOneWidget);
    // Exactly ONE AppBar on screen — the shell's brand header.
    expect(find.byType(AppBar), findsOneWidget);
    expect(find.text('My ISP'), findsOneWidget);
    expect(find.text('ISP Workspace'), findsOneWidget);
    // The page title lives INSIDE the module (inline header row) exactly
    // once — never duplicated into the shell header.
    expect(
      find.descendant(
        of: find.byType(IspCustomersScreen),
        matching: find.text('Customers'),
      ),
      findsOneWidget,
    );
    // The page actions (add + refresh) survive the header change.
    expect(find.byIcon(Icons.person_add_alt_outlined), findsOneWidget);
    expect(find.byIcon(Icons.refresh), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('2. root Billing shows one shell AppBar and its own title', (
    tester,
  ) async {
    final state = await pumpShell(tester, ispAdminContext());
    await selectTab(tester, 'Billing & Invoices');
    expect(find.byType(IspBillingScreen), findsOneWidget);
    expect(find.byType(AppBar), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(IspBillingScreen),
        matching: find.text('Billing & Invoices'),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('3. root Payments shows one shell AppBar and its own title', (
    tester,
  ) async {
    final state = await pumpShell(tester, ispAdminContext());
    await selectTab(tester, 'Payments');
    expect(find.byType(IspPaymentsScreen), findsOneWidget);
    expect(find.byType(AppBar), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(IspPaymentsScreen),
        matching: find.text('Payments'),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('4. root Due shows one shell AppBar and its own title', (
    tester,
  ) async {
    final state = await pumpShell(tester, ispAdminContext());
    // Due & Overdue is secondary: reachable through the More drawer.
    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'Due & Overdue'));
    await tester.pumpAndSettle();
    expect(find.byType(IspDueScreen), findsOneWidget);
    expect(find.byType(AppBar), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(IspDueScreen),
        matching: find.text('Due & Overdue'),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  // =========================================================================
  // 5–7. Detail / form screens keep a normal AppBar with usable back
  // navigation, returning to the originating screen — no loops.
  // =========================================================================
  testWidgets('5. Customer Detail back returns to the Customers list', (
    tester,
  ) async {
    final session = cm.FakeCustomersSession(
      context: ispAdminContext(),
      customersLoader: (_) async => cm.samplePage(),
      detailLoader: (_) async => cm.sampleDetail(),
    );
    final state = AppState(SnapshotRepository(), service: session);
    await tester.pumpWidget(host(state, const IspCustomersScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Alice Rahman'));
    await tester.pumpAndSettle();
    expect(find.byType(CustomerDetailScreen), findsOneWidget);
    expect(find.byType(AppBar), findsOneWidget); // detail keeps its own bar
    expect(find.byTooltip('Back'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(CustomerDetailScreen), findsNothing);
    expect(find.byType(IspCustomersScreen), findsOneWidget);
    expect(find.text('1 customer'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('6. Invoice Detail back returns to the Billing list', (
    tester,
  ) async {
    final session = bm.FakeBillingSession(
      context: ispAdminContext(),
      invoicesLoader: (_) async => bm.invoicePage(invoices: [bm.invoice()]),
      detailLoader: (_) async => bm.sampleInvoiceDetail(),
    );
    final state = AppState(SnapshotRepository(), service: session);
    await tester.pumpWidget(host(state, const IspBillingScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Alice Rahman'));
    await tester.pumpAndSettle();
    expect(find.byType(IspInvoiceDetailScreen), findsOneWidget);
    expect(find.byType(AppBar), findsOneWidget);
    expect(find.byTooltip('Back'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(IspInvoiceDetailScreen), findsNothing);
    expect(find.byType(IspBillingScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets(
    '7. Record Payment back returns to the selector, then the dashboard',
    (tester) async {
      final state = rp.sessionState(flowSession());
      await tester.pumpWidget(dash.host(state));
      await tester.pumpAndSettle();

      // Dashboard → Record Payment → selector (never the blank form).
      await tester.ensureVisible(find.text('Record Payment'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Record Payment'));
      await tester.pumpAndSettle();
      expect(find.byType(RecordPaymentSelectorScreen), findsOneWidget);

      // Selector → explicit invoice → the existing RecordPaymentScreen.
      await tester.tap(find.text('Alice Rahman'));
      await tester.pumpAndSettle();
      expect(find.byType(RecordPaymentScreen), findsOneWidget);
      expect(find.byTooltip('Back'), findsOneWidget);

      // Back #1 returns to the selector…
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(RecordPaymentScreen), findsNothing);
      expect(find.byType(RecordPaymentSelectorScreen), findsOneWidget);

      // …and back #2 to the originating dashboard — no navigation loop.
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(RecordPaymentSelectorScreen), findsNothing);
      expect(find.byType(IspDashboardScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      state.dispose();
    },
  );

  // =========================================================================
  // 8–15. Smart Record Payment: Dashboard → selector → explicit invoice →
  // existing RecordPaymentScreen, with collectible-only rows.
  // =========================================================================
  testWidgets('8. Dashboard Record Payment opens the invoice selector', (
    tester,
  ) async {
    final state = rp.sessionState(flowSession());
    await tester.pumpWidget(dash.host(state));
    await tester.pumpAndSettle();
    expect(find.text('Record Payment'), findsOneWidget);

    await tester.ensureVisible(find.text('Record Payment'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Record Payment'));
    await tester.pumpAndSettle();

    expect(find.byType(RecordPaymentSelectorScreen), findsOneWidget);
    // Never a blank RecordPaymentScreen…
    expect(find.byType(RecordPaymentScreen), findsNothing);
    // …and never the billing list anymore.
    expect(find.byType(IspBillingScreen), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  Future<AppState> pumpSelector(
    WidgetTester tester,
    List<IspInvoice> invoices,
  ) async {
    final session = bm.FakeBillingSession(
      context: ispAdminContext(),
      invoicesLoader: (_) async => bm.invoicePage(invoices: invoices),
      detailLoader: (_) async => bm.sampleInvoiceDetail(),
    );
    final state = AppState(SnapshotRepository(), service: session);
    await tester.pumpWidget(host(state, const RecordPaymentSelectorScreen()));
    await tester.pumpAndSettle();
    return state;
  }

  testWidgets('9. selector lists only collectible invoices', (tester) async {
    final state = await pumpSelector(tester, [
      bm.invoice(
        id: 'inv-collect',
        amount: 500,
        paidAmount: 100,
        rawStatus: 'partial',
        customerName: 'Collectible Carol',
      ),
      bm.invoice(
        id: 'inv-void',
        amount: 400,
        paidAmount: 0,
        rawStatus: 'void',
        customerName: 'Voided Victor',
      ),
      bm.invoice(
        id: 'inv-cancelled',
        amount: 300,
        paidAmount: 0,
        rawStatus: 'cancelled',
        customerName: 'Cancelled Chloe',
      ),
    ]);
    expect(find.byType(RecordPaymentSelectorScreen), findsOneWidget);
    expect(find.text('Collectible Carol'), findsOneWidget);
    expect(find.textContaining('inv-collect'), findsOneWidget);
    // Centralized non-collectible states are never selectable.
    expect(find.text('Voided Victor'), findsNothing);
    expect(find.textContaining('inv-void'), findsNothing);
    expect(find.text('Cancelled Chloe'), findsNothing);
    expect(find.textContaining('inv-cancelled'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('10. a paid invoice is excluded from the selector', (
    tester,
  ) async {
    final state = await pumpSelector(tester, [
      bm.invoice(
        id: 'inv-paid',
        amount: 100,
        paidAmount: 100,
        rawStatus: 'paid',
        customerName: 'Paid Peter',
      ),
    ]);
    expect(find.text('Paid Peter'), findsNothing);
    expect(find.textContaining('inv-paid'), findsNothing);
    expect(
      find.text('No invoices are awaiting payment right now.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('11. a zero-remaining invoice is excluded from the selector', (
    tester,
  ) async {
    final state = await pumpSelector(tester, [
      // Settled money-wise (remaining 0) even though the raw status still
      // says partial — the remaining-due rule decides, not the label.
      bm.invoice(
        id: 'inv-zero',
        amount: 200,
        paidAmount: 200,
        rawStatus: 'partial',
        customerName: 'Settled Sam',
      ),
    ]);
    expect(find.text('Settled Sam'), findsNothing);
    expect(find.textContaining('inv-zero'), findsNothing);
    expect(
      find.text('No invoices are awaiting payment right now.'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('12. cross-tenant invoices never appear in the selector', (
    tester,
  ) async {
    // Real mock-PostgREST harness: the selector reads through the SAME
    // tenant-scoped, permission-guarded service as the billing module, so
    // every bills read is tenant-pinned and foreign rows never come back.
    late final p6.Harness h;
    late final AppState state;
    await tester.runAsync(() async {
      h = p6.Harness()
        ..role = 'isp_admin'
        ..billRows = [
          {
            'id': 'tenant-bill',
            'tenant_id': p6.tenantId,
            'customer_id': p6.customerId,
            'amount': 500,
            'paid': 100,
            'status': 'partial',
            'billing_month': '2026-10-01',
            'due_date': '2099-12-20',
          },
          {
            'id': 'foreign-bill',
            'tenant_id': '99999999-9999-4999-8999-999999999999',
            'customer_id': p6.customerId,
            'amount': 700,
            'paid': 0,
            'status': 'unpaid',
            'billing_month': '2026-10-01',
            'due_date': '2099-12-20',
          },
        ];
      await h.login();
      state = AppState(SnapshotRepository(), service: h.api);
      // Prime the selector's exact first-page query in the REAL zone —
      // mock HTTP started inside the fake-async zone never flushes.
      await state.loadIspInvoices(const IspInvoiceQuery());
    });
    await tester.pumpWidget(host(state, const RecordPaymentSelectorScreen()));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('tenant-bill'), findsOneWidget);
    expect(find.textContaining('foreign-bill'), findsNothing);
    // Every bills read the selector issued stayed pinned to its tenant.
    final billReads = h.requests
        .where((r) => r.url.path.endsWith('/bills'))
        .toList();
    expect(billReads, isNotEmpty);
    for (final read in billReads) {
      expect(read.url.queryParameters['tenant_id'], 'eq.${p6.tenantId}');
    }
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
    await tester.runAsync(() => h.client.dispose());
  });

  testWidgets('13. selector search reaches the invoice service', (
    tester,
  ) async {
    final queries = <IspInvoiceQuery>[];
    final session = bm.FakeBillingSession(
      context: ispAdminContext(),
      invoicesLoader: (query) async {
        queries.add(query);
        // Emulates the service contract for the scripted stub: filtered
        // rows for a non-empty term, everything otherwise.
        final all = [
          bm.invoice(id: 'inv-alice', customerName: 'Alice Rahaman'),
          bm.invoice(
            id: 'inv-bob',
            customerId: 'c-2',
            customerName: 'Bob Miah',
          ),
        ];
        final term = query.search.toLowerCase();
        return bm.invoicePage(
          invoices: [
            for (final invoice in all)
              if (term.isEmpty ||
                  (invoice.customerName ?? '').toLowerCase().contains(term))
                invoice,
          ],
        );
      },
    );
    final state = AppState(SnapshotRepository(), service: session);
    await tester.pumpWidget(host(state, const RecordPaymentSelectorScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Alice Rahaman'), findsOneWidget);
    expect(find.text('Bob Miah'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'alice');
    // Debounced (350 ms) search — drain the timer, then let the reload
    // resolve so no timer stays pending at the end of the test.
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(queries.last.search, 'alice');
    expect(find.text('Alice Rahaman'), findsOneWidget);
    expect(find.text('Bob Miah'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('14. multiple invoices are never auto-chosen', (tester) async {
    final state = await pumpSelector(tester, [
      bm.invoice(id: 'inv-a', customerName: 'First Farah'),
      bm.invoice(id: 'inv-b', customerId: 'c-2', customerName: 'Second Saleh'),
    ]);
    // Both collectible invoices are listed and NOTHING navigates until the
    // user explicitly picks one.
    expect(find.text('First Farah'), findsOneWidget);
    expect(find.text('Second Saleh'), findsOneWidget);
    expect(find.byType(RecordPaymentScreen), findsNothing);
    expect(find.byType(IspBillingScreen), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets(
    '15. selecting an invoice opens the existing RecordPaymentScreen',
    (tester) async {
      final state = await pumpSelector(tester, [
        bm.invoice(id: 'inv-a', customerName: 'First Farah'),
        bm.invoice(
          id: 'inv-b',
          customerId: 'c-2',
          customerName: 'Second Saleh',
        ),
      ]);
      await tester.tap(find.text('Second Saleh'));
      await tester.pumpAndSettle();
      final form = find.byType(RecordPaymentScreen);
      expect(form, findsOneWidget);
      // The authoritative invoice id flows into the verified form — no
      // duplicated payment mutation logic anywhere in the flow.
      expect(tester.widget<RecordPaymentScreen>(form).invoiceId, 'inv-b');
      expect(find.text('Record payment'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      state.dispose();
    },
  );

  // =========================================================================
  // 16–17. Guards: the quick action disappears and the direct selector
  // route is denied — through the central RouteGuard, with ZERO loads.
  // =========================================================================
  testWidgets('16. permission-denied staff sees no Record Payment action', (
    tester,
  ) async {
    final context = ispStaffContext(permissions: const ['payments.view']);
    expect(
      RouteGuard.decideById(context, 'tenant.record_payment').denial,
      AccessDenial.missingPermission,
    );
    final state = AppState(
      SnapshotRepository(),
      service: dash.FakeIspSession(
        () async => dash.sampleSnapshot(),
        context: context,
      ),
    );
    await tester.pumpWidget(dash.host(state));
    await tester.pumpAndSettle();
    expect(find.text('Record Payment'), findsNothing);
    expect(find.text('Add Customer'), findsNothing);
    expect(find.text('View Due'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('16b. direct selector route is denied with ZERO loads', (
    tester,
  ) async {
    final session = bm.FakeBillingSession(
      context: ispStaffContext(permissions: const ['customers.view']),
    );
    final state = AppState(SnapshotRepository(), service: session);
    await tester.pumpWidget(host(state, const RecordPaymentSelectorScreen()));
    await tester.pumpAndSettle();
    expect(
      find.text('You do not have permission to open this section.'),
      findsOneWidget,
    );
    expect(find.byType(TextField), findsNothing);
    expect(session.queries, isEmpty); // denied → no backend request at all
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('17. payments feature disabled hides the Record Payment action', (
    tester,
  ) async {
    final context = ispAdminContext(
      features: {...allFeatures, 'payments': false},
    );
    expect(
      RouteGuard.decideById(context, 'tenant.record_payment').denial,
      AccessDenial.missingFeature,
    );
    final state = AppState(
      SnapshotRepository(),
      service: dash.FakeIspSession(
        () async => dash.sampleSnapshot(),
        context: context,
      ),
    );
    await tester.pumpWidget(dash.host(state));
    await tester.pumpAndSettle();
    expect(find.text('Quick Actions'), findsOneWidget); // others remain
    expect(find.text('Add Customer'), findsOneWidget);
    expect(find.text('Record Payment'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('17b. selector route is denied when payments feature is off', (
    tester,
  ) async {
    final session = bm.FakeBillingSession(
      context: ispAdminContext(features: {...allFeatures, 'payments': false}),
    );
    final state = AppState(SnapshotRepository(), service: session);
    await tester.pumpWidget(host(state, const RecordPaymentSelectorScreen()));
    await tester.pumpAndSettle();
    expect(
      find.text('This module is not available on the current plan.'),
      findsOneWidget,
    );
    expect(session.queries, isEmpty);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  // =========================================================================
  // 18–19. Role isolation: the ISP payment selector never leaks into the
  // Customer or Super Admin experience.
  // =========================================================================
  testWidgets('18. customer UI never shows the admin payment selector', (
    tester,
  ) async {
    expect(
      RouteGuard.decideById(customerContext(), 'tenant.record_payment').denial,
      AccessDenial.missingRole,
    );
    final state = stateFor(customerContext());
    await tester.pumpWidget(host(state, resolveLanding(state)));
    await tester.pumpAndSettle();
    expect(find.byType(AppShell), findsOneWidget);
    expect(find.byType(RecordPaymentSelectorScreen), findsNothing);
    expect(find.text('Record Payment'), findsNothing);
    expect(find.text('Select invoice'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('19. Super Admin UI never shows the ISP payment selector', (
    tester,
  ) async {
    expect(
      RouteGuard.decideById(
        superAdminContext(),
        'tenant.record_payment',
      ).denial,
      AccessDenial.missingRole,
    );
    final state = await pumpShell(tester, superAdminContext());
    expect(find.byType(RecordPaymentSelectorScreen), findsNothing);
    expect(find.text('Record Payment'), findsNothing);
    // Even the full More drawer carries no ISP flow entry.
    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    expect(find.text('Record Payment'), findsNothing);
    expect(find.byType(RecordPaymentSelectorScreen), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  // =========================================================================
  // 20. More menu: logical groups, only allowed items, no blank groups.
  // =========================================================================
  testWidgets('20. More drawer groups populated sections only', (tester) async {
    // Tall surface so the full grouped drawer lays out in one pass.
    narrow(tester, width: 500, height: 1300);
    // ISP admin: every group has at least one allowed item.
    var state = await pumpShell(tester, ispAdminContext());
    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    expect(find.text('OPERATIONS'), findsOneWidget);
    expect(find.text('TEAM'), findsOneWidget);
    expect(find.text('INSIGHTS'), findsOneWidget);
    expect(find.text('ACCOUNT'), findsOneWidget);
    var tiles = tester
        .widgetList<ListTile>(find.byType(ListTile))
        .map((tile) => (tile.title as Text?)?.data)
        .toList();
    expect(tiles, contains('Due & Overdue'));
    expect(tiles, contains('Support'));
    expect(tiles, contains('Staff'));
    expect(tiles, contains('Reports'));
    expect(tiles, contains('Settings'));
    expect(tiles, contains('Profile'));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();

    // ISP staff with two view grants: Operations / Team / Insights all end
    // up empty and are REMOVED — only the Account group header remains.
    state = await pumpShell(tester, ispStaffContext());
    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    expect(find.text('OPERATIONS'), findsNothing);
    expect(find.text('TEAM'), findsNothing);
    expect(find.text('INSIGHTS'), findsNothing);
    expect(find.text('ACCOUNT'), findsOneWidget);
    tiles = tester
        .widgetList<ListTile>(find.byType(ListTile))
        .map((tile) => (tile.title as Text?)?.data)
        .toList();
    expect(tiles, contains('Customers'));
    expect(tiles, contains('Payments'));
    expect(tiles, contains('Profile'));
    expect(tiles, isNot(contains('Staff')));
    expect(tiles, isNot(contains('Due & Overdue')));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  // =========================================================================
  // 21–22. Responsive: no overflow on the smallest supported width, with
  // consistent action-tile geometry (height / icon / label / spacing).
  // =========================================================================
  testWidgets('21. 320 px dashboard quick actions have no overflow', (
    tester,
  ) async {
    narrow(tester);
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
    await tester.ensureVisible(find.text('Record Payment'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull); // no horizontal/vertical overflow

    // §8 consistency: one shared height across the action tiles…
    final tileFinder = find.byType(ActionTile);
    expect(tileFinder, findsNWidgets(3));
    final heights = [
      for (final tile in tester.widgetList<ActionTile>(tileFinder))
        tester.renderObject<RenderBox>(find.byWidget(tile)).size.height,
    ];
    expect(heights.toSet(), hasLength(1));
    // …and identical icon geometry on every tile.
    final iconSizes = [
      for (final icon in tester.widgetList<Icon>(
        find.descendant(of: tileFinder, matching: find.byType(Icon)),
      ))
        icon.size,
    ];
    expect(iconSizes.toSet(), {27.0});
    // Labels stay readable at 320 px.
    expect(find.text('Add Customer'), findsOneWidget);
    expect(find.text('Record Payment'), findsOneWidget);
    expect(find.text('View Due'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('22. 320 px selector has no overflow', (tester) async {
    narrow(tester);
    final state = await pumpSelector(tester, [
      bm.invoice(
        id: 'inv-long-name',
        amount: 900,
        paidAmount: 150,
        rawStatus: 'unpaid',
        customerName:
            'A Very Long Customer Name For Overflow Verification purposes',
      ),
      bm.invoice(
        id: 'inv-second',
        customerId: 'c-2',
        amount: 400,
        paidAmount: 0,
        rawStatus: 'partial',
        customerName: 'Second Saleh',
      ),
    ]);
    expect(find.byType(RecordPaymentSelectorScreen), findsOneWidget);
    expect(find.text('Select invoice'), findsOneWidget);
    expect(tester.takeException(), isNull);
    // Exercise the list scroll on the narrow viewport too.
    await tester.drag(find.byType(ListView), const Offset(0, -200));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  // =========================================================================
  // 23. Tab switching preserves module state (search text, mounted state,
  // scroll) — IndexedStack keeps every allowed module alive; financial
  // invalidation stays authoritative through AppState revisions.
  // =========================================================================
  testWidgets('23. tab switch preserves the active Customers search state', (
    tester,
  ) async {
    final state = await pumpShell(tester, ispAdminContext());
    await selectTab(tester, 'Customers');
    expect(find.byType(IspCustomersScreen), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'alice');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    final before = tester.state<EditableTextState>(find.byType(EditableText));
    expect(before.textEditingValue.text, 'alice');

    // Switch away…
    await selectTab(tester, 'Payments');
    expect(find.byType(IspPaymentsScreen), findsOneWidget);
    // …the Customers module stays MOUNTED (state kept alive), not rebuilt:
    expect(
      find.byType(IspCustomersScreen, skipOffstage: false),
      findsOneWidget,
    );

    // …and switching back restores the exact same state objects.
    await selectTab(tester, 'Customers');
    expect(find.byType(IspCustomersScreen), findsOneWidget);
    final after = tester.state<EditableTextState>(find.byType(EditableText));
    expect(identical(before, after), isTrue); // no state recreation
    expect(after.textEditingValue.text, 'alice');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });
}
