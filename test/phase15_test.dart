import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:apace_isp/core/models/isp_staff.dart';
import 'package:apace_isp/core/models/tenant.dart';
import 'package:apace_isp/core/models/user_context.dart';
import 'package:apace_isp/core/services/app_state.dart';
import 'package:apace_isp/core/services/portal_service.dart';
import 'package:apace_isp/core/services/snapshot_repository.dart';
import 'package:apace_isp/core/services/tenant_session.dart';
import 'package:apace_isp/core/widgets/components.dart';
import 'package:apace_isp/features/staff/staff_detail_screen.dart';
import 'package:apace_isp/features/staff/staff_form_screen.dart';
import 'package:apace_isp/features/staff/staff_list_screen.dart';
import 'package:apace_isp/navigation/admin_shell.dart';
import 'package:apace_isp/navigation/app_navigation.dart';
import 'package:apace_isp/navigation/app_shell.dart';
import 'package:apace_isp/navigation/landing.dart';
import 'package:apace_isp/navigation/route_guard.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'customers_module_test.dart' show screenHost;
import 'navigation_test.dart';
import 'phase6_test.dart';

// ---------------------------------------------------------------------------
// Fixtures: staff members and a scripted session stub. No production
// credentials anywhere; the REAL service against the mock HTTP Harness is
// exercised separately below (tests 6, 13, 26, 27, 28).
// ---------------------------------------------------------------------------

const aliceId = 'aaaaaaaa-1111-4111-8111-111111111111';
const bobId = 'bbbbbbbb-2222-4222-8222-222222222222';
const ownerMemberId = 'cccccccc-3333-4333-8333-333333333333';
const danId = 'dddddddd-4444-4444-8444-444444444444';
const forgedId = '99999999-9999-4999-8999-999999999999';

IspStaffSummary alice({Set<String>? permissions}) => IspStaffSummary(
  id: aliceId,
  name: 'Alice Rahman',
  email: 'alice@myisp.local',
  phone: '01711000111',
  role: 'billing',
  status: 'active',
  permissions:
      permissions ?? const {'dashboard.view', 'billing.view', 'payments.view'},
  joinedAt: DateTime.utc(2026, 1, 15),
);

IspStaffSummary bob() => IspStaffSummary(
  id: bobId,
  name: 'Bob Karim',
  email: 'bob@myisp.local',
  role: 'technician',
  status: 'inactive',
  permissions: const {'dashboard.view'},
  joinedAt: DateTime.utc(2026, 2, 1),
);

IspStaffSummary ownerMember() => IspStaffSummary(
  id: ownerMemberId,
  name: 'Omar Owner',
  email: 'owner@myisp.local',
  role: 'owner',
  status: 'active',
  permissions: const {},
  joinedAt: DateTime.utc(2025, 11, 1),
);

IspStaffSummary danAdmin() => IspStaffSummary(
  id: danId,
  name: 'Dan Administrator',
  email: 'dan@myisp.local',
  role: 'admin',
  status: 'active',
  permissions: const {},
  joinedAt: DateTime.utc(2025, 12, 1),
);

IspStaffSummary _with(
  IspStaffSummary member, {
  Set<String>? permissions,
  String? status,
}) => IspStaffSummary(
  id: member.id,
  name: member.name,
  email: member.email,
  phone: member.phone,
  role: member.role,
  status: status ?? member.status,
  permissions: permissions ?? member.permissions,
  joinedAt: member.joinedAt,
  userId: member.userId,
);

