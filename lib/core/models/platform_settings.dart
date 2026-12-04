import 'package:flutter/foundation.dart';

/// Safe, read-only allowlist from the existing `platform_read('settings')`
/// response. Infrastructure and provider configuration fields are omitted.
@immutable
class PlatformSettingsSnapshot {
  const PlatformSettingsSnapshot({
    this.name,
    this.logoUrl,
    this.supportEmail,
    this.supportPhone,
    this.currency,
    this.trialDays,
    this.registrationEnabled,
    this.maintenanceMode,
    this.privacyUrl,
    this.termsUrl,
    this.subscriptionGraceDays,
  });

  final String? name;
  final String? logoUrl;
  final String? supportEmail;
  final String? supportPhone;
  final String? currency;
  final int? trialDays;
  final bool? registrationEnabled;
  final bool? maintenanceMode;
  final String? privacyUrl;
  final String? termsUrl;
  final int? subscriptionGraceDays;

  factory PlatformSettingsSnapshot.fromJson(Map<String, dynamic> json) {
    return PlatformSettingsSnapshot(
      name: _text(json, 'name'),
      logoUrl: _text(json, 'logo_url'),
      supportEmail: _text(json, 'support_email'),
      supportPhone: _text(json, 'support_phone'),
      currency: _text(json, 'currency'),
      trialDays: _integer(json, 'trial_days'),
      registrationEnabled: _boolean(json, 'registration_enabled'),
      maintenanceMode: _boolean(json, 'maintenance_mode'),
      privacyUrl: _text(json, 'privacy_url'),
      termsUrl: _text(json, 'terms_url'),
      subscriptionGraceDays: _integer(json, 'subscription_grace_days'),
    );
  }

  static String? _text(Map<String, dynamic> json, String key) {
    final value = json[key];
    if (value == null) return null;
    if (value is! String) {
      throw FormatException('Invalid platform setting: $key.');
    }
    final text = value.trim();
    return text.isEmpty ? null : text;
  }

  static int? _integer(Map<String, dynamic> json, String key) {
    final value = json[key];
    if (value == null) return null;
    if (value is! num || value % 1 != 0) {
      throw FormatException('Invalid platform setting: $key.');
    }
    return value.toInt();
  }

  static bool? _boolean(Map<String, dynamic> json, String key) {
    final value = json[key];
    if (value == null) return null;
    if (value is! bool) {
      throw FormatException('Invalid platform setting: $key.');
    }
    return value;
  }
}
