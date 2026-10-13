import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/localization/app_strings.dart';
import '../../core/models/isp_billing.dart';
import '../../core/models/isp_record_payment.dart';
import '../../core/models/tenant.dart';
import '../../core/services/app_state.dart';
import '../../core/services/portal_service.dart';
import '../../core/widgets/async_panel.dart';
import '../../core/widgets/components.dart';
import '../../navigation/access_screens.dart';
import '../../navigation/route_guard.dart';
import '../billing/invoice_status_style.dart';
import 'record_payment_screen.dart';

/// Lightweight invoice/customer selector for the smart Record Payment flow:
///
/// Dashboard → Record Payment → **this screen** → existing RecordPaymentScreen.
///
/// It never opens a blank RecordPaymentScreen and never auto-chooses an
/// invoice: the user searches and explicitly picks one row, which then
/// opens the existing verified form with the authoritative invoice id.
///
/// * data: one tenant-scoped page through [AppState.loadIspInvoices] — the
///   exact same guarded, server-side filtered read the billing module uses
///   (no new backend path, no duplicated payment logic);
/// * rows: ONLY collectible invoices — remaining due > 0 and not in the
///   centralized non-collectible states ([RecordPaymentSelectorScreen.isCollectible]);
/// * access: the central RouteGuard route `tenant.record_payment`
///   (role + tenant + `payments.create` + `payments` feature) plus
///   [RecordPaymentAccess] — without it the screen renders the denial and
///   issues ZERO backend requests.
class RecordPaymentSelectorScreen extends StatefulWidget {
  const RecordPaymentSelectorScreen({super.key});

  /// The single collectible rule of this flow, reusing the centralized
  /// invoice rules: something is still owed AND the raw status is not one
  /// of waived / cancelled / void. Paid, zero-remaining and non-collectible
  /// invoices are never valid Record Payment targets.
  static bool isCollectible(IspInvoice invoice) =>
      invoice.remaining > 0 &&
      !IspInvoiceStatus.isNonCollectible(invoice.rawStatus);

  @override
  State<RecordPaymentSelectorScreen> createState() =>
      _RecordPaymentSelectorScreenState();
}

class _RecordPaymentSelectorScreenState
    extends State<RecordPaymentSelectorScreen> {
  final _searchController = TextEditingController();
  final _scrollController = ScrollController();
  Timer? _debounce;
  bool _started = false;
  bool _allowed = false;
  RouteDecision _denial = const RouteDecision(AccessDenial.unresolvedContext);
  int _revision = 0;
  bool _loadingMore = false;
  String? _loadMoreError;
  String _search = '';
  List<IspInvoice> _items = const [];
  bool _hasMore = false;
  late Future<IspInvoicePage> _future;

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
    // never restart the load. Access is decided ONCE by the centralized
    // guard — a denied screen loads nothing at all.
    if (!_started) {
      _started = true;
      final state = AppScope.of(context);
      final decision = RouteGuard.decideById(
        state.userContext,
        'tenant.record_payment',
      );
      final allowed =
          decision.allowed && RecordPaymentAccess.canRecord(state.userContext);
      _allowed = allowed;
      _denial = !allowed && decision.allowed
          ? const RouteDecision(AccessDenial.missingPermission)
          : decision;
      if (allowed) {
        _revision = state.financialRevision;
        _future = _track(state.loadIspInvoices(_query));
      }
      return;
    }
    if (!_allowed) return;
    final revision = AppScope.of(context).financialRevision;
    if (revision != _revision) {
      // A payment was recorded elsewhere: AppState dropped its financial
      // caches, so re-read instead of offering a stale selection.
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

  IspInvoiceQuery get _query => IspInvoiceQuery(search: _search);

  bool get _hasSearch => _search.isNotEmpty;

  /// Only the collectible rows of the loaded page(s) are ever offered.
  List<IspInvoice> get _collectible => [
    for (final invoice in _items)
      if (RecordPaymentSelectorScreen.isCollectible(invoice)) invoice,
  ];

  /// Applies a first-page result to the visible list once it resolves. The
  /// wrapped future is what [FutureBuilder] watches, so refresh, retry and
  /// search all flow through one state path.
  Future<IspInvoicePage> _track(Future<IspInvoicePage> source) {
    final tracked = source.then((page) {
      if (!mounted) return page;
      setState(() {
        _items = page.invoices;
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
        IspInvoiceQuery(search: _search, offset: _items.length),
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

  /// Selecting a row opens the EXISTING verified Record Payment form with
  /// the authoritative invoice id — no payment logic lives here.
  void _select(IspInvoice invoice) =>
      openPage(context, RecordPaymentScreen(invoiceId: invoice.id));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(AppStrings.text(context, 'Select invoice'))),
      body: !_allowed
          ? AccessDeniedContent(decision: _denial)
          : Column(
              children: [
                _buildSearchField(context),
                _buildHint(context),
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
          'Search customer, name, ID or invoice',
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

  Widget _buildHint(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 2, 20, 4),
    child: Align(
      alignment: Alignment.centerLeft,
      child: Text(
        AppStrings.text(
          context,
          'Select the invoice you want to record a payment for.',
        ),
        style: const TextStyle(fontSize: 12, color: AppColors.muted),
      ),
    ),
  );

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
        final visible = _collectible;
        if (visible.isEmpty) {
          return _scrollable(
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: ServiceState(
                message: _hasSearch
                    ? 'No invoices match your search.'
                    : 'No invoices are awaiting payment right now.',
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
          itemCount: visible.length + (footer ? 1 : 0),
          separatorBuilder: (_, _) => const Divider(height: 1),
          itemBuilder: (context, index) {
            if (index >= visible.length) return _buildFooter(context);
            return _buildInvoiceRow(context, visible[index]);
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

  /// One selectable, collectible invoice: Customer, Customer ID, Invoice
  /// number, Remaining due, Due date and status — the full selection
  /// context spec'd for the flow, on the Phase 13 card language.
  Widget _buildInvoiceRow(BuildContext context, IspInvoice invoice) {
    final style = invoiceStatusStyle(invoice.statusLabel());
    final title = (invoice.customerName?.isNotEmpty ?? false)
        ? invoice.customerName!
        : _shortId(invoice.customerId);
    final meta = [
      'Invoice ${_shortId(invoice.id)}',
      if (invoice.dueDate != null)
        'Due ${dateLabel(invoice.dueDate!)}'
      else
        'No due date',
    ].join(' • ');
    return InkWell(
      onTap: () => _select(invoice),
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
                  const SizedBox(height: 3),
                  Text(
                    'Customer ID ${_shortId(invoice.customerId)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: AppColors.muted,
                    ),
                  ),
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
                  money(invoice.remaining),
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.red,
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
