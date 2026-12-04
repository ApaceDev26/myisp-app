import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:apace_isp/core/models/platform_staff_directory.dart';
import 'package:apace_isp/core/models/user_context.dart';
import 'package:apace_isp/core/models/tenant.dart';
import 'package:apace_isp/core/services/app_state.dart';
import 'package:apace_isp/core/services/portal_service.dart';
import 'package:apace_isp/core/services/snapshot_repository.dart';
import 'package:apace_isp/core/services/tenant_session.dart';
import 'package:apace_isp/features/staff/platform_staff_screen.dart';

UserContext _context(String role) => UserContext.resolve(
  rawRole: role,
  userId: 'user-1',
  tenantId: role.startsWith('isp_') ? 'tenant-1' : null,
  customerId: role == 'customer' ? 'customer-1' : null,
);

class _Session extends UnconnectedPortalService implements TenantSession {
  _Session(this.context);
  UserContext? context;
  int calls = 0;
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
  Future<List<PlatformStaffSummary>> loadPlatformStaffDirectory() async {
    calls++;
    if (fail) throw const ServiceUnavailable();
    return const [
      PlatformStaffSummary(
        id: 'staff-id',
        name: 'Ayesha Example',
        email: 'ayesha@example.test',
        active: true,
        permissions: ['plans', 'tenants'],
      ),
    ];
  }
}

Widget _app(_Session session, AppState state) => AppScope(
  state: state,
  child: const MaterialApp(home: PlatformStaffScreen()),
);

void main() {
  group('platform staff directory screen', () {
    testWidgets('owner sees identity, status and assigned permissions', (
      tester,
    ) async {
      final session = _Session(_context('super_admin'));
      final state = AppState(SnapshotRepository(), service: session);
      await tester.pumpWidget(_app(session, state));
      await tester.pumpAndSettle();
      expect(find.text('Ayesha Example'), findsOneWidget);
      expect(find.text('ayesha@example.test'), findsOneWidget);
      expect(find.text('Active'), findsOneWidget);
      expect(find.text('plans'), findsOneWidget);
      expect(find.text('tenants'), findsOneWidget);
      expect(find.text('Save'), findsNothing);
      expect(session.calls, 1);
      state.dispose();
    });

    testWidgets('platform staff and tenant roles see no staff data', (
      tester,
    ) async {
      for (final role in [
        'super_admin_employee',
        'isp_admin',
        'isp_employee',
        'customer',
      ]) {
        final session = _Session(_context(role));
        final state = AppState(SnapshotRepository(), service: session);
        await tester.pumpWidget(_app(session, state));
        await tester.pumpAndSettle();
        expect(find.text('Ayesha Example'), findsNothing);
        expect(session.calls, 0);
        state.dispose();
      }
    });

    testWidgets('error can be retried and empty state is explicit', (
      tester,
    ) async {
      final session = _Session(_context('super_admin'))..fail = true;
      final state = AppState(SnapshotRepository(), service: session);
      await tester.pumpWidget(_app(session, state));
      await tester.pumpAndSettle();
      expect(find.textContaining('could not be loaded'), findsOneWidget);
      session.fail = false;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('Ayesha Example'), findsOneWidget);
      expect(session.calls, 2);
      state.dispose();
    });

    testWidgets('principal change clears previous directory data', (
      tester,
    ) async {
      final session = _Session(_context('super_admin'));
      final state = AppState(SnapshotRepository(), service: session);
      await tester.pumpWidget(_app(session, state));
      await tester.pumpAndSettle();
      expect(find.text('Ayesha Example'), findsOneWidget);
      await tester.pumpWidget(
        AppScope(
          state: state,
          child: const MaterialApp(home: PlatformStaffScreen()),
        ),
      );
      session.context = _context('super_admin_employee');
      await tester.pumpWidget(
        AppScope(
          state: state,
          child: const MaterialApp(home: PlatformStaffScreen()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Ayesha Example'), findsNothing);
      expect(session.calls, 1);
      state.dispose();
    });
  });
}
