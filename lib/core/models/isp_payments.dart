import 'package:flutter/foundation.dart';

import 'isp_billing.dart';

/// Centralized display rules for the existing backend payment (`payments`)
/// rows. Every status/money classification of the payments module lives
/// here — widgets and summaries never reimplement it.
///
/// Trust model (documented in the phase report):
/// * the same failed set the dashboard aggregation excludes from
///   "collected" (`failed`/`cancelled`/`canceled`/`void`/`refunded`/
///   `reversed`), so a list summary can never disagree with the dashboard
///   KPI for the same rows;
/// * a returned payment (`refunded`/`reversed`) is a subset of the failed
///   set and is bucketed separately, so the summary buckets are disjoint
///   and add up to the shown total; /// * both confirmed-collection values of the contract — `successful`
///   (customer flows) and `verified` (the atomic admin collection RPC
///   writes `verified`) — are shown as Successful; an unknown or blank
///   raw status always displays as [otherLabel], never as a positive
///   state.
abstract final class IspPaymentStatus {
  static const otherLabel = 'Other';

  /// Payments that never reached (or have left) the ISP's account — the
  /// exact set the dashboard excludes from its collected totals.
  static const Set<String> failed = {
    'failed',
    'cancelled',
    'canceled',
    'void',
    'refunded',
    'reversed',
  };

  /// Money handed back to the customer. A subset of [failed].
  static const Set<String> returned = {'refunded', 'reversed'};

  /// [failed] minus [returned]: failed attempts and voided rows. Derived
  /// (never re-typed) so the two groups can never drift apart.
  static final Set<String> failedOnly = failed.difference(returned);

  static String normalize(String raw) => raw.trim().toLowerCase();

  static bool isFailed(String raw) => failed.contains(normalize(raw));

  static bool isReturned(String raw) => returned.contains(normalize(raw));

  /// Dashboard parity: a payment counts as collected exactly when it is
  /// NOT in the failed set (unknown/blank statuses included).
  static bool isCollected(String raw) => !isFailed(raw);

  /// The one display mapping for payment states: Successful / Failed /
  /// Cancelled / Void / Refunded / Reversed from the known contract (plus
  /// `verified`, the ledger status of a recorded admin collection), and
  /// Other for anything unknown or blank — never dressed up as a
  /// successful payment.
  static String labelOf(String raw) => switch (normalize(raw)) {
    'successful' || 'verified' => 'Successful',
    'failed' => 'Failed',
    'cancelled' || 'canceled' => 'Cancelled',
    'void' => 'Void',
    'refunded' => 'Refunded',
    'reversed' => 'Reversed',
    _ => otherLabel,
  };
}

/// One selectable payments-list filter. Every filter is pushed down to
/// PostgREST as an exact status condition, so the page window, the exact
/// count and "load more" all describe the same server-side result set.
enum IspPaymentFilter {
  all,
  successful,
  failed,
  refunded;

  String get label => switch (this) {
    all => 'All',
    successful => 'Successful',
    failed => 'Failed',
    refunded => 'Refunded',
  };
}

/// One bounded, server-side filtered page of the tenant's payments.
///
/// Search/status filters are pushed down to PostgREST; [offset] + [limit]
/// implement the page window, so the app never performs an unbounded
/// payments-table load.
@immutable
class IspPaymentQuery {
  const IspPaymentQuery({
    this.search = '',
    this.filter = IspPaymentFilter.all,
    this.customerId,
    this.offset = 0,
    this.limit = pageSize,
  });

  static const int pageSize = 20;

  /// Raw user text; the service strips PostgREST grammar characters.
  final String search;
  final IspPaymentFilter filter;

  /// Optional customer scoping (e.g. opened from a customer's detail).
  final String? customerId;
  final int offset, limit;

  @override
  bool operator ==(Object other) =>
      other is IspPaymentQuery &&
      other.search == search &&
      other.filter == filter &&
      other.customerId == customerId &&
      other.offset == offset &&
      other.limit == limit;

  @override
  int get hashCode => Object.hash(search, filter, customerId, offset, limit);
}

/// One row of the admin payments list. Values are only present when the
/// backend supplied them — nothing is fabricated (a payment without a
/// parseable date keeps `createdAt == null` and is never given one).
@immutable
class IspPayment {
  const IspPayment({
    required this.id,
    required this.customerId,
    required this.amount,
    this.rawStatus = '',
    this.method = '',
    this.createdAt,
    this.transactionId,
    this.customerName,
    this.customerPhone,
  });

  final String id, customerId;

  /// Authoritative `amount` column from the payment row.
  final num amount;

  /// Raw backend status (kept for filtering/debugging); display goes
  /// through [statusLabel].
  final String rawStatus;
  final String method;
  final DateTime? createdAt;
  final String? transactionId;

  /// Merged from the tenant's batched customer lookup; null when the
  /// customers feature is disabled or the row has no customer link.
  final String? customerName, customerPhone;

  /// Same rule the dashboard uses for its collected total.
  bool isCollected() => IspPaymentStatus.isCollected(rawStatus);

  /// Normalized display state (Successful/Failed/Cancelled/Void/Refunded/
  /// Reversed/Other). See [IspPaymentStatus.labelOf].
  String statusLabel() => IspPaymentStatus.labelOf(rawStatus);
}

/// One page of payment results with the exact backend count for the active
/// filters.
@immutable
class IspPaymentPage {
  const IspPaymentPage({
    required this.payments,
    required this.total,
    required this.offset,
    required this.hasMore,
  });

  final List<IspPayment> payments;

  /// Exact backend count for the active filters; -1 when the backend did
  /// not provide one (the UI then falls back to the loaded row count).
  final int total;
  final int offset;
  final bool hasMore;
}

/// Full detail of one tenant payment plus the customer context the backend
/// actually links it to. Sections are null/empty when the corresponding
/// feature or row is unavailable.
@immutable
class IspPaymentDetail {
  const IspPaymentDetail({
    required this.payment,
    this.recentInvoices = const [],
  });

  final IspPayment payment;

  /// Newest invoices of the payment's customer (the backend has no
  /// invoice↔payment link column) when the billing feature is on — shown
  /// as account context, never as "the invoice this payment settled".
  final List<IspInvoice> recentInvoices;
}

/// Sums over the currently loaded (filtered) payment rows — explicitly NOT
/// an all-time or whole-tenant aggregate. The UI must label it as the shown
/// scope, because pagination means only these rows are known.
///
/// The three buckets are disjoint and use the dashboard's rules, so
/// `collected + failed + refunded` equals the total of the shown rows and a
/// list summary can never disagree with the dashboard KPI for the same
/// rows. An unknown/blank status lands in [collected] exactly like the
/// dashboard counts it (while still displaying as Other in the row).
@immutable
class IspPaymentsSummary {
  const IspPaymentsSummary({
    required this.count,
    required this.collected,
    required this.failed,
    required this.refunded,
  });

  factory IspPaymentsSummary.of(List<IspPayment> payments) {
    num collected = 0, failed = 0, refunded = 0;
    for (final payment in payments) {
      final raw = payment.rawStatus;
      if (IspPaymentStatus.isReturned(raw)) {
        refunded += payment.amount;
      } else if (IspPaymentStatus.isFailed(raw)) {
        failed += payment.amount;
      } else {
        collected += payment.amount;
      }
    }
    return IspPaymentsSummary(
      count: payments.length,
      collected: collected,
      failed: failed,
      refunded: refunded,
    );
  }

  final int count;
  final num collected, failed, refunded;
}