/// Session stub serving the staff contract with scripted results — counts
/// every load and every mutation attempt, so tests can prove both
/// "canonical refresh happened" and "denied flows issued ZERO calls".
class FakeStaffSession extends UnconnectedPortalService
    implements TenantSession {
  FakeStaffSession({UserContext? context, List<IspStaffSummary>? members})
    : context = context ?? ispAdminContext(),
      members = members ?? <IspStaffSummary>[];

  /// Mutable so a test can swap in a REFRESHED context (permission
  /// refresh → role navigation update).
  UserContext? context;
  final List<IspStaffSummary> members;

  /// Scripted result for every mutation (null = the natural success).
  StaffMutationResult? result;

  /// When set, mutations wait for this gate before resolving — used to
  /// prove duplicate submission is impossible.
  Completer<void>? gate;

  /// When true, detail lookups fail closed like a forged/cross-tenant id.
  bool failDetail = false;

  int listLoads = 0;
  final queries = <IspStaffQuery>[];
  int detailLoads = 0;
  int addCalls = 0;
  StaffInviteDraft? lastDraft;
  final permissionTargets = <String>[];
  Set<String>? lastPermissions;
  final statusTargets = <String>[];
  bool? lastEnabled;

  IspStaffQuery? get lastQuery => queries.isEmpty ? null : queries.last;

  @override
  UserContext? get userContext => context;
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

  Future<void> _gate() async {
    final waiting = gate;
    if (waiting != null) await waiting.future;
  }

  @override
  Future<IspStaffPage> loadIspStaff(IspStaffQuery query) async {
    listLoads++;
    queries.add(query);
    var rows = List<IspStaffSummary>.of(members);
    if (query.status != 'all') {
      rows = rows.where((member) => member.status == query.status).toList();
    }
    final term = query.search.trim().toLowerCase();
    if (term.isNotEmpty) {
      rows = rows
          .where(
            (member) =>
                member.name.toLowerCase().contains(term) ||
                (member.email ?? '').toLowerCase().contains(term) ||
                (member.phone ?? '').contains(term),
          )
          .toList();
    }
    final offset = query.offset < 0 ? 0 : query.offset;
    final page = rows.skip(offset).take(query.limit).toList();
    return IspStaffPage(
      members: page,
      total: rows.length,
      offset: offset,
      hasMore: offset + page.length < rows.length,
    );
  }

  @override
  Future<IspStaffSummary> loadIspStaffDetail(String staffId) async {
    detailLoads++;
    if (failDetail) {
      throw const PortalFailure(
        'Staff member not found or no longer available.',
      );
    }
    for (final member in members) {
      if (member.id == staffId) return member;
    }
    throw const PortalFailure('Staff member not found or no longer available.');
  }

  @override
  Future<StaffMutationResult> addTenantStaff(StaffInviteDraft draft) async {
    addCalls++;
    lastDraft = draft;
    await _gate();
    if (result != null) return result!;
    return StaffMutationResult(
      state: StaffMutationState.success,
      message: 'Staff member added.',
      staffId: members.isEmpty ? null : members.first.id,
    );
  }

  @override
  Future<StaffMutationResult> updateStaffPermissions(
    String staffId,
    Set<String> permissions,
  ) async {
    permissionTargets.add(staffId);
    lastPermissions = permissions;
    await _gate();
    if (result != null) return result!;
    // Apply locally so a refreshed detail/list reflects the canonical write.
    for (var i = 0; i < members.length; i++) {
      if (members[i].id == staffId) {
        members[i] = _with(members[i], permissions: Set.of(permissions));
      }
    }
    return StaffMutationResult(
      state: StaffMutationState.success,
      message: 'Permissions updated.',
      staffId: staffId,
      permissions: permissions,
    );
  }

  @override
  Future<StaffMutationResult> setStaffStatus(
    String staffId, {
    required bool enabled,
  }) async {
    statusTargets.add(staffId);
    lastEnabled = enabled;
    await _gate();
    if (result != null) return result!;
    for (var i = 0; i < members.length; i++) {
      if (members[i].id == staffId) {
        members[i] = _with(members[i], status: enabled ? 'active' : 'inactive');
      }
    }
    return StaffMutationResult(
      state: StaffMutationState.success,
      message: enabled ? 'Staff access enabled.' : 'Staff access disabled.',
      staffId: staffId,
      status: enabled ? 'active' : 'inactive',
    );
  }
}

Future<void> drainSnack(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 6));
  await tester.pumpAndSettle();
}

