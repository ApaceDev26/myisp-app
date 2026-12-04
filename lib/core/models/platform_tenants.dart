import 'package:flutter/foundation.dart';

const int platformTenantPageSize = 25;
const List<String> platformTenantStatuses = [
  'trial',
  'active',
  'suspended',
  'expired',
  'cancelled',
];

@immutable
class PlatformTenantQuery {
  const PlatformTenantQuery({this.search = '', this.status, this.page = 1});

  final String search;
  final String? status;
  final int page;

  Map<String, String> toFilters() => {
    'q': search.trim().substring(0, search.trim().length.clamp(0, 120)),
    'status': status ?? '',
    'sort': 'newest',
    'page': page.clamp(1, 100000).toString(),
  };

  @override
  bool operator ==(Object other) =>
      other is PlatformTenantQuery &&
      other.search.trim() == search.trim() &&
      other.status == status &&
      other.page == page;

  @override
  int get hashCode => Object.hash(search.trim(), status, page);
}

@immutable
class PlatformTenantSummary {
  const PlatformTenantSummary({
    required this.id,
    required this.name,
    required this.slug,
    required this.status,
    this.email,
    this.phone,
    this.planName,
    this.subscriptionStatus,
    this.createdAt,
    this.trialEndsAt,
    this.subscriptionEndsAt,
  });

  final String id;
  final String name;
  final String slug;
  final String status;
  final String? email;
  final String? phone;
  final String? planName;
  final String? subscriptionStatus;
  final DateTime? createdAt;
  final DateTime? trialEndsAt;
  final DateTime? subscriptionEndsAt;

  factory PlatformTenantSummary.fromJson(Map<String, dynamic> row) =>
      PlatformTenantSummary(
        id: _requiredText(row, 'id'),
        name: _requiredText(row, 'name'),
        slug: _requiredText(row, 'slug'),
        status: _requiredText(row, 'status'),
        email: _optionalText(row, 'email'),
        phone: _optionalText(row, 'phone'),
        planName: _optionalText(row, 'plan'),
        subscriptionStatus: _optionalText(row, 'subscription_status'),
        createdAt: _date(row, 'created_at'),
        trialEndsAt: _date(row, 'trial_ends_at'),
        subscriptionEndsAt: _date(row, 'subscription_ends_at'),
      );
}

@immutable
class PlatformTenantPage {
  const PlatformTenantPage({
    required this.rows,
    required this.total,
    required this.page,
  });

  final List<PlatformTenantSummary> rows;
  final int total;
  final int page;
  int get pageCount => total == 0 ? 0 : (total / platformTenantPageSize).ceil();
  bool get hasPrevious => page > 1;
  bool get hasNext => pageCount > page;

  factory PlatformTenantPage.fromJson(
    Map<String, dynamic> json, {
    required int page,
  }) {
    final rawRows = json['rows'];
    final rawTotal = json['total'];
    if (rawRows is! List || rawTotal is! num) {
      throw const FormatException('Invalid platform tenant page.');
    }
    final rows = <PlatformTenantSummary>[];
    for (final raw in rawRows) {
      if (raw is! Map) {
        throw const FormatException('Invalid platform tenant row.');
      }
      rows.add(PlatformTenantSummary.fromJson(Map<String, dynamic>.from(raw)));
    }
    return PlatformTenantPage(
      rows: List.unmodifiable(rows),
      total: rawTotal.toInt(),
      page: page.clamp(1, 100000),
    );
  }
}

@immutable
class PlatformTenantDetail {
  const PlatformTenantDetail({
    required this.id,
    required this.name,
    required this.slug,
    required this.status,
    this.businessName,
    this.email,
    this.phone,
    this.address,
    this.city,
    this.country,
    this.logoUrl,
    this.createdAt,
    this.updatedAt,
    this.trialEndsAt,
    this.subscriptionStartsAt,
    this.subscriptionEndsAt,
    this.planName,
    this.planDescription,
    this.planStatus,
    this.monthlyPrice,
    this.yearlyPrice,
  });

  final String id;
  final String name;
  final String slug;
  final String status;
  final String? businessName;
  final String? email;
  final String? phone;
  final String? address;
  final String? city;
  final String? country;
  final String? logoUrl;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final DateTime? trialEndsAt;
  final DateTime? subscriptionStartsAt;
  final DateTime? subscriptionEndsAt;
  final String? planName;
  final String? planDescription;
  final String? planStatus;
  final num? monthlyPrice;
  final num? yearlyPrice;

  factory PlatformTenantDetail.fromJson(Map<String, dynamic> row) {
    final rawPlan = row['plan'];
    final plan = rawPlan is Map ? Map<String, dynamic>.from(rawPlan) : null;
    return PlatformTenantDetail(
      id: _requiredText(row, 'id'),
      name: _requiredText(row, 'name'),
      slug: _requiredText(row, 'slug'),
      status: _requiredText(row, 'status'),
      businessName: _optionalText(row, 'business_name'),
      email: _optionalText(row, 'email'),
      phone: _optionalText(row, 'phone'),
      address: _optionalText(row, 'address'),
      city: _optionalText(row, 'city'),
      country: _optionalText(row, 'country'),
      logoUrl: _optionalText(row, 'logo_url'),
      createdAt: _date(row, 'created_at'),
      updatedAt: _date(row, 'updated_at'),
      trialEndsAt: _date(row, 'trial_ends_at'),
      subscriptionStartsAt: _date(row, 'subscription_starts_at'),
      subscriptionEndsAt: _date(row, 'subscription_ends_at'),
      planName: _optionalText(plan ?? const {}, 'name'),
      planDescription: _optionalText(plan ?? const {}, 'description'),
      planStatus: _optionalText(plan ?? const {}, 'status'),
      monthlyPrice: _optionalNumber(plan ?? const {}, 'monthly_price'),
      yearlyPrice: _optionalNumber(plan ?? const {}, 'yearly_price'),
    );
  }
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

DateTime? _date(Map<String, dynamic> row, String key) =>
    DateTime.tryParse(row[key]?.toString() ?? '');

num? _optionalNumber(Map<String, dynamic> row, String key) {
  final value = row[key];
  if (value is num) return value;
  if (value == null) return null;
  return num.tryParse(value.toString());
}
