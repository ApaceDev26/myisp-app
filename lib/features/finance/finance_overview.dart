import 'package:flutter/material.dart';

import '../../core/models/isp_finance.dart';
import '../../core/models/isp_reports.dart';
import '../../core/models/isp_staff.dart';
import '../../core/models/user_context.dart';
import '../../core/services/app_state.dart';
import '../../core/widgets/async_panel.dart';
import '../../core/widgets/components.dart';
import 'finance_theme.dart';

/// Opens a workspace tab by id ('income' / 'journal' / 'accounts' /
/// 'pnl' / 'approvals') — unknown ids are a no-op.
typedef FinanceTabOpener = void Function(String tab);

/// The finance dashboard: income / expense / net from the TRUE tenant
/// P&L, monthly performance, account balances, outstanding dues, recent
/// transactions and the pending-approval queue entry.
///
/// Every number on this screen comes straight from an authorized RPC
/// (`tenant_pnl_report`, `tenant_finance_accounts`, `tenant_due_report`,
/// the journal) — nothing is composed client-side. Each block loads
/// through AppState's cached futures (one request per key, failures
/// cached until refresh), so one denied section never blanks the others,
/// and `financeRevision` reloads everything after any finance write.
class FinanceOverviewScreen extends StatefulWidget {
  const FinanceOverviewScreen({super.key, required this.onOpenTab});

  final FinanceTabOpener onOpenTab;

  @override
  State<FinanceOverviewScreen> createState() => _FinanceOverviewScreenState();
}

class _FinanceOverviewScreenState extends State<FinanceOverviewScreen> {
  bool _started = false;
  int _revision = 0;
  IspReportRange _range = IspReportRange.thisMonth();

