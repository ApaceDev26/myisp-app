import 'package:flutter/foundation.dart';

import 'isp_customers.dart';
import 'user_context.dart';

/// Validation rules for the tenant customer create/edit mutations. Every
/// rule mirrors the SQL validation ladder of `create_tenant_customer` /
/// `update_tenant_customer` exactly (same limits, same email shape), so a
/// malformed form fails closed HERE, before any backend request, and the
/// server ladder only ever re-checks what the client already promised.
///
/// The backend has no phone-format rule (a phone is free text up to 50
/// characters), so none is invented here either.
abstract final class CustomerMutationRules {
  static const int nameMaxLength = 200;
  static const int phoneMaxLength = 50;
  static const int emailMaxLength = 320;
  static const int addressMaxLength = 500;
  static const int areaMaxLength = 200;
  static const int notesMaxLength = 5000;
  static const int billingDayMin = 1;
  static const int billingDayMax = 28;
  static const num monthlyFeeMax = 100000000;

  static final RegExp _emailPattern = RegExp(
    r'^[a-zA-Z0-9._%+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$',
  );
  static final RegExp _uuidPattern = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );

  /// The backend column is `uuid`: a malformed id must fail closed HERE,
  /// before any request, instead of surfacing as a backend error.
  static bool isUuid(String value) => _uuidPattern.hasMatch(value);

  static String? nameError(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return 'Enter the customer name.';
    if (trimmed.length > nameMaxLength) {
      return 'Name must be at most $nameMaxLength characters.';
    }
    return null;
  }

  static String? phoneError(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return 'Enter the customer phone number.';
    if (trimmed.length > phoneMaxLength) {
      return 'Phone number must be at most $phoneMaxLength characters.';
    }
    return null;
  }

  /// Optional: empty is valid (the backend stores NULL), anything supplied
  /// must look like an email and fit the column contract.
  static String? emailError(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return null;
    if (trimmed.length > emailMaxLength || !_emailPattern.hasMatch(trimmed)) {
      return 'Enter a valid email address.';
    }
    return null;
  }

  static String? addressError(String value) =>
      value.trim().length > addressMaxLength
      ? 'Address must be at most $addressMaxLength characters.'
      : null;

  static String? areaError(String value) => value.trim().length > areaMaxLength
      ? 'Area must be at most $areaMaxLength characters.'
      : null;

  static String? notesError(String value) => value.trim().length > notesMaxLength
      ? 'Notes must be at most $notesMaxLength characters.'
      : null;

  /// Optional whole day of the billing cycle: 1–28, exactly like the
  /// `billing_day` CHECK constraint (the form must not send 1.5 either).
  static String? billingDayValueError(int? day) {
    if (day == null) return null;
    if (day < billingDayMin || day > billingDayMax) {
      return 'Billing day must be a whole number from $billingDayMin to '
          '$billingDayMax.';
    }
    return null;
  }

  /// Text variant for the form field: empty = not set; anything else must
  /// parse as a whole number and then satisfy [billingDayValueError].
  static String? billingDayError(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return null;
    final day = int.tryParse(trimmed);
    if (day == null) {
      return 'Billing day must be a whole number from $billingDayMin to '
          '$billingDayMax.';
    }
    return billingDayValueError(day);
  }

  /// Optional monthly fee: 0 or more, never above the backend's maximum.
  static String? monthlyFeeValueError(num? fee) {
    if (fee == null) return null;
    if (fee.isNaN || fee.isInfinite || fee < 0 || fee > monthlyFeeMax) {
      return 'Enter a valid monthly fee ($monthlyFeeMax or less).';
    }
    return null;
  }

  static String? monthlyFeeError(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return null;
    final fee = num.tryParse(trimmed);
    if (fee == null) return 'Enter a valid monthly fee.';
    return monthlyFeeValueError(fee);
  }

  /// One of the six backend service statuses — the ONLY values
  /// `set_customer_service_status` accepts.
  static bool isServiceStatus(String raw) =>
      IspCustomerStatus.serviceStatuses.contains(
        IspCustomerStatus.normalize(raw),
      );
}

/// One customer create/edit payload.
///
/// FULL-field mutation by contract: every field is always sent (null clears
/// an optional column), matching an edit form that pre-populates from
/// `loadIspCustomerDetail` — a field the form never loaded must never be
/// silently kept, it is explicitly null.
///
/// [status] is CREATE-only. The edit mutation has no status parameter at
/// all: service status moves exclusively through `set_customerStatus`.
@immutable
class CustomerMutationDraft {
  const CustomerMutationDraft({
    required this.name,
    required this.phone,
    this.email,
    this.address,
    this.area,
    this.packageId,
    this.status,
    this.expiryDate,
    this.connectionDate,
    this.billingDay,
    this.monthlyFee,
    this.notes,
  });

  final String name, phone;
  final String? email, address, area, packageId, notes;

  /// Initial service status for a NEW customer (null = backend default
  /// `pending`). Never sent by the edit mutation.
  final String? status;
  final DateTime? expiryDate, connectionDate;
  final int? billingDay;
  final num? monthlyFee;

  /// Rebuilds an editable draft from the CANONICAL detail row — the only
  /// safe source for pre-population (tenant-verified server-side).
  factory CustomerMutationDraft.fromDetail(IspCustomerDetail detail) =>
      CustomerMutationDraft(
        name: detail.name,
        phone: detail.phone ?? '',
        email: detail.email,
        address: detail.address,
        area: detail.area,
        packageId: detail.package?.id == null || detail.package!.id.isEmpty
            ? null
            : detail.package!.id,
        expiryDate: detail.expiry,
        connectionDate: detail.connectionDate,
        billingDay: detail.billingDay,
        monthlyFee: detail.monthlyFee,
        notes: detail.notes,
      );

