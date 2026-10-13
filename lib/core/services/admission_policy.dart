import 'package:flutter/foundation.dart';

import '../models/user_context.dart';

/// Outcome of verifying one authenticated account against the app's
/// role-specific admission rules.
enum AdmissionStatus {
  /// The account may enter its role-aware shell.
  admitted,

  /// No valid authenticated session.
  unauthenticated,

  /// The backend role is unknown, unsupported or inconsistent.
  unresolvedRole,

  /// A tenant-scoped role has no verified tenant membership.
  missingTenant,

  /// The authoritative membership/customer record is missing or incomplete.
  missingMembership,

  /// An authoritative account status clearly invalidates the account.
  inactiveAccount,

  /// The backend payload is malformed or missing required fields.
  backendIncomplete,
}

/// Typed admission result. Only [Admitted][AdmissionStatus.admitted] unlocks
/// a role shell; every other state fails closed with a safe, user-facing
/// [message] that never exposes raw backend details.
@immutable
class AdmissionResult {
  const AdmissionResult._(this.status, this.message, {this.context});

  const AdmissionResult.admitted(UserContext context)
    : this._(AdmissionStatus.admitted, '', context: context);

  final AdmissionStatus status;

  /// Safe copy for the end user (never stack traces, SQL or payloads).
  final String message;

  /// The verified context — non-null only when [admitted].
  final UserContext? context;

  bool get admitted => status == AdmissionStatus.admitted;
}

/// The one centralized admission policy of the unified app.
///
/// Input is always authoritative backend output already normalized into a
/// [UserContext] (auth session → membership lookup → role → tenant →
/// permissions/features). Rules per supported role:
///
/// * **customer** — verified customer identity + tenant relationship
///   (`exposesCustomerPortal`), exactly as before.
/// * **isp_admin / isp_employee** — resolved role + verified tenant
///   membership. Permissions are NOT part of admission: a staff member with
///   zero permissions is admitted but keeps fail-closed navigation.
/// * **super_admin / super_admin_employee** — authoritative platform role;
///   no ISP tenant is required.
/// * **unknown / unresolved** — always rejected.
///
/// A generic backend `admin` alias only ever resolves as a tenant-scoped
/// role (see [AppRole.parse]); it can never reach platform admission here
/// because an unresolved context is rejected before role rules run.
class AdmissionPolicy {
  const AdmissionPolicy._();

  /// Statuses that clearly invalidate an account when the backend provides
  /// them authoritatively. Unknown or absent statuses keep existing safe
  /// behavior — no status rules are invented.
  static const Set<String> _invalidStatuses = {
    'suspended',
    'disabled',
    'inactive',
    'banned',
    'blocked',
  };

  static AdmissionResult evaluate({
    required bool authenticated,
    UserContext? context,
    String? accountStatus,
  }) {
    if (!authenticated) {
      return const AdmissionResult._(
        AdmissionStatus.unauthenticated,
        'Please sign in again.',
      );
    }
    if (context == null) {
      return const AdmissionResult._(
        AdmissionStatus.missingMembership,
        'A valid account membership is required.',
      );
    }
    if (!context.isResolved) return _unresolved(context);
    if (accountStatus != null &&
        _invalidStatuses.contains(accountStatus.trim().toLowerCase())) {
      return const AdmissionResult._(
        AdmissionStatus.inactiveAccount,
        'Your account has been disabled. Contact your ISP.',
      );
    }
    return switch (context.role) {
      AppRole.customer =>
        context.exposesCustomerPortal
            ? AdmissionResult.admitted(context)
            : const AdmissionResult._(
                AdmissionStatus.missingMembership,
                'No enabled customer profile was found. Contact your ISP.',
              ),
      AppRole.ispAdmin || AppRole.ispEmployee =>
        context.hasTenant
            ? AdmissionResult.admitted(context)
            : const AdmissionResult._(
                AdmissionStatus.missingTenant,
                'A valid account membership is required.',
              ),
      // Platform-level roles are never artificially bound to an ISP tenant.
      AppRole.superAdmin ||
      AppRole.superAdminEmployee => AdmissionResult.admitted(context),
      AppRole.unknown => const AdmissionResult._(
        AdmissionStatus.unresolvedRole,
        'We could not verify your account access. Contact your ISP.',
      ),
    };
  }

  static AdmissionResult _unresolved(UserContext context) =>
      switch (context.unresolvedReason) {
        'missing_tenant' => const AdmissionResult._(
          AdmissionStatus.missingTenant,
          'A valid account membership is required.',
        ),
        'missing_customer_profile' => const AdmissionResult._(
          AdmissionStatus.missingMembership,
          'No enabled customer profile was found. Contact your ISP.',
        ),
        'missing_user_id' => const AdmissionResult._(
          AdmissionStatus.unauthenticated,
          'Please sign in again.',
        ),
        _ => const AdmissionResult._(
          AdmissionStatus.unresolvedRole,
          'We could not verify your account access. Contact your ISP.',
        ),
      };
}
