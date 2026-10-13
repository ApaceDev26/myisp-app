import 'package:flutter/material.dart';

import '../../core/localization/app_strings.dart';
import '../../core/models/isp_billing.dart';
import '../../core/models/isp_record_payment.dart';
import '../../core/models/models.dart';
import '../../core/models/tenant.dart';
import '../../core/services/app_state.dart';
import '../../core/services/portal_service.dart';
import '../../core/widgets/async_panel.dart';
import '../../core/widgets/components.dart';
import '../payments/record_payment_screen.dart';
import 'invoice_status_style.dart';

/// Detail view of one tenant invoice.
///
/// The id comes from the guarded billing list; the service verifies it
/// against the authenticated tenant as well, so a forged route to another
/// tenant's invoice fails closed with a safe message. Sections render only
/// the data the backend actually supplied — no invented numbers — and
/// offers a Record Payment action only when the record-payment access
/// policy admits this user AND the invoice still has a remaining due.
class IspInvoiceDetailScreen extends StatefulWidget {
  const IspInvoiceDetailScreen({super.key, required this.invoiceId});

  final String invoiceId;

  @override
  State<IspInvoiceDetailScreen> createState() => _IspInvoiceDetailScreenState();
}

class _IspInvoiceDetailScreenState extends State<IspInvoiceDetailScreen> {
  bool _started = false;
  int _revision = 0;
  late Future<IspInvoiceDetail> _future;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final revision = AppScope.of(context).financialRevision;
    if (!_started) {
      _started = true;
      _revision = revision;
      _future = _load();
    } else if (revision != _revision) {
      // Canonical financial state changed (a payment was recorded):
      // re-read this invoice so the screen never shows stale money.
      _revision = revision;
      _future = _load();
    }
  }

  Future<IspInvoiceDetail> _load() {
    final future = AppScope.of(
      context,
    ).service.loadIspInvoiceDetail(widget.invoiceId);
    // A retry triggered from a tap can fail before the FutureBuilder
    // subscribes on the next frame; mark the error handled for the zone
    // without hiding it from that later subscriber.
    future.ignore();
    return future;
  }

  void _reload() {
    setState(() => _future = _load());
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
        title: Text(AppStrings.text(context, 'Invoice')),
        actions: [
          IconButton(
            tooltip: AppStrings.text(context, 'Refresh'),
            icon: const Icon(Icons.refresh, size: 22),
            onPressed: _reload,
          ),
        ],
      ),
      body: FutureBuilder<IspInvoiceDetail>(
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
                  message: 'Invoice not found or no longer available.',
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

  Widget _buildBody(BuildContext context, IspInvoiceDetail detail) {
    final invoice = detail.invoice;
    final style = invoiceStatusStyle(invoice.statusLabel());
    final canRecord =
        invoice.remaining > 0 &&
        RecordPaymentAccess.canRecord(AppScope.of(context).userContext);
    return PageBody(
      children: [
        // ------------------------------------------------ A. Invoice
        InfoCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const IconBubble(Icons.receipt_long),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      invoice.customerName ?? 'Invoice ${invoice.id}',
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
              _kv('Invoice ID', invoice.id),
              if (invoice.billingMonth != null)
                _kv('Billing period', dateLabel(invoice.billingMonth!)),
              if (invoice.dueDate != null)
                _kv('Due date', dateLabel(invoice.dueDate!)),
              _kv('Status', style.$1, valueColor: style.$2),
            ],
          ),
        ),
        // --------------------------------------------- B. Customer
        if (invoice.customerId.isNotEmpty) ...[
          _sectionTitle(context, 'Customer'),
          InfoCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (invoice.customerName != null)
                  _kv('Name', invoice.customerName!),
                _kv('Customer ID', invoice.customerId),
                if (invoice.customerPhone != null)
                  _kv('Phone', invoice.customerPhone!),
                if (detail.package != null) ...[
                  _kv('Package', detail.package!.name),
                  _kv('Monthly charge', money(detail.package!.price)),
                ],
              ],
            ),
          ),
        ],
        // ---------------------------------------------- C. Financial
        _sectionTitle(context, 'Financial'),
        InfoCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _kv('Total billed', money(invoice.amount)),
              _kv('Paid amount', money(invoice.paidAmount)),
              _kv(
                'Remaining due',
                money(invoice.remaining),
                valueColor: invoice.remaining > 0
                    ? AppColors.red
                    : AppColors.green,
              ),
              _kv('Payment state', style.$1, valueColor: style.$2),
            ],
          ),
        ),
        // --------------------------- E. Record Payment (gated action)
        if (canRecord) ...[
          const SizedBox(height: 14),
          PrimaryButton(
            'Record Payment',
            onPressed: () => openPage(
              context,
              RecordPaymentScreen(invoiceId: invoice.id),
            ),
          ),
        ],
        // --------------------------------------- D. Payment history
        if (detail.recentPayments.isNotEmpty) ...[
          _sectionTitle(context, 'Payment History'),
          InfoCard(
            padding: 12,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  AppStrings.text(
                    context,
                    'Newest payments on this customer account.',
                  ),
                  style: const TextStyle(fontSize: 11, color: AppColors.muted),
                ),
                const SizedBox(height: 6),
                for (var i = 0; i < detail.recentPayments.length; i++) ...[
                  if (i > 0)
                    const Divider(height: 14, color: AppColors.line),
                  _paymentRow(context, detail.recentPayments[i]),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }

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
