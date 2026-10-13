import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/localization/app_strings.dart';
import '../../core/models/isp_due.dart';
import '../../core/models/isp_record_payment.dart';
import '../../core/models/tenant.dart';
import '../../core/services/app_state.dart';
import '../../core/services/portal_service.dart';
import '../../core/widgets/async_panel.dart';
import '../../core/widgets/components.dart';
import '../../navigation/module_scaffold.dart';
import '../../navigation/route_guard.dart';
import '../billing/isp_invoice_detail_screen.dart';
import '../customers/customer_detail_screen.dart';
import '../customers/customer_status_style.dart';
import '../payments/isp_payments_screen.dart';
import '../payments/record_payment_screen.dart';
import 'due_status_style.dart';

/// Tenant-scoped due / overdue collections workspace of the ISP workspace.
///
/// It answers the operational questions — who owes money, how much is
/// outstanding, which accounts are overdue and for how long — using the
/// centralized billing rules (`IspInvoiceStatus` / `IspDueItem`), never
/// widget-side money or date maths.
///
/// Search and due-date filters are pushed down to the service layer
/// (server-side); rows arrive in bounded pages of [IspDueQuery.pageSize].
/// The KPI card always reports the LOADED (shown) rows — never a
/// whole-tenant total — because PostgREST cannot express "still owes
/// something", so an exact backend total would be an approximation. The
/// shell's route guard (role + `billing.view` + `billing` feature) stays
/// authoritative for access.
class IspDueScreen extends StatefulWidget {
  const IspDueScreen({super.key});

  @override
  State<IspDueScreen> createState() => _IspDueScreenState();
}

