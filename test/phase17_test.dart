import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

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
import 'package:apace_isp/features/expenses/expense_categories_screen.dart';
import 'package:apace_isp/features/expenses/expense_form_screen.dart';
import 'package:apace_isp/features/expenses/expenses_screen.dart';
import 'package:apace_isp/features/reports/report_screens.dart';
import 'package:apace_isp/features/reports/reports_home_screen.dart';
import 'package:apace_isp/navigation/app_navigation.dart';
import 'package:apace_isp/navigation/route_guard.dart';

import 'customers_module_test.dart' show screenHost;
import 'navigation_test.dart'
    show
        allowedIds,
        customerContext,
        ispAdminContext,
        ispStaffContext,
        stateFor,
        superAdminContext;
import 'phase6_test.dart' show Harness;

// ---------------------------------------------------------------------------
// Phase 17 — Income & Expense bookkeeping.
//
// Three layers, one rule throughout: every number on screen is parsed from
// a fixture envelope or derived from it, every write is ONE gated RPC with
// an exactly-recorded payload, and a caller without the exact permission
// issues ZERO expense calls.
// ---------------------------------------------------------------------------

// --------------------------- fixtures -------------------------------------

const _expense = IspExpense(
  id: 'exp-1',
  amount: 300,
  description: 'Office rent',
  categoryId: 'cat-1',
  category: 'Rent',
  method: 'cash',
  status: 'active',
  createdByName: 'Ops Admin',
);

const _voidExpense = IspExpense(
  id: 'exp-9',
  amount: 90,
  description: 'Voided contractor payout',
  method: 'cash',
  status: 'void',
);

IspExpensePage _page([List<IspExpense>? rows]) => IspExpensePage(
  expenses:
      rows ??
      const [
        _expense,
        IspExpense(
          id: 'exp-2',
          amount: 150,
          description: 'Diesel',
          method: 'bkash',
        ),
      ],
  total: 2,
  offset: 0,
  hasMore: false,
);

const _categories = [
  IspExpenseCategory(id: 'cat-1', name: 'Rent', description: 'Premises'),
  IspExpenseCategory(id: 'cat-2', name: 'Utilities', description: 'Power'),
  IspExpenseCategory(id: 'cat-3', name: 'Retired', active: false),
];

final _expenseReport = IspExpenseReport(
  total: 450,
  count: 3,
  categories: const [
    IspReportSlice(label: 'Rent', value: 300, count: 2),
    IspReportSlice(label: 'Uncategorised', value: 150, count: 1),
  ],
  methods: const [
    IspReportSlice(label: 'cash', value: 450, count: 3),
    IspReportSlice(label: 'bkash', value: 150, count: 1),
  ],
  daily: const [
    IspReportSlice(label: '06 Oct', value: 300, count: 2),
    IspReportSlice(label: '07 Oct', value: 150, count: 1),
  ],
  rows: const [
    IspExpenseReportRow(
      id: 'exp-1',
      amount: 300,
      description: 'Office rent',
      category: 'Rent',
      method: 'cash',
    ),
    IspExpenseReportRow(
      id: 'exp-2',
      amount: 150,
      description: 'Diesel',
      method: 'bkash',
    ),
  ],
  rowsTotal: 3,
);

const _emptyExpenseReport = IspExpenseReport(
  total: 0,
  count: 0,
  categories: [],
  methods: [],
  daily: [],
  rows: [],
  rowsTotal: 0,
);

