import 'package:flutter/foundation.dart';

import '../utils/format.dart';
import 'isp_staff.dart';
import 'user_context.dart';

/// The additive finance report RPCs do not return an `ok` flag. Reject
/// incomplete envelopes rather than presenting missing financial data as zero.
num _requiredReportNumber(Map<String, dynamic> json, String key) {
  final value = num.tryParse('${json[key]}');
  if (value == null || !value.isFinite) {
    throw FormatException('Missing report field: $key');
  }
  return value;
}

class IspReportsOverview {
  IspReportsOverview.fromEnvelope(Map<String, dynamic> json)
    : values = Map.unmodifiable({
        for (final key in keys) key: _requiredReportNumber(json, key),
      }),
      successRate = json['collection_success_rate'] == null
          ? null
          : _requiredReportNumber(json, 'collection_success_rate');

  static const keys = [
    'collection_total',
    'collection_total_count',
    'collection_today',
    'collection_month',
    'total_due',
    'overdue_amount',
    'paid_customers',
    'unpaid_customers',
    'active_customers',
    'expired_customers',
    'customers_total',
    'range_collected',
    'range_collected_count',
    'range_failed',
    'range_failed_count',
  ];
  final Map<String, num> values;
  final num? successRate;
}

enum CollectionPageSort { createdAt, amount, customer }

class IspCollectionPageQuery {
  const IspCollectionPageQuery({
    required this.range,
    this.search = '',
    this.offset = 0,
    this.limit = 50,
    this.sort = CollectionPageSort.createdAt,
    this.ascending = false,
  });
  final IspReportRange range;
  final String search;
  final int offset;
  final int limit;
  final CollectionPageSort sort;
  final bool ascending;
  int get safeOffset => offset < 0 ? 0 : offset;
  int get safeLimit => limit.clamp(1, 200);
  String get sortValue => switch (sort) {
    CollectionPageSort.createdAt => 'created_at',
    CollectionPageSort.amount => 'amount',
    CollectionPageSort.customer => 'customer',
  };
  Object get cacheKey =>
      (range, search.trim(), safeOffset, safeLimit, sort, ascending);
}

class IspCollectionPage {
  IspCollectionPage.fromEnvelope(Map<String, dynamic> json)
    : total = _requiredReportNumber(json, 'total'),
      count = _requiredReportNumber(json, 'count').toInt(),
      rowsTotal = _requiredReportNumber(json, 'rows_total').toInt(),
      offset = _requiredReportNumber(json, 'offset').toInt(),
      limit = _requiredReportNumber(json, 'limit').toInt(),
      rows = (json['rows'] as List)
          .map(
            (row) => IspCollectionRow.fromJson(
              Map<String, dynamic>.from(row as Map),
            ),
          )
          .toList();
  final num total;
  final int count, rowsTotal, offset, limit;
  final List<IspCollectionRow> rows;
  bool get hasMore => rows.isNotEmpty && offset + rows.length < rowsTotal;
}

/// Which tenant report a screen, cache entry or service call belongs to.
///
/// The kind is the AppState cache key (together with the range/filter) and
/// the home-screen card gate — there is deliberately no second enum for
/// "which RPC", because every RPC name is derived from exactly one kind.
enum IspReportKind {
  collection,
  due,
  customer,
  billing,
  payment,
  package,
  activity,
  // Profit & Loss: the ONLY report whose source is a module outside the
  // reports surface (the expenses books), which is why its gate is a
  // permission — `expenses.view` — instead of a plan feature.
  pnl,
}

/// Date-range presets offered by the global report range selector.
/// [custom] is never resolved from "now" — it always carries the exact
/// dates the user picked, so no boundary is ever invented.
enum IspReportRangePreset {
  today,
  yesterday,
  last7Days,
  thisWeek,
  thisMonth,
  lastMonth,
  custom,
}

/// One report date range as a half-open LOCAL interval `[start, end)`.
///
/// Every preset boundary is a local midnight, so day/week/month scopes are
/// timezone-safe by construction; the UTC instants sent to the backend are
/// derived from these boundaries (never from server time), and
/// [offsetMinutes] travels with the request so the server buckets charts
/// by the client's local day.
///
/// Value equality (preset + start + end) makes the range a stable cache
/// key: reloading the same preset never refires a report call.
@immutable
class IspReportRange {
  const IspReportRange._(this.preset, this.start, this.end);

