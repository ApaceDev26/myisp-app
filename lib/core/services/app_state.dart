import 'dart:async';

import '../models/tenant.dart';
import 'tenant_session.dart';

import 'package:flutter/material.dart';

import '../models/isp_billing.dart';
import '../models/isp_customer_mutations.dart';
import '../models/isp_customers.dart';
import '../models/isp_dashboard.dart';
import '../models/isp_due.dart';
import '../models/isp_expenses.dart';
import '../models/isp_finance.dart';
import '../models/isp_payments.dart';
import '../models/isp_record_payment.dart';
import '../models/isp_reports.dart';
import '../models/isp_staff.dart';
import '../models/models.dart';
import '../models/user_context.dart';
import 'auth/auth_link.dart';
import 'customer_repository.dart';
import 'portal_service.dart';
import 'push/push_coordinator.dart';
import 'push/push_messaging.dart';
import 'snapshot_repository.dart';
import 'supabase_portal_service.dart';
import '../models/portal_models.dart';

class AppState extends ChangeNotifier {
  AppState(
    this.repository, {
    this.demoMode = false,
    PortalService? service,
    PushCoordinator? push,
    this.pendingAuthLink,
  }) : service = service ?? UnconnectedPortalService(),
       push =
           push ?? PushCoordinator(messaging: const UnavailablePushMessaging()),
       tickets = List.of(repository.tickets) {
    if (this.service is TenantSession) {
      _sessionSubscription = (this.service as TenantSession).sessionChanges
          .listen((signed) {
            if (!signed && !_disposed) {
              // Session invalidation (expiry/revocation): remove the device
              // token while any valid credentials remain, then drop caches.
              unawaited(_endPushSession());
              _clearCustomer();
            }
          });
    }
  }
  StreamSubscription<bool>? _sessionSubscription;
  bool starting = false;
  String? startupError;
  TenantSession? get tenantSession =>
      service is TenantSession ? service as TenantSession : null;
  TenantBranding get branding => TenantBranding(
    tenantSession?.tenant?.branding ?? tenantSession?.platformBranding ?? {},
  );

  /// Normalized runtime context (null in demo mode or before resolution).
  UserContext? get userContext => tenantSession?.userContext;

  /// Single normalized feature check for every screen.
  bool feature(String key) {
    if (demoMode || tenantSession == null) return true;
    final context = tenantSession!.userContext;
    if (context != null) return context.hasFeature(key);
    return tenantSession!.features[key] == true;
  }

