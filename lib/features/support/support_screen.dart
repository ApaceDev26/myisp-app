import 'package:flutter/material.dart';

import '../../core/widgets/components.dart';
import '../../core/widgets/async_panel.dart';
import '../../core/services/app_state.dart';
import '../../core/models/models.dart';
import '../invoices/invoices_screen.dart';
import '../packages/packages_screen.dart';
import '../self_service/portal_screens.dart';
import '../self_service/ticket_screens.dart';

class SupportScreen extends StatelessWidget {
  const SupportScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final r = state.repository;
    return PageBody(
      children: [
        const Row(
          children: [
            IconBubble(Icons.headset_mic_outlined),
            SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Support & Account',
                    style: TextStyle(fontSize: 21, fontWeight: FontWeight.w800),
                  ),
                  Text(
                    'We’re here to help you',
                    style: TextStyle(color: AppColors.muted),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),
        Row(
          children: [
            Expanded(
              child: ActionTile(
                'Support Ticket',
                Icons.chat_bubble_outline,
                () => openPage(context, const TicketsScreen()),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: ActionTile(
                'Package Upgrade',
                Icons.arrow_circle_up_outlined,
                () => openPage(context, const PackagesScreen()),
                color: AppColors.green,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: ActionTile(
                'FAQ',
                Icons.description_outlined,
                () => openPage(context, const FaqScreen()),
                color: AppColors.purple,
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        for (final entry in <String, Widget>{
          'Contact Support': const ContactSupportScreen(),
          'Service Requests': const ServiceRequestsScreen(),
          'Maintenance & Outage': const MaintenanceScreen(),
        }.entries)
          InfoCard(
            child: ListTile(
              title: Text(entry.key),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => openPage(context, entry.value),
            ),
          ),
        if (state.demoMode || state.dashboard != null) ...[
          SectionTitle(
            'Recent Invoices',
            onViewAll: () => openPage(context, const InvoicesScreen()),
          ),
          if (r.invoices.isEmpty)
            const ServiceState(message: 'No Bills Found', empty: true)
          else
            InfoCard(
              child: Column(
                children: [
                  for (final i in r.invoices.take(3))
                    InvoiceItem(
                      i,
                      onTap: () => openPage(context, InvoiceDetails(i)),
                    ),
                ],
              ),
            ),
          SectionTitle(
            'Payment History',
            onViewAll: () => openPage(context, const PaymentHistoryScreen()),
          ),
          if (r.payments.isEmpty)
            const ServiceState(message: 'No payments found', empty: true)
          else
            InfoCard(
              child: Column(
                children: [
                  for (final p in r.payments.take(3)) PaymentItem(p),
                ],
              ),
            ),
        ],
      ],
    );
  }
}

class TicketsScreen extends StatelessWidget {
  const TicketsScreen({super.key});
  @override
  Widget build(BuildContext context) => !AppScope.of(context).demoMode
      ? const LiveTicketsScreen()
      : Scaffold(
          appBar: AppBar(title: const Text('Support Tickets')),
          body: PageBody(
            children: [
              PrimaryButton(
                'Create ticket  +',
                onPressed: () => openPage(context, const CreateTicketScreen()),
              ),
              const SizedBox(height: 20),
              for (final t in AppScope.of(context).tickets)
                InfoCard(
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    onTap: () => openPage(context, TicketDetails(t)),
                    title: Text(t.subject),
                    subtitle: Text('${t.id} • ${dateLabel(t.date)}'),
                    trailing: StatusBadge(t.status, color: AppColors.blue),
                  ),
                ),
            ],
          ),
        );
}

class TicketDetails extends StatelessWidget {
  const TicketDetails(this.ticket, {super.key});
  final SupportTicket ticket;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Ticket Details')),
    body: PageBody(
      children: [
        InfoCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              StatusBadge(ticket.status, color: AppColors.blue),
              const SizedBox(height: 16),
              Text(
                ticket.subject,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              Text(
                '${ticket.id} • ${dateLabel(ticket.date)}',
                style: const TextStyle(color: AppColors.muted),
              ),
              const Divider(height: 32),
              Text(ticket.message),
              const SizedBox(height: 24),
              const Text(
                'Demo ticket • no request has been sent to an ISP.',
                style: TextStyle(color: AppColors.muted),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class CreateTicketScreen extends StatefulWidget {
  const CreateTicketScreen({super.key});
  @override
  State<CreateTicketScreen> createState() => _CreateTicketScreenState();
}

class _CreateTicketScreenState extends State<CreateTicketScreen> {
  final form = GlobalKey<FormState>();
  final subject = TextEditingController(), message = TextEditingController();
  @override
  void dispose() {
    subject.dispose();
    message.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Create Ticket')),
    body: PageBody(
      children: [
        InfoCard(
          child: Form(
            key: form,
            child: Column(
              children: [
                TextFormField(
                  controller: subject,
                  decoration: const InputDecoration(labelText: 'Subject'),
                  validator: (v) =>
                      (v?.trim().length ?? 0) < 3 ? 'Enter a subject' : null,
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: message,
                  minLines: 5,
                  maxLines: 8,
                  decoration: const InputDecoration(
                    labelText: 'Tell us what happened',
                  ),
                  validator: (v) => (v?.trim().length ?? 0) < 10
                      ? 'Please add at least 10 characters'
                      : null,
                ),
                const SizedBox(height: 20),
                PrimaryButton(
                  'Save demo ticket',
                  onPressed: () {
                    if (form.currentState!.validate()) {
                      AppScope.of(context)
                          .addTicket(subject.text.trim(), message.text.trim());
                      Navigator.pop(context);
                    }
                  },
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

class FaqScreen extends StatelessWidget {
  const FaqScreen({super.key});
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Frequently Asked Questions')),
    body: const PageBody(
      children: [
        InfoCard(
          child: Column(
            children: [
              ExpansionTile(
                title: Text('How do I pay my bill?'),
                children: [
                  Padding(
                    padding: EdgeInsets.all(16),
                    child: Text(
                      'Open Bills, choose Pay Bill, and select a payment method. Payments are currently a UI preview.',
                    ),
                  ),
                ],
              ),
              ExpansionTile(
                title: Text('My connection is slow. What can I do?'),
                children: [
                  Padding(
                    padding: EdgeInsets.all(16),
                    child: Text(
                      'Restart your router, check the cable connection, and test near the router. Create a support ticket if the issue continues.',
                    ),
                  ),
                ],
              ),
              ExpansionTile(
                title: Text('Can I change my package?'),
                children: [
                  Padding(
                    padding: EdgeInsets.all(16),
                    child: Text(
                      'Open Package Upgrade and select an available plan. In this preview, requests stay on this device for the current session.',
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