  /// Resolves one of the six time-based presets against [now] (local).
  /// The [IspReportRangePreset.custom] case throws — a custom range only
  /// exists through [IspReportRange.custom], never fabricated from now.
  factory IspReportRange.of(IspReportRangePreset preset, {DateTime? now}) {
    final local = now ?? DateTime.now();
    final day = DateTime(local.year, local.month, local.day);
    switch (preset) {
      case IspReportRangePreset.today:
        return IspReportRange._(preset, day, day.add(const Duration(days: 1)));
      case IspReportRangePreset.yesterday:
        return IspReportRange._(
          preset,
          day.subtract(const Duration(days: 1)),
          day,
        );
      case IspReportRangePreset.last7Days:
        // The seven local days ENDING today (today included):
        // [today-6, tomorrow). Local midnights on both ends, so the window
        // never shifts with the device timezone offset.
        return IspReportRange._(
          preset,
          day.subtract(const Duration(days: 6)),
          day.add(const Duration(days: 1)),
        );
      case IspReportRangePreset.thisWeek:
        // Monday-anchored local week (Dart weekday: Mon = 1 … Sun = 7).
        final monday = day.subtract(Duration(days: local.weekday - 1));
        return IspReportRange._(
          preset,
          monday,
          monday.add(const Duration(days: 7)),
        );
      case IspReportRangePreset.thisMonth:
        return IspReportRange._(
          preset,
          DateTime(local.year, local.month, 1),
          DateTime(local.year, local.month + 1, 1),
        );
      case IspReportRangePreset.lastMonth:
        return IspReportRange._(
          preset,
          DateTime(local.year, local.month - 1, 1),
          DateTime(local.year, local.month, 1),
        );
      case IspReportRangePreset.custom:
        throw ArgumentError(
          'A custom range requires explicit dates — use IspReportRange.custom.',
        );
    }
  }

  /// The six time-based presets, in display order. [custom] is offered by
  /// the selector separately (through the date picker).
  static const List<IspReportRangePreset> presets = [
    IspReportRangePreset.today,
    IspReportRangePreset.yesterday,
    IspReportRangePreset.last7Days,
    IspReportRangePreset.thisWeek,
    IspReportRangePreset.thisMonth,
    IspReportRangePreset.lastMonth,
  ];

  /// A custom range from two picked dates, BOTH inclusive (a single picked
  /// day is a one-day range). Stored half-open like every other preset.
  factory IspReportRange.custom(DateTime first, DateTime last) {
    final start = DateTime(first.year, first.month, first.day);
    var lastDay = DateTime(last.year, last.month, last.day);
    if (lastDay.isBefore(start)) lastDay = start;
    return IspReportRange._(
      IspReportRangePreset.custom,
      start,
      lastDay.add(const Duration(days: 1)),
    );
  }

  static IspReportRange today({DateTime? now}) =>
      IspReportRange.of(IspReportRangePreset.today, now: now);
  static IspReportRange thisMonth({DateTime? now}) =>
      IspReportRange.of(IspReportRangePreset.thisMonth, now: now);

  /// Inclusive start of the range, in the device's local time.
  final DateTime start;

  /// Exclusive end of the range (local). Always a local midnight for the
  /// presets and for custom ranges.
  final DateTime end;

  final IspReportRangePreset preset;

  /// The range as the half-open UTC instants the backend filters on
  /// (`created_at >= from AND created_at < to`).
  String get fromUtcIso => start.toUtc().toIso8601String();
  String get toUtcIso => end.toUtc().toIso8601String();

  /// The client's UTC offset for chart bucketing (`p_offset_minutes`).
  int get offsetMinutes => start.timeZoneOffset.inMinutes;

  static String _localDate(DateTime value) =>
      '${value.year.toString().padLeft(4, '0')}-'
      '${value.month.toString().padLeft(2, '0')}-'
      '${value.day.toString().padLeft(2, '0')}';

  /// First local calendar date of the range (`YYYY-MM-DD`) — the anchor
  /// date parameters such as `p_from` for the billing report.
  String get fromDate => _localDate(start);

  /// LAST local calendar date of the range (`YYYY-MM-DD`, inclusive) —
  /// `end` is exclusive, so subtract one day for date-anchored parameters.
  String get toDate => _localDate(end.subtract(const Duration(days: 1)));

  /// Today in the device's local calendar (`YYYY-MM-DD`) — the `p_as_of`
  /// reference date every point-in-time report uses.
  static String localToday([DateTime? now]) =>
      _localDate(now ?? DateTime.now());