class _IspDueScreenState extends State<IspDueScreen> {
  final _searchController = TextEditingController();
  final _scrollController = ScrollController();
  Timer? _debounce;
  bool _started = false;
  int _revision = 0;
  bool _loadingMore = false;
  String? _loadMoreError;
  String _search = '';
  IspDueFilter _filter = IspDueFilter.all;
  List<IspDueItem> _items = const [];
  bool _hasMore = false;
  late Future<IspDuePage> _future;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _searchController.addListener(_onSearchInput);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The first build may legally depend on AppScope; later rebuilds must
    // never restart the load (this module lives in a shell IndexedStack).
    final revision = AppScope.of(context).financialRevision;
    if (!_started) {
      _started = true;
      _revision = revision;
      _future = _track(AppScope.of(context).loadIspDues(_query));
    } else if (revision != _revision) {
      // A payment was recorded elsewhere: AppState dropped its financial
      // caches, so re-fetch this workspace instead of keeping stale dues.
      _revision = revision;
      _loadMoreError = null;
      _future = _track(
        AppScope.of(context).loadIspDues(_query, refresh: true),
      );
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  IspDueQuery get _query =>
      IspDueQuery(search: _search, filter: _filter);

  bool get _hasSearch => _search.isNotEmpty;

  /// Applies a first-page result to the visible list once it resolves. The
  /// wrapped future is what [FutureBuilder] watches, so refresh, retry and
  /// search all flow through one state path.
  Future<IspDuePage> _track(Future<IspDuePage> source) {
    final tracked = source.then((page) {
      if (!mounted) return page;
      setState(() {
        _items = page.items;
        _hasMore = page.hasMore;
        _loadingMore = false;
      });
      return page;
    });
    // Loads start from event handlers, so the future can fail before the
    // FutureBuilder subscribes on the next frame. ignore() marks the error
    // handled for the zone without hiding it from that later subscriber.
    tracked.ignore();
    return tracked;
  }

  Future<IspDuePage> _reload() {
    final state = AppScope.of(context);
    final next = _track(state.loadIspDues(_query, refresh: true));
    setState(() {
      _loadMoreError = null;
      _future = next;
    });
    return next;
  }

  Future<void> _refresh() async {
    _debounce?.cancel();
    try {
      await _reload();
    } catch (_) {
      // The FutureBuilder renders the retry state for the same failure.
    }
  }

  void _onSearchInput() {
    if (mounted) setState(() {}); // shows/clears the search suffix button
  }

  void _onSearchChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      if (!mounted || value.trim() == _search) return;
      setState(() => _search = value.trim());
      _reload();
    });
  }

  void _submitSearch() {
    _debounce?.cancel();
    final value = _searchController.text.trim();
    if (value == _search) return;
    setState(() => _search = value);
    _reload();
  }

  void _clearSearch() {
    _debounce?.cancel();
    _searchController.clear();
    if (_search.isEmpty) return;
    setState(() => _search = '');
    _reload();
  }

  void _selectFilter(IspDueFilter value) {
    if (value == _filter) return;
    setState(() => _filter = value);
    _reload();
  }

  void _onScroll() {
    if (!_hasMore || _loadingMore) return;
    final position = _scrollController.position;
    if (position.pixels >= position.maxScrollExtent - 300) _loadMore();
  }

  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore) return;
    final state = AppScope.of(context);
    setState(() {
      _loadingMore = true;
      _loadMoreError = null;
    });
    try {
      final page = await state.loadIspDues(
        IspDueQuery(
          search: _search,
          filter: _filter,
          offset: _items.length,
        ),
      );
      if (!mounted) return;
      // Deduplicate by invoice id so a shifting backend can never show a
      // due row twice.
      final seen = {for (final item in _items) item.invoiceId};
      setState(() {
        _items = [
          ..._items,
          for (final item in page.items)
            if (!seen.contains(item.invoiceId)) item,
        ];
        _hasMore = page.hasMore;
        _loadingMore = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadingMore = false;
        _loadMoreError = _errorMessage(error);
      });
    }
  }

  String _errorMessage(Object error) => error is PortalFailure
      ? error.message
      : error is ServiceUnavailable
      ? 'Your ISP has not connected this service yet. Please try again later.'
      : 'Unable to load data. Please try again.';

  /// Delegates to the central [RouteGuard] — never a screen-level check —
  /// so a link appears exactly when its route would be admitted.
  bool _canOpen(String routeId) => RouteGuard.decideById(
    AppScope.of(context).userContext,
    routeId,
  ).allowed;

  /// Mirrors the record-payment access policy: the button appears exactly
  /// when [RecordPaymentScreen] would be admitted (role + tenant +
  /// `payments.create` + `payments` feature). The service re-checks the
  /// same policy before any write — this is visibility, not the boundary.
  bool get _canRecord =>
      RecordPaymentAccess.canRecord(AppScope.of(context).userContext);

  /// Empty states are filter-specific: "no dues" is good news, "no
  /// overdue" only answers the overdue question, and a search or another
  /// filter reports no matches.
  String get _emptyMessage {
    if (_hasSearch) return 'No due items match your search.';
    return switch (_filter) {
      IspDueFilter.all => 'No outstanding dues right now.',
      IspDueFilter.overdue => 'No overdue accounts right now.',
      _ => 'No due items match the selected filter.',
    };
  }

  @override
  Widget build(BuildContext context) {
    // Root module header: ONE header system inside the shell (no second
    // AppBar under the brand header) — a classic AppBar with back
    // navigation when this screen is pushed as a detail route.
    return ModuleScaffold(
      title: 'Due & Overdue',
      actions: [
        IconButton(
          tooltip: AppStrings.text(context, 'Refresh'),
          icon: const Icon(Icons.refresh, size: 22),
          onPressed: _reload,
        ),
      ],
      body: Column(
        children: [
          _buildSearchField(context),
          _buildFilters(context),
          if (_items.isNotEmpty) _buildSummary(context),
          _buildCountLine(context),
          Expanded(child: _buildResults(context)),
        ],
      ),
    );
  }

  Widget _buildSearchField(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(18, 12, 18, 4),
    child: TextField(
      controller: _searchController,
      onChanged: _onSearchChanged,
      onSubmitted: (_) => _submitSearch(),
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: AppStrings.text(
          context,
          'Search customer, phone or invoice ID',
        ),
        prefixIcon: const Icon(Icons.search, size: 20),
        suffixIcon: _searchController.text.isEmpty
            ? null
            : IconButton(
                tooltip: AppStrings.text(context, 'Clear'),
                icon: const Icon(Icons.clear, size: 18),
                onPressed: _clearSearch,
              ),
        isDense: true,
      ),
    ),
  );

  Widget _buildFilters(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(18, 6, 18, 4),
    child: Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        for (final filter in IspDueFilter.values)
          ChoiceChip(
            label: Text(AppStrings.text(context, filter.label)),
            // Compact label keeps the filter row to a couple of lines on
            // a 320 px phone, leaving room for the workspace itself.
            labelStyle: const TextStyle(fontSize: 12),
            selected: _filter == filter,
            onSelected: (_) => _selectFilter(filter),
            visualDensity: VisualDensity.compact,
          ),
      ],
    ),
  );

  /// KPIs of the rows currently loaded — explicitly NOT an all-time or
  /// whole-tenant aggregate. The caption states the scope, so a partial
  /// page can never be read as a global total.
  Widget _buildSummary(BuildContext context) {
    final summary = IspDueSummary.of(_items);
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 4, 18, 0),
      child: InfoCard(
        padding: 12,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    AppStrings.text(context, 'Due Summary'),
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                Text(
                  AppStrings.text(context, 'Scope: shown results'),
                  style: const TextStyle(fontSize: 11, color: AppColors.muted),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 14,
              runSpacing: 8,
              children: [
                _metric(
                  context,
                  'Outstanding due',
                  summary.outstanding,
                  summary.outstanding > 0 ? AppColors.red : AppColors.green,
                ),
                _metric(
                  context,
                  'Overdue amount',
                  summary.overdueAmount,
                  summary.overdueAmount > 0 ? AppColors.red : AppColors.navy,
                ),
                _metric(
                  context,
                  'Due today amount',
                  summary.dueTodayAmount,
                  AppColors.amber,
                ),
                _metric(
                  context,
                  '7+ days overdue',
                  summary.over7Amount,
                  summary.over7Amount > 0 ? AppColors.red : AppColors.navy,
                ),
                _metric(
                  context,
                  '30+ days overdue',
                  summary.over30Amount,
                  summary.over30Amount > 0 ? AppColors.red : AppColors.navy,
                ),
                _metric(
                  context,
                  'Customers with due',
                  summary.customersWithDue,
                  AppColors.navy,
                  asCount: true,
                ),
                _metric(
                  context,
                  'Overdue customers',
                  summary.overdueCustomers,
                  summary.overdueCustomers > 0
                      ? AppColors.red
                      : AppColors.navy,
                  asCount: true,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _metric(
    BuildContext context,
    String label,
    num value,
    Color color, {
    bool asCount = false,
  }) => SizedBox(
    width: 120,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          AppStrings.text(context, label),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 11, color: AppColors.muted),
        ),
        Text(
          asCount ? '$value' : money(value),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: color,
          ),
        ),
      ],
    ),
  );

  /// Count of the rows currently shown. No backend total is claimed:
  /// PostgREST cannot express "still owes something", so an exact count
  /// would be an approximation of the refine (documented limitation).
  Widget _buildCountLine(BuildContext context) {
    final count = _items.length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Text(
          count == 1 ? 'Showing 1 due invoice' : 'Showing $count due invoices',
          style: const TextStyle(fontSize: 12, color: AppColors.muted),
        ),
      ),
    );
  }

  Widget _buildResults(BuildContext context) => RefreshIndicator(
    onRefresh: _refresh,
    child: FutureBuilder<IspDuePage>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return _scrollable(
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: const LoadingCards(),
            ),
          );
        }
        if (snapshot.hasError) {
          return _scrollable(
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: ServiceState(
                message: _errorMessage(snapshot.error!),
                onRetry: _reload,
              ),
            ),
          );
        }
        if (_items.isEmpty) {
          return _scrollable(
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: ServiceState(
                message: _emptyMessage,
                onRetry: _reload,
                empty: true,
              ),
            ),
          );
        }
        final footer = _hasMore || _loadingMore || _loadMoreError != null;
        return ListView.separated(
          controller: _scrollController,
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(18, 2, 18, 18),
          itemCount: _items.length + (footer ? 1 : 0),
          separatorBuilder: (_, _) => const Divider(height: 1),
          itemBuilder: (context, index) {
            if (index >= _items.length) return _buildFooter(context);
            return _buildDueRow(context, _items[index]);
          },
        );
      },
    ),
  );

  /// Scrollable wrapper so loading/error/empty states still allow the
  /// pull-to-refresh gesture.
  Widget _scrollable(Widget child) => SingleChildScrollView(
    physics: const AlwaysScrollableScrollPhysics(),
    padding: const EdgeInsets.symmetric(horizontal: 18),
    child: child,
  );

  Widget _buildFooter(BuildContext context) {
    if (_loadMoreError != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Column(
          children: [
            Text(
              _loadMoreError!,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 12, color: AppColors.red),
            ),
            TextButton(
              onPressed: _loadMore,
              child: Text(AppStrings.text(context, 'Retry')),
            ),
          ],
        ),
      );
    }
    if (_loadingMore) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 16),
        child: Center(
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2.5),
          ),
        ),
      );
    }
    return Center(
      child: TextButton(
        onPressed: _loadMore,
        child: Text(AppStrings.text(context, 'Load more')),
      ),
    );
  }

  Widget _buildDueRow(BuildContext context, IspDueItem item) {
    final bucket = item.bucket();
    final style = dueStatusStyle(bucket);
    final customerStyle = item.customerStatus == null
        ? null
        : customerStatusStyle(item.customerStatus!);
    final title = (item.customerName?.isNotEmpty ?? false)
        ? item.customerName!
        : 'Customer ${_shortId(item.customerId)}';
    final subtitle = [
      if (item.customerPhone != null) item.customerPhone!,
      if (item.packageName != null) item.packageName!,
      if (customerStyle != null) customerStyle.$1,
    ].join(' • ');
    final meta = [
      'Inv ${_shortId(item.invoiceId)}',
      item.dueDate != null
          ? 'Due ${dateLabel(item.dueDate!)}'
          : 'No due date',
    ].join(' • ');
    final days = item.daysOverdue;
    return InkWell(
      // The item IS an invoice: the row opens the existing invoice detail
      // (billing.view is already required to be here).
      onTap: () => openPage(
        context,
        IspInvoiceDetailScreen(invoiceId: item.invoiceId),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const IconBubble(Icons.account_balance_wallet_outlined),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (subtitle.isNotEmpty) ...[
                        const SizedBox(height: 3),
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: AppColors.muted,
                          ),
                        ),
                      ],
                      const SizedBox(height: 2),
                      Text(
                        meta,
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
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    StatusBadge(style.$1, color: style.$2),
                    const SizedBox(height: 4),
                    Text(
                      money(item.remainingDue),
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        // Severity-colored amount: amber for due today, red
                        // only when actually overdue, neutral otherwise.
                        color: switch (bucket) {
                          IspDueBucket.dueToday => AppColors.amber,
                          IspDueBucket.overdue1to6 ||
                          IspDueBucket.overdue7to29 ||
                          IspDueBucket.overdue30plus => AppColors.red,
                          _ => AppColors.navy,
                        },
                      ),
                    ),
                    if (days != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        '$days day${days == 1 ? '' : 's'} overdue',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: AppColors.red,
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
            // Links to the existing real screens only — every button is
            // gated by the central route guard, so no dead or
            // unauthorized actions can appear here.
            Wrap(
              spacing: 4,
              children: [
                if (_canRecord)
                  TextButton.icon(
                    onPressed: () => openPage(
                      context,
                      RecordPaymentScreen(invoiceId: item.invoiceId),
                    ),
                    icon: const Icon(Icons.add_card_outlined, size: 16),
                    label: Text(
                      AppStrings.text(context, 'Record payment'),
                      style: const TextStyle(fontSize: 12.5),
                    ),
                  ),
                if (_canOpen('tenant.customers'))
                  TextButton.icon(
                    onPressed: () => openPage(
                      context,
                      CustomerDetailScreen(customerId: item.customerId),
                    ),
                    icon: const Icon(Icons.person_outline, size: 16),
                    label: Text(
                      AppStrings.text(context, 'Customer'),
                      style: const TextStyle(fontSize: 12.5),
                    ),
                  ),
                if (_canOpen('tenant.payments'))
                  TextButton.icon(
                    onPressed: () => openPage(
                      context,
                      IspPaymentsScreen(
                        customerId: item.customerId,
                        customerName: item.customerName,
                      ),
                    ),
                    icon: const Icon(Icons.payments_outlined, size: 16),
                    label: Text(
                      AppStrings.text(context, 'Payments'),
                      style: const TextStyle(fontSize: 12.5),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  String _shortId(String id) =>
      id.length > 12 ? '${id.substring(0, 12)}…' : id;
}
