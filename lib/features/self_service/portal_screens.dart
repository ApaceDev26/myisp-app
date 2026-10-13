import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/models/portal_models.dart';
import '../../core/services/app_state.dart';
import '../../core/widgets/components.dart';
import '../../core/widgets/async_panel.dart';
import '../../core/localization/app_strings.dart';
import 'request_screens.dart';
import '../../core/services/external_links.dart';
export 'request_screens.dart';

class PortalPage extends StatelessWidget {
  const PortalPage(this.title, {super.key, required this.children});
  final String title;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(AppStrings.text(context, title))),
    body: pageFeature(title) == null
        ? PageBody(children: children)
        : FeatureGate(pageFeature(title)!, child: PageBody(children: children)),
  );
}

String? pageFeature(String title) => const {
  'Support Tickets': 'support_tickets',
  'Create Ticket': 'support_tickets',
  'Ticket Details': 'support_tickets',
  'Service Requests': 'service_requests',
  'Request Service': 'service_requests',
  'Notifications': 'notifications',
  'Offers': 'offers',
  'Payment History': 'payments',
}[title];

class DetailRows extends StatelessWidget {
  const DetailRows(this.values, {super.key});
  final Map<String, Object?> values;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final e in values.entries)
        if (e.value != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  e.key,
                  style: const TextStyle(color: AppColors.muted, fontSize: 12),
                ),
                const SizedBox(height: 4),
                SelectableText(e.value.toString()),
              ],
            ),
          ),
    ],
  );
}

class MaintenanceScreen extends StatelessWidget {
  const MaintenanceScreen({super.key});
  @override
  Widget build(BuildContext context) => PortalPage(
    'Maintenance & Outage',
    children: [
      AsyncPanel(
        load: AppScope.of(context).service.maintenance,
        empty: (v) => v.isEmpty,
        emptyLabel: 'No Active Maintenance',
        builder: (items) =>
            Column(children: [for (final n in items) NoticeCard(n)]),
      ),
    ],
  );
}

class NoticeCard extends StatelessWidget {
  const NoticeCard(this.notice, {super.key});
  final MaintenanceNotice notice;
  @override
  Widget build(BuildContext context) => InfoCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        StatusBadge(
          notice.status.name,
          color: notice.status == MaintenanceStatus.ongoing
              ? AppColors.red
              : AppColors.blue,
        ),
        const SizedBox(height: 12),
        Text(notice.title, style: Theme.of(context).textTheme.titleMedium),
        Text(notice.description),
        DetailRows({
          'Affected area': notice.area,
          'Start': notice.start.toLocal(),
          'Expected restoration': notice.restoration?.toLocal(),
          'Type': notice.emergency
              ? 'Emergency outage'
              : 'Scheduled maintenance',
        }),
      ],
    ),
  );
}