  /// Human label for the selector chips and screen subtitles.
  String get label => switch (preset) {
    IspReportRangePreset.today => 'Today',
    IspReportRangePreset.yesterday => 'Yesterday',
    IspReportRangePreset.last7Days => 'Last 7 Days',
    IspReportRangePreset.thisWeek => 'This Week',
    IspReportRangePreset.thisMonth => 'This Month',
    IspReportRangePreset.lastMonth => 'Last Month',
    IspReportRangePreset.custom =>
      '${dateLabel(start)} – ${dateLabel(end.subtract(const Duration(days: 1)))}',
  };

  @override
  bool operator ==(Object other) =>
      other is IspReportRange &&
      other.preset == preset &&
      other.start == start &&
      other.end == end;

  @override
  int get hashCode => Object.hash(preset, start, end);
}

// ---------------------------------------------------------------------------
// Tolerant envelope parsing primitives. A malformed or partial payload can
// only ever produce ZEROS and EMPTY lists — never a fabricated KPI and
// never an exception that would mask the shape failure at the service edge.
// ---------------------------------------------------------------------------

num _numOf(Map<dynamic, dynamic> row, String key) {
  final value = row[key];
  if (value is num) return value;
  return num.tryParse(value?.toString() ?? '') ?? 0;
}

int _intOf(Map<dynamic, dynamic> row, String key) => _numOf(row, key).toInt();

String _textOf(Map<dynamic, dynamic> row, String key) =>
    row[key]?.toString() ?? '';

DateTime? _dateOf(Map<dynamic, dynamic> row, String key) =>
    DateTime.tryParse(row[key]?.toString() ?? '');

List<Map<String, dynamic>> _mapsOf(Object? value) => [
  if (value is List)
    for (final item in value)
      if (item is Map) Map<String, dynamic>.from(item),
];

/// One labeled aggregate used by the bar sections (method breakdown,
/// status split, growth series, actor/action counts).
@immutable
class IspReportSlice {
  const IspReportSlice({
    required this.label,
    required this.value,
    this.count = 0,
  });

  /// Raw backend label (method/status/day/package …) — casing and
  /// vocabulary are presentation, applied by the screens.
  final String label;

  /// The magnitude the bar length shows (money for amount-keyed slices,
  /// the row count for count-keyed ones).
  final num value;

  /// Row count behind the slice (equals [value] for count-keyed slices).
  final int count;

  /// `{label, amount, count}` — methods, statuses, collectors, daily.
  static IspReportSlice fromAmount(Map<String, dynamic> row) => IspReportSlice(
    label: _textOf(row, 'label'),
    value: _numOf(row, 'amount'),
    count: _intOf(row, 'count'),
  );

  /// `{label, count}` — customer statuses, package distribution, growth,
  /// actors, actions.
  static IspReportSlice fromCount(Map<String, dynamic> row) {
    final count = _intOf(row, 'count');
    return IspReportSlice(
      label: _textOf(row, 'label'),
      value: count,
      count: count,
    );
  }

  static List<IspReportSlice> list(
    Object? value,
    IspReportSlice Function(Map<String, dynamic>) parse,
  ) => [for (final row in _mapsOf(value)) parse(row)];
}

/// One month of the billing report's series (`{label, billed, paid}`).
@immutable
class IspMonthlyBucket {
  const IspMonthlyBucket({
    required this.label,
    required this.billed,
    required this.paid,
  });

  final String label;
  final num billed;
  final num paid;

  static IspMonthlyBucket fromJson(Map<String, dynamic> row) =>
      IspMonthlyBucket(
        label: _textOf(row, 'label'),
        billed: _numOf(row, 'billed'),
        paid: _numOf(row, 'paid'),
      );
}

// ---------------------------------------------------------------------------
// 1. Collection report — money actually received in the range.
// ---------------------------------------------------------------------------

/// One collected payment of the bounded drill-down preview.
@immutable
class IspCollectionRow {
  const IspCollectionRow({
    required this.id,
    required this.amount,
    this.customerId,
    this.customer,
    this.billId,
    this.method = '',
    this.status = '',
    this.collector = '',
    this.createdAt,
  });

  final String id;
  final String? customerId;
  final String? customer;
  final String? billId;
  final num amount;
  final String method;
  final String status;
  final String collector;
  final DateTime? createdAt;

  static IspCollectionRow fromJson(Map<String, dynamic> row) =>
      IspCollectionRow(
        id: _textOf(row, 'id'),
        customerId: row['customer_id']?.toString(),
        customer: row['customer']?.toString(),
        billId: row['bill_id']?.toString(),
        amount: _numOf(row, 'amount'),
        method: _textOf(row, 'method'),
        status: _textOf(row, 'status'),
        collector: _textOf(row, 'collector'),
        createdAt: _dateOf(row, 'created_at'),
      );
}

