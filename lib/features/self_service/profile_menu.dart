import 'package:flutter/material.dart';

import '../../core/services/app_state.dart';
import '../../core/widgets/components.dart';
import '../../core/widgets/async_panel.dart';
import '../../core/localization/app_strings.dart';
import '../account/change_phone_screen.dart';
import 'portal_screens.dart';

class ProfileMenu extends StatelessWidget {
  const ProfileMenu({super.key});
  @override
  Widget build(BuildContext context) => InfoCard(
    child: Column(
      children: [
        for (final e in <String, Widget>{
          'Settings': const ProfileSettingsScreen(),
          'Notifications': const NotificationsScreen(),
          'Refer & Earn': const ReferralScreen(),
          'Offers': const OffersScreen(),
          'Router & ONU': const EquipmentScreen(),
          'Service Requests': const ServiceRequestsScreen(),
          'New Connection': const NewConnectionScreen(),
        }.entries)
          ListTile(
            enabled:
                pageFeature(e.key) == null ||
                AppScope.of(context).feature(pageFeature(e.key)!),
            title: Text(AppStrings.text(context, e.key)),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => openPage(context, e.value),
          ),
      ],
    ),
  );
}

class LiveProfile extends StatelessWidget {
  const LiveProfile({super.key});
  @override
  Widget build(BuildContext context) => PageBody(
    children: [
      const SectionTitle('Profile'),
      AsyncPanel(
        load: AppScope.of(context).service.profile,
        builder: (c) => InfoCard(
          child: Column(
            children: [
              if (c.photoUrl != null)
                ClipOval(
                  child: Image.network(
                    c.photoUrl!,
                    width: 64,
                    height: 64,
                    fit: BoxFit.cover,
                    errorBuilder: (_, e, s) =>
                        const IconBubble(Icons.person_outline),
                  ),
                )
              else
                const IconBubble(Icons.person_outline),
              Text(c.name, style: Theme.of(context).textTheme.titleLarge),
              DetailRows({
                'Customer ID': c.id,
                'Mobile': c.phone,
                'Email': c.email,
                'Address': c.address,
                'Connection address': c.connectionAddress,
                'Account status': c.accountStatus,
                'Joined': c.joined?.toLocal(),
                'Expiry': c.expiry?.toLocal(),
              }),
              AsyncPanel(
                load: AppScope.of(context).service.currentPackage,
                builder: (p) => Text('Current package: ${p.name}'),
              ),
            ],
          ),
        ),
      ),
      const ProfileMenu(),
      InfoCard(
        child: ListTile(
          leading: const Icon(Icons.phone_android_outlined),
          title: const Text('Change mobile number'),
          subtitle: const Text('A code is sent to your new number'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => openPage(context, const ChangePhoneScreen()),
        ),
      ),
      PrimaryButton(
        'Log out',
        onPressed: () async {
          final state = AppScope.of(context);
          final yes = await showDialog<bool>(
            context: context,
            builder: (c) => AlertDialog(
              title: const Text('Log out?'),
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
          if (yes == true) state.logout();
        },
      ),
    ],
  );
}
