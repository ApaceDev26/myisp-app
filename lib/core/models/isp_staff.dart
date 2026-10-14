import 'package:flutter/foundation.dart';

import 'user_context.dart';

/// The ONE tenant staff permission catalog.
///
/// These are exactly the identifiers the backend CHECK constraint pins on
/// `tenant_users.permissions` and the identifiers the navigation route
/// guards already consume — there is deliberately no second variant set
/// (`customer.view` vs `customers.view` can never happen: every screen,
/// guard, preset and RPC reads from here).
abstract final class IspStaffPermissions {
  static const String dashboardView = 'dashboard.view';
  static const String customersView = 'customers.view';
  static const String customersCreate = 'customers.create';
  static const String customersEdit = 'customers.edit';
  static const String customersStatus = 'customers.status';
  static const String billingView = 'billing.view';
  static const String paymentsView = 'payments.view';
  static const String paymentsCreate = 'payments.create';
  static const String packagesView = 'packages.view';
  static const String staffView = 'staff.view';
  static const String staffManage = 'staff.manage';
  static const String supportView = 'support.view';
  static const String reportsView = 'reports.view';
  static const String notificationsView = 'notifications.view';
  static const String settingsView = 'settings.view';
  static const String expensesView = 'expenses.view';
  static const String expensesCreate = 'expenses.create';
  static const String expensesEdit = 'expenses.edit';
  static const String expensesApprove = 'expenses.approve';
  static const String incomeView = 'income.view';
  static const String incomeCreate = 'income.create';
  static const String incomeEdit = 'income.edit';

  /// The full catalog, in the exact order the backend CHECK lists it.
  static const List<String> all = [
    dashboardView,
    customersView,
    customersCreate,
    customersEdit,
    customersStatus,
    billingView,
    paymentsView,
    paymentsCreate,
    packagesView,
    staffView,
    staffManage,
    supportView,
    reportsView,
    notificationsView,
    settingsView,
    expensesView,
    expensesCreate,
    expensesEdit,
    expensesApprove,
    incomeView,
    incomeCreate,
    incomeEdit,
  ];

  static bool isKnown(String key) => all.contains(key.trim().toLowerCase());

  /// Drops blanks and unknown keys instead of failing, so a malformed
  /// payload can only ever grant LESS than intended.
  static Set<String> sanitize(Iterable<String>? raw) => {
    for (final key in raw ?? const <String>[])
      if (isKnown(key)) key.trim().toLowerCase(),
  };
}

/// One permission row of the editor: a technical id (never the primary UX)
/// plus its human-readable label.
@immutable
class StaffPermissionEntry {
  const StaffPermissionEntry(this.id, this.label);

  final String id;
  final String label;
}

/// One logical group of the permission editor (Dashboard / Customers /
/// Billing & Due / …). The groups are presentation only — the authorization
/// model stays the flat permission catalog.
@immutable
class StaffPermissionGroup {
  const StaffPermissionGroup(this.title, this.entries);

  final String title;
  final List<StaffPermissionEntry> entries;
}

/// Readable labels for every permission in the catalog — the single place
/// screens translate technical keys for humans.
abstract final class StaffPermissionLabels {
  static const Map<String, String> _labels = {
    IspStaffPermissions.dashboardView: 'View dashboard',
    IspStaffPermissions.customersView: 'View customers',
    IspStaffPermissions.customersCreate: 'Add customers',
    IspStaffPermissions.customersEdit: 'Edit customers',
    IspStaffPermissions.customersStatus: 'Change service status',
    IspStaffPermissions.billingView: 'View billing & due lists',
    IspStaffPermissions.paymentsView: 'View payments',
    IspStaffPermissions.paymentsCreate: 'Record payments',
    IspStaffPermissions.packagesView: 'View packages',
    IspStaffPermissions.staffView: 'View staff list',
    IspStaffPermissions.staffManage: 'Manage staff',
    IspStaffPermissions.supportView: 'View support',
    IspStaffPermissions.reportsView: 'View reports',
    IspStaffPermissions.notificationsView: 'View notifications',
    IspStaffPermissions.settingsView: 'View settings',
    IspStaffPermissions.expensesView: 'View expenses',
    IspStaffPermissions.expensesCreate: 'Record expenses',
    IspStaffPermissions.expensesEdit: 'Edit & void expenses',
    IspStaffPermissions.expensesApprove: 'Approve expenses',
    IspStaffPermissions.incomeView: 'View income book',
    IspStaffPermissions.incomeCreate: 'Record income',
    IspStaffPermissions.incomeEdit: 'Edit & void income',
  };