/// Envelope of `tenant_collection_report`: collected totals (only payments
/// outside the failed set — the dashboard's exact rule) plus the method
/// breakdown, daily series and a bounded row preview.
@immutable
class IspCollectionReport {
  const IspCollectionReport({
    required this.total,
    required this.count,
    required this.average,
    required this.methods,
    required this.daily,
    required this.rows,
    required this.rowsTotal,
  });

  factory IspCollectionReport.fromEnvelope(
    Map<String, dynamic> json,
  ) => IspCollectionReport(
    total: _numOf(json, 'total'),
    count: _intOf(json, 'count'),
    average: _numOf(json, 'average'),
    methods: IspReportSlice.list(json['methods'], IspReportSlice.fromAmount),
    daily: IspReportSlice.list(json['daily'], IspReportSlice.fromAmount),
    rows: [
      for (final row in _mapsOf(json['rows'])) IspCollectionRow.fromJson(row),
    ],
    rowsTotal: _intOf(json, 'rows_total'),
  );

  final num total;
  final int count;
  final num average;
  final List<IspReportSlice> methods;
  final List<IspReportSlice> daily;
  final List<IspCollectionRow> rows;
  final int rowsTotal;

  /// A trend chart is only honest with at least two real buckets.
  bool get hasTrendHistory => daily.length >= 2;

  /// Methods that move money electronically. Cash (and any legacy label
  /// the backend may still carry) is NOT in this set, so the split below
  /// can never misfile an unknown method as "online".
  static const Set<String> _onlineMethods = {
    'bkash',
    'nagad',
    'rocket',
    'bank',
    'card',
  };

  /// Cash vs online split, derived ONLY from the backend's [methods]
  /// breakdown — never a second fetch and never a guess per row:
  ///
  /// * `cash`  — the `cash` method slice;
  /// * `online` — the sum of the known digital methods;
  /// * `other` — any method label outside both sets (only present when
  ///   its amount is non-zero), so legacy/unknown labels stay visible
  ///   instead of silently disappearing from the split.
  List<IspReportSlice> get channels {
    num cash = 0, online = 0, other = 0;
    var cashCount = 0, onlineCount = 0, otherCount = 0;
    for (final slice in methods) {
      final label = slice.label.trim().toLowerCase();
      if (label == 'cash') {
        cash += slice.value;
        cashCount += slice.count;
      } else if (_onlineMethods.contains(label)) {
        online += slice.value;
        onlineCount += slice.count;
      } else {
        other += slice.value;
        otherCount += slice.count;
      }
    }
    return [
      if (cash != 0 || online != 0 || other != 0) ...[
        IspReportSlice(label: 'cash', value: cash, count: cashCount),
        IspReportSlice(label: 'online', value: online, count: onlineCount),
        if (other != 0)
          IspReportSlice(label: 'other', value: other, count: otherCount),
      ],
    ];
  }
}

// ---------------------------------------------------------------------------
// 2. Due / overdue report — point-in-time outstanding balances.
// ---------------------------------------------------------------------------

/// One outstanding invoice of the bounded preview (settled and
/// non-collectible invoices never appear).
@immutable
class IspDueRow {
  const IspDueRow({
    required this.id,
    required this.amount,
    required this.paid,
    required this.remaining,
    required this.daysOverdue,
    this.customerId,
    this.customer,
    this.dueDate,
    this.packageName = '',
  });

  final String id;
  final String? customerId;
  final String? customer;
  final num amount;
  final num paid;
  final num remaining;
  final DateTime? dueDate;
  final int daysOverdue;
  final String packageName;

  static IspDueRow fromJson(Map<String, dynamic> row) => IspDueRow(
    id: _textOf(row, 'id'),
    customerId: row['customer_id']?.toString(),
    customer: row['customer']?.toString(),
    amount: _numOf(row, 'amount'),
    paid: _numOf(row, 'paid'),
    remaining: _numOf(row, 'remaining'),
    dueDate: _dateOf(row, 'due_date'),
    daysOverdue: _intOf(row, 'days_overdue'),
    packageName: _textOf(row, 'package'),
  );
}

/// Envelope of `tenant_due_report`. All totals follow the canonical
/// invoice semantics: never-due states excluded, remaining =
/// `max(0, amount - paid)`, overdue strictly before the client's as_of.
@immutable
class IspDueReport {
  const IspDueReport({
    required this.asOf,
    required this.filter,
    required this.invoiceCount,
    required this.totalOutstanding,
    required this.totalOverdue,
    required this.customersWithDue,
    required this.dueToday,
    required this.overdue7,
    required this.overdue30,
    required this.rows,
    required this.rowsTotal,
  });

