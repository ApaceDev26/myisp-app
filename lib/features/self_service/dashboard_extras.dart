import 'package:flutter/material.dart';

import '../../core/models/portal_models.dart';
import '../../core/services/app_state.dart';
import '../../core/widgets/components.dart';
import '../../core/widgets/async_panel.dart';
import 'portal_screens.dart';

class ConnectionStatusCard extends StatelessWidget {
  const ConnectionStatusCard({super.key});
  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context), r = state.repository;
    final connection = state.dashboard?.connection;
    return InfoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconBubble(
                Icons.wifi,
                color: connection?.status == ConnectionStatus.online
                    ? AppColors.green
                    : AppColors.muted,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Internet connection',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              StatusBadge(
                connection?.status.name ?? 'Preview',
                color: connection?.status == ConnectionStatus.online
                    ? AppColors.green
                    : AppColors.muted,
              ),
            ],
          ),
          DetailRows({
            'Customer ID': r.customer.id,
            'Package': state.dashboard?.hasPlan == false
                ? 'No package assigned'
                : r.plan.name,
            'Monthly price': state.dashboard?.hasPlan == false
                ? null
                : money(r.plan.price),
            'Due amount': state.dashboard?.hasBill == false
                ? null
                : money(r.bill.outstanding),
            'Expiry': connection?.expiry == null
                ? null
                : dateLabel(connection!.expiry!),
          }),
        ],
      ),
    );
  }
}

class DashboardExtras extends StatelessWidget {
  const DashboardExtras({super.key});
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context), api = s.service;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionTitle('Recent payment'),
        if (s.repository.payments.isNotEmpty)
          InfoCard(child: PaymentItem(s.repository.payments.first))
        else
          const ServiceState(message: 'No payments found', empty: true),
        SectionTitle(
          'Current offer',
          onViewAll: () => openPage(context, const OffersScreen()),
        ),
        AsyncPanel(
          load: api.offers,
          empty: (v) => v.isEmpty,
          emptyLabel: 'No Offers Available',
          builder: (items) => InfoCard(
            child: ListTile(
              title: Text(items.first.title),
              subtitle: Text(items.first.description),
              onTap: () => openPage(context, const OffersScreen()),
            ),
          ),
        ),
        SectionTitle(
          'Latest ISP notice',
          onViewAll: () => openPage(context, const NotificationsScreen()),
        ),
        AsyncPanel(
          load: api.notifications,
          empty: (v) => v.isEmpty,
          emptyLabel: 'No notices',
          builder: (items) => InfoCard(
            child: ListTile(
              title: Text(items.first.title),
              subtitle: Text(items.first.body),
              onTap: () => openPage(context, const NotificationsScreen()),
            ),
          ),
        ),
        Text(
          'Open tickets: ${s.tickets.where((t) => !['Closed', 'Resolved'].contains(t.status)).length}',
        ),
        const SectionTitle('Support ticket status'),
        if (s.tickets.isEmpty)
          const ServiceState(message: 'No Support Tickets', empty: true)
        else
          for (final t in s.tickets.take(2))
            InfoCard(
              child: ListTile(title: Text(t.subject), subtitle: Text(t.status)),
            ),
      ],
    );
  }
}

class ConnectionDetailsCard extends StatelessWidget {
  const ConnectionDetailsCard({super.key});
  @override
  Widget build(BuildContext context) {
    final c = AppScope.of(context).dashboard?.connection;
    return InfoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionTitle('Connection Details'),
          if (c == null)
            const Text('Connection telemetry is not available.')
          else
            DetailRows({
              'Today usage': c.todayGb == null ? null : '${c.todayGb} GB',
              'Current session': c.sessionId,
              'Session duration': c.sessionDuration,
              'Last connected': c.lastConnected?.toLocal(),
              'IP address': c.ipAddress,
              'PPPoE username': c.pppoeUsername,
              'Account expiry': c.expiry?.toLocal(),
              'Connection uptime': c.uptime,
            }),
        ],
      ),
    );
  }
}

class ActiveOutageAlert extends StatelessWidget {
  const ActiveOutageAlert({super.key});
  @override
  Widget build(BuildContext context) => AsyncPanel(
    load: AppScope.of(context).service.maintenance,
    empty: (items) => !items.any((n) => n.status != MaintenanceStatus.resolved),
    emptyLabel: 'No Active Maintenance',
    builder: (items) => Column(
      children: [
        for (final n in items.where(
          (n) => n.status != MaintenanceStatus.resolved,
        ))
          NoticeCard(n),
      ],
    ),
  );
}