  static String of(String id) => _labels[id] ?? id;

  /// Grouped catalog for the permission editor, in display order. Grouping
  /// is UI-only; saving always writes the flat identifier set.
  static const List<StaffPermissionGroup> groups = [
    StaffPermissionGroup('Dashboard', [
      StaffPermissionEntry(IspStaffPermissions.dashboardView, 'View dashboard'),
    ]),
    StaffPermissionGroup('Customers', [
      StaffPermissionEntry(IspStaffPermissions.customersView, 'View customers'),
      StaffPermissionEntry(
        IspStaffPermissions.customersCreate,
        'Add customers',
      ),
      StaffPermissionEntry(IspStaffPermissions.customersEdit, 'Edit customers'),
      StaffPermissionEntry(
        IspStaffPermissions.customersStatus,
        'Change service status',
      ),
    ]),
    // `billing.view` is the single permission that powers both Billing &
    // Invoices and Due & Overdue, so they share one honest group here.
    StaffPermissionGroup('Billing & Due', [
      StaffPermissionEntry(
        IspStaffPermissions.billingView,
        'View billing & due lists',
      ),
    ]),
    StaffPermissionGroup('Payments', [
      StaffPermissionEntry(IspStaffPermissions.paymentsView, 'View payments'),
      StaffPermissionEntry(
        IspStaffPermissions.paymentsCreate,
        'Record payments',
      ),
    ]),
    StaffPermissionGroup('Packages', [
      StaffPermissionEntry(IspStaffPermissions.packagesView, 'View packages'),
    ]),
    StaffPermissionGroup('Expenses', [
      StaffPermissionEntry(IspStaffPermissions.expensesView, 'View expenses'),
      StaffPermissionEntry(
        IspStaffPermissions.expensesCreate,
        'Record expenses',
      ),
      StaffPermissionEntry(
        IspStaffPermissions.expensesEdit,
        'Edit & void expenses',
      ),
      StaffPermissionEntry(
        IspStaffPermissions.expensesApprove,
        'Approve expenses',
      ),
    ]),
    StaffPermissionGroup('Income', [
      StaffPermissionEntry(IspStaffPermissions.incomeView, 'View income book'),
      StaffPermissionEntry(IspStaffPermissions.incomeCreate, 'Record income'),
      StaffPermissionEntry(
        IspStaffPermissions.incomeEdit,
        'Edit & void income',
      ),
    ]),
    StaffPermissionGroup('Support', [
      StaffPermissionEntry(IspStaffPermissions.supportView, 'View support'),
    ]),
    StaffPermissionGroup('Staff', [
      StaffPermissionEntry(IspStaffPermissions.staffView, 'View staff list'),
      StaffPermissionEntry(IspStaffPermissions.staffManage, 'Manage staff'),
    ]),
    StaffPermissionGroup('Reports', [
      StaffPermissionEntry(IspStaffPermissions.reportsView, 'View reports'),
    ]),
    StaffPermissionGroup('Notifications', [
      StaffPermissionEntry(
        IspStaffPermissions.notificationsView,
        'View notifications',
      ),
    ]),
    StaffPermissionGroup('Settings', [
      StaffPermissionEntry(IspStaffPermissions.settingsView, 'View settings'),
    ]),
  ];
}

/// A convenience selection over the REAL permission catalog. Presets only
/// pre-check switches — the user always reviews the resulting permissions
/// before saving, and the saved value is the flat permission set (never a
/// preset name), so a preset can never become a second authorization model.
@immutable
class StaffPermissionPreset {
  const StaffPermissionPreset(
    this.id,
    this.label,
    this.description,
    this.permissions,
  );

  final String id;
  final String label;
  final String description;
  final Set<String> permissions;
}

