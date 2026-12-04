import 'package:flutter/material.dart';

import '../../core/localization/app_strings.dart';
import '../../core/models/isp_customer_mutations.dart';
import '../../core/models/isp_customers.dart';
import '../../core/models/models.dart';
import '../../core/models/tenant.dart';
import '../../core/models/user_context.dart';
import '../../core/services/app_state.dart';
import '../../core/services/external_links.dart';
import '../../core/services/portal_service.dart';
import '../../core/widgets/async_panel.dart';
import '../../core/widgets/components.dart';
import '../../navigation/route_guard.dart';
import '../billing/isp_billing_screen.dart';
import '../payments/isp_payments_screen.dart';
import 'customer_form_screen.dart';
import 'customer_status_style.dart';

/// Detail view of one tenant customer.
///
/// The id comes from the guarded list; the service verifies it against the
/// authenticated tenant as well, so a forged route to another tenant's
/// customer fails closed with a safe message. Sections render only the data
/// the backend actually supplied — no invented billing or package values.
///
/// Mutations: Edit (→ [CustomerFormScreen]) and Change status (→ the REUSED
/// `set_customer_service_status` RPC), each shown only when the matching
/// `CustomerMutationAccess` UI gate admits the session; the service and the
/// backend re-check both independently.
class CustomerDetailScreen extends StatefulWidget {
  const CustomerDetailScreen({super.key, required this.customerId});

  final String customerId;

  @override
  State<CustomerDetailScreen> createState() => _CustomerDetailScreenState();
}

