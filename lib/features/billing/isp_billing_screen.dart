import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/localization/app_strings.dart';
import '../../core/models/isp_billing.dart';
import '../../core/models/tenant.dart';
import '../../core/services/app_state.dart';
import '../../core/services/portal_service.dart';
import '../../core/widgets/async_panel.dart';
import '../../core/widgets/components.dart';
import '../../navigation/module_scaffold.dart';
import 'invoice_status_style.dart';
import 'isp_invoice_detail_screen.dart';

/// Tenant-scoped billing & invoices list of the ISP workspace.
///
/// Search, status and due-date filters are pushed down to the service layer
/// (server-side); rows arrive in bounded pages of
/// [IspInvoiceQuery.pageSize] with an exact backend count. The summary
/// card always reports the LOADED (shown) rows — never an all-time total —
/// so pagination can never dress a partial page up as a whole-tenant
/// aggregate. The shell's route guard (role + `billing.view` + `billing`
/// feature) stays authoritative for access.
///
/// An optional customer scope (from a customer's detail) narrows every
/// query until its chip is dismissed.
class IspBillingScreen extends StatefulWidget {
  const IspBillingScreen({super.key, this.customerId, this.customerName});

  /// When set, the list starts scoped to this one customer (the
  /// customer → billing link). Dismissing the chip returns to all
  /// invoices of the tenant.
  final String? customerId;
  final String? customerName;

  @override
  State<IspBillingScreen> createState() => _IspBillingScreenState();
}

class _IspBillingScreenState extends State<IspBillingScreen> {
  final _searchController = TextEditingController();
  final _scrollController = ScrollController();
  Timer? _debounce;
  bool _started = false;
  int _revision = 0;
  bool _loadingMore = false;
  String? _loadMoreError;
  String _search = '';
  IspInvoiceFilter _filter = IspInvoiceFilter.all;
  late bool _customerActive;
  List<IspInvoice> _items = const [];
  int _total = -1;
  bool _hasMore = false;
  late Future<IspInvoicePage> _future;

