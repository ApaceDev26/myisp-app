import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/localization/app_strings.dart';
import '../../core/models/isp_expenses.dart';
import '../../core/models/isp_finance.dart';
import '../../core/models/tenant.dart';
import '../../core/services/app_state.dart';
import '../../core/services/portal_service.dart';
import '../../core/widgets/async_panel.dart';
import '../../core/widgets/components.dart';
import '../../navigation/module_scaffold.dart';
import 'finance_theme.dart';
import 'income_categories_screen.dart';
import 'income_form_screen.dart';

/// Date window offered as list chips. Every boundary is a LOCAL midnight,
/// exactly like the report range presets, so the window never shifts with
/// the device timezone. `all` sends no window at all (never an invented
/// boundary).
enum _Window {
  all('All time'),
  last7('Last 7 Days'),
  thisMonth('This Month');

  const _Window(this.label);

  final String label;

  (DateTime?, DateTime?) get bounds {
    final now = DateTime.now();
    final day = DateTime(now.year, now.month, now.day);
    return switch (this) {
      _Window.all => (null, null),
      _Window.last7 => (
        day.subtract(const Duration(days: 6)),
        day.add(const Duration(days: 1)),
      ),
      _Window.thisMonth => (
        DateTime(now.year, now.month, 1),
        DateTime(now.year, now.month + 1, 1),
      ),
    };
  }
}

/// Tenant-scoped income book of the finance workspace.
///
/// Search, category, account, method, status and window are ALL pushed
/// down to the single `tenant_income_list` RPC (the income tables are
/// revoked from the API roles — there is no table fallback), and rows
/// arrive in bounded pages with an EXACT backend count. The summary card
/// reports the LOADED rows only — never a whole-tenant aggregate — so a
/// partial page can never dress itself up as the books.
class IncomeScreen extends StatefulWidget {
  const IncomeScreen({super.key, this.onOpenTab});

  /// Optional workspace cross-link ("manage categories" lands on the
  /// income tab when this screen is embedded elsewhere).
  final void Function(String tab)? onOpenTab;

  @override
  State<IncomeScreen> createState() => _IncomeScreenState();
}