class OffersScreen extends StatelessWidget {
  const OffersScreen({super.key});
  @override
  Widget build(BuildContext context) => PortalPage(
    'Offers',
    children: [
      AsyncPanel(
        load: AppScope.of(context).service.offers,
        empty: (v) => v.isEmpty,
        emptyLabel: 'No Offers Available',
        builder: (items) => Column(
          children: [
            for (final o in items)
              InfoCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const IconBubble(Icons.local_offer_outlined),
                    const SizedBox(height: 12),
                    Text(
                      o.title,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    Text(o.description),
                    DetailRows({
                      'Discount': o.discount,
                      'Valid until': o.validUntil == null
                          ? null
                          : dateLabel(o.validUntil!),
                      'Applicable package': o.packageName,
                      'Promo code': o.promoCode,
                    }),
                    if (AppScope.of(context).demoMode &&
                        (o.validUntil == null ||
                            o.validUntil!.isAfter(DateTime.now())))
                      RemoteActionButton(
                        'Claim offer',
                        action: () async {
                          await AppScope.of(context).service.claimOffer(o.id);
                        },
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    ],
  );
}

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});
  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  int revision = 0;
  @override
  Widget build(BuildContext context) {
    final api = AppScope.of(context).service;
    return PortalPage(
      'Notifications',
      children: [
        RemoteActionButton(
          'Mark all as read',
          action: api.markAllRead,
          onSuccess: () => setState(() => revision++),
        ),
        const SizedBox(height: 16),
        AsyncPanel(
          key: ValueKey(revision),
          load: api.notifications,
          empty: (v) => v.isEmpty,
          emptyLabel: 'No notifications',
          builder: (items) => Column(
            children: [
              for (final n in items)
                InfoCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            n.read
                                ? Icons.notifications_none
                                : Icons.notifications_active,
                            color: n.read ? AppColors.muted : AppColors.blue,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              n.title,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(n.body),
                      Text(
                        dateLabel(n.date),
                        style: const TextStyle(color: AppColors.muted),
                      ),
                      if (!n.read)
                        RemoteActionButton(
                          'Mark as read',
                          action: () => api.markRead(n.id),
                          onSuccess: () => setState(() => revision++),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class ReferralScreen extends StatelessWidget {
  const ReferralScreen({super.key});
  @override
  Widget build(BuildContext context) => PortalPage(
    'Refer & Earn',
    children: [
      AsyncPanel(
        load: AppScope.of(context).service.referral,
        empty: (v) => v == null,
        builder: (value) {
          final r = value!;
          return InfoCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const IconBubble(Icons.card_giftcard),
                const SizedBox(height: 16),
                Text(r.code, style: Theme.of(context).textTheme.titleLarge),
                DetailRows({
                  'Successful referrals': r.successful,
                  'Pending referrals': r.pending,
                  'Earned reward / discount': r.reward,
                }),
                PrimaryButton(
                  'Copy referral to share',
                  onPressed: () async {
                    await Clipboard.setData(
                      ClipboardData(text: r.shareText ?? r.code),
                    );
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                            'Referral copied. Paste it into your preferred app.',
                          ),
                        ),
                      );
                    }
                  },
                ),
              ],
            ),
          );
        },
      ),
    ],
  );
}

class EquipmentScreen extends StatelessWidget {
  const EquipmentScreen({super.key});
  @override
  Widget build(BuildContext context) => PortalPage(
    'Router & ONU',
    children: [
      AsyncPanel(
        load: AppScope.of(context).service.equipment,
        empty: (v) => v == null,
        builder: (e) => InfoCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const IconBubble(Icons.router_outlined),
              DetailRows({
                'Router model': e!.routerModel,
                'ONU': e.onu,
                'Router status': e.routerStatus,
                'ONU status': e.onuStatus,
                'Signal strength': e.signal,
                'Optical power': e.opticalPower,
                'Connected devices': e.deviceCount,
                'Wi-Fi name': e.ssid,
              }),
              const Text(
                'Remote device controls require an authorized ISP service.',
              ),
              const SizedBox(height: 12),
              const PrimaryButton('Restart Router', onPressed: null),
              const SizedBox(height: 8),
              const PrimaryButton('Restart ONU', onPressed: null),
              const SizedBox(height: 8),
              const PrimaryButton('Change Wi-Fi Password', onPressed: null),
            ],
          ),
        ),
      ),
    ],
  );
}

class ContactSupportScreen extends StatelessWidget {
  const ContactSupportScreen({super.key});
  @override
  Widget build(BuildContext context) => PortalPage(
    'Contact Support',
    children: [
      AsyncPanel(
        load: AppScope.of(context).service.configuration,
        builder: (c) => InfoCard(
          child: Column(
            children: [
              for (final e in {
                'Call Support': c.phone,
                'WhatsApp': c.whatsapp,
                'Website': c.liveChatUrl,
                'Email': c.email,
              }.entries)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(e.key),
                  onTap: e.value == null
                      ? null
                      : () async {
                          try {
                            await openExternal(supportUri(e.key, e.value!));
                          } catch (_) {
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(
                                  content: Text(
                                    'Unable to open this contact. Use the copy button instead.',
                                  ),
                                ),
                              );
                            }
                          }
                        },
                  subtitle: Text(e.value ?? 'Not provided by ISP'),
                  trailing: e.value == null
                      ? null
                      : IconButton(
                          tooltip: 'Copy contact',
                          icon: const Icon(Icons.copy),
                          onPressed: () {
                            Clipboard.setData(ClipboardData(text: e.value!));
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('Contact copied')),
                            );
                          },
                        ),
                ),
              const Text(
                'Tap a contact to open your phone, email, WhatsApp or browser. You can also copy it.',
                style: TextStyle(color: AppColors.muted),
              ),
            ],
          ),
        ),
      ),
    ],
  );
}

class ServiceRequestsScreen extends StatefulWidget {
  const ServiceRequestsScreen({super.key});
  @override
  State<ServiceRequestsScreen> createState() => _ServiceRequestsScreenState();
}