class _CustomerDetailScreenState extends State<CustomerDetailScreen> {
  bool _started = false;
  bool _canEdit = false;
  bool _canStatus = false;
  bool _statusBusy = false;
  int _revision = 0;
  int _customerRevision = 0;
  String? _accessFingerprint;
  late Future<IspCustomerDetail> _future;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final state = AppScope.of(context);
    final revision = state.financialRevision;
    final customerRevision = state.customerRevision;
    final accessFingerprint = _fingerprint(state.userContext);
    if (!_started) {
      _started = true;
      _accessFingerprint = accessFingerprint;
      _revision = revision;
      _customerRevision = customerRevision;
      _canEdit = CustomerMutationAccess.canEdit(state.userContext);
      _canStatus = CustomerMutationAccess.canChangeStatus(state.userContext);
      _future = _load();
    } else if (accessFingerprint != _accessFingerprint) {
      // A changed user, tenant, role, permission or feature context must
      // replace the in-flight detail Future so prior financial data cannot
      // remain visible in a retained navigation shell.
      _accessFingerprint = accessFingerprint;
      _revision = revision;
      _customerRevision = customerRevision;
      _canEdit = CustomerMutationAccess.canEdit(state.userContext);
      _canStatus = CustomerMutationAccess.canChangeStatus(state.userContext);
      _future = _load();
    } else if (revision != _revision || customerRevision != _customerRevision) {
      // A payment, customer edit or status change landed: re-read so the
      // profile, status and billing summaries on this account can never
      // stay stale after a mutation.
      _revision = revision;
      _customerRevision = customerRevision;
      _future = _load();
    }
  }

  String _fingerprint(UserContext? value) {
    if (value == null) return 'unresolved';
    final permissions = value.permissions.toList()..sort();
    final features =
        value.features.entries
            .map((entry) => '${entry.key}:${entry.value}')
            .toList()
          ..sort();
    return [
      value.userId ?? '',
      value.tenantId ?? '',
      value.tenantReference ?? '',
      value.role.value,
      value.planId ?? '',
      value.accountStatus ?? '',
      permissions.join(','),
      features.join(','),
    ].join('|');
  }

  Future<IspCustomerDetail> _load() {
    final future = AppScope.of(context).service
        .loadIspCustomerDetail(widget.customerId);
    // A retry triggered from a tap can fail before the FutureBuilder
    // subscribes on the next frame; mark the error handled for the zone
    // without hiding it from that later subscriber.
    future.ignore();
    return future;
  }

  void _reload() {
    // Block body on purpose: an arrow would return the load Future from the
    // setState callback, which the framework rejects.
    setState(() {
      _future = _load();
    });
  }

  /// Status management through the REUSED `set_customer_service_status`
  /// RPC: pick a target status, confirm with HONEST copy (this changes the
  /// service status only — billing and payment history are never altered),
  /// then surface the typed result. The AppState invalidation re-reads this
  /// detail automatically; [_reload] pulls the canonical row immediately.
  /// Device handoff only: My ISP never stores SIP credentials or places a
  /// call itself. The registered dialer / SIP application owns the call and
  /// its permissions, and cancellation stays a no-op.
  Future<void> _callCustomer(IspCustomerDetail detail) async {
    final phone = detail.phone?.trim() ?? '';
    if (phone.isEmpty) return;
    final scheme = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.phone_outlined),
              title: const Text('Cellular Call'),
              subtitle: const Text('Open the device phone dialer'),
              onTap: () => Navigator.of(sheetContext).pop('tel'),
            ),
            ListTile(
              leading: const Icon(Icons.phone_in_talk_outlined),
              title: const Text('SIP Call'),
              subtitle: const Text(
                'Open the registered SIP app — no SIP password is stored',
              ),
              onTap: () => Navigator.of(sheetContext).pop('sip'),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (scheme == null || !mounted) return;
    try {
      await openExternal(Uri(scheme: scheme, path: phone));
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'No compatible calling app is installed on this device.',
          ),
        ),
      );
    }
  }

  Future<void> _changeStatus(IspCustomerDetail detail) async {
    if (_statusBusy) return;
    final current = IspCustomerStatus.normalize(detail.status);
    final selected = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        // The six status rows plus header can exceed the sheet's height
        // (landscape, small devices): scroll instead of overflowing.
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
                child: Text(
                  AppStrings.text(context, 'Change service status'),
                  style: Theme.of(sheetContext).textTheme.titleMedium,
                ),
              ),
              const Divider(height: 1),
              for (final value in IspCustomerStatus.serviceStatuses)
                ListTile(
                  dense: true,
                  leading: value == current
                      ? const Icon(
                          Icons.check,
                          size: 18,
                          color: AppColors.green,
                        )
                      : const SizedBox(width: 18),
                  title: Text(IspCustomerStatus.serviceStatusLabel(value)),
                  onTap: () => Navigator.of(sheetContext).pop(value),
                ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
    if (selected == null || !mounted) return; // dismissed without a choice
    if (selected == current) return; // the current value is a no-op
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(AppStrings.text(context, 'Change service status?')),
        content: Text(
          '${detail.name.isEmpty ? detail.id : detail.name} → '
          '${IspCustomerStatus.serviceStatusLabel(selected)}.\n\n'
          'This changes the service status only — billing and payment '
          'history are not altered.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(AppStrings.text(context, 'Cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(AppStrings.text(context, 'Change status')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _statusBusy = true);
    final result = await AppScope.of(context)
        .setCustomerStatus(detail.id, selected);
    if (!mounted) return;
    setState(() => _statusBusy = false);
    if (result.isSuccess) {
      _reload();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(AppStrings.text(context, result.message))),
      );
    } else {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text(AppStrings.text(context, 'Status not changed')),
          content: Text(AppStrings.text(context, result.message)),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(AppStrings.text(context, 'OK')),
            ),
          ],
        ),
      );
    }
  }

  String _errorMessage(Object error) => error is PortalFailure
      ? error.message
      : error is ServiceUnavailable
      ? 'Your ISP has not connected this service yet. Please try again later.'
      : 'Unable to load data. Please try again.';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(AppStrings.text(context, 'Customer')),
        actions: [
          IconButton(
            tooltip: AppStrings.text(context, 'Refresh'),
            icon: const Icon(Icons.refresh, size: 22),
            onPressed: _reload,
          ),
        ],
      ),
      body: FutureBuilder<IspCustomerDetail>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const PageBody(children: [LoadingCards()]);
          }
          if (snapshot.hasError) {
            return PageBody(
              children: [
                ServiceState(
                  message: _errorMessage(snapshot.error!),
                  onRetry: _reload,
                ),
              ],
            );
          }
          final detail = snapshot.data;
          if (detail == null) {
            return PageBody(
              children: [
                ServiceState(
                  message: 'Customer not found or no longer available.',
                  onRetry: _reload,
                  empty: true,
                ),
              ],
            );
          }
          return _buildBody(context, detail);
        },
      ),
    );
  }

  Widget _buildBody(BuildContext context, IspCustomerDetail detail) {
    final style = customerStatusStyle(detail.status);
    final canViewBilling = _canOpenBilling(context);
    final canViewPayments = _canOpenPayments(context);
    final trafficContext = AppScope.of(context).userContext;
    final canViewTraffic =
        trafficContext != null &&
        (trafficContext.role == AppRole.ispAdmin ||
            trafficContext.can('network.bandwidth.view'));
    return PageBody(
      children: [
        // --------------------------- 0. Mutation actions (UI gates only)
        if (_canEdit || _canStatus) ...[
          InfoCard(
            padding: 12,
            child: Row(
              children: [
                if (_canEdit)
                  Expanded(
                    child: TextButton.icon(
                      onPressed: () => openPage(
                        context,
                        CustomerFormScreen(customerId: detail.id),
                      ),
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      label: Text(
                        AppStrings.text(context, 'Edit customer'),
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                  ),
                if (_canStatus)
                  Expanded(
                    child: TextButton.icon(
                      onPressed: _statusBusy
                          ? null
                          : () => _changeStatus(detail),
                      icon: const Icon(Icons.swap_vert_outlined, size: 18),
                      label: Text(
                        AppStrings.text(context, 'Change status'),
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 4),
        ],
        // ------------------------------------------------ A. Profile
        InfoCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const IconBubble(Icons.person_outline),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      detail.name.isEmpty ? detail.id : detail.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  const SizedBox(width: 8),
                  StatusBadge(style.$1, color: style.$2),
                ],
              ),
              const SizedBox(height: 12),
              _kv('Customer ID', detail.id),
              if (detail.phone != null) _kv('Phone', detail.phone!),
              if (detail.email != null) _kv('Email', detail.email!),
              if (detail.address != null) _kv('Address', detail.address!),
              if (detail.area != null) _kv('Area', detail.area!),
              if (detail.phone != null && detail.phone!.trim().isNotEmpty)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => _callCustomer(detail),
                    icon: const Icon(Icons.call_outlined, size: 18),
                    label: const Text('Call customer'),
                  ),
                ),
            ],
          ),
        ),
        // ------------------------------------------- B. Connection
        _sectionTitle(context, 'Connection'),
        InfoCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _kv('Service status', style.$1, valueColor: style.$2),
              if (detail.package != null) ...[
                _kv('Package', detail.package!.name),
                _kv(
                  'Speed',
                  '↓ ${detail.package!.download} Mbps • ↑ '
                      '${detail.package!.upload} Mbps',
                ),
              ],
              if (detail.joinedAt != null)
                _kv('Connected on', dateLabel(detail.joinedAt!)),
              if (detail.connectionDate != null)
                _kv('Connection date', dateLabel(detail.connectionDate!)),
              if (detail.expiry != null)
                _kv('Service expiry', dateLabel(detail.expiry!)),
            ],
          ),
        ),
        if (canViewTraffic) ...[
          _sectionTitle(context, 'Traffic usage & sessions'),
          _CustomerTrafficHistoryCard(customerId: detail.id),
        ],
        // ------------------------------------------ C. Billing summary
        if (canViewBilling) ...[
          _sectionTitle(context, 'Billing Summary'),
          InfoCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _kv(
                  AppStrings.text(context, 'Outstanding due'),
                  detail.outstandingDue == null
                      ? AppStrings.text(context, 'Unavailable')
                      : money(detail.outstandingDue!),
                  valueColor: detail.outstandingDue == null
                      ? AppColors.muted
                      : detail.outstandingDue! > 0
                      ? AppColors.red
                      : AppColors.green,
                ),
                if (detail.billingUnavailable)
                  Padding(
                    padding: const EdgeInsets.only(top: 2, bottom: 6),
                    child: Text(
                      AppStrings.text(
                        context,
                        'Billing balance could not be loaded. Retry customer details.',
                      ),
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.muted,
                      ),
                    ),
                  ),
                if (detail.package != null)
                  _kv(
                    AppStrings.text(context, 'Monthly charge'),
                    money(detail.package!.price),
                  ),
                if (detail.monthlyFee != null)
                  _kv(
                    AppStrings.text(context, 'Monthly fee'),
                    money(detail.monthlyFee!),
                  ),
                if (detail.billingDay != null)
                  _kv(
                    AppStrings.text(context, 'Billing day'),
                    '${detail.billingDay}',
                  ),
                if (detail.billingDay != null)
                  _kv(
                    AppStrings.text(context, 'Bill generated'),
                    AppStrings.text(context, '7 days early; due on billing day'),
                  ),
                if (detail.latestBill != null) ...[
                  _kv(
                    AppStrings.text(context, 'Latest billing period'),
                    dateLabel(detail.latestBill!.date),
                  ),
                  _kv(
                    AppStrings.text(context, 'Latest invoice status'),
                    detail.latestBill!.status ?? 'Other',
                  ),
                  _kv(
                    AppStrings.text(context, 'Latest invoice amount'),
                    money(detail.latestBill!.amount),
                  ),
                  if (detail.latestBill!.paidAmount != null)
                    _kv(
                      AppStrings.text(context, 'Paid toward latest invoice'),
                      money(detail.latestBill!.paidAmount!),
                    ),
                  if (detail.latestBill!.due != null)
                    _kv(
                      AppStrings.text(context, 'Invoice due date'),
                      dateLabel(detail.latestBill!.due!),
                    ),
                ] else if (!detail.billingUnavailable) ...[
                  _kv(
                    AppStrings.text(context, 'Latest billing period'),
                    AppStrings.text(context, 'No invoice recorded'),
                  ),
                  _kv(
                    AppStrings.text(context, 'Latest invoice status'),
                    AppStrings.text(context, 'No invoice recorded'),
                  ),
                ],
                if (canViewPayments && detail.recentPayments.isNotEmpty)
                  _kv(
                    AppStrings.text(context, 'Last payment summary'),
                    '${money(detail.recentPayments.first.amount)} • '
                    '${detail.recentPayments.first.status} • '
                    '${detail.recentPayments.first.method} • '
                    '${dateLabel(detail.recentPayments.first.date)}',
                  ),
                // Customer → billing link: opens the shared billing module
                // pre-scoped to this customer, but only when the central
                // route guard already admits this session to it.
                if (_canOpenBilling(context))
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () => openPage(
                        context,
                        IspBillingScreen(
                          customerId: detail.id,
                          customerName: detail.name,
                        ),
                      ),
                      icon: const Icon(Icons.receipt_long_outlined, size: 18),
                      label: Text(AppStrings.text(context, 'View invoices')),
                    ),
                  ),
                // Customer → payments link: opens the shared payments
                // module pre-scoped to this customer, gated by the same
                // central route guard as its route.
                if (canViewPayments)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () => openPage(
                        context,
                        IspPaymentsScreen(
                          customerId: detail.id,
                          customerName: detail.name,
                        ),
                      ),
                      icon: const Icon(Icons.payments_outlined, size: 18),
                      label: Text(AppStrings.text(context, 'View payments')),
                    ),
                  ),
              ],
            ),
          ),
        ],
        // ---------------------------------------- D. Recent activity
        if (canViewPayments && detail.recentPayments.isNotEmpty) ...[
          _sectionTitle(context, 'Recent Payments'),
          InfoCard(
            padding: 12,
            child: Column(
              children: [
                for (var i = 0; i < detail.recentPayments.length; i++) ...[
                  if (i > 0) const Divider(height: 14, color: AppColors.line),
                  _paymentRow(context, detail.recentPayments[i]),
                ],
              ],
            ),
          ),
        ],
        // -------------------------------------------------- E. Notes
        if (detail.notes != null && detail.notes!.trim().isNotEmpty) ...[
          _sectionTitle(context, 'Notes'),
          InfoCard(
            child: Text(
              detail.notes!,
              style: const TextStyle(fontSize: 13, color: AppColors.navy),
            ),
          ),
        ],
      ],
    );
  }

  /// Delegates to the centralized [RouteGuard] — never a screen-level role
  /// check — so the link appears exactly when the billing route would be
  /// admitted (permission + plan feature included).
  bool _canOpenBilling(BuildContext context) => RouteGuard.decideById(
    AppScope.of(context).userContext,
    'tenant.billing',
  ).allowed;

  /// Same delegated rule as [_canOpenBilling] for the payments route.
  bool _canOpenPayments(BuildContext context) => RouteGuard.decideById(
    AppScope.of(context).userContext,
    'tenant.payments',
  ).allowed;

  Widget _sectionTitle(BuildContext context, String title) => Padding(
    padding: const EdgeInsets.only(bottom: 8, top: 4),
    child: Text(
      AppStrings.text(context, title),
      style: Theme.of(context).textTheme.titleMedium,
    ),
  );

  Widget _kv(String label, String value, {Color? valueColor}) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 120,
          child: Text(
            label,
            style: const TextStyle(fontSize: 12.5, color: AppColors.muted),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            value,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: valueColor ?? AppColors.navy,
            ),
          ),
        ),
      ],
    ),
  );

  Widget _paymentRow(BuildContext context, Payment payment) {
    final details = [
      dateLabel(payment.date),
      if (payment.method.isNotEmpty) payment.method,
      if (payment.status.isNotEmpty) payment.status,
    ].join(' • ');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          const IconBubble(Icons.currency_exchange, color: AppColors.green),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              details,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, color: AppColors.muted),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            money(payment.amount),
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
          ),
        ],
      ),
    );
  }
}