  static String? _emptyToNull(String? value) {
    final trimmed = value?.trim() ?? '';
    return trimmed.isEmpty ? null : trimmed;
  }

  CustomerMutationDraft sanitized() => CustomerMutationDraft(
    name: name.trim(),
    phone: phone.trim(),
    email: _emptyToNull(email),
    address: _emptyToNull(address),
    area: _emptyToNull(area),
    packageId: _emptyToNull(packageId),
    status: _emptyToNull(status)?.toLowerCase(),
    expiryDate: expiryDate,
    connectionDate: connectionDate,
    billingDay: billingDay,
    monthlyFee: monthlyFee,
    notes: _emptyToNull(notes),
  );

  /// First error of the SAME ladder the backend applies; null when the
  /// draft may be sent. Re-checked server-side regardless — this only
  /// saves a round-trip, it is not the security boundary.
  String? validate() {
    final normalized = sanitized();
    final fieldError = CustomerMutationRules.nameError(normalized.name) ??
        CustomerMutationRules.phoneError(normalized.phone) ??
        CustomerMutationRules.emailError(normalized.email ?? '') ??
        CustomerMutationRules.addressError(normalized.address ?? '') ??
        CustomerMutationRules.areaError(normalized.area ?? '') ??
        CustomerMutationRules.notesError(normalized.notes ?? '') ??
        CustomerMutationRules.billingDayValueError(normalized.billingDay) ??
        CustomerMutationRules.monthlyFeeValueError(normalized.monthlyFee);
    if (fieldError != null) return fieldError;
    if (normalized.status != null &&
        !CustomerMutationRules.isServiceStatus(normalized.status!)) {
      return 'Unknown service status.';
    }
    return null;
  }
}

/// Why a customer mutation was accepted or rejected. Business outcomes are
/// returned as values (never as thrown raw backend errors): the UI can only
/// ever show [CustomerMutationResult.message]. Every code below is emitted
/// by the stable `{ok, code, message, customer}` envelope of
/// `create_tenant_customer` / `update_tenant_customer`, or mapped from the
/// raised errors of the REUSED `set_customer_service_status` RPC.
enum CustomerMutationState {
  success,
  validationFailed,

  /// Not signed in / no usable session (42501 `Authentication required`,
  /// HTTP 401/403, or a sign-in guard failure).
  unauthorized,

  /// Signed in, but the role may not change customers: the typed
  /// `permission_denied` envelope code or the status RPC's `Forbidden`.
  permissionDenied,

  /// No active ISP membership resolved for this session (42501
  /// `No active ISP membership`).
  tenantMismatch,
  customerNotFound,
  duplicateCustomer,
  invalidPackage,
  invalidStatus,

  /// Plan feature off (`feature_disabled` / the status RPC's Forbidden
  /// after the client-side feature pre-check already passed).
  featureDisabled,

  /// Subscription restricted (`restricted` / `Subscription restricted`).
  restricted,

  /// The plan's customers limit (phase4_guard P0403) is reached.
  limitReached,
  backendConflict,
  backendError,
}

/// One customer-mutation attempt. [customerId] carries the CANONICAL id the
/// atomic RPC returns (server-generated uuid — this phase has no customer
/// code column, the uuid IS the identity).
@immutable
class CustomerMutationResult {
  const CustomerMutationResult({
    required this.state,
    required this.message,
    this.customerId,
    this.customerName,
  });

  final CustomerMutationState state;
  final String message;

  /// Canonical id of the created/edited customer (null unless the backend
  /// returned a row).
  final String? customerId;
  final String? customerName;

  bool get isSuccess => state == CustomerMutationState.success;

  /// Canonical customer state may have changed — the caller must drop
  /// cached customer reads and re-fetch. Every refusal above proves no
  /// write happened (the RPCs answer before, or roll back to their
  /// savepoint after, any error).
  bool get affectsCustomerState => switch (state) {
    CustomerMutationState.success ||
    CustomerMutationState.backendConflict ||
    CustomerMutationState.duplicateCustomer => true,
    _ => false,
  };
}

/// The one place that decides whether each customer mutation action may be
/// SHOWN. It mirrors — never replaces — the service's data-layer guard
/// (`_adminGuard(permission: …)` + the `customers` feature) and the
/// server-side `can_manage('customers')`: hiding a button is UI
/// convenience, not the security boundary.
abstract final class CustomerMutationAccess {
  static const String createPermission = 'customers.create';
  static const String editPermission = 'customers.edit';
  static const String statusPermission = 'customers.status';

  static bool canCreate(UserContext? context) => _allows(
    context,
    createPermission,
  );
  static bool canEdit(UserContext? context) => _allows(context, editPermission);
  static bool canChangeStatus(UserContext? context) => _allows(
    context,
    statusPermission,
  );

  static bool _allows(UserContext? context, String permission) {
    if (context == null || !context.isResolved) return false;
    if (context.role != AppRole.ispAdmin &&
        context.role != AppRole.ispEmployee) {
      return false;
    }
    if (!context.hasTenant) return false;
    // Staff need the very explicit grant; owners are admitted by role —
    // the same rule RouteGuard and RecordPaymentAccess apply.
    if (context.role.requiresExplicitPermission && !context.can(permission)) {
      return false;
    }
    return context.hasFeature('customers');
  }
}
