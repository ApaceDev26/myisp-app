import 'package:flutter/material.dart';

import '../../core/localization/app_strings.dart';
import '../../core/models/isp_expenses.dart';
import '../../core/models/isp_payments.dart';
import '../../core/models/isp_reports.dart';
import '../../core/models/tenant.dart';
import '../../core/services/app_state.dart';
import '../../core/services/portal_service.dart';
import '../../core/widgets/async_panel.dart';
import '../../core/widgets/components.dart';
import '../../navigation/module_scaffold.dart';
import '../billing/isp_invoice_detail_screen.dart';
import '../customers/customer_detail_screen.dart';
import '../payments/isp_payment_detail_screen.dart';
import 'reports_home_screen.dart';
import 'collection_page_screen.dart';

// ---------------------------------------------------------------------------
// Shared presentation building blocks. Charts are ALWAYS derived from real
// report data: an empty series renders no chart at all (never a fabricated
// placeholder bar), and every list is the backend's bounded preview.
// ---------------------------------------------------------------------------

/// One KPI tile of a report's overview grid.
class ReportKpi {
  const ReportKpi(
    this.label,
    this.value,
    this.icon, {
    this.color = AppColors.blue,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color color;
}

/// One bar of a real-data bar section: [fraction] is already 0…1 against
/// the section maximum (computed from the data, never hardcoded).
class ReportBar {
  const ReportBar(this.label, this.valueLabel, this.fraction);

  final String label;
  final String valueLabel;
  final double fraction;
}

double _fractionOf(num value, num max) {
  if (max <= 0) return 0;
  final fraction = value.toDouble() / max.toDouble();
  return fraction.clamp(0.0, 1.0);
}

/// Presentation-only casing for raw backend labels (methods, statuses) —
/// mirrors `SupabasePortalService.label` so rows and charts read alike.
String _labelOf(String value) => value
    .split('_')
    .map((s) => s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}')
    .join(' ');

String _shortId(String id) => id.length <= 8 ? id : '${id.substring(0, 8)}…';

/// The KPI grid — the exact LayoutBuilder pattern of the dashboard, so
/// 2 columns on phones and 4 on wide screens, never overflowing at 320 px.
List<Widget> kpiSection(List<ReportKpi> cards) {
  if (cards.isEmpty) return const <Widget>[];
  return [
    const Padding(
      padding: EdgeInsets.only(bottom: 8),
      child: SectionTitle('Overview'),
    ),
    LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 720 ? 4 : 2;
        final cardWidth = (constraints.maxWidth - (columns - 1) * 12) / columns;
        return GridView.count(
          crossAxisCount: columns,
          childAspectRatio: cardWidth / 100,
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          children: [
            for (final card in cards)
              StatCard(
                label: card.label,
                value: card.value,
                icon: card.icon,
                color: card.color,
              ),
          ],
        );
      },
    ),
  ];
}

/// A bar section over REAL report data. Returns nothing at all when the
/// series is empty (or has no history — callers gate trend charts with
/// `hasTrendHistory`), so a chart can never imply data that isn't there.
List<Widget> barSection(
  String title,
  List<ReportBar> bars, {
  Color color = AppColors.blue,
}) {
  if (bars.isEmpty) return const <Widget>[];
  return [
    SectionTitle(title),
    InfoCard(
      padding: 12,
      child: Column(
        children: [
          for (var i = 0; i < bars.length; i++) ...[
            if (i > 0) const Divider(height: 14, color: AppColors.line),
            _barRow(bars[i], color),
          ],
        ],
      ),
    ),
  ];
}

Widget _barRow(ReportBar bar, Color color) => Tooltip(
  // Interactive chart: long-press (or hover) any bar for its exact
  // label + value, so a bar whose text is ellipsized at 320 px still
  // reveals the full number without fabricating a second axis.
  message: '${bar.label}: ${bar.valueLabel}',
  child: Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      children: [
        SizedBox(
          width: 68,
          child: Text(
            bar.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 11, color: AppColors.muted),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Container(
            height: 10,
            decoration: BoxDecoration(
              color: AppColors.line,
              borderRadius: BorderRadius.circular(AppRadius.pill),
            ),
            child: Align(
              alignment: Alignment.centerLeft,
              child: FractionallySizedBox(
                widthFactor: bar.fraction,
                heightFactor: 1,
                child: Container(
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(AppRadius.pill),
                  ),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: 84,
          child: Text(
            bar.valueLabel,
            textAlign: TextAlign.end,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: AppColors.navy,
            ),
          ),
        ),
      ],
    ),
  ),
);

