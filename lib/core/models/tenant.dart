import 'package:flutter/material.dart';

class PortalFailure implements Exception {
  const PortalFailure(this.message);
  final String message;
  @override
  String toString() => message;
}

class TenantConfig {
  TenantConfig(this.data);
  final Map<String, dynamic> data;
  String get reference => data['reference'] as String;
  bool get available => data['status'] == 'available';
  Map<String, dynamic> get branding =>
      Map<String, dynamic>.from(data['branding'] as Map? ?? data);
  static String identifier(String input) {
    final value = input.trim();
    final uri = Uri.tryParse(value);
    final code =
        uri?.scheme == 'myisp' &&
            uri?.host == 'tenant' &&
            uri!.pathSegments.length == 1
        ? uri.pathSegments.single
        : value;
    if (!RegExp(r'^[a-zA-Z0-9-]{1,100}$').hasMatch(code)) {
      throw const PortalFailure('Enter a valid ISP code or tenant link.');
    }
    return code;
  }
}

class TenantBranding {
  TenantBranding([this.values = const {}]);
  final Map<String, dynamic> values;
  String get name =>
      values['app_name'] as String? ??
      values['company_name'] as String? ??
      'My ISP';
  Color color(String key, Color fallback) {
    final value = values[key]?.toString() ?? '';
    return RegExp(r'^#[a-fA-F0-9]{6}$').hasMatch(value)
        ? Color(int.parse('FF${value.substring(1)}', radix: 16))
        : fallback;
  }

  String? get logo => values['logo_url'] as String?;
}