  @override
  void initState() {
    super.initState();
    _customerActive = widget.customerId != null;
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
      _future = _track(AppScope.of(context).loadIspInvoices(_query));
    } else if (revision != _revision) {
      // A payment was recorded elsewhere: AppState dropped its financial
      // caches, so re-fetch this list instead of keeping the stale page.
      _revision = revision;
      _loadMoreError = null;
      _future = _track(
        AppScope.of(context).loadIspInvoices(_query, refresh: true),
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

  IspInvoiceQuery get _query => IspInvoiceQuery(
    search: _search,
    filter: _filter,
    customerId: _customerActive ? widget.customerId : null,
  );

  bool get _hasSearchOrFilter =>
      _search.isNotEmpty || _filter != IspInvoiceFilter.all || _customerActive;

  /// Applies a first-page result to the visible list once it resolves. The
  /// wrapped future is what [FutureBuilder] watches, so refresh, retry and
  /// search all flow through one state path.
  Future<IspInvoicePage> _track(Future<IspInvoicePage> source) {
    final tracked = source.then((page) {
      if (!mounted) return page;
      setState(() {
        _items = page.invoices;
        if (page.total >= 0) _total = page.total;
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

  Future<IspInvoicePage> _reload() {
    final state = AppScope.of(context);
    final next = _track(state.loadIspInvoices(_query, refresh: true));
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

  void _selectFilter(IspInvoiceFilter value) {
    if (value == _filter) return;
    setState(() => _filter = value);
    _reload();
  }

  void _clearCustomerFilter() {
    if (!_customerActive) return;
    setState(() => _customerActive = false);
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
      final page = await state.loadIspInvoices(
        IspInvoiceQuery(
          search: _search,
          filter: _filter,
          customerId: _customerActive ? widget.customerId : null,
          offset: _items.length,
        ),
      );
      if (!mounted) return;
      // Deduplicate by id so a shifting backend can never show a row twice.
      final seen = {for (final invoice in _items) invoice.id};
      setState(() {
        _items = [
          ..._items,
          for (final invoice in page.invoices)
            if (!seen.contains(invoice.id)) invoice,
        ];
        if (page.total >= 0) _total = page.total;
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

  @override
  Widget build(BuildContext context) {
    // Root module header: ONE header system inside the shell (no second
    // AppBar under the brand header) — a classic AppBar with back
    // navigation when this screen is pushed as a detail route.
    return ModuleScaffold(
      title: 'Billing & Invoices',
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
        if (_customerActive && widget.customerId != null)
          Chip(
            visualDensity: VisualDensity.compact,
            label: Text(
              AppStrings.text(
                context,
                'Customer: ${widget.customerName ?? _shortId(widget.customerId!)}',
              ),
              style: const TextStyle(fontSize: 12),
            ),
            onDeleted: _clearCustomerFilter,
          ),
        for (final filter in IspInvoiceFilter.values)
          ChoiceChip(
            label: Text(AppStrings.text(context, filter.label)),
            selected: _filter == filter,
            onSelected: (_) => _selectFilter(filter),
            visualDensity: VisualDensity.compact,
          ),
      ],
    ),
  );

  /// Sums of the rows currently loaded — explicitly NOT an all-time or
  /// whole-tenant aggregate. The caption states the scope, so a partial
  /// page can never be read as a global total.
  Widget _buildSummary(BuildContext context) {
    final summary = IspBillingSummary.of(_items);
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
                    AppStrings.text(context, 'Billing Summary'),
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
                _metric(context, 'Billed', summary.billed, AppColors.navy),
                _metric(
                  context,
                  'Collected',
                  summary.collected,
                  AppColors.green,
                ),
                _metric(
                  context,
                  'Outstanding',
                  summary.outstanding,
                  summary.outstanding > 0 ? AppColors.red : AppColors.navy,
                ),
                _metric(
                  context,
                  'Overdue',
                  summary.overdueAmount,
                  summary.overdueAmount > 0 ? AppColors.red : AppColors.navy,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _metric(BuildContext context, String label, num value, Color color) =>
      SizedBox(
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
              money(value),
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

  Widget _buildCountLine(BuildContext context) {
    final count = _total >= 0 ? _total : _items.length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Text(
          count == 1 ? '1 invoice' : '$count invoices',
          style: const TextStyle(fontSize: 12, color: AppColors.muted),
        ),
      ),
    );
  }

  Widget _buildResults(BuildContext context) => RefreshIndicator(
    onRefresh: _refresh,
    child: FutureBuilder<IspInvoicePage>(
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
                message: _hasSearchOrFilter
                    ? 'No invoices match your search.'
                    : 'No invoices yet. They appear here as soon as your ISP '
                          'issues them.',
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
            return _buildInvoiceRow(context, _items[index]);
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

  Widget _buildInvoiceRow(BuildContext context, IspInvoice invoice) {
    final style = invoiceStatusStyle(invoice.statusLabel());
    final title = invoice.customerName ?? 'Invoice ${_shortId(invoice.id)}';
    final subtitle = [
      if (invoice.billingMonth != null) dateLabel(invoice.billingMonth!),
      if (invoice.customerPhone != null) invoice.customerPhone!,
    ].join(' • ');
    final meta = [
      if (invoice.dueDate != null) 'Due ${dateLabel(invoice.dueDate!)}',
      _shortId(invoice.id),
    ].join(' • ');
    return InkWell(
      onTap: () =>
          openPage(context, IspInvoiceDetailScreen(invoiceId: invoice.id)),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            IconBubble(Icons.receipt_long, color: style.$2),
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
                  money(invoice.amount),
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Due ${money(invoice.remaining)}',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: invoice.remaining > 0
                        ? FontWeight.w700
                        : FontWeight.w400,
                    color: invoice.remaining > 0
                        ? AppColors.red
                        : AppColors.muted,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  String _shortId(String id) => id.length > 12 ? '${id.substring(0, 12)}…' : id;
}