/// A nested secondary section driven by ANOTHER cached report kind (the
/// collection screen's invoice summary and staff-wise split read the
/// billing/payment reports). Loading shows a slim progress row (the
/// primary report is already on screen, so no second skeleton), an error
/// renders the standard retry card for exactly this section, and a null
/// payload never happens — the loaders fail loudly, never with zeros.
Widget reportSectionAsync<T>({
  required Future<T> future,
  required VoidCallback onRetry,
  required Widget Function(T data) builder,
}) => FutureBuilder<T>(
  future: future,
  builder: (context, snapshot) {
    if (snapshot.connectionState != ConnectionState.done) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 10),
        child: LinearProgressIndicator(),
      );
    }
    if (snapshot.hasError) {
      final error = snapshot.error;
      return ServiceState(
        message: error is PortalFailure
            ? error.message
            : error is ServiceUnavailable
            ? 'Your ISP has not connected this service yet. Please try '
                  'again later.'
            : 'Unable to load data. Please try again.',
        onRetry: onRetry,
      );
    }
    final data = snapshot.data;
    if (data == null) return const SizedBox.shrink();
    return builder(data);
  },
);

/// Loading / error / empty / data switch for ONE report load. Errors are
/// the service's typed [PortalFailure] copy; retry drops exactly this
/// report's cached future so the failure never replays.
Widget reportAsync<T>({
  required Future<T> future,
  required VoidCallback onRetry,
  required Widget Function(T data) builder,
}) => FutureBuilder<T>(
  future: future,
  builder: (context, snapshot) {
    if (snapshot.connectionState != ConnectionState.done) {
      return const LoadingCards();
    }
    if (snapshot.hasError) {
      final error = snapshot.error;
      return ServiceState(
        message: error is PortalFailure
            ? error.message
            : error is ServiceUnavailable
            ? 'Your ISP has not connected this service yet. Please try '
                  'again later.'
            : 'Unable to load data. Please try again.',
        onRetry: onRetry,
      );
    }
    final data = snapshot.data;
    if (data == null) {
      return ServiceState(
        message: 'No report data is available yet.',
        onRetry: onRetry,
        empty: true,
      );
    }
    return builder(data);
  },
);

/// The shared page body: optional prefix (range selector / filters) that
/// stays visible even while loading or after a failure, then the async
/// report content inside the same refresh + retry contract.
Widget reportBody<T>({
  required BuildContext context,
  required AppState state,
  required IspReportKind kind,
  required Future<T> Function() load,
  Widget Function(BuildContext context)? prefix,
  required List<Widget> Function(T data) content,
}) {
  return RefreshIndicator(
    onRefresh: () async {
      // Invalidate first so a failed refresh replaces the visible state
      // with the retry action instead of silently keeping stale data.
      state.invalidateReport(kind);
      try {
        await load();
      } catch (_) {
        // The rebuild already picked up the cached failure → retry state.
      }
    },
    child: SingleChildScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (prefix != null) ...[prefix(context), const SizedBox(height: 4)],
          reportAsync<T>(
            future: load(),
            onRetry: () => state.invalidateReport(kind),
            builder: (data) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: content(data),
            ),
          ),
        ],
      ),
    ),
  );
}

/// Standard page-level refresh action: drops this report's cache; the
/// rebuild refetches through the same single cached load.
Widget reportRefreshAction(
  BuildContext context,
  AppState state,
  IspReportKind kind,
) => IconButton(
  tooltip: AppStrings.text(context, 'Refresh'),
  icon: const Icon(Icons.refresh, size: 22),
  onPressed: () => state.invalidateReport(kind),
);

class _EmptyNote extends StatelessWidget {
  const _EmptyNote(this.message);

  final String message;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 14),
    child: Text(
      message,
      textAlign: TextAlign.center,
      style: const TextStyle(fontSize: 12, color: AppColors.muted),
    ),
  );
}

/// The customer name link inside a drill-down row: a tap opens the
/// EXISTING customer detail screen (innermost gesture wins over the
/// row's own payment/invoice navigation).
Widget _customerLink(BuildContext context, String name, String? customerId) {
  final label = name.isNotEmpty
      ? name
      : customerId != null && customerId.isNotEmpty
      ? _shortId(customerId)
      : 'Customer';
  final target = customerId ?? '';
  return GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: target.isEmpty
        ? null
        : () => openPage(context, CustomerDetailScreen(customerId: target)),
    child: Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w700,
        color: AppColors.navy,
      ),
    ),
  );
}

/// One paid / partial / unpaid count row — the shared (top-level) twin of
/// `BillingReportScreen._stateRow`, reused by the collection screen's
/// "Invoices In Range" summary so both screens render identically.
Widget _invoiceStateRow(String label, int count, Color color) => Padding(
  padding: const EdgeInsets.symmetric(vertical: 6),
  child: Row(
    children: [
      IconBubble(_invoiceStateIcon(label), color: color),
      const SizedBox(width: 12),
      Expanded(
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
        ),
      ),
      Text(
        '$count',
        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
      ),
    ],
  ),
);

