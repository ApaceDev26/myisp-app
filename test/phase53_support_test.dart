import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:apace_isp/core/models/models.dart';
import 'package:apace_isp/core/models/portal_models.dart';
import 'package:apace_isp/core/models/tenant.dart';
import 'package:apace_isp/core/models/user_context.dart';
import 'package:apace_isp/core/services/app_state.dart';
import 'package:apace_isp/core/services/portal_service.dart';
import 'package:apace_isp/core/services/snapshot_repository.dart';
import 'package:apace_isp/core/services/tenant_session.dart';
import 'package:apace_isp/navigation/route_guard.dart';

class SupportSession extends UnconnectedPortalService implements TenantSession {
  SupportSession(this.context, {this.ticketRows = const [], this.detail});

  final UserContext context;
  final List<SupportTicket> ticketRows;
  final TicketDetail? detail;
  int listCalls = 0;
  final requestedIds = <String>[];

  @override
  TenantConfig? get tenant =>
      TenantConfig({'reference': 'isp-test', 'status': 'available'});
  @override
  Map<String, dynamic> get platformBranding => const {};
  @override
  Map<String, bool> get features => const {'support_tickets': true};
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
  Future<List<SupportTicket>> loadIspSupportTickets() async {
    listCalls++;
    return ticketRows;
  }

  @override
  Future<TicketDetail> loadIspSupportTicket(String ticketId) async {
    requestedIds.add(ticketId);
    return detail!;
  }
}

UserContext staffContext({
  List<String> permissions = const ['support.view'],
  Map<String, bool> features = const {'support_tickets': true},
}) => UserContext.resolve(
  rawRole: 'isp_employee',
  userId: 'staff-1',
  tenantId: 'tenant-1',
  rawPermissions: permissions,
  features: features,
);

void main() {
  testWidgets('support inbox lists and filters tenant staff tickets', (
    tester,
  ) async {
    final session = SupportSession(
      staffContext(),
      ticketRows: [
        SupportTicket(
          'ticket-1',
          'No internet',
          'Router is offline',
          'open',
          DateTime(2026, 10, 20),
        ),
        SupportTicket(
          'ticket-2',
          'Slow speed',
          'Speed is low',
          'resolved',
          DateTime(2026, 10, 21),
        ),
      ],
    );
    final state = AppState(SnapshotRepository(), service: session);
    await tester.pumpWidget(
      AppScope(
        state: state,
        child: const MaterialApp(home: GuardedModule(itemId: 'tenant.support')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('No internet'), findsOneWidget);
    expect(find.text('Slow speed'), findsOneWidget);
    expect(session.listCalls, 1);
    await tester.enterText(find.byType(TextField), 'slow');
    await tester.pumpAndSettle();
    expect(find.text('Slow speed'), findsOneWidget);
    expect(find.text('No internet'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('ticket details load by selected ticket id and show timeline', (
    tester,
  ) async {
    const selectedId = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
    final session = SupportSession(
      staffContext(),
      ticketRows: [
        SupportTicket(
          selectedId,
          'No internet',
          'Router is offline',
          'open',
          DateTime(2026, 10, 20),
        ),
      ],
      detail: TicketDetail(
        SupportTicket(
          selectedId,
          'No internet',
          'Router is offline',
          'open',
          DateTime(2026, 10, 20),
        ),
        category: 'No Internet',
        history: [
          TicketEvent(
            DateTime(2026, 10, 20),
            'We are checking your line.',
            author: 'ISP staff',
          ),
        ],
      ),
    );
    final state = AppState(SnapshotRepository(), service: session);
    await tester.pumpWidget(
      AppScope(
        state: state,
        child: const MaterialApp(home: GuardedModule(itemId: 'tenant.support')),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('No internet'));
    await tester.pumpAndSettle();
    expect(session.requestedIds, [selectedId]);
    expect(find.text('We are checking your line.'), findsOneWidget);
    expect(
      find.text(
        'Replies and ticket changes are managed in the ISP web workspace.',
      ),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });

  testWidgets('support route denies missing permission and disabled feature', (
    tester,
  ) async {
    for (final context in [
      staffContext(permissions: const ['customers.view']),
      staffContext(features: const {'support_tickets': false}),
    ]) {
      final session = SupportSession(context);
      final state = AppState(SnapshotRepository(), service: session);
      await tester.pumpWidget(
        AppScope(
          state: state,
          child: const MaterialApp(
            home: GuardedModule(itemId: 'tenant.support'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(session.listCalls, 0);
      await tester.pumpWidget(const SizedBox());
      state.dispose();
    }
  });
}
