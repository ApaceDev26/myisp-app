import 'package:apace_isp/core/models/tenant.dart';
import 'package:apace_isp/core/models/user_context.dart';
import 'package:apace_isp/core/models/workspace_account.dart';
import 'package:apace_isp/core/services/app_state.dart';
import 'package:apace_isp/core/services/portal_service.dart';
import 'package:apace_isp/core/services/snapshot_repository.dart';
import 'package:apace_isp/core/services/tenant_session.dart';
import 'package:apace_isp/features/account/workspace_profile_screen.dart';
import 'package:apace_isp/features/notifications/tenant_notifications_screen.dart';
import 'package:apace_isp/features/settings/tenant_settings_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class FakeWorkspaceService extends UnconnectedPortalService
    implements TenantSession {
  FakeWorkspaceService({
    this.ctx,
    this.business,
    this.platform,
    this.staffProfile,
    List<TenantNotification> notifications = const [],
  }) : notificationItems = notifications;

  UserContext? ctx;
  TenantBusinessProfile? business;
  PlatformAccount? platform;
  StaffSelfProfile? staffProfile;
  List<TenantNotification> notificationItems;
  int saves = 0;
  int reads = 0;
  int unreads = 0;

  @override
  UserContext? get userContext => ctx;
  @override
  TenantConfig? get tenant => null;
  @override
  Map<String, dynamic> get platformBranding => const {};
  @override
  Map<String, bool> get features => const {};
  @override
  Stream<bool> get sessionChanges => const Stream.empty();
  @override
  Future<bool> restore() async => false;
  @override
  Future<void> discover(String identifier) async {}
  @override
  Future<void> changeTenant() async {}

  @override
  Future<TenantBusinessProfile> loadTenantBusinessProfile() async =>
      business ?? (throw const PortalFailure('No profile'));

  @override
  Future<void> saveTenantBusinessProfile(TenantBusinessProfile profile) async {
    saves++;
    business = profile;
  }

  @override
  Future<PlatformAccount> loadPlatformAccount() async =>
      platform ?? (throw const PortalFailure('No account'));

  @override
  Future<List<TenantNotification>> loadTenantNotifications() async =>
      notificationItems;

  @override
  Future<void> markTenantNotificationRead(String id) async {
    reads++;
    notificationItems = [
      for (final n in notificationItems)
        if (n.id == id) n.markedRead() else n,
    ];
  }

  @override
  Future<void> markTenantNotificationUnread(String id) async {
    unreads++;
    notificationItems = [
      for (final n in notificationItems)
        TenantNotification(
          id: n.id,
          title: n.title,
          body: n.body,
          createdAt: n.createdAt,
          read: n.id == id ? false : n.read,
          entityId: n.entityId,
          destination: n.destination,
        ),
    ];
  }

  @override
  Future<StaffSelfProfile> loadStaffSelfProfile() async =>
      staffProfile ?? (throw const PortalFailure('No staff profile'));

  @override
  Future<void> saveStaffSelfProfile(String name, String phone) async {
    saves++;
    staffProfile = StaffSelfProfile(
      name: name,
      phone: phone,
      email: staffProfile?.email,
      role: staffProfile?.role,
    );
  }
}

Widget host(AppState state, Widget child) => AppScope(
  state: state,
  child: MaterialApp(home: child),
);

UserContext tenantUser({String role = 'isp_employee'}) => UserContext.resolve(
  rawRole: role,
  userId: 'user-1',
  email: 'staff@example.test',
  tenantId: 'tenant-1',
  tenantReference: 'ISP-1',
  rawPermissions: const ['settings.view'],
);

