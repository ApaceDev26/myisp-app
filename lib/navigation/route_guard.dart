import 'package:flutter/material.dart';

import '../core/models/user_context.dart';
import '../core/services/app_state.dart';
import 'access_screens.dart';
import 'app_navigation.dart';

/// Why a navigation attempt was denied. Fail-closed: only [AccessDenial.none]
/// ever allows a module to open.
enum AccessDenial {
  none,
  unresolvedContext,
  missingRole,
  missingTenant,
  missingPermission,
  missingFeature,
  unknownRoute,
  noSections,
}

/// Result of evaluating one navigation attempt against one user context.
@immutable
class RouteDecision {
  const RouteDecision(this.denial, {this.itemId});

  final AccessDenial denial;
  final String? itemId;

  bool get allowed => denial == AccessDenial.none;

  /// The context itself could not be resolved (unknown/missing role, missing
  /// tenant, incomplete backend setup).
  bool get contextUnresolved => denial == AccessDenial.unresolvedContext;

  /// User-facing message. Safe copy only — never a raw backend error.
  String get message => switch (denial) {
    AccessDenial.none => '',
    AccessDenial.unresolvedContext =>
      'Your account context could not be verified. Sign out and sign in '
          'again, or contact your ISP.',
    AccessDenial.missingRole => 'You do not have access to this section.',
    AccessDenial.missingTenant =>
      'This section requires an active ISP account on your profile.',
    AccessDenial.missingPermission =>
      'You do not have permission to open this section.',
    AccessDenial.missingFeature =>
      'This module is not available on the current plan.',
    AccessDenial.unknownRoute => 'This section is not available.',
    AccessDenial.noSections =>
      'No sections are available for your account yet. Contact your ISP '
          'administrator.',
  };
}

/// The one place where navigation access is decided.
///
/// Rule: context resolved AND role allowed AND tenant valid AND (staff:
/// permission granted) AND feature enabled → allow. Anything else is denied —
/// menu visibility and direct navigation use this same decision, so hiding an
/// item is never the only protection.
class RouteGuard {
  const RouteGuard._();

  static RouteDecision decide(UserContext? context, AppNavigationItem item) {
    if (context == null || !context.isResolved) {
      return RouteDecision(AccessDenial.unresolvedContext, itemId: item.id);
    }
    if (!item.allowedRoles.contains(context.role)) {
      return RouteDecision(AccessDenial.missingRole, itemId: item.id);
    }
    if (item.requiresTenant && !context.hasTenant) {
      return RouteDecision(AccessDenial.missingTenant, itemId: item.id);
    }
    final permission = item.requiredPermission;
    if (permission != null &&
        context.role.requiresExplicitPermission &&
        !context.can(permission)) {
      return RouteDecision(AccessDenial.missingPermission, itemId: item.id);
    }
    final feature = item.requiredFeature;
    if (feature != null && !context.hasFeature(feature)) {
      return RouteDecision(AccessDenial.missingFeature, itemId: item.id);
    }
    return const RouteDecision(AccessDenial.none);
  }

  /// Guard for direct navigation by route id. An unknown id is denied too —
  /// there is no fallback route.
  static RouteDecision decideById(UserContext? context, String itemId) {
    final item = RoleNavigationConfig.byId(itemId);
    if (item == null) {
      return RouteDecision(AccessDenial.unknownRoute, itemId: itemId);
    }
    return decide(context, item);
  }
}

/// Renders a module only if [RouteGuard] allows it; otherwise the Access
/// Denied state. Direct navigation therefore cannot bypass the guard, and
/// every module in a shell is re-checked even though the shell only lists
/// allowed items (defense in depth).
class GuardedModule extends StatelessWidget {
  const GuardedModule({super.key, required this.itemId});

  final String itemId;

  @override
  Widget build(BuildContext context) {
    final decision = RouteGuard.decideById(
      AppScope.of(context).userContext,
      itemId,
    );
    final item = RoleNavigationConfig.byId(itemId);
    if (!decision.allowed || item == null) {
      return AccessDeniedContent(decision: decision);
    }
    return item.screenBuilder(context);
  }
}