  /// Range chips offered for the performance block (local midnights, like
  /// every other range preset in the app).
  static const List<(String, IspReportRangePreset)> _ranges = [
    ('7 days', IspReportRangePreset.last7Days),
    ('This month', IspReportRangePreset.thisMonth),
    ('Last month', IspReportRangePreset.lastMonth),
  ];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final state = AppScope.of(context);
    if (!_started) {
      _started = true;
      _revision = state.financeRevision;
    } else if (state.financeRevision != _revision) {
      // Finance state changed (a write landed): AppState already dropped
      // its caches, so the rebuild below re-resolves ONE fresh load per
      // block — futures are read from AppState on every build.
      _revision = state.financeRevision;
      setState(() {});
    }
  }

  void _selectRange(IspReportRangePreset preset) {
    if (_range.preset == preset) return;
    setState(() => _range = IspReportRange.of(preset));
  }

  bool get _canSeeReports {
    final ctx = AppScope.of(context).userContext;
    if (ctx == null || !ctx.isResolved) return false;
    return ctx.role == AppRole.ispAdmin ||
        ctx.can(IspStaffPermissions.reportsView);
  }

  /// One future block: [load] reads AppState's CACHED future (safe to call
  /// on every build — the cache returns the same instance until a write
  /// drops it), [retry] forces a refresh of exactly that cache slot.
  Widget _remote<T>({
    required Future<T> Function() load,
    required Future<T> Function() retry,
    required Widget Function(T data) builder,
    required bool Function(T data) isEmpty,
    String emptyMessage = 'No data yet.',
    String errorMessage = 'This section is unavailable right now.',
  }) => FutureBuilder<T>(
    future: load(),
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Padding(
          padding: EdgeInsets.symmetric(vertical: 12),
          child: LoadingCards(),
        );
      }
      if (snapshot.hasError) {
        return ServiceState(message: errorMessage, onRetry: () => retry());
      }
      final data = snapshot.data;
      if (data == null || isEmpty(data)) {
        return ServiceState(message: emptyMessage, empty: true);
      }
      return builder(data);
    },
  );

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final canDecide = FinanceAccess.canApprove(state.userContext);
    final showApprovals = FinanceAccess.canViewApprovalQueue(state.userContext);
    return RefreshIndicator(
      onRefresh: () async {
        // One pull drops every cached block; rebuilds re-resolve once.
        state.invalidateFinanceState();
        await Future<void>.delayed(const Duration(milliseconds: 50));
      },
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(18, 4, 18, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildRangeRow(context),
            const SizedBox(height: 10),
            _buildPnlCards(state),
            const SizedBox(height: 12),
            _buildPerformance(state),
            const SizedBox(height: 12),
            _buildAccounts(state),
            if (_canSeeReports) ...[
              const SizedBox(height: 12),
              _buildDues(state),
            ],
            if (showApprovals) ...[
              const SizedBox(height: 12),
              _buildApprovals(canDecide),
            ],
            const SizedBox(height: 12),
            _buildRecent(state),
          ],
        ),
      ),
    );
  }

  Widget _buildRangeRow(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 4),
    child: Row(
      children: [
        const Text(
          'Performance',
          style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
        ),
        const Spacer(),
        for (final (label, preset) in _ranges)
          Padding(
            padding: const EdgeInsets.only(left: 6),
            child: ChoiceChip(
              label: Text(label, style: const TextStyle(fontSize: 11.5)),
              selected: _range.preset == preset,
              selectedColor: FinanceColors.soft,
              visualDensity: VisualDensity.compact,
              onSelected: (_) => _selectRange(preset),
            ),
          ),
      ],
    ),
  );

  // ------------------------------------------------------------- P&L KPIs

  Widget _buildPnlCards(AppState state) => _remote<IspPnlReport>(
    load: () => state.loadIspPnlReport(_range),
    retry: () => state.loadIspPnlReport(_range, refresh: true),
    isEmpty: (_) => false,
    errorMessage:
        'Profit & loss is unavailable right now — it needs the reports, '
        'expenses and income grants.',
    builder: (pnl) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: FinanceStatCard(
                label: 'INCOME',
                value: money(pnl.income),
                caption: '${pnl.incomeCount} entries',
                icon: Icons.arrow_downward_rounded,
                tone: AppColors.green,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: FinanceStatCard(
                label: 'EXPENSES',
                value: money(pnl.expense),
                caption: '${pnl.expenseCount} posted',
                icon: Icons.arrow_upward_rounded,
                tone: FinanceColors.orange,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        FinanceStatCard(
          label: 'NET PROFIT / LOSS',
          value: money(pnl.net),
          caption: 'Income minus posted expenses',
          icon: pnl.net < 0 ? Icons.trending_down : Icons.trending_up,
          tone: FinanceColors.deep,
          positive: pnl.net > 0
              ? true
              : pnl.net < 0
              ? false
              : null,
        ),
        if (pnl.pendingCount > 0) ...[
          const SizedBox(height: 8),
          FinanceStatCard(
            label: 'AWAITING APPROVAL',
            value: money(pnl.pending),
            caption: '${pnl.pendingCount} expenses not deducted yet',
            icon: Icons.pending_actions_outlined,
            tone: FinanceColors.deep,
          ),
        ],
      ],
    ),
  );

  // -------------------------------------------------- monthly performance

  /// Compact dual-bar list of the P&L `by_day` buckets — widths are
  /// scaled to the largest bucket, never to a fabricated axis.
  Widget _buildPerformance(AppState state) => _remote<IspPnlReport>(
    load: () => state.loadIspPnlReport(_range),
    retry: () => state.loadIspPnlReport(_range, refresh: true),
    isEmpty: (pnl) => pnl.days.isEmpty,
    emptyMessage: 'No activity recorded in this range yet.',
    errorMessage: 'Monthly performance is unavailable right now.',
    builder: (pnl) {
      var max = 1;
      for (final day in pnl.days) {
        final income = day.income.toDouble();
        final expense = day.expense.toDouble();
        final larger = income > expense ? income : expense;
        if (larger > max) max = larger.toInt() == 0 ? 1 : larger.ceil();
      }
      final days = pnl.days.length > 10
          ? pnl.days.sublist(pnl.days.length - 10)
          : pnl.days;
      return Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: FinanceColors.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Monthly finance performance',
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 4),
            for (final day in days)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        SizedBox(
                          width: 74,
                          child: Text(
                            day.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 10.5,
                              color: AppColors.muted,
                            ),
                          ),
                        ),
                        Expanded(
                          child: Text(
                            '${money(day.income)} in · '
                            '${money(day.expense)} out',
                            textAlign: TextAlign.right,
                            style: const TextStyle(
                              fontSize: 10.5,
                              color: AppColors.muted,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        Expanded(
                          child: FractionallySizedBox(
                            alignment: Alignment.centerLeft,
                            widthFactor: (day.income / max).clamp(0.0, 1.0),
                            child: Container(
                              height: 5,
                              decoration: BoxDecoration(
                                color: AppColors.green,
                                borderRadius: BorderRadius.circular(3),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: FractionallySizedBox(
                            alignment: Alignment.centerLeft,
                            widthFactor: (day.expense / max).clamp(0.0, 1.0),
                            child: Container(
                              height: 5,
                              decoration: BoxDecoration(
                                color: FinanceColors.orange,
                                borderRadius: BorderRadius.circular(3),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 2),
            const Row(
              children: [
                _LegendDot(color: AppColors.green, label: 'Income'),
                SizedBox(width: 12),
                _LegendDot(color: FinanceColors.orange, label: 'Expenses'),
              ],
            ),
          ],
        ),
      );
    },
  );

  // ------------------------------------------------------------ accounts

  Widget _buildAccounts(AppState state) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SectionTitle(
        'Account balances',
        onViewAll: () => widget.onOpenTab('accounts'),
      ),
      // Loading / error / empty render UNCONSTRAINED (a compact inline
      // state); only the loaded strip is pinned to its height, so no
      // state can ever overflow its box.
      FutureBuilder<List<IspFinanceAccount>>(
        future: state.loadIspFinanceAccounts(),
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Padding(
              padding: EdgeInsets.symmetric(vertical: 10),
              child: Center(
                child: SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2.5),
                ),
              ),
            );
          }
          if (snapshot.hasError) {
            return _InlineError(
              message: 'Account balances are unavailable right now.',
              onRetry: () =>
                  state.loadIspFinanceAccounts(refresh: true).ignore(),
            );
          }
          final accounts = snapshot.data ?? const [];
          if (accounts.isEmpty) {
            return const _InlineEmpty(
              text:
                  'No finance accounts yet. They appear here once one '
                  'is created.',
            );
          }
          return SizedBox(
            height: 96,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: accounts.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, index) {
                final account = accounts[index];
                return Container(
                  width: 168,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: FinanceColors.line),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Text(
                            FinanceAccountKinds.iconOf(account.kind),
                            style: const TextStyle(fontSize: 14),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              account.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const Spacer(),
                      Text(
                        money(account.balance),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: account.balance < 0
                              ? AppColors.red
                              : FinanceColors.deep,
                        ),
                      ),
                      Text(
                        account.active
                            ? FinanceAccountKinds.labelOf(account.kind)
                            : 'Archived',
                        style: const TextStyle(
                          fontSize: 10.5,
                          color: AppColors.muted,
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          );
        },
      ),
    ],
  );

  // ----------------------------------------------------------- dues KPI

  Widget _buildDues(AppState state) => _remote<IspDueReport>(
    load: () => state.loadIspDueReport(),
    retry: () => state.loadIspDueReport(refresh: true),
    isEmpty: (_) => false,
    errorMessage: 'Outstanding dues are unavailable right now.',
    builder: (report) => FinanceStatCard(
      label: 'OUTSTANDING DUES',
      value: money(report.totalOutstanding),
      caption:
          '${money(report.totalOverdue)} overdue · '
          '${report.invoiceCount} invoices',
      icon: Icons.schedule_outlined,
      tone: FinanceColors.deep,
      positive: false,
    ),
  );

  // ----------------------------------------------------------- approvals

  Widget _buildApprovals(bool canDecide) => Container(
    padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
    decoration: BoxDecoration(
      color: FinanceColors.soft,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: FinanceColors.line),
    ),
    child: Row(
      children: [
        const Icon(
          Icons.how_to_vote_outlined,
          size: 20,
          color: FinanceColors.deep,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Expense approvals',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
              ),
              Text(
                canDecide
                    ? 'Review pending expenses waiting for a decision.'
                    : 'View the pending queue — decisions need the '
                          'approve permission.',
                style: const TextStyle(fontSize: 11, color: AppColors.muted),
              ),
            ],
          ),
        ),
        TextButton(
          onPressed: () => widget.onOpenTab('approvals'),
          child: const Text('Open', style: TextStyle(fontSize: 12.5)),
        ),
      ],
    ),
  );

  // ------------------------------------------------- recent transactions

  Widget _buildRecent(AppState state) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SectionTitle(
        'Recent transactions',
        onViewAll: () => widget.onOpenTab('journal'),
      ),
      _remote<IspLedgerPage>(
        load: () => state.loadIspLedger(const IspLedgerQuery(limit: 5)),
        retry: () =>
            state.loadIspLedger(const IspLedgerQuery(limit: 5), refresh: true),
        isEmpty: (page) => page.entries.isEmpty,
        emptyMessage:
            'No transactions yet — income and expenses appear here as '
            'soon as they are recorded.',
        errorMessage: 'Recent transactions are unavailable right now.',
        builder: (page) => Container(
          padding: const EdgeInsets.fromLTRB(6, 2, 6, 4),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: FinanceColors.line),
          ),
          child: Column(
            children: [
              for (var i = 0; i < page.entries.length; i++) ...[
                if (i > 0) const Divider(height: 1),
                _TransactionRow(entry: page.entries[i]),
              ],
            ],
          ),
        ),
      ),
    ],
  );
}