void main() {
  testWidgets('tenant settings read-only for employees, editable for owners', (
    tester,
  ) async {
    final service = FakeWorkspaceService(
      ctx: tenantUser(),
      business: const TenantBusinessProfile(
        name: 'Apace ISP',
        email: 'billing@apace.test',
        phone: '01700000000',
        address: 'Dhaka',
      ),
    );
    final state = AppState(SnapshotRepository(), service: service);
    await tester.pumpWidget(host(state, const TenantSettingsScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Apace ISP'), findsOneWidget);
    expect(find.text('Save settings'), findsNothing);
    expect(find.textContaining('Only the ISP owner'), findsOneWidget);

    service.business = const TenantBusinessProfile(
      name: 'Apace ISP',
      canEdit: true,
    );
    await tester.pumpWidget(const SizedBox());
    final owner = FakeWorkspaceService(
      ctx: tenantUser(role: 'isp_admin'),
      business: const TenantBusinessProfile(name: 'Apace ISP', canEdit: true),
    );
    final ownerState = AppState(SnapshotRepository(), service: owner);
    await tester.pumpWidget(host(ownerState, const TenantSettingsScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Save settings'), findsOneWidget);
    await tester.tap(find.text('Save settings'));
    await tester.pumpAndSettle();
    expect(owner.saves, 1);
    expect(find.text('Business settings saved.'), findsOneWidget);
    state.dispose();
    ownerState.dispose();
  });

  testWidgets('tenant notifications list and toggle read/unread', (
    tester,
  ) async {
    final service = FakeWorkspaceService(
      ctx: tenantUser(),
      notifications: [
        TenantNotification(
          id: 'recipient-1',
          title: 'Staff note',
          body: 'A tenant-scoped message.',
          createdAt: DateTime.utc(2026, 11, 7),
        ),
      ],
    );
    final state = AppState(SnapshotRepository(), service: service);
    await tester.pumpWidget(host(state, const TenantNotificationsScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Staff note'), findsOneWidget);
    expect(find.text('1 unread'), findsOneWidget);

    await tester.tap(find.text('Staff note'));
    await tester.pumpAndSettle();
    expect(service.reads, 1);
    expect(find.text('All caught up'), findsOneWidget);

    await tester.tap(find.byTooltip('Mark unread'));
    await tester.pumpAndSettle();
    expect(service.unreads, 1);
    expect(find.text('1 unread'), findsOneWidget);
    state.dispose();
  });

  testWidgets('tenant profile loads and edits own name and phone', (
    tester,
  ) async {
    final service = FakeWorkspaceService(
      ctx: tenantUser(),
      staffProfile: const StaffSelfProfile(
        name: 'Support Staff',
        phone: '01700000000',
        email: 'staff@example.test',
        role: 'support',
      ),
    );
    final state = AppState(SnapshotRepository(), service: service);
    await tester.pumpWidget(host(state, const WorkspaceProfileScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Support Staff'), findsOneWidget);
    expect(find.text('01700000000'), findsOneWidget);

    await tester.tap(find.text('Edit name and phone'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Name'),
      'Renamed Staff',
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Save'));
    await tester.pumpAndSettle();
    expect(service.saves, 1);
    expect(find.text('Renamed Staff'), findsOneWidget);
    state.dispose();
  });

  testWidgets(
    'platform profile shows real account data and validates password',
    (tester) async {
      final service = FakeWorkspaceService(
        ctx: UserContext.resolve(
          rawRole: 'super_admin_employee',
          userId: 'platform-1',
          email: 'ops@platform.test',
          rawPermissions: const ['reports'],
        ),
        platform: const PlatformAccount(
          name: 'Platform Ops',
          role: 'staff',
          permissions: {'reports'},
          email: 'ops@platform.test',
        ),
      );
      final state = AppState(SnapshotRepository(), service: service);
      await tester.pumpWidget(
        host(state, const WorkspaceProfileScreen(platform: true)),
      );
      await tester.pumpAndSettle();
      expect(find.text('Platform Ops'), findsOneWidget);
      expect(find.text('ops@platform.test'), findsOneWidget);
      expect(find.textContaining('reports'), findsWidgets);
      expect(find.text('Sign out'), findsOneWidget);

      await tester.tap(find.text('Change password'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextFormField, 'New password'),
        'newpassword',
      );
      await tester.enterText(
        find.widgetWithText(TextFormField, 'Confirm new password'),
        'different',
      );
      await tester.tap(find.text('Change'));
      await tester.pumpAndSettle();
      expect(find.text('Passwords do not match.'), findsOneWidget);
      state.dispose();
    },
  );
}