class _CustomerTrafficHistoryCard extends StatefulWidget {
  const _CustomerTrafficHistoryCard({required this.customerId});
  final String customerId;

  @override
  State<_CustomerTrafficHistoryCard> createState() =>
      _CustomerTrafficHistoryCardState();
}

class _CustomerTrafficHistoryCardState
    extends State<_CustomerTrafficHistoryCard> {
  Future<Map<String, dynamic>>? _future;
  String? _month;
  String? _cursor;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _future ??= _load();
  }

  Future<Map<String, dynamic>> _load({String? cursor}) => AppScope.of(context)
      .service
      .loadCustomerTrafficHistory(
        widget.customerId,
        cursor: cursor,
        month: _month,
      );

  String _text(Object? value) => value == null ? '—' : value.toString();

  @override
  Widget build(BuildContext context) => InfoCard(
    padding: 12,
    child: FutureBuilder<Map<String, dynamic>>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const LinearProgressIndicator();
        }
        if (snapshot.hasError || snapshot.data == null) {
          return Text(
            snapshot.error?.toString() ?? 'Traffic history unavailable.',
          );
        }
        final data = snapshot.data!;
        final daily = (data['daily'] as List? ?? const []).cast<Map>();
        final monthly = (data['monthly'] as List? ?? const []).cast<Map>();
        final sessions = (data['sessions'] as List? ?? const []).cast<Map>();
        final months = monthly
            .map((row) => _text(row['month']))
            .toSet()
            .toList();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            DropdownButton<String?>(
              value: _month,
              hint: const Text('Last three months'),
              items: [
                const DropdownMenuItem<String?>(
                  value: null,
                  child: Text('Last three months'),
                ),
                for (final month in months)
                  DropdownMenuItem<String?>(value: month, child: Text(month)),
              ],
              onChanged: (value) => setState(() {
                _month = value;
                _cursor = null;
                _future = _load();
              }),
            ),
            if (daily.isEmpty)
              const Text('No collected daily usage.')
            else
              for (final row in daily.take(7))
                Text(
                  '${_text(row['day'])} · ↓ ${_text(row['download_gb'])} GB · ↑ ${_text(row['upload_gb'])} GB · ${_text(row['total_gb'])} GB total',
                ),
            const Divider(),
            if (sessions.isEmpty)
              const Text('No observed sessions.')
            else
              for (final row in sessions)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    '${_text(row['username'])} · ${row['active'] == true ? 'active at last snapshot' : 'ended'}',
                  ),
                  subtitle: Text(
                    '${_text(row['ip_address'])} · ${_text(row['start_time_source'])} · ${_text(row['started_at'])} → ${_text(row['ended_at'] ?? row['last_seen_at'])}',
                  ),
                  trailing: Text(
                    '↓ ${_text(row['download_bytes'])}\n↑ ${_text(row['upload_bytes'])} bytes',
                    textAlign: TextAlign.right,
                  ),
                ),
            if (data['hasMore'] == true && data['nextCursor'] is String)
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => setState(() {
                    _cursor = data['nextCursor'] as String;
                    _future = _load(cursor: _cursor);
                  }),
                  child: const Text('Next sessions'),
                ),
              ),
            const Text(
              'Session start times are uptime estimates. End times are first-missing-snapshot observations; exact disconnect times and reasons require RADIUS accounting.',
            ),
          ],
        );
      },
    ),
  );
}