abstract final class StaffPermissionPresets {
  static const List<StaffPermissionPreset> all = [
    StaffPermissionPreset(
      'billing',
      'Billing Staff',
      'Views billing, invoices and payments.',
      {
        IspStaffPermissions.dashboardView,
        IspStaffPermissions.customersView,
        IspStaffPermissions.billingView,
        IspStaffPermissions.paymentsView,
        IspStaffPermissions.packagesView,
      },
    ),
    StaffPermissionPreset(
      'collection',
      'Collection Staff',
      'Records payments against due invoices.',
      {
        IspStaffPermissions.dashboardView,
        IspStaffPermissions.customersView,
        IspStaffPermissions.billingView,
        IspStaffPermissions.paymentsView,
        IspStaffPermissions.paymentsCreate,
      },
    ),
    StaffPermissionPreset(
      'support',
      'Customer Support',
      'Handles customers and support tickets.',
      {
        IspStaffPermissions.dashboardView,
        IspStaffPermissions.customersView,
        IspStaffPermissions.supportView,
        IspStaffPermissions.notificationsView,
      },
    ),
    StaffPermissionPreset(
      'manager',
      'Manager',
      'Everything, including staff management and expenses.',
      {
        IspStaffPermissions.dashboardView,
        IspStaffPermissions.customersView,
        IspStaffPermissions.customersCreate,
        IspStaffPermissions.customersEdit,
        IspStaffPermissions.customersStatus,
        IspStaffPermissions.billingView,
        IspStaffPermissions.paymentsView,
        IspStaffPermissions.paymentsCreate,
        IspStaffPermissions.packagesView,
        IspStaffPermissions.staffView,
        IspStaffPermissions.staffManage,
        IspStaffPermissions.supportView,
        IspStaffPermissions.reportsView,
        IspStaffPermissions.notificationsView,
        IspStaffPermissions.settingsView,
        IspStaffPermissions.expensesView,
        IspStaffPermissions.expensesCreate,
        IspStaffPermissions.expensesEdit,
        IspStaffPermissions.expensesApprove,
        IspStaffPermissions.incomeView,
        IspStaffPermissions.incomeCreate,
        IspStaffPermissions.incomeEdit,
      },
    ),
  ];

  /// Preset whose permission set equals exactly [permissions] (used to
  /// highlight the active preset while editing).
  static StaffPermissionPreset? match(Set<String> permissions) {
    for (final preset in all) {
      if (preset.permissions.length == permissions.length &&
          preset.permissions.containsAll(permissions)) {
        return preset;
      }
    }
    return null;
  }
}

/// One assignable staff role of the EXISTING backend role matrix
/// (`tenant_users.role` minus owner/customer — the owner role is never
/// assignable, and no UI path exists to change an existing member's role,
/// so self-elevation is structurally unavailable).
@immutable
class StaffRoleOption {
  const StaffRoleOption(this.id, this.label, this.description);

  final String id;
  final String label;
  final String description;
}

abstract final class StaffRoles {
  static const StaffRoleOption administrator = StaffRoleOption(
    'admin',
    'Administrator',
    'Full access to this ISP, including staff management.',
  );
  static const StaffRoleOption billing = StaffRoleOption(
    'billing',
    'Billing Staff',
    'Billing, invoices and collections.',
  );
  static const StaffRoleOption support = StaffRoleOption(
    'support',
    'Support Staff',
    'Customers and support tickets.',
  );
  static const StaffRoleOption technician = StaffRoleOption(
    'technician',
    'Technician',
    'Field and service work.',
  );
  static const StaffRoleOption viewer = StaffRoleOption(
    'viewer',
    'Viewer',
    'Read-only access to permitted modules.',
  );

  /// Roles the existing backend accepts for NEW staff. An ISP employee
  /// manager may never mint an administrator (the backend refuses it), so
  /// the form hides that option for employees — UI honesty, not the
  /// security boundary.
  static const List<StaffRoleOption> assignable = [
    billing,
    support,
    technician,
    viewer,
  ];

  static const List<StaffRoleOption> all = [administrator, ...assignable];

  static bool isAssignable(String id) => all.any((option) => option.id == id);

  static StaffRoleOption? byId(String id) {
    for (final option in all) {
      if (option.id == id) return option;
    }
    return null;
  }