const _collection = IspCollectionReport(
  total: 1500,
  count: 3,
  average: 500,
  methods: [],
  daily: [],
  rows: [],
  rowsTotal: 0,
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

// --------------------------- fake session ---------------------------------

/// Session stub serving the expense screens: scripted fixtures per load,
/// call counters per action and an optional gate to observe loading states.
/// A missing fixture fails exactly like the unconnected service — never a
/// fabricated zero.
class FakeExpenseSession extends UnconnectedPortalService
    implements TenantSession {
  FakeExpenseSession({UserContext? context})
    : _context = context ?? ispAdminContext();

  final UserContext? _context;

  IspExpensePage? page;
  List<IspExpenseCategory>? categories;
  IspExpenseReport? report;
  IspCollectionReport? collection;
  ExpenseMutationResult? saveResult;
  ExpenseMutationResult? voidResult;
  ExpenseMutationResult? categoryResult;

  /// When set, every load waits here — the loading state under test.
  Completer<void>? gate;

  /// Set to make the NEXT list load fail once (retry contract).
  bool listFails = false;

  final loads = <String, int>{};
  final queries = <String, IspExpenseQuery>{};
  final categoryRequests = <bool>[];
  final savedDrafts = <ExpenseDraft>[];
  final voidedIds = <String>[];
  final categoryDrafts = <ExpenseCategoryDraft>[];

  // Existing expense scenarios use the SQL default (direct expenses).
  // Phase 19 scenarios override these fixtures for approval/restriction.
  IspFinanceContext? finance = const IspFinanceContext(ownerOrAdmin: true);
  List<IspFinanceAccount>? accounts = const [];
  @override
  Future<IspFinanceContext> loadIspFinanceContext() =>
      _serve('finance', finance);
  @override
  Future<List<IspFinanceAccount>> loadIspFinanceAccounts({
    bool includeArchived = false,
  }) => _serve('accounts', accounts);

  Future<T> _serve<T>(String key, T? value) async {
    loads[key] = (loads[key] ?? 0) + 1;
    final waiting = gate;
    if (waiting != null) await waiting.future;
    if (key == 'list' && listFails) {
      listFails = false;
      throw const PortalFailure('Expenses are unavailable right now.');
    }
    final resolved = value;
    if (resolved == null) throw const ServiceUnavailable();
    return resolved;
  }

  @override
  Future<IspExpensePage> loadIspExpenses(IspExpenseQuery query) {
    queries['list'] = query;
    return _serve('list', page);
  }

  @override
  Future<List<IspExpenseCategory>> loadIspExpenseCategories({
    bool includeArchived = false,
  }) {
    categoryRequests.add(includeArchived);
    return _serve('categories', categories);
  }

  @override
  Future<IspExpenseReport> loadIspExpenseReport(IspReportRange range) =>
      _serve('report', report);

  @override
  Future<IspCollectionReport> loadIspCollectionReport(IspReportRange range) =>
      _serve('collection', collection);

  @override
  Future<ExpenseMutationResult> saveExpense(ExpenseDraft draft) async {
    savedDrafts.add(draft);
    final waiting = gate;
    if (waiting != null) await waiting.future;
    return saveResult ??
        const ExpenseMutationResult(
          state: ExpenseMutationState.success,
          message: 'Expense recorded.',
        );
  }

  @override
  Future<ExpenseMutationResult> voidExpense(String expenseId) async {
    voidedIds.add(expenseId);
    return voidResult ??
        const ExpenseMutationResult(
          state: ExpenseMutationState.success,
          message: 'Expense voided.',
        );
  }

  @override
  Future<ExpenseMutationResult> saveExpenseCategory(
    ExpenseCategoryDraft draft,
  ) async {
    categoryDrafts.add(draft);
    return categoryResult ??
        const ExpenseMutationResult(
          state: ExpenseMutationState.success,
          message: 'Category added.',
        );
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

AppState stateWith(FakeExpenseSession session) =>
    AppState(SnapshotRepository(), service: session);

Future<void> settle(WidgetTester tester, [int pumps = 4]) async {
  for (var i = 0; i < pumps; i++) {
    await tester.pump();
  }
}

Future<void> teardownState(WidgetTester tester, AppState state) async {
  await tester.pumpWidget(const SizedBox());
  state.dispose();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  // -------------------------------------------------------------------------
  // 17.1 — model derivations: vocabulary, validation, cents, envelopes.
  // -------------------------------------------------------------------------
  group('17.1 expense models', () {
    test(
      'method vocabulary matches the backend CHECK and labels read well',
      () {
        expect(IspExpenseMethods.all, [
          'cash',
          'bkash',
          'nagad',
          'rocket',
          'bank',
          'card',
        ]);
        expect(IspExpenseMethods.isKnown('bkash'), isTrue);
        expect(IspExpenseMethods.isKnown(' bitcoin '), isFalse);
        expect(IspExpenseMethods.labelOf('bkash'), 'Bkash');
        expect(IspExpenseMethods.labelOf(''), 'Other');
      },
    );

    test('access gates: admins by role, employees by exact grant', () {
      final admin = ispAdminContext();
      expect(ExpenseAccess.canView(admin), isTrue);
      expect(ExpenseAccess.canCreate(admin), isTrue);
      expect(ExpenseAccess.canEdit(admin), isTrue);

      final staff = ispStaffContext(
        permissions: const [
          'expenses.view',
          'expenses.create',
          'expenses.edit',
        ],
      );
      expect(ExpenseAccess.canView(staff), isTrue);
      expect(ExpenseAccess.canCreate(staff), isTrue);
      expect(ExpenseAccess.canEdit(staff), isTrue);

      final viewer = ispStaffContext(permissions: const ['expenses.view']);
      expect(ExpenseAccess.canView(viewer), isTrue);
      expect(ExpenseAccess.canCreate(viewer), isFalse);
      expect(ExpenseAccess.canEdit(viewer), isFalse);

      final recorder = ispStaffContext(permissions: const ['expenses.create']);
      expect(ExpenseAccess.canView(recorder), isFalse);
      expect(ExpenseAccess.canCreate(recorder), isTrue);

      expect(ExpenseAccess.canView(customerContext()), isFalse);
      expect(ExpenseAccess.canCreate(customerContext()), isFalse);
      expect(ExpenseAccess.canView(superAdminContext()), isFalse);
      expect(ExpenseAccess.canView(null), isFalse);
      expect(
        ExpenseAccess.canView(
          UserContext.resolve(rawRole: 'unknown', userId: 'user-1'),
        ),
        isFalse,
      );
    });

    test('query value equality and window detection', () {
      const a = IspExpenseQuery(search: 'diesel');
      const b = IspExpenseQuery(search: 'diesel');
      const c = IspExpenseQuery(search: 'rent');
      expect(a, b);
      expect(a.hashCode, b.hashCode);
      expect(a, isNot(c));
      expect(a.hasWindow, isFalse);
      expect(
        IspExpenseQuery(
          from: DateTime(2026, 10, 1),
          to: DateTime(2026, 10, 8),
        ).hasWindow,
        isTrue,
      );
    });

    test('status filter maps to the exact backend vocabulary', () {
      expect(IspExpenseFilter.all.rpcValue, 'all');
      expect(IspExpenseFilter.active.rpcValue, 'active');
      expect(IspExpenseFilter.voided.rpcValue, 'void');
      expect(IspExpenseFilter.parse('void'), IspExpenseFilter.voided);
      expect(IspExpenseFilter.parse('nonsense'), IspExpenseFilter.all);
      expect(IspExpenseFilter.voided.label, 'Void');
    });

    test('draft validation mirrors the backend rules exactly', () {
      final valid = ExpenseDraft(
        amount: 123.45,
        method: 'bkash',
        spentAt: DateTime.now(),
        description: '  Diesel  ',
        note: ' two cans ',
      ).sanitized();
      expect(valid.validate(), isNull);
      expect(valid.amountCents, 12345);
      expect(valid.description, 'Diesel');
      expect(valid.note, 'two cans');
      expect(valid.isCreate, isTrue);

      String? error(ExpenseDraft draft) => draft.validate();
      expect(
        error(
          ExpenseDraft(
            amount: 0,
            method: 'cash',
            spentAt: DateTime.now(),
            description: 'x',
          ),
        ),
        'Amount must be greater than zero.',
      );
      expect(
        error(
          ExpenseDraft(
            amount: -5,
            method: 'cash',
            spentAt: DateTime.now(),
            description: 'x',
          ),
        ),
        'Amount must be greater than zero.',
      );
      expect(
        error(
          ExpenseDraft(
            amount: 10,
            method: 'bitcoin',
            spentAt: DateTime.now(),
            description: 'x',
          ),
        ),
        'Unknown payment method.',
      );
      expect(
        error(
          ExpenseDraft(
            amount: 10,
            method: 'cash',
            spentAt: DateTime.now(),
            description: '   ',
          ),
        ),
        'A description is required (up to 300 characters).',
      );
      expect(
        error(
          ExpenseDraft(
            amount: 10,
            method: 'cash',
            spentAt: DateTime.now(),
            description: 'x',
            note: 'n' * 501,
          ),
        ),
        'The note is too long (up to 500 characters).',
      );
      expect(
        error(
          ExpenseDraft(
            amount: 10,
            method: 'cash',
            spentAt: DateTime.now().add(const Duration(days: 5)),
            description: 'x',
          ),
        ),
        'The expense date is out of range.',
      );
      // Cents guard: an unrepresentable amount is refused, never rounded.
      expect(
        ExpenseDraft(
          amount: 999999999999999,
          method: 'cash',
          spentAt: DateTime.now(),
          description: 'x',
        ).amountCents,
        isNull,
      );
      expect(
        ExpenseDraft(
          id: 'exp-1',
          amount: 10,
          method: 'cash',
          spentAt: DateTime.now(),
          description: 'x',
        ).isCreate,
        isFalse,
      );
    });

    test('category draft validation', () {
      expect(const ExpenseCategoryDraft(name: 'Rent').validate(), isNull);
      expect(
        const ExpenseCategoryDraft(name: '  ').validate(),
        'Category name is required (up to 80 characters).',
      );
      expect(
        ExpenseCategoryDraft(name: 'x' * 81).validate(),
        'Category name is required (up to 80 characters).',
      );
      expect(
        ExpenseCategoryDraft(name: 'Rent', description: 'd' * 301).validate(),
        'The description is too long (up to 300 characters).',
      );
      expect(const ExpenseCategoryDraft(name: 'Rent').isCreate, isTrue);
      expect(
        const ExpenseCategoryDraft(id: 'cat-1', name: 'Rent').isCreate,
        isFalse,
      );
    });

    test('mutation envelope mapping reads ok and code together', () {
      final created = ExpenseMutationResult.fromEnvelope(const {
        'ok': true,
        'code': 'created',
        'message': 'Expense recorded.',
        'expense': {'id': 'exp-1', 'amount': 123.45, 'description': 'Diesel'},
      });
      expect(created.isSuccess, isTrue);
      expect(created.message, 'Expense recorded.');
      expect(created.expense?.id, 'exp-1');
      expect(created.expense?.amount, 123.45);

      // The SAME code is a success for a repeated void…
      final repeated = ExpenseMutationResult.fromEnvelope(const {
        'ok': true,
        'code': 'already_void',
        'message': 'This expense is already void.',
      });
      expect(repeated.isSuccess, isTrue);

      // …and a refusal when an edit hits a frozen row.
      final frozen = ExpenseMutationResult.fromEnvelope(const {
        'ok': false,
        'code': 'already_void',
        'message': 'This expense is void and can no longer be edited.',
      });
      expect(frozen.state, ExpenseMutationState.alreadyVoid);
      expect(frozen.isSuccess, isFalse);

      expect(
        ExpenseMutationResult.fromEnvelope(const {
          'ok': false,
          'code': 'category_not_found',
        }).state,
        ExpenseMutationState.categoryNotFound,
      );
      expect(
        ExpenseMutationResult.fromEnvelope(const {
          'ok': false,
          'code': 'duplicate_name',
        }).state,
        ExpenseMutationState.duplicateName,
      );
      expect(
        ExpenseMutationResult.fromEnvelope(const {
          'ok': false,
          'code': 'restricted',
        }).state,
        ExpenseMutationState.restricted,
      );
      expect(
        ExpenseMutationResult.fromEnvelope(const {
          'ok': false,
          'code': 'not_found',
        }).state,
        ExpenseMutationState.notFound,
      );
      expect(
        ExpenseMutationResult.fromEnvelope(const {
          'ok': false,
          'code': 'validation_failed',
        }).state,
        ExpenseMutationState.validationFailed,
      );
      // Unknown codes are never a guessed success, and a message-less
      // envelope still carries honest copy.
      final unknown = ExpenseMutationResult.fromEnvelope(const {
        'ok': false,
        'code': 'weird_future_code',
      });
      expect(unknown.state, ExpenseMutationState.backendError);
      expect(unknown.message, isNotEmpty);

      final category = ExpenseMutationResult.fromEnvelope(const {
        'ok': true,
        'code': 'created',
        'message': 'Category added.',
        'category': {'id': 'cat-1', 'name': 'Rent', 'active': true},
      });
      expect(category.category?.name, 'Rent');
    });

    test('report envelope parses totals, slices and bounded rows', () {
      final report = IspExpenseReport.fromEnvelope(const {
        'from': '2026-10-02T00:00:00Z',
        'to': '2026-10-10T00:00:00Z',
        'total': 450,
        'count': 3,
        'by_category': [
          {'label': 'Rent', 'amount': 300, 'count': 2},
          {'label': 'Uncategorised', 'amount': 150, 'count': 1},
        ],
        'by_method': [
          {'label': 'cash', 'amount': 450, 'count': 3},
        ],
        'by_day': [
          {'label': '06 Oct', 'amount': 300, 'count': 2},
          {'label': '07 Oct', 'amount': 150, 'count': 1},
        ],
        'rows': [
          {
            'id': 'exp-1',
            'amount': 300,
            'description': 'Office rent',
            'spent_at': '2026-10-06T09:00:00Z',
            'method': 'cash',
            'category': 'Rent',
            'status': 'active',
          },
        ],
        'rows_total': 3,
      });
      expect(report.total, 450);
      expect(report.count, 3);
      expect(report.average, 150);
      expect(report.categories, hasLength(2));
      expect(report.categories.first.label, 'Rent');
      expect(report.categories.first.value, 300);
      expect(report.methods.first.label, 'cash');
      expect(report.daily, hasLength(2));
      expect(report.rows, hasLength(1));
      expect(report.rows.first.spentAt, isNotNull);
      expect(report.rowsTotal, 3);
      expect(report.isEmpty, isFalse);
      expect(report.categories.fold<num>(0, (sum, s) => sum + s.value), 450);
    });

    test('a malformed report envelope degrades to zeros, never throws', () {
      final report = IspExpenseReport.fromEnvelope(const {});
      expect(report.total, 0);
      expect(report.count, 0);
      expect(report.categories, isEmpty);
      expect(report.methods, isEmpty);
      expect(report.daily, isEmpty);
      expect(report.rows, isEmpty);
      expect(report.rowsTotal, 0);
      expect(report.average, isNull);
      expect(report.isEmpty, isTrue);
      expect(report.from, isNull);
    });
  });

  // -------------------------------------------------------------------------
  // 17.2 — access gates, route guard and the reports card gate.
  // -------------------------------------------------------------------------
  group('17.2 access and navigation', () {
    AppNavigationItem expensesItem() =>
        RoleNavigationConfig.byId('tenant.expenses')!;

    test('the expenses route carries permission-only gating', () {
      final item = expensesItem();
      expect(item.label, 'Expenses');
      expect(item.requiredPermission, 'expenses.view');
      expect(item.requiredFeature, isNull, reason: 'no plan feature exists');
      expect(item.section, 'Operations');
      expect(item.allowedRoles, {AppRole.ispAdmin, AppRole.ispEmployee});
      expect(item.requiresTenant, isTrue);
      expect(item.visibleInNav, isTrue);
    });

    test('route guard: admin, granted staff in; everyone else out', () {
      final item = expensesItem();
      expect(RouteGuard.decide(ispAdminContext(), item).allowed, isTrue);

      final granted = ispStaffContext(permissions: const ['expenses.view']);
      expect(RouteGuard.decide(granted, item).allowed, isTrue);

      final denied = ispStaffContext(permissions: const ['customers.view']);
      final decision = RouteGuard.decide(denied, item);
      expect(decision.allowed, isFalse);
      expect(decision.denial, isNot(AccessDenial.none));
      expect(decision.message, contains('permission'));

      expect(RouteGuard.decide(customerContext(), item).allowed, isFalse);
      expect(RouteGuard.decide(superAdminContext(), item).allowed, isFalse);
      expect(
        RouteGuard.decide(ispStaffContext(permissions: const []), item).allowed,
        isFalse,
      );
    });

    test('the expenses route is the only expenses entry in the registry', () {
      final ids = [
        for (final item in RoleNavigationConfig.all)
          if (item.id.contains('expenses')) item.id,
      ];
      expect(ids, ['tenant.expenses']);
      expect(allowedIds(ispAdminContext()), contains('tenant.expenses'));
      // A staff member without the grant never sees it in their menu.
      expect(
        allowedIds(ispStaffContext(permissions: const ['customers.view'])),
        isNot(contains('tenant.expenses')),
      );
      expect(
        allowedIds(ispStaffContext(permissions: const ['expenses.view'])),
        contains('tenant.expenses'),
      );
    });

    test('the permission catalog matches the backend: expenses trio + the '
        'four finance keys', () {
      // 202610090002 extends the catalog from 18 to 22 keys in BOTH
      // copies together: expenses.approve + income.view/create/edit.
      expect(IspStaffPermissions.all, hasLength(22));
      expect(IspStaffPermissions.all.sublist(15), [
        'expenses.view',
        'expenses.create',
        'expenses.edit',
        'expenses.approve',
        'income.view',
        'income.create',
        'income.edit',
      ]);
      for (final key in const [
        'expenses.view',
        'expenses.create',
        'expenses.edit',
        'expenses.approve',
        'income.view',
        'income.create',
        'income.edit',
      ]) {
        expect(IspStaffPermissions.isKnown(key), isTrue);
        expect(StaffPermissionLabels.of(key), isNot(key));
      }
      expect(
        StaffPermissionLabels.groups.map((g) => g.title),
        contains('Expenses'),
      );
      // Sanitizing a grant set can only ever DROP unknown keys.
      expect(
        IspStaffPermissions.sanitize(const ['expenses.view', 'expenses.admin']),
        {'expenses.view'},
      );
    });

    test('P&L card needs reports.view AND expenses.view', () {
      const pnl = IspReportKind.pnl;
      expect(IspReportAccess.featureOf(pnl), isNull);

      final both = ispStaffContext(
        permissions: const ['reports.view', 'expenses.view'],
      );
      expect(IspReportAccess.canOpen(both, pnl), isTrue);
      expect(IspReportAccess.visibleKinds(both), contains(pnl));

      final reportsOnly = ispStaffContext(permissions: const ['reports.view']);
      expect(IspReportAccess.canOpen(reportsOnly, pnl), isFalse);
      expect(IspReportAccess.visibleKinds(reportsOnly), isNot(contains(pnl)));

      expect(IspReportAccess.canOpen(ispAdminContext(), pnl), isTrue);
      expect(IspReportAccess.visibleKinds(ispAdminContext()), contains(pnl));
      expect(IspReportAccess.canOpen(customerContext(), pnl), isFalse);

      // The expense-side permission never widens the reports surface for a
      // caller without reports.view itself.
      final expensesOnly = ispStaffContext(
        permissions: const ['expenses.view'],
      );
      expect(IspReportAccess.canOpen(expensesOnly, pnl), isFalse);
    });
  });

  // -------------------------------------------------------------------------
  // 17.3 — service layer over the mock Supabase harness: exact payloads,
  // zero calls for denied callers, typed transport failures.
  // -------------------------------------------------------------------------
  group('17.3 expense service', () {
    test('list pushes every filter down and parses the exact page', () async {
      final h = Harness()..role = 'isp_admin';
      await h.login();
      final from = DateTime(2026, 10, 1);
      final to = DateTime(2026, 10, 8);
      final page = await h.api.loadIspExpenses(
        IspExpenseQuery(
          search: 'diesel',
          categoryId: 'cat-1',
          method: 'bkash',
          status: IspExpenseFilter.active,
          from: from,
          to: to,
          offset: 40,
          limit: 10,
        ),
      );
      expect(page.total, 2);
      expect(page.expenses, hasLength(2));
      expect(page.expenses.first.description, 'Office rent');
      expect(page.expenses.first.createdByName, 'Ops Admin');
      expect(page.hasMore, isFalse);
      expect(h.rpcCount('tenant_expense_list'), 1);
      final params = h.rpcParams['tenant_expense_list']!;
      expect(params['p_search'], 'diesel');
      expect(params['p_category_id'], 'cat-1');
      expect(params['p_method'], 'bkash');
      expect(params['p_status'], 'active');
      expect(params['p_limit'], 10);
      expect(params['p_offset'], 40);
      expect(params['p_from'], from.toUtc().toIso8601String());
      expect(params['p_to'], to.toUtc().toIso8601String());
      expect(params['p_from'], contains('T'), reason: 'instants, not dates');
      await h.client.dispose();
    });

    test(
      'a default query sends nulls for unused filters and all for status',
      () async {
        final h = Harness()..role = 'isp_admin';
        await h.login();
        await h.api.loadIspExpenses(const IspExpenseQuery());
        final params = h.rpcParams['tenant_expense_list']!;
        expect(params['p_from'], isNull);
        expect(params['p_to'], isNull);
        expect(params['p_category_id'], isNull);
        expect(params['p_method'], isNull);
        expect(params['p_search'], isNull);
        expect(params['p_status'], 'all');
        expect(params['p_limit'], 20);
        expect(params['p_offset'], 0);
        await h.client.dispose();
      },
    );

    test('report rides the range preset with the client offset', () async {
      final h = Harness()..role = 'isp_admin';
      await h.login();
      final range = IspReportRange.of(IspReportRangePreset.last7Days);
      final report = await h.api.loadIspExpenseReport(range);
      expect(report.total, 450);
      expect(report.count, 3);
      expect(report.categories, hasLength(2));
      expect(report.rowsTotal, 3);
      expect(h.rpcCount('tenant_expense_report'), 1);
      final params = h.rpcParams['tenant_expense_report']!;
      expect(params['p_from'], range.fromUtcIso);
      expect(params['p_to'], range.toUtcIso);
      expect(params['p_offset_minutes'], range.offsetMinutes);
      await h.client.dispose();
    });

    test('categories request the archived flag exactly', () async {
      final h = Harness()..role = 'isp_admin';
      await h.login();
      final active = await h.api.loadIspExpenseCategories();
      expect(active, hasLength(3));
      expect(active.where((c) => !c.active), hasLength(1));
      expect(
        h.rpcParams['tenant_expense_categories']!['p_include_archived'],
        isFalse,
      );
      await h.api.loadIspExpenseCategories(includeArchived: true);
      expect(
        h.rpcParams['tenant_expense_categories']!['p_include_archived'],
        isTrue,
      );
      expect(h.rpcCount('tenant_expense_categories'), 2);
      await h.client.dispose();
    });

    test(
      'create sends integer cents and a UTC instant, never a tenant id',
      () async {
        final h = Harness()..role = 'isp_admin';
        await h.login();
        final result = await h.api.saveExpense(
          ExpenseDraft(
            categoryId: 'cat-1',
            amount: 123.45,
            method: 'bkash',
            spentAt: DateTime.utc(2026, 10, 8, 10),
            description: 'Diesel',
            note: 'two cans',
          ),
        );
        expect(result.isSuccess, isTrue);
        expect(result.expense?.amount, 123.45);
        expect(h.rpcCount('tenant_expense_save'), 1);
        final params = h.rpcParams['tenant_expense_save']!;
        expect(params['p_id'], isNull, reason: 'null id = create');
        expect(params['p_category_id'], 'cat-1');
        expect(params['p_amount_cents'], 12345);
        expect(params['p_method'], 'bkash');
        expect(params['p_spent_at'], '2026-10-08T10:00:00.000Z');
        expect(params['p_description'], 'Diesel');
        expect(params['p_note'], 'two cans');
        expect(params.keys, isNot(contains('tenant_id')));
        await h.client.dispose();
      },
    );

    test(
      'edit travels the id; a locally invalid draft writes NOTHING',
      () async {
        final h = Harness()..role = 'isp_admin';
        await h.login();
        await h.api.saveExpense(
          ExpenseDraft(
            id: 'exp-1',
            amount: 50,
            method: 'cash',
            spentAt: DateTime.now(),
            description: 'Office rent',
          ),
        );
        expect(h.rpcParams['tenant_expense_save']!['p_id'], 'exp-1');

        final rejected = await h.api.saveExpense(
          ExpenseDraft(
            amount: 0,
            method: 'cash',
            spentAt: DateTime.now(),
            description: '',
          ),
        );
        expect(rejected.state, ExpenseMutationState.validationFailed);
        expect(h.rpcCount('tenant_expense_save'), 1, reason: 'no second call');
        await h.client.dispose();
      },
    );

    test('void travels the id and maps an unknown id locally', () async {
      final h = Harness()..role = 'isp_admin';
      await h.login();
      final missing = await h.api.voidExpense('not-a-uuid');
      expect(missing.state, ExpenseMutationState.notFound);
      expect(h.rpcCount('tenant_expense_void'), 0);

      final result = await h.api.voidExpense(
        '00000000-0000-4000-8000-000000000001',
      );
      expect(result.isSuccess, isTrue);
      expect(result.expense?.status, 'void');
      expect(
        h.rpcParams['tenant_expense_void']!['p_id'],
        '00000000-0000-4000-8000-000000000001',
      );
      await h.client.dispose();
    });

    test(
      'category save: create sends no id, edit sends it plus active',
      () async {
        final h = Harness()..role = 'isp_admin';
        await h.login();
        final created = await h.api.saveExpenseCategory(
          const ExpenseCategoryDraft(name: 'Transport'),
        );
        expect(created.isSuccess, isTrue);
        expect(created.category?.name, 'Transport');
        var params = h.rpcParams['tenant_expense_category_save']!;
        expect(params['p_id'], isNull);
        expect(params['p_name'], 'Transport');
        expect(params['p_active'], isTrue);

        await h.api.saveExpenseCategory(
          const ExpenseCategoryDraft(id: 'cat-1', name: 'Rent', active: false),
        );
        params = h.rpcParams['tenant_expense_category_save']!;
        expect(params['p_id'], 'cat-1');
        expect(params['p_active'], isFalse);
        await h.client.dispose();
      },
    );

    test(
      'an employee without expenses.view issues ZERO expense calls',
      () async {
        final h = Harness()
          ..role = 'isp_employee'
          ..permissions = const ['customers.view'];
        await h.login();
        await expectLater(
          h.api.loadIspExpenses(const IspExpenseQuery()),
          throwsA(isA<PortalFailure>()),
        );
        await expectLater(
          h.api.loadIspExpenseCategories(),
          throwsA(isA<PortalFailure>()),
        );
        await expectLater(
          h.api.loadIspExpenseReport(IspReportRange.today()),
          throwsA(isA<PortalFailure>()),
        );
        expect(h.rpcCount('tenant_expense_list'), 0);
        expect(h.rpcCount('tenant_expense_categories'), 0);
        expect(h.rpcCount('tenant_expense_report'), 0);
        await h.client.dispose();
      },
    );

    test(
      'writes demand the exact create/edit grant, read demands view',
      () async {
        final viewOnly = Harness()
          ..role = 'isp_employee'
          ..permissions = const ['expenses.view'];
        await viewOnly.login();
        final denied = await viewOnly.api.saveExpense(
          ExpenseDraft(
            amount: 10,
            method: 'cash',
            spentAt: DateTime.now(),
            description: 'x',
          ),
        );
        expect(denied.state, ExpenseMutationState.unauthorized);
        final voidDenied = await viewOnly.api.voidExpense(
          '00000000-0000-4000-8000-000000000001',
        );
        expect(voidDenied.state, ExpenseMutationState.unauthorized);
        expect(viewOnly.rpcCount('tenant_expense_save'), 0);
        expect(viewOnly.rpcCount('tenant_expense_void'), 0);
        await viewOnly.client.dispose();

        final createOnly = Harness()
          ..role = 'isp_employee'
          ..permissions = const ['expenses.create'];
        await createOnly.login();
        final created = await createOnly.api.saveExpense(
          ExpenseDraft(
            amount: 10,
            method: 'cash',
            spentAt: DateTime.now(),
            description: 'x',
          ),
        );
        expect(created.isSuccess, isTrue);
        await expectLater(
          createOnly.api.loadIspExpenses(const IspExpenseQuery()),
          throwsA(isA<PortalFailure>()),
        );
        expect(createOnly.rpcCount('tenant_expense_list'), 0);
        await createOnly.client.dispose();
      },
    );

    test('a customer never reaches an expense endpoint', () async {
      final h = Harness(); // default role: customer
      await h.login();
      await expectLater(
        h.api.loadIspExpenses(const IspExpenseQuery()),
        throwsA(isA<PortalFailure>()),
      );
      // Mutations never throw for a business/authorization refusal — they
      // come back typed, exactly like recordPayment and the customer
      // mutations — but they must issue ZERO backend calls.
      final denied = await h.api.saveExpense(
        ExpenseDraft(
          amount: 10,
          method: 'cash',
          spentAt: DateTime.now(),
          description: 'x',
        ),
      );
      expect(denied.state, ExpenseMutationState.unauthorized);
      expect(denied.isSuccess, isFalse);
      expect(h.rpcCount('tenant_expense_list'), 0);
      expect(h.rpcCount('tenant_expense_save'), 0);
      await h.client.dispose();
    });

    test(
      'a transport failure becomes a typed unauthorized result, reads throw',
      () async {
        final h = Harness()
          ..role = 'isp_admin'
          ..expenseRpcError = '42501';
        await h.login();
        final write = await h.api.saveExpense(
          ExpenseDraft(
            amount: 10,
            method: 'cash',
            spentAt: DateTime.now(),
            description: 'x',
          ),
        );
        expect(write.state, ExpenseMutationState.unauthorized);
        expect(write.message, contains('permission'));
        await expectLater(
          h.api.loadIspExpenses(const IspExpenseQuery()),
          throwsA(isA<PostgrestException>()),
        );
        await h.client.dispose();
      },
    );
  });

  // -------------------------------------------------------------------------
  // 17.4 — expense screens.
  // -------------------------------------------------------------------------
  group('17.4 expense screens', () {
    testWidgets('the list renders rows, scope caption and exact count', (
      tester,
    ) async {
      final session = FakeExpenseSession()..page = _page();
      final state = stateWith(session);
      await tester.pumpWidget(screenHost(state, const ExpensesScreen()));
      await settle(tester);

      expect(find.text('Office rent'), findsOneWidget);
      expect(find.text('Diesel'), findsOneWidget);
      expect(find.text('2 expenses'), findsOneWidget);
      expect(find.text('Shown expenses'), findsOneWidget);
      expect(find.text('Scope: shown results'), findsOneWidget);
      // ৳300 + ৳150 of the LOADED rows only.
      expect(find.text('৳ 450'), findsOneWidget);
      expect(session.loads['list'], 1);
      expect(tester.takeException(), isNull);
      await teardownState(tester, state);
    });

    testWidgets('a void row shows the void badge and muted amount', (
      tester,
    ) async {
      final session = FakeExpenseSession()
        ..page = IspExpensePage(
          expenses: const [_expense, _voidExpense],
          total: 2,
          offset: 0,
          hasMore: false,
        );
      final state = stateWith(session);
      await tester.pumpWidget(screenHost(state, const ExpensesScreen()));
      await settle(tester);
      // The chips also carry 'Void'/'Active' — the BADGES are the row's.
      expect(find.widgetWithText(StatusBadge, 'Void'), findsOneWidget);
      expect(find.widgetWithText(StatusBadge, 'Active'), findsOneWidget);
      expect(find.text('৳ 90'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await teardownState(tester, state);
    });

    testWidgets('status filter pushes down a fresh load with the new filter', (
      tester,
    ) async {
      final session = FakeExpenseSession()..page = _page();
      final state = stateWith(session);
      await tester.pumpWidget(screenHost(state, const ExpensesScreen()));
      await settle(tester);
      expect(session.queries['list']!.status, IspExpenseFilter.all);

      await tester.tap(find.widgetWithText(ChoiceChip, 'Void'));
      await settle(tester);
      expect(session.queries['list']!.status, IspExpenseFilter.voided);
      expect(session.loads['list'], 2);

      // Window chips travel as half-open local boundaries.
      await tester.tap(find.widgetWithText(ChoiceChip, 'Last 7 Days'));
      await settle(tester);
      final query = session.queries['list']!;
      expect(query.status, IspExpenseFilter.voided);
      expect(query.hasWindow, isTrue);
      expect(query.from!.isUtc, isFalse, reason: 'stored local');
      expect(query.to!.difference(query.from!), const Duration(days: 7));
      expect(session.loads['list'], 3);
      expect(tester.takeException(), isNull);
      await teardownState(tester, state);
    });

    testWidgets('the add action follows expenses.create', (tester) async {
      final adminSession = FakeExpenseSession()..page = _page();
      final adminState = stateWith(adminSession);
      await tester.pumpWidget(screenHost(adminState, const ExpensesScreen()));
      await settle(tester);
      expect(find.byIcon(Icons.add), findsOneWidget);
      expect(find.byIcon(Icons.category_outlined), findsOneWidget);
      await teardownState(tester, adminState);

      final staffSession = FakeExpenseSession(
        context: ispStaffContext(permissions: const ['expenses.view']),
      )..page = _page();
      final staffState = stateWith(staffSession);
      await tester.pumpWidget(screenHost(staffState, const ExpensesScreen()));
      await settle(tester);
      expect(find.byIcon(Icons.add), findsNothing);
      expect(find.byIcon(Icons.category_outlined), findsNothing);
      expect(find.byIcon(Icons.refresh), findsOneWidget);
      expect(tester.takeException(), isNull);
      await teardownState(tester, staffState);
    });

    testWidgets('empty and filtered-empty states are honest', (tester) async {
      final session = FakeExpenseSession()
        ..page = const IspExpensePage(
          expenses: [],
          total: 0,
          offset: 0,
          hasMore: false,
        );
      final state = stateWith(session);
      await tester.pumpWidget(screenHost(state, const ExpensesScreen()));
      await settle(tester);
      expect(
        find.text(
          'No expenses yet. They appear here as soon as one is recorded.',
        ),
        findsOneWidget,
      );
      expect(find.text('0 expenses'), findsOneWidget);

      session.page = const IspExpensePage(
        expenses: [],
        total: 0,
        offset: 0,
        hasMore: false,
      );
      await tester.tap(find.widgetWithText(ChoiceChip, 'Void'));
      await settle(tester);
      expect(find.text('No expenses match your search.'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await teardownState(tester, state);
    });

    testWidgets('a failed load shows the retry copy and recovers', (
      tester,
    ) async {
      final session = FakeExpenseSession()
        ..page = _page()
        ..listFails = true;
      final state = stateWith(session);
      await tester.pumpWidget(screenHost(state, const ExpensesScreen()));
      await settle(tester);
      expect(find.text('Expenses are unavailable right now.'), findsOneWidget);

      await tester.tap(find.widgetWithText(TextButton, 'Retry'));
      await settle(tester);
      expect(find.text('Office rent'), findsOneWidget);
      expect(session.loads['list'], 2);
      expect(tester.takeException(), isNull);
      await teardownState(tester, state);
    });

    testWidgets('the form refuses a blank amount before any write', (
      tester,
    ) async {
      final session = FakeExpenseSession();
      final state = stateWith(session);
      await tester.pumpWidget(screenHost(state, const ExpenseFormScreen()));
      await settle(tester);
      expect(find.text('Record expense'), findsOneWidget);

      await tester.ensureVisible(
        find.widgetWithText(PrimaryButton, 'Record expense'),
      );
      await tester.tap(find.widgetWithText(PrimaryButton, 'Record expense'));
      await settle(tester);
      expect(find.text('Enter a valid amount.'), findsOneWidget);
      expect(session.savedDrafts, isEmpty);
      expect(tester.takeException(), isNull);
      await teardownState(tester, state);
    });

    testWidgets('a valid form records exactly one draft and reports success', (
      tester,
    ) async {
      final session = FakeExpenseSession();
      final state = stateWith(session);
      await tester.pumpWidget(screenHost(state, const ExpenseFormScreen()));
      await settle(tester);

      await tester.enterText(find.byType(TextFormField).first, '123.45');
      await tester.enterText(find.byType(TextFormField).at(1), 'Office rent');
      await tester.ensureVisible(
        find.widgetWithText(PrimaryButton, 'Record expense'),
      );
      await tester.tap(find.widgetWithText(PrimaryButton, 'Record expense'));
      await settle(tester);

      expect(session.savedDrafts, hasLength(1));
      final draft = session.savedDrafts.single;
      expect(draft.amount, 123.45);
      expect(draft.description, 'Office rent');
      expect(draft.method, 'cash');
      expect(draft.isCreate, isTrue);
      expect(find.text('Expense recorded'), findsOneWidget);
      expect(find.text('Expense recorded.'), findsOneWidget);
      expect(find.text('Done'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await teardownState(tester, state);
    });

    testWidgets('a voided expense opens read-only with no save path', (
      tester,
    ) async {
      final session = FakeExpenseSession();
      final state = stateWith(session);
      await tester.pumpWidget(
        screenHost(state, ExpenseFormScreen(expense: _voidExpense)),
      );
      await settle(tester);
      expect(
        find.text(
          'This expense is void, so it is read-only: voided rows stay in '
          'the books but can never be edited again.',
        ),
        findsOneWidget,
      );
      expect(find.text('Record expense'), findsNothing);
      expect(find.text('Save changes'), findsNothing);
      expect(find.text('Void expense'), findsNothing);
      expect(tester.takeException(), isNull);
      await teardownState(tester, state);
    });

    testWidgets('voiding asks for confirmation and sends ONE void', (
      tester,
    ) async {
      final session = FakeExpenseSession();
      final state = stateWith(session);
      await tester.pumpWidget(
        screenHost(state, ExpenseFormScreen(expense: _expense)),
      );
      await settle(tester);
      expect(find.text('Edit expense'), findsOneWidget);

      // The destructive action sits below the fold on a 800x600 test
      // surface — scroll it into view before tapping.
      final voidButton = find.widgetWithText(TextButton, 'Void expense');
      await tester.ensureVisible(voidButton);
      await tester.pumpAndSettle();
      await tester.tap(voidButton);
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);

      // Cancelling writes nothing.
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.widgetWithText(TextButton, 'Cancel'),
        ),
      );
      await tester.pumpAndSettle();
      expect(session.voidedIds, isEmpty);

      await tester.ensureVisible(voidButton);
      await tester.pumpAndSettle();
      await tester.tap(voidButton);
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.widgetWithText(TextButton, 'Void expense'),
        ),
      );
      await tester.pumpAndSettle();
      expect(session.voidedIds, ['exp-1']);
      expect(find.text('Expense voided'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await teardownState(tester, state);
    });

    testWidgets('the category manager lists active and archived rows', (
      tester,
    ) async {
      final session = FakeExpenseSession()..categories = _categories;
      final state = stateWith(session);
      await tester.pumpWidget(
        screenHost(state, const ExpenseCategoriesScreen()),
      );
      await settle(tester);
      expect(find.text('Rent'), findsOneWidget);
      expect(find.text('Utilities'), findsOneWidget);
      expect(find.text('Retired'), findsOneWidget);
      expect(find.text('Archived'), findsOneWidget);
      expect(find.byIcon(Icons.add), findsOneWidget);
      expect(tester.takeException(), isNull);
      await teardownState(tester, state);
    });

    testWidgets('a failed category save surfaces the safe copy inline', (
      tester,
    ) async {
      final session = FakeExpenseSession()
        ..categoryResult = const ExpenseMutationResult(
          state: ExpenseMutationState.duplicateName,
          message: 'A category with this name already exists.',
        );
      final state = stateWith(session);
      await tester.pumpWidget(
        screenHost(state, const ExpenseCategoryFormScreen()),
      );
      await settle(tester);
      await tester.enterText(find.byType(TextFormField).first, 'Rent');
      await tester.tap(find.widgetWithText(PrimaryButton, 'Add category'));
      await settle(tester);
      expect(session.categoryDrafts, hasLength(1));
      expect(
        find.text('A category with this name already exists.'),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.check_circle_outline), findsNothing);
      expect(tester.takeException(), isNull);
      await teardownState(tester, state);
    });
  });

  // -------------------------------------------------------------------------
  // 17.5 — Profit & Loss report.
  // -------------------------------------------------------------------------
  group('17.5 P&L report', () {
    testWidgets('the screen shows expense KPIs, income and the net position', (
      tester,
    ) async {
      final session = FakeExpenseSession()
        ..report = _expenseReport
        ..collection = _collection;
      final state = stateWith(session);
      await tester.pumpWidget(screenHost(state, const PnlReportScreen()));
      await settle(tester);

      expect(find.text('Profit & Loss'), findsOneWidget);
      expect(find.text('Total Expenses'), findsOneWidget);
      expect(find.text('৳ 450'), findsWidgets);
      expect(find.text('Expenses'), findsWidgets);
      expect(find.text('Average Expense'), findsOneWidget);
      // '৳ 150' is also the value of several chart bars (real data).
      expect(find.text('৳ 150'), findsWidgets);

      expect(find.text('Income & Net Position'), findsOneWidget);
      expect(find.text('Income (collected)'), findsOneWidget);
      expect(find.text('৳ 1500'), findsWidgets);
      expect(find.text('Net position'), findsOneWidget);
      // 1500 collected − 450 spent = 1050.
      expect(find.text('৳ 1050'), findsOneWidget);

      expect(find.text('Expenses by Category'), findsOneWidget);
      expect(find.text('Expenses by Method'), findsOneWidget);
      expect(find.text('Daily Trend'), findsOneWidget);
      expect(find.text('Expenses In Range'), findsOneWidget);
      expect(find.text('Office rent'), findsOneWidget);
      expect(
        find.text('Showing the 2 most recent of 3 expenses in this period.'),
        findsOneWidget,
      );
      expect(session.loads['report'], 1);
      expect(session.loads['collection'], 1);
      expect(tester.takeException(), isNull);
      await teardownState(tester, state);
    });

    testWidgets('an empty period states it instead of inventing charts', (
      tester,
    ) async {
      final session = FakeExpenseSession()
        ..report = _emptyExpenseReport
        ..collection = _collection;
      final state = stateWith(session);
      await tester.pumpWidget(screenHost(state, const PnlReportScreen()));
      await settle(tester);
      expect(
        find.text('No expenses were recorded in this period.'),
        findsOneWidget,
      );
      expect(find.text('Expenses by Category'), findsNothing);
      expect(find.text('Expenses In Range'), findsNothing);
      // The income half still renders — nothing was spent, not "no data".
      expect(find.text('Net position'), findsOneWidget);
      expect(find.text('৳ 1500'), findsWidgets);
      expect(tester.takeException(), isNull);
      await teardownState(tester, state);
    });

    testWidgets('a negative net position is stated, not hidden', (
      tester,
    ) async {
      final session = FakeExpenseSession()
        ..report = _expenseReport
        ..collection = _emptyCollection;
      final state = stateWith(session);
      await tester.pumpWidget(screenHost(state, const PnlReportScreen()));
      await settle(tester);
      // 0 collected − 450 spent = −450.
      expect(find.text('৳ -450'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await teardownState(tester, state);
    });

    testWidgets('the P&L card never appears without expenses.view', (
      tester,
    ) async {
      final withGrant = stateFor(
        ispStaffContext(permissions: const ['reports.view', 'expenses.view']),
      );
      await tester.pumpWidget(screenHost(withGrant, const ReportsHomeScreen()));
      await settle(tester);
      expect(find.text('Profit & Loss'), findsOneWidget);
      await teardownState(tester, withGrant);

      final withoutGrant = stateFor(
        ispStaffContext(permissions: const ['reports.view']),
      );
      await tester.pumpWidget(
        screenHost(withoutGrant, const ReportsHomeScreen()),
      );
      await settle(tester);
      expect(find.text('Profit & Loss'), findsNothing);
      // Other reports still render for that staff member.
      expect(find.text('Collection Report'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await teardownState(tester, withoutGrant);
    });

    testWidgets('opening the P&L card loads exactly one expense report', (
      tester,
    ) async {
      final session = FakeExpenseSession()
        ..report = _expenseReport
        ..collection = _collection;
      final state = stateWith(session);
      await tester.pumpWidget(screenHost(state, const ReportsHomeScreen()));
      await settle(tester);
      expect(session.loads['report'] ?? 0, 0, reason: 'cards load lazily');

      // The P&L card is the last entry — scroll it onto the surface.
      final card = find.text('Profit & Loss');
      await tester.ensureVisible(card);
      await tester.pumpAndSettle();
      await tester.tap(card);
      await tester.pumpAndSettle();
      expect(find.text('Total Expenses'), findsOneWidget);
      expect(session.loads['report'], 1);
      expect(tester.takeException(), isNull);
      await teardownState(tester, state);
    });
  });
}
