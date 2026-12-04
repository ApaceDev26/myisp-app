import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:apace_isp/core/models/models.dart';
import 'package:apace_isp/core/models/tenant.dart';
import 'package:apace_isp/core/models/user_context.dart';
import 'package:apace_isp/core/services/app_state.dart';
import 'package:apace_isp/core/services/portal_service.dart';
import 'package:apace_isp/core/services/snapshot_repository.dart';
import 'package:apace_isp/core/services/tenant_session.dart';
import 'package:apace_isp/navigation/route_guard.dart';

class PackagesSession extends UnconnectedPortalService
    implements TenantSession {
  PackagesSession(this.context, {this.plans = const []});

  final UserContext context;
  final List<Plan> plans;
  int packageCalls = 0;

  @override
  TenantConfig? get tenant =>
      TenantConfig({'reference': 'test-isp', 'status': 'available'});

  @override
  Map<String, dynamic> get platformBranding => const {};

  @override
  Map<String, bool> get features => const {'packages': true};

  @override
  UserContext? get userContext => context;

  @override
  Stream<bool> get sessionChanges => const Stream.empty();

  @override
  Future<bool> restore() async => false;

  @override
  Future<void> discover(String identifier) async {}

  @override
  Future<void> changeTenant() async {}

  @override
  Future<List<Plan>> loadTenantPackages() async {
    packageCalls++;
    return plans;
  }
}

UserContext employee({
  List<String> permissions = const ['packages.view'],
  Map<String, bool> features = const {'packages': true},
}) => UserContext.resolve(
  rawRole: 'isp_employee',
  userId: 'employee-1',
  tenantId: 'tenant-1',
  rawPermissions: permissions,
  features: features,
);

void main() {
  testWidgets('package catalog shows tenant package facts from service', (
    tester,
  ) async {
    final session = PackagesSession(
      employee(),
      plans: const [
        Plan('Fiber 30', 30, 10, 850, description: 'Home fiber plan'),
      ],
    );
    final state = AppState(SnapshotRepository(), service: session);

    await tester.pumpWidget(
      AppScope(
        state: state,
        child: const MaterialApp(
          home: GuardedModule(itemId: 'tenant.packages'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Packages'), findsOneWidget);
    expect(find.text('Fiber 30'), findsOneWidget);
    expect(find.textContaining('850 / month'), findsOneWidget);
    expect(find.text('30 Mbps'), findsOneWidget);
    expect(find.text('10 Mbps'), findsOneWidget);
    expect(find.text('Home fiber plan'), findsOneWidget);
    expect(session.packageCalls, 1);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('staff without packages.view cannot load package catalog', (
    tester,
  ) async {
    final session = PackagesSession(
      employee(permissions: const ['customers.view']),
    );
    final state = AppState(SnapshotRepository(), service: session);

    await tester.pumpWidget(
      AppScope(
        state: state,
        child: const MaterialApp(
          home: GuardedModule(itemId: 'tenant.packages'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('You do not have permission to open this section.'),
      findsOneWidget,
    );
    expect(session.packageCalls, 0);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('package feature disabled cannot load package catalog', (
    tester,
  ) async {
    final session = PackagesSession(
      employee(features: const {'packages': false}),
    );
    final state = AppState(SnapshotRepository(), service: session);

    await tester.pumpWidget(
      AppScope(
        state: state,
        child: const MaterialApp(
          home: GuardedModule(itemId: 'tenant.packages'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('This module is not available on the current plan.'),
      findsOneWidget,
    );
    expect(session.packageCalls, 0);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });
}
