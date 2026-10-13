import '../models/tenant.dart';
import '../models/user_context.dart';

abstract interface class TenantSession {
  TenantConfig? get tenant;
  Map<String, dynamic> get platformBranding;
  Map<String, bool> get features;

  /// Normalized runtime context of the authenticated user.
  /// Null until a context is resolved; never fabricated when unresolved.
  UserContext? get userContext;
  Stream<bool> get sessionChanges;
  Future<bool> restore();
  Future<void> discover(String identifier);
  Future<void> changeTenant();
}