  factory IspDueReport.fromEnvelope(Map<String, dynamic> json) => IspDueReport(
    asOf: DateTime.tryParse(_textOf(json, 'as_of')),
    filter: _textOf(json, 'filter'),
    invoiceCount: _intOf(json, 'invoice_count'),
    totalOutstanding: _numOf(json, 'total_outstanding'),
    totalOverdue: _numOf(json, 'total_overdue'),
    customersWithDue: _intOf(json, 'customers_with_due'),
    dueToday: _numOf(json, 'due_today'),
    overdue7: _numOf(json, 'overdue_7'),
    overdue30: _numOf(json, 'overdue_30'),
    rows: [for (final row in _mapsOf(json['rows'])) IspDueRow.fromJson(row)],
    rowsTotal: _intOf(json, 'rows_total'),
  );

  final DateTime? asOf;
  final String filter;
  final int invoiceCount;
  final num totalOutstanding;
  final num totalOverdue;
  final int customersWithDue;
  final num dueToday;
  final num overdue7;
  final num overdue30;
  final List<IspDueRow> rows;
  final int rowsTotal;
}

// ---------------------------------------------------------------------------
// 3. Customer report — status totals, new customers in range, package mix.
// ---------------------------------------------------------------------------

@immutable
class IspCustomerReport {
  const IspCustomerReport({
    required this.total,
    required this.newInPeriod,
    required this.statuses,
    required this.packages,
    required this.growth,
  });

  factory IspCustomerReport.fromEnvelope(
    Map<String, dynamic> json,
  ) => IspCustomerReport(
    total: _intOf(json, 'total'),
    newInPeriod: _intOf(json, 'new_in_period'),
    statuses: IspReportSlice.list(json['statuses'], IspReportSlice.fromCount),
    packages: IspReportSlice.list(json['packages'], IspReportSlice.fromCount),
    growth: IspReportSlice.list(json['growth'], IspReportSlice.fromCount),
  );

  final int total;
  final int newInPeriod;
  final List<IspReportSlice> statuses;
  final List<IspReportSlice> packages;
  final List<IspReportSlice> growth;

  bool get hasGrowthHistory => growth.length >= 2;
}

// ---------------------------------------------------------------------------
// 4. Billing / invoice report — invoice money states over the range.
// ---------------------------------------------------------------------------

@immutable
class IspBillingReport {
  const IspBillingReport({
    required this.invoiceCount,
    required this.totalBilled,
    required this.paidCount,
    required this.partialCount,
    required this.unpaidCount,
    required this.overdueCount,
    required this.overdueAmount,
    required this.collected,
    required this.remainingDue,
    required this.monthly,
  });

  factory IspBillingReport.fromEnvelope(Map<String, dynamic> json) =>
      IspBillingReport(
        invoiceCount: _intOf(json, 'invoice_count'),
        totalBilled: _numOf(json, 'total_billed'),
        paidCount: _intOf(json, 'paid_count'),
        partialCount: _intOf(json, 'partial_count'),
        unpaidCount: _intOf(json, 'unpaid_count'),
        overdueCount: _intOf(json, 'overdue_count'),
        overdueAmount: _numOf(json, 'overdue_amount'),
        collected: _numOf(json, 'collected'),
        remainingDue: _numOf(json, 'remaining_due'),
        monthly: [
          for (final row in _mapsOf(json['monthly']))
            IspMonthlyBucket.fromJson(row),
        ],
      );

  final int invoiceCount;
  final num totalBilled;
  final int paidCount;
  final int partialCount;
  final int unpaidCount;
  final int overdueCount;
  final num overdueAmount;
  final num collected;
  final num remainingDue;
  final List<IspMonthlyBucket> monthly;
}

// ---------------------------------------------------------------------------
// 5. Payment report — every payment state in the range + collection split.
// ---------------------------------------------------------------------------

/// One payment row of the bounded drill-down preview (every status, not
/// only collected — the preview keeps the status and reference columns
/// the detail screen needs).
@immutable
class IspPaymentReportRow {
  const IspPaymentReportRow({
    required this.id,
    required this.amount,
    this.customerId,
    this.customer,
    this.billId,
    this.method = '',
    this.status = '',
    this.transactionId = '',
    this.collector = '',
    this.createdAt,
  });

  final String id;
  final String? customerId;
  final String? customer;
  final String? billId;
  final num amount;
  final String method;
  final String status;
  final String transactionId;
  final String collector;
  final DateTime? createdAt;

