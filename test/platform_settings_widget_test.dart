import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:apace_isp/core/models/platform_settings.dart';
import 'package:apace_isp/core/models/tenant.dart';
import 'package:apace_isp/core/models/user_context.dart';
import 'package:apace_isp/core/services/app_state.dart';
import 'package:apace_isp/core/services/portal_service.dart';
import 'package:apace_isp/core/services/snapshot_repository.dart';
import 'package:apace_isp/core/services/tenant_session.dart';
import 'package:apace_isp/features/settings/platform_settings_screen.dart';

UserContext _context(String role, {List<String> grants = const []}) =>
    UserContext.resolve(
      rawRole: role,
      userId: 'user-1',
      rawPermissions: grants,
      tenantId: role.startsWith('isp_') ? 'tenant-1' : null,
      customerId: role == 'customer' ? 'customer-1' : null,
    );

class _SettingsSession extends UnconnectedPortalService
    implements TenantSession {
  _SettingsSession(this.context);
  UserContext? context;
  int calls = 0;
  bool fail = false;
  Completer<PlatformSettingsSnapshot?>? pending;
  PlatformSettingsSnapshot? result = const PlatformSettingsSnapshot(
    name: 'My ISP',
    currency: 'BDT',
    trialDays: 14,
    registrationEnabled: false,
    maintenanceMode: true,
  );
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
  Future<PlatformSettingsSnapshot?> loadPlatformSettings() async {
    calls++;
    if (fail) throw const ServiceUnavailable();
    if (pending != null) return pending!.future;
    return result;
  }
}

Widget _app(_SettingsSession service, AppState state) => AppScope(
  state: state,
  child: const MaterialApp(home: PlatformSettingsScreen()),
);

void main() {
  group('platform settings screen', () {
    testWidgets('owner sees only supported safe settings read-only', (
      tester,
    ) async {
      final session = _SettingsSession(_context('super_admin'))
        ..pending = Completer<PlatformSettingsSnapshot?>();
      final state = AppState(SnapshotRepository(), service: session);
      await tester.pumpWidget(_app(session, state));
      await tester.pump();
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      session.pending!.complete(session.result);
      await tester.pumpAndSettle();
      expect(find.text('My ISP'), findsOneWidget);
      expect(find.text('BDT'), findsOneWidget);
      expect(find.text('Default trial days'), findsOneWidget);
      expect(find.text('14'), findsOneWidget);
      expect(find.text('Disabled'), findsOneWidget);
      expect(find.text('Enabled'), findsOneWidget);
      expect(find.text('Save'), findsNothing);
      expect(session.calls, 1);
      state.dispose();
    });

    testWidgets('platform staff needs exact settings grant', (tester) async {
      final allowed = _SettingsSession(
        _context('super_admin_employee', grants: ['settings']),
      );
      final allowedState = AppState(SnapshotRepository(), service: allowed);
      await tester.pumpWidget(_app(allowed, allowedState));
      await tester.pumpAndSettle();
      expect(find.text('My ISP'), findsOneWidget);
      expect(allowed.calls, 1);

      final denied = _SettingsSession(
        _context('super_admin_employee', grants: ['settings.view']),
      );
      final deniedState = AppState(SnapshotRepository(), service: denied);
      await tester.pumpWidget(_app(denied, deniedState));
      await tester.pumpAndSettle();
      expect(
        find.text('You do not have permission to view platform settings.'),
        findsOneWidget,
      );
      expect(denied.calls, 0);
      allowedState.dispose();
      deniedState.dispose();
    });

    testWidgets('ISP roles cannot query platform settings', (tester) async {
      for (final role in ['isp_admin', 'isp_employee', 'customer']) {
        final service = _SettingsSession(_context(role, grants: ['settings']));
        final state = AppState(SnapshotRepository(), service: service);
        await tester.pumpWidget(_app(service, state));
        await tester.pumpAndSettle();
        expect(find.text('My ISP'), findsNothing);
        expect(service.calls, 0);
        state.dispose();
      }
    });

    testWidgets('empty data, failure and retry have explicit states', (
      tester,
    ) async {
      final service = _SettingsSession(_context('super_admin'))..result = null;
      final state = AppState(SnapshotRepository(), service: service);
      await tester.pumpWidget(_app(service, state));
      await tester.pumpAndSettle();
      expect(find.text('No platform settings are available.'), findsOneWidget);

      service.fail = true;
      await tester.tap(find.byTooltip('Refresh'));
      await tester.pumpAndSettle();
      expect(
        find.text('Platform settings could not be loaded. Retry.'),
        findsOneWidget,
      );
      service.fail = false;
      service.result = const PlatformSettingsSnapshot(name: 'Recovered');
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('Recovered'), findsOneWidget);
      expect(service.calls, 3);
      state.dispose();
    });

    testWidgets('identity and permission change clears previous values', (
      tester,
    ) async {
      final service = _SettingsSession(
        _context('super_admin_employee', grants: ['settings']),
      );
      final state = AppState(SnapshotRepository(), service: service);
      await tester.pumpWidget(_app(service, state));
      await tester.pumpAndSettle();
      expect(find.text('My ISP'), findsOneWidget);
      service.context = _context('super_admin_employee', grants: []);
      state.notifyListeners();
      await tester.pumpAndSettle();
      expect(find.text('My ISP'), findsNothing);
      expect(service.calls, 1);
      state.dispose();
    });

    testWidgets(
      'stale load cannot restore settings after permission revocation',
      (tester) async {
        final service = _SettingsSession(
          _context('super_admin_employee', grants: ['settings']),
        )..pending = Completer<PlatformSettingsSnapshot?>();
        final state = AppState(SnapshotRepository(), service: service);
        await tester.pumpWidget(_app(service, state));
        await tester.pump();
        expect(service.calls, 1);
        service.context = _context('super_admin_employee', grants: []);
        state.notifyListeners();
        await tester.pump();
        service.pending!.complete(
          const PlatformSettingsSnapshot(name: 'Stale private value'),
        );
        await tester.pumpAndSettle();
        expect(find.text('Stale private value'), findsNothing);
        expect(
          find.text('You do not have permission to view platform settings.'),
          findsOneWidget,
        );
        state.dispose();
      },
    );
  });
}
