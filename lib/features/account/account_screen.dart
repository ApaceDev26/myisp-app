import 'package:flutter/material.dart';

import '../../core/widgets/components.dart';
import '../../core/services/app_state.dart';
import '../self_service/profile_menu.dart';

class AccountScreen extends StatelessWidget {
  const AccountScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    if (!s.demoMode) return const LiveProfile();
    final c = s.repository.customer;
    return PageBody(
      children: [
        InfoCard(
          child: Column(
            children: [
              const IconBubble(Icons.person_outline),
              const SizedBox(height: 12),
              Text(c.name, style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 6),
              const StatusBadge('Active connection'),
              const SizedBox(height: 20),
              for (final entry in {
                'Customer ID': c.id,
                'Connection ID': c.connectionId,
                'Phone': c.phone,
                'Email': c.email,
                'Address': c.address,
                'Package': s.repository.plan.name,
              }.entries)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    entry.key,
                    style: const TextStyle(
                      color: AppColors.muted,
                      fontSize: 12,
                    ),
                  ),
                  subtitle: Text(
                    entry.value,
                    style: const TextStyle(color: AppColors.navy, fontSize: 15),
                  ),
                ),
            ],
          ),
        ),
        const Text(
          'Demo mode • sample account data',
          style: TextStyle(color: AppColors.muted),
        ),
        const SizedBox(height: 20),
        const ProfileMenu(),
        PrimaryButton(
          'Log out',
          onPressed: () async {
            final yes = await showDialog<bool>(
              context: context,
              builder: (c) => AlertDialog(
                title: const Text('Log out?'),
                content: const Text('Return to the welcome screen?'),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(c, false),
                    child: const Text('Cancel'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(c, true),
                    child: const Text('Log out'),
                  ),
                ],
              ),
            );
            if (yes == true) s.logout();
          },
        ),
      ],
    );
  }
}