  static IspPaymentReportRow fromJson(Map<String, dynamic> row) =>
      IspPaymentReportRow(
        id: _textOf(row, 'id'),
        customerId: row['customer_id']?.toString(),
        customer: row['customer']?.toString(),
        billId: row['bill_id']?.toString(),
        amount: _numOf(row, 'amount'),
        method: _textOf(row, 'method'),
        status: _textOf(row, 'status'),
        transactionId: _textOf(row, 'transaction_id'),
        collector: _textOf(row, 'collector'),
        createdAt: _dateOf(row, 'created_at'),
      );
}

@immutable
class IspPaymentReport {
  const IspPaymentReport({
    required this.collectedTotal,
    required this.collectedCount,
    required this.failedTotal,
    required this.failedCount,
    required this.methods,
    required this.statuses,
    required this.collectors,
    required this.rows,
    required this.rowsTotal,
  });

  factory IspPaymentReport.fromEnvelope(
    Map<String, dynamic> json,
  ) => IspPaymentReport(
    collectedTotal: _numOf(json, 'collected_total'),
    collectedCount: _intOf(json, 'collected_count'),
    failedTotal: _numOf(json, 'failed_total'),
    failedCount: _intOf(json, 'failed_count'),
    methods: IspReportSlice.list(json['methods'], IspReportSlice.fromAmount),
    statuses: IspReportSlice.list(json['statuses'], IspReportSlice.fromAmount),
    collectors: IspReportSlice.list(
      json['collectors'],
      IspReportSlice.fromAmount,
    ),
    rows: [
      for (final row in _mapsOf(json['rows']))
        IspPaymentReportRow.fromJson(row),
    ],
    rowsTotal: _intOf(json, 'rows_total'),
  );

  final num collectedTotal;
  final int collectedCount;
  final num failedTotal;
  final int failedCount;
  final List<IspReportSlice> methods;
  final List<IspReportSlice> statuses;
  final List<IspReportSlice> collectors;
  final List<IspPaymentReportRow> rows;
  final int rowsTotal;
}

// ---------------------------------------------------------------------------
// 6. Package report — distribution + safely derived monthly recurring.
// ---------------------------------------------------------------------------

/// One package row: active-customer count, share of active customers and
/// the snapshot MRR (monthly price x its ACTIVE customers only).
@immutable
class IspPackageSlice {
  const IspPackageSlice({
    required this.id,
    required this.name,
    required this.status,
    required this.monthlyPrice,
    required this.activeCustomers,
    required this.totalCustomers,
    required this.share,
    required this.monthlyRecurring,
  });

  final String id;
  final String name;
  final String status;
  final num monthlyPrice;
  final int activeCustomers;
  final int totalCustomers;
  final num share;
  final num monthlyRecurring;

  static IspPackageSlice fromJson(Map<String, dynamic> row) => IspPackageSlice(
    id: _textOf(row, 'id'),
    name: _textOf(row, 'name'),
    status: _textOf(row, 'status'),
    monthlyPrice: _numOf(row, 'monthly_price'),
    activeCustomers: _intOf(row, 'active_customers'),
    totalCustomers: _intOf(row, 'total_customers'),
    share: _numOf(row, 'share'),
    monthlyRecurring: _numOf(row, 'monthly_recurring'),
  );
}

@immutable
class IspPackageReport {
  const IspPackageReport({
    required this.activeTotal,
    required this.monthlyRecurringTotal,
    required this.unassigned,
    required this.packages,
  });

  factory IspPackageReport.fromEnvelope(Map<String, dynamic> json) =>
      IspPackageReport(
        activeTotal: _intOf(json, 'active_total'),
        monthlyRecurringTotal: _numOf(json, 'monthly_recurring_total'),
        unassigned: _intOf(json, 'unassigned'),
        packages: [
          for (final row in _mapsOf(json['packages']))
            IspPackageSlice.fromJson(row),
        ],
      );

  final int activeTotal;
  final num monthlyRecurringTotal;
  final int unassigned;
  final List<IspPackageSlice> packages;
}

// ---------------------------------------------------------------------------
// 7. Staff activity report (optional) — the audit trail in the range.
// ---------------------------------------------------------------------------

@immutable
class IspActivityRow {
  const IspActivityRow({
    required this.id,
    required this.actor,
    required this.action,
    required this.target,
    this.targetId,
    this.createdAt,
  });

  final String id;
  final String actor;
  final String action;
  final String target;
  final String? targetId;
  final DateTime? createdAt;

  static IspActivityRow fromJson(Map<String, dynamic> row) => IspActivityRow(
    id: _textOf(row, 'id'),
    actor: _textOf(row, 'actor'),
    action: _textOf(row, 'action'),
    target: _textOf(row, 'target'),
    targetId: row['target_id']?.toString(),
    createdAt: _dateOf(row, 'created_at'),
  );
}

