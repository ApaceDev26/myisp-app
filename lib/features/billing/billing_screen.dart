import '../../core/services/external_links.dart';

import 'package:flutter/material.dart';

import '../../core/widgets/components.dart';
import '../../core/services/app_state.dart';
import '../invoices/invoices_screen.dart';
import '../../core/models/portal_models.dart';
import '../../core/widgets/async_panel.dart';
import '../self_service/portal_screens.dart';

class AmountCard extends StatelessWidget {
  const AmountCard({super.key});
  @override
  Widget build(BuildContext context) {
    if (AppScope.of(context).dashboard?.hasBill == false) {
      return const ServiceState(
        message: 'No current bill available',
        empty: true,
      );
    }
    final b = AppScope.of(context).repository.bill;
    final days = b.due.difference(DateTime.now()).inDays;
    return InfoCard(
      child: Column(
        children: [
          Row(
            children: [
              const IconBubble(Icons.receipt_long),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Current Bill Amount',
                      style: TextStyle(fontSize: 12),
                    ),
                    Text(
                      money(b.amount),
                      style: const TextStyle(
                        fontSize: 30,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      'Due on ${dateLabel(b.due)}',
                      style: const TextStyle(
                        color: AppColors.muted,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          DetailRows({
            'Due amount': money(b.outstanding),
            'Billing month': dateLabel(b.billingMonth ?? b.due),
            'Payment status': b.status,
          }),
          const SizedBox(height: 14),
          Align(
            alignment: Alignment.centerRight,
            child: StatusBadge(
              days >= 0 ? '$days days left' : 'Overdue',
              color: AppColors.red,
            ),
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.background,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                const Icon(Icons.verified_outlined, color: AppColors.green),
                const SizedBox(width: 10),
                Expanded(child: Text('Previous Due: ${money(b.previousDue)}')),
                Text(
                  b.previousDue == 0 ? 'All clear!' : 'Outstanding',
                  style: const TextStyle(fontSize: 11, color: AppColors.muted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class BillsScreen extends StatelessWidget {
  const BillsScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final invoices = state.repository.invoices;
    return RefreshIndicator(
      onRefresh: () async {
        try {
          await state.loadDashboard(refresh: true);
        } catch (_) {
          // DashboardGate renders the error/retry state after a failed
          // refresh; the gesture itself must never surface a raw error.
        }
      },
      child: PageBody(
        children: [
          const SectionTitle('Your Bills'),
          TextButton(
            onPressed: () => openPage(context, const PaymentHistoryScreen()),
            child: const Text('Payment history / receipts'),
          ),
          const AmountCard(),
          PrimaryButton(
            'Pay Bill  →',
            onPressed: () => openPage(context, const BillPaymentScreen()),
          ),
          const SizedBox(height: 20),
          SectionTitle(
            'Previous Bills',
            onViewAll: () => openPage(context, const InvoicesScreen()),
          ),
          if (invoices.isEmpty)
            const ServiceState(message: 'No Bills Found', empty: true)
          else
            InfoCard(
              child: Column(
                children: [
                  for (final i in invoices)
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
}

class BillPaymentScreen extends StatefulWidget {
  const BillPaymentScreen({super.key});
  @override
  State<BillPaymentScreen> createState() => _BillPaymentScreenState();
}

class _BillPaymentScreenState extends State<BillPaymentScreen> {
  int selected = 0;
  String bank = 'bKash';
  @override
  Widget build(BuildContext context) => !AppScope.of(context).demoMode
      ? PortalPage(
          'Bill Payment',
          children: [
            const Text(
              'Online payment is not available yet. Contact your ISP for its accepted payment methods.',
            ),
            AsyncPanel(
              load: AppScope.of(context).service.configuration,
              builder: (c) => DetailRows({
                'Support phone': c.phone,
                'Email': c.email,
                'Website': c.liveChatUrl,
              }),
            ),
          ],
        )
      : Scaffold(
          appBar: AppBar(title: const Text('Bill Payment')),
          body: PageBody(
            children: [
              const AmountCard(),
              const SectionTitle('Select Payment Method'),
              for (var i = 0; i < 4; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Material(
                    color: AppColors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: BorderSide(
                        color: selected == i ? AppColors.blue : AppColors.line,
                      ),
                    ),
                    child: ListTile(
                      onTap: i == 2 ? null : () => setState(() => selected = i),
                      leading: IconBubble(
                        [
                          Icons.credit_card,
                          Icons.phone_android,
                          Icons.account_balance_wallet_outlined,
                          Icons.account_balance_outlined,
                        ][i],
                        color: [
                          AppColors.blue,
                          AppColors.green,
                          AppColors.purple,
                          AppColors.blue,
                        ][i],
                      ),
                      title: Text(
                        [
                          'Credit / Debit Card',
                          'Mobile Banking',
                          'Wallet',
                          'Bank Payment',
                        ][i],
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      subtitle: Text(
                        [
                          'Visa, Mastercard, Amex',
                          'bKash, Nagad, Rocket',
                          'My ISP Wallet (Coming Soon)',
                          'Bank transfer through your ISP',
                        ][i],
                        style: const TextStyle(
                          fontSize: 11,
                          color: AppColors.muted,
                        ),
                      ),
                      trailing: Icon(
                        selected == i
                            ? Icons.radio_button_checked
                            : Icons.radio_button_off,
                        color: i == 2 ? AppColors.muted : AppColors.blue,
                      ),
                    ),
                  ),
                ),
              if (selected == 1)
                Wrap(
                  spacing: 8,
                  children: [
                    for (final name in ['bKash', 'Nagad', 'Rocket'])
                      ChoiceChip(
                        label: Text(name),
                        selected: bank == name,
                        onSelected: (_) => setState(() => bank = name),
                      ),
                  ],
                ),
              const SizedBox(height: 24),
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Total Amount',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  Text(
                    money(AppScope.of(context).repository.bill.outstanding),
                    style: const TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.w800,
                      color: AppColors.blue,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              if (!AppScope.of(context).demoMode)
                RemoteActionButton(
                  'Pay Now',
                  validate: () =>
                      AppScope.of(context).repository.bill.outstanding > 0,
                  action: () async {
                    final state = AppScope.of(context);
                    final session = await state.service.requestPayment(
                      PaymentRequest(
                        state.repository.bill.id,
                        selected == 0
                            ? 'card'
                            : selected == 3
                            ? 'bank'
                            : bank.toLowerCase(),
                      ),
                    );
                    await openExternal(session.checkoutUrl);
                  },
                )
              else
                PrimaryButton(
                  'Pay Now  →',
                  onPressed: () => demoNotice(
                    context,
                    'Payment preview',
                    'Selected: ${selected == 0
                        ? 'Credit / Debit Card'
                        : selected == 3
                        ? 'Bank Payment'
                        : bank}. No payment gateway is connected. No money has been charged.',
                  ),
                ),
              const SizedBox(height: 18),
              const Row(
                children: [
                  Icon(Icons.shield_outlined, size: 16, color: AppColors.muted),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Secure checkout will be provided by the payment gateway. Demo mode does not collect payment details.',
                      style: TextStyle(fontSize: 11, color: AppColors.muted),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
}
