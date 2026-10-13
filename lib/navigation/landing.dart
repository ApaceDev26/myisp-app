import 'package:flutter/material.dart';

import '../core/models/user_context.dart';
import '../core/services/app_state.dart';
import 'access_screens.dart';
import 'admin_shell.dart';
import 'app_navigation.dart';
import 'app_shell.dart';

/// The single role → landing screen mapping of the unified app.
///
/// Flow: auth session → user context → role/permissions/features → shell.
///
/// * demo mode keeps the original customer app flow unchanged;
/// * resolved customers keep the existing customer [AppShell] unchanged;
/// * super admin / super admin staff land in the platform workspace shell;
/// * ISP admin / ISP staff land in the tenant workspace shell (nav items are
///   then filtered per role/permission/feature inside the shell);
/// * unknown or unresolved contexts land on the safe
///   [ContextUnresolvedScreen] — never on the customer or an admin shell.
Widget resolveLanding(AppState state) {
  if (state.demoMode) return const AppShell();
  final user = state.userContext;
  if (user == null || !user.isResolved) {
    return ContextUnresolvedScreen(reason: user?.unresolvedReason);
  }
  if (user.role == AppRole.customer) {
    return user.exposesCustomerPortal
        ? const AppShell()
        : const ContextUnresolvedScreen(reason: 'missing_customer_profile');
  }
  final workspace = AppWorkspace.of(user.role);
  if (workspace == null) {
    // Resolved roles always map to a workspace; fail closed regardless.
    return ContextUnresolvedScreen(reason: user.unresolvedReason);
  }
  return RoleAppShell(workspace: workspace);
}
