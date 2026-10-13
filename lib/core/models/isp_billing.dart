import 'package:flutter/foundation.dart';

import 'isp_dashboard.dart';
import 'models.dart';

/// Centralized display rules for the existing backend invoice (`bills`)
/// rows. Every date/status calculation of the billing module lives here —
/// widgets never reimplement it.
///
/// Trust model (documented in the phase report):
/// * money always comes from the authoritative `amount`/`paid` columns via
///   [IspDashboardSnapshot.outstandingOf], so a partial payment reduces an
///   invoice exactly once and overpayment never goes negative;
/// * the raw `status` column is only trusted for the states the existing
///   contract already uses — `paid`/`partial`/`unpaid` plus the
///   non-collectible `waived`/`cancelled`/`canceled`/`void`;
/// * an unknown or blank raw status always displays as [otherLabel] —
///   never as Paid.
abstract final class IspInvoiceStatus {
  static const otherLabel = 'Other';

  /// Non-collectible states: excluded from overdue maths and summary sums
  /// (the same set the dashboard aggregation already uses).
  static const Set<String> nonCollectible = {
    'waived',
    'cancelled',
    'canceled',
    'void',
  };

  /// Raw money states the backend stores (observed in the existing
  /// fixtures/contract). Anything else is unknown.
  static const Set<String> moneyStates = {'paid', 'partial', 'unpaid'};

  static String normalize(String raw) => raw.trim().toLowerCase();

  static bool isNonCollectible(String raw) =>
      nonCollectible.contains(normalize(raw));

  /// Overdue ⇔ remaining due > 0 AND a due date exists AND that date is in
  /// the past (still not overdue on the due day itself) AND the invoice is
  /// collectible. Delegates to [daysOverdue] so the due workspace and this
  /// rule can never disagree.
  static bool isOverdue({
    required String rawStatus,
    required num remaining,
    DateTime? dueDate,
    DateTime? now,
  }) =>
      daysOverdue(
        rawStatus: rawStatus,
        remaining: remaining,
        dueDate: dueDate,
        now: now,
      ) !=
      null;

  /// Calendar days past the due date for an invoice that is still
  /// collectible and still owes something; null when it is NOT overdue
  /// (settled, non-collectible, no due date, or due today/in the future),
  /// so callers can never present positive overdue days for an invoice
  /// that is not overdue. Date-boundary safe: the comparison uses
  /// date-only values, so a due date becomes overdue at the start of the
  /// following local day.
  static int? daysOverdue({
    required String rawStatus,
    required num remaining,
    DateTime? dueDate,
    DateTime? now,
  }) {
    if (remaining <= 0 || dueDate == null || isNonCollectible(rawStatus)) {
      return null;
    }
    final reference = now ?? DateTime.now();
    // Date-only arithmetic on UTC midnights: local midnight differences
    // would truncate (or round up) across a DST transition, so a 1-day
    // overdue invoice could report 0 or 2 days.
    final today = DateTime.utc(reference.year, reference.month, reference.day);
    final due = DateTime.utc(dueDate.year, dueDate.month, dueDate.day);
    final days = today.difference(due).inDays;
    return days > 0 ? days : null;
  }

  /// The one display mapping for invoice states:
  /// Cancelled / Void / Waived (raw non-collectible), Overdue (derived from
  /// the due date), Paid / Partial / Unpaid (money-derived within a known
  /// raw state), otherwise Other — an unknown raw status is never shown as
  /// Paid even when the amounts happen to balance.
  static String labelOf({
    required String rawStatus,
    required num remaining,
    required num paidAmount,
    DateTime? dueDate,
    DateTime? now,
  }) {
    switch (normalize(rawStatus)) {
      case 'cancelled':
      case 'canceled':
        return 'Cancelled';
      case 'void':
        return 'Void';
      case 'waived':
        return 'Waived';
      case 'paid':
      case 'partial':
      case 'unpaid':
        break; // known money state — resolved from the amounts below
      default:
        return otherLabel;
    }
    if (remaining <= 0) return 'Paid';
    if (isOverdue(
      rawStatus: rawStatus,
      remaining: remaining,
      dueDate: dueDate,
      now: now,
    )) {
      return 'Overdue';
    }
    return paidAmount > 0 ? 'Partial' : 'Unpaid';
  }
}

/// One selectable billing-list filter.
///
/// [rawStatus] filters are pushed down to PostgREST as an exact status
/// match; [IspInvoiceFilter.overdue] and [IspInvoiceFilter.dueToday] push
/// their date bound down and then verify the remaining-due condition in a
/// bounded client-side pass (PostgREST cannot compare two columns).
enum IspInvoiceFilter {
  all(null),
  paid('paid'),
  partial('partial'),
  unpaid('unpaid'),
  overdue(null),
  dueToday(null);

  const IspInvoiceFilter(this.rawStatus);

  /// Backend `status` value queried for money-state filters; null for the
  /// filters expressed through `due_date`.
  final String? rawStatus;

  String get label => switch (this) {
    all => 'All',
    paid => 'Paid',
    partial => 'Partial',
    unpaid => 'Unpaid',
    overdue => 'Overdue',
    dueToday => 'Due today',
  };
}

