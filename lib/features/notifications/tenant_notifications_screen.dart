import 'package:flutter/material.dart';

import '../../core/models/tenant.dart';
import '../../core/models/workspace_account.dart';
import '../../core/services/app_state.dart';
import '../../core/widgets/async_panel.dart';
import '../../core/widgets/components.dart';
import '../../navigation/module_scaffold.dart';

/// Tenant-staff notification inbox backed by `staff_notification_inbox` and
/// `staff_notification_set_read`. Every row is the signed-in staff member's
/// own recipient row; customer recipients are never reused.
class TenantNotificationsScreen extends StatefulWidget {
  const TenantNotificationsScreen({super.key});

  @override
  State<TenantNotificationsScreen> createState() =>
      _TenantNotificationsScreenState();
}

class _TenantNotificationsScreenState extends State<TenantNotificationsScreen> {
  Future<List<TenantNotification>>? _future;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _future ??= _load();
  }

  Future<List<TenantNotification>> _load() =>
      AppScope.of(context).service.loadTenantNotifications();

  void _retry() {
    setState(() {
      _future = _load();
    });
  }

  Future<void> _setRead(TenantNotification item, bool read) async {
    if (item.read == read) return;
    final service = AppScope.of(context).service;
    try {
      if (read) {
        await service.markTenantNotificationRead(item.id);
      } else {
        await service.markTenantNotificationUnread(item.id);
      }
      if (mounted) _retry();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              error is PortalFailure
                  ? error.message
                  : 'Could not update this notification.',
            ),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) => ModuleScaffold(
    title: 'Notifications',
    subtitle: 'Tenant workspace',
    actions: [
      IconButton(
        tooltip: 'Refresh',
        onPressed: _retry,
        icon: const Icon(Icons.refresh, size: 22),
      ),
    ],
    body: FutureBuilder<List<TenantNotification>>(
      future: _future ?? _load(),
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return Padding(
            padding: const EdgeInsets.all(18),
            child: LoadingCards(),
          );
        }
        if (snapshot.hasError) {
          final error = snapshot.error;
          return ListView(
            padding: const EdgeInsets.all(18),
            children: [
              ServiceState(
                message: error is PortalFailure ? error.message : 'Notifications could not be loaded. Check your connection and retry.',
                onRetry: _retry,
              ),
            ],
          );
        }
        final items = snapshot.data ?? const <TenantNotification>[];
        if (items.isEmpty) {
          return ListView(
            padding: const EdgeInsets.all(18),
            children: [
              ServiceState(message: 'No notifications yet.', empty: true),
            ],
          );
        }
        final unread = items.where((n) => !n.read).length;
        return ListView(
          padding: const EdgeInsets.all(18),
          children: [
            Text(
              unread == 0 ? 'All caught up' : '$unread unread',
              style: const TextStyle(
                color: AppColors.muted,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 10),
            for (final item in items)
              InfoCard(
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    item.read
                        ? Icons.notifications_none
                        : Icons.notifications_active,
                    color: item.read ? AppColors.muted : AppColors.blue,
                  ),
                  title: Text(
                    item.title,
                    style: TextStyle(
                      fontWeight: item.read ? FontWeight.w600 : FontWeight.w800,
                    ),
                  ),
                  subtitle: Text(item.body),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (!item.read)
                        const StatusBadge('New', color: AppColors.blue),
                      if (item.read)
                        IconButton(
                          tooltip: 'Mark unread',
                          icon: const Icon(
                            Icons.mark_email_unread_outlined,
                            size: 20,
                          ),
                          onPressed: () => _setRead(item, false),
                        ),
                    ],
                  ),
                  onTap: () => _setRead(item, true),
                ),
              ),
          ],
        );
      },
    ),
  );
}
