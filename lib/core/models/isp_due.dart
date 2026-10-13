import 'package:flutter/foundation.dart';

import 'isp_billing.dart';
import 'isp_dashboard.dart';

/// Centralized rules for the due / overdue collections workspace.
///
/// Everything here delegates to [IspInvoiceStatus] — the single source for
/// overdue, remaining-due and non-collectible decisions — so the workspace
/// can never classify an invoice differently from the billing module or
/// the dashboard.
abstract final class IspDueRules {
  /// Server-side exclusion of invoices that are never "due": settled
  /// (`paid`) rows plus the shared non-collectible set. Everything else
  /// (partial, unpaid, unknown) still reaches the bounded refine, which
  /// re-checks the actual remaining amount.
  ///
  /// A row whose status says `paid` while its columns still show a balance
  /// is treated as settled here (backend data inconsistency — documented
  /// in the phase report); the dashboard KPI stays amount-authoritative.
  static const Set<String> neverDue = {'paid', ...IspInvoiceStatus.nonCollectible};

  /// Bucket date arithmetic: `today - N days` as a date-only value, so a
  /// `lt.` bound compares calendar days (never timestamps).
  static DateTime dateOnly(DateTime value) =>
      DateTime(value.year, value.month, value.day);

  /// Inclusive lower bound expressed as a strict `lt.` threshold:
  /// `dueDate <= today - days` ⇔ `dueDate < today - (days - 1)`.
  static String dueOnOrBeforeThreshold(DateTime today, int days) {
    final threshold = DateTime(today.year, today.month, today.day - (days - 1));
    return '${threshold.year.toString().padLeft(4, '0')}-'
        '${threshold.month.toString().padLeft(2, '0')}-'
        '${threshold.day.toString().padLeft(2, '0')}';
  }

  static bool sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;
}

/// One operational due-list filter. Each value is pushed down to PostgREST
/// as a `due_date` bound (see [IspDueRules.dueOnOrBeforeThreshold]); the
/// remaining-due / collectible condition is verified afterwards in a
/// bounded pass over the server page, because PostgREST cannot compare two
/// columns.
enum IspDueFilter {
  all,
  dueToday,
  overdue,
  over7,
  over30;

  String get label => switch (this) {
    all => 'All due',
    dueToday => 'Due today',
    overdue => 'Overdue',
    over7 => '7+ days',
    over30 => '30+ days',
  };
}

/// Collection priority of one due item — derived only from the invoice's
/// due date and remaining amount (no invented credit/risk score).
enum IspDueBucket {
  noDueDate,
  upcoming,
  dueToday,
  overdue1to6,
  overdue7to29,
  overdue30plus;

  String get label => switch (this) {
    noDueDate => 'No due date',
    upcoming => 'Due in future',
    dueToday => 'Due today',
    overdue1to6 => '1–6 days overdue',
    overdue7to29 => '7–29 days overdue',
    overdue30plus => '30+ days overdue',
  };

  bool get isOverdue =>
      this == overdue1to6 || this == overdue7to29 || this == overdue30plus;
}

/// One bounded, server-side filtered page of the tenant's due invoices.
@immutable
class IspDueQuery {
  const IspDueQuery({
    this.search = '',
    this.filter = IspDueFilter.all,
    this.offset = 0,
    this.limit = pageSize,
  });

  static const int pageSize = 20;

  /// Raw user text; the service strips PostgREST grammar characters.
  final String search;
  final IspDueFilter filter;
  final int offset, limit;

  @override
  bool operator ==(Object other) =>
      other is IspDueQuery &&
      other.search == search &&
      other.filter == filter &&
      other.offset == offset &&
      other.limit == limit;

  @override
  int get hashCode => Object.hash(search, filter, offset, limit);
}

/// One normalized row of the collection workspace. Widgets never touch raw
/// Supabase maps: money, days-overdue and the priority bucket are all
/// derived here from the centralized billing rules.
@immutable
class IspDueItem {
  const IspDueItem({
    required this.invoiceId,
    required this.customerId,
    required this.invoiceTotal,
    required this.paidAmount,
    this.rawStatus = '',
    this.dueDate,
    this.billingMonth,
    this.customerName,
    this.customerPhone,
    this.customerStatus,
    this.packageName,
  });