/// One service row for the mock-Harness staff fixture.
Map<String, dynamic> staffRow(
  String id, {
  required String name,
  String role = 'billing',
  String status = 'active',
  String? email,
  List<String> permissions = const [],
}) => {
  'membership_id': id,
  'user_id': userId,
  'name': name,
  'email': email ?? '${name.toLowerCase().replaceAll(' ', '.')}@myisp.local',
  'phone': '01711000111',
  'role': role,
  'status': status,
  'permissions': permissions,
  'joined_at': '2026-01-15T00:00:00Z',
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  // ---------------------------------------------------------------------------
  // 1–4. Module visibility (route guard + drawer), exactly like the other
  // modules: visibility is decided centrally, never by screen checks.
  // ---------------------------------------------------------------------------
  testWidgets('1. ISP Admin sees the Staff module', (tester) async {
    final state = stateFor(ispAdminContext());
    await tester.pumpWidget(host(state, resolveLanding(state)));
    await tester.pumpAndSettle();
    expect(find.byType(RoleAppShell), findsOneWidget);
    expect(allowedIds(ispAdminContext()), contains('tenant.staff'));
    final item = RoleNavigationConfig.byId('tenant.staff');
    expect(item, isNotNull);
    expect(item!.label, 'Staff');
    expect(item.requiredPermission, 'staff.view');
    expect(item.section, 'Team');
    expect(
      RouteGuard.decideById(ispAdminContext(), 'tenant.staff').allowed,
      isTrue,
    );
    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    // The drawer builds lazily — scroll until the Team section is onscreen.
    await tester.drag(find.byType(ListView).first, const Offset(0, -400));
    await tester.pumpAndSettle();
    final tiles = tester
        .widgetList<ListTile>(find.byType(ListTile))
        .map((tile) => (tile.title as Text?)?.data)
        .toList();
    expect(tiles, contains('Staff'));
    await tester.tap(find.widgetWithText(ListTile, 'Staff'));
    await tester.pumpAndSettle();
    expect(find.byType(StaffListScreen), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('2. customer never sees Staff', (tester) async {
    expect(allowedIds(customerContext()), isNot(contains('tenant.staff')));
    final decision = RouteGuard.decideById(customerContext(), 'tenant.staff');
    expect(decision.allowed, isFalse);
    expect(decision.denial, AccessDenial.missingRole);
    final state = stateFor(customerContext());
    await tester.pumpWidget(host(state, resolveLanding(state)));
    await tester.pumpAndSettle();
    expect(find.byType(AppShell), findsOneWidget);
    expect(find.byType(StaffListScreen), findsNothing);
    final bar = tester.widget<NavigationBar>(find.byType(NavigationBar));
    expect(
      bar.destinations.map((d) => (d as NavigationDestination).label).toList(),
      isNot(contains('Staff')),
    );
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('3. employee without staff permission does not see Staff', (
    tester,
  ) async {
    final plain = ispStaffContext();
    expect(allowedIds(plain), isNot(contains('tenant.staff')));
    final decision = RouteGuard.decideById(plain, 'tenant.staff');
    expect(decision.allowed, isFalse);
    expect(decision.denial, AccessDenial.missingPermission);
    // staff.view alone is enough to SEE the module…
    final viewer = ispStaffContext(permissions: const ['staff.view']);
    expect(allowedIds(viewer), contains('tenant.staff'));
    // …but never to manage it.
    expect(StaffAccess.canManage(viewer), isFalse);
    expect(StaffAccess.canManage(plain), isFalse);
  });

  testWidgets('4. authorized employee can access the Staff module', (
    tester,
  ) async {
    final granted = ispStaffContext(permissions: const ['staff.view']);
    expect(RouteGuard.decideById(granted, 'tenant.staff').allowed, isTrue);
    final fake = FakeStaffSession(context: granted, members: [alice()]);
    final state = AppState(SnapshotRepository(), service: fake);
    await tester.pumpWidget(screenHost(state, const StaffListScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Alice Rahman'), findsOneWidget);
    // staff.view without staff.manage never offers the mutation entry.
    expect(find.byIcon(Icons.person_add_alt_outlined), findsNothing);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  // ---------------------------------------------------------------------------
  // 5, 7, 8. The staff list: loads once, searches and filters server-side.
  // ---------------------------------------------------------------------------
  testWidgets('5. staff list loads same-tenant records', (tester) async {
    final fake = FakeStaffSession(members: [alice(), bob()]);
    final state = AppState(SnapshotRepository(), service: fake);
    await tester.pumpWidget(screenHost(state, const StaffListScreen()));
    await tester.pumpAndSettle();
    expect(fake.listLoads, 1, reason: 'exactly one load per screen mount');
    expect(fake.lastQuery, const IspStaffQuery());
    expect(find.text('Alice Rahman'), findsOneWidget);
    expect(find.text('Bob Karim'), findsOneWidget);
    expect(find.textContaining('alice@myisp.local'), findsOneWidget);
    expect(find.widgetWithText(StatusBadge, 'Active'), findsOneWidget);
    expect(find.widgetWithText(StatusBadge, 'Disabled'), findsOneWidget);
    expect(find.text('Billing Staff • Joined 15 Jan 2026'), findsOneWidget);
    expect(find.textContaining('+1 more'), findsOneWidget);
    expect(find.text('2 staff members'), findsOneWidget);
    // A rebuild never restarts the load (shell IndexedStack contract).
    await tester.pump();
    expect(fake.listLoads, 1);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('7. search reaches the server-side filter', (tester) async {
    final fake = FakeStaffSession(members: [alice(), bob()]);
    final state = AppState(SnapshotRepository(), service: fake);
    await tester.pumpWidget(screenHost(state, const StaffListScreen()));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'ali');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(fake.lastQuery?.search, 'ali');
    expect(find.text('Alice Rahman'), findsOneWidget);
    expect(find.text('Bob Karim'), findsNothing);
    expect(fake.listLoads, 2);
    // Clearing restores the full list through the same single reload.
    await tester.tap(find.byIcon(Icons.clear));
    await tester.pumpAndSettle();
    expect(fake.lastQuery?.search, '');
    expect(find.text('Bob Karim'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('8. status filters use the backend vocabulary', (tester) async {
    final fake = FakeStaffSession(members: [alice(), bob()]);
    final state = AppState(SnapshotRepository(), service: fake);
    await tester.pumpWidget(screenHost(state, const StaffListScreen()));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Disabled'));
    await tester.pumpAndSettle();
    expect(fake.lastQuery?.status, 'inactive');
    expect(find.text('Bob Karim'), findsOneWidget);
    expect(find.text('Alice Rahman'), findsNothing);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Active'));
    await tester.pumpAndSettle();
    expect(fake.lastQuery?.status, 'active');
    expect(find.text('Alice Rahman'), findsOneWidget);
    expect(find.text('Bob Karim'), findsNothing);
    await tester.tap(find.widgetWithText(ChoiceChip, 'All'));
    await tester.pumpAndSettle();
    expect(fake.lastQuery?.status, 'all');
    expect(find.text('Alice Rahman'), findsOneWidget);
    expect(find.text('Bob Karim'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  // ---------------------------------------------------------------------------
  // 6. REAL service: denials issue ZERO staff requests (client guard runs
  // before any RPC), and a missing tenant fails closed at sign-in.
  // ---------------------------------------------------------------------------
  test('6. missing permission or tenant issues ZERO staff calls', () async {
    final h = Harness()
      ..role = 'isp_employee'
      ..permissions = const ['customers.view'];
    await h.login();
    await expectLater(
      h.api.loadIspStaff(const IspStaffQuery()),
      throwsA(isA<PortalFailure>()),
    );
    final add = await h.api.addTenantStaff(
      const StaffInviteDraft(name: 'X', email: 'x@y.test', role: 'billing'),
    );
    expect(add.state, StaffMutationState.permissionDenied);
    final update = await h.api.updateStaffPermissions(aliceId, const {
      'staff.view',
    });
    expect(update.state, StaffMutationState.permissionDenied);
    final disable = await h.api.setStaffStatus(aliceId, enabled: false);
    expect(disable.state, StaffMutationState.permissionDenied);
    expect(h.staffRpcCount('tenant_staff_list'), 0);
    expect(h.staffRpcCount('add_tenant_staff'), 0);
    expect(h.staffRpcCount('update_tenant_staff_permissions'), 0);
    expect(h.staffRpcCount('set_tenant_staff_status'), 0);
    await h.client.dispose();

    // Missing tenant: sign-in itself fails closed, so no staff data call
    // can ever be attempted afterwards.
    final h2 = Harness()
      ..role = 'isp_admin'
      ..omitTenant = true;
    await expectLater(h2.login(), throwsA(isA<PortalFailure>()));
    await expectLater(
      h2.api.loadIspStaff(const IspStaffQuery()),
      throwsA(isA<PortalFailure>()),
    );
    expect(h2.staffRpcCount('tenant_staff_list'), 0);
    await h2.client.dispose();
  });

  // ---------------------------------------------------------------------------
  // 9–14. Add staff: authorization gate, validation ladder, grouped
  // permission editor, catalog integrity, exactly-once mutation.
  // ---------------------------------------------------------------------------
  testWidgets('9. Add Staff shows only when authorized', (tester) async {
    Future<void> pumpFor(UserContext context, bool expected) async {
      final fake = FakeStaffSession(context: context, members: [alice()]);
      final state = AppState(SnapshotRepository(), service: fake);
      await tester.pumpWidget(screenHost(state, const StaffListScreen()));
      await tester.pumpAndSettle();
      expect(
        find.byIcon(Icons.person_add_alt_outlined),
        expected ? findsOneWidget : findsNothing,
        reason: 'role ${context.role} perms ${context.permissions}',
      );
      await tester.pumpWidget(const SizedBox());
      state.dispose();
    }

    await pumpFor(ispAdminContext(), true);
    await pumpFor(ispStaffContext(permissions: const ['staff.view']), false);
    await pumpFor(
      ispStaffContext(permissions: const ['staff.view', 'staff.manage']),
      true,
    );
    await pumpFor(customerContext(), false);
  });

  testWidgets('10. add form validation fails closed before any mutation', (
    tester,
  ) async {
    final fake = FakeStaffSession();
    final state = AppState(SnapshotRepository(), service: fake);
    await tester.pumpWidget(screenHost(state, const StaffFormScreen()));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Add staff member'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add staff member'));
    await tester.pumpAndSettle();
    expect(fake.addCalls, 0);
    expect(find.text('Enter the staff member name.'), findsOneWidget);
    expect(find.text('Enter the email of a My ISP account.'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).at(0), 'Nadia Haq');
    await tester.enterText(find.byType(TextFormField).at(1), 'not-an-email');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Add staff member'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add staff member'));
    await tester.pumpAndSettle();
    expect(fake.addCalls, 0);
    expect(find.text('Enter a valid email address.'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('11. permission editor renders every group with switches', (
    tester,
  ) async {
    final fake = FakeStaffSession();
    final state = AppState(SnapshotRepository(), service: fake);
    await tester.pumpWidget(screenHost(state, const StaffFormScreen()));
    await tester.pumpAndSettle();
    expect(find.text('Quick presets'), findsOneWidget);
    for (final group in StaffPermissionLabels.groups) {
      expect(
        find.text(group.title),
        findsOneWidget,
        reason: 'group ${group.title} must render',
      );
    }
    // Phase 17: the catalog grew by the four finance keys
    // (expenses.approve + income.view/create/edit) — 18 → 22, matching
    // the backend CHECK of migration 202610090002.
    expect(find.byType(SwitchListTile), findsNWidgets(22));
    expect(find.text('Record payments'), findsOneWidget);
    expect(find.text('Manage staff'), findsOneWidget);
    for (final preset in StaffPermissionPresets.all) {
      expect(find.widgetWithText(FilterChip, preset.label), findsOneWidget);
    }
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  test('12. permission identifiers are the backend catalog (no variants)', () {
    expect(IspStaffPermissions.all, [
      'dashboard.view',
      'customers.view',
      'customers.create',
      'customers.edit',
      'customers.status',
      'billing.view',
      'payments.view',
      'payments.create',
      'packages.view',
      'staff.view',
      'staff.manage',
      'support.view',
      'reports.view',
      'notifications.view',
      'settings.view',
      'expenses.view',
      'expenses.create',
      'expenses.edit',
      'expenses.approve',
      'income.view',
      'income.create',
      'income.edit',
    ]);
    // No duplicate variants like `customer.view` vs `customers.view`.
    expect(IspStaffPermissions.all, isNot(contains('customer.view')));
    expect(IspStaffPermissions.all, isNot(contains('staff')));
    // Groups cover the catalog exactly once (no dropped/duplicated key).
    final ids = [
      for (final group in StaffPermissionLabels.groups)
        for (final entry in group.entries) entry.id,
    ];
    expect(ids.length, IspStaffPermissions.all.length);
    expect(ids.toSet(), IspStaffPermissions.all.toSet());
    expect(StaffPermissionLabels.of('staff.manage'), 'Manage staff');
    // Presets are convenience ONLY — subsets of the real catalog.
    for (final preset in StaffPermissionPresets.all) {
      expect(
        IspStaffPermissions.all.toSet().containsAll(preset.permissions),
        isTrue,
        reason: 'preset ${preset.id} must stay inside the catalog',
      );
    }
    expect(
      StaffPermissionPresets.match(IspStaffPermissions.all.toSet())?.id,
      'manager',
    );
    expect(StaffPermissionPresets.match(const {'dashboard.view'}), isNull);
    // Raw backend tenant roles resolve to the employee role ONLY with a
    // verified tenant; without one they stay unknown (fail closed).
    for (final raw in const ['billing', 'support', 'technician', 'viewer']) {
      expect(AppRole.parse(raw, hasTenantContext: true), AppRole.ispEmployee);
      expect(AppRole.parse(raw), AppRole.unknown);
    }
    // Owner is never assignable; employees are never offered admin.
    expect(StaffRoles.isAssignable('owner'), isFalse);
    expect(StaffRoles.isAssignable('admin'), isTrue);
    expect(
      StaffRoles.assignable.any((option) => option.id == 'admin'),
      isFalse,
    );
  });

  testWidgets('13. save issues exactly one mutation with a sanitized draft', (
    tester,
  ) async {
    final fake = FakeStaffSession();
    final state = AppState(SnapshotRepository(), service: fake);
    await tester.pumpWidget(screenHost(state, const StaffFormScreen()));
    await tester.pumpAndSettle();
    // No password field exists anywhere in the invitation form.
    expect(find.byType(TextFormField), findsNWidgets(2));
    await tester.enterText(find.byType(TextFormField).at(0), '  Nadia Haq  ');
    await tester.enterText(
      find.byType(TextFormField).at(1),
      ' Nadia@MyISP.local ',
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.widgetWithText(FilterChip, 'Billing Staff'),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilterChip, 'Billing Staff'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Add staff member'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add staff member'));
    await tester.pumpAndSettle();
    expect(fake.addCalls, 1);
    final draft = fake.lastDraft!;
    expect(draft.name, 'Nadia Haq');
    expect(draft.email, 'nadia@myisp.local');
    expect(draft.role, 'billing');
    expect(draft.permissions, StaffPermissionPresets.all.first.permissions);
    // Inline result panel with the safe server copy (no raw errors).
    expect(find.text('Staff member added'), findsOneWidget);
    expect(find.text('Staff member added.'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('14. duplicate submit is impossible', (tester) async {
    final fake = FakeStaffSession()..gate = Completer<void>();
    final state = AppState(SnapshotRepository(), service: fake);
    await tester.pumpWidget(screenHost(state, const StaffFormScreen()));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(0), 'Nadia Haq');
    await tester.enterText(
      find.byType(TextFormField).at(1),
      'nadia@myisp.local',
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Add staff member'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add staff member'));
    // A pending mutation shows an indeterminate spinner, which never
    // settles — pump frames instead of pumpAndSettle.
    await tester.pump();
    await tester.pump();
    expect(fake.addCalls, 1);
    // The button is disabled while the first attempt is in flight, so a
    // second tap cannot start another mutation.
    expect(
      tester
          .widget<FilledButton>(find.widgetWithText(FilledButton, 'Adding…'))
          .onPressed,
      isNull,
    );
    await tester.tap(find.text('Adding…'));
    await tester.pump();
    expect(fake.addCalls, 1);
    fake.gate!.complete();
    await tester.pumpAndSettle();
    expect(fake.addCalls, 1);
    expect(find.text('Staff member added.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  // ---------------------------------------------------------------------------
  // 15–22. Detail: same-tenant resolution, authorization-gated actions,
  // refresh-after-mutation, confirmation, protections.
  // ---------------------------------------------------------------------------
  testWidgets('15. staff detail loads the same-tenant member', (tester) async {
    final fake = FakeStaffSession(members: [alice()]);
    final state = AppState(SnapshotRepository(), service: fake);
    await tester.pumpWidget(
      screenHost(state, StaffDetailScreen(staffId: aliceId)),
    );
    await tester.pumpAndSettle();
    expect(fake.detailLoads, 1);
    expect(find.text('Alice Rahman'), findsOneWidget);
    expect(find.text('alice@myisp.local'), findsOneWidget);
    expect(find.text('Billing Staff'), findsOneWidget);
    expect(find.widgetWithText(StatusBadge, 'Active'), findsOneWidget);
    expect(find.text('View dashboard'), findsOneWidget);
    expect(find.text('View payments'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('16. forged or cross-tenant detail fails closed', (tester) async {
    final fake = FakeStaffSession(members: [alice()]);
    final state = AppState(SnapshotRepository(), service: fake);
    await tester.pumpWidget(
      screenHost(state, StaffDetailScreen(staffId: forgedId)),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('Staff member not found or no longer available.'),
      findsOneWidget,
    );
    expect(find.text('Alice Rahman'), findsNothing);
    expect(find.text('Edit permissions'), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('17. edit permissions shows only when authorized', (
    tester,
  ) async {
    Future<void> detailFor(
      UserContext context,
      IspStaffSummary member, {
      required bool expected,
    }) async {
      final fake = FakeStaffSession(context: context, members: [member]);
      final state = AppState(SnapshotRepository(), service: fake);
      await tester.pumpWidget(
        screenHost(state, StaffDetailScreen(staffId: member.id)),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Edit permissions'),
        expected ? findsOneWidget : findsNothing,
        reason:
            'role ${context.role} perms ${context.permissions} '
            'target ${member.role} self ${context.staffId == member.id}',
      );
      expect(
        find.text('Disable access'),
        expected ? findsOneWidget : findsNothing,
      );
      await tester.pumpWidget(const SizedBox());
      state.dispose();
    }

    await detailFor(ispAdminContext(), alice(), expected: true);
    await detailFor(
      ispStaffContext(permissions: const ['staff.view']),
      alice(),
      expected: false,
    );
    await detailFor(
      ispStaffContext(permissions: const ['staff.view', 'staff.manage']),
      alice(),
      expected: true,
    );
    await detailFor(customerContext(), alice(), expected: false);
    // The owner row is untouchable even for an admin…
    await detailFor(ispAdminContext(), ownerMember(), expected: false);
    // …and nobody manages their OWN account here (self-protection).
    await detailFor(
      UserContext.resolve(
        rawRole: 'isp_employee',
        userId: 'user-1',
        tenantId: 'tenant-1',
        staffId: aliceId,
        rawPermissions: const ['staff.view', 'staff.manage'],
        features: allFeatures,
      ),
      alice(),
      expected: false,
    );
  });

  testWidgets('18. permission update refreshes local staff detail/list', (
    tester,
  ) async {
    final fake = FakeStaffSession(members: [alice()]);
    final state = AppState(SnapshotRepository(), service: fake);

    // Phase A: a mutation through the AppState entry point refreshes the
    // already-mounted list (staffRevision contract).
    await tester.pumpWidget(screenHost(state, const StaffListScreen()));
    await tester.pumpAndSettle();
    expect(fake.listLoads, 1);
    expect(
      find.text('View dashboard, View billing & due lists +1 more'),
      findsOneWidget,
    );
    final first = await state.updateStaffPermissions(aliceId, const {
      'dashboard.view',
      'payments.view',
    });
    expect(first.isSuccess, isTrue);
    await tester.pump();
    await tester.pumpAndSettle();
    expect(fake.listLoads, 2, reason: 'revision must force one re-read');
    expect(find.text('View dashboard, View payments'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());

    // Phase B: editing through the UI refreshes the covered detail.
    fake.permissionTargets.clear();
    final detailState = AppState(SnapshotRepository(), service: fake);
    await tester.pumpWidget(
      screenHost(detailState, StaffDetailScreen(staffId: aliceId)),
    );
    await tester.pumpAndSettle();
    expect(fake.detailLoads, 1);
    await tester.tap(find.text('Edit permissions'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(
      find.widgetWithText(SwitchListTile, 'View staff list'),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(SwitchListTile, 'View staff list'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save permissions'));
    await tester.pumpAndSettle();
    expect(fake.permissionTargets, [aliceId]);
    expect(
      fake.lastPermissions,
      containsAll(['dashboard.view', 'payments.view', 'staff.view']),
    );
    expect(find.text('Permissions updated.'), findsOneWidget);
    expect(fake.detailLoads, 2, reason: 'covered detail re-read on revision');
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('View staff list'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
    detailState.dispose();
  });

  testWidgets('19. disable requires confirmation', (tester) async {
    final fake = FakeStaffSession(members: [alice()]);
    final state = AppState(SnapshotRepository(), service: fake);
    await tester.pumpWidget(
      screenHost(state, StaffDetailScreen(staffId: aliceId)),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Disable access'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Disable access'));
    await tester.pumpAndSettle();
    expect(find.text('Disable staff access?'), findsOneWidget);
    expect(fake.statusTargets, isEmpty, reason: 'no mutation before confirm');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(fake.statusTargets, isEmpty);
    expect(find.widgetWithText(StatusBadge, 'Active'), findsOneWidget);
    // Confirming is the ONLY path that mutates.
    await tester.tap(find.text('Disable access'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Disable'));
    await tester.pumpAndSettle();
    expect(fake.statusTargets, [aliceId]);
    expect(fake.lastEnabled, isFalse);
    expect(find.widgetWithText(StatusBadge, 'Disabled'), findsOneWidget);
    expect(find.text('Staff access disabled.'), findsOneWidget);
    await drainSnack(tester);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('20. unauthorized disable is denied', (tester) async {
    // UI gate: a plain staff member never sees the management actions…
    final fake = FakeStaffSession(
      context: ispStaffContext(permissions: const ['staff.view']),
      members: [alice()],
    );
    final state = AppState(SnapshotRepository(), service: fake);
    await tester.pumpWidget(
      screenHost(state, StaffDetailScreen(staffId: aliceId)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Disable access'), findsNothing);
    expect(find.text('Edit permissions'), findsNothing);
    expect(fake.statusTargets, isEmpty);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
    // …and the REAL service refuses the same call before any RPC (test 6
    // asserts the zero-request denial for every staff mutation).
    expect(StaffAccess.canManage(ispStaffContext()), isFalse);
    expect(StaffAccess.canManage(customerContext()), isFalse);
  });

  testWidgets('21. no self-elevation path exists in the UI', (tester) async {
    // Unit: the role matrix offers neither owner nor (for employees) admin.
    expect(StaffRoles.isAssignable('owner'), isFalse);
    expect(StaffRoles.all.any((option) => option.id == 'owner'), isFalse);

    // Employee form: the Administrator option is not even offered.
    final fake = FakeStaffSession(
      context: ispStaffContext(
        permissions: const ['staff.view', 'staff.manage'],
      ),
    );
    final state = AppState(SnapshotRepository(), service: fake);
    await tester.pumpWidget(screenHost(state, const StaffFormScreen()));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    expect(find.text('Billing Staff'), findsWidgets);
    expect(find.text('Administrator'), findsNothing);
    expect(find.text('Owner'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    state.dispose();

    // The permission editor NEVER exposes a role control: grants only.
    final state2 = AppState(
      SnapshotRepository(),
      service: FakeStaffSession(members: [alice()]),
    );
    await tester.pumpWidget(
      screenHost(state2, StaffPermissionsScreen(member: alice())),
    );
    await tester.pumpAndSettle();
    expect(find.byType(DropdownButtonFormField<String>), findsNothing);
    expect(find.text('Role'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    state2.dispose();
  });

  testWidgets('22. last-admin protection message displays safely', (
    tester,
  ) async {
    final fake = FakeStaffSession(members: [danAdmin()])
      ..result = const StaffMutationResult(
        state: StaffMutationState.lastAdmin,
        message: 'The last administrator of an ISP cannot be disabled.',
      );
    final state = AppState(SnapshotRepository(), service: fake);
    await tester.pumpWidget(
      screenHost(state, StaffDetailScreen(staffId: danId)),
    );
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Disable access'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Disable access'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Disable'));
    await tester.pumpAndSettle();
    expect(fake.statusTargets, [danId]);
    expect(
      find.text('The last administrator of an ISP cannot be disabled.'),
      findsOneWidget,
    );
    // The refusal never flips the visible state (no write happened).
    expect(find.widgetWithText(StatusBadge, 'Active'), findsOneWidget);
    await drainSnack(tester);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  // ---------------------------------------------------------------------------
  // 23–24. Narrow-width layout contract (320 px, no overflow).
  // ---------------------------------------------------------------------------
  testWidgets('23. staff list fits 320 px without overflow', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final fake = FakeStaffSession(
      members: [
        alice(),
        bob(),
        IspStaffSummary(
          id: ownerMemberId,
          name: 'Muhammad Abdul Rahman Chowdhury',
          email: 'muhammad.abdul.rahman.chowdhury@very-long-domain.myisp.local',
          phone: '+8801711000999',
          role: 'support',
          status: 'active',
          permissions: const {
            'dashboard.view',
            'customers.view',
            'customers.edit',
            'staff.view',
          },
          joinedAt: DateTime.utc(2026, 3, 1),
        ),
      ],
    );
    final state = AppState(SnapshotRepository(), service: fake);
    await tester.pumpWidget(screenHost(state, const StaffListScreen()));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Muhammad Abdul Rahman Chowdhury'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('24. permission forms fit 320 px without overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final state = AppState(
      SnapshotRepository(),
      service: FakeStaffSession(members: [alice()]),
    );
    await tester.pumpWidget(screenHost(state, const StaffFormScreen()));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(
      screenHost(state, StaffPermissionsScreen(member: alice())),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  // ---------------------------------------------------------------------------
  // 25. Permission refresh → role navigation updates from the SAME context
  // contract (no hardcoded menu refresh anywhere).
  // ---------------------------------------------------------------------------
  testWidgets('25. role navigation updates after a permission refresh', (
    tester,
  ) async {
    final fake = FakeStaffSession(
      context: ispStaffContext(permissions: const ['dashboard.view']),
    );
    final state = AppState(SnapshotRepository(), service: fake);
    await tester.pumpWidget(host(state, resolveLanding(state)));
    await tester.pumpAndSettle();
    expect(allowedIds(fake.context!), isNot(contains('tenant.staff')));
    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    var tiles = tester
        .widgetList<ListTile>(find.byType(ListTile))
        .map((tile) => (tile.title as Text?)?.data)
        .toList();
    expect(tiles, isNot(contains('Staff')));
    // The affected account's next context refresh carries the new grants.
    fake.context = ispStaffContext(
      permissions: const ['dashboard.view', 'staff.view', 'staff.manage'],
    );
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(host(state, resolveLanding(state)));
    await tester.pumpAndSettle();
    expect(allowedIds(fake.context!), contains('tenant.staff'));
    await tester.tap(find.byIcon(Icons.menu));
    await tester.pumpAndSettle();
    tiles = tester
        .widgetList<ListTile>(find.byType(ListTile))
        .map((tile) => (tile.title as Text?)?.data)
        .toList();
    expect(tiles, contains('Staff'));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  // ---------------------------------------------------------------------------
  // 13/26–28. REAL service (mock HTTP harness): payload contract, envelope
  // parsing, code→state mapping and the bounded detail walk.
  // ---------------------------------------------------------------------------
  test(
    '26. service: add issues one RPC, sanitized, tenant never travels',
    () async {
      final h = Harness()..role = 'isp_admin';
      await h.login();
      final result = await h.api.addTenantStaff(
        const StaffInviteDraft(
          name: '  Nadia Haq  ',
          email: ' Nadia@MyISP.local ',
          role: 'support',
          permissions: {'staff.view', 'dashboard.view'},
        ),
      );
      expect(result.isSuccess, isTrue);
      expect(result.message, 'Staff member added.');
      expect(h.staffRpcCount('add_tenant_staff'), 1);
      final sent = jsonDecode(h.requests.last.body) as Map<String, dynamic>;
      expect(sent['p_email'], 'nadia@myisp.local');
      expect(sent['p_name'], 'Nadia Haq');
      expect(sent['p_role'], 'support');
      expect(sent['p_permissions'], ['dashboard.view', 'staff.view']);
      // The tenant id and any password NEVER travel from the client.
      expect(sent.containsKey('p_tenant'), isFalse);
      expect(sent.containsKey('p_password'), isFalse);
      await h.client.dispose();
    },
  );

  test('27. service: every typed envelope code maps to its state', () async {
    const expectations = <String, StaffMutationState>{
      'identity_required': StaffMutationState.identityRequired,
      'duplicate': StaffMutationState.duplicate,
      'self_not_allowed': StaffMutationState.selfNotAllowed,
      'protected': StaffMutationState.protected,
      'last_admin': StaffMutationState.lastAdmin,
      'not_found': StaffMutationState.staffNotFound,
      'permission_denied': StaffMutationState.permissionDenied,
      'validation_failed': StaffMutationState.validationFailed,
      'bogus_code': StaffMutationState.backendError,
    };
    for (final entry in expectations.entries) {
      final h = Harness()
        ..role = 'isp_admin'
        ..staffMutationForceCode = entry.key
        ..staffMutationMessage = 'safe copy for ${entry.key}';
      await h.login();
      final result = await h.api.updateStaffPermissions(aliceId, const {
        'staff.view',
      });
      expect(
        result.state,
        entry.value,
        reason: 'code ${entry.key} must map to ${entry.value}',
      );
      expect(result.message, 'safe copy for ${entry.key}');
      expect(h.staffRpcCount('update_tenant_staff_permissions'), 1);
      await h.client.dispose();
    }
  });

  test(
    '28. service: detail resolves only tenant members, fails closed',
    () async {
      final h = Harness()
        ..role = 'isp_admin'
        ..staffRows = [
          staffRow(aliceId, name: 'Alice Rahman', permissions: ['staff.view']),
        ];
      await h.login();
      final found = await h.api.loadIspStaffDetail(aliceId);
      expect(found.name, 'Alice Rahman');
      expect(found.role, 'billing');
      expect(found.permissions, {'staff.view'});
      // Unknown-but-well-formed id: one bounded list walk, then fail closed.
      await expectLater(
        h.api.loadIspStaffDetail(forgedId),
        throwsA(isA<PortalFailure>()),
      );
      // Malformed id: rejected client-side before ANY request.
      await expectLater(
        h.api.loadIspStaffDetail('not-a-uuid'),
        throwsA(isA<PortalFailure>()),
      );
      expect(h.staffRpcCount('tenant_staff_list'), 2);
      await h.client.dispose();
    },
  );

  test(
    '29. service: staff list parses the envelope and pushes filters',
    () async {
      final h = Harness()
        ..role = 'isp_admin'
        ..staffRows = [
          staffRow(aliceId, name: 'Alice Rahman'),
          staffRow(bobId, name: 'Bob Karim', status: 'inactive'),
        ];
      await h.login();
      final page = await h.api.loadIspStaff(
        const IspStaffQuery(search: 'alice'),
      );
      expect(page.members, hasLength(1));
      expect(page.members.single.name, 'Alice Rahman');
      expect(page.total, 1);
      expect(page.hasMore, isFalse);
      final sent = jsonDecode(h.requests.last.body) as Map<String, dynamic>;
      expect(sent['p_search'], 'alice');
      expect(sent['p_status'], 'all');
      expect(sent['p_limit'], IspStaffQuery.pageSize);
      expect(sent.containsKey('p_tenant'), isFalse);
      final active = await h.api.loadIspStaff(
        const IspStaffQuery(status: 'active'),
      );
      expect(active.members.map((member) => member.id), [aliceId]);
      expect(h.staffRpcCount('tenant_staff_list'), 2);
      await h.client.dispose();
    },
  );

  test(
    '30. employee with staff.manage may manage through the service',
    () async {
      final h = Harness()
        ..role = 'isp_employee'
        ..permissions = const ['staff.view', 'staff.manage'];
      await h.login();
      final page = await h.api.loadIspStaff(const IspStaffQuery());
      expect(
        page.members,
        isEmpty,
        reason: 'no fixture rows needed for the guard check',
      );
      final result = await h.api.updateStaffPermissions(aliceId, const {
        'dashboard.view',
      });
      expect(result.isSuccess, isTrue);
      expect(h.staffRpcCount('update_tenant_staff_permissions'), 1);
      final disable = await h.api.setStaffStatus(aliceId, enabled: false);
      expect(disable.isSuccess, isTrue);
      expect(h.staffRpcCount('set_tenant_staff_status'), 1);
      await h.client.dispose();
    },
  );
}
