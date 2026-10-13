import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/models/isp_staff.dart';
import '../../core/models/tenant.dart';
import '../../core/services/app_state.dart';
import '../../core/services/portal_service.dart';
import '../../core/widgets/async_panel.dart';
import '../../core/widgets/components.dart';
import '../../navigation/module_scaffold.dart';
import 'staff_detail_screen.dart';
import 'staff_form_screen.dart';

/// Tenant-scoped staff list of the ISP workspace — the real replacement of
/// the former Staff placeholder.
///
/// Search (name/email/phone), status filter and pagination are pushed down
/// to the `tenant_staff_list` SECURITY DEFINER RPC (server-side, bounded
/// pages); the screen owns only its filter/page state. Access stays
/// decided by the shell's route guard (`staff.view`) — this screen is
/// never the security boundary, and the service re-checks on every call.
class StaffListScreen extends StatefulWidget {
  const StaffListScreen({super.key});

  @override
  State<StaffListScreen> createState() => _StaffListScreenState();
}

class _StaffListScreenState extends State<StaffListScreen> {
  final _searchController = TextEditingController();
  final _scrollController = ScrollController();
  Timer? _debounce;
  bool _started = false;
  bool _canManage = false;
  int _revision = 0;
  bool _loadingMore = false;
  String? _loadMoreError;
  String _search = '';
  String _status = 'all';
  List<IspStaffSummary> _items = const [];
  int _total = -1;
  bool _hasMore = false;
  late Future<IspStaffPage> _future;

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    _searchController.addListener(() {
      if (mounted) setState(() {}); // shows/clears the search suffix button
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The first build may legally depend on AppScope; later rebuilds must
    // never restart the load (this module lives in a shell IndexedStack).
    final state = AppScope.of(context);
    final revision = state.staffRevision;
    if (!_started) {
      _started = true;
      _revision = revision;
      _canManage = StaffAccess.canManage(state.userContext);
      _future = _track(state.loadIspStaff(_query));
    } else if (revision != _revision) {
      // A member was added or their permissions/status changed: re-read so
      // this page can never show stale rows after a mutation.
      _revision = revision;
      _loadMoreError = null;
      _future = _track(state.loadIspStaff(_query, refresh: true));
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  IspStaffQuery get _query => IspStaffQuery(
    search: _search,
    status: _status,
  );

  bool get _hasSearchOrFilter => _search.isNotEmpty || _status != 'all';

  /// Applies a first-page result to the visible list once it resolves. The
  /// wrapped future is what [FutureBuilder] watches, so refresh, retry and
  /// search all flow through one state path.
  Future<IspStaffPage> _track(Future<IspStaffPage> source) {
    final tracked = source.then((page) {
      if (!mounted) return page;
      setState(() {
        _items = page.members;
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

  Future<IspStaffPage> _reload() {
    final state = AppScope.of(context);
    final next = _track(state.loadIspStaff(_query, refresh: true));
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

  void _selectStatus(String value) {
    if (value == _status) return;
    setState(() => _status = value);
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
      final page = await state.loadIspStaff(
        IspStaffQuery(search: _search, status: _status, offset: _items.length),
      );
      if (!mounted) return;
      // Deduplicate by id so a shifting backend can never show a row twice.
      final seen = {for (final member in _items) member.id};
      setState(() {
        _items = [
          ..._items,
          for (final member in page.members)
            if (!seen.contains(member.id)) member,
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
      title: 'Staff',
      actions: [
        if (_canManage)
          IconButton(
            tooltip: 'Add staff',
            icon: const Icon(Icons.person_add_alt_outlined, size: 22),
            // UI-gate only: the service re-checks `staff.manage` and the
            // backend re-checks the caller's authority on every mutation.
            // The list refreshes through `staffRevision` after a mutation.
            onPressed: () => openPage(context, const StaffFormScreen()),
          ),
        IconButton(
          tooltip: 'Refresh',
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
        hintText: 'Search name, email or phone',
        prefixIcon: const Icon(Icons.search, size: 20),
        suffixIcon: _searchController.text.isEmpty
            ? null
            : IconButton(
                tooltip: 'Clear',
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
        // Exactly the backend filter vocabulary: all / active / inactive.
        // The backend never emits a Pending status (invites only exist as
        // a verified identity before membership), so none is invented.
        for (final (value, label) in const [
          ('all', 'All'),
          ('active', 'Active'),
          ('inactive', 'Disabled'),
        ])
          ChoiceChip(
            label: Text(label),
            selected: _status == value,
            onSelected: (_) => _selectStatus(value),
            visualDensity: VisualDensity.compact,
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
          count == 1 ? '1 staff member' : '$count staff members',
          style: const TextStyle(fontSize: 12, color: AppColors.muted),
        ),
      ),
    );
  }

  Widget _buildResults(BuildContext context) => RefreshIndicator(
    onRefresh: _refresh,
    child: FutureBuilder<IspStaffPage>(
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
                    ? 'No staff members match your search.'
                    : 'No staff yet. Add your team to share access to '
                        'this ISP.',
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
            return _buildStaffRow(context, _items[index]);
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
              child: const Text('Retry'),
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
      child: TextButton(onPressed: _loadMore, child: const Text('Load more')),
    );
  }

  Widget _buildStaffRow(BuildContext context, IspStaffSummary member) {
    final subtitle = [
      member.email ?? '',
      if ((member.phone ?? '').isNotEmpty) member.phone!,
    ].where((part) => part.isNotEmpty).join(' • ');
    final meta = [
      member.roleLabel,
      if (member.joinedAt != null) 'Joined ${dateLabel(member.joinedAt!)}',
    ].join(' • ');
    return InkWell(
      onTap: () => openPage(context, StaffDetailScreen(staffId: member.id)),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _InitialsAvatar(initials: member.initials, active: member.isActive),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    member.name.isNotEmpty ? member.name : member.email ?? '—',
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
            // Bounded so long permission summaries can never push the row
            // past 320 px (loose flex: takes only the remaining width).
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  StatusBadge(
                    member.statusLabel,
                    color: member.isActive ? AppColors.green : AppColors.muted,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    member.permissionSummary,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.right,
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppColors.muted,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Circular initial avatar for one staff member (never a fabricated name —
/// it renders exactly what [IspStaffSummary.initials] derives).
class _InitialsAvatar extends StatelessWidget {
  const _InitialsAvatar({required this.initials, required this.active});

  final String initials;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 40,
      height: 40,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: active ? AppColors.blue.withValues(alpha: .12) : AppColors.line,
      ),
      child: Text(
        initials,
        style: TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w700,
          color: active ? AppColors.blue : AppColors.muted,
        ),
      ),
    );
  }
}
