/// Models for the workspace account screens and the (not yet contracted)
/// tenant notification inbox.
library;

class TenantBusinessProfile {
  const TenantBusinessProfile({
    required this.name,
    this.email,
    this.phone,
    this.address,
    this.canEdit = false,
  });

  final String name;
  final String? email;
  final String? phone;
  final String? address;

  /// Owners/admins may save through `save_isp_profile`; employees holding
  /// `settings.view` see the same values read-only.
  final bool canEdit;

  TenantBusinessProfile copyWith({
    String? name,
    String? email,
    String? phone,
    String? address,
  }) => TenantBusinessProfile(
    name: name ?? this.name,
    email: email ?? this.email,
    phone: phone ?? this.phone,
    address: address ?? this.address,
    canEdit: canEdit,
  );
}

class PlatformAccount {
  const PlatformAccount({
    required this.name,
    required this.role,
    required this.permissions,
    this.email,
  });

  final String name;
  final String role;
  final Set<String> permissions;
  final String? email;
}

class StaffSelfProfile {
  const StaffSelfProfile({
    required this.name,
    this.phone,
    this.email,
    this.role,
  });

  final String name;
  final String? phone;
  final String? email;
  final String? role;

  StaffSelfProfile copyWith({String? name, String? phone}) => StaffSelfProfile(
    name: name ?? this.name,
    phone: phone ?? this.phone,
    email: email,
    role: role,
  );
}

class TenantNotification {
  const TenantNotification({
    required this.id,
    required this.title,
    required this.body,
    this.createdAt,
    this.read = false,
    this.entityId,
    this.destination = 'notifications',
  });

  final String id;
  final String title;
  final String body;
  final DateTime? createdAt;
  final bool read;
  final String? entityId;
  final String destination;

  TenantNotification markedRead() => TenantNotification(
    id: id,
    title: title,
    body: body,
    createdAt: createdAt,
    read: true,
    entityId: entityId,
    destination: destination,
  );
}
