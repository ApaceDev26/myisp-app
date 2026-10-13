import 'package:flutter/material.dart';

import '../../core/localization/app_strings.dart';
import '../../core/models/isp_reports.dart';
import '../../core/services/app_state.dart';
import '../../core/widgets/async_panel.dart';
import '../../core/widgets/components.dart';
import '../../navigation/module_scaffold.dart';
import 'report_screens.dart';

// ---------------------------------------------------------------------------
// Super Admin workspace: the PLATFORM-wide Reports screen.
//
// Data comes exclusively from the two platform RPCs (`platform_read
// 'overview'` + `platform_automation_health`) — both guarded server-side by
// `require_platform_permission('reports')`, which stays the real boundary.
// The [PlatformReportAccess] check below is UI convenience: it keeps an
// under-privileged platform employee from firing a request that would only
// come back as a permission failure. Nothing tenant-scoped is ever rendered
// here; no zeros are invented when an optional section is unavailable.
// ---------------------------------------------------------------------------

class PlatformReportsScreen extends StatelessWidget {
  const PlatformReportsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    if (!PlatformReportAccess.canOpen(state.userContext)) {
      // Denied callers issue ZERO platform report calls — same contract as
      // the tenant reports' `_adminGuard`.
      return ModuleScaffold(
        title: 'Reports',
        body: Padding(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
          child: ServiceState(
            message: 'You do not have permission to view platform reports.',
          ),
        ),
      );
    }
    return ModuleScaffold(
      title: 'Reports',
      actions: [
        IconButton(
          tooltip: AppStrings.text(context, 'Refresh'),
          icon: const Icon(Icons.refresh, size: 22),
          onPressed: () => state.invalidatePlatformReport(),
        ),
      ],
      body: RefreshIndicator(
        onRefresh: () async {
          // Invalidate first so a failed refresh replaces the visible
          // state with the retry action instead of keeping stale data.
          state.invalidatePlatformReport();
          try {
            await state.loadPlatformReportOverview();
          } catch (_) {
            // The rebuild already picked up the cached failure.
          }
        },
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
          child: reportAsync<PlatformReportOverview>(
            future: state.loadPlatformReportOverview(),
            onRetry: state.invalidatePlatformReport,
            builder: (overview) {
              if (!overview.hasMetrics && overview.automation == null) {
                return ServiceState(
                  message: 'No platform report data is available yet.',
                  onRetry: state.invalidatePlatformReport,
                  empty: true,
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (overview.hasMetrics)
                    ...kpiSection([
                      for (final metric in overview.metrics)
                        ReportKpi(
                          metric.label,
                          _metricValue(metric),
                          _metricIcon(metric.label),
                          color: _metricColor(metric.label),
                        ),
                    ]),
                  if (overview.automation != null)
                    ..._automationSection(overview),
                  const SizedBox(height: 8),
                  Text(
                    'Platform-wide aggregates — no tenant data.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppColors.muted,
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  /// Counts read as plain integers; only the monetary metric is money-
  /// formatted. Nothing is rounded into a fake precision.
  static String _metricValue(PlatformMetric metric) {
    if (_isMoneyLabel(metric.label)) return money(metric.value);
    return metric.value % 1 == 0
        ? metric.value.toInt().toString()
        : metric.value.toString();
  }

  static bool _isMoneyLabel(String label) {
    final l = label.toLowerCase();
    return l.contains('value') || l.contains('price') || l.contains('revenue');
  }

  static IconData _metricIcon(String label) {
    final l = label.toLowerCase();
    if (l.contains('value') || l.contains('recurring')) {
      return Icons.payments_outlined;
    }
    if (l.contains('expiring')) return Icons.schedule_outlined;
    if (l.contains('ticket')) return Icons.support_agent_outlined;
    if (l.contains('customer')) return Icons.people_outline;
    if (l.contains('subscription')) return Icons.workspace_premium_outlined;
    if (l.contains('active')) return Icons.check_circle_outline;
    if (l.contains('suspend')) return Icons.pause_circle_outline;
    if (l.contains('expired')) return Icons.event_busy_outlined;
    if (l.contains('trial')) return Icons.hourglass_bottom;
    if (l.contains('new')) return Icons.trending_up;
    return Icons.apartment_outlined;
  }

  static Color _metricColor(String label) {
    final l = label.toLowerCase();
    if (l.contains('value') || l.contains('recurring')) return AppColors.green;
    if (l.contains('expiring') || l.contains('expired')) return AppColors.red;
    if (l.contains('suspend')) return AppColors.amber;
    if (l.contains('ticket')) return AppColors.amber;
    if (l.contains('customer')) return AppColors.cyan;
    if (l.contains('subscription')) return AppColors.purple;
    if (l.contains('trial')) return AppColors.cyan;
    return AppColors.blue;
  }

  /// Automation health: how many tenants the (bounded) RPC returned and
  /// which of them need attention. When the optional RPC was unavailable
  /// (`automation == null`) the caller omits this section entirely — never
  /// a fabricated "all clear".
  static List<Widget> _automationSection(PlatformReportOverview overview) {
    final rows = overview.automation ?? const <PlatformAutomationRow>[];
    final exceptions = overview.automationExceptions;
    return [
      const SectionTitle('Automation Health'),
      InfoCard(
        padding: 12,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: _summaryStat('Tenants Checked', '${rows.length}'),
                ),
                Container(width: 1, height: 40, color: AppColors.line),
                Expanded(
                  child: _summaryStat('Need Attention', '${exceptions.length}'),
                ),
              ],
            ),
            if (rows.isEmpty) ...[
              const Divider(height: 16, color: AppColors.line),
              const Text(
                'The scheduler health check returned no tenants.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: AppColors.muted),
              ),
            ] else if (exceptions.isEmpty) ...[
              const Divider(height: 16, color: AppColors.line),
              const Text(
                'No tenant needs attention right now.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 12, color: AppColors.muted),
              ),
            ] else
              for (var i = 0; i < exceptions.length; i++) ...[
                const Divider(height: 14, color: AppColors.line),
                _AutomationIssueRow(exceptions[i]),
              ],
          ],
        ),
      ),
    ];
  }

  static Widget _summaryStat(String label, String value) => Column(
    children: [
      Text(
        value,
        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
      ),
      const SizedBox(height: 2),
      Text(
        label,
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 11, color: AppColors.muted),
      ),
    ],
  );
}

/// One tenant that needs attention: identity + real badges for dead jobs,
/// stuck jobs, dry-run and maintenance mode.
class _AutomationIssueRow extends StatelessWidget {
  const _AutomationIssueRow(this.row);

  final PlatformAutomationRow row;

  @override
  Widget build(BuildContext context) {
    final color = row.failedJobs > 0 ? AppColors.red : AppColors.amber;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          IconBubble(Icons.bolt_outlined, color: color),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  row.name.isEmpty ? 'Unnamed tenant' : row.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    if (row.failedJobs > 0)
                      StatusBadge(
                        '${row.failedJobs} failed',
                        color: AppColors.red,
                      ),
                    if (row.pendingJobs > 0)
                      StatusBadge(
                        '${row.pendingJobs} pending',
                        color: AppColors.amber,
                      ),
                    if (row.dryRun)
                      const StatusBadge('Dry run', color: AppColors.cyan),
                    if (row.maintenanceMode)
                      const StatusBadge('Maintenance', color: AppColors.purple),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
