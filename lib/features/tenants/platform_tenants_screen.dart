import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/localization/app_strings.dart';
import '../../core/models/platform_tenants.dart';
import '../../core/models/tenant.dart';
import '../../core/models/user_context.dart';
import '../../core/services/app_state.dart';
import '../../core/widgets/async_panel.dart';
import '../../core/widgets/components.dart';
import '../../navigation/module_scaffold.dart';

bool canReadPlatformTenants(UserContext? context) {
  if (context == null || !context.isResolved) return false;
  if (context.role == AppRole.superAdmin) return true;
  return context.role == AppRole.superAdminEmployee && context.can('tenants');
}

String? _platformTenantContextKey(UserContext? value) {
  if (value == null) return null;
  final grants = value.permissions.toList()..sort();
  return '${value.userId}|${value.role.value}|${grants.join(',')}';
}

class PlatformTenantsScreen extends StatefulWidget {
  const PlatformTenantsScreen({super.key});

  @override
  State<PlatformTenantsScreen> createState() => _PlatformTenantsScreenState();
}

class _PlatformTenantsScreenState extends State<PlatformTenantsScreen> {
  final _searchController = TextEditingController();
  Timer? _searchTimer;
  PlatformTenantPage? _page;
  PlatformTenantQuery _query = const PlatformTenantQuery();
  String? _error;
  String? _principal;
  bool _loading = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final contextValue = AppScope.of(context).userContext;
    final principal = _platformTenantContextKey(contextValue);
    if (principal == _principal) return;
    _principal = principal;
    _page = null;
    _error = null;
    _query = const PlatformTenantQuery();
    _searchController.clear();
    if (canReadPlatformTenants(contextValue)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _principal == principal) _load();
      });
    }
  }

  @override
  void dispose() {
    _searchTimer?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _load({PlatformTenantQuery? query}) async {
    final state = AppScope.of(context);
    final requested = query ?? _query;
    if (!canReadPlatformTenants(state.userContext)) {
      setState(() {
        _page = null;
        _error = 'You do not have permission to view ISP companies.';
        _loading = false;
      });
      return;
    }
    final key = _platformTenantContextKey(state.userContext);
    setState(() {
      _query = requested;
      _page = null;
      _error = null;
      _loading = true;
    });
    try {
      final result = await state.service.loadPlatformTenants(requested);
      if (!mounted ||
          key != _platformTenantContextKey(AppScope.of(context).userContext)) {
        return;
      }
      setState(() {
        _page = result;
        _loading = false;
      });
    } catch (error) {
      if (!mounted ||
          key != _platformTenantContextKey(AppScope.of(context).userContext)) {
        return;
      }
      setState(() {
        _page = null;
        _error = error is PortalFailure
            ? error.message
            : 'ISP companies could not be loaded. Retry.';
        _loading = false;
      });
    }
  }

  void _searchChanged(String value) {
    _searchTimer?.cancel();
    _searchTimer = Timer(const Duration(milliseconds: 350), () {
      if (!mounted) return;
      _load(
        query: PlatformTenantQuery(search: value, status: _query.status),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    if (!canReadPlatformTenants(state.userContext)) {
      return const ModuleScaffold(
        title: 'ISPs / Tenants',
        body: Padding(
          padding: EdgeInsets.all(18),
          child: ServiceState(
            message: 'You do not have permission to view ISP companies.',
          ),
        ),
      );
    }

    return ModuleScaffold(
      title: 'ISPs / Tenants',
      subtitle: 'Read-only company directory',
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
            TextField(
              controller: _searchController,
              textInputAction: TextInputAction.search,
              onChanged: _searchChanged,
              onSubmitted: (value) {
                _searchTimer?.cancel();
                _load(
                  query: PlatformTenantQuery(
                    search: value,
                    status: _query.status,
                  ),
                );
              },
              decoration: InputDecoration(
                labelText: AppStrings.text(context, 'Search'),
                hintText: 'Company, tenant code, or contact email',
                prefixIcon: const Icon(Icons.search),
                suffixIcon: _searchController.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear search',
                        onPressed: () {
                          _searchController.clear();
                          _searchChanged('');
                        },
                        icon: const Icon(Icons.close),
                      ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                ),
              ),
            ),
            const SizedBox(height: 10),
            DropdownButtonFormField<String>(
              initialValue: _query.status,
              decoration: InputDecoration(
                labelText: AppStrings.text(context, 'Status'),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(AppRadius.lg),
                ),
              ),
              items: [
                const DropdownMenuItem(
                  value: null,
                  child: Text('All statuses'),
                ),
                for (final status in platformTenantStatuses)
                  DropdownMenuItem(
                    value: status,
                    child: Text(_statusLabel(status)),
                  ),
              ],
              onChanged: (status) => _load(
                query: PlatformTenantQuery(
                  search: _query.search,
                  status: status,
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
            else if (_page != null && _page!.rows.isEmpty)
              const ServiceState(
                message: 'No ISP companies match these filters.',
                empty: true,
              )
            else if (_page != null) ...[
              _PageSummary(page: _page!),
              for (final tenant in _page!.rows)
                _TenantCard(
                  tenant: tenant,
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          PlatformTenantDetailScreen(tenantId: tenant.id),
                    ),
                  ),
                ),
              if (_page!.pageCount > 1) ...[
                const SizedBox(height: 4),
                Row(
                  children: [
                    IconButton(
                      tooltip: 'Previous page',
                      onPressed: _page!.hasPrevious && !_loading
                          ? () => _load(
                              query: PlatformTenantQuery(
                                search: _query.search,
                                status: _query.status,
                                page: _query.page - 1,
                              ),
                            )
                          : null,
                      icon: const Icon(Icons.chevron_left),
                    ),
                    Expanded(
                      child: Text(
                        'Page ${_page!.page} of ${_page!.pageCount}',
                        textAlign: TextAlign.center,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Next page',
                      onPressed: _page!.hasNext && !_loading
                          ? () => _load(
                              query: PlatformTenantQuery(
                                search: _query.search,
                                status: _query.status,
                                page: _query.page + 1,
                              ),
                            )
                          : null,
                      icon: const Icon(Icons.chevron_right),
                    ),
                  ],
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

class _PageSummary extends StatelessWidget {
  const _PageSummary({required this.page});
  final PlatformTenantPage page;

  @override
  Widget build(BuildContext context) {
    final start = page.total == 0
        ? 0
        : (page.page - 1) * platformTenantPageSize + 1;
    final end = (start + page.rows.length - 1).clamp(0, page.total);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Text(
        'Showing $start–$end of ${page.total} matching ISPs',
        style: const TextStyle(color: AppColors.muted, fontSize: 12),
      ),
    );
  }
}

class _TenantCard extends StatelessWidget {
  const _TenantCard({required this.tenant, required this.onTap});
  final PlatformTenantSummary tenant;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(bottom: 10),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppRadius.lg),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            IconBubble(
              Icons.apartment_outlined,
              color: _statusColor(tenant.status),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tenant.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      color: AppColors.navy,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    tenant.slug,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.muted,
                    ),
                  ),
                  if (tenant.email != null || tenant.phone != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      tenant.email ?? tenant.phone!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12),
                    ),
                  ],
                  const SizedBox(height: 7),
                  Wrap(
                    spacing: 6,
                    runSpacing: 5,
                    children: [
                      StatusBadge(
                        _statusLabel(tenant.status),
                        color: _statusColor(tenant.status),
                      ),
                      if (tenant.subscriptionStatus != null)
                        StatusBadge(
                          'Subscription ${_statusLabel(tenant.subscriptionStatus!)}',
                          color: _statusColor(tenant.subscriptionStatus!),
                        ),
                      if (tenant.planName != null)
                        StatusBadge(tenant.planName!, color: AppColors.purple),
                    ],
                  ),
                  if (tenant.createdAt != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      'Registered ${MaterialLocalizations.of(context).formatMediumDate(tenant.createdAt!.toLocal())}',
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppColors.muted,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 5),
            const Icon(Icons.chevron_right, color: AppColors.muted),
          ],
        ),
      ),
    ),
  );
}