@immutable
class IspActivityReport {
  const IspActivityReport({
    required this.rowsTotal,
    required this.rows,
    required this.actors,
    required this.actions,
  });

  factory IspActivityReport.fromEnvelope(Map<String, dynamic> json) =>
      IspActivityReport(
        rowsTotal: _intOf(json, 'rows_total'),
        rows: [
          for (final row in _mapsOf(json['rows'])) IspActivityRow.fromJson(row),
        ],
        actors: IspReportSlice.list(json['actors'], IspReportSlice.fromCount),
        actions: IspReportSlice.list(json['actions'], IspReportSlice.fromCount),
      );

  final int rowsTotal;
  final List<IspActivityRow> rows;
  final List<IspReportSlice> actors;
  final List<IspReportSlice> actions;
}

// ---------------------------------------------------------------------------
// 8. Platform (Super Admin) reports — PLATFORM-WIDE aggregates only.
//
// Backed by `platform_read('overview')` (guarded by
// `require_platform_permission('reports')` server-side) and the optional
// `platform_automation_health()` aggregate. These are tenant-free by
// construction: no tenant id ever travels in the signature and no tenant
// rows are parsed beyond the health roll-up the RPC already publishes.
// ---------------------------------------------------------------------------

/// One headline metric of `platform_read('overview')`. The RPC returns a
/// flat `{label: number}` map, so the parser tolerates anything: a
/// non-numeric value is skipped, never coerced into a fake number.
@immutable
class PlatformMetric {
  const PlatformMetric({required this.label, required this.value});

  final String label;
  final num value;

  static PlatformMetric? tryParse(String label, Object? value) {
    final parsed = value is num ? value : num.tryParse(value?.toString() ?? '');
    if (parsed == null) return null;
    return PlatformMetric(label: label, value: parsed);
  }
}

/// One tenant row of `platform_automation_health()`: aggregate operational
/// status only — no router credentials, no subscriber identities (the RPC
/// itself never returns them).
@immutable
class PlatformAutomationRow {
  const PlatformAutomationRow({
    required this.tenantId,
    required this.name,
    required this.networkFeature,
    required this.billingFeature,
    required this.dryRun,
    required this.maintenanceMode,
    required this.failedJobs,
    required this.pendingJobs,
    this.schedulerCheckedAt,
  });

  final String tenantId;
  final String name;
  final bool networkFeature;
  final bool billingFeature;
  final bool dryRun;
  final bool maintenanceMode;
  final int failedJobs;
  final int pendingJobs;
  final DateTime? schedulerCheckedAt;

  /// Rows that need attention: dead jobs, stuck jobs, or a paused
  /// scheduler. Healthy tenants stay out of the exception list.
  bool get needsAttention =>
      failedJobs > 0 || pendingJobs > 0 || dryRun || maintenanceMode;

  static PlatformAutomationRow fromJson(Map<String, dynamic> row) =>
      PlatformAutomationRow(
        tenantId: _textOf(row, 'tenant_id'),
        name: _textOf(row, 'name'),
        networkFeature: row['network_feature'] == true,
        billingFeature: row['billing_feature'] == true,
        dryRun: row['dry_run'] == true,
        maintenanceMode: row['maintenance_mode'] == true,
        failedJobs: _intOf(row, 'failed_jobs'),
        pendingJobs: _intOf(row, 'pending_jobs'),
        schedulerCheckedAt: _dateOf(row, 'scheduler_checked_at'),
      );
}

/// Envelope of the platform Reports screen: the overview metric cards plus
/// the automation health roll-up. [automation] is null when the optional
/// health RPC was not available — the screen then omits the section
/// entirely instead of rendering fabricated zeros.
@immutable
class PlatformReportOverview {
  const PlatformReportOverview({required this.metrics, this.automation});

  factory PlatformReportOverview.fromEnvelopes({
    Object? overview,
    Object? automation,
  }) => PlatformReportOverview(
    metrics: [
      if (overview is Map)
        for (final entry in overview.entries)
          ?PlatformMetric.tryParse(entry.key.toString(), entry.value),
    ],
    automation: automation is List
        ? [
            for (final row in _mapsOf(automation))
              PlatformAutomationRow.fromJson(row),
          ]
        : null,
  );

  /// Flat `{label: value}` platform metrics in backend order.
  final List<PlatformMetric> metrics;

  /// Per-tenant automation health, or null when unavailable.
  final List<PlatformAutomationRow>? automation;

  bool get hasMetrics => metrics.isNotEmpty;

