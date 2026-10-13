import 'package:flutter/material.dart';

import '../../core/widgets/components.dart';
import '../../core/services/app_state.dart';
import '../account/account_screen.dart';
import '../billing/billing_screen.dart';
import '../invoices/invoices_screen.dart';
import '../usage/usage_screen.dart';
import '../packages/packages_screen.dart';
import '../self_service/portal_screens.dart';
import '../self_service/dashboard_extras.dart';

/// Customer home: intentionally simpler than the ISP workspace screens.
///
/// Order follows the customer journey — greeting, service status, current
/// package, current bill (with the existing pay flow), then quick modules.
/// Every action opens an existing screen or switches to an existing tab;
/// nothing here is a stub or demo-only widget.
class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.onSupport, this.onGoToTab});

  final VoidCallback onSupport;

  /// Switches the customer shell to an existing tab. Null only when the
  /// screen is pumped standalone (tests), where tiles fall back to pushing
  /// an equivalent route.
  final void Function(String tabId)? onGoToTab;

  void _go(BuildContext context, String tabId, String title, Widget page) {
    final go = onGoToTab;
    if (go != null) {
      go(tabId);
      return;
    }
    openPage(
      context,
      Scaffold(
        appBar: AppBar(title: Text(title)),
        body: page,
      ),
    );
  }

  /// Equal-width tile row that reflows when feature-gated tiles are absent.
  Widget _tileRow(List<Widget> tiles) => Row(
    children: [
      for (var i = 0; i < tiles.length; i++) ...[
        if (i > 0) const SizedBox(width: 8),
        Expanded(child: tiles[i]),
      ],
    ],
  );

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final r = state.repository;
    final billing = state.feature('billing');
    final payments = state.feature('payments');
    final packages = state.feature('packages');
    final outstanding = r.bill.outstanding;
    final daysLeft = r.bill.due.difference(DateTime.now()).inDays;
    return RefreshIndicator(
      onRefresh: () async {
        try {
          await state.loadDashboard(refresh: true);
        } catch (_) {
          // DashboardGate renders the error/retry state after a failed
          // refresh; the gesture itself must never surface a raw error.
        }
      },
      child: SingleChildScrollView(
        child: Column(
          children: [
            GradientHeader(
              child: Row(
                children: [
                  InkWell(
                    borderRadius: BorderRadius.circular(24),
                    onTap: onGoToTab == null
                        ? null
                        : () => onGoToTab!('profile'),
                    child: const CircleAvatar(
                      radius: 24,
                      backgroundColor: AppColors.white,
                      child: Icon(
                        Icons.person,
                        color: AppColors.bright,
                        size: 32,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'My ISP',
                          style: TextStyle(
                            color: AppColors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const Text(
                          'Hello, welcome back',
                          style: TextStyle(
                            color: AppColors.white,
                            fontSize: 12,
                          ),
                        ),
                        Text(
                          r.customer.name,
                          style: const TextStyle(
                            color: AppColors.white,
                            fontSize: 21,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        if (r.customer.phone.isNotEmpty)
                          Text(
                            r.customer.phone,
                            style: const TextStyle(
                              color: AppColors.white,
                              fontSize: 12,
                            ),
                          ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Notifications',
                    onPressed: () =>
                        openPage(context, const NotificationsScreen()),
                    icon: const Icon(
                      Icons.notifications_none,
                      color: AppColors.white,
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  const ConnectionStatusCard(),
                  if (!AppScope.of(context).demoMode) const ActiveOutageAlert(),
                  if (AppScope.of(context).dashboard?.hasPlan != false)
                    PackageCard(r.plan, current: true),
                  if (AppScope.of(context).dashboard?.hasBill != false)
                    InfoCard(
                      child: IntrinsicHeight(
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const IconBubble(
                                    Icons.calendar_month_outlined,
                                  ),
                                  const SizedBox(height: 8),
                                  const Text(
                                    'Current Bill',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: AppColors.muted,
                                    ),
                                  ),
                                  Text(
                                    dateLabel(r.bill.due),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  Text(
                                    daysLeft >= 0
                                        ? '$daysLeft days left'
                                        : 'Due date passed',
                                    style: const TextStyle(fontSize: 11),
                                  ),
                                ],
                              ),
                            ),
                            const VerticalDivider(width: 24),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Amount due',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: AppColors.muted,
                                    ),
                                  ),
                                  Text(
                                    money(outstanding),
                                    style: TextStyle(
                                      fontSize: 25,
                                      fontWeight: FontWeight.w800,
                                      color: outstanding > 0
                                          ? AppColors.red
                                          : AppColors.green,
                                    ),
                                  ),
                                  // Pay action only because the existing
                                  // customer payment flow supports it.
                                  TextButton.icon(
                                    onPressed: () => openPage(
                                      context,
                                      const BillPaymentScreen(),
                                    ),
                                    icon: const Icon(
                                      Icons.account_balance_wallet_outlined,
                                      size: 15,
                                    ),
                                    label: const Text(
                                      'Pay Bill',
                                      style: TextStyle(fontSize: 12),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  _tileRow([
                    if (billing)
                      ActionTile(
                        'Bills',
                        Icons.description_outlined,
                        () =>
                            _go(context, 'bills', 'Bills', const BillsScreen()),
                        filled: true,
                      ),
                    if (payments)
                      ActionTile(
                        'Payment History',
                        Icons.account_balance_wallet_outlined,
                        () {
                          final go = onGoToTab;
                          if (go != null) {
                            go('payments');
                          } else {
                            openPage(context, const PaymentHistoryScreen());
                          }
                        },
                        filled: true,
                        color: AppColors.cyan,
                      ),
                    ActionTile(
                      'Support',
                      Icons.headset_mic_outlined,
                      onSupport,
                      filled: true,
                      color: AppColors.purple,
                    ),
                    ActionTile(
                      'Profile',
                      Icons.person_outline,
                      () => _go(
                        context,
                        'profile',
                        'Profile',
                        const AccountScreen(),
                      ),
                    ),
                  ]),
                  const SizedBox(height: 8),
                  _tileRow([
                    if (packages)
                      ActionTile(
                        'Packages',
                        Icons.wifi,
                        () => openPage(context, const PackagesScreen()),
                      ),
                    ActionTile(
                      'Usage',
                      Icons.bar_chart,
                      () => openPage(context, const UsageScreen()),
                    ),
                  ]),
                  const SizedBox(height: 16),
                  if (AppScope.of(context).demoMode)
                    const UsageSummary()
                  else
                    const Text('Usage telemetry is not available yet.'),
                  const DashboardExtras(),
                  if (AppScope.of(context).demoMode)
                    const Text(
                      'Demo workspace • sample data',
                      style: TextStyle(color: AppColors.muted, fontSize: 11),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
