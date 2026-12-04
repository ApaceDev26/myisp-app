import 'package:flutter/material.dart';

import '../../core/models/isp_reports.dart';
import '../../core/services/app_state.dart';
import '../../core/widgets/async_panel.dart' show ServiceState;
import '../../core/widgets/components.dart';
import '../../navigation/module_scaffold.dart';
import '../reports/report_screens.dart' show reportAsync;

/// Platform overview backed by the existing, platform-authorized overview
/// RPCs. The screen never derives totals from a partial tenant list.
class PlatformDashboardScreen extends StatelessWidget {
  const PlatformDashboardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    if (!PlatformReportAccess.canOpen(state.userContext)) {
      return const ModuleScaffold(
        title: 'Dashboard',
        body: Padding(
          padding: EdgeInsets.all(18),
          child: ServiceState(
            message:
                'You do not have permission to view the platform dashboard.',
          ),
        ),
      );
    }

    return ModuleScaffold(
      title: 'Dashboard',
      subtitle: 'Platform overview',
      actions: [
        IconButton(
          tooltip: 'Refresh dashboard',
          onPressed: state.invalidatePlatformReport,
          icon: const Icon(Icons.refresh, size: 22),
        ),
      ],
      body: RefreshIndicator(
        onRefresh: () async => state.invalidatePlatformReport(),
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
          child: reportAsync<PlatformReportOverview>(
            future: state.loadPlatformReportOverview(),
            onRetry: state.invalidatePlatformReport,
            builder: (data) => !data.hasMetrics && data.automation == null
                ? ServiceState(
                    message: 'Platform dashboard data is unavailable.',
                    onRetry: state.invalidatePlatformReport,
                    empty: true,
                  )
                : _DashboardData(data: data),
          ),
        ),
      ),
    );
  }
}

class _DashboardData extends StatelessWidget {
  const _DashboardData({required this.data});

  final PlatformReportOverview data;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final columns = width >= 760
        ? 3
        : width >= 430
        ? 2
        : 2;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (data.metrics.isNotEmpty) ...[
          const SectionTitle('Platform metrics'),
          LayoutBuilder(
            builder: (context, constraints) {
              final tileWidth =
                  (constraints.maxWidth - (columns - 1) * 10) / columns;
              return Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final metric in data.metrics)
                    SizedBox(
                      width: tileWidth,
                      // InfoCard-style tile margins are outside the child;
                      // leave enough interior height for two-line labels.
                      height: 122,
                      child: _MetricTile(metric: metric),
                    ),
                ],
              );
            },
          ),
        ],
        if (data.automation != null) ...[
          const SizedBox(height: 16),
          const SectionTitle('Platform alerts'),
          _AutomationSummary(data: data),
        ],
        const SizedBox(height: 4),
        const Text(
          'Platform-wide aggregates · no tenant-level financial records.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 11, color: AppColors.muted),
        ),
      ],
    );
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({required this.metric});

  final PlatformMetric metric;

  @override
  Widget build(BuildContext context) {
    final label = metric.label.toLowerCase();
    final icon = label.contains('subscription')
        ? Icons.workspace_premium_outlined
        : label.contains('active')
        ? Icons.check_circle_outline
        : label.contains('suspend')
        ? Icons.pause_circle_outline
        : label.contains('expir')
        ? Icons.schedule_outlined
        : label.contains('ticket')
        ? Icons.support_agent_outlined
        : label.contains('value') || label.contains('recurring')
        ? Icons.payments_outlined
        : Icons.apartment_outlined;
    final value = metric.value % 1 == 0
        ? metric.value.toInt().toString()
        : metric.value.toString();
    return Semantics(
      label: '${metric.label}: $value',
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.white,
          borderRadius: BorderRadius.circular(AppRadius.lg),
          boxShadow: AppShadow.soft,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 19, color: AppColors.blue),
            const SizedBox(height: 7),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                style: const TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                  color: AppColors.navy,
                ),
              ),
            ),
            const SizedBox(height: 3),
            Text(
              metric.label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11, color: AppColors.muted),
            ),
          ],
        ),
      ),
    );
  }
}

class _AutomationSummary extends StatelessWidget {
  const _AutomationSummary({required this.data});

  final PlatformReportOverview data;

  @override
  Widget build(BuildContext context) {
    final rows = data.automation!;
    final exceptions = data.automationExceptions;
    final color = exceptions.isEmpty ? AppColors.green : AppColors.amber;
    return InfoCard(
      padding: 14,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                exceptions.isEmpty
                    ? Icons.check_circle_outline
                    : Icons.warning_amber,
                color: color,
                size: 22,
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  exceptions.isEmpty
                      ? 'No automation exceptions reported'
                      : '${exceptions.length} tenant${exceptions.length == 1 ? '' : 's'} need attention',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              StatusBadge('${rows.length} checked', color: AppColors.blue),
            ],
          ),
          for (final row in exceptions) ...[
            const Divider(height: 18),
            Text(
              row.name.isEmpty ? 'Tenant' : row.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 5),
            Wrap(
              spacing: 6,
              runSpacing: 5,
              children: [
                if (row.failedJobs > 0)
                  StatusBadge('${row.failedJobs} failed', color: AppColors.red),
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
        ],
      ),
    );
  }
}
