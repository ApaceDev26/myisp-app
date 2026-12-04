import 'package:flutter/material.dart';

import '../../core/localization/app_strings.dart';
import '../../core/models/platform_plan_subscriptions.dart';
import '../../core/models/tenant.dart';
import '../../core/models/user_context.dart';
import '../../core/services/app_state.dart';
import '../../core/widgets/async_panel.dart';
import '../../core/widgets/components.dart';
import '../../navigation/module_scaffold.dart';
import 'platform_catalog_access.dart';
import 'platform_catalog_navigation.dart';
import 'platform_subscriptions_screen.dart';

bool canReadPlatformPlans(UserContext? context) =>
    canReadPlatformCatalog(context, 'plans');

class PlatformPlansScreen extends StatefulWidget {
  const PlatformPlansScreen({super.key});

  @override
  State<PlatformPlansScreen> createState() => _PlatformPlansScreenState();
}

class _PlatformPlansScreenState extends State<PlatformPlansScreen> {
  PlatformPlanPage? _page;
  var _query = const PlatformPlansQuery();
  String? _error;
  String? _principal;
  bool _loading = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final principal = platformCatalogPrincipalKey(
      AppScope.of(context).userContext,
    );
    if (principal == _principal) return;
    _principal = principal;
    _page = null;
    _error = null;
    _query = const PlatformPlansQuery();
    if (canReadPlatformPlans(AppScope.of(context).userContext)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _principal == principal) _load();
      });
    }
  }

  Future<void> _load({PlatformPlansQuery? query}) async {
    final state = AppScope.of(context);
    if (!canReadPlatformPlans(state.userContext)) {
      setState(() {
        _page = null;
        _loading = false;
        _error = 'You do not have permission to view platform plans.';
      });
      return;
    }
    final principal = platformCatalogPrincipalKey(state.userContext);
    final requested = query ?? _query;
    setState(() {
      _query = requested;
      _page = null;
      _error = null;
      _loading = true;
    });
    try {
      final page = await state.service.loadPlatformPlans(requested);
      if (!mounted ||
          principal !=
              platformCatalogPrincipalKey(AppScope.of(context).userContext)) {
        return;
      }
      setState(() {
        _page = page;
        _loading = false;
      });
    } catch (error) {
      if (!mounted ||
          principal !=
              platformCatalogPrincipalKey(AppScope.of(context).userContext)) {
        return;
      }
      setState(() {
        _error = error is PortalFailure
            ? error.message
            : 'Platform plans could not be loaded. Retry.';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final userContext = AppScope.of(context).userContext;
    if (!canReadPlatformPlans(userContext)) {
      return const ModuleScaffold(
        title: 'Platform plans',
        body: Padding(
          padding: EdgeInsets.all(18),
          child: ServiceState(
            message: 'You do not have permission to view platform plans.',
          ),
        ),
      );
    }
    return ModuleScaffold(
      title: 'Platform plans',
      subtitle: 'Read-only plan catalog',
      actions: [
        IconButton(
          tooltip: AppStrings.text(context, 'Refresh'),
          onPressed: _loading ? null : () => _load(),
          icon: const Icon(Icons.refresh, size: 22),
        ),
      ],
      body: RefreshIndicator(
        onRefresh: () => _load(),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            PlatformCatalogNavigation(
              selected: 'plans',
              canPlans: true,
              canSubscriptions: canReadPlatformCatalog(
                userContext,
                'subscriptions',
              ),
              onOpenPlans: () {},
              onOpenSubscriptions: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const PlatformSubscriptionsScreen(),
                ),
              ),
            ),
            const SizedBox(height: 12),
            if (_loading) ...[
              const LinearProgressIndicator(),
              const SizedBox(height: 14),
              const LoadingCards(),
            ] else if (_error != null)
              ServiceState(message: _error!, onRetry: () => _load())
            else if (_page != null) ...[
              _CatalogSummary(total: _page!.total, noun: 'plans'),
              if (_page!.rows.isEmpty)
                const ServiceState(
                  message: 'No platform plans are available on this page.',
                  empty: true,
                ),
              for (final plan in _page!.rows) _PlanCard(plan: plan),
              if (_page!.pageCount > 1)
                _CatalogPager(
                  page: _page!.page,
                  pageCount: _page!.pageCount,
                  previousEnabled: _page!.hasPrevious && !_loading,
                  nextEnabled: _page!.hasNext && !_loading,
                  onPrevious: () =>
                      _load(query: PlatformPlansQuery(page: _query.page - 1)),
                  onNext: () =>
                      _load(query: PlatformPlansQuery(page: _query.page + 1)),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CatalogSummary extends StatelessWidget {
  const _CatalogSummary({required this.total, required this.noun});
  final int total;
  final String noun;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Text(
      '$total $noun',
      style: const TextStyle(
        color: AppColors.muted,
        fontSize: 12,
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}

class _PlanCard extends StatelessWidget {
  const _PlanCard({required this.plan});
  final PlatformPlanSummary plan;

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(bottom: 10),
    child: Padding(
      padding: const EdgeInsets.all(15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconBubble(
                Icons.workspace_premium_outlined,
                color: _statusColor(plan.status),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      plan.name,
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        color: AppColors.navy,
                      ),
                    ),
                    Text(
                      plan.slug,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
              StatusBadge(
                _label(plan.status),
                color: _statusColor(plan.status),
              ),
            ],
          ),
          if (plan.description != null) ...[
            const SizedBox(height: 10),
            Text(
              plan.description!,
              style: const TextStyle(color: AppColors.muted),
            ),
          ],
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (plan.monthlyPrice != null)
                _PlanValue(label: 'Monthly', value: _money(plan.monthlyPrice!)),
              if (plan.yearlyPrice != null)
                _PlanValue(label: 'Yearly', value: _money(plan.yearlyPrice!)),
            ],
          ),
          const SizedBox(height: 10),
          _Limits(plan: plan),
        ],
      ),
    ),
  );
}

class _PlanValue extends StatelessWidget {
  const _PlanValue({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
    decoration: BoxDecoration(
      color: AppColors.background,
      borderRadius: BorderRadius.circular(AppRadius.md),
    ),
    child: Text(
      '$label · $value',
      style: const TextStyle(fontWeight: FontWeight.w700),
    ),
  );
}

class _Limits extends StatelessWidget {
  const _Limits({required this.plan});
  final PlatformPlanSummary plan;

  @override
  Widget build(BuildContext context) {
    final values = <(String, int?)>[
      ('Customers', plan.maxCustomers),
      ('Staff', plan.maxStaff),
      ('Branches', plan.maxBranches),
      ('Storage MB', plan.maxStorageMb),
      ('Monthly notifications', plan.maxMonthlyNotifications),
      ('API requests', plan.maxApiRequests),
    ].where((entry) => entry.$2 != null).toList();
    if (values.isEmpty) return const SizedBox.shrink();
    return Wrap(
      spacing: 7,
      runSpacing: 7,
      children: [
        for (final entry in values)
          Chip(
            visualDensity: VisualDensity.compact,
            label: Text('${entry.$1}: ${entry.$2}'),
          ),
      ],
    );
  }
}

class _CatalogPager extends StatelessWidget {
  const _CatalogPager({
    required this.page,
    required this.pageCount,
    required this.previousEnabled,
    required this.nextEnabled,
    required this.onPrevious,
    required this.onNext,
  });
  final int page;
  final int pageCount;
  final bool previousEnabled;
  final bool nextEnabled;
  final VoidCallback onPrevious;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      IconButton(
        tooltip: 'Previous page',
        onPressed: previousEnabled ? onPrevious : null,
        icon: const Icon(Icons.chevron_left),
      ),
      Expanded(
        child: Text('Page $page of $pageCount', textAlign: TextAlign.center),
      ),
      IconButton(
        tooltip: 'Next page',
        onPressed: nextEnabled ? onNext : null,
        icon: const Icon(Icons.chevron_right),
      ),
    ],
  );
}

String _money(num value) => 'BDT ${value.toStringAsFixed(2)}';

String _label(String value) => value
    .split('_')
    .map(
      (part) =>
          part.isEmpty ? part : '${part[0].toUpperCase()}${part.substring(1)}',
    )
    .join(' ');

Color _statusColor(String value) => switch (value.toLowerCase()) {
  'active' => AppColors.green,
  'trial' || 'pending' => AppColors.amber,
  'inactive' || 'cancelled' || 'expired' || 'suspended' => AppColors.red,
  _ => AppColors.blue,
};