class _IncomeScreenState extends State<IncomeScreen> {
  final _searchController = TextEditingController();
  final _scrollController = ScrollController();
  Timer? _debounce;
  bool _started = false;
  int _revision = 0;
  bool _loadingMore = false;
  String? _loadMoreError;
  String _search = '';
  IspExpenseFilter _status = IspExpenseFilter.all;
  _Window _window = _Window.all;
  String? _categoryId;
  String? _accountId;
  String? _method;
  List<IspIncomeCategory> _categories = const [];
  List<IspFinanceAccount> _accounts = const [];
  List<IspIncome> _items = const [];
  int _total = -1;
  bool _hasMore = false;
  late Future<IspIncomePage> _future;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _searchController.addListener(() => setState(() {}));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final state = AppScope.of(context);
    if (!_started) {
      _started = true;
      _revision = state.financeRevision;
      _future = _track(state.loadIspIncomes(_query));
      _loadPickers(state);
    } else if (state.financeRevision != _revision) {
      // Income was recorded, edited or voided (or another finance write
      // landed): AppState dropped the caches, so re-fetch instead of
      // keeping the stale page.
      _revision = state.financeRevision;
      _loadMoreError = null;
      _future = _track(state.loadIspIncomes(_query, refresh: true));
      _loadPickers(state, refresh: true);
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  IspIncomeQuery get _query {
    final (from, to) = _window.bounds;
    return IspIncomeQuery(
      search: _search,
      categoryId: _categoryId,
      accountId: _accountId,
      method: _method,
      status: _status,
      from: from,
      to: to,
    );
  }

  bool get _hasSearchOrFilter =>
      _search.isNotEmpty ||
      _status != IspExpenseFilter.all ||
      _window != _Window.all ||
      _categoryId != null ||
      _accountId != null ||
      _method != null;

  /// Applies a first-page result to the visible list once it resolves.
  Future<IspIncomePage> _track(Future<IspIncomePage> source) {
    final tracked = source.then((page) {
      if (!mounted) return page;
      setState(() {
        _items = page.incomes;
        if (page.total >= 0) _total = page.total;
        _hasMore = page.hasMore;
        _loadingMore = false;
      });
      return page;
    });
    // Loads start from event handlers, so the future can fail before the
    // FutureBuilder subscribes on the next frame.
    tracked.ignore();
    return tracked;
  }

  Future<void> _loadPickers(AppState state, {bool refresh = false}) async {
    try {
      final categories = await state.loadIspIncomeCategories(refresh: refresh);
      if (!mounted) return;
      setState(() => _categories = categories);
    } catch (_) {
      // A failed picker load never blocks the list: the filter simply
      // stays on "All categories" (no fabricated options).
    }
    try {
      final accounts = await state.loadIspFinanceAccounts(refresh: refresh);
      if (!mounted) return;
      setState(() => _accounts = accounts);
    } catch (_) {
      // Same rule: the account filter stays on "All accounts".
    }
  }

  Future<IspIncomePage> _reload() {
    final state = AppScope.of(context);
    final next = _track(state.loadIspIncomes(_query, refresh: true));
    setState(() {
      _loadMoreError = null;
      _future = next;
    });
    return next;
  }

  Future<void> _refresh() async {
    _debounce?.cancel();
    _loadPickers(AppScope.of(context), refresh: true);
    try {
      await _reload();
    } catch (_) {
      // The FutureBuilder renders the retry state for the same failure.
    }
  }

  void _onSearchChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      if (!mounted || value.trim() == _search) return;
      setState(() => _search = value.trim());
      _reload();
    });
  }

  void _clearSearch() {
    _debounce?.cancel();
    _searchController.clear();
    if (_search.isEmpty) return;
    setState(() => _search = '');
    _reload();
  }

  void _selectStatus(IspExpenseFilter value) {
    if (value == _status) return;
    setState(() => _status = value);
    _reload();
  }

  void _selectWindow(_Window value) {
    if (value == _window) return;
    setState(() => _window = value);
    _reload();
  }

  void _clearFilters() {
    if (!_hasSearchOrFilter) return;
    _debounce?.cancel();
    _searchController.clear();
    setState(() {
      _search = '';
      _status = IspExpenseFilter.all;
      _window = _Window.all;
      _categoryId = null;
      _accountId = null;
      _method = null;
    });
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
      final (from, to) = _window.bounds;
      final page = await state.loadIspIncomes(
        IspIncomeQuery(
          search: _search,
          categoryId: _categoryId,
          accountId: _accountId,
          method: _method,
          status: _status,
          from: from,
          to: to,
          offset: _items.length,
        ),
      );
      if (!mounted) return;
      // Deduplicate by id so a shifting backend can never show a row twice.
      final seen = {for (final income in _items) income.id};
      setState(() {
        _items = [
          ..._items,
          for (final income in page.incomes)
            if (!seen.contains(income.id)) income,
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

  void _openForm({IspIncome? income}) {
    final state = AppScope.of(context);
    // Hiding the action is UI convenience only — the route guard and the
    // service's `_adminGuard` stay the real boundary for the form too.
    final allowed = income == null
        ? FinanceAccess.canCreateIncome(state.userContext)
        : FinanceAccess.canEditIncome(state.userContext);
    if (!allowed) return;
    openPage(context, IncomeFormScreen(income: income));
  }

  @override
  Widget build(BuildContext context) {
    final canCreate = FinanceAccess.canCreateIncome(
      AppScope.of(context).userContext,
    );
    final canManage = FinanceAccess.canEditIncome(
      AppScope.of(context).userContext,
    );
    return ModuleScaffold(
      title: 'Income book',
      actions: [
        if (canManage)
          IconButton(
            tooltip: AppStrings.text(context, 'Categories'),
            icon: const Icon(Icons.category_outlined, size: 22),
            onPressed: () => openPage(context, const IncomeCategoriesScreen()),
          ),
        IconButton(
          tooltip: AppStrings.text(context, 'Refresh'),
          icon: const Icon(Icons.refresh, size: 22),
          onPressed: _reload,
        ),
        if (canCreate)
          IconButton(
            tooltip: AppStrings.text(context, 'Add income'),
            icon: const Icon(Icons.add, size: 24),
            onPressed: () => _openForm(),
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
      onSubmitted: (_) {
        _debounce?.cancel();
        final value = _searchController.text.trim();
        if (value == _search) return;
        setState(() => _search = value);
        _reload();
      },
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: AppStrings.text(context, 'Search description or reference'),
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
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final status in IspExpenseFilter.values)
              ChoiceChip(
                label: Text(AppStrings.text(context, status.label)),
                selected: _status == status,
                onSelected: (_) => _selectStatus(status),
                visualDensity: VisualDensity.compact,
              ),
            for (final window in _Window.values)
              ChoiceChip(
                label: Text(AppStrings.text(context, window.label)),
                selected: _window == window,
                onSelected: (_) => _selectWindow(window),
                visualDensity: VisualDensity.compact,
              ),
          ],
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            DropdownButton<String>(
              value: _categoryId,
              isDense: true,
              hint: Text(
                AppStrings.text(context, 'All categories'),
                style: const TextStyle(fontSize: 13),
              ),
              items: [
                DropdownMenuItem<String>(
                  value: null,
                  child: Text(
                    AppStrings.text(context, 'All categories'),
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
                for (final category in _categories)
                  DropdownMenuItem<String>(
                    value: category.id,
                    child: Text(
                      category.name,
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
              ],
              onChanged: (value) {
                if (value == _categoryId) return;
                setState(() => _categoryId = value);
                _reload();
              },
            ),
            DropdownButton<String>(
              value: _accountId,
              isDense: true,
              hint: Text(
                AppStrings.text(context, 'All accounts'),
                style: const TextStyle(fontSize: 13),
              ),
              items: [
                DropdownMenuItem<String>(
                  value: null,
                  child: Text(
                    AppStrings.text(context, 'All accounts'),
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
                for (final account in _accounts)
                  DropdownMenuItem<String>(
                    value: account.id,
                    child: Text(
                      account.name,
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
              ],
              onChanged: (value) {
                if (value == _accountId) return;
                setState(() => _accountId = value);
                _reload();
              },
            ),
            DropdownButton<String>(
              value: _method,
              isDense: true,
              hint: Text(
                AppStrings.text(context, 'All methods'),
                style: const TextStyle(fontSize: 13),
              ),
              items: [
                DropdownMenuItem<String>(
                  value: null,
                  child: Text(
                    AppStrings.text(context, 'All methods'),
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
                for (final method in IspExpenseMethods.all)
                  DropdownMenuItem<String>(
                    value: method,
                    child: Text(
                      IspExpenseMethods.labelOf(method),
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
              ],
              onChanged: (value) {
                if (value == _method) return;
                setState(() => _method = value);
                _reload();
              },
            ),
            if (_hasSearchOrFilter)
              TextButton(
                onPressed: _clearFilters,
                child: Text(
                  AppStrings.text(context, 'Clear filters'),
                  style: const TextStyle(fontSize: 12.5),
                ),
              ),
          ],
        ),
      ],
    ),
  );

  /// Sums of the rows currently loaded — explicitly NOT an all-time or
  /// whole-tenant aggregate. The caption states the scope.
  Widget _buildSummary(BuildContext context) {
    var shown = 0;
    for (final income in _items) {
      if (!income.isVoid) shown += income.amount.toInt();
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 4, 18, 0),
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        decoration: BoxDecoration(
          color: FinanceColors.soft,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: FinanceColors.line),
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                AppStrings.text(context, 'Shown income'),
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
            const SizedBox(width: 12),
            Text(
              money(shown),
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w800,
                color: FinanceColors.deep,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildCountLine(BuildContext context) {
    final count = _total >= 0 ? _total : _items.length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 4),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Text(
          count == 1 ? '1 income entry' : '$count income entries',
          style: const TextStyle(fontSize: 12, color: AppColors.muted),
        ),
      ),
    );
  }

  Widget _buildResults(BuildContext context) => RefreshIndicator(
    onRefresh: _refresh,
    child: FutureBuilder<IspIncomePage>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return _scrollable(
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: LoadingCards(),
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
                    ? 'No income matches your search.'
                    : 'No income yet. Entries appear here as soon as one '
                          'is recorded.',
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
            return _buildRow(context, _items[index]);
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

  Widget _buildRow(BuildContext context, IspIncome income) {
    final isVoid = income.isVoid;
    final title = income.description.isEmpty
        ? 'Income ${_shortId(income.id)}'
        : income.description;
    final subtitle = [
      if (income.receivedAt != null) dateLabel(income.receivedAt!),
      if (income.category.isNotEmpty) income.category,
      if (income.account.isNotEmpty) income.account,
    ].join(' • ');
    final meta = [
      if (income.method.isNotEmpty) IspExpenseMethods.labelOf(income.method),
      if ((income.reference ?? '').isNotEmpty) income.reference!,
      if (income.createdByName.isNotEmpty) income.createdByName,
    ].join(' • ');
    return InkWell(
      onTap: () => _openForm(income: income),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            IconBubble(
              isVoid ? Icons.block_outlined : Icons.south_west_rounded,
              color: isVoid ? AppColors.red : AppColors.green,
            ),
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
                  if (meta.isNotEmpty) ...[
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
                ],
              ),
            ),
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                StatusBadge(
                  isVoid ? 'Void' : 'Active',
                  color: isVoid ? AppColors.red : AppColors.green,
                ),
                const SizedBox(height: 4),
                Text(
                  money(income.amount),
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: isVoid ? AppColors.muted : AppColors.green,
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
