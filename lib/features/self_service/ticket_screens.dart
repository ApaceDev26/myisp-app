import 'package:flutter/material.dart';

import '../../core/models/portal_models.dart';
import '../../core/models/models.dart';
import '../../core/services/app_state.dart';
import '../../core/widgets/components.dart';
import '../../core/widgets/async_panel.dart';
import 'portal_screens.dart';

class LiveTicketsScreen extends StatefulWidget {
  const LiveTicketsScreen({super.key});
  @override
  State<LiveTicketsScreen> createState() => _LiveTicketsScreenState();
}

class _LiveTicketsScreenState extends State<LiveTicketsScreen> {
  String filter = 'All';
  int revision = 0;
  @override
  Widget build(BuildContext context) => PortalPage(
    'Support Tickets',
    children: [
      PrimaryButton(
        'Create ticket  +',
        onPressed: () async {
          await Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const LiveCreateTicket()),
          );
          if (mounted) setState(() => revision++);
        },
      ),
      const SizedBox(height: 16),
      DropdownButtonFormField<String>(
        initialValue: filter,
        isExpanded: true,
        items: [
          for (final s in [
            'All',
            'Open',
            'Pending',
            'In Progress',
            'Technician Assigned',
            'Resolved',
            'Closed',
          ])
            DropdownMenuItem(value: s, child: Text(s)),
        ],
        onChanged: (v) => setState(() => filter = v!),
      ),
      const SizedBox(height: 16),
      AsyncPanel<List<SupportTicket>>(
        key: ValueKey(revision),
        load: AppScope.of(context).service.tickets,
        empty: (v) => v.isEmpty,
        emptyLabel: 'No Support Tickets',
        builder: (tickets) {
          final list = tickets
              .where(
                (t) =>
                    filter == 'All' ||
                    t.status.toLowerCase() == filter.toLowerCase(),
              )
              .toList();
          if (list.isEmpty) {
            return const ServiceState(
              message: 'No tickets match this filter',
              empty: true,
            );
          }
          return Column(
            children: [
              for (final t in list)
                InfoCard(
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(t.subject),
                    subtitle: Text('${t.id} • ${dateLabel(t.date)}'),
                    onTap: () => openPage(context, LiveTicketDetails(t.id)),
                    trailing: StatusBadge(t.status, color: AppColors.blue),
                  ),
                ),
            ],
          );
        },
      ),
    ],
  );
}

class LiveTicketDetails extends StatelessWidget {
  const LiveTicketDetails(this.id, {super.key});
  final String id;
  @override
  Widget build(BuildContext context) => PortalPage(
    'Ticket Details',
    children: [
      AsyncPanel(
        load: () => AppScope.of(context).service.ticket(id),
        builder: (d) => InfoCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                d.ticket.subject,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              StatusBadge(d.ticket.status),
              DetailRows({
                'Ticket ID': d.ticket.id,
                'Created': dateLabel(d.ticket.date),
                'Category': d.category,
                'Priority': d.ticket.priority,
                'Description': d.ticket.message,
                'Admin / technician reply': d.reply,
                'Technician': d.technician,
              }),
              const SectionTitle('Timeline'),
              TicketReplyForm(id),
              if (d.history.isEmpty) const Text('No updates yet'),
              for (final event in d.history)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.history),
                  title: Text(event.message),
                  subtitle: Text(
                    dateLabel(event.date) +
                        (event.author == null ? '' : ' • ${event.author!}'),
                  ),
                ),
            ],
          ),
        ),
      ),
    ],
  );
}

class LiveCreateTicket extends StatefulWidget {
  const LiveCreateTicket({super.key});
  @override
  State<LiveCreateTicket> createState() => _LiveCreateTicketState();
}

class _LiveCreateTicketState extends State<LiveCreateTicket> {
  final form = GlobalKey<FormState>();
  String category = complaintCategories.first,
      subject = '',
      description = '',
      priority = 'medium';
  @override
  Widget build(BuildContext context) => PortalPage(
    'Create Ticket',
    children: [
      InfoCard(
        child: Form(
          key: form,
          child: Column(
            children: [
              DropdownButtonFormField<String>(
                initialValue: category,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Category'),
                items: [
                  for (final c in complaintCategories)
                    DropdownMenuItem(value: c, child: Text(c)),
                ],
                onChanged: (v) => category = v!,
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                initialValue: priority,
                decoration: const InputDecoration(labelText: 'Priority'),
                items: [
                  for (final p in ['low', 'medium', 'high', 'urgent'])
                    DropdownMenuItem(value: p, child: Text(p)),
                ],
                onChanged: (p) => priority = p!,
              ),
              TextFormField(
                decoration: const InputDecoration(labelText: 'Subject'),
                validator: requiredValue,
                onChanged: (v) => subject = v,
              ),
              const SizedBox(height: 16),
              TextFormField(
                decoration: const InputDecoration(labelText: 'Description'),
                minLines: 4,
                maxLines: 8,
                validator: (v) => (v?.trim().length ?? 0) < 10
                    ? 'Please add at least 10 characters'
                    : null,
                onChanged: (v) => description = v,
              ),
              const SizedBox(height: 16),
              const OutlinedButton(
                onPressed: null,
                child: Text('Attach screenshot (not connected)'),
              ),
              const Text(
                'Optional uploads will be available when your ISP enables attachments.',
                style: TextStyle(color: AppColors.muted),
              ),
              const SizedBox(height: 20),
              RemoteActionButton(
                'Submit',
                validate: () => form.currentState!.validate(),
                action: () async {
                  await AppScope.of(context).service.createTicket(
                    TicketDraft(
                      category,
                      subject.trim(),
                      description.trim(),
                      priority: priority,
                    ),
                  );
                },
                onSuccess: () => Navigator.pop(context),
              ),
            ],
          ),
        ),
      ),
    ],
  );
}

class TicketReplyForm extends StatefulWidget {
  const TicketReplyForm(this.id, {super.key});
  final String id;
  @override
  State<TicketReplyForm> createState() => _TicketReplyFormState();
}

class _TicketReplyFormState extends State<TicketReplyForm> {
  final message = TextEditingController();
  @override
  void dispose() {
    message.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      TextField(
        controller: message,
        decoration: const InputDecoration(labelText: 'Reply to your ISP'),
        minLines: 2,
        maxLines: 5,
      ),
      RemoteActionButton(
        'Send reply',
        validate: () => message.text.trim().isNotEmpty,
        action: () =>
            AppScope.of(context).service.replyToTicket(widget.id, message.text),
        onSuccess: () => Navigator.pop(context),
      ),
    ],
  );
}