  /// Human label for a raw backend role value (owner included — display
  /// only, never assignable).
  static String labelOf(String role) => switch (role.trim().toLowerCase()) {
    'owner' => 'Owner',
    'admin' => administrator.label,
    'billing' => billing.label,
    'support' => support.label,
    'technician' => technician.label,
    'viewer' => viewer.label,
    _ => role.trim().isEmpty ? 'Staff' : role.trim(),
  };
}

/// One tenant staff row of the bounded `tenant_staff_list` page. Every
/// value comes from the backend envelope — the client never fabricates a
/// membership, a tenant or a status.
@immutable
class IspStaffSummary {
  const IspStaffSummary({
    required this.id,
    required this.name,
    required this.role,
    required this.status,
    this.userId,
    this.email,
    this.phone,
    this.permissions = const {},
    this.joinedAt,
  });

  /// Membership id (`tenant_users.id`) — the target every staff mutation
  /// addresses. Cross-tenant/forged ids answer `not_found` server-side.
  final String id;
  final String name;
  final String role;
  final String status;
  final String? userId;
  final String? email;
  final String? phone;

  /// Stored grants (the flat catalog identifiers).
  final Set<String> permissions;
  final DateTime? joinedAt;

  bool get isActive => status == 'active';

  String get statusLabel => isActive ? 'Active' : 'Disabled';

  String get roleLabel => StaffRoles.labelOf(role);

  /// Owner/admin authority comes from the ROLE itself, not from grants —
  /// the summary says so instead of pretending they hold "0 permissions".
  bool get hasAuthority =>
      role == 'owner' || role.trim().toLowerCase() == 'admin';

  /// Compact permission summary for the list row.
  String get permissionSummary {
    if (hasAuthority) return 'Full access';
    if (permissions.isEmpty) return 'No permissions';
    final labels = [
      for (final key in IspStaffPermissions.all)
        if (permissions.contains(key)) StaffPermissionLabels.of(key),
    ];
    if (labels.length <= 2) return labels.join(', ');
    return '${labels.take(2).join(', ')} +${labels.length - 2} more';
  }

  /// Initials for the avatar bubble (never a fabricated name).
  String get initials {
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty || parts.first.isEmpty) return '?';
    final first = parts.first[0].toUpperCase();
    if (parts.length > 1 && parts.last.isNotEmpty) {
      return '$first${parts.last[0].toUpperCase()}';
    }
    return first;
  }
}

/// One bounded, server-side filtered page of the tenant's staff.
@immutable
class IspStaffQuery {
  const IspStaffQuery({
    this.search = '',
    this.status = 'all',
    this.offset = 0,
    this.limit = pageSize,
  });

  static const int pageSize = 20;

  /// Hard backend bound for one call (the RPC clamps to 200).
  static const int maxPageSize = 200;

  /// Raw user text; the backend strips LIKE wildcards itself.
  final String search;

  /// Backend filter vocabulary: `all` / `active` / `inactive`.
  final String status;
  final int offset, limit;

  @override
  bool operator ==(Object other) =>
      other is IspStaffQuery &&
      other.search == search &&
      other.status == status &&
      other.offset == offset &&
      other.limit == limit;

  @override
  int get hashCode => Object.hash(search, status, offset, limit);
}

@immutable
class IspStaffPage {
  const IspStaffPage({
    required this.members,
    required this.total,
    required this.offset,
    required this.hasMore,
  });

  final List<IspStaffSummary> members;
  final int total;
  final int offset;
  final bool hasMore;
}

/// Validation mirror of `add_tenant_staff`'s client-visible ladder (the
/// server re-checks everything — this only saves a round trip).
abstract final class StaffMutationRules {
  static const int nameMaxLength = 200;
  static const int emailMaxLength = 320;

  static final RegExp _emailPattern = RegExp(
    r'^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$',
  );

  static String? nameError(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return 'Enter the staff member name.';
    if (trimmed.length > nameMaxLength) {
      return 'Name must be at most $nameMaxLength characters.';
    }
    return null;
  }

  /// Unlike customers, an invitation NEEDS the identity: the existing
  /// provisioning contract only links an already verified Auth account.
  static String? emailError(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return 'Enter the email of a My ISP account.';
    if (trimmed.length > emailMaxLength || !_emailPattern.hasMatch(trimmed)) {
      return 'Enter a valid email address.';
    }
    return null;
  }