IconData _invoiceStateIcon(String label) => switch (label) {
  'Paid' => Icons.check_circle_outline,
  'Partial' => Icons.hourglass_bottom,
  _ => Icons.remove_circle_outline,
};

// ---------------------------------------------------------------------------
// 1. Collection report.
// ---------------------------------------------------------------------------

class CollectionReportScreen extends StatelessWidget {
  const CollectionReportScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final range = state.reportRange;
    return ModuleScaffold(
      title: 'Collection Report',
      actions: [reportRefreshAction(context, state, IspReportKind.collection)],
      body: reportBody<IspCollectionReport>(
        context: context,
        state: state,
        kind: IspReportKind.collection,
        load: () => state.loadIspCollectionReport(range),
        prefix: (_) => const ReportRangeSelector(),
        content: (report) {
          final context2 = context;
          final staffBreakdown = IspReportAccess.canViewStaffBreakdown(
            state.userContext,
          );
          final showInvoices = IspReportAccess.canOpen(
            state.userContext,
            IspReportKind.billing,
          );
          final showStaff =
              staffBreakdown &&
              IspReportAccess.canOpen(state.userContext, IspReportKind.payment);
          return [
            ...kpiSection([
              ReportKpi(
                'Total Collected',
                money(report.total),
                Icons.payments_outlined,
                color: AppColors.green,
              ),
              ReportKpi(
                'Payments',
                '${report.count}',
                Icons.receipt_long_outlined,
                color: AppColors.blue,
              ),
              ReportKpi(
                'Average Payment',
                money(report.average),
                Icons.percent,
                color: AppColors.cyan,
              ),
            ]),
            // Cash vs online: derived ONLY from the backend's method
            // breakdown (never a second fetch, never a per-row guess).
            ...barSection('Cash vs Online', [
              for (final channel in report.channels)
                ReportBar(
                  _labelOf(channel.label),
                  money(channel.value),
                  _fractionOf(channel.value, report.total),
                ),
            ], color: AppColors.cyan),
            ...barSection('By Method', [
              for (final slice in report.methods)
                ReportBar(
                  _labelOf(slice.label),
                  money(slice.value),
                  _fractionOf(slice.value, report.total),
                ),
            ], color: AppColors.green),
            // Trend only with real history: at least two buckets, never a
            // fabricated series for a single day.
            if (report.hasTrendHistory)
              ...barSection('Daily Trend', [
                for (final slice in report.daily)
                  ReportBar(
                    slice.label,
                    money(slice.value),
                    _fractionOf(
                      slice.value,
                      report.daily
                          .map((d) => d.value)
                          .fold<num>(0, (a, b) => a > b ? a : b),
                    ),
                  ),
              ], color: AppColors.blue),
            // Paid / partial / unpaid invoice summary of the SAME window,
            // read from the (cached) billing report — feature-gated, so a
            // plan without billing omits it entirely.
            if (showInvoices)
              reportSectionAsync<IspBillingReport>(
                future: state.loadIspBillingReport(range),
                onRetry: () => state.invalidateReport(IspReportKind.billing),
                builder: (billing) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SectionTitle('Invoices In Range'),
                    InfoCard(
                      padding: 12,
                      child: Column(
                        children: [
                          _invoiceStateRow(
                            'Paid',
                            billing.paidCount,
                            AppColors.green,
                          ),
                          const Divider(height: 14, color: AppColors.line),
                          _invoiceStateRow(
                            'Partial',
                            billing.partialCount,
                            AppColors.amber,
                          ),
                          const Divider(height: 14, color: AppColors.line),
                          _invoiceStateRow(
                            'Unpaid',
                            billing.unpaidCount,
                            AppColors.muted,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            // Staff-wise collection: the payment report's SERVER-side
            // collector aggregate (not a preview-row guess). Shown only
            // where the caller may see staff identities (`staff.view` or
            // admin) — omitted entirely otherwise, never stubbed.
            if (showStaff)
              reportSectionAsync<IspPaymentReport>(
                future: state.loadIspPaymentReport(range),
                onRetry: () => state.invalidateReport(IspReportKind.payment),
                builder: (payments) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ...barSection('By Staff', [
                      for (final slice in payments.collectors)
                        ReportBar(
                          slice.label.isEmpty ? 'Unassigned' : slice.label,
                          money(slice.value),
                          _fractionOf(slice.value, payments.collectedTotal),
                        ),
                    ], color: AppColors.purple),
                  ],
                ),
              ),
            SectionTitle('Payments (${report.rowsTotal})'),
            TextButton.icon(
              onPressed: () => openPage(context, const CollectionPageScreen()),
              icon: const Icon(Icons.list_alt),
              label: const Text('View all payments'),
            ),
            if (report.rows.isEmpty)
              const _EmptyNote('No payments were received in this range.')
            else
              InfoCard(
                padding: 12,
                child: Column(
                  children: [
                    for (var i = 0; i < report.rows.length; i++) ...[
                      if (i > 0)
                        const Divider(height: 14, color: AppColors.line),
                      _collectionRow(context2, report.rows[i]),
                    ],
                  ],
                ),
              ),
          ];
        },
      ),
    );
  }

  Widget _collectionRow(BuildContext context, IspCollectionRow row) {
    final details = [
      if (row.createdAt != null) dateLabel(row.createdAt!),
      if (row.method.isNotEmpty) _labelOf(row.method),
      if (row.status.isNotEmpty) _labelOf(row.status),
    ].join(' • ');
    final canOpenPayment = row.id.isNotEmpty;
    return InkWell(
      onTap: canOpenPayment
          ? () => openPage(context, IspPaymentDetailScreen(paymentId: row.id))
          : null,
      borderRadius: BorderRadius.circular(AppRadius.md),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            const IconBubble(Icons.currency_exchange, color: AppColors.green),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _customerLink(context, row.customer ?? '', row.customerId),
                  const SizedBox(height: 2),
                  Text(
                    details.isEmpty ? '—' : details,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppColors.muted,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              money(row.amount),
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 2. Due / overdue report (point-in-time snapshot + age filter chips).
// ---------------------------------------------------------------------------

const List<(String, String)> _dueFilters = [
  ('all', 'All'),
  ('due_today', 'Due Today'),
  ('overdue', 'Overdue'),
  ('over7', '7+ Days'),
  ('over30', '30+ Days'),
];

class DueReportScreen extends StatefulWidget {
  const DueReportScreen({super.key});

  @override
  State<DueReportScreen> createState() => _DueReportScreenState();
}

class _DueReportScreenState extends State<DueReportScreen> {
  String _filter = 'all';

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    return ModuleScaffold(
      title: 'Due & Overdue Report',
      actions: [reportRefreshAction(context, state, IspReportKind.due)],
      body: reportBody<IspDueReport>(
        context: context,
        state: state,
        kind: IspReportKind.due,
        load: () => state.loadIspDueReport(filter: _filter),
        // The due report is a point-in-time snapshot: the age filter (not
        // the global range) scopes it, and the chips stay visible while
        // loading or after a failure.
        prefix: (_) => SizedBox(
          height: 48,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              for (final (key, chipLabel) in _dueFilters)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(chipLabel),
                    selected: _filter == key,
                    onSelected: (_) => setState(() => _filter = key),
                  ),
                ),
            ],
          ),
        ),
        content: (report) => [
          ...kpiSection([
            ReportKpi(
              'Outstanding',
              money(report.totalOutstanding),
              Icons.pending_actions_outlined,
              color: AppColors.purple,
            ),
            ReportKpi(
              'Overdue',
              money(report.totalOverdue),
              Icons.error_outline,
              color: AppColors.red,
            ),
            ReportKpi(
              'Customers With Due',
              '${report.customersWithDue}',
              Icons.people_outline,
              color: AppColors.blue,
            ),
            ReportKpi(
              'Due Today',
              money(report.dueToday),
              Icons.schedule_outlined,
              color: AppColors.amber,
            ),
            ReportKpi(
              'Overdue 7+ Days',
              money(report.overdue7),
              Icons.hourglass_bottom,
              color: AppColors.red,
            ),
            ReportKpi(
              'Overdue 30+ Days',
              money(report.overdue30),
              Icons.warning_amber_outlined,
              color: AppColors.red,
            ),
          ]),
          SectionTitle('Invoices (${report.rowsTotal})'),
          if (report.rows.isEmpty)
            const _EmptyNote('No outstanding invoices match this filter.')
          else
            InfoCard(
              padding: 12,
              child: Column(
                children: [
                  for (var i = 0; i < report.rows.length; i++) ...[
                    if (i > 0) const Divider(height: 14, color: AppColors.line),
                    _dueRow(context, report.rows[i]),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _dueRow(BuildContext context, IspDueRow row) {
    final subtitle = [
      if (row.packageName.isNotEmpty) row.packageName,
      if (row.dueDate != null) 'Due ${dateLabel(row.dueDate!)}',
      if (row.daysOverdue > 0) '${row.daysOverdue}d overdue',
    ].join(' • ');
    final overdue = row.daysOverdue > 0;
    final canOpenInvoice = row.id.isNotEmpty;
    return InkWell(
      onTap: canOpenInvoice
          ? () => openPage(context, IspInvoiceDetailScreen(invoiceId: row.id))
          : null,
      borderRadius: BorderRadius.circular(AppRadius.md),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            IconBubble(
              Icons.receipt_long_outlined,
              color: overdue ? AppColors.red : AppColors.amber,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _customerLink(context, row.customer ?? '', row.customerId),
                  const SizedBox(height: 2),
                  Text(
                    subtitle.isEmpty ? '—' : subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppColors.muted,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              money(row.remaining),
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 13,
                color: overdue ? AppColors.red : AppColors.navy,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 3. Customer report.
// ---------------------------------------------------------------------------

class CustomerReportScreen extends StatelessWidget {
  const CustomerReportScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final range = state.reportRange;
    return ModuleScaffold(
      title: 'Customer Report',
      actions: [reportRefreshAction(context, state, IspReportKind.customer)],
      body: reportBody<IspCustomerReport>(
        context: context,
        state: state,
        kind: IspReportKind.customer,
        load: () => state.loadIspCustomerReport(range),
        prefix: (_) => const ReportRangeSelector(),
        content: (report) => [
          ...kpiSection([
            ReportKpi(
              'Total Customers',
              '${report.total}',
              Icons.people_outline,
              color: AppColors.blue,
            ),
            ReportKpi(
              'New In Period',
              '${report.newInPeriod}',
              Icons.person_add_alt_outlined,
              color: AppColors.green,
            ),
          ]),
          ...barSection('By Status', [
            for (final slice in report.statuses)
              ReportBar(
                _labelOf(slice.label),
                '${slice.count}',
                _fractionOf(slice.count, report.total),
              ),
          ], color: AppColors.blue),
          ...barSection('By Package', [
            for (final slice in report.packages)
              ReportBar(
                slice.label,
                '${slice.count}',
                _fractionOf(slice.count, report.total),
              ),
          ], color: AppColors.purple),
          // Growth is a trend: rendered only with real multi-bucket history.
          if (report.hasGrowthHistory)
            ...barSection('New Customers', [
              for (final slice in report.growth)
                ReportBar(
                  slice.label,
                  '${slice.count}',
                  _fractionOf(
                    slice.count,
                    report.growth
                        .map((g) => g.count)
                        .fold<num>(0, (a, b) => a > b ? a : b),
                  ),
                ),
            ], color: AppColors.green),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 4. Billing / invoice report.
// ---------------------------------------------------------------------------

class BillingReportScreen extends StatelessWidget {
  const BillingReportScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final range = state.reportRange;
    return ModuleScaffold(
      title: 'Billing Report',
      actions: [reportRefreshAction(context, state, IspReportKind.billing)],
      body: reportBody<IspBillingReport>(
        context: context,
        state: state,
        kind: IspReportKind.billing,
        load: () => state.loadIspBillingReport(range),
        prefix: (_) => const ReportRangeSelector(),
        content: (report) => [
          ...kpiSection([
            ReportKpi(
              'Invoices',
              '${report.invoiceCount}',
              Icons.receipt_long_outlined,
              color: AppColors.blue,
            ),
            ReportKpi(
              'Total Billed',
              money(report.totalBilled),
              Icons.account_balance_outlined,
              color: AppColors.blue,
            ),
            ReportKpi(
              'Collected',
              money(report.collected),
              Icons.payments_outlined,
              color: AppColors.green,
            ),
            ReportKpi(
              'Remaining Due',
              money(report.remainingDue),
              Icons.pending_actions_outlined,
              color: AppColors.purple,
            ),
            ReportKpi(
              'Overdue Amount',
              money(report.overdueAmount),
              Icons.error_outline,
              color: AppColors.red,
            ),
            ReportKpi(
              'Overdue Invoices',
              '${report.overdueCount}',
              Icons.warning_amber_outlined,
              color: AppColors.red,
            ),
          ]),
          ...barSection('Monthly Billed', [
            for (final bucket in report.monthly)
              ReportBar(
                bucket.label,
                money(bucket.billed),
                _fractionOf(
                  bucket.billed,
                  report.monthly
                      .map((m) => m.billed)
                      .fold<num>(0, (a, b) => a > b ? a : b),
                ),
              ),
          ], color: AppColors.blue),
          SectionTitle('Invoice States'),
          InfoCard(
            padding: 12,
            child: Column(
              children: [
                _stateRow('Paid', report.paidCount, AppColors.green),
                const Divider(height: 14, color: AppColors.line),
                _stateRow('Partial', report.partialCount, AppColors.amber),
                const Divider(height: 14, color: AppColors.line),
                _stateRow('Unpaid', report.unpaidCount, AppColors.muted),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _stateRow(String label, int count, Color color) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      children: [
        IconBubble(_iconFor(label), color: color),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
          ),
        ),
        Text(
          '$count',
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
        ),
      ],
    ),
  );

  IconData _iconFor(String label) => switch (label) {
    'Paid' => Icons.check_circle_outline,
    'Partial' => Icons.hourglass_bottom,
    _ => Icons.remove_circle_outline,
  };
}

// ---------------------------------------------------------------------------
// 5. Payment report.
// ---------------------------------------------------------------------------

class PaymentReportScreen extends StatelessWidget {
  const PaymentReportScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final range = state.reportRange;
    // Staff identities are only shown where the caller may see them
    // (admin or `staff.view`) — same gate as the collection screen.
    final showCollector = IspReportAccess.canViewStaffBreakdown(
      state.userContext,
    );
    return ModuleScaffold(
      title: 'Payment Report',
      actions: [reportRefreshAction(context, state, IspReportKind.payment)],
      body: reportBody<IspPaymentReport>(
        context: context,
        state: state,
        kind: IspReportKind.payment,
        load: () => state.loadIspPaymentReport(range),
        prefix: (_) => const ReportRangeSelector(),
        content: (report) => [
          ...kpiSection([
            ReportKpi(
              'Collected',
              money(report.collectedTotal),
              Icons.payments_outlined,
              color: AppColors.green,
            ),
            ReportKpi(
              'Collections',
              '${report.collectedCount}',
              Icons.check_circle_outline,
              color: AppColors.green,
            ),
            ReportKpi(
              'Failed Money',
              money(report.failedTotal),
              Icons.error_outline,
              color: AppColors.red,
            ),
            ReportKpi(
              'Failed Rows',
              '${report.failedCount}',
              Icons.cancel_outlined,
              color: AppColors.red,
            ),
          ]),
          ...barSection('By Method', [
            for (final slice in report.methods)
              ReportBar(
                _labelOf(slice.label),
                money(slice.value),
                _fractionOf(slice.value, report.collectedTotal),
              ),
          ], color: AppColors.green),
          ...barSection('By Status', [
            for (final slice in report.statuses)
              ReportBar(
                _labelOf(slice.label),
                money(slice.value),
                _fractionOf(
                  slice.value,
                  report.statuses
                      .map((s) => s.value)
                      .fold<num>(0, (a, b) => a > b ? a : b),
                ),
              ),
          ], color: AppColors.cyan),
          if (showCollector)
            ...barSection('By Collector', [
              for (final slice in report.collectors)
                ReportBar(
                  slice.label.isEmpty ? 'Unassigned' : slice.label,
                  money(slice.value),
                  _fractionOf(slice.value, report.collectedTotal),
                ),
            ], color: AppColors.purple),
          SectionTitle('Payments (${report.rowsTotal})'),
          if (report.rows.isEmpty)
            const _EmptyNote('No payments in this range.')
          else
            InfoCard(
              padding: 12,
              child: Column(
                children: [
                  for (var i = 0; i < report.rows.length; i++) ...[
                    if (i > 0) const Divider(height: 14, color: AppColors.line),
                    _paymentRow(context, report.rows[i]),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _paymentRow(BuildContext context, IspPaymentReportRow row) {
    final details = [
      if (row.createdAt != null) dateLabel(row.createdAt!),
      if (row.method.isNotEmpty) _labelOf(row.method),
      if (row.status.isNotEmpty) _labelOf(row.status),
      if (row.transactionId.isNotEmpty) row.transactionId,
    ].join(' • ');
    final collected = !IspPaymentStatus.failed.contains(
      row.status.trim().toLowerCase(),
    );
    final canOpenPayment = row.id.isNotEmpty;
    return InkWell(
      onTap: canOpenPayment
          ? () => openPage(context, IspPaymentDetailScreen(paymentId: row.id))
          : null,
      borderRadius: BorderRadius.circular(AppRadius.md),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            IconBubble(
              Icons.currency_exchange,
              color: collected ? AppColors.green : AppColors.red,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _customerLink(context, row.customer ?? '', row.customerId),
                  const SizedBox(height: 2),
                  Text(
                    details.isEmpty ? '—' : details,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppColors.muted,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              money(row.amount),
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 13,
                color: collected ? AppColors.navy : AppColors.red,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 6. Package report (snapshot — no range selector).
// ---------------------------------------------------------------------------

class PackageReportScreen extends StatelessWidget {
  const PackageReportScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    return ModuleScaffold(
      title: 'Package Report',
      actions: [reportRefreshAction(context, state, IspReportKind.package)],
      body: reportBody<IspPackageReport>(
        context: context,
        state: state,
        kind: IspReportKind.package,
        load: state.loadIspPackageReport,
        content: (report) => [
          const Padding(
            padding: EdgeInsets.only(bottom: 10),
            child: Text(
              'Current snapshot — monthly recurring is package price × its '
              'active customers.',
              style: TextStyle(fontSize: 11, color: AppColors.muted),
            ),
          ),
          ...kpiSection([
            ReportKpi(
              'Active Customers',
              '${report.activeTotal}',
              Icons.people_outline,
              color: AppColors.green,
            ),
            ReportKpi(
              'Monthly Recurring',
              money(report.monthlyRecurringTotal),
              Icons.payments_outlined,
              color: AppColors.purple,
            ),
            ReportKpi(
              'Unassigned',
              '${report.unassigned}',
              Icons.person_off_outlined,
              color: AppColors.muted,
            ),
            ReportKpi(
              'Packages',
              '${report.packages.length}',
              Icons.wifi,
              color: AppColors.cyan,
            ),
          ]),
          SectionTitle('Packages (${report.packages.length})'),
          if (report.packages.isEmpty)
            const _EmptyNote('No packages yet.')
          else
            InfoCard(
              padding: 12,
              child: Column(
                children: [
                  for (var i = 0; i < report.packages.length; i++) ...[
                    if (i > 0) const Divider(height: 14, color: AppColors.line),
                    _packageRow(report.packages[i]),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _packageRow(IspPackageSlice package) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      children: [
        const IconBubble(Icons.wifi, color: AppColors.cyan),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                package.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AppColors.navy,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '${package.activeCustomers} active of ${package.totalCustomers}'
                ' • ${package.share}% share • ${money(package.monthlyPrice)}/mo',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11, color: AppColors.muted),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Text(
          money(package.monthlyRecurring),
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
        ),
      ],
    ),
  );
}

// ---------------------------------------------------------------------------
// 7. Staff activity report (optional section; range-scoped like the rest).
// ---------------------------------------------------------------------------

class ActivityReportScreen extends StatelessWidget {
  const ActivityReportScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final range = state.reportRange;
    return ModuleScaffold(
      title: 'Staff Activity',
      actions: [reportRefreshAction(context, state, IspReportKind.activity)],
      body: reportBody<IspActivityReport>(
        context: context,
        state: state,
        kind: IspReportKind.activity,
        load: () => state.loadIspActivityReport(range),
        prefix: (_) => const ReportRangeSelector(),
        content: (report) => [
          ...kpiSection([
            ReportKpi(
              'Audit Events',
              '${report.rowsTotal}',
              Icons.history,
              color: AppColors.purple,
            ),
          ]),
          ...barSection('By Actor', [
            for (final slice in report.actors)
              ReportBar(
                slice.label,
                '${slice.count}',
                _fractionOf(
                  slice.count,
                  report.actors
                      .map((a) => a.count)
                      .fold<num>(0, (a, b) => a > b ? a : b),
                ),
              ),
          ], color: AppColors.purple),
          ...barSection('By Action', [
            for (final slice in report.actions)
              ReportBar(
                _labelOf(slice.label),
                '${slice.count}',
                _fractionOf(
                  slice.count,
                  report.actions
                      .map((a) => a.count)
                      .fold<num>(0, (a, b) => a > b ? a : b),
                ),
              ),
          ], color: AppColors.cyan),
          SectionTitle('Events (${report.rowsTotal})'),
          if (report.rows.isEmpty)
            const _EmptyNote('No activity in this range.')
          else
            InfoCard(
              padding: 12,
              child: Column(
                children: [
                  for (var i = 0; i < report.rows.length; i++) ...[
                    if (i > 0) const Divider(height: 14, color: AppColors.line),
                    _activityRow(report.rows[i]),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _activityRow(IspActivityRow row) {
    final details = [
      if (row.target.isNotEmpty) row.target,
      if (row.createdAt != null) dateLabel(row.createdAt!),
    ].join(' • ');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          const IconBubble(Icons.history, color: AppColors.muted),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${row.actor} • ${_labelOf(row.action)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppColors.navy,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  details.isEmpty ? '—' : details,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11, color: AppColors.muted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 8. Profit & Loss — income, expenses and net position.
// ---------------------------------------------------------------------------

/// One P&L line: label left, money right, colored by its sign/role.
Widget _pnlRow(String label, num value, Color color, {bool emphasis = false}) =>
    Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                fontSize: emphasis ? 14 : 13,
                fontWeight: emphasis ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
          ),
          Text(
            money(value),
            style: TextStyle(
              fontSize: emphasis ? 15 : 13.5,
              fontWeight: FontWeight.w800,
              color: color,
            ),
          ),
        ],
      ),
    );

/// One expense of the bounded P&L preview — the backend's 50-row window,
/// never a full download.
Widget _pnlExpenseRow(IspExpenseReportRow row) => Padding(
  padding: const EdgeInsets.symmetric(vertical: 7),
  child: Row(
    children: [
      const IconBubble(Icons.receipt_long_outlined, color: AppColors.red),
      const SizedBox(width: 10),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              row.description.isEmpty ? 'Expense' : row.description,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: AppColors.navy,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              [
                if (row.spentAt != null) dateLabel(row.spentAt!),
                if (row.category.isNotEmpty) row.category,
                if (row.method.isNotEmpty) _labelOf(row.method),
              ].join(' • '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11, color: AppColors.muted),
            ),
          ],
        ),
      ),
      const SizedBox(width: 8),
      Text(
        money(row.amount),
        style: const TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: AppColors.navy,
        ),
      ),
    ],
  ),
);

/// Profit & Loss for the selected range.
///
/// The expense side is the module's own `tenant_expense_report` (gated by
/// `expenses.view` — this card is absent for a staff member without that
/// grant), the income side is the EXISTING collection report (payments
/// actually collected, the same number the dashboard shows), and the net
/// position is the honest difference of those two real figures. No
/// accrual, no projection: the caption states what each number is, and an
/// empty period renders an empty state instead of invented data.
class PnlReportScreen extends StatelessWidget {
  const PnlReportScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final range = state.reportRange;
    return ModuleScaffold(
      title: 'Profit & Loss',
      actions: [reportRefreshAction(context, state, IspReportKind.pnl)],
      body: reportBody<IspExpenseReport>(
        context: context,
        state: state,
        kind: IspReportKind.pnl,
        load: () => state.loadIspExpenseReport(range),
        prefix: (_) => const ReportRangeSelector(),
        content: (report) {
          num maxOf(List<IspReportSlice> series) => series.fold<num>(
            0,
            (best, slice) => slice.value > best ? slice.value : best,
          );
          return [
            ...kpiSection([
              ReportKpi(
                'Total Expenses',
                money(report.total),
                Icons.trending_down_outlined,
                color: AppColors.red,
              ),
              ReportKpi(
                'Expenses',
                '${report.count}',
                Icons.receipt_long_outlined,
                color: AppColors.blue,
              ),
              ReportKpi(
                'Average Expense',
                report.average == null ? '—' : money(report.average!),
                Icons.percent,
                color: AppColors.cyan,
              ),
              ReportKpi(
                'Categories',
                '${report.categories.length}',
                Icons.category_outlined,
                color: AppColors.purple,
              ),
            ]),
            ..._netSection(context, state, range, report),
            if (report.isEmpty)
              const ServiceState(
                message: 'No expenses were recorded in this period.',
                empty: true,
              )
            else ...[
              ...barSection('Expenses by Category', [
                for (final slice in report.categories)
                  ReportBar(
                    slice.label,
                    money(slice.value),
                    _fractionOf(slice.value, maxOf(report.categories)),
                  ),
              ], color: AppColors.red),
              ...barSection('Expenses by Method', [
                for (final slice in report.methods)
                  ReportBar(
                    _labelOf(slice.label),
                    money(slice.value),
                    _fractionOf(slice.value, maxOf(report.methods)),
                  ),
              ], color: AppColors.amber),
              // Trend only with real history (two or more buckets), the
              // same rule the collection report applies.
              if (report.daily.length > 1)
                ...barSection('Daily Trend', [
                  for (final slice in report.daily)
                    ReportBar(
                      slice.label,
                      money(slice.value),
                      _fractionOf(slice.value, maxOf(report.daily)),
                    ),
                ], color: AppColors.blue),
              if (report.rows.isNotEmpty) ...[
                const SectionTitle('Expenses In Range'),
                InfoCard(
                  padding: 12,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var i = 0; i < report.rows.length; i++) ...[
                        if (i > 0)
                          const Divider(height: 12, color: AppColors.line),
                        _pnlExpenseRow(report.rows[i]),
                      ],
                      if (report.rowsTotal > report.rows.length) ...[
                        const Divider(height: 12, color: AppColors.line),
                        Text(
                          'Showing the ${report.rows.length} most recent of '
                          '${report.rowsTotal} expenses in this period.',
                          style: const TextStyle(
                            fontSize: 11,
                            color: AppColors.muted,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ],
          ];
        },
      ),
    );
  }

  /// Income & net position: the collection report (already cached under
  /// its own kind) nested beside the primary expense load — the same
  /// pattern the collection screen uses for its invoice and staff
  /// sections, so a failed income load retries ONLY the income section.
  static List<Widget> _netSection(
    BuildContext context,
    AppState state,
    IspReportRange range,
    IspExpenseReport expense,
  ) => [
    const SectionTitle('Income & Net Position'),
    reportSectionAsync<IspCollectionReport>(
      future: state.loadIspCollectionReport(range),
      onRetry: () => state.invalidateReport(IspReportKind.collection),
      builder: (collection) {
        final net = collection.total - expense.total;
        return InfoCard(
          padding: 12,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _pnlRow('Income (collected)', collection.total, AppColors.green),
              const Divider(height: 14, color: AppColors.line),
              _pnlRow('Expenses', expense.total, AppColors.red),
              const Divider(height: 14, color: AppColors.line),
              _pnlRow(
                'Net position',
                net,
                net >= 0 ? AppColors.green : AppColors.red,
                emphasis: true,
              ),
              const SizedBox(height: 8),
              Text(
                'Income = payments collected in ${range.label}; expenses = '
                'active expenses recorded in the same window. Voided '
                'expenses are excluded, and nothing here is projected.',
                style: const TextStyle(
                  fontSize: 11,
                  height: 1.35,
                  color: AppColors.muted,
                ),
              ),
            ],
          ),
        );
      },
    ),
  ];
}