class _TransactionRow extends StatelessWidget {
  const _TransactionRow({required this.entry});

  final IspLedgerEntry entry;

  @override
  Widget build(BuildContext context) {
    final id = entry.sourceId;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
      child: Row(
        children: [
          Icon(
            entry.isCredit
                ? Icons.south_west_rounded
                : Icons.north_east_rounded,
            size: 16,
            color: entry.isCredit ? AppColors.green : FinanceColors.orange,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  entry.description.isEmpty
                      ? '${entry.isCredit ? 'Income' : 'Expense'} '
                            '${id.length > 8 ? id.substring(0, 8) : id}'
                      : entry.description,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  [
                    if (entry.occurredAt != null) dateLabel(entry.occurredAt!),
                    if (entry.category.isNotEmpty) entry.category,
                  ].join(' • '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 10.5,
                    color: AppColors.muted,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '${entry.isCredit ? '+' : '−'} ${money(entry.amount)}',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
              color: entry.isVoid
                  ? AppColors.muted
                  : entry.isCredit
                  ? AppColors.green
                  : AppColors.red,
            ),
          ),
        ],
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 8,
        height: 8,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
      const SizedBox(width: 4),
      Text(label, style: const TextStyle(fontSize: 10, color: AppColors.muted)),
    ],
  );
}

/// Compact single-line error state for constrained strips (no full
/// ServiceState card — the box may be only ~40px tall).
class _InlineError extends StatelessWidget {
  const _InlineError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      children: [
        const Icon(Icons.error_outline, size: 16, color: AppColors.red),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            message,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 11.5, color: AppColors.muted),
          ),
        ),
        TextButton(onPressed: onRetry, child: const Text('Retry')),
      ],
    ),
  );
}

/// Compact single-line empty state for constrained strips.
class _InlineEmpty extends StatelessWidget {
  const _InlineEmpty({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: Row(
      children: [
        const Icon(Icons.inbox_outlined, size: 16, color: AppColors.muted),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 11.5, color: AppColors.muted),
          ),
        ),
      ],
    ),
  );
}