class _ServiceRequestsScreenState extends State<ServiceRequestsScreen> {
  int revision = 0;
  @override
  Widget build(BuildContext context) => PortalPage(
    'Service Requests',
    children: [
      PrimaryButton(
        'New service request',
        onPressed: () async {
          await Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const ServiceRequestForm()),
          );
          if (mounted) setState(() => revision++);
        },
      ),
      const SizedBox(height: 16),
      AsyncPanel(
        key: ValueKey(revision),
        load: AppScope.of(context).service.serviceRequests,
        empty: (v) => v.isEmpty,
        emptyLabel: 'No service requests',
        builder: (items) => Column(
          children: [
            for (final r in items)
              InfoCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      r.type,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    StatusBadge(r.status),
                    DetailRows({
                      'Request ID': r.id,
                      'Created': dateLabel(r.created),
                      'Description': r.description,
                    }),
                  ],
                ),
              ),
          ],
        ),
      ),
    ],
  );
}

class ProfileSettingsScreen extends StatelessWidget {
  const ProfileSettingsScreen({super.key});
  @override
  Widget build(BuildContext context) => PortalPage(
    'Settings',
    children: [
      InfoCard(
        child: Column(
          children: [
            for (final e in <String, Widget>{
              'Edit Profile': const ProfileEditForm(),
              'Change Password': const PasswordForm(),
              'Language': const LanguageScreen(),
              'Notification Settings': const NotificationSettingsScreen(),
              'Privacy Policy': const LegalScreen(privacy: true),
              'Terms & Conditions': const LegalScreen(privacy: false),
              'About': const AboutScreen(),
              'Delete Account Request': const DeleteAccountForm(),
            }.entries)
              ListTile(
                title: Text(AppStrings.text(context, e.key)),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => openPage(context, e.value),
              ),
          ],
        ),
      ),
    ],
  );
}

class LanguageScreen extends StatelessWidget {
  const LanguageScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    return PortalPage(
      'Language',
      children: [
        InfoCard(
          child: Column(
            children: [
              for (final code in ['en', 'bn'])
                ListTile(
                  title: Text(code == 'en' ? 'English' : 'বাংলা'),
                  trailing: Icon(
                    state.language == code
                        ? Icons.radio_button_checked
                        : Icons.radio_button_off,
                  ),
                  onTap: () => state.setLanguage(code),
                ),
            ],
          ),
        ),
        const Text(
          'Language selection applies to navigation and self-service headings. Remaining copy falls back to English.',
        ),
      ],
    );
  }
}

class LegalScreen extends StatelessWidget {
  const LegalScreen({super.key, required this.privacy});
  final bool privacy;
  @override
  Widget build(BuildContext context) => PortalPage(
    privacy ? 'Privacy Policy' : 'Terms & Conditions',
    children: [
      AsyncPanel(
        load: AppScope.of(context).service.configuration,
        builder: (c) => InfoCard(
          child: SelectableText(
            (privacy ? c.privacyPolicy : c.terms) ??
                'Your ISP has not published this document yet.',
          ),
        ),
      ),
    ],
  );
}

class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});
  @override
  Widget build(BuildContext context) => const PortalPage(
    'About',
    children: [
      InfoCard(
        child: Column(
          children: [
            Text(
              'My ISP',
              style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800),
            ),
            Text('Customer self-service'),
            SizedBox(height: 16),
            Text(
              'Manage your connection, bills and support in one place. Services become available when your ISP connects its customer platform.',
            ),
          ],
        ),
      ),
    ],
  );
}

class NotificationSettingsScreen extends StatefulWidget {
  const NotificationSettingsScreen({super.key});
  @override
  State<NotificationSettingsScreen> createState() =>
      _NotificationSettingsScreenState();
}

class _NotificationSettingsScreenState
    extends State<NotificationSettingsScreen> {
  bool enabled = true;
  @override
  Widget build(BuildContext context) => PortalPage(
    'Notification Settings',
    children: [
      InfoCard(
        child: SwitchListTile(
          title: const Text('Service notifications'),
          subtitle: const Text(
            'Save to request your ISP notification preference.',
          ),
          value: enabled,
          onChanged: (v) => setState(() => enabled = v),
        ),
      ),
      RemoteActionButton(
        'Save',
        action: () =>
            AppScope.of(context).service.updateNotificationPreferences(enabled),
      ),
    ],
  );
}
