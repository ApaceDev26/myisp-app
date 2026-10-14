import 'package:flutter/material.dart';

import '../../core/models/isp_finance.dart';
import '../../core/models/isp_staff.dart';
import '../../core/models/tenant.dart';
import '../../core/services/app_state.dart';
import '../../core/services/portal_service.dart';
import '../../core/widgets/async_panel.dart';
import '../../core/widgets/components.dart';
import '../../navigation/module_scaffold.dart';
import 'approvals_screen.dart';
import 'finance_accounts_screen.dart';
import 'finance_overview.dart';
import 'finance_theme.dart';
import 'income_screen.dart';
import 'ledger_screen.dart';
import 'pnl_screen.dart';

/// The tenant Finance workspace — one guarded route with compact tabs
/// (Overview / Income / Journal / Accounts / P&L) plus the Approvals
/// queue, mirroring the web app's `?view=` workspace.
///
/// Access model (fail-closed, presentation only — every RPC re-checks its
/// own gate in PostgreSQL):
///   * entry = the route guard (role + tenant + `income.view` + the
///     `billing` entitlement) AND a successful `tenant_finance_context`
///     read (`finance_view_tenant` = owner/admin OR expenses.view OR
///     income.view);
///   * tabs visible exactly per the backend context the load returned;
///   * customers and platform roles never reach this route at all.
class FinanceWorkspaceScreen extends StatefulWidget {
  const FinanceWorkspaceScreen({super.key});

  @override
  State<FinanceWorkspaceScreen> createState() => _FinanceWorkspaceScreenState();
}

