import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/localization/app_strings.dart';
import '../../core/models/isp_customer_mutations.dart';
import '../../core/models/isp_customers.dart';
import '../../core/models/models.dart';
import '../../core/models/tenant.dart';
import '../../core/services/app_state.dart';
import '../../core/services/portal_service.dart';
import '../../core/widgets/async_panel.dart';
import '../../core/widgets/components.dart';
import '../../navigation/module_scaffold.dart';
import 'customer_detail_screen.dart';
import 'customer_form_screen.dart';
import 'customer_status_style.dart';

/// Tenant-scoped customer management list of the ISP workspace.
///
/// Search, status and package filters are pushed down to the service layer
/// (server-side); rows arrive in bounded pages of
/// [IspCustomerQuery.pageSize] with an exact backend count. The screen owns
/// only its filter/page state — no new state framework — and the shell's
/// route guard (role + `customers.view` + `customers` feature) stays
/// authoritative for access.
class IspCustomersScreen extends StatefulWidget {
  const IspCustomersScreen({super.key});

  @override
  State<IspCustomersScreen> createState() => _IspCustomersScreenState();
}

class _IspCustomersScreenState extends State<IspCustomersScreen> {
  final _searchController = TextEditingController();
  final _scrollController = ScrollController();
  Timer? _debounce;
  bool _started = false;
  bool _canAdd = false;
  int _revision = 0;
  bool _loadingMore = false;
  String? _loadMoreError;
  String _search = '';
  String? _status;
  String? _packageId;
  List<IspCustomerSummary> _items = const [];
  List<Plan> _packages = const [];
  int _total = -1;
  bool _hasMore = false;
  late Future<IspCustomerPage> _future;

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
    final state = AppScope.of(context);
    final revision = state.customerRevision;
    if (!_started) {
      _started = true;
      _revision = revision;
      _canAdd = CustomerMutationAccess.canCreate(state.userContext);
      _future = _track(state.loadIspCustomers(_query));
    } else if (revision != _revision) {
      // A customer was created/edited or its status changed: re-read so
      // this page can never show stale rows after a mutation.
      _revision = revision;
      _loadMoreError = null;
      _future = _track(state.loadIspCustomers(_query, refresh: true));
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  IspCustomerQuery get _query =>
      IspCustomerQuery(search: _search, status: _status, packageId: _packageId);

  bool get _hasSearchOrFilter =>
      _search.isNotEmpty || _status != null || _packageId != null;

  /// Applies a first-page result to the visible list once it resolves. The
  /// wrapped future is what [FutureBuilder] watches, so refresh, retry and
  /// search all flow through one state path.
  Future<IspCustomerPage> _track(Future<IspCustomerPage> source) {
    final tracked = source.then((page) {
      if (!mounted) return page;
      setState(() {
        _items = page.customers;
        if (page.total >= 0) _total = page.total;
        _hasMore = page.hasMore;
        _packages = page.packages ?? const [];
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

  Future<IspCustomerPage> _reload() {
    final state = AppScope.of(context);
    final next = _track(state.loadIspCustomers(_query, refresh: true));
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

  void _selectStatus(String? value) {
    if (value == _status) return;
    setState(() => _status = value);
    _reload();
  }

  void _selectPackage(String? value) {
    final next = (value == null || value.isEmpty) ? null : value;
    if (next == _packageId) return;
    setState(() => _packageId = next);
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
      final page = await state.loadIspCustomers(
        IspCustomerQuery(
          search: _search,
          status: _status,
          packageId: _packageId,
          offset: _items.length,
        ),
      );
      if (!mounted) return;
      // Deduplicate by id so a shifting backend can never show a row twice.
      final seen = {for (final customer in _items) customer.id};
      setState(() {
        _items = [
          ..._items,
          for (final customer in page.customers)
            if (!seen.contains(customer.id)) customer,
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
      title: 'Customers',
      actions: [
        if (_canAdd)
          IconButton(
            tooltip: AppStrings.text(context, 'Add customer'),
            icon: const Icon(Icons.person_add_alt_outlined, size: 22),
            // UI-gate only: the service re-checks `customers.create` and
            // the backend re-checks can_manage('customers').
            onPressed: () => openPage(context, const CustomerFormScreen()),
          ),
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
        hintText: AppStrings.text(context, 'Search name, ID, phone or email'),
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
        for (final (value, label) in const [
          (null, 'All'),
          ('active', 'Active'),
          ('inactive', 'Inactive'),
          ('suspended', 'Suspended'),
        ])
          ChoiceChip(
            label: Text(AppStrings.text(context, label)),
            selected: _status == value,
            onSelected: (_) => _selectStatus(value),
            visualDensity: VisualDensity.compact,
          ),
        if (_packages.isNotEmpty)
          SizedBox(
            width: 170,
            child: DropdownButtonFormField<String>(
              initialValue: _packageId ?? '',
              isExpanded: true,
              isDense: true,
              decoration: const InputDecoration(
                contentPadding: EdgeInsets.symmetric(horizontal: 12),
              ),
              items: [
                DropdownMenuItem(
                  value: '',
                  child: Text(
                    AppStrings.text(context, 'All packages'),
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
                for (final plan in _packages)
                  DropdownMenuItem(
                    value: plan.id,
                    child: Text(
                      plan.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
              ],
              onChanged: _selectPackage,
            ),
          ),
      ],
    ),
  );

  Widget _buildCountLine(BuildContext context) {
    final count = _total >= 0 ? _total : _items.length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 2, 20, 4),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Text(
          count == 1 ? '1 customer' : '$count customers',
          style: const TextStyle(fontSize: 12, color: AppColors.muted),
        ),
      ),
    );
  }

  Widget _buildResults(BuildContext context) => RefreshIndicator(
    onRefresh: _refresh,
    child: FutureBuilder<IspCustomerPage>(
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
                    ? 'No customers match your search.'
                    : 'No customers yet. They appear here as soon as they '
                          'are added by your ISP.',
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
            return _buildCustomerRow(context, _items[index]);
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

  Widget _buildCustomerRow(BuildContext context, IspCustomerSummary customer) {
    final style = customerStatusStyle(customer.status);
    final title = customer.name.isNotEmpty
        ? customer.name
        : _shortId(customer.id);
    final subtitle = [
      if (customer.phone != null) customer.phone!,
      if (customer.packageName != null) customer.packageName!,
    ].join(' • ');
    final meta = [
      'ID ${_shortId(customer.id)}',
      if (customer.joinedAt != null) 'Joined ${dateLabel(customer.joinedAt!)}',
    ].join(' • ');
    return InkWell(
      onTap: () =>
          openPage(context, CustomerDetailScreen(customerId: customer.id)),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            IconBubble(Icons.person_outline, color: style.$2),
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
                if (customer.monthlyCharge != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    money(customer.monthlyCharge!),
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
                if (customer.outstandingDue != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    'Due ${money(customer.outstandingDue!)}',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: customer.outstandingDue! > 0
                          ? FontWeight.w700
                          : FontWeight.w400,
                      color: customer.outstandingDue! > 0
                          ? AppColors.red
                          : AppColors.muted,
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }

  String _shortId(String id) => id.length > 12 ? '${id.substring(0, 12)}…' : id;
}
