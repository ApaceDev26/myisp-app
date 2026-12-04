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
import 'platform_plans_screen.dart';

bool canReadPlatformSubscriptions(UserContext? context) =>
    canReadPlatformCatalog(context, 'subscriptions');

class PlatformSubscriptionsScreen extends StatefulWidget {
  const PlatformSubscriptionsScreen({super.key});

  @override
  State<PlatformSubscriptionsScreen> createState() =>
      _PlatformSubscriptionsScreenState();
}

class _PlatformSubscriptionsScreenState
    extends State<PlatformSubscriptionsScreen> {
  PlatformSubscriptionPage? _page;
  var _query = const PlatformSubscriptionsQuery();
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
    _query = const PlatformSubscriptionsQuery();
    if (canReadPlatformSubscriptions(AppScope.of(context).userContext)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _principal == principal) _load();
      });
    }
  }

  Future<void> _load({PlatformSubscriptionsQuery? query}) async {
    final state = AppScope.of(context);
    if (!canReadPlatformSubscriptions(state.userContext)) {
      setState(() {
        _page = null;
        _loading = false;
        _error = 'You do not have permission to view platform subscriptions.';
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
      final page = await state.service.loadPlatformSubscriptions(requested);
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
            : 'Platform subscriptions could not be loaded. Retry.';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final userContext = AppScope.of(context).userContext;
    if (!canReadPlatformSubscriptions(userContext)) {
      return const ModuleScaffold(
        title: 'Platform subscriptions',
        body: Padding(
          padding: EdgeInsets.all(18),
          child: ServiceState(
            message:
                'You do not have permission to view platform subscriptions.',
          ),
        ),
      );
    }
    return ModuleScaffold(
      title: 'Platform subscriptions',
      subtitle: 'Read-only ISP subscription contracts',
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
              selected: 'subscriptions',
              canPlans: canReadPlatformCatalog(userContext, 'plans'),
              canSubscriptions: true,
              onOpenPlans: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const PlatformPlansScreen(),
                ),
              ),
              onOpenSubscriptions: () {},
            ),
            const SizedBox(height: 4),
            Text(
              'SaaS subscriptions are separate from ISP customer billing.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            FilterChip(
              label: const Text('Expiring within 30 days'),
              selected: _query.upcomingOnly,
              onSelected: _loading
                  ? null
                  : (selected) => _load(
                      query: PlatformSubscriptionsQuery(upcomingOnly: selected),
                    ),
            ),
            const SizedBox(height: 8),
            if (_loading) ...[
              const LinearProgressIndicator(),
              const SizedBox(height: 14),
              const LoadingCards(),
            ] else if (_error != null)
              ServiceState(message: _error!, onRetry: () => _load())
            else if (_page != null) ...[
              _SubscriptionSummary(total: _page!.total),
              if (_page!.rows.isEmpty)
                const ServiceState(
                  message:
                      'No platform subscriptions are available on this page.',
                  empty: true,
                ),
              for (final subscription in _page!.rows)
                _SubscriptionCard(
                  subscription: subscription,
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => PlatformSubscriptionDetailScreen(
                        subscription: subscription,
                      ),
                    ),
                  ),
                ),
              if (_page!.pageCount > 1)
                _SubscriptionPager(
                  page: _page!.page,
                  pageCount: _page!.pageCount,
                  previousEnabled: _page!.hasPrevious && !_loading,
                  nextEnabled: _page!.hasNext && !_loading,
                  onPrevious: () => _load(
                    query: PlatformSubscriptionsQuery(
                      page: _query.page - 1,
                      upcomingOnly: _query.upcomingOnly,
                    ),
                  ),
                  onNext: () => _load(
                    query: PlatformSubscriptionsQuery(
                      page: _query.page + 1,
                      upcomingOnly: _query.upcomingOnly,
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class PlatformSubscriptionDetailScreen extends StatefulWidget {
  const PlatformSubscriptionDetailScreen({
    super.key,
    required this.subscription,
  });

  final PlatformSubscriptionSummary subscription;

  @override
  State<PlatformSubscriptionDetailScreen> createState() =>
      _PlatformSubscriptionDetailScreenState();
}

class _PlatformSubscriptionDetailScreenState
    extends State<PlatformSubscriptionDetailScreen> {
  String? _principal;
  PlatformSubscriptionSummary? _detail;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final principal = platformCatalogPrincipalKey(
      AppScope.of(context).userContext,
    );
    if (principal == _principal) return;
    final identityChanged = _principal != null;
    _principal = principal;
    _detail =
        identityChanged ||
            !canReadPlatformSubscriptions(AppScope.of(context).userContext)
        ? null
        : widget.subscription;
  }

  @override
  Widget build(BuildContext context) {
    if (!canReadPlatformSubscriptions(AppScope.of(context).userContext)) {
      return const ModuleScaffold(
        title: 'Subscription details',
        body: Padding(
          padding: EdgeInsets.all(18),
          child: ServiceState(
            message: 'You do not have permission to view subscriptions.',
          ),
        ),
      );
    }
    final detail = _detail;
    return ModuleScaffold(
      title: 'Subscription details',
      body: detail == null
          ? const Padding(
              padding: EdgeInsets.all(18),
              child: ServiceState(
                message: 'Access changed. Return to the subscription list to reload this record.',
              ),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      children: [
                        const IconBubble(
                          Icons.receipt_long_outlined,
                          color: AppColors.blue,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            detail.tenantName,
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        StatusBadge(
                          _label(detail.status),
                          color: _statusColor(detail.status),
                        ),
                      ],
                    ),
                  ),
                ),
                _SubscriptionDetailCard(
                  title: 'Contract',
                  entries: [
                    ('Plan', detail.planName),
                    ('Billing cycle', _label(detail.billingCycle)),
                    (
                      'Amount',
                      detail.amount == null ? null : _money(detail.amount!),
                    ),
                    (
                      'Payment status',
                      detail.paymentStatus == null
                          ? null
                          : _label(detail.paymentStatus!),
                    ),
                    ('Status', _label(detail.status)),
                  ],
                ),
                _SubscriptionDetailCard(
                  title: 'Dates',
                  entries: [
                    ('Starts', _date(context, detail.startsAt)),
                    ('Expires', _date(context, detail.endsAt)),
                    ('Trial ends', _date(context, detail.trialEndsAt)),
                  ],
                ),
              ],
            ),
    );
  }
}

