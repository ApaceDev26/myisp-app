import 'package:flutter/foundation.dart';

/// Normalized roles of the single unified My ISP app.
///
/// Raw backend/session role strings are translated in exactly one place
/// ([AppRole.parse]) so raw literals are never scattered through screens or
/// services. Anything that cannot be normalized becomes [AppRole.unknown],
/// which grants nothing.
enum AppRole {
  superAdmin('super_admin'),
  superAdminEmployee('super_admin_employee'),
  ispAdmin('isp_admin'),
  ispEmployee('isp_employee'),
  customer('customer'),
  unknown('unknown');

  const AppRole(this.value);

  /// Stable identifier used by the app layer (never the raw backend string).
  final String value;

  /// Role values that are explicit enough to normalize without a tenant.
  static const Set<String> _superAdmin = {
    'super_admin',
    'superadmin',
    'super_administrator',
    'platform_admin',
  };
  static const Set<String> _superAdminEmployee = {
    'super_admin_employee',
    'superadmin_employee',
    'super_admin_staff',
    'platform_staff',
    'platform_employee',
  };
  static const Set<String> _ispAdmin = {'isp_admin', 'ispadmin', 'isp_owner'};
  static const Set<String> _ispEmployee = {
    'isp_employee',
    'isp_staff',
    'isp_worker',
  };
  static const Set<String> _customer = {
    'customer',
    'isp_customer',
    'subscriber',
    'client',
  };

  /// Ambiguous aliases: they are only normalized when an authoritative tenant
  /// membership has already been established ([hasTenantContext]).
  static const Set<String> _tenantAdmin = {'admin', 'administrator', 'owner'};

  /// Generic staff aliases PLUS the raw backend `tenant_users.role` values
  /// (`billing`, `support`, `technician`, `viewer`) an ISP admin assigns to
  /// new staff. Without them a member holding one of those backend roles
  /// would never resolve to [AppRole.ispEmployee] — Phase 15's staff
  /// creation flow depends on this resolution.
  static const Set<String> _tenantStaff = {
    'staff',
    'employee',
    'worker',
    'billing',
    'support',
    'technician',
    'viewer',
  };
  static const Set<String> _tenantCustomer = {'user'};

  /// `hasTenantContext` must only be true when a tenant membership has been
  /// verified from backend data. A generic `admin` is NEVER mapped to
  /// [AppRole.superAdmin]; without a tenant it stays [AppRole.unknown].
  static AppRole parse(Object? raw, {bool hasTenantContext = false}) {
    if (raw == null) return AppRole.unknown;
    final value = raw
        .toString()
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[\s\-]+'), '_');
    if (value.isEmpty || value.length > 64) return AppRole.unknown;
    if (_superAdmin.contains(value)) return AppRole.superAdmin;
    if (_superAdminEmployee.contains(value)) return AppRole.superAdminEmployee;
    if (_ispAdmin.contains(value)) return AppRole.ispAdmin;
    if (_ispEmployee.contains(value)) return AppRole.ispEmployee;
    if (_customer.contains(value)) return AppRole.customer;
    if (!hasTenantContext) return AppRole.unknown;
    if (_tenantAdmin.contains(value)) return AppRole.ispAdmin;
    if (_tenantStaff.contains(value)) return AppRole.ispEmployee;
    if (_tenantCustomer.contains(value)) return AppRole.customer;
    return AppRole.unknown;
  }

  /// Roles that must always be bound to an ISP/tenant membership.
  bool get requiresTenant =>
      this == AppRole.ispAdmin ||
      this == AppRole.ispEmployee ||
      this == AppRole.customer;

  /// Customer rows are only ever served to the customer role.
  bool get allowsCustomerData => this == AppRole.customer;

  /// Staff roles only ever receive modules through explicit permission
  /// grants. Full admin roles (owners) are admitted by role itself, so an
  /// employee never inherits broad admin access implicitly.
  bool get requiresExplicitPermission =>
      this == AppRole.superAdminEmployee || this == AppRole.ispEmployee;

  /// Single source for human-readable role labels. Screens must never spell
  /// role names themselves.
  String get label => switch (this) {
    AppRole.superAdmin => 'Super Admin',
    AppRole.superAdminEmployee => 'Super Admin Staff',
    AppRole.ispAdmin => 'ISP Admin',
    AppRole.ispEmployee => 'ISP Staff',
    AppRole.customer => 'Customer',
    AppRole.unknown => 'Unknown',
  };
}

/// One normalized runtime context for the authenticated user.
///
/// Resolution order matches the product flow:
/// auth session → identity → role → tenant → permissions → plan/features.
///
/// Fail-closed rules:
/// * a missing/unknown [AppRole] means the context is unresolved;
/// * a tenant-scoped role without a tenant is unresolved;
/// * a customer role without a verified customer profile is unresolved;
/// * absence of a permission or feature flag always means denied.
@immutable
class UserContext {
  const UserContext({
    required this.role,
    this.userId,
    this.email,
    this.phone,
    this.tenantId,
    this.tenantReference,
    this.staffId,
    this.customerId,
    this.planId,
    this.planName,
    this.accountStatus,
    this.permissions = const {},
    this.features = const {},
    this.unresolvedReason,
  });

