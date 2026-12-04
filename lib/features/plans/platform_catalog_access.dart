import '../../core/models/user_context.dart';

bool canReadPlatformCatalog(UserContext? context, String permission) {
  if (context == null || !context.isResolved) return false;
  if (context.role == AppRole.superAdmin) return true;
  return context.role == AppRole.superAdminEmployee && context.can(permission);
}

String? platformCatalogPrincipalKey(UserContext? context) {
  if (context == null) return null;
  final grants = context.permissions.toList()..sort();
  return '${context.userId}|${context.role.value}|${grants.join(',')}';
}
