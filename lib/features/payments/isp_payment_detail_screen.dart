import 'package:flutter/material.dart';

import '../../core/localization/app_strings.dart';
import '../../core/models/isp_billing.dart';
import '../../core/models/isp_payments.dart';
import '../../core/models/tenant.dart';
import '../../core/services/app_state.dart';
import '../../core/services/portal_service.dart';
import '../../core/widgets/async_panel.dart';
import '../../core/widgets/components.dart';
import 'payment_status_style.dart';

/// Detail view of one tenant payment.
///
/// The id comes from the guarded payments list; the service verifies it
/// against the authenticated tenant as well, so a forged route to another
/// tenant's payment fails closed with a safe message. Sections render only
/// the data the backend actually supplied — no invented numbers, no
/// fabricated dates — and the screen offers no mutation actions.
class IspPaymentDetailScreen extends StatefulWidget {
  const IspPaymentDetailScreen({super.key, required this.paymentId});

  final String paymentId;

  @override
  State<IspPaymentDetailScreen> createState() => _IspPaymentDetailScreenState();
}

class _IspPaymentDetailScreenState extends State<IspPaymentDetailScreen> {
  bool _started = false;
  late Future<IspPaymentDetail> _future;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _future = _load();
    }
  }

  Future<IspPaymentDetail> _load() {
    final future = AppScope.of(
      context,
    ).service.loadIspPaymentDetail(widget.paymentId);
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
        title: Text(AppStrings.text(context, 'Payment')),
        actions: [
          IconButton(
            tooltip: AppStrings.text(context, 'Refresh'),
            icon: const Icon(Icons.refresh, size: 22),
            onPressed: _reload,
          ),
        ],
      ),
      body: FutureBuilder<IspPaymentDetail>(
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
                  message: 'Payment not found or no longer available.',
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

  Widget _buildBody(BuildContext context, IspPaymentDetail detail) {
    final payment = detail.payment;
    final style = paymentStatusStyle(payment.statusLabel());
    return PageBody(
      children: [
        // ------------------------------------------------ A. Payment
        InfoCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const IconBubble(Icons.currency_exchange),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      payment.customerName ?? 'Payment ${payment.id}',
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
              _kv('Amount', money(payment.amount)),
              _kv('Payment ID', payment.id),
              if (payment.createdAt != null)
                _kv('Date', dateLabel(payment.createdAt!)),
              if (payment.method.isNotEmpty) _kv('Method', payment.method),
              if (payment.transactionId != null)
                _kv('Transaction ID', payment.transactionId!),
              _kv('Status', style.$1, valueColor: style.$2),
            ],
          ),
        ),
        // --------------------------------------------- B. Customer
        if (payment.customerId.isNotEmpty) ...[
          _sectionTitle(context, 'Customer'),
          InfoCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (payment.customerName != null)
                  _kv('Name', payment.customerName!),
                _kv('Customer ID', payment.customerId),
                if (payment.customerPhone != null)
                  _kv('Phone', payment.customerPhone!),
              ],
            ),
          ),
        ],
        // ------------------------------- C. Recent invoices (context)
        if (detail.recentInvoices.isNotEmpty) ...[
          _sectionTitle(context, 'Recent Invoices'),
          InfoCard(
            padding: 12,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  AppStrings.text(
                    context,
                    'Newest invoices on this customer account.',
                  ),
                  style: const TextStyle(fontSize: 11, color: AppColors.muted),
                ),
                const SizedBox(height: 6),
                for (var i = 0; i < detail.recentInvoices.length; i++) ...[
                  if (i > 0)
                    const Divider(height: 14, color: AppColors.line),
                  _invoiceRow(context, detail.recentInvoices[i]),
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

  Widget _invoiceRow(BuildContext context, IspInvoice invoice) =>
      Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            const IconBubble(Icons.receipt_long, color: AppColors.blue),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                [
                  if (invoice.billingMonth != null)
                    dateLabel(invoice.billingMonth!),
                  if (invoice.dueDate != null) 'Due ${dateLabel(invoice.dueDate!)}',
                  invoice.statusLabel(),
                ].join(' • '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, color: AppColors.muted),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              money(invoice.amount),
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
            ),
          ],
        ),
      );
}