  /// An explicit limited/unresolved state: no permission and no feature.
  factory UserContext.unresolved({
    AppRole role = AppRole.unknown,
    String? userId,
    String? tenantReference,
    String reason = 'unknown_role',
  }) => UserContext(
    role: role,
    userId: userId,
    tenantReference: tenantReference,
    unresolvedReason: reason,
  );

  /// Builds a context from authoritative backend/session values.
  ///
  /// [rawRole], [rawPermissions] and the tenant/customer identifiers must come
  /// from the backend only — never from frontend input. Malformed permission
  /// payloads are dropped, so they can only ever deny.
  factory UserContext.resolve({
    required Object? rawRole,
    required String? userId,
    String? email,
    String? phone,
    String? tenantId,
    String? tenantReference,
    Object? rawPermissions,
    String? staffId,
    String? customerId,
    String? planId,
    String? planName,
    String? accountStatus,
    Map<String, bool> features = const {},
  }) {
    final id = userId?.trim() ?? '';
    if (id.isEmpty) {
      return UserContext.unresolved(reason: 'missing_user_id');
    }
    final hasTenant = tenantId != null && tenantId.trim().isNotEmpty;
    final role = AppRole.parse(rawRole, hasTenantContext: hasTenant);
    if (role == AppRole.unknown) {
      return UserContext.unresolved(userId: id, reason: 'unknown_role');
    }
    if (role.requiresTenant && !hasTenant) {
      return UserContext.unresolved(
        role: role,
        userId: id,
        tenantReference: tenantReference,
        reason: 'missing_tenant',
      );
    }
    if (role.allowsCustomerData && (customerId?.trim().isEmpty ?? true)) {
      return UserContext.unresolved(
        role: role,
        userId: id,
        tenantReference: tenantReference,
        reason: 'missing_customer_profile',
      );
    }
    return UserContext(
      role: role,
      userId: id,
      email: _text(email),
      phone: _text(phone),
      tenantId: hasTenant ? tenantId.trim() : null,
      tenantReference: _text(tenantReference),
      staffId: _text(staffId),
      customerId: _text(customerId),
      planId: _text(planId),
      planName: _text(planName),
      accountStatus: _text(accountStatus),
      permissions: _permissions(rawPermissions),
      features: Map<String, bool>.unmodifiable(features),
    );
  }

  final AppRole role;
  final String? userId;
  final String? email;
  final String? phone;
  final String? tenantId;

  /// Tenant code/slug when the backend provides one.
  final String? tenantReference;

  /// Staff/user membership identifier when the role has one.
  final String? staffId;
  final String? customerId;
  final String? planId;
  final String? planName;
  final String? accountStatus;

  /// Normalized permission keys. Empty means "no permission granted".
  final Set<String> permissions;

  /// Tenant/plan feature flags. A missing key means denied.
  final Map<String, bool> features;

  /// Null when resolved; otherwise the fail-closed reason.
  final String? unresolvedReason;

  /// Tenant feature flags requested from the backend at sign-in.
  static const List<String> trackedFeatures = [
    'customer_app',
    'customers',
    'billing',
    'payments',
    'packages',
    'support_tickets',
    'service_requests',
    'notifications',
    'offers',
  ];

  bool get isResolved =>
      unresolvedReason == null &&
      role != AppRole.unknown &&
      (userId?.isNotEmpty ?? false);

  bool get hasTenant => tenantId?.isNotEmpty ?? false;

  /// The only admission currently granted by the app shell.
  bool get exposesCustomerPortal =>
      isResolved &&
      role.allowsCustomerData &&
      hasTenant &&
      (customerId?.isNotEmpty ?? false);

  /// Absence of the permission (or an unresolved context) is always denied.
  bool can(String permission) {
    final key = permission.trim().toLowerCase();
    if (!isResolved || key.isEmpty) return false;
    return permissions.contains(key);
  }

  /// Absence of the flag (or an unresolved context) is always denied.
  bool hasFeature(String key) => isResolved && features[key] == true;

  UserContext copyWith({
    String? planId,
    String? planName,
    String? accountStatus,
    Set<String>? permissions,
    AppRole? role,
  }) => UserContext(
    role: role ?? this.role,
    userId: userId,
    email: email,
    phone: phone,
    tenantId: tenantId,
    tenantReference: tenantReference,
    staffId: staffId,
    customerId: customerId,
    planId: planId ?? this.planId,
    planName: planName ?? this.planName,
    accountStatus: accountStatus ?? this.accountStatus,
    permissions: permissions ?? this.permissions,
    features: features,
    unresolvedReason: unresolvedReason,
  );

  static String? _text(Object? value) {
    final text = value?.toString().trim() ?? '';
    return text.isEmpty ? null : text;
  }

  static Set<String> _permissions(Object? raw) {
    if (raw is! Iterable) return const {};
    final normalized = raw
        .whereType<String>()
        .map((value) => value.trim().toLowerCase())
        .where((value) => value.isNotEmpty)
        .toSet();
    return Set<String>.unmodifiable(normalized);
  }

  @override
  String toString() =>
      'UserContext(role: ${role.value}, user: $userId, tenant: '
      '$tenantReference, resolved: $isResolved)';
}
