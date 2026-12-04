import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:apace_isp/core/models/isp_customer_mutations.dart';
import 'package:apace_isp/core/models/isp_customers.dart';
import 'package:apace_isp/core/models/models.dart';
import 'package:apace_isp/core/models/tenant.dart';
import 'package:apace_isp/core/models/user_context.dart';
import 'package:apace_isp/core/services/app_state.dart';
import 'package:apace_isp/core/services/portal_service.dart';
import 'package:apace_isp/core/services/snapshot_repository.dart';
import 'package:apace_isp/core/services/tenant_session.dart';
import 'package:apace_isp/features/customers/customer_detail_screen.dart';
import 'package:apace_isp/features/customers/customer_form_screen.dart';
import 'package:apace_isp/features/customers/customers_screen.dart';

// Shared fixtures: the mock Supabase harness (phase-6, now Phase-12
// customer-mutation aware), the customer row/detail helpers, and the
// constructed context builders + hosts (navigation/customers). No production
// credentials anywhere.
import 'customers_module_test.dart' show customerRow, samplePage, screenHost;
import 'navigation_test.dart';
import 'phase6_test.dart';

// ---------------------------------------------------------------------------
// Service-level fixtures (real SupabasePortalService against the mock HTTP
// harness, so the actual typed-envelope flow is exercised end to end).
// ---------------------------------------------------------------------------

Harness customerHarness({
  String role = 'isp_admin',
  List<String>? permissions,
  Map<String, bool>? features,
}) {
  final h = Harness()
    ..role = role
    ..customerRows = [
      customerRow(
        c1Uuid,
        name: 'Alice Rahman',
        status: 'active',
        phone: '01711000111',
        packageId: 'pkg-1',
      ),
    ]
    ..packageRows = [
      {
        'id': 'pkg-1',
        'name': 'Starter 10',
        'monthly_price': 500,
        'tenant_id': tenantId,
      },
      {
        'id': 'pkg-2',
        'name': 'Pro 50',
        'monthly_price': 900,
        'tenant_id': tenantId,
      },
    ];
  if (permissions != null) h.permissions = permissions;
  if (features != null) h.featureFlags.addAll(features);
  return h;
}

/// Fixture customer id: uuid-shaped because the real service fails closed on
/// malformed ids before any request (mirrors the `customers.id` uuid column).
const c1Uuid = '11111111-1111-4111-8111-111111111111';

const validDraft = CustomerMutationDraft(
  name: 'New Customer',
  phone: '01711000222',
  email: 'new@example.test',
  area: 'Mirpur',
  packageId: 'pkg-2',
  billingDay: 5,
  monthlyFee: 750,
  notes: 'Phase 12',
);

/// Every customer-mutation RPC the flow may issue — the security-critical
/// set that must contain EXACTLY ONE entry per attempt (and nothing at all
/// before any client-side rejection).
List<http.Request> mutationRpcCalls(Harness h) => [
  for (final r in h.requests)
    if (r.method == 'POST' &&
        (r.url.path.endsWith('/create_tenant_customer') ||
            r.url.path.endsWith('/update_tenant_customer') ||
            r.url.path.endsWith('/set_customer_service_status')))
      r,
];

Map<String, dynamic> bodyOf(http.Request request) =>
    jsonDecode(request.body) as Map<String, dynamic>;

// ---------------------------------------------------------------------------
// Widget-level fixtures (no HTTP at all: a scripted session stub).
// ---------------------------------------------------------------------------

/// Session stub serving the customer-mutation contract with scripted
/// results — counts every load and every mutation attempt, so tests can
/// prove both "canonical refresh happened" and "denied flows issued ZERO
/// requests".
class FakeMutationSession extends UnconnectedPortalService
    implements TenantSession {
  FakeMutationSession({
    UserContext? context,
    this.result,
    this.detail,
    this.packagePlans,
  }) : _context =
           context ??
           UserContext.resolve(
             rawRole: 'isp_admin',
             userId: 'user-1',
             tenantId: 'tenant-1',
           );

  final UserContext? _context;

  /// Result served by every mutation call (default: canned success).
  CustomerMutationResult? result;
  IspCustomerDetail? detail;

  /// Package list served by [loadIspPackages] (name avoids clashing with the
  /// inherited `UnconnectedPortalService.packages()` method).
  List<Plan>? packagePlans;

  int listLoads = 0;
  int detailLoads = 0;
  int packageLoads = 0;
  final mutations = <String>[];
  final drafts = <CustomerMutationDraft>[];
  final mutatedIds = <String>[];
  final statuses = <String>[];

  @override
  UserContext? get userContext => _context;
  @override
  TenantConfig? get tenant => null;
  @override
  Map<String, dynamic> get platformBranding => const {'app_name': 'Fixture'};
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

  CustomerMutationResult get _defaultResult => const CustomerMutationResult(
    state: CustomerMutationState.success,
    message: 'Customer created successfully.',
    customerId: '99999999-4444-4844-8444-000000000001',
    customerName: 'New Customer',
  );

  @override
  Future<IspCustomerPage> loadIspCustomers(IspCustomerQuery query) {
    listLoads++;
    return Future<IspCustomerPage>.value(samplePage());
  }

  @override
  Future<IspCustomerDetail> loadIspCustomerDetail(String customerId) {
    detailLoads++;
    final loaded = detail;
    if (loaded == null) {
      return Future<IspCustomerDetail>.error(const ServiceUnavailable());
    }
    return Future<IspCustomerDetail>.value(loaded);
  }

  @override
  Future<List<Plan>> loadIspPackages() {
    packageLoads++;
    return Future<List<Plan>>.value(packagePlans ?? const []);
  }

  @override
  Future<CustomerMutationResult> createCustomer(CustomerMutationDraft draft) {
    mutations.add('create');
    drafts.add(draft);
    return Future<CustomerMutationResult>.value(result ?? _defaultResult);
  }

  @override
  Future<CustomerMutationResult> updateCustomer(
    String customerId,
    CustomerMutationDraft draft,
  ) {
    mutations.add('update');
    mutatedIds.add(customerId);
    drafts.add(draft);
    return Future<CustomerMutationResult>.value(result ?? _defaultResult);
  }

  @override
  Future<CustomerMutationResult> setCustomerStatus(
    String customerId,
    String status,
  ) {
    mutations.add('status');
    mutatedIds.add(customerId);
    statuses.add(status);
    return Future<CustomerMutationResult>.value(
      result ??
          const CustomerMutationResult(
            state: CustomerMutationState.success,
            message: 'Service status updated.',
          ),
    );
  }
}

