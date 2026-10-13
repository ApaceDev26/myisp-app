import 'package:flutter/material.dart';

import '../core/localization/app_strings.dart';
import '../core/models/user_context.dart';
import '../core/services/app_state.dart';
import '../core/theme/app_theme.dart';
import 'access_screens.dart';
import 'app_navigation.dart';
import 'module_scaffold.dart';
import 'route_guard.dart';

/// Mobile-first shell for admin and staff roles.
///
/// * narrow screens: bottom [NavigationBar] with the primary modules only
///   (never crowded) plus a "More" entry; every allowed module also lives in
///   the navigation drawer.
/// * wide/tablet screens: [NavigationRail] for primary modules + drawer.
///
/// Only items from [RoleNavigationConfig.allowedFor] are ever rendered, and
/// each one is wrapped in [GuardedModule], so direct navigation cannot bypass
/// the centralized [RouteGuard].
class RoleAppShell extends StatefulWidget {
  const RoleAppShell({super.key, required this.workspace});

  final AppWorkspace workspace;

  @override
  State<RoleAppShell> createState() => _RoleAppShellState();
}

class _RoleAppShellState extends State<RoleAppShell> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  String? _selectedId;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final allowed = RoleNavigationConfig.allowedFor(state.userContext);
    if (allowed.isEmpty) {
      return const AccessDeniedScreen(
        decision: RouteDecision(AccessDenial.noSections),
      );
    }
    if (_selectedId == null || !allowed.any((item) => item.id == _selectedId)) {
      _selectedId = allowed.first.id;
    }
    final index = allowed.indexWhere((item) => item.id == _selectedId);
    final primary = [
      for (final item in allowed)
        if (item.primary) item,
    ].take(4).toList();
    final secondary = [
      for (final item in allowed)
        if (!primary.contains(item)) item,
    ];
    final wide = MediaQuery.sizeOf(context).width >= 840;
    final body = SafeArea(
      // ShellScope tells every embedded root module to compose its page
      // title/actions into this ONE header system instead of stacking a
      // second AppBar under the shell's brand header.
      child: ShellScope(
        child: IndexedStack(
          index: index < 0 ? 0 : index,
          children: [
            for (final item in allowed) GuardedModule(itemId: item.id),
          ],
        ),
      ),
    );
    return Scaffold(
      key: _scaffoldKey,
      // Role-appropriate compact header: My ISP branding + the workspace
      // context (Platform Control / tenant name), plus notifications and
      // profile — never taller than a standard app bar.
      appBar: AppBar(
        title: Row(
          children: [
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                color: AppColors.blue,
                borderRadius: BorderRadius.circular(9),
              ),
              child: const Icon(Icons.wifi, color: AppColors.white, size: 18),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    'My ISP',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: AppColors.navy,
                    ),
                  ),
                  Text(
                    _contextLabel(state),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      color: AppColors.muted,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: AppStrings.text(context, 'Notifications'),
            icon: const Icon(Icons.notifications_outlined, size: 22),
            onPressed: () => _openNotifications(allowed),
          ),
          IconButton(
            tooltip: AppStrings.text(context, 'Profile'),
            icon: CircleAvatar(
              radius: 13,
              backgroundColor: AppColors.blue.withValues(alpha: .12),
              child: const Icon(Icons.person, size: 18, color: AppColors.blue),
            ),
            onPressed: () => setState(
              () => _selectedId = '${_idPrefix()}.profile',
            ),
          ),
        ],
      ),
      drawer: _buildDrawer(
        context,
        allowed,
        state.userContext?.role.label,
        _contextLabel(state),
      ),
      body: wide
          ? Row(
              children: [
                _buildRail(primary, secondary),
                const VerticalDivider(width: 1),
                Expanded(child: body),
              ],
            )
          : body,
      bottomNavigationBar: wide
          ? null
          : NavigationBar(
              selectedIndex: _barIndex(primary, secondary),
              onDestinationSelected: (destination) {
                if (destination < primary.length) {
                  setState(() => _selectedId = primary[destination].id);
                } else {
                  _scaffoldKey.currentState?.openDrawer();
                }
              },
              destinations: [
                for (final item in primary)
                  NavigationDestination(
                    icon: Icon(item.icon),
                    selectedIcon: Icon(item.icon),
                    label: item.label,
                  ),
                if (secondary.isNotEmpty)
                  const NavigationDestination(
                    icon: Icon(Icons.more_horiz),
                    label: 'More',
                  ),
              ],
            ),
    );
  }

  /// Header/drawer context line: platform control for Super Admin, the
  /// tenant/branding name for the ISP workspace.
  String _contextLabel(AppState state) => switch (widget.workspace) {
    AppWorkspace.platform => 'Platform Control',
    AppWorkspace.tenant => state.branding.name == 'My ISP'
        ? 'ISP Workspace'
        : state.branding.name,
  };

  /// Stable id prefix of the current workspace ('platform' / 'tenant').
  String _idPrefix() => widget.workspace == AppWorkspace.platform
      ? 'platform'
      : 'tenant';

  /// Opens the notifications module when this context may see it; otherwise
  /// a harmless status message — never a dead or unauthorized destination.
  void _openNotifications(List<AppNavigationItem> allowed) {
    final target = allowed.where(
      (item) => item.id.endsWith('.notifications'),
    );
    if (target.isNotEmpty) {
      setState(() => _selectedId = target.first.id);
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(AppStrings.text(context, 'No new notifications.')),
        duration: const Duration(seconds: 1),
      ),
    );
  }

  /// Bottom-bar index for the current selection; a secondary selection maps
  /// to the "More" slot so the bar never shows an out-of-range index.
  int _barIndex(
    List<AppNavigationItem> primary,
    List<AppNavigationItem> secondary,
  ) {
    final index = primary.indexWhere((item) => item.id == _selectedId);
    if (index >= 0) return index;
    return secondary.isEmpty ? 0 : primary.length;
  }

  int? _railIndex(List<AppNavigationItem> primary) {
    final index = primary.indexWhere((item) => item.id == _selectedId);
    return index < 0 ? null : index;
  }

  Widget _buildRail(
    List<AppNavigationItem> primary,
    List<AppNavigationItem> secondary,
  ) => NavigationRail(
    selectedIndex: _railIndex(primary),
    onDestinationSelected: (destination) =>
        setState(() => _selectedId = primary[destination].id),
    labelType: NavigationRailLabelType.all,
    destinations: [
      for (final item in primary)
        NavigationRailDestination(
          icon: Icon(item.icon),
          label: Text(item.label),
        ),
    ],
    trailing: secondary.isEmpty
        ? null
        : IconButton(
            tooltip: 'Open navigation menu',
            icon: const Icon(Icons.more_horiz),
            onPressed: () => _scaffoldKey.currentState?.openDrawer(),
          ),
  );

  /// The drawer / "More" menu, grouped logically (Operations / Team /
  /// Insights / Account for the ISP workspace; Team / Insights / Account
  /// for the platform). Only ALLOWED items are ever rendered, and a
  /// group with no allowed item is skipped entirely — never a blank
  /// section header.
  Widget _buildDrawer(
    BuildContext context,
    List<AppNavigationItem> allowed,
    String? roleLabel,
    String contextLabel,
  ) => Drawer(
    child: SafeArea(
      child: ListView(
        padding: EdgeInsets.zero,
        children: [
          DrawerHeader(
            margin: EdgeInsets.zero,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Row(
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: AppColors.blue,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        Icons.wifi,
                        color: AppColors.white,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text(
                            'My ISP',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          Text(
                            contextLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  roleLabel ?? AppRole.unknown.label,
                  style: const TextStyle(color: AppColors.muted, fontSize: 12),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          for (final (group, items) in _drawerGroups(allowed)) ...[
            if (group != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 2),
                child: Text(
                  group.toUpperCase(),
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: AppColors.muted,
                    letterSpacing: .6,
                  ),
                ),
              ),
            for (final item in items)
              ListTile(
                leading: Icon(item.icon, size: 20),
                title: Text(item.label),
                selected: item.id == _selectedId,
                onTap: () {
                  Navigator.pop(context);
                  setState(() => _selectedId = item.id);
                },
              ),
          ],
          const Divider(height: 1),
          ListTile(
            leading: const Icon(Icons.logout, size: 20),
            title: const Text('Sign out'),
            onTap: () => _confirmSignOut(context),
          ),
        ],
      ),
    ),
  );

  /// Splits the allowed items into drawer groups: unsectioned items first
  /// (the primary bar modules), then each logical section in display
  /// order. Empty groups can never appear — a group only exists when an
  /// allowed item declared it.
  List<(String?, List<AppNavigationItem>)> _drawerGroups(
    List<AppNavigationItem> allowed,
  ) {
    final loose = <AppNavigationItem>[];
    final order = <String>[];
    final grouped = <String, List<AppNavigationItem>>{};
    for (final item in allowed) {
      final section = item.section;
      if (section == null) {
        loose.add(item);
      } else {
        grouped.putIfAbsent(section, () {
          order.add(section);
          return <AppNavigationItem>[];
        }).add(item);
      }
    }
    return [
      if (loose.isNotEmpty) (null, loose),
      for (final section in order) (section, grouped[section]!),
    ];
  }

  Future<void> _confirmSignOut(BuildContext context) async {
    final navigator = Navigator.of(context);
    final state = AppScope.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Sign out?'),
        content: const Text(
          'You will need to sign in again to access your account.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Sign out'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    navigator.pop(); // Close the drawer before leaving the shell.
    state.logout();
  }
}
