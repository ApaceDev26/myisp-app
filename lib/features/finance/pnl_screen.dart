import 'package:flutter/material.dart';

import '../../core/models/isp_finance.dart';
import '../../core/models/isp_reports.dart';
import '../../core/services/app_state.dart';
import '../../core/widgets/async_panel.dart';
import '../../core/widgets/components.dart';
import '../../navigation/module_scaffold.dart';
import 'finance_theme.dart';

/// True tenant Profit & Loss — every figure is one server-side aggregate
/// from `tenant_pnl_report` (income minus POSTED expenses; pending and
/// rejected expenses never reduce the net until an authorised approver
/// accepts them; voided rows are excluded everywhere).
///
/// Range: monthly presets plus a custom start/end pair. The backend
/// buckets `by_day` for ranges ≤ 92 days and by month beyond, always
/// against the client's UTC offset — never the server's clock.
class PnlScreen extends StatefulWidget {
  const PnlScreen({super.key});

  @override
  State<PnlScreen> createState() => _PnlScreenState();
}

class _PnlScreenState extends State<PnlScreen> {
  bool _started = false;
  int _revision = 0;
  IspReportRange _range = IspReportRange.thisMonth();

  static const List<(String, IspReportRangePreset)> _presets = [
    ('Today', IspReportRangePreset.today),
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
      _revision = state.financeRevision;
      setState(() {});
    }
  }

  void _selectPreset(IspReportRangePreset preset) {
    if (_range.preset == preset) return;
    setState(() => _range = IspReportRange.of(preset));
  }

  Future<void> _pickCustom() async {
    final now = DateTime.now();
    final first = await showDatePicker(
      context: context,
      initialDate: _range.start,
      firstDate: DateTime(2000, 1, 1),
      lastDate: DateTime(now.year, now.month, now.day),
    );
    if (first == null || !mounted) return;
    final last = await showDatePicker(
      context: context,
      initialDate: _range.end.subtract(const Duration(days: 1)),
      firstDate: first,
      lastDate: DateTime(now.year, now.month, now.day),
    );
    if (last == null || !mounted) return;
    setState(() => _range = IspReportRange.custom(first, last));
  }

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
    return ModuleScaffold(
      title: 'Profit & Loss',
      actions: [
        IconButton(
          tooltip: 'Refresh',
          icon: const Icon(Icons.refresh, size: 22),
          onPressed: () =>
              state.loadIspPnlReport(_range, refresh: true).ignore(),
        ),
      ],
      body: RefreshIndicator(
        onRefresh: () async {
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
              _buildSummary(state),
              const SizedBox(height: 12),
              _buildBreakdowns(state),
              const SizedBox(height: 12),
              _buildDaily(state),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRangeRow(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          const Text(
            'Range',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
          ),
          const Spacer(),
          TextButton.icon(
            onPressed: _pickCustom,
            icon: const Icon(Icons.date_range_outlined, size: 16),
            label: Text(
              _range.preset == IspReportRangePreset.custom
                  ? '${dateLabel(_range.start)} – '
                        '${dateLabel(_range.end.subtract(const Duration(days: 1)))}'
                  : 'Custom',
              style: const TextStyle(fontSize: 12),
            ),
          ),
        ],
      ),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final (label, preset) in _presets)
            ChoiceChip(
              label: Text(label, style: const TextStyle(fontSize: 12)),
              selected: _range.preset == preset,
              selectedColor: FinanceColors.soft,
              visualDensity: VisualDensity.compact,
              onSelected: (_) => _selectPreset(preset),
            ),
        ],
      ),
    ],
  );

  Widget _buildSummary(AppState state) => _remote<IspPnlReport>(
    load: () => state.loadIspPnlReport(_range),
    retry: () => state.loadIspPnlReport(_range, refresh: true),
    isEmpty: (_) => false,
    errorMessage:
        'Profit & loss is unavailable for this range — it needs the '
        'reports, expenses and income grants.',
    builder: (pnl) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: FinanceStatCard(
                label: 'TOTAL INCOME',
                value: money(pnl.income),
                caption: '${pnl.incomeCount} entries',
                icon: Icons.arrow_downward_rounded,
                tone: AppColors.green,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: FinanceStatCard(
                label: 'TOTAL EXPENSES',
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
          caption: 'Pending & rejected expenses never reduce the net',
          icon: pnl.net < 0 ? Icons.trending_down : Icons.trending_up,
          tone: FinanceColors.deep,
          positive: pnl.net > 0
              ? true
              : pnl.net < 0
              ? false
              : null,
        ),
        if (pnl.pendingCount > 0 || pnl.rejected > 0) ...[
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: FinanceStatCard(
                  label: 'PENDING',
                  value: money(pnl.pending),
                  caption: '${pnl.pendingCount} awaiting approval',
                  icon: Icons.pending_actions_outlined,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FinanceStatCard(
                  label: 'REJECTED',
                  value: money(pnl.rejected),
                  caption: 'Never deducted',
                  icon: Icons.block_outlined,
                  tone: AppColors.muted,
                ),
              ),
            ],
          ),
        ],
      ],
    ),
  );

  Widget _buildBreakdowns(AppState state) => _remote<IspPnlReport>(
    load: () => state.loadIspPnlReport(_range),
    retry: () => state.loadIspPnlReport(_range, refresh: true),
    isEmpty: (pnl) =>
        pnl.incomeCategories.isEmpty && pnl.expenseCategories.isEmpty,
    emptyMessage: 'No category activity in this range.',
    errorMessage: 'Category breakdowns are unavailable right now.',
    builder: (pnl) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _BreakdownCard(
          title: 'Income by category',
          slices: pnl.incomeCategories,
          color: AppColors.green,
          total: pnl.income,
        ),
        const SizedBox(height: 10),
        _BreakdownCard(
          title: 'Expenses by category',
          slices: pnl.expenseCategories,
          color: FinanceColors.orange,
          total: pnl.expense,
        ),
      ],
    ),
  );

  Widget _buildDaily(AppState state) => _remote<IspPnlReport>(
    load: () => state.loadIspPnlReport(_range),
    retry: () => state.loadIspPnlReport(_range, refresh: true),
    isEmpty: (pnl) => pnl.days.isEmpty,
    emptyMessage: 'No daily movement in this range.',
    errorMessage: 'The daily series is unavailable right now.',
    builder: (pnl) => Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: FinanceColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Movement over time',
            style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          for (final day in pnl.days)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: Text(
                      day.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 3,
                    child: Text(
                      '↑ ${money(day.income)}',
                      textAlign: TextAlign.right,
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AppColors.green,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 3,
                    child: Text(
                      '↓ ${money(day.expense)}',
                      textAlign: TextAlign.right,
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: FinanceColors.orange,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 3,
                    child: Text(
                      money(day.net),
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        color: day.net < 0 ? AppColors.red : AppColors.navy,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    ),
  );
}

/// One `{label, amount, count}` breakdown with share bars scaled to the
/// slice total — values straight from the P&L envelope.
class _BreakdownCard extends StatelessWidget {
  const _BreakdownCard({
    required this.title,
    required this.slices,
    required this.color,
    required this.total,
  });

  final String title;
  final List<IspReportSlice> slices;
  final Color color;
  final num total;

  @override
  Widget build(BuildContext context) {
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
          Text(
            title,
            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          for (final slice in slices) ...[
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          slice.label.isEmpty ? 'Uncategorised' : slice.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      Text(
                        '${money(slice.value)} · ${slice.count}',
                        style: const TextStyle(
                          fontSize: 11,
                          color: AppColors.muted,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: total <= 0
                        ? 0.0
                        : (slice.value / total).clamp(0.0, 1.0),
                    child: Container(
                      height: 5,
                      decoration: BoxDecoration(
                        color: color,
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