class PlatformTenantDetailScreen extends StatefulWidget {
  const PlatformTenantDetailScreen({super.key, required this.tenantId});
  final String tenantId;

  @override
  State<PlatformTenantDetailScreen> createState() =>
      _PlatformTenantDetailScreenState();
}

class _PlatformTenantDetailScreenState
    extends State<PlatformTenantDetailScreen> {
  PlatformTenantDetail? _detail;
  String? _error;
  String? _principal;
  bool _loading = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final userContext = AppScope.of(context).userContext;
    final principal = _platformTenantContextKey(userContext);
    if (principal == _principal) return;
    _principal = principal;
    _detail = null;
    _error = null;
    if (canReadPlatformTenants(userContext)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _principal == principal) _load();
      });
    }
  }

  Future<void> _load() async {
    final state = AppScope.of(context);
    if (!canReadPlatformTenants(state.userContext)) return;
    final principal = _platformTenantContextKey(state.userContext);
    setState(() {
      _detail = null;
      _error = null;
      _loading = true;
    });
    try {
      final result = await state.service.loadPlatformTenantDetail(
        widget.tenantId,
      );
      if (!mounted ||
          principal !=
              _platformTenantContextKey(AppScope.of(context).userContext)) {
        return;
      }
      setState(() {
        _detail = result;
        _loading = false;
        if (result == null) _error = 'Tenant was not found.';
      });
    } catch (error) {
      if (!mounted ||
          principal !=
              _platformTenantContextKey(AppScope.of(context).userContext)) {
        return;
      }
      setState(() {
        _detail = null;
        _error = error is PortalFailure
            ? error.message
            : 'Tenant details could not be loaded. Retry.';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!canReadPlatformTenants(AppScope.of(context).userContext)) {
      return const ModuleScaffold(
        title: 'Tenant details',
        body: Padding(
          padding: EdgeInsets.all(18),
          child: ServiceState(
            message: 'You do not have permission to view tenant details.',
          ),
        ),
      );
    }
    return ModuleScaffold(
      title: _detail?.name ?? 'Tenant details',
      actions: [
        IconButton(
          tooltip: AppStrings.text(context, 'Refresh'),
          onPressed: _loading ? null : _load,
          icon: const Icon(Icons.refresh, size: 22),
        ),
      ],
      body: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          if (_loading) ...[
            const LinearProgressIndicator(),
            const SizedBox(height: 14),
            const LoadingCards(),
          ] else if (_error != null)
            ServiceState(message: _error!, onRetry: _load)
          else if (_detail != null) ...[
            _DetailIdentity(detail: _detail!),
            _ReadOnlySection(
              title: 'Company profile',
              values: [
                ('Company name', _detail!.name),
                ('Business name', _detail!.businessName),
                ('Tenant code', _detail!.slug),
                ('Registration date', _dateLabel(context, _detail!.createdAt)),
              ],
            ),
            _ReadOnlySection(
              title: 'Contact details',
              values: [
                ('Email', _detail!.email),
                ('Phone', _detail!.phone),
                ('Address', _detail!.address),
                ('City', _detail!.city),
                ('Country', _detail!.country),
              ],
            ),
            _ReadOnlySection(
              title: 'Plan information',
              values: [
                ('Current plan', _detail!.planName),
                ('Plan status', _detail!.planStatus),
                ('Monthly price', _moneyLabel(_detail!.monthlyPrice)),
                ('Yearly price', _moneyLabel(_detail!.yearlyPrice)),
                ('Trial ends', _dateLabel(context, _detail!.trialEndsAt)),
                (
                  'Subscription starts',
                  _dateLabel(context, _detail!.subscriptionStartsAt),
                ),
                (
                  'Subscription ends',
                  _dateLabel(context, _detail!.subscriptionEndsAt),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _DetailIdentity extends StatelessWidget {
  const _DetailIdentity({required this.detail});
  final PlatformTenantDetail detail;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Row(
        children: [
          IconBubble(
            Icons.apartment_outlined,
            color: _statusColor(detail.status),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  detail.name,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 8),
                StatusBadge(
                  _statusLabel(detail.status),
                  color: _statusColor(detail.status),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class _ReadOnlySection extends StatelessWidget {
  const _ReadOnlySection({required this.title, required this.values});
  final String title;
  final List<(String, String?)> values;

  @override
  Widget build(BuildContext context) {
    final available = values
        .where((entry) => entry.$2 != null && entry.$2!.isNotEmpty)
        .toList();
    if (available.isEmpty) return const SizedBox.shrink();
    return Card(
      margin: const EdgeInsets.only(top: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            for (final entry in available)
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

String _dateLabel(BuildContext context, DateTime? value) => value == null
    ? ''
    : MaterialLocalizations.of(context).formatMediumDate(value.toLocal());

String _moneyLabel(num? value) => value == null ? '' : 'BDT $value';

String _statusLabel(String value) => value
    .split('_')
    .map(
      (word) =>
          word.isEmpty ? word : '${word[0].toUpperCase()}${word.substring(1)}',
    )
    .join(' ');

Color _statusColor(String value) => switch (value.toLowerCase()) {
  'active' || 'paid' => AppColors.green,
  'trial' || 'pending' || 'overdue' => AppColors.amber,
  'suspended' || 'cancelled' || 'expired' || 'inactive' => AppColors.red,
  _ => AppColors.blue,
};
