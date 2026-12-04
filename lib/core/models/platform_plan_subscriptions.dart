import 'package:flutter/foundation.dart';

const int platformCatalogPageSize = 25;

@immutable
class PlatformPlansQuery {
  const PlatformPlansQuery({this.page = 1});

  final int page;

  Map<String, String> toFilters() => {'page': page.clamp(1, 100000).toString()};
}

@immutable
class PlatformPlanPage {
  const PlatformPlanPage({
    required this.rows,
    required this.total,
    required this.page,
  });

  final List<PlatformPlanSummary> rows;
  final int total;
  final int page;
  int get pageCount =>
      total == 0 ? 0 : (total / platformCatalogPageSize).ceil();
  bool get hasPrevious => page > 1;
  bool get hasNext => pageCount > page;

  factory PlatformPlanPage.fromJson(
    Map<String, dynamic> json, {
    required int page,
  }) {
    final rawRows = json['rows'];
    final rawTotal = json['total'];
    if (rawRows is! List || rawTotal is! num) {
      throw const FormatException('Invalid platform plan page.');
    }
    final rows = <PlatformPlanSummary>[];
    for (final raw in rawRows) {
      if (raw is! Map) throw const FormatException('Invalid platform plan.');
      rows.add(PlatformPlanSummary.fromJson(Map<String, dynamic>.from(raw)));
    }
    return PlatformPlanPage(
      rows: List.unmodifiable(rows),
      total: rawTotal.toInt(),
      page: page.clamp(1, 100000),
    );
  }
}

/// Fields projected by the existing `platform_read('plans')` SQL. Feature
/// entitlements are intentionally excluded: their separate read RPC is
/// owner-gated and is not authorized by the staff `plans` grant.
@immutable
class PlatformPlanSummary {
  const PlatformPlanSummary({
    required this.id,
    required this.name,
    required this.slug,
    required this.status,
    this.description,
    this.monthlyPrice,
    this.yearlyPrice,
    this.maxCustomers,
    this.maxStaff,
    this.maxBranches,
    this.maxStorageMb,
    this.maxMonthlyNotifications,
    this.maxApiRequests,
  });

  final String id;
  final String name;
  final String slug;
  final String status;
  final String? description;
  final num? monthlyPrice;
  final num? yearlyPrice;
  final int? maxCustomers;
  final int? maxStaff;
  final int? maxBranches;
  final int? maxStorageMb;
  final int? maxMonthlyNotifications;
  final int? maxApiRequests;

  factory PlatformPlanSummary.fromJson(Map<String, dynamic> row) =>
      PlatformPlanSummary(
        id: _requiredText(row, 'id'),
        name: _requiredText(row, 'name'),
        slug: _requiredText(row, 'slug'),
        status: _requiredText(row, 'status'),
        description: _optionalText(row, 'description'),
        monthlyPrice: _number(row, 'monthly_price'),
        yearlyPrice: _number(row, 'yearly_price'),
        maxCustomers: _integer(row, 'max_customers'),
        maxStaff: _integer(row, 'max_staff'),
        maxBranches: _integer(row, 'max_branches'),
        maxStorageMb: _integer(row, 'max_storage_mb'),
        maxMonthlyNotifications: _integer(row, 'max_monthly_notifications'),
        maxApiRequests: _integer(row, 'max_api_requests'),
      );
}

@immutable
class PlatformSubscriptionsQuery {
  const PlatformSubscriptionsQuery({this.page = 1, this.upcomingOnly = false});

  final int page;
  final bool upcomingOnly;

  Map<String, String> toFilters() => {
    'page': page.clamp(1, 100000).toString(),
    if (upcomingOnly) 'upcoming': 'true',
  };
}

@immutable
class PlatformSubscriptionPage {
  const PlatformSubscriptionPage({
    required this.rows,
    required this.total,
    required this.page,
  });

  final List<PlatformSubscriptionSummary> rows;
  final int total;
  final int page;
  int get pageCount =>
      total == 0 ? 0 : (total / platformCatalogPageSize).ceil();
  bool get hasPrevious => page > 1;
  bool get hasNext => pageCount > page;

  factory PlatformSubscriptionPage.fromJson(
    Map<String, dynamic> json, {
    required int page,
  }) {
    final rawRows = json['rows'];
    final rawTotal = json['total'];
    if (rawRows is! List || rawTotal is! num) {
      throw const FormatException('Invalid platform subscription page.');
    }
    final rows = <PlatformSubscriptionSummary>[];
    for (final raw in rawRows) {
      if (raw is! Map) {
        throw const FormatException('Invalid platform subscription.');
      }
      rows.add(
        PlatformSubscriptionSummary.fromJson(Map<String, dynamic>.from(raw)),
      );
    }
    return PlatformSubscriptionPage(
      rows: List.unmodifiable(rows),
      total: rawTotal.toInt(),
      page: page.clamp(1, 100000),
    );
  }
}

/// Allowlist for the `s.*` fields plus tenant and plan names returned by the
/// existing `platform_read('subscriptions')` section.
@immutable
class PlatformSubscriptionSummary {
  const PlatformSubscriptionSummary({
    required this.id,
    required this.tenantId,
    required this.tenantName,
    required this.planId,
    required this.planName,
    required this.billingCycle,
    required this.status,
    this.amount,
    this.paymentStatus,
    this.startsAt,
    this.endsAt,
    this.trialEndsAt,
    this.createdAt,
  });

  final String id;
  final String tenantId;
  final String tenantName;
  final String planId;
  final String planName;
  final String billingCycle;
  final String status;
  final num? amount;
  final String? paymentStatus;
  final DateTime? startsAt;
  final DateTime? endsAt;
  final DateTime? trialEndsAt;
  final DateTime? createdAt;

  factory PlatformSubscriptionSummary.fromJson(Map<String, dynamic> row) =>
      PlatformSubscriptionSummary(
        id: _requiredText(row, 'id'),
        tenantId: _requiredText(row, 'tenant_id'),
        tenantName: _requiredText(row, 'tenant'),
        planId: _requiredText(row, 'plan_id'),
        planName: _requiredText(row, 'plan'),
        billingCycle: _requiredText(row, 'billing_cycle'),
        status: _requiredText(row, 'status'),
        amount: _number(row, 'amount'),
        paymentStatus: _optionalText(row, 'payment_status'),
        startsAt: _date(row, 'starts_at'),
        endsAt: _date(row, 'ends_at'),
        trialEndsAt: _date(row, 'trial_ends_at'),
        createdAt: _date(row, 'created_at'),
      );
}

String _requiredText(Map<String, dynamic> row, String key) {
  final value = row[key]?.toString().trim() ?? '';
  if (value.isEmpty) throw FormatException('Missing $key.');
  return value;
}

String? _optionalText(Map<String, dynamic> row, String key) {
  final value = row[key]?.toString().trim() ?? '';
  return value.isEmpty ? null : value;
}

num? _number(Map<String, dynamic> row, String key) {
  final value = row[key];
  if (value is num) return value;
  if (value == null) return null;
  return num.tryParse(value.toString());
}

int? _integer(Map<String, dynamic> row, String key) {
  final value = row[key];
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value == null) return null;
  return int.tryParse(value.toString());
}

DateTime? _date(Map<String, dynamic> row, String key) =>
    DateTime.tryParse(row[key]?.toString() ?? '');
