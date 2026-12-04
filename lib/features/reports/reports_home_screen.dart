import 'package:flutter/material.dart';

import '../../core/localization/app_strings.dart';
import '../../core/models/isp_reports.dart';
import '../../core/services/app_state.dart';
import '../../core/widgets/async_panel.dart';
import '../../core/widgets/components.dart';
import '../../navigation/module_scaffold.dart';
import 'report_screens.dart';

/// The ONE global report range selector (Today / Yesterday / Last 7 Days /
/// This Week / This Month / Last Month / Custom).
///
/// Every range-scoped report screen embeds the same widget, so the home
/// screen and a pushed report always agree on the window — changing it
/// here notifies [AppState], which drops the range-keyed caches and
/// rebuilds every mounted report onto exactly one fresh load.
class ReportRangeSelector extends StatelessWidget {
  const ReportRangeSelector({super.key});

  static const List<(IspReportRangePreset, String)> _presets = [
    (IspReportRangePreset.today, 'Today'),
    (IspReportRangePreset.yesterday, 'Yesterday'),
    (IspReportRangePreset.last7Days, 'Last 7 Days'),
    (IspReportRangePreset.thisWeek, 'This Week'),
    (IspReportRangePreset.thisMonth, 'This Month'),
    (IspReportRangePreset.lastMonth, 'Last Month'),
    (IspReportRangePreset.custom, 'Custom'),
  ];

  Future<void> _pickCustom(BuildContext context, AppState state) async {
    final current = state.reportRange;
    final first = await showDatePicker(
      context: context,
      initialDate: current.start,
      firstDate: DateTime(2020, 1, 1),
      lastDate: DateTime(2100, 12, 31),
    );
    if (first == null || !context.mounted) return;
    final suggestedLast = current.end.subtract(const Duration(days: 1));
    final last = await showDatePicker(
      context: context,
      initialDate: suggestedLast.isBefore(first) ? first : suggestedLast,
      firstDate: first,
      lastDate: DateTime(2100, 12, 31),
    );
    if (last == null || !context.mounted) return;
    // Both picked dates are inclusive; the range stores them half-open.
    state.setReportRange(IspReportRange.custom(first, last));
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final selected = state.reportRange.preset;
    // Horizontal scroller: seven chips never overflow a 320 px phone — they
    // scroll instead of wrapping or truncating.
    return SizedBox(
      height: 48,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          for (final (preset, chipLabel) in _presets)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                label: Text(chipLabel),
                selected: selected == preset,
                onSelected: (_) {
                  if (preset == IspReportRangePreset.custom) {
                    _pickCustom(context, state);
                  } else {
                    state.setReportRange(IspReportRange.of(preset));
                  }
                },
              ),
            ),
        ],
      ),
    );
  }
}

/// Opens the detail screen for one report kind (the home card and any
/// other entry point share this one mapping).
Widget reportScreenFor(IspReportKind kind) => switch (kind) {
  IspReportKind.collection => const CollectionReportScreen(),
  IspReportKind.due => const DueReportScreen(),
  IspReportKind.customer => const CustomerReportScreen(),
  IspReportKind.billing => const BillingReportScreen(),
  IspReportKind.payment => const PaymentReportScreen(),
  IspReportKind.package => const PackageReportScreen(),
  IspReportKind.activity => const ActivityReportScreen(),
  IspReportKind.pnl => const PnlReportScreen(),
};

/// Presentation metadata for one home card. Kept in the feature (never in
/// the model) — models stay free of icons and colors.
class _ReportCardMeta {
  const _ReportCardMeta(this.title, this.subtitle, this.icon, this.color);

  final String title;
  final String subtitle;
  final IconData icon;
  final Color color;
}

_ReportCardMeta _metaFor(IspReportKind kind) => switch (kind) {
  IspReportKind.collection => const _ReportCardMeta(
    'Collection Report',
    'Money received in the selected period',
    Icons.payments_outlined,
    AppColors.green,
  ),
  IspReportKind.due => const _ReportCardMeta(
    'Due & Overdue Report',
    'Outstanding balances as of',
    Icons.pending_actions_outlined,
    AppColors.amber,
  ),
  IspReportKind.customer => const _ReportCardMeta(
    'Customer Report',
    'Status mix, new customers and growth',
    Icons.people_outline,
    AppColors.blue,
  ),
  IspReportKind.billing => const _ReportCardMeta(
    'Billing Report',
    'Invoices billed, paid, partial and overdue',
    Icons.receipt_long_outlined,
    AppColors.purple,
  ),
  IspReportKind.payment => const _ReportCardMeta(
    'Payment Report',
    'Collected vs failed by method and status',
    Icons.currency_exchange,
    AppColors.cyan,
  ),
  IspReportKind.package => const _ReportCardMeta(
    'Package Report',
    'Active customers and monthly recurring',
    Icons.wifi,
    AppColors.purple,
  ),
  IspReportKind.activity => const _ReportCardMeta(
    'Staff Activity',
    'What changed in the audit trail',
    Icons.history,
    AppColors.muted,
  ),
  // The only card that needs an extra permission (`expenses.view`) on top
  // of reports.view — IspReportAccess.canOpen decides, so a staff member
  // without the expense grant never sees this entry at all.
  IspReportKind.pnl => const _ReportCardMeta(
    'Profit & Loss',
    'Income, expenses and net position',
    Icons.account_balance_outlined,
    AppColors.green,
  ),
};