/// One bounded, server-side filtered page of the tenant's invoices.
///
/// Search/status/date filters are pushed down to PostgREST; [offset] +
/// [limit] implement the page window, so the app never performs an
/// unbounded bills-table load.
@immutable
class IspInvoiceQuery {
  const IspInvoiceQuery({
    this.search = '',
    this.filter = IspInvoiceFilter.all,
    this.customerId,
    this.offset = 0,
    this.limit = pageSize,
  });

  static const int pageSize = 20;

  /// Raw user text; the service strips PostgREST grammar characters.
  final String search;
  final IspInvoiceFilter filter;

  /// Optional customer scoping (e.g. opened from a customer's detail).
  final String? customerId;
  final int offset, limit;

  @override
  bool operator ==(Object other) =>
      other is IspInvoiceQuery &&
      other.search == search &&
      other.filter == filter &&
      other.customerId == customerId &&
      other.offset == offset &&
      other.limit == limit;

  @override
  int get hashCode => Object.hash(search, filter, customerId, offset, limit);
}

/// One row of the admin billing list. Values are only present when the
/// backend supplied them — nothing is fabricated.
@immutable
class IspInvoice {
  const IspInvoice({
    required this.id,
    required this.customerId,
    required this.amount,
    required this.paidAmount,
    this.rawStatus = '',
    this.billingMonth,
    this.dueDate,
    this.customerName,
    this.customerPhone,
  });

  final String id, customerId;

  /// Authoritative money columns from the invoice row.
  final num amount, paidAmount;

  /// Raw backend status (kept for filtering/debugging); display goes
  /// through [statusLabel].
  final String rawStatus;
  final DateTime? billingMonth, dueDate;

  /// Merged from the tenant's batched customer lookup; null when the
  /// customers feature is disabled or the row has no customer link.
  final String? customerName, customerPhone;

  /// Remaining due = max(0, total − paid) — computed once, never
  /// double-counted (shared with the dashboard aggregation).
  num get remaining => IspDashboardSnapshot.outstandingOf(amount, paidAmount);

  bool isOverdue([DateTime? now]) => IspInvoiceStatus.isOverdue(
    rawStatus: rawStatus,
    remaining: remaining,
    dueDate: dueDate,
    now: now,
  );

  /// Normalized display state (Paid/Partial/Unpaid/Overdue/Cancelled/Void/
  /// Waived/Other). See [IspInvoiceStatus.labelOf].
  String statusLabel([DateTime? now]) => IspInvoiceStatus.labelOf(
    rawStatus: rawStatus,
    remaining: remaining,
    paidAmount: paidAmount,
    dueDate: dueDate,
    now: now,
  );
}

/// One page of invoice results with the exact backend count for the active
/// filters.
@immutable
class IspInvoicePage {
  const IspInvoicePage({
    required this.invoices,
    required this.total,
    required this.offset,
    required this.hasMore,
  });

  final List<IspInvoice> invoices;

  /// Exact backend count for the active filters; -1 when the backend did
  /// not provide one (the UI then falls back to the loaded row count).
  final int total;
  final int offset;
  final bool hasMore;
}

/// Full detail of one tenant invoice plus its customer/package/payment
/// context. Sections are null/empty when the corresponding feature or row
/// is unavailable.
@immutable
class IspInvoiceDetail {
  const IspInvoiceDetail({
    required this.invoice,
    this.package,
    this.recentPayments = const [],
  });

  final IspInvoice invoice;

  /// Package of the invoice's customer when the packages feature is on.
  final Plan? package;

  /// Newest payments on the invoice's customer account (the backend has no
  /// invoice↔payment link column) when the payments feature is on.
  final List<Payment> recentPayments;

  String? get customerName => invoice.customerName;
  String? get customerPhone => invoice.customerPhone;
}

/// Sums over the currently loaded (filtered) invoice rows — explicitly NOT
/// an all-time or whole-tenant aggregate. The UI must label it as the shown
/// scope, because pagination means only these rows are known. Rows with a
/// non-collectible status are skipped so billed/collected/outstanding stay
/// consistent with the dashboard aggregation.
@immutable
class IspBillingSummary {
  const IspBillingSummary({
    required this.count,
    required this.billed,
    required this.collected,
    required this.outstanding,
    required this.overdueAmount,
  });

  factory IspBillingSummary.of(List<IspInvoice> invoices) {
    num billed = 0, collected = 0, outstanding = 0, overdue = 0;
    for (final invoice in invoices) {
      if (IspInvoiceStatus.isNonCollectible(invoice.rawStatus)) continue;
      billed += invoice.amount;
      collected += invoice.paidAmount;
      outstanding += invoice.remaining;
      if (invoice.isOverdue()) overdue += invoice.remaining;
    }
    return IspBillingSummary(
      count: invoices.length,
      billed: billed,
      collected: collected,
      outstanding: outstanding,
      overdueAmount: overdue,
    );
  }

  final int count;
  final num billed, collected, outstanding, overdueAmount;
}
