import 'package:flutter/foundation.dart';

/// One recent customer row of the tenant-scoped ISP dashboard.
///
/// [status] holds the raw backend value (lowercase); unknown values are
/// never treated as active. [joined] is null when the backend row carried
/// no parseable date — it is never fabricated.
@immutable
class IspRecentCustomer {
  const IspRecentCustomer({
    required this.id,
    required this.name,
    required this.status,
    this.joined,
    this.packageId,
    this.packageName,
  });

  final String id, name, status;
  final DateTime? joined;
  final String? packageId, packageName;
}

/// One recent payment row of the tenant-scoped ISP dashboard.
///
/// Customer attribution comes from the tenant's own customer rows; when the
/// customers feature is disabled only [customerId] is shown.
@immutable
class IspRecentPayment {
  const IspRecentPayment({
    required this.amount,
    required this.method,
    this.date,
    this.customerId,
    this.customerName,
    this.status,
  });

  final num amount;
  final String method;
  final DateTime? date;
  final String? customerId, customerName, status;
}

/// One normalized, tenant-scoped snapshot of the ISP operational dashboard.
///
/// Every metric is nullable: null means "not available from the current
/// backend contract or disabled by the tenant's plan features" and must be
/// rendered as an unavailable/omitted state — never as a fabricated number.
/// Financial fields are computed in the service layer from live
/// invoice/payment rows with the documented rules (see report): partial
/// payments reduce a bill exactly once, waived/cancelled invoices are
/// excluded, and [collectionRate] is guarded against divide-by-zero.
@immutable
class IspDashboardSnapshot {
  const IspDashboardSnapshot({
    required this.generatedAt,
    this.totalCustomers,
    this.activeCustomers,
    this.inactiveCustomers,
    this.suspendedCustomers,
    this.billedThisMonth,
    this.collectedThisMonth,
    this.outstandingDue,
    this.overdueAmount,
    this.collectionRate,
    this.activePackages,
    this.newCustomersThisMonth,
    this.recentPayments,
    this.recentCustomers,
    this.openTickets,
    this.pendingServiceRequests,
    this.currency,
  });

  final int? totalCustomers,
      activeCustomers,
      inactiveCustomers,
      suspendedCustomers,
      activePackages,
      newCustomersThisMonth,
      openTickets,
      pendingServiceRequests;
  final num? billedThisMonth,
      collectedThisMonth,
      outstandingDue,
      overdueAmount;

  /// null when the payments feature is disabled for the tenant.
  final List<IspRecentPayment>? recentPayments;

  /// null when the customers feature is disabled for the tenant.
  final List<IspRecentCustomer>? recentCustomers;

  /// null when either side is unavailable or [billedThisMonth] is zero.
  final double? collectionRate;

  /// Null when the backend/branding payload provides no currency config.
  /// The app keeps using its single existing money formatter in that case.
  final String? currency;

  final DateTime generatedAt;

  /// Null when every feature-gated group is unavailable (nothing to show).
  /// A tenant with real zero values still counts as data (0 is not null).
  bool get hasData =>
      totalCustomers != null ||
      activeCustomers != null ||
      inactiveCustomers != null ||
      suspendedCustomers != null ||
      billedThisMonth != null ||
      collectedThisMonth != null ||
      outstandingDue != null ||
      overdueAmount != null ||
      activePackages != null ||
      newCustomersThisMonth != null ||
      openTickets != null ||
      pendingServiceRequests != null ||
      (recentPayments?.isNotEmpty ?? false) ||
      (recentCustomers?.isNotEmpty ?? false);

  /// Outstanding Due = max(0, Billed − Paid) per invoice, so a partial
  /// payment reduces the bill exactly once and overpayment never produces a
  /// negative due.
  static num outstandingOf(num amount, num paid) {
    final value = amount - paid;
    return value < 0 ? 0 : value;
  }

  /// Collection Rate = Collected / Billed × 100.
  ///
  /// Returns null instead of dividing when billed is zero, negative or
  /// unavailable, so an empty billing period can never crash or display a
  /// misleading 0%.
  static double? computeCollectionRate({num? collected, num? billed}) {
    if (collected == null || billed == null || billed <= 0) return null;
    return (collected / billed) * 100;
  }
}
