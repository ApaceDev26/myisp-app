import '../core/services/app_state.dart';

import 'package:flutter/material.dart';

import '../features/home/home_screen.dart';
import '../features/billing/billing_screen.dart';
import '../features/support/support_screen.dart';
import '../features/account/account_screen.dart';
import '../features/invoices/invoices_screen.dart';
import '../core/localization/app_strings.dart';
import '../core/widgets/async_panel.dart';

/// Simplified customer shell: Home / Bills / Payments / Support / Profile.
///
/// Tabs are assembled from the *existing* feature flags
/// ([AppState.feature]): a feature-disabled module is not rendered at all —
/// neither as a greyed entry nor as an empty slot — and the bar, the stack
/// and the selection all reflow together.
class AppShell extends StatefulWidget {
  const AppShell({super.key});
  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  String _tabId = 'home';

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final billing = state.feature('billing');
    final payments = state.feature('payments');

    final tabs = <({String id, Widget screen, NavigationDestination dest})>[
      (
        id: 'home',
        screen: DashboardGate(
          child: HomeScreen(
            onSupport: () => setState(() => _tabId = 'support'),
            onGoToTab: (id) => setState(() => _tabId = id),
          ),
        ),
        dest: NavigationDestination(
          icon: Icon(Icons.home_outlined),
          selectedIcon: Icon(Icons.home),
          label: AppStrings.text(context, 'Home'),
        ),
      ),
      if (billing)
        (
          id: 'bills',
          screen: const FeatureGate(
            'billing',
            child: DashboardGate(child: BillsScreen()),
          ),
          dest: NavigationDestination(
            icon: Icon(Icons.description_outlined),
            label: AppStrings.text(context, 'Bills'),
          ),
        ),
      if (payments)
        (
          id: 'payments',
          screen: const DashboardGate(
            child: PaymentHistoryScreen(embedded: true),
          ),
          dest: NavigationDestination(
            icon: const Icon(Icons.account_balance_wallet_outlined),
            label: AppStrings.text(context, 'Payments'),
          ),
        ),
      (
        id: 'support',
        screen: const SupportScreen(),
        dest: NavigationDestination(
          icon: Icon(Icons.headset_mic_outlined),
          label: AppStrings.text(context, 'Support'),
        ),
      ),
      (
        id: 'profile',
        screen: const AccountScreen(),
        dest: NavigationDestination(
          icon: Icon(Icons.person_outline),
          label: AppStrings.text(context, 'Profile'),
        ),
      ),
    ];

    // A tab can vanish when its feature turns off (e.g. a mid-session plan
    // change): fall back to Home so the selection can never dangle.
    var index = tabs.indexWhere((tab) => tab.id == _tabId);
    if (index < 0) index = 0;

    return Scaffold(
      body: SafeArea(
        child: IndexedStack(
          index: index,
          children: [for (final tab in tabs) tab.screen],
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: index,
        onDestinationSelected: (v) => setState(() => _tabId = tabs[v].id),
        destinations: [for (final tab in tabs) tab.dest],
      ),
    );
  }
}
