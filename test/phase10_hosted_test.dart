import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:apace_isp/core/services/supabase_portal_service.dart';
import 'package:apace_isp/core/services/app_state.dart';
import 'package:apace_isp/core/services/snapshot_repository.dart';
import 'package:apace_isp/core/services/endpoints.dart';
import 'package:apace_isp/core/models/portal_models.dart';

/// Phase 10 hosted integration: the shipped customer app's live-data contract
/// against the real hosted QA tenant. Gated exactly like the Phase 6 hosted
/// test: runs only with --dart-define=PHASE10_HOSTED=true and the QA password
/// in the MYISP_QA_PASSWORD environment variable (never written to disk).
class HostedBinding extends AutomatedTestWidgetsFlutterBinding {
  @override
  bool get overrideHttpClient => false;
}

void main() {
  HostedBinding();
  const hosted = bool.fromEnvironment('PHASE10_HOSTED');
  final password = Platform.environment['MYISP_QA_PASSWORD'] ?? '';
  const slug = 'myisp-qa-test';
  const fixtureCustomer = 'ad219dbf-fb80-42d5-ab8a-284efee99fee';
  const fixturePackage = '856ce571-0a45-4e2c-8831-bb80242154f6';
  const marker = 'PHASE10-QA';

  test(
    'Phase 10 hosted: live customer data, creates, RLS denial, logout clear',
    () async {
      SharedPreferences.setMockInitialValues({});
      final config = jsonDecode(
        await File('config/supabase.public.json').readAsString(),
      ) as Map<String, dynamic>;
      final client = SupabaseClient(
        config['SUPABASE_URL'] as String,
        config['SUPABASE_PUBLISHABLE_KEY'] as String,
        authOptions: const AuthClientOptions(autoRefreshToken: false),
      );
      final api = SupabasePortalService(client);
      final state = AppState(SnapshotRepository(), service: api);
      try {
        // --- Discovery + authentication (existing Flutter auth path) ---
        await state.selectTenant(slug);
        expect(api.tenant?.available, true, reason: 'tenant must resolve');
        await state.authenticate('qa-customer-0@myisp.local', password);
        expect(state.signedIn, true);
        // Feature gate: customer_app plan flag must be enforced & enabled.
        expect(api.features['billing'], true, reason: 'billing feature gate');
        expect(api.features['packages'], true);
        expect(api.features['support_tickets'], true);
        expect(api.features['service_requests'], true);

        // --- A: current customer profile ---
        final profile = await api.profile();
        expect(profile.id, fixtureCustomer);
        expect(profile.name, 'QA TEST Paid Customer');
        expect(profile.accountStatus, isNotEmpty);

        // --- F/E/D: packages, payments, bills (web-portal parity values) ---
        final plans = await api.packages();
        expect(plans.any((p) => p.id == fixturePackage), true);
        final current = await api.currentPackage();
        expect(current.id, fixturePackage);
        expect(current.name, 'QA TEST Basic');
        expect(current.price, 500);

        final bills = await api.bills();
        expect(bills.length, 1, reason: 'fixture has one invoice');
        expect(bills.first.paidAmount, 500);
        expect(bills.first.paid, true, reason: 'invoice fully paid');
        // Newest first (billing_month descending).
        for (var i = 1; i < bills.length; i++) {
          expect(
            !bills[i].date.isAfter(bills[i - 1].date),
            true,
            reason: 'bills must be newest first',
          );
        }

        final payments = await api.payments();
        expect(payments.length, 1);
        expect(payments.first.amount, 500);

        final currentBill = await api.currentBill();
        expect(currentBill.outstanding, 0);
        expect(currentBill.paidAmount, 500);

        // --- C: network/service status (safe cache read) ---
        final dashboard = await state.loadDashboard();
        expect(dashboard.customer.id, fixtureCustomer);
        expect(dashboard.plan.id, fixturePackage);
        expect(dashboard.hasPlan, true);
        expect(dashboard.hasBill, true);
        expect(dashboard.invoices.length, 1);
        expect(dashboard.payments.length, 1);
        // Total due from own bills (server data) — admin-only RPC is not used.
        final totalDue =
            dashboard.bill.outstanding + dashboard.bill.previousDue;
        expect(totalDue, 0, reason: 'fixture account has no due balance');
        // Connection/service status resolves without throwing; unknown when
        // no fresh sync row exists (never fabricated).
        expect(dashboard.connection.status, isNotNull);

        // --- G/H: tickets list + create ---
        final ticketsBefore = await api.tickets();
        final ticketId = await api.createTicket(
          TicketDraft(
            'No Internet',
            '$marker verification ticket',
            'Phase 10 hosted verification ticket. Safe to delete.',
            priority: 'medium',
          ),
        );
        expect(ticketId, isNotEmpty);
        final ticketDetail = await api.ticket(ticketId);
        expect(ticketDetail.ticket.subject, contains(marker));
        final ticketsAfter = await api.tickets();
        expect(
          ticketsAfter.length,
          ticketsBefore.length + 1,
          reason: 'list refreshes with the created ticket',
        );

        // --- I/J: service requests list + create ---
        final requestsBefore = await api.serviceRequests();
        await api.createServiceRequest(
          'Connection Relocation',
          '$marker verification request. Safe to delete.',
        );
        final requestsAfter = await api.serviceRequests();
        expect(requestsAfter.length, requestsBefore.length + 1);
        expect(requestsAfter.first.description, contains(marker));

        // --- STEP 15: RLS negative tests (customer session) ---
        // 1. own profile readable (asserted above).
        // 2-5. foreign rows are invisible across all customer tables.
        expect(
          await client
              .from('customers')
              .select('id')
              .neq('id', fixtureCustomer),
          isEmpty,
          reason: 'no foreign customer rows',
        );
        expect(
          await client
              .from('bills')
              .select('id')
              .neq('customer_id', fixtureCustomer),
          isEmpty,
          reason: 'no foreign bills',
        );
        expect(
          await client
              .from('payments')
              .select('id')
              .neq('customer_id', fixtureCustomer),
          isEmpty,
          reason: 'no foreign payments',
        );
        expect(
          await client
              .from('support_tickets')
              .select('id')
              .neq('customer_id', fixtureCustomer),
          isEmpty,
          reason: 'no foreign tickets',
        );
        expect(
          await client
              .from('service_requests')
              .select('id')
              .neq('customer_id', fixtureCustomer),
          isEmpty,
          reason: 'no foreign requests',
        );
        // 6. unauthenticated reads fail or return nothing.
        final anon = SupabaseClient(
          config['SUPABASE_URL'] as String,
          config['SUPABASE_PUBLISHABLE_KEY'] as String,
          authOptions: const AuthClientOptions(autoRefreshToken: false),
        );
        var anonDenied = false;
        try {
          final rows = await anon.from('customers').select('id').limit(1);
          anonDenied = rows.isEmpty;
        } on PostgrestException {
          anonDenied = true;
        }
        expect(anonDenied, true, reason: 'anonymous read must fail closed');
        await anon.dispose();
        // 7. admin-only action stays forbidden for customers.
        await expectLater(
          client.rpc(
            EndpointDefinitions.customerOutstandingRpc,
            params: {'target': fixtureCustomer},
          ),
          throwsA(isA<PostgrestException>()),
          reason: 'customer_outstanding is admin-only',
        );
        expect(
          await client.from('admin_users').select('id').limit(1),
          isEmpty,
          reason: 'admin table invisible to customers',
        );
        // 8. client-side customer_id manipulation cannot impersonate.
        await expectLater(
          client.from('support_tickets').insert({
            'tenant_id': '00000000-0000-4000-8000-000000000001',
            'customer_id': '00000000-0000-4000-8000-000000000042',
            'subject': 'forged',
            'description': 'must fail',
            'category': 'other',
          }),
          throwsA(isA<PostgrestException>()),
        );
        // 9. no service-role key anywhere in the shipped source/config.
        // Needles are built from parts so this scanner file cannot match itself.
        final serviceRoleNeedle =
            'service'
            '_'
            'role';
        final secretKeyNeedle =
            'sb_'
            'secret_';
        final sourceFiles = <File>[];
        for (final dir in ['lib', 'config', 'test']) {
          Directory(dir)
              .listSync(recursive: true)
              .whereType<File>()
              .where(
                (f) => f.path.endsWith('.dart') || f.path.endsWith('.json'),
              )
              .forEach(sourceFiles.add);
        }
        for (final file in sourceFiles) {
          final text = await file.readAsString();
          expect(
            text.contains(serviceRoleNeedle),
            false,
            reason: '${file.path} leaks a service-role key',
          );
          expect(
            text.contains(secretKeyNeedle),
            false,
            reason: '${file.path} leaks a secret key',
          );
        }
        // 10. feature gate remains enforced (asserted above via features).

        // --- Session lifecycle: logout clears cached private data ---
        await state.logout();
        expect(state.signedIn, false);
        expect(state.dashboard, isNull);
        expect(client.auth.currentSession, isNull);
      } finally {
        await api.signOut().catchError((_) {});
        state.dispose();
        await client.dispose();
      }
    },
    skip: !hosted || password.isEmpty
        ? 'Set --dart-define=PHASE10_HOSTED=true and MYISP_QA_PASSWORD to run hosted QA.'
        : false,
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
