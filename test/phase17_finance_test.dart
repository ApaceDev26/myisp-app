import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:apace_isp/core/models/isp_expenses.dart';
import 'package:apace_isp/core/models/isp_finance.dart';
import 'package:apace_isp/core/models/isp_reports.dart';
import 'package:apace_isp/core/models/isp_staff.dart';
import 'package:apace_isp/core/models/tenant.dart';
import 'package:apace_isp/core/models/user_context.dart';
import 'package:apace_isp/core/services/app_state.dart';
import 'package:apace_isp/core/services/portal_service.dart';
import 'package:apace_isp/core/services/snapshot_repository.dart';
import 'package:apace_isp/core/services/tenant_session.dart';
import 'package:apace_isp/core/widgets/components.dart';
import 'package:apace_isp/features/finance/approvals_screen.dart';
import 'package:apace_isp/features/finance/finance_accounts_screen.dart';
import 'package:apace_isp/features/finance/finance_overview.dart';
import 'package:apace_isp/features/finance/finance_workspace_screen.dart';
import 'package:apace_isp/features/finance/income_categories_screen.dart';
import 'package:apace_isp/features/finance/income_form_screen.dart';
import 'package:apace_isp/features/finance/income_screen.dart';
import 'package:apace_isp/features/finance/ledger_screen.dart';
import 'package:apace_isp/features/finance/pnl_screen.dart';
import 'package:apace_isp/navigation/app_navigation.dart';
import 'package:apace_isp/navigation/route_guard.dart';

import 'customers_module_test.dart' show screenHost;
import 'navigation_test.dart'
    show allFeatures, customerContext, ispAdminContext, ispStaffContext;

// ---------------------------------------------------------------------------
// Phase 17 — Finance workspace (accounts, income books, approval, true P&L,
// journal).
//
// Rule throughout: every number on screen is parsed from a fixture envelope
// or derived from it, every write is ONE gated RPC with an exactly-recorded
// payload, and a caller without the exact permission issues ZERO finance
// calls. Nothing is fabricated — including totals, permissions and signs.
// ---------------------------------------------------------------------------

const _financeContextOwner = IspFinanceContext(
  role: 'owner',
  authority: 'owner',
  ownerOrAdmin: true,
  canApprove: true,
  canCreateIncome: true,
  canEditIncome: true,
  canCreateExpense: true,
  canEditExpense: true,
  approvalRequired: false,
  readOnly: false,
);

const _financeContextIncomeOnly = IspFinanceContext(
  role: 'billing',
  authority: 'staff',
  permissions: {
    IspStaffPermissions.incomeView,
    IspStaffPermissions.incomeCreate,
  },
  canCreateIncome: true,
);

const _income = IspIncome(
  id: 'inc-1',
  amount: 250,
  description: 'Installation fee',
  categoryId: 'cat-1',
  category: 'Installation',
  accountId: 'acc-1',
  account: 'Cash Box',
  method: 'cash',
  receivedAt: null,
  reference: 'TRX-9',
  status: 'active',
  createdByName: 'Rahim',
);

const _voidIncome = IspIncome(
  id: 'inc-2',
  amount: 75,
  description: 'Duplicate entry',
  status: 'void',
);

const _pendingExpense = IspExpense(
  id: 'exp-1',
  amount: 300,
  description: 'Diesel',
  spentAt: null,
  method: 'cash',
  status: 'active',
  createdByName: 'Karim',
);

IspIncomePage _incomePage({int total = 2}) => IspIncomePage(
  incomes: const [_income, _voidIncome],
  total: total,
  offset: 0,
  hasMore: false,
);

const _pnlEnvelope = <String, dynamic>{
  'ok': true,
  'income': 1000,
  'expense': 400,
  'net': 600,
  'pending': 120,
  'rejected': 50,
  'income_count': 4,
  'expense_count': 2,
  'pending_count': 1,
  'by_income_category': [
    {'label': 'Installation', 'amount': 600, 'count': 2},
    {'label': 'Monthly fee', 'amount': 400, 'count': 2},
  ],
  'by_expense_category': [
    {'label': 'Fuel', 'amount': 400, 'count': 2},
  ],
  'by_day': [
    {'label': '2026-10-01', 'income': 600, 'expense': 400, 'net': 200},
    {'label': '2026-10-02', 'income': 400, 'expense': 0, 'net': 400},
  ],
};

// ---------------------------------------------------------------------------
// Fakes
// ---------------------------------------------------------------------------