/// Reports home: the one place that replaced the former placeholder.
///
/// It hosts the global range selector plus one card per report the
/// current context may actually OPEN — a report whose source plan feature
/// is off is absent entirely (never disabled, never fabricated), and the
/// whole surface sits behind the `reports.view` route guard.
class ReportsHomeScreen extends StatelessWidget {
  const ReportsHomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final kinds = IspReportAccess.visibleKinds(state.userContext);
    return ModuleScaffold(
      title: 'Reports',
      actions: [
        IconButton(
          tooltip: AppStrings.text(context, 'Refresh'),
          icon: const Icon(Icons.refresh, size: 22),
          onPressed: state.invalidateReportsState,
        ),
      ],
      body: RefreshIndicator(
        // Refresh drops every cached report KPI; each report refetches
        // lazily the moment it is opened (server-side aggregates only —
        // the home never downloads rows just to discard them).
        onRefresh: () async => state.invalidateReportsState(),
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SectionTitle('Date Range'),
              const ReportRangeSelector(),
              const SizedBox(height: 4),
              if (IspReportAccess.canView(state.userContext) &&
                  state.userContext!.hasFeature('billing') &&
                  state.userContext!.hasFeature('payments') &&
                  state.userContext!.hasFeature('customers'))
                reportSectionAsync<IspReportsOverview>(
                  future: state.loadIspReportsOverview(state.reportRange),
                  onRetry: state.invalidateReportsState,
                  builder: (overview) => Column(
                    children: kpiSection([
                      for (final (key, label) in const [
                        ('collection_total', 'Lifetime collected'),
                        ('collection_today', 'Collected today'),
                        ('collection_month', 'Collected this month'),
                        ('total_due', 'Total due'),
                        ('overdue_amount', 'Overdue'),
                      ])
                        ReportKpi(
                          label,
                          money(overview.values[key]!),
                          Icons.payments_outlined,
                        ),
                      for (final (key, label) in const [
                        ('paid_customers', 'Paid customers'),
                        ('unpaid_customers', 'Unpaid customers'),
                        ('active_customers', 'Active customers'),
                        ('expired_customers', 'Expired customers'),
                      ])
                        ReportKpi(
                          label,
                          '${overview.values[key]!.toInt()}',
                          Icons.people_outline,
                        ),
                      ReportKpi(
                        'Collection success (range)',
                        overview.successRate == null
                            ? 'No attempts'
                            : '${overview.successRate}%',
                        Icons.percent,
                      ),
                    ]),
                  ),
                ),
              const SectionTitle('Reports'),
              if (kinds.isEmpty)
                const ServiceState(
                  message:
                      'No reports are available yet. It appears as soon as '
                      'your ISP plan enables these modules.',
                  empty: true,
                )
              else
                for (final kind in kinds)
                  _card(context, state, kind, _metaFor(kind)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _card(
    BuildContext context,
    AppState state,
    IspReportKind kind,
    _ReportCardMeta meta,
  ) {
    // Range-scoped cards echo the current window, so changing the chips
    // visibly re-scopes every card before it is even opened. The due and
    // package reports are snapshots and say so instead.
    final subtitle = switch (kind) {
      IspReportKind.due => '${meta.subtitle} ${IspReportRange.localToday()}',
      IspReportKind.package => '${meta.subtitle} • current snapshot',
      _ => '${meta.subtitle} • ${state.reportRange.label}',
    };
    return InfoCard(
      padding: 12,
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadius.xl),
        onTap: () => openPage(context, reportScreenFor(kind)),
        child: Row(
          children: [
            IconBubble(meta.icon, color: meta.color),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    meta.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: AppColors.navy,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      height: 1.25,
                      color: AppColors.muted,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            const Icon(Icons.chevron_right, color: AppColors.muted, size: 22),
          ],
        ),
      ),
    );
  }
}
