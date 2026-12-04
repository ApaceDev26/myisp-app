import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:apace_isp/core/models/platform_tenants.dart';
import 'package:apace_isp/core/models/tenant.dart';
import 'package:apace_isp/core/models/user_context.dart';
import 'package:apace_isp/core/services/app_state.dart';
import 'package:apace_isp/core/services/portal_service.dart';
import 'package:apace_isp/core/services/snapshot_repository.dart';
import 'package:apace_isp/core/services/tenant_session.dart';
import 'package:apace_isp/features/tenants/platform_tenants_screen.dart';

const _id = '00000000-0000-4000-8000-000000000201';

UserContext _context(String role, {List<String> permissions = const []}) =>
    UserContext.resolve(
      rawRole: role,
      userId: 'user-1',
      rawPermissions: permissions,
      tenantId: role.startsWith('isp_') ? 'tenant-1' : null,
      customerId: role == 'customer' ? 'customer-1' : null,
    );

class _FakeSession extends UnconnectedPortalService implements TenantSession {
  _FakeSession(this.context);
  UserContext? context;
  int listCalls = 0;
  int detailCalls = 0;
  final queries = <PlatformTenantQuery>[];
  bool fail = false;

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
  Future<bool> restore() async => true;
  @override
  Future<void> discover(String identifier) async {}
  @override
  Future<void> changeTenant() async {}

  @override
  Future<PlatformTenantPage> loadPlatformTenants(
    PlatformTenantQuery query,
  ) async {
    listCalls++;
    queries.add(query);
    if (fail) throw const ServiceUnavailable();
    final row = PlatformTenantSummary(
      id: _id,
      name: 'North ISP',
      slug: 'north-isp',
      status: 'active',
      email: 'hello@example.test',
      planName: 'Growth',
    );
    return PlatformTenantPage(rows: [row], total: 26, page: query.page);
  }

  @override
  Future<PlatformTenantDetail?> loadPlatformTenantDetail(
    String tenantId,
  ) async {
    detailCalls++;
    return PlatformTenantDetail(
      id: _id,
      name: 'North ISP',
      businessName: 'North Broadband Ltd',
      slug: 'north-isp',
      status: 'active',
      email: 'hello@example.test',
      planName: 'Growth',
      monthlyPrice: 1200.5,
    );
  }
}

Widget _app(_FakeSession session, AppState state) => AppScope(
  state: state,
  child: const MaterialApp(home: PlatformTenantsScreen()),
);

void main() {
  group('platform tenant directory', () {
    testWidgets('owner sees server results and exact count', (tester) async {
      final session = _FakeSession(_context('super_admin'));
      final state = AppState(SnapshotRepository(), service: session);
      await tester.pumpWidget(_app(session, state));
      await tester.pumpAndSettle();

      expect(find.text('North ISP'), findsOneWidget);
      expect(find.text('Showing 1–1 of 26 matching ISPs'), findsOneWidget);
      expect(find.text('Page 1 of 2'), findsOneWidget);
      expect(session.listCalls, 1);
      state.dispose();
    });

    testWidgets('platform staff needs the exact tenants grant', (tester) async {
      final allowed = _FakeSession(
        _context('super_admin_employee', permissions: ['tenants']),
      );
      final allowedState = AppState(SnapshotRepository(), service: allowed);
      await tester.pumpWidget(_app(allowed, allowedState));
      await tester.pumpAndSettle();
      expect(find.text('North ISP'), findsOneWidget);
      expect(allowed.listCalls, 1);

      final denied = _FakeSession(
        _context('super_admin_employee', permissions: ['tenants.view']),
      );
      final deniedState = AppState(SnapshotRepository(), service: denied);
      await tester.pumpWidget(_app(denied, deniedState));
      await tester.pumpAndSettle();
      expect(
        find.text('You do not have permission to view ISP companies.'),
        findsOneWidget,
      );
      expect(denied.listCalls, 0);
      allowedState.dispose();
      deniedState.dispose();
    });

    testWidgets('ISP admin, staff, customer and unknown roles are denied', (
      tester,
    ) async {
      for (final role in ['isp_admin', 'isp_employee', 'customer', 'mystery']) {
        final session = _FakeSession(_context(role, permissions: ['tenants']));
        final state = AppState(SnapshotRepository(), service: session);
        await tester.pumpWidget(_app(session, state));
        await tester.pumpAndSettle();
        expect(
          find.text('You do not have permission to view ISP companies.'),
          findsOneWidget,
        );
        expect(session.listCalls, 0);
        state.dispose();
      }
    });

    testWidgets('search and next page are sent to the server', (tester) async {
      final session = _FakeSession(_context('super_admin'));
      final state = AppState(SnapshotRepository(), service: session);
      await tester.pumpWidget(_app(session, state));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'north');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(session.queries.last.search, 'north');
      await tester.tap(find.byTooltip('Next page'));
      await tester.pumpAndSettle();
      expect(session.queries.last.page, 2);
      expect(find.text('Page 2 of 2'), findsOneWidget);
      state.dispose();
    });

    testWidgets('status filter is sent to the server', (tester) async {
      final session = _FakeSession(_context('super_admin'));
      final state = AppState(SnapshotRepository(), service: session);
      await tester.pumpWidget(_app(session, state));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(DropdownButtonFormField<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Active').last);
      await tester.pumpAndSettle();
      expect(session.queries.last.status, 'active');
      state.dispose();
    });

    testWidgets('detail route displays allowed profile and plan fields only', (
      tester,
    ) async {
      final session = _FakeSession(_context('super_admin'));
      final state = AppState(SnapshotRepository(), service: session);
      await tester.pumpWidget(_app(session, state));
      await tester.pumpAndSettle();
      await tester.tap(find.text('North ISP').first);
      await tester.pumpAndSettle();
      expect(find.text('North Broadband Ltd'), findsOneWidget);
      expect(find.text('Growth'), findsOneWidget);
      expect(find.textContaining('1200.5'), findsOneWidget);
      expect(find.byType(ElevatedButton), findsNothing);
      expect(session.detailCalls, 1);
      state.dispose();
    });

    testWidgets(
      'failed load has retry and recovery, no invented zero metrics',
      (tester) async {
        final session = _FakeSession(_context('super_admin'))..fail = true;
        final state = AppState(SnapshotRepository(), service: session);
        await tester.pumpWidget(_app(session, state));
        await tester.pumpAndSettle();
        expect(find.textContaining('could not be loaded'), findsOneWidget);
        expect(find.text('0 ISPs'), findsNothing);
        session.fail = false;
        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();
        expect(find.text('North ISP'), findsOneWidget);
        state.dispose();
      },
    );

    testWidgets('sensitive list clears when role changes', (tester) async {
      final session = _FakeSession(_context('super_admin'));
      final state = AppState(SnapshotRepository(), service: session);
      await tester.pumpWidget(_app(session, state));
      await tester.pumpAndSettle();
      expect(find.text('North ISP'), findsOneWidget);
      session.context = _context('isp_admin');
      state.notifyListeners();
      await tester.pumpAndSettle();
      expect(find.text('North ISP'), findsNothing);
      expect(
        find.text('You do not have permission to view ISP companies.'),
        findsOneWidget,
      );
      state.dispose();
    });

    testWidgets('layout fits a narrow viewport', (tester) async {
      tester.view.physicalSize = const Size(320, 800);
      tester.view.devicePixelRatio = 1;
      final session = _FakeSession(_context('super_admin'));
      final state = AppState(SnapshotRepository(), service: session);
      await tester.pumpWidget(_app(session, state));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      state.dispose();
    });
  });
}
