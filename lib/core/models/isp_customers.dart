import 'package:flutter/foundation.dart';

import 'models.dart';

/// Normalized display of the existing backend customer statuses.
///
/// Unknown or blank values map to [otherLabel] — never to Active. No new
/// status values are invented here; the raw backend value is preserved on
/// [IspCustomerSummary.status] for filtering.
abstract final class IspCustomerStatus {
  static const otherLabel = 'Other';

  static String normalize(String raw) => raw.trim().toLowerCase();

  static String labelOf(String raw) => switch (normalize(raw)) {
    'active' => 'Active',
    'pending' => 'Pending',
    'offline' => 'Offline',
    'inactive' => 'Inactive',
    'suspended' => 'Suspended',
    'expired' => 'Expired',
    'disconnected' => 'Disconnected',
    _ => otherLabel,
  };

  /// Only the literal backend value `active` counts as active.
  static bool isActive(String raw) => normalize(raw) == 'active';

  /// The six backend service statuses — the ONLY values any status
  /// mutation may ever send (`set_customer_service_status` rejects every
  /// other value, and the customers CHECK constraint allows nothing else).
  /// Never invent a seventh value.
  static const List<String> serviceStatuses = [
    'pending',
    'active',
    'offline',
    'suspended',
    'expired',
    'disconnected',
  ];

  /// Precise label for pickers that CHOOSE a status. Display chips keep
  /// [labelOf]'s conservative "Other" rendering for unknown raw values;
  /// a picker must show every legal target value exactly.
  static String serviceStatusLabel(String raw) => switch (normalize(raw)) {
    'pending' => 'Pending',
    'active' => 'Active',
    'offline' => 'Offline',
    'suspended' => 'Suspended',
    'expired' => 'Expired',
    'disconnected' => 'Disconnected',
    _ => raw.trim(),
  };
}

/// One bounded, server-side customer-list request.
///
/// Search/status/package filters are pushed down to PostgREST; [offset] +
/// [limit] implement the page window, so the app never performs an
/// unbounded customer-table load.
@immutable
class IspCustomerQuery {
  const IspCustomerQuery({
    this.search = '',
    this.status,
    this.packageId,
    this.offset = 0,
    this.limit = pageSize,
  });

  static const int pageSize = 20;

  /// Raw user text; the service strips PostgREST grammar characters.
  final String search;

  /// Exact backend status value (`active`/`inactive`/`suspended`/…);
  /// null means no status filter.
  final String? status;
  final String? packageId;
  final int offset, limit;

  @override
  bool operator ==(Object other) =>
      other is IspCustomerQuery &&
      other.search == search &&
      other.status == status &&
      other.packageId == packageId &&
      other.offset == offset &&
      other.limit == limit;

  @override
  int get hashCode => Object.hash(search, status, packageId, offset, limit);
}

/// One row of the admin customer list. Every value is nullable when the
/// backend/plan does not supply it — nothing is fabricated.
@immutable
class IspCustomerSummary {
  const IspCustomerSummary({
    required this.id,
    required this.name,
    required this.status,
    this.phone,
    this.email,
    this.packageId,
    this.packageName,
    this.monthlyCharge,
    this.outstandingDue,
    this.joinedAt,
  });

  final String id, name;

  /// Raw backend status, lowercased. Use [IspCustomerStatus] to display it.
  final String status;
  final String? phone, email, packageId, packageName;
  final num? monthlyCharge, outstandingDue;
  final DateTime? joinedAt;
}

/// One page of customer results plus the plan context the list header and
/// filters need (null when the packages feature is disabled).
@immutable
class IspCustomerPage {
  const IspCustomerPage({
    required this.customers,
    required this.total,
    required this.offset,
    required this.hasMore,
    this.packages,
  });

  final List<IspCustomerSummary> customers;

  /// Exact backend count for the active filters; -1 when the backend did
  /// not provide one (the UI then falls back to the loaded row count).
  final int total;
  final int offset;
  final bool hasMore;
  final List<Plan>? packages;
}

/// Full detail of one tenant customer: profile, connection/package and a
/// safe billing/activity summary. Sections are null when unavailable.
@immutable
class IspCustomerDetail {
  const IspCustomerDetail({
    required this.id,
    required this.name,
    required this.status,
    this.phone,
    this.email,
    this.address,
    this.area,
    this.joinedAt,
    this.expiry,
    this.connectionDate,
    this.package,
    this.billingDay,
    this.monthlyFee,
    this.notes,
    this.outstandingDue,
    this.billingUnavailable = false,
    this.latestBill,
    this.recentPayments = const [],
  });

  final String id, name, status;
  final String? phone, email, address, area;
  final DateTime? joinedAt, expiry, connectionDate;

  /// Package row (speeds + monthly charge) when the packages feature is on.
  final Plan? package;

  /// Billing-cycle day (1–28) and the customer-specific monthly fee — both
  /// nullable columns; null means "not set", never a fabricated default.
  final int? billingDay;
  final num? monthlyFee;

  /// Free-text operator notes on the customer.
  final String? notes;

  /// null when the billing feature is disabled.
  final num? outstandingDue;

  /// True when the existing authoritative billing balance contract could not
  /// provide a value. The UI must show unavailable, never substitute zero.
  final bool billingUnavailable;

  /// Most recent invoice by billing month (display only).
  final Invoice? latestBill;

  /// Up to five newest payments when the payments feature is on.
  final List<Payment> recentPayments;
}