  Future<void> initialize() async {
    if (tenantSession == null) return;
    starting = true;
    startupError = null;
    notifyListeners();
    try {
      signedIn = await tenantSession!.restore();
      if (signedIn) _startPush();
    } catch (e) {
      signedIn = false;
      startupError = e is PortalFailure
          ? e.message
          : 'Unable to connect. Check your internet connection and retry.';
    } finally {
      starting = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> selectTenant(String code) async {
    await _endPushSession();
    _clearCustomer();
    await tenantSession!.discover(code);
    notifyListeners();
  }

  Future<void> changeIsp() async {
    await _endPushSession();
    _clearCustomer();
    await tenantSession!.changeTenant();
    notifyListeners();
  }

  Future<void> _endPushSession() async {
    if (demoMode || !_pushStarted) return;
    _pushStarted = false;
    try {
      await push.endSession();
    } catch (_) {}
  }

  void _clearCustomer() {
    _generation++;
    signedIn = false;
    dashboardFuture = null;
    dashboard = null;
    ispDashboard = null;
    _ispDashboardFuture = null;
    _customersQuery = null;
    _customersFuture = null;
    _invoicesQuery = null;
    _invoicesFuture = null;
    _paymentsQuery = null;
    _paymentsFuture = null;
    _duesQuery = null;
    _duesFuture = null;
    _staffQuery = null;
    _staffFuture = null;
    _expensesQuery = null;
    _expensesFuture = null;
    _expenseCategoriesFuture = null;
    _expenseCategoriesArchived = null;
    _financeContextFuture = null;
    _financeAccountsFuture = null;
    _financeAccountsArchived = null;
    _incomesQuery = null;
    _incomesFuture = null;
    _incomeCategoriesFuture = null;
    _incomeCategoriesArchived = null;
    _ledgerQuery = null;
    _ledgerFuture = null;
    _pnlRange = null;
    _pnlFuture = null;
    _reportKeys.clear();
    _reportFutures.clear();
    _financeReportFutures.clear();
    _platformReportFuture = null;
    reportRange = IspReportRange.thisMonth();
    requestedPackage = null;
    tickets.clear();
    if (repository is SnapshotRepository) {
      (repository as SnapshotRepository).data = null;
    }
    if (!_disposed) notifyListeners();
  }

  final bool demoMode;
  final PortalService service;

  /// Push lifecycle for the active session. Always present; a build without
  /// Firebase configuration gets the fail-closed adapter.
  final PushCoordinator push;

  /// Auth callback delivered before the widget tree existed (cold start).
  AuthLink? pendingAuthLink;
  bool _pushStarted = false;
  String language = 'en';
  int _generation = 0;
  bool _disposed = false;
  @override
  void dispose() {
    _sessionSubscription?.cancel();
    _disposed = true;
    _generation++;
    push.dispose();
    super.dispose();
  }

  DashboardData? dashboard;
  Future<DashboardData>? dashboardFuture;
  void invalidateDashboard() {
    _generation++;
    dashboardFuture = null;
    notifyListeners();
  }

  /// Last successfully loaded ISP workspace dashboard (admin/staff only).
  IspDashboardSnapshot? ispDashboard;
  Future<IspDashboardSnapshot>? _ispDashboardFuture;

  /// Single cached dashboard load: concurrent callers share one future so a
  /// rebuild never triggers a duplicate refresh. Errors are cached until
  /// [invalidateIspDashboard] so the screen can render a stable retry state.
  Future<IspDashboardSnapshot> loadIspDashboard({bool refresh = false}) {
    if (refresh) _ispDashboardFuture = null;
    final generation = _generation;
    return _ispDashboardFuture ??= service.loadIspDashboard().then((value) {
      if (!_disposed && generation == _generation) {
        ispDashboard = value;
        notifyListeners();
      }
      return value;
    });
  }

  void invalidateIspDashboard() {
    _ispDashboardFuture = null;
    notifyListeners();
  }

  /// Cache of the most recent customers-page load. Kept here so a shell
  /// rebuild (IndexedStack builds every module) never fires a duplicate
  /// request; pagination beyond the first page stays screen-local.
  IspCustomerQuery? _customersQuery;
  Future<IspCustomerPage>? _customersFuture;

  Future<IspCustomerPage> loadIspCustomers(
    IspCustomerQuery query, {
    bool refresh = false,
  }) {
    if (refresh || _customersQuery != query) {
      _customersQuery = query;
      _customersFuture = null;
    }
    return _customersFuture ??= service.loadIspCustomers(query);
  }

  /// Cache of the most recent invoice-page load (same contract as the
  /// customers cache): a shell rebuild — IndexedStack builds every module —
  /// never fires a duplicate request; pagination beyond the first page
  /// stays screen-local. Cleared on logout and session change.
  IspInvoiceQuery? _invoicesQuery;
  Future<IspInvoicePage>? _invoicesFuture;

  Future<IspInvoicePage> loadIspInvoices(
    IspInvoiceQuery query, {
    bool refresh = false,
  }) {
    if (refresh || _invoicesQuery != query) {
      _invoicesQuery = query;
      _invoicesFuture = null;
    }
    return _invoicesFuture ??= service.loadIspInvoices(query);
  }

  /// Cache of the most recent payment-page load (same contract as the
  /// customers/invoices caches): a shell rebuild — IndexedStack builds
  /// every module — never fires a duplicate request; pagination beyond the
  /// first page stays screen-local. Cleared on logout and session change.
  IspPaymentQuery? _paymentsQuery;
  Future<IspPaymentPage>? _paymentsFuture;

  Future<IspPaymentPage> loadIspPayments(
    IspPaymentQuery query, {
    bool refresh = false,
  }) {
    if (refresh || _paymentsQuery != query) {
      _paymentsQuery = query;
      _paymentsFuture = null;
    }
    return _paymentsFuture ??= service.loadIspPayments(query);
  }

  /// Cache of the most recent due-page load (same contract as the other
  /// module caches): a shell rebuild — IndexedStack builds every module —
  /// never fires a duplicate request; pagination beyond the first page
  /// stays screen-local. Cleared on logout and session change.
  IspDueQuery? _duesQuery;
  Future<IspDuePage>? _duesFuture;

  Future<IspDuePage> loadIspDues(IspDueQuery query, {bool refresh = false}) {
    if (refresh || _duesQuery != query) {
      _duesQuery = query;
      _duesFuture = null;
    }
    return _duesFuture ??= service.loadIspDues(query);
  }

  /// Cache of the most recent staff-page load (same contract as the other
  /// module caches): a shell rebuild — IndexedStack builds every module —
  /// never fires a duplicate request; search/filter/pagination beyond the
  /// first page stays screen-local. Cleared on logout and session change.
  IspStaffQuery? _staffQuery;
  Future<IspStaffPage>? _staffFuture;

  Future<IspStaffPage> loadIspStaff(
    IspStaffQuery query, {
    bool refresh = false,
  }) {
    if (refresh || _staffQuery != query) {
      _staffQuery = query;
      _staffFuture = null;
    }
    return _staffFuture ??= service.loadIspStaff(query);
  }

  /// Bumped whenever canonical staff backend state changed (a member added,
  /// permissions edited, access enabled/disabled). The staff list and
  /// detail watch it in `didChangeDependencies` and re-read, so no staff
  /// screen keeps showing stale rows or grants after a mutation.
  int staffRevision = 0;

  /// Drops every cached staff read and notifies listeners.
  void invalidateStaffState() {
    _staffQuery = null;
    _staffFuture = null;
    staffRevision++;
    notifyListeners();
  }

  /// The single entry point for the add/invite staff mutation: runs the
  /// service contract and, whenever a membership was created, drops the
  /// staff caches in one step.
  Future<StaffMutationResult> addTenantStaff(StaffInviteDraft draft) async {
    final result = await service.addTenantStaff(draft);
    if (result.affectsStaffState) invalidateStaffState();
    return result;
  }

  /// The single entry point for the permission-edit mutation.
  Future<StaffMutationResult> updateStaffPermissions(
    String staffId,
    Set<String> permissions,
  ) async {
    final result = await service.updateStaffPermissions(staffId, permissions);
    if (result.affectsStaffState) invalidateStaffState();
    return result;
  }

  /// The single entry point for the enable/disable mutation (disable is
  /// backend-enforced — it also closes privileged admission on the next
  /// backend call for the affected account).
  Future<StaffMutationResult> setStaffStatus(
    String staffId, {
    required bool enabled,
  }) async {
    final result = await service.setStaffStatus(staffId, enabled: enabled);
    if (result.affectsStaffState) invalidateStaffState();
    return result;
  }

  // ---------------------------------------------------------------------
  // Phase 17: Income & Expense bookkeeping.
  //
  // The expense list keeps the SAME contract as the other module caches
  // (one cached load keyed by the query — a shell rebuild never refires),
  // the categories are one cached read until a category mutation drops
  // them, and the P&L expense report rides the shared range-keyed report
  // cache under [IspReportKind.pnl].
  // ---------------------------------------------------------------------

  /// Cache of the most recent expense-page load (same contract as the
  /// customers/invoices/payments caches). Cleared on logout, session
  /// change and every expense mutation.
  IspExpenseQuery? _expensesQuery;
  Future<IspExpensePage>? _expensesFuture;

  Future<IspExpensePage> loadIspExpenses(
    IspExpenseQuery query, {
    bool refresh = false,
  }) {
    if (refresh || _expensesQuery != query) {
      _expensesQuery = query;
      _expensesFuture = null;
    }
    return _expensesFuture ??= service.loadIspExpenses(query);
  }

  /// The category picker source: ONE cached read shared by the list
  /// filter, the expense form and the category manager — a screen change
  /// never refires it, and a category mutation drops it everywhere. The
  /// cache is keyed by the archived flag, so a screen that needs archived
  /// rows can never be served the narrow (active-only) list.
  bool? _expenseCategoriesArchived;
  Future<List<IspExpenseCategory>>? _expenseCategoriesFuture;

  Future<List<IspExpenseCategory>> loadIspExpenseCategories({
    bool includeArchived = false,
    bool refresh = false,
  }) {
    if (refresh || _expenseCategoriesArchived != includeArchived) {
      _expenseCategoriesArchived = includeArchived;
      _expenseCategoriesFuture = null;
    }
    return _expenseCategoriesFuture ??= service.loadIspExpenseCategories(
      includeArchived: includeArchived,
    );
  }

  /// Expense side of the P&L: range-keyed like every other report, so a
  /// changed chip refires exactly once and a failure stays cached until
  /// an explicit retry.
  Future<IspExpenseReport> loadIspExpenseReport(
    IspReportRange range, {
    bool refresh = false,
  }) => _loadReport(
    IspReportKind.pnl,
    range,
    () => service.loadIspExpenseReport(range),
    refresh: refresh,
  );

  /// Bumped whenever canonical expense state changed (a recorded, edited
  /// or voided expense, a category change). Expense screens watch it in
  /// `didChangeDependencies` and reload — no bookkeeping screen keeps
  /// showing rows or totals that the backend already moved on from.
  int expenseRevision = 0;

  /// Drops every cached expense read plus the P&L report (totals AND the
  /// category labels it renders) and notifies listeners.
  void invalidateExpenseState() {
    _expensesQuery = null;
    _expensesFuture = null;
    _expenseCategoriesFuture = null;
    _expenseCategoriesArchived = null;
    _reportKeys.remove(IspReportKind.pnl);
    _reportFutures.remove(IspReportKind.pnl);
    reportsRevision++;
    expenseRevision++;
    notifyListeners();
  }

  /// The single entry point for the expense create/edit mutation: runs the
  /// service contract and, only when something was actually written,
  /// drops the expense caches in one step.
  Future<ExpenseMutationResult> saveExpense(ExpenseDraft draft) async {
    final result = await service.saveExpense(draft);
    if (result.isSuccess) {
      // A posted expense moves account balances, the journal AND the P&L.
      invalidateFinanceState(notify: false);
      invalidateExpenseState();
    }
    return result;
  }

  /// The single entry point for the void mutation (never a delete). A
  /// repeated void is a success too — it changed nothing new, but the
  /// canonical state is still worth re-reading.
  Future<ExpenseMutationResult> voidExpense(String expenseId) async {
    final result = await service.voidExpense(expenseId);
    if (result.isSuccess) {
      invalidateFinanceState(notify: false);
      invalidateExpenseState();
    }
    return result;
  }

  /// The single entry point for the category create/edit/archive mutation.
  /// A rename rewrites the P&L's category labels, so the report cache
  /// drops with the picker.
  Future<ExpenseMutationResult> saveExpenseCategory(
    ExpenseCategoryDraft draft,
  ) async {
    final result = await service.saveExpenseCategory(draft);
    if (result.isSuccess) {
      invalidateFinanceState(notify: false);
      invalidateExpenseState();
    }
    return result;
  }

  // ---------------------------------------------------------------------
  // Phase 17: the Finance workspace (context, accounts, income books,
  // approval, true P&L, journal).
  //
  // SAME contract as the expense stack: ONE cached load per module keyed
  // by its query/flag (a shell rebuild never refires), a single
  // [financeRevision] the finance screens watch in `didChangeDependencies`,
  // and mutations that drop caches ONLY when something was actually
  // written. The true P&L keeps its own range-keyed cache beside the
  // reports module's expense-side `IspReportKind.pnl` — two different RPCs
  // must never share one slot.
  // ---------------------------------------------------------------------

  /// The workspace context (`tenant_finance_context`): ONE cached read
  /// until a finance mutation or the approval-policy toggle drops it.
  Future<IspFinanceContext>? _financeContextFuture;

  Future<IspFinanceContext> loadIspFinanceContext({bool refresh = false}) {
    if (refresh) _financeContextFuture = null;
    return _financeContextFuture ??= service.loadIspFinanceContext();
  }

  /// The account picker source, keyed by the archived flag so a screen
  /// that needs archived rows can never be served the active-only list.
  bool? _financeAccountsArchived;
  Future<List<IspFinanceAccount>>? _financeAccountsFuture;

  Future<List<IspFinanceAccount>> loadIspFinanceAccounts({
    bool includeArchived = false,
    bool refresh = false,
  }) {
    if (refresh || _financeAccountsArchived != includeArchived) {
      _financeAccountsArchived = includeArchived;
      _financeAccountsFuture = null;
    }
    return _financeAccountsFuture ??= service.loadIspFinanceAccounts(
      includeArchived: includeArchived,
    );
  }

  /// Cache of the most recent income-page load (same contract as the
  /// expense page cache). Cleared on logout and every income mutation.
  IspIncomeQuery? _incomesQuery;
  Future<IspIncomePage>? _incomesFuture;

  Future<IspIncomePage> loadIspIncomes(
    IspIncomeQuery query, {
    bool refresh = false,
  }) {
    if (refresh || _incomesQuery != query) {
      _incomesQuery = query;
      _incomesFuture = null;
    }
    return _incomesFuture ??= service.loadIspIncomes(query);
  }

  /// The income category picker source (archived-keyed like the expense
  /// categories).
  bool? _incomeCategoriesArchived;
  Future<List<IspIncomeCategory>>? _incomeCategoriesFuture;

  Future<List<IspIncomeCategory>> loadIspIncomeCategories({
    bool includeArchived = false,
    bool refresh = false,
  }) {
    if (refresh || _incomeCategoriesArchived != includeArchived) {
      _incomeCategoriesArchived = includeArchived;
      _incomeCategoriesFuture = null;
    }
    return _incomeCategoriesFuture ??= service.loadIspIncomeCategories(
      includeArchived: includeArchived,
    );
  }

  /// Cache of the most recent journal page (query-keyed like the others).
  IspLedgerQuery? _ledgerQuery;
  Future<IspLedgerPage>? _ledgerFuture;

  Future<IspLedgerPage> loadIspLedger(
    IspLedgerQuery query, {
    bool refresh = false,
  }) {
    if (refresh || _ledgerQuery != query) {
      _ledgerQuery = query;
      _ledgerFuture = null;
    }
    return _ledgerFuture ??= service.loadIspLedger(query);
  }

  /// The TRUE tenant P&L: range-keyed like every other report, so a
  /// changed chip refires exactly once and a failure stays cached until an
  /// explicit retry.
  IspReportRange? _pnlRange;
  Future<IspPnlReport>? _pnlFuture;

  Future<IspPnlReport> loadIspPnlReport(
    IspReportRange range, {
    bool refresh = false,
  }) {
    if (refresh || _pnlRange != range) {
      _pnlRange = range;
      _pnlFuture = null;
    }
    return _pnlFuture ??= service.loadIspPnlReport(range);
  }

  /// Bumped whenever canonical finance state changed (income recorded,
  /// edited or voided, an account or setting saved, an expense decided).
  /// Finance screens watch it in `didChangeDependencies` and reload — no
  /// finance surface keeps showing rows or totals the backend already
  /// moved on from.
  int financeRevision = 0;

  /// Drops every cached finance read and notifies listeners (or stays
  /// silent when composed under an [invalidateExpenseState] call that
  /// already notifies — no double rebuild).
  void invalidateFinanceState({bool notify = true}) {
    _financeContextFuture = null;
    _financeAccountsFuture = null;
    _financeAccountsArchived = null;
    _incomesQuery = null;
    _incomesFuture = null;
    _incomeCategoriesFuture = null;
    _incomeCategoriesArchived = null;
    _ledgerQuery = null;
    _ledgerFuture = null;
    _pnlRange = null;
    _pnlFuture = null;
    financeRevision++;
    if (notify && !_disposed) notifyListeners();
  }

  /// The single entry point for the income create/edit mutation.
  Future<IncomeMutationResult> saveIncome(IncomeDraft draft) async {
    final result = await service.saveIncome(draft);
    if (result.isSuccess) invalidateFinanceState();
    return result;
  }

  /// The single entry point for the income void (never a delete). A
  /// repeated void is a success too — the canonical state is still worth
  /// re-reading.
  Future<IncomeMutationResult> voidIncome(String incomeId) async {
    final result = await service.voidIncome(incomeId);
    if (result.isSuccess) invalidateFinanceState();
    return result;
  }

  /// The single entry point for the income category mutation. A rename
  /// rewrites the P&L's income-category labels, so the report cache drops
  /// with the picker.
  Future<IncomeMutationResult> saveIncomeCategory(
    IncomeCategoryDraft draft,
  ) async {
    final result = await service.saveIncomeCategory(draft);
    if (result.isSuccess) invalidateFinanceState();
    return result;
  }

  /// The single entry point for the account create/edit mutation (owner/
  /// admin only — the service refuses the call itself for anyone else).
  Future<AccountMutationResult> saveFinanceAccount(
    FinanceAccountDraft draft,
  ) async {
    final result = await service.saveFinanceAccount(draft);
    if (result.isSuccess) invalidateFinanceState();
    return result;
  }

  /// The single entry point for the tenant approval-policy toggle.
  Future<AccountMutationResult> setExpenseApprovalRequired({
    required bool required,
  }) async {
    final result = await service.setExpenseApprovalRequired(required: required);
    if (result.isSuccess) invalidateFinanceState();
    return result;
  }

  /// The single entry point for the approval decision. A decided expense
  /// posts (or refuses to post) money, so BOTH the expense caches and the
  /// finance caches drop — one notification, from the expense invalidate.
  Future<ApprovalMutationResult> decideExpense(
    String expenseId, {
    required ExpenseDecision decision,
    String? note,
  }) async {
    final result = await service.decideExpense(
      expenseId,
      decision: decision,
      note: note,
    );
    if (result.isSuccess) {
      invalidateFinanceState(notify: false);
      invalidateExpenseState();
    }
    return result;
  }

  // ---------------------------------------------------------------------
  // Phase 16: reports & analytics.
  //
  // ONE shared range drives the Reports home and every range-scoped
  // report screen (one selector, one truth), and each report kind keeps
  // exactly ONE cached load keyed by (kind, range/filter): a shell
  // rebuild never fires a duplicate request, a changed range refires
  // once, and a failure stays cached until an explicit retry — the same
  // contract as the module caches above.
  // ---------------------------------------------------------------------

  /// The range currently selected in the Reports module (default: this
  /// local calendar month). Changing it drops every range-scoped cache.
  IspReportRange reportRange = IspReportRange.thisMonth();

  /// Selects a new global report range: caches keyed by the old range
  /// drop and listeners rebuild onto exactly one load for the new one.
  void setReportRange(IspReportRange range) {
    if (range == reportRange) return;
    reportRange = range;
    _reportKeys.clear();
    _reportFutures.clear();
    _financeReportFutures.clear();
    reportsRevision++;
    notifyListeners();
  }

  final Map<IspReportKind, Object?> _reportKeys = {};
  final Map<IspReportKind, Future<Object?>> _reportFutures = {};
  final Map<Object, Future<Object>> _financeReportFutures = {};

  Future<IspReportsOverview> loadIspReportsOverview(IspReportRange range) =>
      (_financeReportFutures[(
            'overview',
            range,
            IspReportRange.localToday(),
          )] ??= service.loadIspReportsOverview(
            range,
          ))
          as Future<IspReportsOverview>;

  Future<IspCollectionPage> loadIspCollectionPage(
    IspCollectionPageQuery query,
  ) =>
      (_financeReportFutures[('collectionPage', query.cacheKey)] ??= service
              .loadIspCollectionPage(query))
          as Future<IspCollectionPage>;

  Future<T> _loadReport<T>(
    IspReportKind kind,
    Object key,
    Future<T> Function() load, {
    bool refresh = false,
  }) {
    if (refresh || _reportKeys[kind] != key) {
      _reportKeys[kind] = key;
      _reportFutures.remove(kind);
    }
    return (_reportFutures[kind] ??= load()) as Future<T>;
  }

  Future<IspCollectionReport> loadIspCollectionReport(
    IspReportRange range, {
    bool refresh = false,
  }) => _loadReport(
    IspReportKind.collection,
    range,
    () => service.loadIspCollectionReport(range),
    refresh: refresh,
  );

  /// The due report is a point-in-time snapshot: its cache key is the age
  /// filter, never the global range (as_of is always the local today).
  Future<IspDueReport> loadIspDueReport({
    String filter = 'all',
    bool refresh = false,
  }) => _loadReport(
    IspReportKind.due,
    filter,
    () => service.loadIspDueReport(filter: filter),
    refresh: refresh,
  );

  Future<IspCustomerReport> loadIspCustomerReport(
    IspReportRange range, {
    bool refresh = false,
  }) => _loadReport(
    IspReportKind.customer,
    range,
    () => service.loadIspCustomerReport(range),
    refresh: refresh,
  );

  Future<IspBillingReport> loadIspBillingReport(
    IspReportRange range, {
    bool refresh = false,
  }) => _loadReport(
    IspReportKind.billing,
    range,
    () => service.loadIspBillingReport(range),
    refresh: refresh,
  );

  Future<IspPaymentReport> loadIspPaymentReport(
    IspReportRange range, {
    bool refresh = false,
  }) => _loadReport(
    IspReportKind.payment,
    range,
    () => service.loadIspPaymentReport(range),
    refresh: refresh,
  );

  /// Snapshot report (no range): cached under a fixed key until
  /// [invalidateReportsState] or a financial/customer mutation.
  Future<IspPackageReport> loadIspPackageReport({bool refresh = false}) =>
      _loadReport(
        IspReportKind.package,
        'snapshot',
        service.loadIspPackageReport,
        refresh: refresh,
      );

  Future<IspActivityReport> loadIspActivityReport(
    IspReportRange range, {
    bool refresh = false,
  }) => _loadReport(
    IspReportKind.activity,
    range,
    () => service.loadIspActivityReport(range),
    refresh: refresh,
  );

  /// Bumped whenever canonical report data may have changed (an explicit
  /// refresh, a recorded payment, a customer mutation). Screens that cache
  /// report reads can watch it in `didChangeDependencies` and reload — no
  /// report keeps showing stale KPIs after money or customers moved.
  int reportsRevision = 0;

  /// Drops ONE report's cached load (its error included) and notifies, so
  /// the screen's retry action refetches instead of replaying the failure.
  void invalidateReport(IspReportKind kind) {
    _financeReportFutures.clear();
    _reportKeys.remove(kind);
    _reportFutures.remove(kind);
    reportsRevision++;
    notifyListeners();
  }

  /// Drops every cached report load (keeping the selected range) and
  /// notifies listeners — the Reports home refresh action.
  void invalidateReportsState() {
    _reportKeys.clear();
    _reportFutures.clear();
    _financeReportFutures.clear();
    reportsRevision++;
    notifyListeners();
  }

  // Platform (Super Admin) overview: ONE cached load, because it is not
  // range-scoped and never tenant-scoped — same shell-rebuild contract as
  // the tenant reports above.
  Future<PlatformReportOverview>? _platformReportFuture;
  String? _platformReportIdentity;

  Future<PlatformReportOverview> loadPlatformReportOverview({
    bool refresh = false,
  }) {
    final context = userContext;
    final identity = context == null
        ? null
        : '${context.userId}|${context.role.value}|${(context.permissions.toList()..sort()).join(',')}';
    if (refresh || identity != _platformReportIdentity) {
      _platformReportFuture = null;
      _platformReportIdentity = identity;
    }
    return _platformReportFuture ??= service.loadPlatformReportOverview();
  }

  /// Drops the cached platform overview (its error included) so the
  /// screen's retry action refetches instead of replaying the failure.
  void invalidatePlatformReport() {
    _platformReportFuture = null;
    _platformReportIdentity = null;
    notifyListeners();
  }

  /// Clears report caches WITHOUT a notification — used by the broader
  /// financial/customer invalidations below, which notify themselves.
  void _clearReportCaches() {
    _reportKeys.clear();
    _reportFutures.clear();
    _financeReportFutures.clear();
    reportsRevision++;
  }

  /// Bumped whenever canonical financial backend state changed (a recorded
  /// payment). Screens that cache financial reads watch it in
  /// `didChangeDependencies` and reload, so no module keeps showing stale
  /// money after a mutation.
  int financialRevision = 0;

  /// Drops every cached financial read and notifies listeners. Used after
  /// a result that may have changed canonical money (a recorded payment,
  /// including a replayed success, or a conflicting outcome) — the
  /// dashboard snapshot itself is re-fetched lazily on its next load, so
  /// canonical backend numbers replace the cached ones.
  void invalidateFinancialState() {
    _paymentsQuery = null;
    _paymentsFuture = null;
    _invoicesQuery = null;
    _invoicesFuture = null;
    _duesQuery = null;
    _duesFuture = null;
    _ispDashboardFuture = null;
    // Collection / due / billing / payment reports read the same money
    // rows — their cached KPIs drop with every canonical money change.
    _clearReportCaches();
    financialRevision++;
    notifyListeners();
  }

  /// The single entry point for the record-payment mutation: runs the
  /// service contract and, whenever canonical state may have changed,
  /// invalidates every financial cache in one step.
  Future<RecordPaymentResult> recordPayment(
    RecordPaymentRequest request,
  ) async {
    final result = await service.recordPayment(request);
    if (result.affectsFinancialState) invalidateFinancialState();
    return result;
  }

  /// Bumped whenever canonical customer backend state changed (a created or
  /// edited customer, a service-status change). Screens that cache customer
  /// reads watch it in `didChangeDependencies` and reload, so no module can
  /// keep showing a stale customer after a mutation.
  int customerRevision = 0;

  /// Drops every cached customer read (the bounded list page and the
  /// workspace dashboard) and notifies listeners. The detail screen
  /// re-reads through [financialRevision], which every customer mutation
  /// below also bumps when due-invoice rows embed the changed fields.
  void invalidateCustomerState() {
    _customersQuery = null;
    _customersFuture = null;
    _ispDashboardFuture = null;
    // Customer / package reports count the same customer rows — a created
    // or edited customer must never leave a stale report behind.
    _clearReportCaches();
    customerRevision++;
    notifyListeners();
  }

  /// The single entry point for the customer-create mutation: runs the
  /// service contract and, whenever canonical state may have changed,
  /// drops the customer caches in one step. A new customer has no billing
  /// history yet, so financial reads stay valid.
  Future<CustomerMutationResult> createCustomer(
    CustomerMutationDraft draft,
  ) async {
    final result = await service.createCustomer(draft);
    if (result.affectsCustomerState) invalidateCustomerState();
    return result;
  }

  /// The single entry point for the customer-edit mutation. An edit can
  /// change the package link, so due-invoice rows (which embed each
  /// customer's package and status) must be re-read too — hence BOTH
  /// invalidations.
  Future<CustomerMutationResult> updateCustomer(
    String customerId,
    CustomerMutationDraft draft,
  ) async {
    final result = await service.updateCustomer(customerId, draft);
    if (result.affectsCustomerState) {
      invalidateCustomerState();
      invalidateFinancialState();
    }
    return result;
  }

  /// The single entry point for the service-status mutation (the REUSED
  /// `set_customer_service_status` RPC). A status change is embedded in
  /// list badges AND due-invoice rows, so both caches drop; billing and
  /// payment history themselves are never altered by this call.
  Future<CustomerMutationResult> setCustomerStatus(
    String customerId,
    String status,
  ) async {
    final result = await service.setCustomerStatus(customerId, status);
    if (result.affectsCustomerState) {
      invalidateCustomerState();
      invalidateFinancialState();
    }
    return result;
  }

  void setLanguage(String value) {
    language = value;
    notifyListeners();
  }

  Future<DashboardData> loadDashboard({bool refresh = false}) {
    if (refresh) {
      _generation++;
      dashboardFuture = null;
    }
    final generation = _generation;
    return dashboardFuture ??= service
        .dashboard()
        .then((value) {
          if (_disposed || generation != _generation) return value;
          dashboard = value;
          if (repository is SnapshotRepository) {
            (repository as SnapshotRepository).data = value;
          }
          tickets
            ..clear()
            ..addAll(value.tickets);
          return value;
        })
        .catchError((Object error) {
          // Surface a failed (re)load so DashboardGate swaps any stale success
          // snapshot for its error/retry state instead of hiding the failure.
          if (!_disposed && generation == _generation) notifyListeners();
          throw error;
        });
  }

  final CustomerRepository repository;
  final List<SupportTicket> tickets;
  bool signedIn = false;
  String? requestedPackage;
  Future<void> authenticate(String identity, String password) async {
    final generation = _generation;
    await service.authenticate(identity, password);
    if (_disposed || generation != _generation) return;
    signedIn = true;
    _startPush();
    notifyListeners();
  }

  Future<void> requestLoginOtp(String phone) => service.requestLoginOtp(phone);

  Future<void> requestPhoneChange(String phone) =>
      service.requestPhoneChange(phone);

  Future<void> confirmPhoneChange(String code) =>
      service.confirmPhoneChange(code);

  Future<void> authenticateWithOtp(String phone, String code) async {
    final generation = _generation;
    await service.authenticateWithOtp(phone, code);
    if (_disposed || generation != _generation) return;
    signedIn = true;
    _startPush();
    notifyListeners();
  }

  /// Completes a recovery/invite link through the authenticated service. No
  /// success is reported unless a real session was established.
  Future<AuthLinkResult> completeAuthLink(AuthLink link) async {
    final consumer = service is AuthLinkConsumer
        ? service as AuthLinkConsumer
        : null;
    if (consumer == null) return AuthLinkResult.unsupported;
    final result = await consumer.completeAuthLink(link);
    if (result == AuthLinkResult.recovered ||
        result == AuthLinkResult.signedIn) {
      signedIn = true;
      _startPush();
      notifyListeners();
    }
    return result;
  }

  /// After the recovery screen sets a new password, re-resolve the normal
  /// tenant/platform context so the app lands in the right workspace.
  Future<void> completePasswordRecovery() async {
    if (tenantSession == null) return;
    signedIn = await tenantSession!.restore();
    if (signedIn) _startPush();
    notifyListeners();
  }

  Future<String?> currentAccessToken() async {
    final sessionService = service;
    return sessionService is SupabasePortalService
        ? sessionService.accessToken()
        : null;
  }

  void _startPush() {
    final context = userContext;
    if (context == null) return;
    _pushStarted = true;
    push.beginSession(
      context: context,
      demo: demoMode,
      accessToken: currentAccessToken,
    );
  }

  void signIn() {
    if (!demoMode) throw const ServiceUnavailable();
    signedIn = true;
    notifyListeners();
  }

  Future<void> logout() async {
    _generation++;
    signedIn = false;
    dashboardFuture = null;
    dashboard = null;
    ispDashboard = null;
    _ispDashboardFuture = null;
    _customersQuery = null;
    _customersFuture = null;
    _invoicesQuery = null;
    _invoicesFuture = null;
    _paymentsQuery = null;
    _paymentsFuture = null;
    _duesQuery = null;
    _duesFuture = null;
    _staffQuery = null;
    _staffFuture = null;
    _expensesQuery = null;
    _expensesFuture = null;
    _expenseCategoriesFuture = null;
    _expenseCategoriesArchived = null;
    _financeContextFuture = null;
    _financeAccountsFuture = null;
    _financeAccountsArchived = null;
    _incomesQuery = null;
    _incomesFuture = null;
    _incomeCategoriesFuture = null;
    _incomeCategoriesArchived = null;
    _ledgerQuery = null;
    _ledgerFuture = null;
    _pnlRange = null;
    _pnlFuture = null;
    _reportKeys.clear();
    _reportFutures.clear();
    _financeReportFutures.clear();
    _platformReportFuture = null;
    reportRange = IspReportRange.thisMonth();
    requestedPackage = null;
    tickets.clear();
    if (repository is SnapshotRepository) {
      (repository as SnapshotRepository).data = null;
    }
    notifyListeners();
    if (!demoMode) {
      // Remove this device token while the session is still authentic.
      await _endPushSession();
      try {
        await service.signOut();
      } catch (_) {
        /* The adapter must clear local credentials even if remote revocation fails. */
      }
    }
  }

  void requestPackage(String name) {
    if (!demoMode) throw const ServiceUnavailable();
    requestedPackage = name;
    notifyListeners();
  }

  void addTicket(String subject, String message) {
    if (!demoMode) throw const ServiceUnavailable();
    tickets.insert(
      0,
      SupportTicket(
        'TKT-DEMO-${tickets.length + 1}',
        subject,
        message,
        'Open',
        DateTime.now(),
      ),
    );
    notifyListeners();
  }
}

class AppScope extends InheritedNotifier<AppState> {
  const AppScope({super.key, required AppState state, required super.child})
    : super(notifier: state);
  static AppState of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppScope>()!.notifier!;
}