  final String invoiceId, customerId;

  /// Authoritative money columns from the invoice row.
  final num invoiceTotal, paidAmount;

  /// Raw backend invoice status; display goes through [statusLabel].
  final String rawStatus;
  final DateTime? dueDate, billingMonth;

  /// Merged from the page's batched customer/package lookups; null when
  /// the corresponding feature is disabled or the row has no link.
  final String? customerName, customerPhone, customerStatus, packageName;

  /// Remaining due = max(0, total − paid), shared with the dashboard and
  /// the billing module — computed once, never double-counted.
  num get remainingDue =>
      IspDashboardSnapshot.outstandingOf(invoiceTotal, paidAmount);

  /// Calendar days past the due date, or null when the invoice is not
  /// overdue (settled, non-collectible, no due date, or not past due yet).
  /// Centralized in [IspInvoiceStatus.daysOverdue].
  int? get daysOverdue => IspInvoiceStatus.daysOverdue(
    rawStatus: rawStatus,
    remaining: remainingDue,
    dueDate: dueDate,
  );

  bool get isOverdue => daysOverdue != null;

  /// Normalized invoice display state (Partial/Unpaid/Overdue/Other/…).
  String statusLabel([DateTime? now]) => IspInvoiceStatus.labelOf(
    rawStatus: rawStatus,
    remaining: remainingDue,
    paidAmount: paidAmount,
    dueDate: dueDate,
    now: now,
  );

  /// Collection priority bucket. Never reports positive overdue days for
  /// an invoice that is not overdue.
  IspDueBucket bucket([DateTime? now]) {
    final due = dueDate;
    if (due == null) return IspDueBucket.noDueDate;
    final days = daysOverdue;
    if (days != null) {
      if (days >= 30) return IspDueBucket.overdue30plus;
      if (days >= 7) return IspDueBucket.overdue7to29;
      return IspDueBucket.overdue1to6;
    }
    final reference = now ?? DateTime.now();
    return IspDueRules.sameDay(due, reference)
        ? IspDueBucket.dueToday
        : IspDueBucket.upcoming;
  }
}

/// One page of due items. No backend total is reported: PostgREST cannot
/// express `remaining > 0`, so an exact "N due" count would be a
/// server-side approximation of the refine — the UI reports what is
/// actually loaded and labels the KPI card "shown results".
@immutable
class IspDuePage {
  const IspDuePage({required this.items, required this.offset, required this.hasMore});

  final List<IspDueItem> items;
  final int offset;
  final bool hasMore;
}

/// KPIs over the currently loaded (filtered) due rows — explicitly NOT an
/// all-time or whole-tenant aggregate. The UI labels the card as the shown
/// scope, so a paginated page can never dress itself up as a global total.
@immutable
class IspDueSummary {
  const IspDueSummary({
    required this.count,
    required this.outstanding,
    required this.overdueAmount,
    required this.dueTodayAmount,
    required this.over7Amount,
    required this.over30Amount,
    required this.customersWithDue,
    required this.overdueCustomers,
  });

  factory IspDueSummary.of(List<IspDueItem> items) {
    num outstanding = 0,
        overdue = 0,
        dueToday = 0,
        over7 = 0,
        over30 = 0;
    final withDue = <String>{};
    final overdueCustomers = <String>{};
    for (final item in items) {
      final remaining = item.remainingDue;
      if (remaining > 0) {
        outstanding += remaining;
        withDue.add(item.customerId);
      }
      final days = item.daysOverdue;
      if (days != null) {
        overdue += remaining;
        overdueCustomers.add(item.customerId);
        if (days >= 30) over30 += remaining;
        if (days >= 7) over7 += remaining;
      } else if (item.bucket() == IspDueBucket.dueToday) {
        dueToday += remaining;
      }
    }
    return IspDueSummary(
      count: items.length,
      outstanding: outstanding,
      overdueAmount: overdue,
      dueTodayAmount: dueToday,
      over7Amount: over7,
      over30Amount: over30,
      customersWithDue: withDue.length,
      overdueCustomers: overdueCustomers.length,
    );
  }

  final int count;
  final num outstanding,
      overdueAmount,
      dueTodayAmount,
      over7Amount,
      over30Amount;
  final int customersWithDue, overdueCustomers;
}
