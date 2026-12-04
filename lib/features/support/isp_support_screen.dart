import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../core/models/portal_models.dart';
import '../../core/services/app_state.dart';
import '../../core/widgets/async_panel.dart';
import '../../core/widgets/components.dart';
import '../../navigation/module_scaffold.dart';

/// Read-only tenant staff inbox. The service resolves tenant identity and
/// enforces support.view + the support_tickets feature before querying.
class IspSupportScreen extends StatefulWidget {
  const IspSupportScreen({super.key});

  @override
  State<IspSupportScreen> createState() => _IspSupportScreenState();
}

class _IspSupportScreenState extends State<IspSupportScreen> {
  final _search = TextEditingController();
  String _status = 'All';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final service = AppScope.of(context).service;
    return ModuleScaffold(
      title: 'Support Tickets',
      subtitle: 'Tickets for your ISP',
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 24),
        children: [
          TextField(
            controller: _search,
            decoration: const InputDecoration(
              labelText: 'Search tickets',
              prefixIcon: Icon(Icons.search),
              border: OutlineInputBorder(),
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _status,
            decoration: const InputDecoration(
              labelText: 'Status',
              border: OutlineInputBorder(),
            ),
            items:
                const [
                      'All',
                      'Open',
                      'Pending',
                      'In Progress',
                      'Technician Assigned',
                      'Resolved',
                      'Closed',
                    ]
                    .map(
                      (status) =>
                          DropdownMenuItem(value: status, child: Text(status)),
                    )
                    .toList(),
            onChanged: (value) => setState(() => _status = value ?? 'All'),
          ),
          const SizedBox(height: 12),
          AsyncPanel<List<SupportTicket>>(
            load: service.loadIspSupportTickets,
            empty: (tickets) => tickets.isEmpty,
            emptyLabel: 'No support tickets yet',
            builder: (tickets) {
              final query = _search.text.trim().toLowerCase();
              final shown = tickets.where((ticket) {
                final matchesText =
                    query.isEmpty ||
                    ticket.subject.toLowerCase().contains(query) ||
                    ticket.message.toLowerCase().contains(query) ||
                    ticket.id.toLowerCase().contains(query);
                final matchesStatus =
                    _status == 'All' ||
                    ticket.status.toLowerCase().replaceAll('_', ' ') ==
                        _status.toLowerCase();
                return matchesText && matchesStatus;
              }).toList();
              if (shown.isEmpty) {
                return const ServiceState(
                  message: 'No tickets match these filters',
                  empty: true,
                );
              }
              return Column(
                children: [
                  for (final ticket in shown)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: InfoCard(
                        child: ListTile(
                          minVerticalPadding: 12,
                          title: Text(
                            ticket.subject,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text(
                              '${ticket.priority.toUpperCase()} · ${dateLabel(ticket.date)}',
                            ),
                          ),
                          trailing: StatusBadge(
                            ticket.status.replaceAll('_', ' '),
                            color: AppColors.blue,
                          ),
                          onTap: () => Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) =>
                                  IspSupportTicketScreen(ticketId: ticket.id),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class IspSupportTicketScreen extends StatelessWidget {
  const IspSupportTicketScreen({required this.ticketId, super.key});

  final String ticketId;

  @override
  Widget build(BuildContext context) {
    final service = AppScope.of(context).service;
    return Scaffold(
      appBar: AppBar(title: const Text('Ticket details')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          AsyncPanel<TicketDetail>(
            load: () => service.loadIspSupportTicket(ticketId),
            builder: (detail) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                InfoCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          StatusBadge(
                            detail.ticket.status.replaceAll('_', ' '),
                            color: AppColors.blue,
                          ),
                          StatusBadge(
                            detail.ticket.priority,
                            color: AppColors.purple,
                          ),
                          StatusBadge(detail.category),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Text(
                        detail.ticket.subject,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Opened ${dateLabel(detail.ticket.date)}',
                        style: const TextStyle(color: AppColors.muted),
                      ),
                      const Divider(height: 28),
                      SelectableText(detail.ticket.message),
                    ],
                  ),
                ),
                const SectionTitle('Conversation'),
                if (detail.history.isEmpty)
                  const ServiceState(message: 'No replies yet', empty: true)
                else
                  for (final event in detail.history)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: InfoCard(
                        child: ListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(event.message),
                          subtitle: Text(
                            '${event.author ?? 'Update'} · ${dateLabel(event.date)}',
                          ),
                          leading: const Icon(Icons.forum_outlined),
                        ),
                      ),
                    ),
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    'Replies and ticket changes are managed in the ISP web workspace.',
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
