// Phase 43 — LOCAL auth contract test (host VM, real network, real SDK).
//
// This is NOT a device test: it runs on the Dart VM with `flutter test`. It
// exercises the production `SupabasePortalService` against the isolated
// phase39 Supabase stack over loopback, using a synthetic *.local customer
// fixture. Nothing hosted or production is contacted.
//
// Device-only items (cleartext policy, Keystore/backup, deep links, real UI
// rendering) are NOT covered here and are reported as BLOCKED in
// docs/phase43/FLUTTER_AUTH_INTEGRATION_QA.md.
//
// Run via tools/phase43/flutter-local-contract.mjs, which creates and removes
// the fixture and passes every value with --dart-define.
import 'dart:convert';
import 'dart:io';

import 'package:apace_isp/core/models/user_context.dart';
import 'package:apace_isp/core/services/supabase_portal_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const url = String.fromEnvironment('P43_SUPABASE_URL');
const anonKey = String.fromEnvironment('P43_SUPABASE_ANON_KEY');
const mailpit = String.fromEnvironment('P43_MAILPIT_URL');
const email = String.fromEnvironment('P43_CUSTOMER_EMAIL');
const password = String.fromEnvironment('P43_CUSTOMER_PASSWORD');
const tenantCode = String.fromEnvironment('P43_TENANT_CODE');
const otherTenant = String.fromEnvironment('P43_OTHER_TENANT');
// Off by default so `flutter test` stays offline and deterministic; the Phase 43
// runner enables it against the isolated local stack.
const localStaging = bool.fromEnvironment('P43_LOCAL_STAGING');

void main() {
  // No TestWidgetsFlutterBinding: its HttpOverrides answer every request with
  // 400. This suite needs the real socket to the local stack.
  HttpOverrides.global = null;

  test(
    'local Auth contract: discovery, admission, refresh, boundaries',
    () async {
      expect(url, isNotEmpty, reason: 'P43_SUPABASE_URL must be provided');
      expect(
        anonKey,
        isNotEmpty,
        reason: 'P43_SUPABASE_ANON_KEY must be provided',
      );

      SharedPreferences.setMockInitialValues({});
      // Implicit flow: a bare SupabaseClient has no PKCE asyncStorage (the app
      // gets one from supabase_flutter.initialize). The production app uses PKCE;
      // this suite only needs the real endpoint behaviour.
      final client = SupabaseClient(
        url,
        anonKey,
        authOptions: const AuthClientOptions(
          authFlowType: AuthFlowType.implicit,
        ),
      );
      final service = SupabasePortalService(client);

      // 1. Public discovery works before any session exists.
      await service.discover(tenantCode);
      expect(
        service.tenant,
        isNotNull,
        reason: 'lookup_public_tenant returned nothing',
      );
      expect(service.tenant!.available, isTrue);
      expect(client.auth.currentSession, isNull);

      // 2. Wrong password is rejected and leaves no session.
      await expectLater(
        service.authenticate(email, 'Definitely-Not-The-Password-1'),
        throwsA(anything),
      );
      expect(client.auth.currentSession, isNull);
      expect(service.userContext, isNull);

      // 3. Correct credentials admit the customer through backend RPCs, not UI.
      await service.authenticate(email, password);
      final context = service.userContext;
      expect(context, isNotNull);
      expect(context!.role, AppRole.customer);
      expect(context.tenantId, isNotNull);
      expect(context.customerId, isNotNull);
      expect(client.auth.currentSession, isNotNull);
      final firstToken = client.auth.currentSession!.accessToken;

      // 4. Session restore + token refresh on the live endpoint.
      final restored = await service.restore();
      expect(
        restored,
        isTrue,
        reason: 'restore() rejected a valid cached session',
      );
      await client.auth.refreshSession();
      final refreshed = client.auth.currentSession!.accessToken;
      expect(
        refreshed,
        isNot(firstToken),
        reason: 'refresh did not issue a new token',
      );
      expect(client.auth.currentSession!.isExpired, isFalse);

      // 5. Backend authorization does not depend on UI role hiding: a customer
      //    session must be refused a staff-only write by the database itself.
      Object? writeError;
      try {
        await client.from('customers').insert({
          'tenant_id': context.tenantId,
          'user_id': context.userId,
          'name': 'Phase 43 forbidden insert',
          'email': 'phase43-forbidden@phase39.local',
          'status': 'active',
        });
      } catch (error) {
        writeError = error;
      }
      expect(
        writeError,
        isNotNull,
        reason: 'a customer was allowed to insert a customer row',
      );
      expect(
        writeError,
        isA<PostgrestException>(),
        reason: 'the database, not the UI, must refuse the write',
      );

      // 6. An unauthenticated client gets nothing from tenant-scoped RPCs/REST.
      final anon = SupabaseClient(url, anonKey);
      var anonLeak = false;
      try {
        final rows = await anon.from('customers').select('id').limit(5);
        anonLeak = (rows as List).isNotEmpty;
      } catch (_) {
        anonLeak = false;
      }
      expect(anonLeak, isFalse, reason: 'anonymous client read customer rows');

      // 7. Password recovery sends real mail into the local capture sink.
      await service.resetPassword(email);
      var delivered = false;
      for (var attempt = 0; attempt < 20 && !delivered; attempt++) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
        final response = await http.get(
          Uri.parse('$mailpit/api/v1/messages?limit=30'),
        );
        if (response.statusCode != 200) continue;
        final body = jsonDecode(response.body) as Map<String, dynamic>;
        delivered = (body['messages'] as List).any(
          (message) => ((message['To'] as List?) ?? []).any(
            (to) => '${to['Address']}'.toLowerCase() == email.toLowerCase(),
          ),
        );
      }
      expect(
        delivered,
        isTrue,
        reason: 'no recovery mail reached the local sink',
      );

      // 8. Tenant switch boundary: a tenant the account does not belong to fails
      //    closed even with valid credentials.
      await service.discover(otherTenant);
      await expectLater(
        service.authenticate(email, password),
        throwsA(anything),
      );
      expect(
        client.auth.currentSession,
        isNull,
        reason: 'mismatched tenant left a session',
      );
      expect(service.userContext, isNull);

      // 9. Explicit sign-out clears both the session and the resolved context.
      await service.signOut();
      expect(client.auth.currentSession, isNull);
      expect(service.userContext, isNull);
    },
    skip: localStaging
        ? false
        : 'requires the isolated local stack (P43_LOCAL_STAGING=true)',
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
