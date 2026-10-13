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
  late Future<IspCustomerDetail> _future;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final state = AppScope.of(context);
    final revision = state.financialRevision;
    final customerRevision = state.customerRevision;
    if (!_started) {
      _started = true;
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
            ],
          ),
        ),
        // ------------------------------------------- B. Connection
        if (detail.package != null ||
            detail.joinedAt != null ||
            detail.expiry != null ||
            detail.connectionDate != null) ...[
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
        ],
        // ------------------------------------------ C. Billing summary
        if (_hasBilling(detail)) ...[
          _sectionTitle(context, 'Billing Summary'),
          InfoCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (detail.package != null)
                  _kv('Monthly charge', money(detail.package!.price)),
                if (detail.monthlyFee != null)
                  _kv('Monthly fee', money(detail.monthlyFee!)),
                if (detail.billingDay != null)
                  _kv('Billing day', '${detail.billingDay}'),
                if (detail.outstandingDue != null)
                  _kv(
                    'Current due',
                    money(detail.outstandingDue!),
                    valueColor: detail.outstandingDue! > 0
                        ? AppColors.red
                        : AppColors.green,
                  ),
                if (detail.latestBill != null) ...[
                  _kv(
                    'Last bill',
                    '${money(detail.latestBill!.amount)} • '
                        '${dateLabel(detail.latestBill!.date)}',
                  ),
                  if (detail.latestBill!.status != null)
                    _kv('Last bill status', detail.latestBill!.status!),
                  if (detail.latestBill!.due != null)
                    _kv('Bill due date', dateLabel(detail.latestBill!.due!)),
                ],
                if (detail.recentPayments.isNotEmpty)
                  _kv(
                    'Last payment',
                    '${money(detail.recentPayments.first.amount)} • '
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
                if (_canOpenPayments(context))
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
        if (detail.recentPayments.isNotEmpty) ...[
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

  bool _hasBilling(IspCustomerDetail detail) =>
      detail.package != null ||
      detail.monthlyFee != null ||
      detail.billingDay != null ||
      detail.outstandingDue != null ||
      detail.latestBill != null ||
      detail.recentPayments.isNotEmpty;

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