  /// Only tenants that need attention — the exception list, not a
  /// fabricated "all clear" when the RPC returned rows.
  List<PlatformAutomationRow> get automationExceptions => [
    for (final row in automation ?? const <PlatformAutomationRow>[])
      if (row.needsAttention) row,
  ];
}

// ---------------------------------------------------------------------------
// The one place that decides whether each report may be SHOWN. It mirrors —
// never replaces — the service's `_adminGuard(permission: 'reports.view')`
// and the backend gate `app_private.require_reports()`: hiding a card is
// UI convenience, not the security boundary.
//
// There is NO `reports` feature key in UserContext.trackedFeatures — the
// reports surface borrows the plan feature of the data it summarizes (the
// payments report disappears with the payments feature, etc.), so a plan
// can never show a report for a module it has not paid for.
// ---------------------------------------------------------------------------

abstract final class IspReportAccess {
  /// The one reports permission, straight from the staff permission
  /// catalog.
  static const String viewPermission = IspStaffPermissions.reportsView;

  /// The expense-side permission the P&L report additionally requires:
  /// expense figures are bookkeeping data, so a staff member who may see
  /// collections but not expenses never sees the expense half either.
  static const String expensePermission = IspStaffPermissions.expensesView;

  /// The source plan feature behind each report; null = no feature gate
  /// (the staff activity report summarizes the audit trail, which has no
  /// plan feature of its own).
  static String? featureOf(IspReportKind kind) => switch (kind) {
    IspReportKind.collection || IspReportKind.payment => 'payments',
    IspReportKind.due || IspReportKind.billing => 'billing',
    IspReportKind.customer => 'customers',
    IspReportKind.package => 'packages',
    // The audit trail and the expense books have no plan feature of their
    // own; both are gated by permission instead (see [canOpen]).
    IspReportKind.activity || IspReportKind.pnl => null,
  };

  /// Role + tenant + the exact `reports.view` grant (admins are admitted
  /// by role — the same rule RouteGuard and `_adminGuard` apply).
  static bool canView(UserContext? context) {
    if (context == null || !context.isResolved) return false;
    if (context.role != AppRole.ispAdmin &&
        context.role != AppRole.ispEmployee) {
      return false;
    }
    if (!context.hasTenant) return false;
    if (context.role.requiresExplicitPermission &&
        !context.can(viewPermission)) {
      return false;
    }
    return true;
  }

  /// [canView] plus the report's source feature: off-feature reports are
  /// absent entirely — never disabled, never fabricated.
  ///
  /// The P&L report is the one exception to the feature rule: it has no
  /// source feature, so it additionally demands the exact `expenses.view`
  /// grant (admins are admitted by role — the same rule the expenses
  /// module and `app_private.require_expenses()` apply).
  static bool canOpen(UserContext? context, IspReportKind kind) {
    if (!canView(context)) return false;
    final feature = featureOf(kind);
    if (feature != null && !(context?.hasFeature(feature) ?? false)) {
      return false;
    }
    if (kind == IspReportKind.pnl &&
        context!.role.requiresExplicitPermission &&
        !context.can(expensePermission)) {
      return false;
    }
    return true;
  }

  /// Staff-wise breakdowns (who collected the money) expose teammate
  /// identities, so they follow the same rule the staff module itself uses:
  /// admins are admitted by role, employees additionally need the very
  /// `staff.view` grant. Customers and unresolved contexts are always out.
  static bool canViewStaffBreakdown(UserContext? context) {
    if (!canView(context)) return false;
    final ctx = context!;
    if (ctx.role == AppRole.ispAdmin) return true;
    return ctx.can(IspStaffPermissions.staffView);
  }

  /// Every report the current context may open, in home-screen order.
  static List<IspReportKind> visibleKinds(UserContext? context) => [
    for (final kind in IspReportKind.values)
      if (canOpen(context, kind)) kind,
  ];
}

/// Platform Reports access (Super Admin workspace): role gate only —
/// platform staff additionally need `reports.view` (the app-side mirror of
/// `require_platform_permission('reports')`, which stays the real boundary).
/// Feature flags never apply: platform reports summarize the whole SaaS,
/// not one tenant's plan.
abstract final class PlatformReportAccess {
  static bool canOpen(UserContext? context) {
    if (context == null || !context.isResolved) return false;
    if (context.role != AppRole.superAdmin &&
        context.role != AppRole.superAdminEmployee) {
      return false;
    }
    if (context.role.requiresExplicitPermission &&
        !context.can(IspStaffPermissions.reportsView)) {
      return false;
    }
    return true;
  }
}
