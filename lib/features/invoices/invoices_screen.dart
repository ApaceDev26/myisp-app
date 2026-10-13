import 'package:flutter/material.dart';

import '../../core/widgets/components.dart';
import '../../core/services/app_state.dart';
import '../../core/models/models.dart';
import '../self_service/receipt_screen.dart';
import '../../core/widgets/async_panel.dart';

class InvoicesScreen extends StatelessWidget {
  const InvoicesScreen({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Invoices')),
    body: PageBody(
      children: [
        InfoCard(
          child: Column(
            children: [
              if (AppScope.of(context).repository.invoices.isEmpty)
                const ServiceState(message: 'No Bills Found', empty: true),
              for (final i in AppScope.of(context).repository.invoices)
                InvoiceItem(
                  i,
                  onTap: () => openPage(context, InvoiceDetails(i)),
                ),
            ],
          ),
        ),
      ],
    ),
  );
}

class InvoiceDetails extends StatelessWidget {
  const InvoiceDetails(this.invoice, {super.key});
  final Invoice invoice;
  @override
  Widget build(BuildContext context) {
    final repo = AppScope.of(context).repository;
    return Scaffold(
      appBar: AppBar(title: const Text('Invoice Details')),
      body: PageBody(
        children: [
          InfoCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const IconBubble(
                  Icons.description_outlined,
                  color: AppColors.purple,
                ),
                const SizedBox(height: 16),
                Text(invoice.id, style: Theme.of(context).textTheme.titleLarge),
                Text(dateLabel(invoice.date)),
                if (invoice.due != null)
                  Text('Due: ${dateLabel(invoice.due!)}'),
                if (invoice.paidAmount != null)
                  Text('Paid amount: ${money(invoice.paidAmount!)}'),
                if (invoice.paidAmount != null)
                  Text(
                    'Remaining due: ${money(
                      (invoice.amount - invoice.paidAmount!).clamp(
                        0,
                        invoice.amount,
                      ),
                    )}',
                  ),
                const SizedBox(height: 12),
                StatusBadge(
                  invoice.status ?? (invoice.paid ? 'Paid' : 'Due'),
                  color: invoice.paid ? AppColors.green : AppColors.red,
                ),
                const Divider(height: 32),
                Text(repo.customer.name),
                Text(repo.customer.id),
                const SizedBox(height: 24),
                if (AppScope.of(context).demoMode)
                  Text('${repo.plan.name} • Monthly internet'),
                const Divider(height: 32),
                Text(
                  'Total  ${money(invoice.amount)}',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 16),
                DocumentAction(invoice.id),
                Text(
                  AppScope.of(context).demoMode
                      ? 'Sample invoice • not a tax document'
                      : 'Invoice details supplied by your ISP',
                  style: TextStyle(color: AppColors.muted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class PaymentHistoryScreen extends StatelessWidget {
  /// [embedded] renders the list without its own app bar (customer shell
  /// tab); pushed routes keep the titled app bar and back affordance.
  const PaymentHistoryScreen({super.key, this.embedded = false});

  final bool embedded;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: embedded
        ? null
        : AppBar(title: const Text('Payment History')),
    body: PageBody(
      children: [
        InfoCard(
          child: Column(
            children: [
              if (AppScope.of(context).repository.payments.isEmpty)
                const ServiceState(message: 'No payments found', empty: true),
              for (final p in AppScope.of(context).repository.payments)
                InkWell(
                  onTap: () => openPage(context, ReceiptScreen(p)),
                  child: PaymentItem(p),
                ),
            ],
          ),
        ),
      ],
    ),
  );
}