class _SubscriptionSummary extends StatelessWidget {
  const _SubscriptionSummary({required this.total});
  final int total;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      '$total subscriptions',
      style: const TextStyle(
        fontSize: 12,
        color: AppColors.muted,
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}

class _SubscriptionCard extends StatelessWidget {
  const _SubscriptionCard({required this.subscription, required this.onTap});
  final PlatformSubscriptionSummary subscription;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(bottom: 10),
    child: InkWell(
      borderRadius: BorderRadius.circular(AppRadius.lg),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                IconBubble(
                  Icons.apartment_outlined,
                  color: _statusColor(subscription.status),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        subscription.tenantName,
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                      Text(
                        subscription.planName,
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                StatusBadge(
                  _label(subscription.status),
                  color: _statusColor(subscription.status),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                _DataBadge('Cycle · ${_label(subscription.billingCycle)}'),
                if (subscription.paymentStatus != null)
                  _DataBadge(
                    'Payment · ${_label(subscription.paymentStatus!)}',
                  ),
                if (subscription.amount != null)
                  _DataBadge(_money(subscription.amount!)),
              ],
            ),
            if (subscription.endsAt != null) ...[
              const SizedBox(height: 8),
              Text(
                'Expires ${_date(context, subscription.endsAt)}',
                style: const TextStyle(fontSize: 12, color: AppColors.muted),
              ),
            ],
          ],
        ),
      ),
    ),
  );
}

class _DataBadge extends StatelessWidget {
  const _DataBadge(this.label);
  final String label;

  @override
  Widget build(BuildContext context) =>
      Chip(visualDensity: VisualDensity.compact, label: Text(label));
}

class _SubscriptionPager extends StatelessWidget {
  const _SubscriptionPager({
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

class _SubscriptionDetailCard extends StatelessWidget {
  const _SubscriptionDetailCard({required this.title, required this.entries});
  final String title;
  final List<(String, String?)> entries;

  @override
  Widget build(BuildContext context) {
    final values = entries
        .where((entry) => entry.$2 != null && entry.$2!.isNotEmpty)
        .toList();
    if (values.isEmpty) return const SizedBox.shrink();
    return Card(
      margin: const EdgeInsets.only(top: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            for (final entry in values)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Text(
                        entry.$1,
                        style: const TextStyle(color: AppColors.muted),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Flexible(child: Text(entry.$2!, textAlign: TextAlign.end)),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

String _money(num value) => 'BDT ${value.toStringAsFixed(2)}';

String _date(BuildContext context, DateTime? value) => value == null
    ? ''
    : MaterialLocalizations.of(context).formatMediumDate(value.toLocal());

String _label(String value) => value
    .split('_')
    .map(
      (part) =>
          part.isEmpty ? part : '${part[0].toUpperCase()}${part.substring(1)}',
    )
    .join(' ');

Color _statusColor(String value) => switch (value.toLowerCase()) {
  'active' || 'paid' => AppColors.green,
  'trial' || 'pending' || 'unpaid' || 'overdue' => AppColors.amber,
  'suspended' || 'cancelled' || 'expired' || 'waived' => AppColors.red,
  _ => AppColors.blue,
};