class _FinanceWorkspaceScreenState extends State<FinanceWorkspaceScreen> {
  bool _started = false;
  int _revision = 0;
  String _tab = 'overview';
  IspFinanceContext? _context;
  Object? _error;
  bool _loaded = false;
  late Future<IspFinanceContext> _future;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The first build may legally depend on AppScope; later rebuilds must
    // never restart the load (this module lives in a shell IndexedStack).
    final state = AppScope.of(context);
    if (!_started) {
      _started = true;
      _revision = state.financeRevision;
      _future = _track(state.loadIspFinanceContext());
    } else if (state.financeRevision != _revision) {
      // Finance state changed (income recorded, account saved, an expense
      // decided): the capability flags may have changed too, so the
      // context reloads alongside every child screen.
      _revision = state.financeRevision;
      _future = _track(state.loadIspFinanceContext(refresh: true));
    }
  }

  Future<IspFinanceContext> _track(Future<IspFinanceContext> source) {
    final tracked = source.then(
      (context) {
        if (!mounted) return context;
        setState(() {
          _context = context;
          _error = null;
          _loaded = true;
        });
        return context;
      },
      onError: (Object error) {
        if (mounted) {
          setState(() => _error = error);
        }
        throw error;
      },
    );
    // Loads start from event handlers, so the future can fail before the
    // FutureBuilder subscribes. ignore() marks the error handled for the
    // zone without hiding it from that later subscriber.
    tracked.ignore();
    return tracked;
  }

  Future<void> _reload() async {
    final state = AppScope.of(context);
    // Block body, not `=>`: the assignment's value is the tracked Future,
    // and setState() asserts its callback does not return one.
    setState(() {
      _future = _track(state.loadIspFinanceContext(refresh: true));
    });
    try {
      await _future;
    } catch (_) {
      // The FutureBuilder renders the retry state for the same failure.
    }
  }

  String _errorMessage(Object error) => error is PortalFailure
      ? error.message
      : error is ServiceUnavailable
      ? 'Your ISP has not connected this service yet. Please try again later.'
      : 'The finance workspace could not be loaded. Please try again.';

  bool get _showIncome =>
      _context != null &&
      (_context!.ownerOrAdmin ||
          _context!.permissions.contains(FinancePermissions.incomeView));

  bool get _showJournal =>
      _context != null &&
      (_context!.ownerOrAdmin ||
          (_context!.permissions.contains(FinancePermissions.incomeView) &&
              _context!.permissions.contains(FinancePermissions.expensesView)));

  bool get _showPnl =>
      _context != null &&
      (_context!.ownerOrAdmin ||
          (_context!.permissions.contains(IspStaffPermissions.reportsView) &&
              _context!.permissions.contains(FinancePermissions.expensesView) &&
              _context!.permissions.contains(FinancePermissions.incomeView)));

  bool get _showApprovals =>
      _context != null &&
      (_context!.ownerOrAdmin ||
          _context!.permissions.contains(FinancePermissions.expensesView));

  @override
  Widget build(BuildContext context) {
    return ModuleScaffold(
      title: 'Finance',
      actions: [
        IconButton(
          tooltip: 'Refresh',
          icon: const Icon(Icons.refresh, size: 22),
          onPressed: _loaded ? _reload : null,
        ),
      ],
      body: _loaded
          ? _error != null
                ? _buildFailed(context)
                : _buildWorkspace(context)
          : FutureBuilder<IspFinanceContext>(
              future: _future,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const Padding(
                    padding: EdgeInsets.all(18),
                    child: LoadingCards(),
                  );
                }
                if (snapshot.hasError) {
                  return _buildFailed(context, snapshot.error);
                }
                return _buildWorkspace(context);
              },
            ),
    );
  }

  Widget _buildFailed(BuildContext context, [Object? error]) =>
      SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ServiceState(
              message: _errorMessage(
                error ?? _error ?? const ServiceUnavailable(),
              ),
              onRetry: _reload,
            ),
            const SizedBox(height: 10),
            const Text(
              'The finance workspace needs an active staff membership with '
              'income or expense viewing rights. Platform Super Admin never '
              'manages tenant books directly.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 11.5, color: AppColors.muted),
            ),
          ],
        ),
      );

  Widget _buildWorkspace(BuildContext context) {
    final ctx = _context ?? IspFinanceContext.empty;
    final tabs = <(String, String, Widget)>[
      ('overview', 'Overview', FinanceOverviewScreen(onOpenTab: _openTab)),
      if (_showIncome) ('income', 'Income', IncomeScreen(onOpenTab: _openTab)),
      if (_showJournal) ('journal', 'Journal', const LedgerScreen()),
      (
        'accounts',
        'Accounts',
        FinanceAccountsScreen(canManage: ctx.ownerOrAdmin),
      ),
      if (_showPnl) ('pnl', 'P & L', const PnlScreen()),
    ];
    if (!tabs.any((tab) => tab.$1 == _tab)) _tab = 'overview';
    final activeIndex = tabs.indexWhere((tab) => tab.$1 == _tab);
    return Column(
      children: [
        _buildTabBar(context, tabs, ctx),
        Expanded(
          child: IndexedStack(
            index: activeIndex < 0 ? 0 : activeIndex,
            children: [for (final tab in tabs) tab.$3],
          ),
        ),
      ],
    );
  }

  Widget _buildTabBar(
    BuildContext context,
    List<(String, String, Widget)> tabs,
    IspFinanceContext ctx,
  ) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 10, 18, 6),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final tab in tabs)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text(
                    tab.$2,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: _tab == tab.$1
                          ? FontWeight.w800
                          : FontWeight.w600,
                      color: _tab == tab.$1 ? FinanceColors.deep : null,
                    ),
                  ),
                  selected: _tab == tab.$1,
                  selectedColor: FinanceColors.soft,
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) => setState(() => _tab = tab.$1),
                ),
              ),
            if (_showApprovals)
              Padding(
                padding: const EdgeInsets.only(left: 4),
                child: ActionChip(
                  avatar: const Icon(
                    Icons.how_to_vote_outlined,
                    size: 16,
                    color: FinanceColors.deep,
                  ),
                  label: const Text(
                    'Approvals',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  visualDensity: VisualDensity.compact,
                  onPressed: () => openPage(context, const ApprovalsScreen()),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// Cross-tab navigation from overview cards ("see journal", "open
  /// income"): unknown or hidden tabs are a no-op — a card can never open
  /// a surface the context did not authorize.
  void _openTab(String tab) {
    if (tab == 'approvals') {
      if (_showApprovals) openPage(context, const ApprovalsScreen());
      return;
    }
    final visible = {
      'overview',
      if (_showIncome) 'income',
      if (_showJournal) 'journal',
      'accounts',
      if (_showPnl) 'pnl',
    };
    if (!visible.contains(tab)) return;
    setState(() => _tab = tab);
  }
}