/// A session+service double that records every finance call, serves
/// fixture envelopes and fails closed (ServiceUnavailable) wherever a
/// value was not explicitly provided — never a fabricated success.
class FakeFinanceSession extends UnconnectedPortalService
    implements TenantSession {
  FakeFinanceSession({UserContext? context})
    : _context = context ?? ispAdminContext();

  final UserContext? _context;

  IspFinanceContext? contextResult;
  List<IspFinanceAccount>? accounts;
  List<IspIncomeCategory>? incomeCategories;
  IspIncomePage? incomePage;
  IspPnlReport? pnlReport;
  IspLedgerPage? ledgerPage;
  IspExpensePage? expensePage;
  AccountMutationResult? accountResult;
  AccountMutationResult? settingsResult;
  IncomeMutationResult? incomeSaveResult;
  IncomeMutationResult? incomeVoidResult;
  IncomeMutationResult? categoryResult;
  ApprovalMutationResult? approvalResult;

  /// When set, loads wait here — the loading state under test.
  Completer<void>? gate;

  /// Set to make the NEXT context load fail once (retry contract).
  bool contextFails = false;

  final loads = <String, int>{};
  final accountRequests = <bool>[];
  final incomeCategoryRequests = <bool>[];
  final incomeQueries = <IspIncomeQuery>[];
  final accountDrafts = <FinanceAccountDraft>[];
  final incomeDrafts = <IncomeDraft>[];
  final incomeCategoryDrafts = <IncomeCategoryDraft>[];
  final voidedIncomeIds = <String>[];
  final approvalDecisions = <(String, ExpenseDecision, String?)>[];
  final settingsToggles = <bool>[];
  final ledgerQueries = <IspLedgerQuery>[];
  final pnlRanges = <IspReportRange>[];

  Future<T> _serve<T>(String key, T? value) async {
    loads[key] = (loads[key] ?? 0) + 1;
    final waiting = gate;
    if (waiting != null) await waiting.future;
    if (key == 'context' && contextFails) {
      contextFails = false;
      throw const PortalFailure(
        'You do not have permission to open this section.',
      );
    }
    final resolved = value;
    if (resolved == null) throw const ServiceUnavailable();
    return resolved;
  }

  @override
  Future<IspFinanceContext> loadIspFinanceContext() =>
      _serve('context', contextResult);

  @override
  Future<List<IspFinanceAccount>> loadIspFinanceAccounts({
    bool includeArchived = false,
  }) {
    accountRequests.add(includeArchived);
    return _serve('accounts', accounts);
  }

  @override
  Future<AccountMutationResult> saveFinanceAccount(
    FinanceAccountDraft draft,
  ) async {
    accountDrafts.add(draft);
    final waiting = gate;
    if (waiting != null) await waiting.future;
    return accountResult ??
        const AccountMutationResult(
          state: AccountMutationState.success,
          message: 'Account added.',
        );
  }

  @override
  Future<AccountMutationResult> setExpenseApprovalRequired({
    required bool required,
  }) async {
    settingsToggles.add(required);
    return settingsResult ??
        AccountMutationResult(
          state: AccountMutationState.success,
          message: 'Updated.',
          approvalRequired: required,
        );
  }

  @override
  Future<List<IspIncomeCategory>> loadIspIncomeCategories({
    bool includeArchived = false,
  }) {
    incomeCategoryRequests.add(includeArchived);
    return _serve('incomeCategories', incomeCategories);
  }

  @override
  Future<IncomeMutationResult> saveIncomeCategory(
    IncomeCategoryDraft draft,
  ) async {
    incomeCategoryDrafts.add(draft);
    return categoryResult ??
        const IncomeMutationResult(
          state: IncomeMutationState.success,
          message: 'Category added.',
        );
  }

  @override
  Future<IspIncomePage> loadIspIncomes(IspIncomeQuery query) {
    incomeQueries.add(query);
    return _serve('incomes', incomePage);
  }

  @override
  Future<IncomeMutationResult> saveIncome(IncomeDraft draft) async {
    incomeDrafts.add(draft);
    final waiting = gate;
    if (waiting != null) await waiting.future;
    return incomeSaveResult ??
        const IncomeMutationResult(
          state: IncomeMutationState.success,
          message: 'Income recorded.',
        );
  }

  @override
  Future<IncomeMutationResult> voidIncome(String incomeId) async {
    voidedIncomeIds.add(incomeId);
    return incomeVoidResult ??
        const IncomeMutationResult(
          state: IncomeMutationState.success,
          message: 'Income voided.',
        );
  }

  @override
  Future<IspPnlReport> loadIspPnlReport(IspReportRange range) {
    pnlRanges.add(range);
    return _serve('pnl', pnlReport);
  }

  @override
  Future<ApprovalMutationResult> decideExpense(
    String expenseId, {
    required ExpenseDecision decision,
    String? note,
  }) async {
    approvalDecisions.add((expenseId, decision, note));
    final waiting = gate;
    if (waiting != null) await waiting.future;
    return approvalResult ??
        ApprovalMutationResult(
          state: decision == ExpenseDecision.approve
              ? ApprovalMutationState.approved
              : ApprovalMutationState.rejected,
          message: decision == ExpenseDecision.approve
              ? 'Expense approved and deducted from the account.'
              : 'Expense rejected. No money was deducted.',
        );
  }

  @override
  Future<IspLedgerPage> loadIspLedger(IspLedgerQuery query) {
    ledgerQueries.add(query);
    return _serve('ledger', ledgerPage);
  }

  @override
  Future<IspExpensePage> loadIspExpenses(IspExpenseQuery query) =>
      _serve('expenseList', expensePage);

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

AppState stateWith(FakeFinanceSession session) =>
    AppState(SnapshotRepository(), service: session);

Future<void> settle(WidgetTester tester, [int pumps = 5]) async {
  for (var i = 0; i < pumps; i++) {
    await tester.pump();
  }
}

Future<void> teardownState(WidgetTester tester, AppState state) async {
  await tester.pumpWidget(const SizedBox());
  state.dispose();
}

/// A resolved ISP employee holding exactly [permissions].
UserContext staffWith(List<String> permissions) =>
    ispStaffContext(permissions: permissions);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  // -------------------------------------------------------------------------
  group('17B.1 finance models and parsing', () {
    test('finance context parses capabilities; ok:false is never usable', () {
      final ctx = IspFinanceContext.fromEnvelope(const {
        'ok': true,
        'role': 'owner',
        'authority': 'owner',
        'permissions': ['income.view', 'expenses.view'],
        'owner_or_admin': true,
        'can_approve': true,
        'can_create_income': true,
        'can_edit_income': false,
        'can_create_expense': true,
        'can_edit_expense': false,
        'approval_required': true,
        'read_only': false,
      });
      expect(ctx.ownerOrAdmin, isTrue);
      expect(ctx.canApprove, isTrue);
      expect(ctx.canCreateIncome, isTrue);
      expect(ctx.canEditIncome, isFalse);
      expect(ctx.approvalRequired, isTrue);
      expect(ctx.permissions, {'income.view', 'expenses.view'});

      final denied = IspFinanceContext.fromEnvelope(const {
        'ok': false,
        'message': 'Forbidden',
      });
      expect(denied.isUsable, isFalse);
      expect(denied.ownerOrAdmin, isFalse);
      expect(denied.canApprove, isFalse);
      expect(IspFinanceContext.empty.isUsable, isFalse);
    });

    test('finance access mirrors the backend gates exactly', () {
      final owner = ispAdminContext();
      expect(FinanceAccess.canViewWorkspace(owner), isTrue);
      expect(FinanceAccess.canViewIncome(owner), isTrue);
      expect(FinanceAccess.canCreateIncome(owner), isTrue);
      expect(FinanceAccess.canEditIncome(owner), isTrue);
      expect(FinanceAccess.canApprove(owner), isTrue);
      expect(FinanceAccess.canManageAccounts(owner), isTrue);
      expect(FinanceAccess.canViewLedger(owner), isTrue);
      expect(FinanceAccess.canViewPnl(owner), isTrue);

      // Employee: NO grants → nothing at all, not even the workspace.
      final bare = staffWith(const []);
      expect(FinanceAccess.canViewWorkspace(bare), isFalse);
      expect(FinanceAccess.canViewIncome(bare), isFalse);
      expect(FinanceAccess.canManageAccounts(bare), isFalse);
      expect(FinanceAccess.canViewLedger(bare), isFalse);
      expect(FinanceAccess.canViewPnl(bare), isFalse);
      expect(FinanceAccess.canApprove(bare), isFalse);

      // income.view alone: workspace + income + accounts, but NOT
      // ledger (needs both books), NOT P&L (triple gate), NOT approve.
      final incomeOnly = staffWith(const [IspStaffPermissions.incomeView]);
      expect(FinanceAccess.canViewWorkspace(incomeOnly), isTrue);
      expect(FinanceAccess.canViewIncome(incomeOnly), isTrue);
      expect(FinanceAccess.canCreateIncome(incomeOnly), isFalse);
      expect(FinanceAccess.canEditIncome(incomeOnly), isFalse);
      expect(FinanceAccess.canViewLedger(incomeOnly), isFalse);
      expect(FinanceAccess.canViewPnl(incomeOnly), isFalse);
      expect(FinanceAccess.canApprove(incomeOnly), isFalse);
      // Grants NEVER widen financial infrastructure: still admin-only.
      expect(FinanceAccess.canManageAccounts(incomeOnly), isFalse);

      // expenses.approve grant authorises decisions (the grant IS the
      // explicit authorisation, per the backend policy).
      final approver = staffWith(const [
        IspStaffPermissions.expensesView,
        IspStaffPermissions.expensesApprove,
      ]);
      expect(FinanceAccess.canApprove(approver), isTrue);
      expect(FinanceAccess.canViewIncome(approver), isFalse);

      // Ledger needs BOTH books; P&L needs the reports+expenses+income
      // triple.
      final both = staffWith(const [
        IspStaffPermissions.incomeView,
        IspStaffPermissions.expensesView,
      ]);
      expect(FinanceAccess.canViewLedger(both), isTrue);
      expect(FinanceAccess.canViewPnl(both), isFalse);
      final triple = staffWith(const [
        IspStaffPermissions.incomeView,
        IspStaffPermissions.expensesView,
        IspStaffPermissions.reportsView,
      ]);
      expect(FinanceAccess.canViewPnl(triple), isTrue);

      // Customers, platform roles and unresolved contexts are always out.
      expect(FinanceAccess.canViewWorkspace(customerContext()), isFalse);
      expect(FinanceAccess.canViewLedger(customerContext()), isFalse);
      expect(FinanceAccess.canManageAccounts(customerContext()), isFalse);
      expect(FinanceAccess.canApprove(customerContext()), isFalse);
      expect(FinanceAccess.canViewPnl(customerContext()), isFalse);
      expect(FinanceAccess.canViewWorkspace(null), isFalse);
      expect(FinanceAccess.canViewWorkspace(UserContext.unresolved()), isFalse);
    });

    test('income row parsing never fabricates a value', () {
      final income = IspIncome.fromRow(const {
        'id': 'inc-9',
        'amount': '123.45',
        'description': 'Pipe laying',
        'category_id': null,
        'category': '',
        'account_id': 'acc-2',
        'account': 'bKash',
        'method': 'bkash',
        'received_at': '2026-10-01T10:00:00Z',
        'reference': null,
        'note': null,
        'status': 'active',
        'voided_at': null,
        'created_by': 'u-1',
        'created_by_name': 'Salma',
        'created_at': 'not-a-date',
      });
      expect(income.amount, 123.45);
      expect(income.categoryId, isNull);
      expect(income.category, '');
      expect(income.reference, isNull);
      expect(income.receivedAt, isNotNull);
      expect(income.createdAt, isNull); // unparseable → null, never faked
      expect(income.isVoid, isFalse);

      final voided = IspIncome.fromRow(const {
        'id': 'x',
        'status': 'void',
        'amount': 0,
      });
      expect(voided.isVoid, isTrue);
    });

    test('income draft validation matches the backend copy exactly', () {
      IncomeDraft draft({
        Object amount = 100,
        String method = 'cash',
        String? accountId = 'acc-1',
        String description = 'Fee',
        String? reference,
        String? note,
        DateTime? at,
      }) => IncomeDraft(
        amount: amount is num ? amount : 0,
        method: method,
        accountId: accountId,
        receivedAt: at ?? DateTime.now(),
        description: description,
        reference: reference,
        note: note,
      ).sanitized();

      expect(draft().validate(), isNull);
      expect(draft(amount: 0).validate(), 'Amount must be greater than zero.');
      expect(draft(amount: -5).validate(), 'Amount must be greater than zero.');
      expect(draft(method: 'btc').validate(), 'Unknown payment method.');
      expect(
        draft(accountId: null).validate(),
        'Select the account this money was received into.',
      );
      expect(
        draft(accountId: '  ').validate(),
        'Select the account this money was received into.',
      );
      expect(
        draft(description: '').validate(),
        'A description is required (up to 300 characters).',
      );
      expect(
        draft(description: 'a' * 301).validate(),
        'A description is required (up to 300 characters).',
      );
      expect(
        draft(reference: 'r' * 101).validate(),
        'The reference is too long (up to 100 characters).',
      );
      expect(
        draft(note: 'n' * 501).validate(),
        'The note is too long (up to 500 characters).',
      );
      expect(
        draft(at: DateTime(1999)).validate(),
        'The income date is out of range.',
      );
      // Integer cents: one conversion point, never a float round-trip.
      expect(draft(amount: 12.34).amountCents, 1234);
      // Sub-cent precision rounds to zero cents → invalid, never written.
      expect(draft(amount: 0.001).amountCents, isNull);
      // The exact backend ceiling: 999999999999.99 → 99999999999999
      // cents is representable, one taka more is not.
      expect(draft(amount: 9999999999.99).amountCents, 999999999999);
      expect(draft(amount: 10000000000).amountCents, isNull);
      expect(draft(amount: 999999999999.99).amountCents, isNull);
      expect(draft(amount: 1000000000000).amountCents, isNull);
    });

    test('income mutation envelope maps every backend code', () {
      IncomeMutationResult of(bool ok, String code) =>
          IncomeMutationResult.fromEnvelope({
            'ok': ok,
            'code': code,
            'message': '',
            'income': {'id': 'inc-1', 'amount': 10, 'description': 'x'},
          });

      expect(of(true, 'created').state, IncomeMutationState.success);
      expect(of(true, 'updated').state, IncomeMutationState.success);
      expect(of(true, 'voided').state, IncomeMutationState.success);
      // `already_void` is a SUCCESS when the void repeats itself…
      expect(of(true, 'already_void').state, IncomeMutationState.success);
      // …and a refusal when an edit hits a frozen row.
      expect(of(false, 'already_void').state, IncomeMutationState.alreadyVoid);
      expect(
        of(false, 'validation_failed').state,
        IncomeMutationState.validationFailed,
      );
      expect(of(false, 'not_found').state, IncomeMutationState.notFound);
      expect(
        of(false, 'category_not_found').state,
        IncomeMutationState.categoryNotFound,
      );
      expect(
        of(false, 'account_not_found').state,
        IncomeMutationState.accountNotFound,
      );
      expect(
        of(false, 'account_required').state,
        IncomeMutationState.accountRequired,
      );
      expect(
        of(false, 'duplicate_name').state,
        IncomeMutationState.duplicateName,
      );
      expect(of(false, 'restricted').state, IncomeMutationState.restricted);
      // Unknown codes NEVER guess a success.
      expect(of(false, 'quantum_flux').state, IncomeMutationState.backendError);
      expect(of(true, 'quantum_flux').state, IncomeMutationState.backendError);
      expect(
        of(true, 'created').income,
        isA<IspIncome>().having((i) => i.id, 'id', 'inc-1'),
      );
      expect(of(false, 'quantum_flux').isSuccess, isFalse);
      expect(
        IncomeMutationResult.fromEnvelope(const {
          'ok': false,
          'code': 'forbidden_anything',
          'message': '',
        }).isSuccess,
        isFalse,
      );
    });

    test('account and approval envelopes map every backend code', () {
      AccountMutationResult account(bool ok, String code) =>
          AccountMutationResult.fromEnvelope({
            'ok': ok,
            'code': code,
            'message': '',
          });
      expect(account(true, 'created').state, AccountMutationState.success);
      expect(account(true, 'updated').state, AccountMutationState.success);
      expect(
        account(false, 'duplicate_name').state,
        AccountMutationState.duplicateName,
      );
      expect(
        account(false, 'insufficient_funds').state,
        AccountMutationState.insufficientFunds,
      );
      expect(
        account(false, 'restricted').state,
        AccountMutationState.restricted,
      );
      expect(account(false, 'nope').state, AccountMutationState.backendError);

      ApprovalMutationResult approval(bool ok, String code) =>
          ApprovalMutationResult.fromEnvelope({
            'ok': ok,
            'code': code,
            'message': '',
          });
      expect(approval(true, 'approved').state, ApprovalMutationState.approved);
      expect(approval(true, 'rejected').state, ApprovalMutationState.rejected);
      // Idempotent repeat: reports the outcome without moving money.
      expect(
        approval(true, 'already_decided').state,
        ApprovalMutationState.alreadyDecided,
      );
      expect(
        approval(false, 'not_pending').state,
        ApprovalMutationState.notPending,
      );
      expect(
        approval(false, 'already_void').state,
        ApprovalMutationState.alreadyVoid,
      );
      expect(
        approval(false, 'account_required').state,
        ApprovalMutationState.accountRequired,
      );
      expect(
        approval(false, 'restricted').state,
        ApprovalMutationState.restricted,
      );
      expect(
        approval(false, 'weird').state,
        ApprovalMutationState.backendError,
      );
      expect(approval(true, 'approved').isSuccess, isTrue);
      expect(ApprovalMutationResult.denied().isSuccess, isFalse);
    });

    test('P&L parsing keeps zeros honest and counts authoritative', () {
      final pnl = IspPnlReport.fromEnvelope(_pnlEnvelope);
      expect(pnl.income, 1000);
      expect(pnl.expense, 400);
      expect(pnl.net, 600);
      expect(pnl.pending, 120);
      expect(pnl.incomeCount, 4);
      expect(pnl.expenseCount, 2);
      expect(pnl.pendingCount, 1);
      expect(pnl.incomeCategories.first.label, 'Installation');
      expect(pnl.expenseCategories.single.value, 400);
      expect(pnl.days, hasLength(2));
      expect(pnl.days.first.net, 200);
      expect(pnl.isEmpty, isFalse);

      final empty = IspPnlReport.fromEnvelope(const {'ok': true});
      expect(empty.income, 0);
      expect(empty.net, 0);
      expect(empty.incomeCategories, isEmpty);
      expect(empty.days, isEmpty);
      expect(empty.isEmpty, isTrue);
    });

    test('ledger entries derive direction from the book, never a sign', () {
      final credit = IspLedgerEntry.fromIncome(_income);
      expect(credit.isCredit, isTrue);
      expect(credit.signedAmount, 250);
      expect(credit.reference, 'TRX-9');

      final debit = IspLedgerEntry.fromExpense(_pendingExpense);
      expect(debit.isCredit, isFalse);
      expect(debit.signedAmount, -300);
      expect(debit.isVoid, isFalse);

      final voided = IspLedgerEntry.fromIncome(_voidIncome);
      expect(voided.isVoid, isTrue);
    });

    test('ledger query equality drives the cache key', () {
      const base = IspLedgerQuery();
      expect(base, const IspLedgerQuery());
      expect(base == base.copyWith(search: 'x'), isFalse);
      expect(
        base.copyWith(scope: IspLedgerScope.income).scope,
        IspLedgerScope.income,
      );
      expect(base.hashCode, const IspLedgerQuery().hashCode);
      // The account filter survives copyWith only when provided.
      final withAccount = base.copyWith(accountId: 'acc-1');
      expect(withAccount.accountId, 'acc-1');
      expect(withAccount, isNot(base));
    });

    test('expense approval filter is only ever a known value', () {
      const query = IspExpenseQuery();
      expect(query.approvalFilter, isNull); // omitted entirely by default
      expect(
        const IspExpenseQuery(approval: 'pending').approvalFilter,
        'pending',
      );
      expect(const IspExpenseQuery(approval: 'ALL').approvalFilter, isNull);
      expect(const IspExpenseQuery(approval: 'bogus').approvalFilter, isNull);
    });

    test('account draft validation mirrors the backend rules', () {
      FinanceAccountDraft draft({
        String name = 'Cash Box',
        String kind = 'cash',
        num opening = 0,
        num overdraft = 0,
      }) => FinanceAccountDraft(
        name: name,
        kind: kind,
        openingAmount: opening,
        overdraftLimit: overdraft,
      ).sanitized();

      expect(draft().validate(), isNull);
      expect(
        draft(name: '').validate(),
        'An account name is required (up to 80 characters).',
      );
      expect(draft(kind: 'crypto').validate(), 'Unknown account type.');
      expect(
        draft(overdraft: -1).validate(),
        'The overdraft limit must be zero or a positive amount.',
      );
      expect(
        draft(opening: -100, overdraft: 0).validate(),
        'A negative opening balance requires an authorised overdraft limit.',
      );
      // A negative opening is fine within the authorised overdraft.
      expect(draft(opening: -100, overdraft: 100).validate(), isNull);
      // Opening cents only honoured on create.
      expect(draft().openingCents, 0);
      expect(
        FinanceAccountDraft(
          id: 'acc-1',
          name: 'x',
          kind: 'cash',
          openingAmount: 500,
        ).sanitized().openingCents,
        isNull,
      );
    });
  });

  // -------------------------------------------------------------------------
  group('17B.2 AppState finance caches and mutations', () {
    test(
      'income save success drops every finance cache exactly once',
      () async {
        final session = FakeFinanceSession()
          ..contextResult = _financeContextOwner
          ..incomePage = _incomePage()
          ..ledgerPage = const IspLedgerPage(
            entries: [],
            total: 0,
            offset: 0,
            hasMore: false,
          );
        final state = stateWith(session);
        await state.loadIspFinanceContext();
        await state.loadIspIncomes(const IspIncomeQuery());
        await state.loadIspLedger(const IspLedgerQuery());
        final revision = state.financeRevision;

        final result = await state.saveIncome(
          IncomeDraft(
            amount: 10,
            method: 'cash',
            accountId: 'acc-1',
            receivedAt: DateTime.now(),
            description: 'Fee',
          ),
        );
        expect(result.isSuccess, isTrue);
        expect(state.financeRevision, revision + 1);

        // Caches dropped → the SAME query refires instead of replaying.
        await state.loadIspIncomes(const IspIncomeQuery());
        expect(session.incomeQueries, hasLength(2));
        state.dispose();
      },
    );

    test('a failed income save changes nothing (no invalidation)', () async {
      final session = FakeFinanceSession()
        ..incomePage = _incomePage()
        ..incomeSaveResult = const IncomeMutationResult(
          state: IncomeMutationState.validationFailed,
          message: 'Amount must be greater than zero.',
        );
      final state = stateWith(session);
      await state.loadIspIncomes(const IspIncomeQuery());
      final revision = state.financeRevision;

      final result = await state.saveIncome(
        IncomeDraft(
          amount: 0,
          method: 'cash',
          accountId: 'acc-1',
          receivedAt: DateTime.now(),
          description: 'x',
        ),
      );
      expect(result.isSuccess, isFalse);
      expect(state.financeRevision, revision);
      await state.loadIspIncomes(const IspIncomeQuery());
      expect(session.incomeQueries, hasLength(1)); // still cached
      state.dispose();
    });

    test(
      'a successful approval drops BOTH expense and finance state',
      () async {
        final session = FakeFinanceSession()
          ..expensePage = IspExpensePage(
            expenses: const [_pendingExpense],
            total: 1,
            offset: 0,
            hasMore: false,
          )
          ..pnlReport = IspPnlReport.fromEnvelope(_pnlEnvelope);
        final state = stateWith(session);
        await state.loadIspExpenses(const IspExpenseQuery(approval: 'pending'));
        await state.loadIspPnlReport(IspReportRange.thisMonth());
        final financeRevision = state.financeRevision;
        final expenseRevision = state.expenseRevision;

        final result = await state.decideExpense(
          'exp-1',
          decision: ExpenseDecision.approve,
        );
        expect(result.isSuccess, isTrue);
        expect(session.approvalDecisions, [
          ('exp-1', ExpenseDecision.approve, null),
        ]);
        expect(state.financeRevision, financeRevision + 1);
        expect(state.expenseRevision, expenseRevision + 1);
        state.dispose();
      },
    );

    test('ledger loads are cached per query, P&L per range', () async {
      final session = FakeFinanceSession()
        ..ledgerPage = const IspLedgerPage(
          entries: [],
          total: 0,
          offset: 0,
          hasMore: false,
        )
        ..pnlReport = IspPnlReport.fromEnvelope(_pnlEnvelope);
      final state = stateWith(session);
      const query = IspLedgerQuery();
      await state.loadIspLedger(query);
      await state.loadIspLedger(query);
      expect(session.ledgerQueries, hasLength(1));
      await state.loadIspLedger(query.copyWith(search: 'x'));
      expect(session.ledgerQueries, hasLength(2));

      final month = IspReportRange.thisMonth();
      final lastMonth = IspReportRange.of(IspReportRangePreset.lastMonth);
      await state.loadIspPnlReport(month);
      await state.loadIspPnlReport(month);
      expect(session.pnlRanges, hasLength(1));
      await state.loadIspPnlReport(lastMonth);
      expect(session.pnlRanges, hasLength(2));
      state.dispose();
    });

    test('logout drops the finance caches too', () async {
      final session = FakeFinanceSession()
        ..incomePage = _incomePage()
        ..contextResult = _financeContextOwner;
      final state = stateWith(session);
      await state.loadIspIncomes(const IspIncomeQuery());
      await state.loadIspFinanceContext();
      final revision = state.financeRevision;

      await state.logout();
      expect(state.financeRevision, revision);
      await state.loadIspIncomes(const IspIncomeQuery());
      expect(session.incomeQueries, hasLength(2)); // re-fetched after logout
      state.dispose();
    });
  });

  // -------------------------------------------------------------------------
  group('17B.3 finance screens', () {
    testWidgets('income list renders rows, exact count and loaded-scope '
        'summary', (tester) async {
      final session = FakeFinanceSession()..incomePage = _incomePage();
      final state = stateWith(session);
      await tester.pumpWidget(screenHost(state, const IncomeScreen()));
      await settle(tester);

      expect(find.text('Installation fee'), findsOneWidget);
      expect(find.text('Duplicate entry'), findsOneWidget);
      expect(find.text('2 income entries'), findsOneWidget);
      expect(find.text('Shown income'), findsOneWidget);
      expect(find.text('Scope: shown results'), findsOneWidget);
      // The loaded row ৳250 appears in its row AND in the loaded-scope
      // summary (twice); the void ৳75 appears ONLY in its row — the
      // summary never counts voided money.
      expect(find.text('৳ 250'), findsNWidgets(2));
      expect(find.text('৳ 75'), findsOneWidget);
      // 'Void' appears as the status filter chip AND the row badge.
      expect(find.text('Void'), findsNWidgets(2));
      expect(tester.takeException(), isNull);
      await teardownState(tester, state);
    });

    testWidgets('income list shows the retry state on failure and recovers '
        'on retry', (tester) async {
      final session = FakeFinanceSession()..contextFails = false;
      session.incomePage = null;
      final state = stateWith(session);
      await tester.pumpWidget(screenHost(state, const IncomeScreen()));
      await settle(tester);
      expect(find.textContaining('not connected'), findsOneWidget);

      session.incomePage = _incomePage();
      await tester.tap(find.text('Retry'));
      await settle(tester, 6);
      expect(find.text('Installation fee'), findsOneWidget);
      await teardownState(tester, state);
    });

    testWidgets('income form refuses a draft without an account — ZERO '
        'backend calls, honest inline validation', (tester) async {
      final session = FakeFinanceSession()
        ..accounts = const [
          IspFinanceAccount(
            id: 'acc-1',
            kind: 'cash',
            name: 'Cash Box',
            balance: 5000,
          ),
        ]
        ..incomeCategories = const [
          IspIncomeCategory(id: 'cat-1', name: 'Installation'),
        ];
      final state = stateWith(session);
      await tester.pumpWidget(screenHost(state, const IncomeFormScreen()));
      await settle(tester, 6);

      await tester.enterText(find.byType(TextFormField).first, '250');
      // description is the 2nd TextFormField: amount, description,
      // reference, note (the pickers are dropdowns).
      await tester.enterText(find.byType(TextFormField).at(1), 'New fee');
      await tester.ensureVisible(
        find.widgetWithText(PrimaryButton, 'Record income'),
      );
      await tester.tap(find.widgetWithText(PrimaryButton, 'Record income'));
      await settle(tester, 8);

      // Local validation fails BEFORE any request — the service was never
      // called, so no write can possibly have happened.
      expect(session.incomeDrafts, isEmpty);
      expect(
        find.text('Select the account this money was received into.'),
        findsOneWidget,
      );
      // Still on the form — a client-side refusal never pretends to be a
      // backend outcome.
      expect(find.text('Change not applied'), findsNothing);
      expect(find.text('Record income'), findsWidgets);
      await teardownState(tester, state);
    });

    testWidgets('income form posts ONE draft to the picked account', (
      tester,
    ) async {
      final session = FakeFinanceSession()
        ..accounts = const [
          IspFinanceAccount(
            id: 'acc-1',
            kind: 'cash',
            name: 'Cash Box',
            balance: 5000,
          ),
        ]
        ..incomeCategories = const [
          IspIncomeCategory(id: 'cat-1', name: 'Installation'),
        ];
      final state = stateWith(session);
      await tester.pumpWidget(screenHost(state, const IncomeFormScreen()));
      await settle(tester, 6);

      await tester.enterText(find.byType(TextFormField).first, '250');
      await tester.enterText(find.byType(TextFormField).at(1), 'New fee');
      await tester.tap(find.text('Select an account'));
      await settle(tester);
      await tester.tap(find.textContaining('Cash Box'));
      await settle(tester);
      await tester.ensureVisible(
        find.widgetWithText(PrimaryButton, 'Record income'),
      );
      await tester.tap(find.widgetWithText(PrimaryButton, 'Record income'));
      await settle(tester, 8);

      expect(session.incomeDrafts, hasLength(1));
      expect(session.incomeDrafts.single.accountId, 'acc-1');
      expect(session.incomeDrafts.single.amount, 250);
      expect(find.text('Income recorded'), findsOneWidget);
      await teardownState(tester, state);
    });

    testWidgets('void income opens read-only: no save, no void, banner '
        'shown', (tester) async {
      final session = FakeFinanceSession()
        ..accounts = const [
          IspFinanceAccount(
            id: 'acc-1',
            kind: 'cash',
            name: 'Cash Box',
            balance: 0,
          ),
        ]
        ..incomeCategories = const [];
      final state = stateWith(session);
      await tester.pumpWidget(
        screenHost(state, IncomeFormScreen(income: _voidIncome)),
      );
      await settle(tester, 6);

      expect(find.textContaining('read-only'), findsOneWidget);
      expect(find.text('Record income'), findsNothing);
      expect(find.text('Save changes'), findsNothing);
      expect(find.text('Void income'), findsNothing);
      await teardownState(tester, state);
    });

    testWidgets('income categories manager renders and the add action '
        'needs the create grant', (tester) async {
      final session = FakeFinanceSession()
        ..incomeCategories = const [
          IspIncomeCategory(
            id: 'cat-1',
            name: 'Installation',
            description: 'One-time fees',
          ),
          IspIncomeCategory(id: 'cat-2', name: 'Old book', active: false),
        ];
      final state = stateWith(session);
      await tester.pumpWidget(
        screenHost(state, const IncomeCategoriesScreen()),
      );
      await settle(tester);

      expect(find.text('Installation'), findsOneWidget);
      expect(find.text('Archived'), findsOneWidget);
      expect(find.text('Active'), findsOneWidget);
      // Owner context → the add action exists.
      expect(find.byTooltip('Add category'), findsOneWidget);

      // An income-VIEW-only employee sees the list but no add action.
      final staff = FakeFinanceSession(
        context: staffWith(const [IspStaffPermissions.incomeView]),
      )..incomeCategories = const [];
      final staffState = stateWith(staff);
      await teardownState(tester, state);
      await tester.pumpWidget(
        screenHost(staffState, const IncomeCategoriesScreen()),
      );
      await settle(tester);
      expect(find.byTooltip('Add category'), findsNothing);
      await teardownState(tester, staffState);
    });

    testWidgets('accounts screen renders balances and totals; '
        'non-admins get no write affordances', (tester) async {
      final session = FakeFinanceSession()
        ..accounts = const [
          IspFinanceAccount(
            id: 'a1',
            kind: 'cash',
            name: 'Cash Box',
            balance: 5000,
            entries: 12,
          ),
          IspFinanceAccount(
            id: 'a2',
            kind: 'bkash',
            name: 'bKash Main',
            balance: -200,
            overdraftLimit: 500,
            active: false,
          ),
        ]
        ..contextResult = _financeContextOwner;
      final state = stateWith(session);
      await tester.pumpWidget(
        screenHost(state, FinanceAccountsScreen(canManage: true)),
      );
      await settle(tester, 8);

      expect(find.text('Cash Box'), findsOneWidget);
      // Header total counts ACTIVE accounts only: ৳5000 (the archived
      // −৳200 row is history, not balance) — shown once in the header and
      // once on the tile.
      expect(find.text('Total balance (active accounts)'), findsOneWidget);
      expect(find.text('৳ 5000'), findsNWidgets(2));
      expect(find.text('৳ -200'), findsOneWidget);
      expect(find.text('Archived'), findsOneWidget);
      expect(find.text('Require approval for expenses'), findsOneWidget);
      expect(find.byTooltip('Add account'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await teardownState(tester, state);
    });

    testWidgets('approval policy toggle issues exactly one settings call', (
      tester,
    ) async {
      final session = FakeFinanceSession()
        ..accounts = const []
        ..contextResult = _financeContextOwner;
      final state = stateWith(session);
      await tester.pumpWidget(
        screenHost(state, FinanceAccountsScreen(canManage: true)),
      );
      await settle(tester, 8);

      await tester.tap(find.byType(SwitchListTile));
      await settle(tester);
      // Confirmation dialog first.
      expect(find.text('Require expense approval?'), findsOneWidget);
      await tester.tap(find.text('Enable'));
      await settle(tester, 8);

      expect(session.settingsToggles, [true]);
      await teardownState(tester, state);
    });

    testWidgets('approvals queue renders pending rows and the decision '
        'posts exactly once with the typed outcome', (tester) async {
      final session = FakeFinanceSession()
        ..contextResult = _financeContextOwner
        ..expensePage = IspExpensePage(
          expenses: const [_pendingExpense],
          total: 1,
          offset: 0,
          hasMore: false,
        );
      final state = stateWith(session);
      await tester.pumpWidget(screenHost(state, const ApprovalsScreen()));
      await settle(tester, 8);

      expect(find.text('Diesel'), findsOneWidget);
      expect(find.text('৳ 300'), findsOneWidget);
      expect(find.text('1 pending expense'), findsOneWidget);

      await tester.tap(find.text('Approve'));
      await settle(tester);
      expect(find.text('Approve this expense?'), findsOneWidget);
      await tester.tap(find.text('Approve').last);
      await settle(tester, 8);

      expect(session.approvalDecisions, [
        ('exp-1', ExpenseDecision.approve, null),
      ]);
      // The typed outcome surfaces verbatim.
      expect(
        find.text('Expense approved and deducted from the account.'),
        findsOneWidget,
      );
      await teardownState(tester, state);
    });

    testWidgets('a view-only employee sees the queue but cannot decide', (
      tester,
    ) async {
      final session =
          FakeFinanceSession(
              context: staffWith(const [IspStaffPermissions.expensesView]),
            )
            ..contextResult = _financeContextIncomeOnly
            ..expensePage = IspExpensePage(
              expenses: const [_pendingExpense],
              total: 1,
              offset: 0,
              hasMore: false,
            );
      final state = stateWith(session);
      await tester.pumpWidget(screenHost(state, const ApprovalsScreen()));
      await settle(tester, 8);

      expect(find.text('Diesel'), findsOneWidget);
      final approve = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, 'Approve'),
      );
      expect(approve.onPressed, isNull); // disabled — no affordance
      expect(
        find.textContaining('need the approve permission'),
        findsOneWidget,
      );
      await teardownState(tester, state);
    });

    testWidgets('P&L screen renders the server aggregates and pending '
        'card', (tester) async {
      final session = FakeFinanceSession()
        ..pnlReport = IspPnlReport.fromEnvelope(_pnlEnvelope);
      final state = stateWith(session);
      await tester.pumpWidget(screenHost(state, const PnlScreen()));
      await settle(tester, 8);

      expect(find.text('৳ 1000'), findsOneWidget); // income
      // ৳400 appears on the expenses card and as a daily net bucket.
      expect(find.text('৳ 400'), findsWidgets);
      expect(find.text('৳ 600'), findsOneWidget); // net
      expect(find.text('AWAITING APPROVAL'), findsNothing); // overview-only
      expect(find.text('PENDING'), findsOneWidget);
      expect(find.text('REJECTED'), findsOneWidget);
      expect(find.text('Installation by category'), findsNothing);
      expect(find.text('Income by category'), findsOneWidget);
      expect(find.text('Fuel'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await teardownState(tester, state);
    });

    testWidgets('journal renders credit/debit signs and exact combined '
        'count', (tester) async {
      final session = FakeFinanceSession()
        ..accounts = const [
          IspFinanceAccount(
            id: 'acc-1',
            kind: 'cash',
            name: 'Cash Box',
            balance: 100,
          ),
        ]
        ..ledgerPage = const IspLedgerPage(
          entries: [
            IspLedgerEntry(
              sourceId: 'inc-1',
              scope: IspLedgerScope.income,
              amount: 250,
              description: 'Installation fee',
              category: 'Installation',
            ),
            IspLedgerEntry(
              sourceId: 'exp-1',
              scope: IspLedgerScope.expense,
              amount: 300,
              description: 'Diesel',
            ),
          ],
          total: 2,
          offset: 0,
          hasMore: false,
        );
      final state = stateWith(session);
      await tester.pumpWidget(screenHost(state, const LedgerScreen()));
      await settle(tester, 8);

      expect(find.text('Installation fee'), findsOneWidget);
      expect(find.text('Diesel'), findsOneWidget);
      expect(find.text('+ ৳ 250'), findsOneWidget);
      expect(find.text('− ৳ 300'), findsOneWidget);
      expect(find.text('2 transactions'), findsOneWidget);
      // Account filter: NOT offered on the default 'all' scope — the
      // backend has no expense-account parameter, so nothing is faked.
      expect(find.text('All accounts'), findsNothing);
      expect(
        find.text('Account filtering is available for money-in entries only.'),
        findsOneWidget,
      );

      // …and offered for the income scope, where it IS backend-supported.
      await tester.tap(find.text('Money in'));
      await settle(tester, 6);
      expect(find.text('All accounts'), findsOneWidget);

      // Withdrawn again for the expense scope, with the honest caption.
      await tester.tap(find.text('Money out'));
      await settle(tester, 6);
      expect(find.text('All accounts'), findsNothing);
      expect(
        find.text('Account filtering is available for money-in entries only.'),
        findsOneWidget,
      );
      await teardownState(tester, state);
    });

    testWidgets('journal row opens the read-only transaction detail', (
      tester,
    ) async {
      final session = FakeFinanceSession()
        ..ledgerPage = const IspLedgerPage(
          entries: [
            IspLedgerEntry(
              sourceId: 'inc-1',
              scope: IspLedgerScope.income,
              amount: 250,
              description: 'Installation fee',
              reference: 'TRX-9',
              occurredAt: null,
            ),
          ],
          total: 1,
          offset: 0,
          hasMore: false,
        );
      final state = stateWith(session);
      await tester.pumpWidget(screenHost(state, const LedgerScreen()));
      await settle(tester, 6);
      await tester.tap(find.text('Installation fee'));
      await settle(tester, 6);

      expect(find.text('Transaction detail'), findsOneWidget);
      expect(find.text('Credit (money in)'), findsOneWidget);
      expect(find.text('TRX-9'), findsOneWidget);
      expect(
        find.textContaining('Journal entries are read-only'),
        findsOneWidget,
      );
      await teardownState(tester, state);
    });

    testWidgets('workspace tabs follow the backend context, not the '
        'client', (tester) async {
      final session = FakeFinanceSession()
        ..contextResult = _financeContextOwner
        ..incomePage = _incomePage()
        ..accounts = const []
        ..incomeCategories = const []
        ..pnlReport = IspPnlReport.fromEnvelope(_pnlEnvelope)
        ..ledgerPage = const IspLedgerPage(
          entries: [],
          total: 0,
          offset: 0,
          hasMore: false,
        );
      final state = stateWith(session);
      await tester.pumpWidget(
        screenHost(state, const FinanceWorkspaceScreen()),
      );
      await settle(tester, 10);

      // Owner context: every tab + the approvals entry chip. ('Income'
      // is asserted as the CHIP — the overview legend uses the same word.)
      expect(find.widgetWithText(ChoiceChip, 'Overview'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'Income'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'Journal'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'Accounts'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'P & L'), findsOneWidget);
      expect(find.text('Approvals'), findsOneWidget);
      await teardownState(tester, state);

      // income.view-only employee: NO Journal, NO P&L, NO approvals.
      final limited =
          FakeFinanceSession(
              context: staffWith(const [IspStaffPermissions.incomeView]),
            )
            ..contextResult = _financeContextIncomeOnly
            ..incomePage = _incomePage()
            ..accounts = const [];
      final limitedState = stateWith(limited);
      await tester.pumpWidget(
        screenHost(limitedState, const FinanceWorkspaceScreen()),
      );
      await settle(tester, 10);
      expect(find.widgetWithText(ChoiceChip, 'Income'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, 'Accounts'), findsOneWidget);
      expect(find.text('Journal'), findsNothing);
      expect(find.text('P & L'), findsNothing);
      expect(find.text('Approvals'), findsNothing);
      await teardownState(tester, limitedState);
    });

    testWidgets('workspace surfaces a denied context honestly with retry', (
      tester,
    ) async {
      final session = FakeFinanceSession()
        ..contextFails = true
        ..contextResult = _financeContextOwner;
      final state = stateWith(session);
      await tester.pumpWidget(
        screenHost(state, const FinanceWorkspaceScreen()),
      );
      await settle(tester, 8);

      expect(
        find.textContaining('You do not have permission to open this section.'),
        findsOneWidget,
      );
      // The context NEVER silently succeeds: no tabs without a context.
      expect(find.text('Journal'), findsNothing);

      await tester.tap(find.text('Retry'));
      await settle(tester, 10);
      expect(find.text('Journal'), findsOneWidget);
      await teardownState(tester, state);
    });

    testWidgets('overview renders P&L, accounts and recent transactions '
        'from real envelopes only', (tester) async {
      final session = FakeFinanceSession()
        ..pnlReport = IspPnlReport.fromEnvelope(_pnlEnvelope)
        ..accounts = const [
          IspFinanceAccount(
            id: 'a1',
            kind: 'cash',
            name: 'Cash Box',
            balance: 5000,
          ),
        ]
        ..ledgerPage = const IspLedgerPage(
          entries: [
            IspLedgerEntry(
              sourceId: 'inc-1',
              scope: IspLedgerScope.income,
              amount: 250,
              description: 'Installation fee',
            ),
          ],
          total: 1,
          offset: 0,
          hasMore: false,
        );
      final state = stateWith(session);
      await tester.pumpWidget(
        // Scaffold mirrors how the overview is hosted in the app (inside
        // the workspace shell): its range ChoiceChips need a Material.
        screenHost(
          state,
          Scaffold(body: FinanceOverviewScreen(onOpenTab: (_) {})),
        ),
      );
      await settle(tester, 10);

      expect(find.text('INCOME'), findsOneWidget);
      expect(find.text('৳ 1000'), findsOneWidget);
      expect(find.text('Cash Box'), findsOneWidget);
      expect(find.text('Installation fee'), findsOneWidget);
      expect(find.text('+ ৳ 250'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await teardownState(tester, state);
    });
  });

  // -------------------------------------------------------------------------
  group('17B.4 route guard', () {
    test('tenant.finance: owner in, employees only with income.view', () {
      expect(
        RouteGuard.decideById(ispAdminContext(), 'tenant.finance').allowed,
        isTrue,
      );
      expect(
        RouteGuard.decideById(
          staffWith(const [IspStaffPermissions.incomeView]),
          'tenant.finance',
        ).allowed,
        isTrue,
      );
      // expenses.view alone does NOT open the finance workspace — the
      // backend entry gate is income.view for staff.
      expect(
        RouteGuard.decideById(
          staffWith(const [IspStaffPermissions.expensesView]),
          'tenant.finance',
        ).denial,
        AccessDenial.missingPermission,
      );
      expect(
        RouteGuard.decideById(staffWith(const []), 'tenant.finance').denial,
        AccessDenial.missingPermission,
      );
    });

    test('tenant.finance: customers and platform roles are denied', () {
      expect(
        RouteGuard.decideById(customerContext(), 'tenant.finance').denial,
        AccessDenial.missingRole,
      );
    });

    test('tenant.finance: without the billing entitlement nobody sees it', () {
      final noBilling = ispAdminContext(
        features: {...allFeatures, 'billing': false},
      );
      expect(
        RouteGuard.decideById(noBilling, 'tenant.finance').denial,
        AccessDenial.missingFeature,
      );
    });

    test('the staff fixture with default grants stays finance-free', () {
      final ids = [
        for (final item in RoleNavigationConfig.allowedFor(
          staffWith(const [IspStaffPermissions.incomeView]),
        ))
          item.id,
      ];
      expect(ids, contains('tenant.finance'));
      final bare = [
        for (final item in RoleNavigationConfig.allowedFor(
          staffWith(const [
            IspStaffPermissions.customersView,
            IspStaffPermissions.paymentsView,
          ]),
        ))
          item.id,
      ];
      expect(bare, isNot(contains('tenant.finance')));
    });
  });
}
