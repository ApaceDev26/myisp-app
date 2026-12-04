import 'package:flutter/foundation.dart';

/// Fields explicitly returned by the owner-only `platform_staff_list` RPC.
@immutable
class PlatformStaffSummary {
  const PlatformStaffSummary({
    required this.id,
    required this.name,
    required this.email,
    required this.active,
    required this.permissions,
  });

  final String id;
  final String name;
  final String email;
  final bool active;
  final List<String> permissions;

  factory PlatformStaffSummary.fromJson(Map<String, dynamic> row) {
    final id = _requiredText(row['id']);
    final name = _requiredText(row['name']);
    final email = _requiredText(row['email']);
    if (row['active'] is! bool) {
      throw const FormatException('Invalid platform staff status.');
    }
    final rawPermissions = row['permissions'];
    if (rawPermissions != null && rawPermissions is! List) {
      throw const FormatException('Invalid platform staff permissions.');
    }
    final permissions =
        (rawPermissions as List? ?? const [])
            .whereType<String>()
            .map((value) => value.trim())
            .where((value) => value.isNotEmpty)
            .toSet()
            .toList()
          ..sort();
    return PlatformStaffSummary(
      id: id,
      name: name,
      email: email,
      active: row['active'] as bool,
      permissions: List.unmodifiable(permissions),
    );
  }

  static String _requiredText(Object? value) {
    final text = value?.toString().trim() ?? '';
    if (text.isEmpty || text.length > 320) {
      throw const FormatException('Invalid platform staff identity.');
    }
    return text;
  }
}