IspCustomerDetail extendedDetail({String status = 'active'}) =>
    IspCustomerDetail(
      id: 'c-1',
      name: 'Md. Abdul Rahman',
      status: status,
      phone: '01711000111',
      email: 'alice@example.test',
      address: 'House 12, Road 4',
      area: 'Mirpur DOHS',
      joinedAt: DateTime(2025, 1, 15),
      expiry: DateTime(2026, 12, 31),
      connectionDate: DateTime(2026, 1, 10),
      package: const Plan('Starter 10', 10, 5, 500, id: 'pkg-1'),
      billingDay: 5,
      monthlyFee: 750,
      notes: 'VIP customer — keep the line prioritized.',
      outstandingDue: 60,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  // -------------------------------------------------------------------------
  // A. Validation rules: the client ladder that mirrors the SQL ladder.
  // -------------------------------------------------------------------------
  group('rules', () {
    test('1. name and phone are required and length-bounded', () {
      expect(CustomerMutationRules.nameError(''), isNotNull);
      expect(CustomerMutationRules.nameError('   '), isNotNull);
      expect(CustomerMutationRules.nameError('x' * 201), isNotNull);
      expect(CustomerMutationRules.nameError('Alice Rahman'), isNull);
      expect(CustomerMutationRules.phoneError(''), isNotNull);
      expect(CustomerMutationRules.phoneError('x' * 51), isNotNull);
      expect(CustomerMutationRules.phoneError('01711000111'), isNull);
    });

    test('2. optional email, billing day and monthly fee', () {
      expect(CustomerMutationRules.emailError(''), isNull);
      expect(CustomerMutationRules.emailError('   '), isNull);
      expect(CustomerMutationRules.emailError('not-an-email'), isNotNull);
      expect(CustomerMutationRules.emailError('a@b'), isNotNull);
      expect(
        CustomerMutationRules.emailError('${'a' * 310}@example.com'),
        isNotNull,
      );
      expect(CustomerMutationRules.emailError('alice@example.test'), isNull);
      expect(CustomerMutationRules.billingDayError(''), isNull);
      expect(CustomerMutationRules.billingDayError('5'), isNull);
      expect(CustomerMutationRules.billingDayError('0'), isNotNull);
      expect(CustomerMutationRules.billingDayError('29'), isNotNull);
      expect(CustomerMutationRules.billingDayError('1.5'), isNotNull);
      expect(CustomerMutationRules.billingDayError('abc'), isNotNull);
      expect(CustomerMutationRules.monthlyFeeError(''), isNull);
      expect(CustomerMutationRules.monthlyFeeError('750'), isNull);
      expect(CustomerMutationRules.monthlyFeeError('-1'), isNotNull);
      expect(CustomerMutationRules.monthlyFeeError('100000001'), isNotNull);
      expect(CustomerMutationRules.monthlyFeeError('abc'), isNotNull);
    });

    test('3. free-text bounds, uuid shape and the status vocabulary', () {
      expect(CustomerMutationRules.addressError('x' * 501), isNotNull);
      expect(CustomerMutationRules.addressError('x' * 500), isNull);
      expect(CustomerMutationRules.areaError('x' * 201), isNotNull);
      expect(CustomerMutationRules.areaError('Mirpur'), isNull);
      expect(CustomerMutationRules.notesError('x' * 5001), isNotNull);
      expect(CustomerMutationRules.notesError('ok'), isNull);
      expect(CustomerMutationRules.isUuid('c1'), isFalse);
      expect(CustomerMutationRules.isUuid('not-a-uuid'), isFalse);
      expect(
        CustomerMutationRules.isUuid('22222222-2222-4222-8222-222222222222'),
        isTrue,
      );
      for (final status in IspCustomerStatus.serviceStatuses) {
        expect(CustomerMutationRules.isServiceStatus(status), isTrue);
      }
      expect(CustomerMutationRules.isServiceStatus('connected'), isFalse);
      expect(CustomerMutationRules.isServiceStatus(''), isFalse);
      // The legal vocabulary never grows: exactly the six backend values.
      expect(IspCustomerStatus.serviceStatuses, hasLength(6));
    });
  });

  // -------------------------------------------------------------------------
  // B. Draft sanitization, validation and detail pre-population.
  // -------------------------------------------------------------------------
  group('draft', () {
    test('4. sanitized() trims, empties and lowercases', () {
      const draft = CustomerMutationDraft(
        name: '  Alice  ',
        phone: ' 01711  ',
        email: '  a@b.test  ',
        address: '   ',
        area: ' Mirpur ',
        notes: '  ',
        status: ' Active ',
        packageId: '  pkg-1  ',
      );
      final normalized = draft.sanitized();
      expect(normalized.name, 'Alice');
      expect(normalized.phone, '01711');
      expect(normalized.email, 'a@b.test');
      expect(normalized.address, isNull);
      expect(normalized.area, 'Mirpur');
      expect(normalized.notes, isNull);
      expect(normalized.status, 'active');
      expect(normalized.packageId, 'pkg-1');
      expect(normalized.validate(), isNull);
    });

    test('5. validate() mirrors the backend ladder, status last', () {
      expect(
        const CustomerMutationDraft(name: '', phone: '017').validate(),
        isNotNull,
      );
      expect(
        const CustomerMutationDraft(name: 'A', phone: '').validate(),
        isNotNull,
      );
      expect(
        const CustomerMutationDraft(
          name: 'A',
          phone: '017',
          email: 'nope',
        ).validate(),
        isNotNull,
      );
      expect(
        const CustomerMutationDraft(
          name: 'A',
          phone: '017',
          billingDay: 29,
        ).validate(),
        isNotNull,
      );
      expect(
        const CustomerMutationDraft(
          name: 'A',
          phone: '017',
          status: 'connected',
        ).validate(),
        'Unknown service status.',
      );
      expect(
        const CustomerMutationDraft(
          name: 'A',
          phone: '017',
          status: 'suspended',
        ).validate(),
        isNull,
      );
    });

    test('6. fromDetail() pre-populates every editable field', () {
      final draft = CustomerMutationDraft.fromDetail(extendedDetail());
      expect(draft.name, 'Md. Abdul Rahman');
      expect(draft.phone, '01711000111');
      expect(draft.email, 'alice@example.test');
      expect(draft.address, 'House 12, Road 4');
      expect(draft.area, 'Mirpur DOHS');
      expect(draft.packageId, 'pkg-1');
      expect(draft.expiryDate, DateTime(2026, 12, 31));
      expect(draft.connectionDate, DateTime(2026, 1, 10));
      expect(draft.billingDay, 5);
      expect(draft.monthlyFee, 750);
      expect(draft.notes, 'VIP customer — keep the line prioritized.');
      // Status is NEVER part of an edit draft — the edit mutation has no
      // status parameter at all.
      expect(draft.status, isNull);
    });
  });

  // -------------------------------------------------------------------------
  // C. UI-gate access and result semantics.
  // -------------------------------------------------------------------------
  group('access', () {
    test('7. owner admitted, staff need the explicit grant', () {
      expect(CustomerMutationAccess.canCreate(ispAdminContext()), isTrue);
      expect(CustomerMutationAccess.canEdit(ispAdminContext()), isTrue);
      expect(CustomerMutationAccess.canChangeStatus(ispAdminContext()), isTrue);
      // Staff with NO explicit grant: denied (production tenant_context
      // supplies no permissions payload — deny-all, documented report H).
      final bareStaff = ispStaffContext(permissions: const []);
      expect(CustomerMutationAccess.canCreate(bareStaff), isFalse);
      expect(CustomerMutationAccess.canEdit(bareStaff), isFalse);
      expect(CustomerMutationAccess.canChangeStatus(bareStaff), isFalse);
      // Staff WITH the matching grant: admitted per action.
      final createStaff = ispStaffContext(
        permissions: const ['customers.view', 'customers.create'],
      );
      expect(CustomerMutationAccess.canCreate(createStaff), isTrue);
      expect(CustomerMutationAccess.canEdit(createStaff), isFalse);
      expect(CustomerMutationAccess.canChangeStatus(createStaff), isFalse);
      // Customers, unresolved contexts and missing tenants are denied.
      expect(CustomerMutationAccess.canCreate(customerContext()), isFalse);
      expect(CustomerMutationAccess.canCreate(null), isFalse);
      expect(
        CustomerMutationAccess.canCreate(
          UserContext.unresolved(reason: 'missing_user_id'),
        ),
        isFalse,
      );
      expect(
        CustomerMutationAccess.canCreate(
          UserContext.resolve(rawRole: 'isp_admin', userId: 'user-1'),
        ),
        isFalse, // no tenant
      );
      // Feature off → every action denied even for the owner.
      final featureOff = ispAdminContext(
        features: Map<String, bool>.from(allFeatures)..['customers'] = false,
      );
      expect(CustomerMutationAccess.canCreate(featureOff), isFalse);
      expect(CustomerMutationAccess.canEdit(featureOff), isFalse);
      expect(CustomerMutationAccess.canChangeStatus(featureOff), isFalse);
    });

    test('8. only outcomes that may have written affect caches', () {
      const success = CustomerMutationResult(
        state: CustomerMutationState.success,
        message: 'ok',
      );
      const denied = CustomerMutationResult(
        state: CustomerMutationState.permissionDenied,
        message: 'no',
      );
      const invalidPackage = CustomerMutationResult(
        state: CustomerMutationState.invalidPackage,
        message: 'no',
      );
      const backend = CustomerMutationResult(
        state: CustomerMutationState.backendError,
        message: 'unsure',
      );
      expect(success.affectsCustomerState, isTrue);
      expect(denied.affectsCustomerState, isFalse);
      expect(invalidPackage.affectsCustomerState, isFalse);
      // The client cannot PROVE a timed-out write didn't land — caches must
      // drop so a stale row never survives an uncertain outcome.
      expect(backend.affectsCustomerState, isFalse);
      expect(success.isSuccess, isTrue);
      expect(denied.isSuccess, isFalse);
    });
  });

  // -------------------------------------------------------------------------
  // D. Service contract against the mock backend.
  // -------------------------------------------------------------------------
  group('service', () {
    test(
      '9. create success: one RPC, canonical row, no tenant in payload',
      () async {
        final h = customerHarness();
        await h.login();
        final result = await h.api.createCustomer(validDraft);
        expect(result.isSuccess, isTrue);
        expect(result.state, CustomerMutationState.success);
        expect(result.message, 'Customer created successfully.');
        expect(result.customerId, isNotNull);
        expect(result.customerName, 'New Customer');
        expect(mutationRpcCalls(h), hasLength(1));
        expect(h.customerRows, hasLength(2));
        final written = h.customerRows.last;
        expect(written['name'], 'New Customer');
        expect(written['status'], 'pending'); // omitted status → default
        expect(written['package_id'], 'pkg-2');
        expect(written['billing_day'], 5);
        expect(written['monthly_fee'], 750);
        expect(written['tenant_id'], tenantId);
        // The tenant id NEVER travels: the server resolves it from membership.
        final sent = bodyOf(mutationRpcCalls(h).single);
        expect(sent.containsKey('tenant_id'), isFalse);
        expect(sent.containsKey('p_tenant_id'), isFalse);
        expect(sent['p_name'], 'New Customer');
        await h.client.dispose();
      },
    );

    test(
      '10. malformed draft fails closed with ZERO backend requests',
      () async {
        final h = customerHarness();
        await h.login();
        final requestsBefore = h.requests.length;
        final result = await h.api.createCustomer(
          const CustomerMutationDraft(name: '   ', phone: '01711000222'),
        );
        expect(result.state, CustomerMutationState.validationFailed);
        expect(result.message, isNotEmpty);
        expect(mutationRpcCalls(h), isEmpty);
        expect(h.requests, hasLength(requestsBefore));
        expect(h.customerRows, hasLength(1)); // unchanged
        await h.client.dispose();
      },
    );

    test(
      '11. staff permission: denied without the grant, applied with it',
      () async {
        final denied = customerHarness(
          role: 'isp_employee',
          permissions: const ['customers.view'],
        );
        await denied.login();
        final deniedResult = await denied.api.createCustomer(validDraft);
        expect(deniedResult.state, CustomerMutationState.permissionDenied);
        expect(mutationRpcCalls(denied), isEmpty);
        expect(denied.customerRows, hasLength(1));
        await denied.client.dispose();

        final allowed = customerHarness(
          role: 'isp_employee',
          permissions: const ['customers.view', 'customers.create'],
        );
        await allowed.login();
        final allowedResult = await allowed.api.createCustomer(validDraft);
        expect(allowedResult.isSuccess, isTrue);
        expect(mutationRpcCalls(allowed), hasLength(1));
        expect(allowed.customerRows, hasLength(2));
        await allowed.client.dispose();
      },
    );

    test('12. customers feature off fails closed before any request', () async {
      final h = customerHarness(features: {'customers': false});
      await h.login();
      final result = await h.api.createCustomer(validDraft);
      expect(result.state, CustomerMutationState.featureDisabled);
      expect(result.message, 'This feature is unavailable for your ISP.');
      expect(mutationRpcCalls(h), isEmpty);
      await h.client.dispose();
    });

    test('13. every typed envelope code maps to its state', () async {
      const codes = <String, CustomerMutationState>{
        'permission_denied': CustomerMutationState.permissionDenied,
        'feature_disabled': CustomerMutationState.featureDisabled,
        'restricted': CustomerMutationState.restricted,
        'invalid_package': CustomerMutationState.invalidPackage,
        'invalid_status': CustomerMutationState.invalidStatus,
        'limit_reached': CustomerMutationState.limitReached,
        'not_found': CustomerMutationState.customerNotFound,
        'duplicate': CustomerMutationState.duplicateCustomer,
        'validation_failed': CustomerMutationState.validationFailed,
        'backend_error': CustomerMutationState.backendError,
        'nonsense_code': CustomerMutationState.backendError,
      };
      for (final entry in codes.entries) {
        final h = customerHarness();
        await h.login();
        h.customerMutationForceCode = entry.key;
        final result = await h.api.createCustomer(validDraft);
        expect(result.state, entry.value, reason: 'code ${entry.key}');
        expect(result.isSuccess, isFalse);
        expect(result.message, isNotEmpty);
        // A refused code never writes.
        expect(h.customerRows, hasLength(1));
        await h.client.dispose();
      }
      // ok=true with an unknown code still resolves as success.
      final h = customerHarness();
      await h.login();
      h.customerMutationForceCode = 'applied';
      final okResult = await h.api.createCustomer(validDraft);
      expect(okResult.isSuccess, isTrue);
      await h.client.dispose();
    });

    test(
      '14. transport failures map SQLSTATE + message to typed states',
      () async {
        Future<CustomerMutationState> failure(
          String code,
          String message,
        ) async {
          final h = customerHarness();
          await h.login();
          h.customerMutationError = code;
          h.customerMutationErrorMessage = message;
          final result = await h.api.createCustomer(validDraft);
          await h.client.dispose();
          expect(mutationRpcCalls(h), hasLength(1)); // reached the RPC
          expect(h.customerRows, hasLength(1)); // nothing written
          return result.state;
        }

        expect(
          await failure('42501', 'Authentication required'),
          CustomerMutationState.unauthorized,
        );
        expect(
          await failure('42501', 'No active ISP membership'),
          CustomerMutationState.tenantMismatch,
        );
        expect(
          await failure('42501', 'Forbidden'),
          CustomerMutationState.permissionDenied,
        );
        expect(
          await failure('XX000', 'unexpected error while writing'),
          CustomerMutationState.backendError,
        );
      },
    );

    test(
      '15. update success: profile replaced, immutable columns intact',
      () async {
        final h = customerHarness();
        await h.login();
        final before = Map<String, dynamic>.from(h.customerRows.single);
        final result = await h.api.updateCustomer(
          c1Uuid,
          const CustomerMutationDraft(
            name: '  Alice Updated  ',
            phone: '01799999999',
            area: 'Badda',
            packageId: 'pkg-2',
            billingDay: 10,
            monthlyFee: 850,
            notes: 'edited',
          ),
        );
        expect(result.isSuccess, isTrue);
        expect(result.customerId, c1Uuid);
        expect(mutationRpcCalls(h), hasLength(1));
        expect(h.customerRows, hasLength(1)); // no row added
        final after = h.customerRows.single;
        expect(after['name'], 'Alice Updated'); // trimmed
        expect(after['phone'], '01799999999');
        expect(after['area'], 'Badda');
        expect(after['package_id'], 'pkg-2');
        expect(after['billing_day'], 10);
        expect(after['monthly_fee'], 850);
        // Immutable columns never move through the edit mutation.
        expect(after['status'], before['status']);
        expect(after['tenant_id'], before['tenant_id']);
        expect(after['created_at'], before['created_at']);
        expect(after['user_id'], before['user_id']);
        // The edit payload carries NO status parameter — status changes only
        // through set_customer_service_status.
        final sent = bodyOf(mutationRpcCalls(h).last);
        expect(sent.containsKey('p_status'), isFalse);
        expect(sent['p_customer_id'], c1Uuid);
        await h.client.dispose();
      },
    );

    test('16. update unknown/cross-tenant id → not_found; malformed id fails locally', () async {
      final h = customerHarness();
      await h.login();
      final unknown = await h.api.updateCustomer(
        '99999999-9999-4999-8999-999999999999',
        const CustomerMutationDraft(name: 'X', phone: '017'),
      );
      expect(unknown.state, CustomerMutationState.customerNotFound);
      expect(unknown.customerId, isNull);
      expect(h.customerRows.single['name'], 'Alice Rahman'); // untouched
      final before = mutationRpcCalls(h).length;
      final malformed = await h.api.updateCustomer(
        'not-a-uuid',
        const CustomerMutationDraft(name: 'X', phone: '017'),
      );
      expect(malformed.state, CustomerMutationState.validationFailed);
      expect(mutationRpcCalls(h), hasLength(before)); // no extra request
      await h.client.dispose();
    });

    test('17. unknown package → typed invalid_package, no write', () async {
      final h = customerHarness();
      await h.login();
      final result = await h.api.updateCustomer(
        c1Uuid,
        const CustomerMutationDraft(
          name: 'Alice',
          phone: '01711000111',
          packageId: '99999999-9999-4999-8999-888888888888',
        ),
      );
      expect(result.state, CustomerMutationState.invalidPackage);
      expect(h.customerRows.single['package_id'], 'pkg-1'); // unchanged
      await h.client.dispose();
    });

    test('18. status change: one RPC, only the status column moves', () async {
      final h = customerHarness();
      await h.login();
      final result = await h.api.setCustomerStatus(c1Uuid, 'suspended');
      expect(result.isSuccess, isTrue);
      expect(result.message, 'Service status updated.');
      expect(result.customerId, c1Uuid);
      expect(mutationRpcCalls(h), hasLength(1));
      final row = h.customerRows.single;
      expect(row['status'], 'suspended');
      expect(row['name'], 'Alice Rahman');
      expect(row['created_at'], isNotNull);
      await h.client.dispose();
    });

    test('19. status validation fails locally with ZERO requests', () async {
      final h = customerHarness();
      await h.login();
      final badStatus = await h.api.setCustomerStatus(c1Uuid, 'connected');
      expect(badStatus.state, CustomerMutationState.invalidStatus);
      expect(badStatus.message, 'Unknown service status.');
      final badId = await h.api.setCustomerStatus('nope', 'suspended');
      expect(badId.state, CustomerMutationState.validationFailed);
      expect(mutationRpcCalls(h), isEmpty);
      expect(h.customerRows.single['status'], 'active'); // unchanged
      await h.client.dispose();
    });

    test(
      '20. status RPC raises map to typed states without any write',
      () async {
        Future<CustomerMutationState> raised(String message) async {
          final h = customerHarness();
          await h.login();
          h.statusRpcError = message;
          final result = await h.api.setCustomerStatus(c1Uuid, 'suspended');
          await h.client.dispose();
          expect(mutationRpcCalls(h), hasLength(1));
          expect(h.customerRows.single['status'], 'active'); // unchanged
          return result.state;
        }

        expect(
          await raised('Forbidden'),
          CustomerMutationState.permissionDenied,
        );
        expect(
          await raised('Customer unavailable'),
          CustomerMutationState.customerNotFound,
        );
        expect(
          await raised('Subscription restricted'),
          CustomerMutationState.restricted,
        );
      },
    );

    test(
      '21. package picker: sorted tenant packages; feature off → empty',
      () async {
        final h = customerHarness();
        await h.login();
        final plans = await h.api.loadIspPackages();
        expect(plans.map((p) => p.name).toList(), ['Pro 50', 'Starter 10']);

        final off = customerHarness(features: {'packages': false});
        await off.login();
        final requestsBefore = off.requests.length;
        final none = await off.api.loadIspPackages();
        expect(none, isEmpty);
        // No table read for packages — only the permission guard's own
        // confirm_tenant_context RPC may follow the baseline.
        final tableReads = [
          for (final r in off.requests.skip(requestsBefore))
            if (r.url.path.endsWith('/packages')) r,
        ];
        expect(tableReads, isEmpty); // no package catalog read
        await off.client.dispose();
        await h.client.dispose();
      },
    );

    test('22. ISP package catalog requires packages.view and pins its read to the tenant', () async {
      final h = customerHarness(
        role: 'isp_employee',
        permissions: const ['packages.view'],
      );
      await h.login();

      final plans = await h.api.loadTenantPackages();
      expect(plans.map((plan) => plan.name).toList(), ['Starter 10', 'Pro 50']);
      final reads = h.requests
          .where((request) => request.url.path.endsWith('/packages'))
          .toList();
      expect(reads, hasLength(1));
      expect(reads.single.method, 'GET');
      expect(reads.single.url.queryParameters['tenant_id'], 'eq.$tenantId');
      expect(
        reads.single.url.queryParameters['select'],
        'id,name,download_speed,upload_speed,monthly_price,description',
      );
      await h.client.dispose();
    });

    test(
      '23. package catalog refuses staff without packages.view before querying',
      () async {
        final h = customerHarness(
          role: 'isp_employee',
          permissions: const ['customers.view'],
        );
        await h.login();
        final requestsBefore = h.requests.length;

        await expectLater(
          h.api.loadTenantPackages(),
          throwsA(isA<PortalFailure>()),
        );
        expect(h.requests.length, requestsBefore);
        await h.client.dispose();
      },
    );
  });

  // -------------------------------------------------------------------------
  // E. AppState cache invalidation.
  // -------------------------------------------------------------------------
  group('app state', () {
    test(
      '22. successful create drops customer caches; refusals keep them',
      () async {
        final fake = FakeMutationSession();
        final state = AppState(SnapshotRepository(), service: fake);
        await state.loadIspCustomers(const IspCustomerQuery());
        expect(fake.listLoads, 1);

        // A refusal proves no write: cache must stay warm.
        fake.result = const CustomerMutationResult(
          state: CustomerMutationState.permissionDenied,
          message: 'no',
        );
        await state.createCustomer(validDraft);
        final keptRevision = state.customerRevision;
        await state.loadIspCustomers(const IspCustomerQuery());
        expect(fake.listLoads, 1);
        expect(state.customerRevision, keptRevision);

        // Success: caches drop and the next load re-fetches.
        fake.result = const CustomerMutationResult(
          state: CustomerMutationState.success,
          message: 'Customer created successfully.',
          customerId: 'new-1',
        );
        final result = await state.createCustomer(validDraft);
        expect(result.isSuccess, isTrue);
        expect(state.customerRevision, keptRevision + 1);
        await state.loadIspCustomers(const IspCustomerQuery());
        expect(fake.listLoads, 2);
        state.dispose();
      },
    );

    test(
      '23. edit and status successes bump BOTH revisions; refusals neither',
      () async {
        final fake = FakeMutationSession();
        final state = AppState(SnapshotRepository(), service: fake);
        expect(state.customerRevision, 0);
        expect(state.financialRevision, 0);

        fake.result = const CustomerMutationResult(
          state: CustomerMutationState.success,
          message: 'Customer updated successfully.',
          customerId: 'c-1',
        );
        await state.updateCustomer('c-1', validDraft);
        expect(state.customerRevision, 1);
        expect(state.financialRevision, 1); // due rows embed package/status

        fake.result = const CustomerMutationResult(
          state: CustomerMutationState.success,
          message: 'Service status updated.',
          customerId: 'c-1',
        );
        await state.setCustomerStatus('c-1', 'suspended');
        expect(state.customerRevision, 2);
        expect(state.financialRevision, 2);

        fake.result = const CustomerMutationResult(
          state: CustomerMutationState.customerNotFound,
          message: 'gone',
        );
        await state.setCustomerStatus('c-1', 'active');
        await state.updateCustomer('c-1', validDraft);
        expect(state.customerRevision, 2);
        expect(state.financialRevision, 2);
        expect(fake.mutations, ['update', 'status', 'status', 'update']);
        state.dispose();
      },
    );
  });

  // -------------------------------------------------------------------------
  // F. Widget flows: gates, form submit, edit pre-population, status sheet.
  // -------------------------------------------------------------------------
  group('widgets', () {
    testWidgets('24. Add action only shows for admitted sessions', (
      tester,
    ) async {
      Future<void> pumpFor(UserContext context, bool expected) async {
        final fake = FakeMutationSession(context: context);
        final state = AppState(SnapshotRepository(), service: fake);
        await tester.pumpWidget(screenHost(state, const IspCustomersScreen()));
        await tester.pumpAndSettle();
        expect(
          find.byIcon(Icons.person_add_alt_outlined),
          expected ? findsOneWidget : findsNothing,
          reason: 'context ${context.role} perms ${context.permissions}',
        );
        await tester.pumpWidget(const SizedBox());
        state.dispose();
      }

      await pumpFor(ispAdminContext(), true);
      await pumpFor(
        ispStaffContext(permissions: const ['customers.view']),
        false,
      );
      await pumpFor(
        ispStaffContext(
          permissions: const ['customers.view', 'customers.create'],
        ),
        true,
      );
      await pumpFor(customerContext(), false);
    });

    testWidgets('25. form denial renders copy and issues ZERO requests', (
      tester,
    ) async {
      final fake = FakeMutationSession(
        context: ispStaffContext(permissions: const ['customers.view']),
      );
      final state = AppState(SnapshotRepository(), service: fake);
      await tester.pumpWidget(screenHost(state, const CustomerFormScreen()));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'You do not have permission to manage customers. '
          'Contact your ISP administrator.',
        ),
        findsOneWidget,
      );
      expect(fake.listLoads, 0);
      expect(fake.detailLoads, 0);
      expect(fake.packageLoads, 0);
      expect(fake.mutations, isEmpty);
      await tester.pumpWidget(const SizedBox());
      state.dispose();
    });

    testWidgets('26. create form validates and submits a sanitized draft', (
      tester,
    ) async {
      final fake = FakeMutationSession(
        context: ispAdminContext(),
        packagePlans: const [Plan('Starter 10', 10, 5, 500, id: 'pkg-1')],
      );
      final state = AppState(SnapshotRepository(), service: fake);
      await tester.pumpWidget(screenHost(state, const CustomerFormScreen()));
      await tester.pumpAndSettle();
      expect(fake.packageLoads, 1);

      // Submitting an empty required form must not mutate anything.
      await tester.ensureVisible(find.text('Create customer'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Create customer'));
      await tester.pumpAndSettle();
      expect(fake.mutations, isEmpty);
      expect(find.text('Enter the customer name.'), findsOneWidget);

      await tester.enterText(
        find.byType(TextFormField).at(0),
        '  Rahim Uddin  ',
      );
      await tester.enterText(find.byType(TextFormField).at(1), ' 01811223344 ');
      // Let the framework's focus-driven auto-scroll from enterText settle
      // FIRST; otherwise it runs during the next pumpAndSettle and yanks the
      // view back off the submit button.
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Create customer'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Create customer'));
      await tester.pumpAndSettle();

      expect(fake.mutations, ['create']);
      expect(fake.drafts.single.name, 'Rahim Uddin'); // sanitized
      expect(fake.drafts.single.phone, '01811223344');
      expect(fake.drafts.single.status, 'pending'); // create default
      expect(find.text('Customer created'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      state.dispose();
    });

    testWidgets(
      '27. edit form pre-populates the canonical detail and submits the id',
      (tester) async {
        final fake = FakeMutationSession(
          context: ispAdminContext(),
          detail: extendedDetail(),
          packagePlans: const [Plan('Starter 10', 10, 5, 500, id: 'pkg-1')],
        );
        final state = AppState(SnapshotRepository(), service: fake);
        await tester.pumpWidget(
          screenHost(state, const CustomerFormScreen(customerId: 'c-1')),
        );
        await tester.pumpAndSettle();
        expect(fake.detailLoads, 1);
        expect(fake.packageLoads, 1);
        // Canonical values pre-populate the form — no optimistic defaults.
        expect(find.text('Md. Abdul Rahman'), findsOneWidget);
        expect(find.text('01711000111'), findsOneWidget);
        expect(find.text('Mirpur DOHS'), findsOneWidget);
        expect(find.text('5'), findsWidgets); // billing day
        expect(
          find.text('VIP customer — keep the line prioritized.'),
          findsOneWidget,
        );

        await tester.enterText(
          find.byType(TextFormField).at(0),
          'Md. Abdul R. (edited)',
        );
        // Same as the create form: drain the focus auto-scroll before the
        // deliberate scroll to the submit button.
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.text('Save changes'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Save changes'));
        await tester.pumpAndSettle();

        expect(fake.mutations, ['update']);
        expect(fake.mutatedIds, ['c-1']);
        expect(fake.drafts.single.name, 'Md. Abdul R. (edited)');
        // Edit drafts never carry a status.
        expect(fake.drafts.single.status, isNull);
        expect(find.text('Customer updated'), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
        state.dispose();
      },
    );

    testWidgets(
      '28. detail actions: status sheet confirms honest copy and applies',
      (tester) async {
        final fake = FakeMutationSession(
          context: ispAdminContext(),
          detail: extendedDetail(),
        );
        final state = AppState(SnapshotRepository(), service: fake);
        await tester.pumpWidget(
          screenHost(state, const CustomerDetailScreen(customerId: 'c-1')),
        );
        await tester.pumpAndSettle();
        // Extended profile fields render from the canonical row.
        expect(find.text('Mirpur DOHS'), findsOneWidget);
        expect(find.text('Monthly fee'), findsOneWidget);
        expect(find.text('Billing day'), findsOneWidget);
        expect(find.text('Connection date'), findsOneWidget);
        expect(find.text('Edit customer'), findsOneWidget);
        expect(find.text('Change status'), findsOneWidget);

        await tester.tap(find.text('Change status'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(ListTile, 'Suspended'));
        await tester.pumpAndSettle();

        // Confirmation copy must be honest about blast radius.
        expect(
          find.textContaining('billing and payment history are not altered'),
          findsOneWidget,
        );
        final confirm = find.descendant(
          of: find.byType(AlertDialog),
          matching: find.widgetWithText(TextButton, 'Change status'),
        );
        await tester.tap(confirm);
        await tester.pumpAndSettle();

        expect(fake.mutations, ['status']);
        expect(fake.mutatedIds, ['c-1']);
        expect(fake.statuses, ['suspended']);
        expect(find.text('Service status updated.'), findsOneWidget);
        // Detail re-reads the canonical row after the mutation.
        expect(fake.detailLoads, greaterThanOrEqualTo(2));
        // Drain the SnackBar timer so the test ends without pending timers.
        await tester.pump(const Duration(seconds: 6));
        await tester.pumpAndSettle();
        await tester.pumpWidget(const SizedBox());
        state.dispose();
      },
    );

    testWidgets('29. staff without grants sees no mutation actions on detail', (
      tester,
    ) async {
      final fake = FakeMutationSession(
        context: ispStaffContext(permissions: const ['customers.view']),
        detail: extendedDetail(),
      );
      final state = AppState(SnapshotRepository(), service: fake);
      await tester.pumpWidget(
        screenHost(state, const CustomerDetailScreen(customerId: 'c-1')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Edit customer'), findsNothing);
      expect(find.text('Change status'), findsNothing);
      expect(fake.mutations, isEmpty);
      await tester.pumpWidget(const SizedBox());
      state.dispose();
    });

    testWidgets(
      '30. status refusal surfaces the typed message without a write',
      (tester) async {
        final fake = FakeMutationSession(
          context: ispAdminContext(),
          detail: extendedDetail(),
        );
        fake.result = const CustomerMutationResult(
          state: CustomerMutationState.restricted,
          message:
              'Subscription restricted: operational writes are disabled. '
              'Contact platform support.',
        );
        final state = AppState(SnapshotRepository(), service: fake);
        await tester.pumpWidget(
          screenHost(state, const CustomerDetailScreen(customerId: 'c-1')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Change status'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(ListTile, 'Expired'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.widgetWithText(TextButton, 'Change status'),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Status not changed'), findsOneWidget);
        expect(find.textContaining('Subscription restricted'), findsOneWidget);
        expect(fake.statuses, ['expired']); // the attempt happened…
        expect(fake.detailLoads, 1); // …but the detail was NOT reloaded
        await tester.pumpWidget(const SizedBox());
        state.dispose();
      },
    );
  });
}
