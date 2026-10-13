import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:apace_isp/core/services/supabase_portal_service.dart';
import 'package:apace_isp/core/services/app_state.dart';
import 'package:apace_isp/core/services/snapshot_repository.dart';
import 'package:apace_isp/core/models/portal_models.dart';
import 'package:apace_isp/core/models/tenant.dart';

class HostedBinding extends AutomatedTestWidgetsFlutterBinding {
  @override
  bool get overrideHttpClient => false;
}

void main() {
  HostedBinding();
  const fixturePath = String.fromEnvironment('PHASE6_FIXTURE');
  test(
    'Hosted normal customer Auth, tenant isolation, modules and session lifecycle',
    () async {
      SharedPreferences.setMockInitialValues({});
      final config = jsonDecode(await File(fixturePath).readAsString()) as Map;
      final fixtures = config['fixtures'] as List;
      final a = fixtures[0] as Map, b = fixtures[1] as Map;
      final client = SupabaseClient(
        config['url'],
        config['key'],
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      );
      final api = SupabasePortalService(client);
      final state = AppState(SnapshotRepository(), service: api);
      try {
        await api.discover(a['slug']);
        expect(api.tenant!.available, true);
        expect(api.tenant!.branding['app_name'], 'Phase 6 Fixture');
        await expectLater(
          api.authenticate(b['email'], b['password']),
          throwsA(anything),
        );
        expect(client.auth.currentSession, isNull);
        await state.selectTenant(a['slug']);
        await state.authenticate(a['email'], a['password']);
        expect(state.signedIn, true);
        expect((await api.profile()).id, a['customer']);
        final bills = await api.bills();
        expect(bills.map((v) => v.id), [a['bill']]);
        expect(
          await client.from('customers').select('id').eq('id', b['customer']),
          isEmpty,
        );
        expect(
          await client.from('bills').select('id').eq('id', b['bill']),
          isEmpty,
        );
        expect(
          await client.from('bills').select('id').eq('id', a['otherBill']),
          isEmpty,
        );
        expect(
          await client.from('bills').select('id').eq('tenant_id', b['tenant']),
          isEmpty,
        );
        await expectLater(
          client.from('support_tickets').insert({
            'tenant_id': b['tenant'],
            'customer_id': b['customer'],
            'subject': 'Forbidden',
            'description': 'Must fail',
            'category': 'other',
          }),
          throwsA(isA<PostgrestException>()),
        );
        final ticket = await api.createTicket(
          const TicketDraft(
            'No Internet',
            'Hosted test',
            'Temporary verification ticket',
            priority: 'high',
          ),
        );
        expect((await api.ticket(ticket)).ticket.priority, 'high');
        await client.from('ticket_messages').insert({
          'tenant_id': a['tenant'],
          'ticket_id': ticket,
          'author_id': a['user'],
          'message': 'Customer follow-up',
        });
        expect(
          (await api.ticket(ticket)).history.single.message,
          'Customer follow-up',
        );
        await api.createServiceRequest(
          'Connection Relocation',
          'Temporary relocation request',
        );
        expect((await api.serviceRequests()).length, 1);
        await api.requestPackageChange(a['package']);
        expect((await api.serviceRequests()).length, 2);
        expect((await api.packages()).single.id, a['package']);
        expect((await api.payments()).single.amount, 25.10);
        expect((await api.currentBill()).outstanding, 100.25);
        expect((await api.maintenance()).single.emergency, true);
        expect((await api.offers()).single.title, 'Fixture offer');
        final notices = await api.notifications();
        expect(notices.single.read, false);
        await api.markRead(notices.single.id);
        expect((await api.notifications()).single.read, true);
        await api.markAllRead();
        await expectLater(
          client
              .from('notification_recipients')
              .update({'customer_id': a['otherCustomer']})
              .eq('id', notices.single.id),
          throwsA(isA<PostgrestException>()),
        );
        final dashboard = await state.loadDashboard();
        expect(dashboard.customer.id, a['customer']);
        expect(dashboard.connection.pppoeUsername, 'fixture-user');
        final restored = SupabasePortalService(client);
        expect(await restored.restore(), true);
        await client.auth.refreshSession();
        expect((await restored.profile()).id, a['customer']);
        await state.logout();
        expect(state.signedIn, false);
        expect(state.dashboard, isNull);
        expect(client.auth.currentSession, isNull);
        await state.changeIsp();
        expect(api.tenant, isNull);
        expect(
          (await SharedPreferences.getInstance()).getString(
            SupabasePortalService.cacheKey,
          ),
          isNull,
        );
        for (final f in fixtures.skip(2)) {
          await api.discover(f['slug']);
          expect(api.tenant!.available, false);
          await expectLater(
            api.authenticate(f['email'], f['password']),
            throwsA(isA<PortalFailure>()),
          );
        }
        await api.discover(b['slug']);
        await api.authenticate(b['email'], b['password']);
        expect(api.features['billing'], false);
        await expectLater(api.bills(), throwsA(isA<PortalFailure>()));
        await expectLater(
          api.discover('nonexistent-phase6-fixture'),
          throwsA(isA<PortalFailure>()),
        );
      } finally {
        await api.signOut();
        state.dispose();
        await client.dispose();
      }
    },
    skip: fixturePath.isEmpty,
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