  static String? roleError(String value) =>
      StaffRoles.isAssignable(value) ? null : 'Choose a staff role.';
}

/// One add/invite payload for `add_tenant_staff`. No password is ever
/// collected: the existing Supabase Auth identity is linked, exactly like
/// the web console's flow.
@immutable
class StaffInviteDraft {
  const StaffInviteDraft({
    required this.name,
    required this.email,
    required this.role,
    this.permissions = const {},
  });

  final String name;
  final String email;
  final String role;
  final Set<String> permissions;

  StaffInviteDraft sanitized() => StaffInviteDraft(
    name: name.trim(),
    email: email.trim().toLowerCase(),
    role: role.trim().toLowerCase(),
    permissions: IspStaffPermissions.sanitize(permissions),
  );

  /// First error of the ladder; null when the draft may be sent.
  String? validate() {
    final normalized = sanitized();
    return StaffMutationRules.nameError(normalized.name) ??
        StaffMutationRules.emailError(normalized.email) ??
        StaffMutationRules.roleError(normalized.role);
  }
}

/// Why a staff mutation was accepted or rejected. Every code is emitted by
/// the stable `{ok, code, message, …}` envelopes of the four staff RPCs
/// (or mapped from raised 42501 authentication errors) — raw backend
/// errors are never surfaced at the UI.
enum StaffMutationState {
  success,
  validationFailed,

  /// Not signed in / session no longer valid (42501 `Authentication
  /// required`, HTTP 401/403, or a guard failure).
  unauthorized,

  /// Signed in, but the caller's role/grants may not manage staff.
  permissionDenied,

  /// The email has no verified, unassigned My ISP account yet (the
  /// existing provisioning contract — passwords are never collected).
  identityRequired,

  /// The identity already belongs to another ISP or the platform.
  duplicate,

  /// Self-protection: nobody edits their own permissions/status.
  selfNotAllowed,

  /// The tenant owner row is untouchable.
  protected,

  /// The last active administrator of an ISP cannot be disabled.
  lastAdmin,

  /// Unknown or cross-tenant target (existence never leaks).
  staffNotFound,
  backendError,
}

/// One staff-mutation attempt. [staffId] carries the membership id the
/// atomic RPC echoes back; [permissions]/[status] carry the canonical
/// values the server reports.
@immutable
class StaffMutationResult {
  const StaffMutationResult({
    required this.state,
    required this.message,
    this.staffId,
    this.permissions,
    this.status,
  });

  final StaffMutationState state;
  final String message;
  final String? staffId;
  final Set<String>? permissions;
  final String? status;

  bool get isSuccess => state == StaffMutationState.success;

  /// A successful mutation wrote canonical staff state — cached staff reads
  /// must drop and re-fetch. Every refusal above proves no write happened.
  bool get affectsStaffState => state == StaffMutationState.success;
}

/// The one place that decides whether each staff action may be SHOWN. It
/// mirrors — never replaces — the service's `_adminGuard(permission: …)`
/// and the server-side authority matrix: hiding a button is UI
/// convenience, not the security boundary.
///
/// No plan feature gates staff (the staff membership lifecycle has no
/// feature mapping — verified against `app_private.table_feature`), so
/// only role + tenant + permission decide.
abstract final class StaffAccess {
  static const String viewPermission = IspStaffPermissions.staffView;
  static const String managePermission = IspStaffPermissions.staffManage;

  static bool canView(UserContext? context) => _allows(context, viewPermission);

  static bool canManage(UserContext? context) =>
      _allows(context, managePermission);

  static bool _allows(UserContext? context, String permission) {
    if (context == null || !context.isResolved) return false;
    if (context.role != AppRole.ispAdmin &&
        context.role != AppRole.ispEmployee) {
      return false;
    }
    if (!context.hasTenant) return false;
    // Staff need the very explicit grant; admins are admitted by role —
    // the same rule RouteGuard and the service guard apply.
    if (context.role.requiresExplicitPermission && !context.can(permission)) {
      return false;
    }
    return true;
  }
}
