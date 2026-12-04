import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'customer_mutations_test.dart' show customerHarness;
import 'phase6_test.dart' show tenantId;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('staff ticket list is permission-gated and tenant-pinned', () async {
    final h =
        customerHarness(
            role: 'isp_employee',
            permissions: const ['support.view'],
          )
          ..ticketRows = [
            {
              'id': 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
              'subject': 'No internet',
              'description': 'Router is offline',
              'status': 'open',
              'priority': 'high',
              'created_at': '2026-10-20T10:00:00Z',
              'tenant_id': tenantId,
            },
          ];
    await h.login();

    final tickets = await h.api.loadIspSupportTickets();

    expect(tickets.single.subject, 'No internet');
    final request = h.requests.singleWhere(
      (r) => r.url.path.endsWith('/support_tickets'),
    );
    expect(request.method, 'GET');
    expect(request.url.queryParameters['tenant_id'], 'eq.$tenantId');
    expect(
      request.url.queryParameters['select'],
      'id,subject,description,status,priority,created_at',
    );
    expect(request.url.queryParameters['limit'], '100');
    await h.client.dispose();
  });

  test(
    'staff ticket list denies missing permission before ticket query',
    () async {
      final h = customerHarness(
        role: 'isp_employee',
        permissions: const ['customers.view'],
      );
      await h.login();
      final before = h.requests.length;

      await expectLater(
        h.api.loadIspSupportTickets(),
        throwsA(isA<Exception>()),
      );

      expect(
        h.requests
            .skip(before)
            .where((r) => r.url.path.endsWith('/support_tickets')),
        isEmpty,
      );
      await h.client.dispose();
    },
  );

  test(
    'staff ticket detail and messages are pinned to the verified tenant',
    () async {
      const ticketId = 'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
      final h =
          customerHarness(
              role: 'isp_employee',
              permissions: const ['support.view'],
            )
            ..ticketRows = [
              {
                'id': ticketId,
                'subject': 'No internet',
                'description': 'Router is offline',
                'category': 'no_internet',
                'status': 'open',
                'priority': 'high',
                'created_at': '2026-10-20T10:00:00Z',
                'tenant_id': tenantId,
              },
            ];
      await h.login();

      final detail = await h.api.loadIspSupportTicket(ticketId);

      expect(detail.ticket.id, ticketId);
      final ticketRead = h.requests.singleWhere(
        (r) => r.url.path.endsWith('/support_tickets'),
      );
      final messagesRead = h.requests.singleWhere(
        (r) => r.url.path.endsWith('/ticket_messages'),
      );
      for (final request in [ticketRead, messagesRead]) {
        expect(request.method, 'GET');
        expect(request.url.queryParameters['tenant_id'], 'eq.$tenantId');
      }
      expect(ticketRead.url.queryParameters['id'], 'eq.$ticketId');
      expect(messagesRead.url.queryParameters['ticket_id'], 'eq.$ticketId');
      await h.client.dispose();
    },
  );
}
