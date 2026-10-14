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

/// Date window offered as list chips (LOCAL midnights; `all` sends no
/// window — never an invented boundary).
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

/// The finance journal — a READ-ONLY, date-ordered transaction list merged
/// from the two authorized books (`tenant_income_list` +
/// `tenant_expense_list`), with an explicit credit/debit direction per
/// row.
///
/// Honest by construction: every row is a real backend row, the exact
/// total is the sum of the two exact backend counts, and the account
/// filter (backend-supported on income only) is offered ONLY for the
/// income scope instead of pretending to filter expense rows. The
/// immutable `account_entries` trail has no authorized listing RPC (a
/// recorded deployment blocker), so nothing double-entry is fabricated
/// here.
class LedgerScreen extends StatefulWidget {
  const LedgerScreen({super.key});

  @override
  State<LedgerScreen> createState() => _LedgerScreenState();
}

class _LedgerScreenState extends State<LedgerScreen> {
  final _searchController = TextEditingController();
  final _scrollController = ScrollController();
  Timer? _debounce;
  bool _started = false;
  int _revision = 0;
  bool _loadingMore = false;
  String? _loadMoreError;
  String _search = '';
  IspLedgerScope _scope = IspLedgerScope.all;
  _Window _window = _Window.all;
  String? _accountId;
  List<IspFinanceAccount> _accounts = const [];
  List<IspLedgerEntry> _items = const [];
  int _total = -1;
  bool _hasMore = false;
  late Future<IspLedgerPage> _future;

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
      _future = _track(state.loadIspLedger(_query));
      _loadAccounts(state);
    } else if (state.financeRevision != _revision) {
      _revision = state.financeRevision;
      _loadMoreError = null;
      _future = _track(state.loadIspLedger(_query, refresh: true));
      _loadAccounts(state, refresh: true);
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  IspLedgerQuery get _query {
    final (from, to) = _window.bounds;
    return IspLedgerQuery(
      scope: _scope,
      search: _search,
      // Honored ONLY for the income scope (backend-supported there).
      accountId: _scope == IspLedgerScope.income ? _accountId : null,
      from: from,
      to: to,
    );
  }

  bool get _hasSearchOrFilter =>
      _search.isNotEmpty ||
      _scope != IspLedgerScope.all ||
      _window != _Window.all ||
      _accountId != null;

  Future<IspLedgerPage> _track(Future<IspLedgerPage> source) {
    final tracked = source.then((page) {
      if (!mounted) return page;
      setState(() {
        _items = page.entries;
        if (page.total >= 0) _total = page.total;
        _hasMore = page.hasMore;
        _loadingMore = false;
      });
      return page;
    });
    tracked.ignore();
    return tracked;
  }

  Future<void> _loadAccounts(AppState state, {bool refresh = false}) async {
    try {
      final accounts = await state.loadIspFinanceAccounts(refresh: refresh);
      if (!mounted) return;
      setState(() => _accounts = accounts);
    } catch (_) {
      // The account filter stays on "All accounts" — no fabricated list.
    }
  }

  Future<IspLedgerPage> _reload() {
    final state = AppScope.of(context);
    final next = _track(state.loadIspLedger(_query, refresh: true));
    setState(() {
      _loadMoreError = null;
      _future = next;
    });
    return next;
  }

  Future<void> _refresh() async {
    _debounce?.cancel();
    _loadAccounts(AppScope.of(context), refresh: true);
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

  void _selectScope(IspLedgerScope value) {
    if (value == _scope) return;
    setState(() {
      _scope = value;
      // The account filter doesn't exist for expenses — drop it the
      // moment the scope stops being income-only, instead of silently
      // keeping a filter the backend never applies.
      if (value != IspLedgerScope.income) _accountId = null;
    });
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
      _scope = IspLedgerScope.all;
      _window = _Window.all;
      _accountId = null;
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
      final page = await state.loadIspLedger(
        IspLedgerQuery(
          scope: _scope,
          search: _search,
          accountId: _scope == IspLedgerScope.income ? _accountId : null,
          from: from,
          to: to,
          offset: _items.length,
        ),
      );
      if (!mounted) return;
      // Deduplicate by (scope, id) so a shifting backend never repeats a
      // row — the same real id can legally exist in both books.
      final seen = {
        for (final entry in _items) '${entry.scope.name}:${entry.sourceId}',
      };
      setState(() {
        _items = [
          ..._items,
          for (final entry in page.entries)
            if (!seen.contains('${entry.scope.name}:${entry.sourceId}')) entry,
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
    return ModuleScaffold(
      title: 'Transaction journal',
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
      onSubmitted: (_) {
        _debounce?.cancel();
        final value = _searchController.text.trim();
        if (value == _search) return;
        setState(() => _search = value);
        _reload();
      },
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: AppStrings.text(context, 'Search transactions'),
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
            for (final scope in IspLedgerScope.values)
              ChoiceChip(
                label: Text(AppStrings.text(context, scope.label)),
                selected: _scope == scope,
                selectedColor: FinanceColors.soft,
                onSelected: (_) => _selectScope(scope),
                visualDensity: VisualDensity.compact,
              ),
            for (final window in _Window.values)
              ChoiceChip(
                label: Text(AppStrings.text(context, window.label)),
                selected: _window == window,
                selectedColor: FinanceColors.soft,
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
            // Backend-supported on the income book only — offered only for
            // that scope, never pretended for expense rows.
            if (_scope == IspLedgerScope.income)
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
        if (_scope == IspLedgerScope.all || _scope == IspLedgerScope.expense)
          const Padding(
            padding: EdgeInsets.only(top: 2),
            child: Text(
              'Account filtering is available for money-in entries only.',
              style: TextStyle(fontSize: 10.5, color: AppColors.muted),
            ),
          ),
      ],
    ),
  );

  /// Net of the rows currently loaded — explicitly NOT an all-time
  /// aggregate. The caption states the scope.
  Widget _buildSummary(BuildContext context) {
    var inSum = 0;
    var outSum = 0;
    for (final entry in _items) {
      if (entry.isVoid) continue;
      if (entry.isCredit) {
        inSum += entry.amount.toInt();
      } else {
        outSum += entry.amount.toInt();
      }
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
            const Expanded(
              child: Text(
                'Shown transactions',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
              ),
            ),
            Text(
              'In ${money(inSum)} · Out ${money(outSum)}',
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: AppColors.navy,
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
          count == 1 ? '1 transaction' : '$count transactions',
          style: const TextStyle(fontSize: 12, color: AppColors.muted),
        ),
      ),
    );
  }

  Widget _buildResults(BuildContext context) => RefreshIndicator(
    onRefresh: _refresh,
    child: FutureBuilder<IspLedgerPage>(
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
                    ? 'No transactions match your search.'
                    : 'No transactions yet — income and expenses appear '
                          'here as soon as they are recorded.',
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

  Widget _buildRow(BuildContext context, IspLedgerEntry entry) {
    final title = entry.description.isEmpty
        ? '${entry.isCredit ? 'Income' : 'Expense'} '
              '${entry.sourceId.length > 12 ? '${entry.sourceId.substring(0, 12)}…' : entry.sourceId}'
        : entry.description;
    final subtitle = [
      if (entry.occurredAt != null) dateLabel(entry.occurredAt!),
      if (entry.category.isNotEmpty) entry.category,
      if (entry.method.isNotEmpty) IspExpenseMethods.labelOf(entry.method),
    ].join(' • ');
    final meta = [
      if (entry.reference.isNotEmpty) 'Ref ${entry.reference}',
      if (entry.createdByName.isNotEmpty) entry.createdByName,
      '${entry.isCredit ? 'Credit' : 'Debit'} '
          '${entry.sourceId.length > 8 ? entry.sourceId.substring(0, 8) : entry.sourceId}',
    ].join(' • ');
    return InkWell(
      onTap: () => openPage(context, LedgerDetailScreen(entry: entry)),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            IconBubble(
              entry.isCredit
                  ? Icons.south_west_rounded
                  : Icons.north_east_rounded,
              color: entry.isVoid
                  ? AppColors.muted
                  : entry.isCredit
                  ? AppColors.green
                  : FinanceColors.orange,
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
                  entry.isVoid
                      ? 'Void'
                      : entry.isCredit
                      ? 'Credit'
                      : 'Debit',
                  color: entry.isVoid
                      ? AppColors.red
                      : entry.isCredit
                      ? AppColors.green
                      : FinanceColors.deep,
                ),
                const SizedBox(height: 4),
                Text(
                  '${entry.isCredit ? '+' : '−'} ${money(entry.amount)}',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: entry.isVoid
                        ? AppColors.muted
                        : entry.isCredit
                        ? AppColors.green
                        : AppColors.red,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// One journal row in full: direction, amount, timestamps, reference,
/// source id and status — read-only, straight from the authorized row.
class LedgerDetailScreen extends StatelessWidget {
  const LedgerDetailScreen({super.key, required this.entry});

  final IspLedgerEntry entry;

  @override
  Widget build(BuildContext context) {
    final rows = <(String, String)>[
      ('Direction', entry.isCredit ? 'Credit (money in)' : 'Debit (money out)'),
      ('Amount', '${entry.isCredit ? '+' : '−'} ${money(entry.amount)}'),
      (
        'Recorded at',
        entry.occurredAt != null ? dateLabel(entry.occurredAt!) : '—',
      ),
      if (entry.category.isNotEmpty) ('Category', entry.category),
      if (entry.method.isNotEmpty)
        ('Method', IspExpenseMethods.labelOf(entry.method)),
      if (entry.reference.isNotEmpty) ('Reference', entry.reference),
      if (entry.createdByName.isNotEmpty) ('Recorded by', entry.createdByName),
      ('Status', entry.isVoid ? 'Void' : 'Active'),
      if (entry.approvalStatus.isNotEmpty)
        ('Approval', entry.approvalStatus.replaceAll('_', ' ')),
      ('Source id', entry.sourceId),
      (
        'Source',
        entry.isCredit
            ? 'Income book (tenant_income_list)'
            : 'Expense book (tenant_expense_list)',
      ),
    ];
    return ModuleScaffold(
      title: 'Transaction detail',
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: FinanceColors.soft,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: FinanceColors.line),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    entry.description.isEmpty
                        ? (entry.isCredit ? 'Income entry' : 'Expense entry')
                        : entry.description,
                    style: const TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${entry.isCredit ? '+' : '−'} ${money(entry.amount)}',
                    style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      color: entry.isCredit
                          ? AppColors.green
                          : FinanceColors.deep,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: FinanceColors.line),
              ),
              child: Column(
                children: [
                  for (var i = 0; i < rows.length; i++) ...[
                    if (i > 0) const Divider(height: 1),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 9),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: 110,
                            child: Text(
                              rows[i].$1,
                              style: const TextStyle(
                                fontSize: 12,
                                color: AppColors.muted,
                              ),
                            ),
                          ),
                          Expanded(
                            child: Text(
                              rows[i].$2,
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 10),
            const Text(
              'Journal entries are read-only: the accounting history is '
              'never edited from the app. Corrections happen by voiding '
              'and re-recording.',
              style: TextStyle(fontSize: 11.5, color: AppColors.muted),
            ),
          ],
        ),
      ),
    );
  }
}
