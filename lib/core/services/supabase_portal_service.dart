import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/isp_billing.dart';
import '../models/isp_customer_mutations.dart';
import '../models/isp_customers.dart';
import '../models/isp_dashboard.dart';
import '../models/isp_due.dart';
import '../models/isp_expenses.dart';
import '../models/isp_finance.dart';
import '../models/isp_payments.dart';
import '../models/isp_record_payment.dart';
import '../models/isp_reports.dart';
import '../models/isp_staff.dart';
import '../models/models.dart';
import '../models/portal_models.dart';
import '../models/tenant.dart';
import '../models/user_context.dart';
import 'admission_policy.dart';
import 'portal_service.dart';
import 'tenant_session.dart';

/// Thrown inside `recordPayment` to leave with a typed result; never
/// escapes the service boundary.
class _RecordPaymentAbort implements Exception {
  const _RecordPaymentAbort(this.result);

  final RecordPaymentResult result;
}

/// All customer reads use the authenticated SDK, tenant filters AND backend RLS.
class SupabasePortalService extends UnconnectedPortalService
    implements TenantSession {
  SupabasePortalService(this.client);
  final SupabaseClient client;
  static const cacheKey = 'isp.public_tenant.v1';
  @override
  TenantConfig? tenant;
  @override
  Map<String, dynamic> platformBranding = {};
  @override
  final Map<String, bool> features = {};
  String? _tenantId, _customerId, _userId;
  UserContext? _context;
  @override
  UserContext? get userContext => _context;
  int _generation = 0;
  @override
  Stream<bool> get sessionChanges => client.auth.onAuthStateChange
      .where((e) => e.event == AuthChangeEvent.signedOut)
      .map((e) {
        _clear();
        return false;
      });
  void _clear() {
    _generation++;
    _tenantId = null;
    _customerId = null;
    _userId = null;
    _context = null;
    features.clear();
  }

  Future<dynamic> _rpc(String name, [Map<String, dynamic>? params]) =>
      client.rpc(name, params: params).timeout(const Duration(seconds: 20));

  /// Returns null instead of throwing when a backend payload is not a map, so
  /// malformed responses can only ever fail closed.
  static Map<String, dynamic>? _asMap(Object? value) =>
      value is Map ? Map<String, dynamic>.from(value) : null;
  @override
  Future<void> discover(String identifier) async {
    final code = TenantConfig.identifier(identifier);
    await signOut();
    final data = await _rpc('lookup_public_tenant', {'identifier': code});
    if (data == null) {
      throw const PortalFailure(
        'ISP not found or no longer available. Check the code with your provider.',
      );
    }
    tenant = TenantConfig(Map<String, dynamic>.from(data));
    await (await SharedPreferences.getInstance()).setString(
      cacheKey,
      jsonEncode(tenant!.data),
    );
  }

  @override
  Future<bool> restore() async {
    platformBranding = Map<String, dynamic>.from(
      await _rpc('public_platform_branding'),
    );
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(cacheKey);
    if (saved == null) {
      await signOut();
      return false;
    }
    try {
      tenant = TenantConfig(Map<String, dynamic>.from(jsonDecode(saved)));
    } catch (_) {
      await changeTenant();
      return false;
    }
    final fresh = await _rpc('lookup_public_tenant', {
      'identifier': tenant!.reference,
    });
    if (fresh == null) {
      await changeTenant();
      return false;
    }
    tenant = TenantConfig(Map<String, dynamic>.from(fresh));
    await prefs.setString(cacheKey, jsonEncode(tenant!.data));
    if (!tenant!.available) {
      await signOut();
      return false;
    }
    if (client.auth.currentSession == null) return false;
    try {
      if (client.auth.currentSession!.isExpired) {
        await client.auth.refreshSession();
      }
      await _verify();
      return true;
    } catch (_) {
      await signOut();
      rethrow;
    }
  }

  @override
  Future<void> changeTenant() async {
    await signOut();
    tenant = null;
    await (await SharedPreferences.getInstance()).remove(cacheKey);
  }

  @override
  Future<void> authenticate(String identity, String password) async {
    if (tenant == null || !tenant!.available) {
      throw const PortalFailure('Select an available ISP first.');
    }
    final generation = _generation;
    try {
      final response = await client.auth
          .signInWithPassword(email: identity, password: password)
          .timeout(const Duration(seconds: 20));
      if (generation != _generation || response.session == null) {
        await signOut();
        throw const PortalFailure('Session changed. Please sign in again.');
      }
      await _verify();
    } catch (_) {
      await signOut();
      rethrow;
    }
  }

  Future<void> _verify() async {
    final selected = tenant?.reference;
    if (selected == null) throw const PortalFailure('Choose your ISP first.');
    final generation = _generation;
    final confirmed = _asMap(
      await _rpc('confirm_tenant_context', {'identifier': selected}),
    );
    if (confirmed == null || confirmed['reference'] != selected) {
      throw const PortalFailure('Selected ISP does not match your account.');
    }
    if (confirmed['status'] != 'available') {
      throw const PortalFailure(
        'Your provider is temporarily unavailable. Please contact support.',
      );
    }
    final membership = _asMap(await _rpc('tenant_context'));
    if (membership == null) {
      throw const PortalFailure('A valid account membership is required.');
    }
    final tenantId = membership['tenant_id']?.toString().trim() ?? '';
    final role = AppRole.parse(
      membership['role'],
      hasTenantContext: tenantId.isNotEmpty,
    );
    final confirmedRole = AppRole.parse(
      confirmed['role'],
      hasTenantContext: tenantId.isNotEmpty,
    );
    // Unknown or inconsistent backend roles never grant access.
    if (role == AppRole.unknown || role != confirmedRole) {
      throw const PortalFailure('A valid account membership is required.');
    }
    final user = (await client.auth.getUser()).user;
    if (user == null || user.id != membership['user_id']) {
      throw const PortalFailure('Please sign in again.');
    }
    String? customerId;
    String? accountStatus;
    var enabled = const <String, bool>{};
    if (role.allowsCustomerData) {
      // Customer path is unchanged: a verified customers row is mandatory.
      final profile = await client
          .from('customers')
          .select('id, status')
          .eq('tenant_id', tenantId)
          .eq('user_id', user.id)
          .maybeSingle()
          .timeout(const Duration(seconds: 20));
      if (profile == null) {
        throw const PortalFailure(
          'No enabled customer profile was found. Contact your ISP.',
        );
      }
      customerId = profile['id']?.toString();
      accountStatus = _optionalText(profile, 'status');
      enabled = await _loadFeatures();
    } else {
      // Authoritative membership status when the backend provides one.
      accountStatus = _optionalText(membership, 'status');
      if (role.requiresTenant) {
        // Plan features gate the ISP workspace navigation. A feature-lookup
        // failure must not block admission — it fail-closes navigation.
        enabled = await _loadFeaturesSafe();
      }
      // Platform-level roles are not tenant bound: no tenant feature lookup.
    }
    if (generation != _generation || selected != tenant?.reference) {
      throw const PortalFailure('Session changed. Please sign in again.');
    }
    final resolved = UserContext.resolve(
      rawRole: membership['role'],
      userId: user.id,
      email: user.email,
      phone: user.phone,
      tenantId: tenantId.isEmpty ? null : tenantId,
      tenantReference: membership['tenant_reference']?.toString() ?? selected,
      rawPermissions: membership['permissions'] ?? confirmed['permissions'],
      staffId:
          membership['staff_id']?.toString() ??
          confirmed['staff_id']?.toString(),
      customerId: customerId,
      accountStatus: accountStatus,
      features: enabled,
    );
    // One centralized admission decision for every supported role. The former
    // customer-only gate is replaced by the role-specific policy: a valid
    // super admin, ISP admin or staff membership is admitted, everything the
    // policy does not admit is rejected with safe copy.
    final admission = AdmissionPolicy.evaluate(
      authenticated: client.auth.currentSession != null,
      context: resolved,
      accountStatus: accountStatus,
    );
    final admittedContext = admission.context;
    if (!admission.admitted || admittedContext == null) {
      throw PortalFailure(admission.message);
    }
    _context = admittedContext;
    _tenantId = admittedContext.tenantId;
    _customerId = admittedContext.customerId;
    _userId = admittedContext.userId;
    features
      ..clear()
      ..addAll(enabled);
  }

  /// Null instead of empty for optional backend text fields.
  static String? _optionalText(Map<String, dynamic> row, String key) {
    final value = row[key]?.toString().trim() ?? '';
    return value.isEmpty ? null : value;
  }

  /// Feature flags for non-customer tenant roles. A backend failure must not
  /// block admission; it fail-closes navigation instead (a missing feature
  /// key is always denied).
  Future<Map<String, bool>> _loadFeaturesSafe() async {
    try {
      return await _loadFeatures();
    } catch (_) {
      return const <String, bool>{};
    }
  }

  Future<Map<String, bool>> _loadFeatures() async {
    final enabled = <String, bool>{};
    for (final key in UserContext.trackedFeatures) {
      enabled[key] =
          await _rpc('tenant_feature_enabled', {'feature_key': key}) == true;
    }
    return enabled;
  }

  Future<void> _guard([String? feature]) async {
    final context = _context;
    // Customer-scoped rows are only served to a fully resolved customer
    // context; anything less fails closed with no data access.
    if (context == null ||
        !context.exposesCustomerPortal ||
        _tenantId == null ||
        _customerId == null ||
        _userId != client.auth.currentUser?.id) {
      throw const PortalFailure('Please sign in again.');
    }
    Map<String, dynamic>? confirmed;
    try {
      confirmed = _asMap(
        await _rpc('confirm_tenant_context', {'identifier': tenant!.reference}),
      );
    } on PostgrestException catch (e) {
      if (e.code == '42501') {
        await signOut();
      }
      rethrow;
    }
    if (confirmed == null ||
        confirmed['status'] != 'available' ||
        confirmed['reference'] != tenant!.reference ||
        AppRole.parse(confirmed['role'], hasTenantContext: true) !=
            AppRole.customer) {
      await signOut();
      throw const PortalFailure(
        'Your provider is unavailable. Please contact support.',
      );
    }
    if (feature != null &&
        await _rpc('tenant_feature_enabled', {'feature_key': feature}) !=
            true) {
      throw const PortalFailure('This feature is unavailable for your ISP.');
    }
  }

  Future<List<Map<String, dynamic>>> _rows(
    String table, {
    String? feature,
    bool own = false,
    String? id,
    String columns = '*',
    String order = 'created_at',
    int? limit,
  }) async {
    final generation = _generation;
    await _guard(feature);
    var query = client.from(table).select(columns).eq('tenant_id', _tenantId!);
    if (own) query = query.eq('customer_id', _customerId!);
    if (id != null) query = query.eq('id', id);
    var ordered = query.order(order, ascending: false);
    if (limit != null) ordered = ordered.limit(limit);
    final rows = await ordered.timeout(const Duration(seconds: 20));
    if (generation != _generation) {
      throw const PortalFailure('Session changed. Please retry.');
    }
    return rows;
  }

  /// Confirms the current session is a tenant-bound ISP workspace member
  /// before any admin read runs. Platform roles, customers, sessions
  /// without a verified tenant and staff without [permission] all fail
  /// closed here. The navigation [RouteGuard] stays authoritative for
  /// routing; this is the data-layer defense in depth behind it.
  ///
  /// [anyOfPermissions] expresses an OR gate (e.g. `finance_view_tenant`
  /// = expenses.view OR income.view): staff pass when they hold AT LEAST
  /// ONE of the listed keys. When both are given, [permission] still
  /// applies to its own check — so pass only one of the two.
  Future<void> _adminGuard({
    String permission = 'dashboard.view',
    Set<String>? anyOfPermissions,
  }) async {
    final context = _context;
    if (context == null ||
        !context.isResolved ||
        (context.role != AppRole.ispAdmin &&
            context.role != AppRole.ispEmployee) ||
        !context.hasTenant ||
        (_tenantId ?? '').isEmpty ||
        _userId != client.auth.currentUser?.id ||
        tenant == null) {
      throw const PortalFailure('Please sign in again.');
    }
    // Staff need the very permission the route already requires; a missing
    // permission payload means deny-all, exactly like the guard. With
    // [anyOfPermissions] the check mirrors the backend's OR gate instead.
    final staffHolds = anyOfPermissions != null
        ? anyOfPermissions.any(context.can)
        : context.can(permission);
    if (context.role.requiresExplicitPermission && !staffHolds) {
      throw const PortalFailure(
        'You do not have permission to open this section.',
      );
    }
    Map<String, dynamic>? confirmed;
    try {
      confirmed = _asMap(
        await _rpc('confirm_tenant_context', {'identifier': tenant!.reference}),
      );
    } on PostgrestException catch (e) {
      if (e.code == '42501') {
        await signOut();
      }
      rethrow;
    }
    // The confirmation must still be the same available, same-role tenant
    // membership that was admitted at sign-in, or the session is closed.
    if (confirmed == null ||
        confirmed['status'] != 'available' ||
        confirmed['reference'] != tenant!.reference ||
        AppRole.parse(confirmed['role'], hasTenantContext: true) !=
            context.role) {
      await signOut();
      throw const PortalFailure(
        'Your provider is unavailable. Please contact support.',
      );
    }
  }

  /// One tenant-pinned read for [loadIspDashboard]. The tenant id always
  /// comes from the verified membership — UI code never supplies one, so a
  /// dashboard query can only ever touch the signed-in ISP's rows.
  Future<List<Map<String, dynamic>>> _dashboardRows(
    String table, {
    String order = 'created_at',
    bool ascending = false,
    int? limit,
    DateTime? from,
  }) async {
    final tenantId = _tenantId;
    if (tenantId == null || tenantId.isEmpty) {
      throw const PortalFailure('Please sign in again.');
    }
    final generation = _generation;
    var query = client.from(table).select().eq('tenant_id', tenantId);
    if (from != null) {
      query = query.gte('created_at', from.toUtc().toIso8601String());
    }
    var transformed = query.order(order, ascending: ascending);
    if (limit != null) transformed = transformed.limit(limit);
    final rows = await transformed.timeout(const Duration(seconds: 20));
    if (generation != _generation) {
      throw const PortalFailure('Session changed. Please retry.');
    }
    return rows;
  }

  // --- Dashboard status mappings (documented in the phase report). -------
  /// Non-collectible invoices: excluded from billed/outstanding/overdue.
  static const Set<String> _excludedInvoiceStatuses = {
    'waived',
    'cancelled',
    'canceled',
    'void',
  };

  /// Payments that never reached the ISP: excluded from "collected".
  /// Single source: the payments module's centralized status rules, so the
  /// dashboard KPI and the payments list can never classify a row twice.
  static const Set<String> _failedPaymentStatuses = IspPaymentStatus.failed;

  /// Terminal support states; any other/unknown status counts as open.
  static const Set<String> _closedTicketStatuses = {'resolved', 'closed'};

  /// Terminal service-request states; any other/unknown status is pending.
  static const Set<String> _terminalServiceRequestStatuses = {
    'completed',
    'resolved',
    'installed',
    'rejected',
    'cancelled',
    'canceled',
    'closed',
  };

  /// Aggregates the tenant-scoped operational dashboard in the service layer
  /// so widgets never run their own Supabase queries.
  ///
  /// Feature flags fail closed: a disabled plan feature skips its queries
  /// and leaves the matching snapshot fields null (the UI omits them).
  /// Parsing is tolerant of partial rows — unknown statuses are never counted
  /// as active and unparseable dates are never fabricated.
  @override
  Future<IspDashboardSnapshot> loadIspDashboard() async {
    await _adminGuard();
    final context = _context!;
    final now = DateTime.now();
    final monthStart = DateTime(now.year, now.month, 1);
    final customersOn = context.hasFeature('customers');
    final billingOn = context.hasFeature('billing');
    final paymentsOn = context.hasFeature('payments');
    final packagesOn = context.hasFeature('packages');
    final supportOn = context.hasFeature('support_tickets');
    final serviceRequestsOn = context.hasFeature('service_requests');

    // --- Packages: catalog rows the tenant currently offers.
    int? activePackages;
    var packageNames = const <String, String>{};
    if (packagesOn) {
      final rows = await _dashboardRows('packages');
      var active = 0;
      packageNames = {};
      for (final row in rows) {
        final status = text(row, 'status').trim().toLowerCase();
        if (status.isEmpty || status == 'active') active++;
        packageNames[text(row, 'id')] = text(row, 'name');
      }
      activePackages = active;
    }

    // --- Customers: counts, this-month growth, recent list, name lookup.
    int? totalCustomers,
        activeCustomers,
        suspendedCustomers,
        inactiveCustomers,
        newCustomersThisMonth;
    List<IspRecentCustomer>? recentCustomers;
    final customerNames = <String, String>{};
    if (customersOn) {
      final rows = await _dashboardRows('customers');
      var total = 0, active = 0, suspended = 0, inactive = 0, fresh = 0;
      final recent = <IspRecentCustomer>[];
      for (final row in rows) {
        total++;
        // Unknown/blank statuses are counted nowhere but the total.
        final status = text(row, 'status').trim().toLowerCase();
        if (status == 'active') {
          active++;
        } else if (status == 'suspended') {
          suspended++;
        } else if (status == 'inactive') {
          inactive++;
        }
        final created = DateTime.tryParse(text(row, 'created_at'));
        if (created != null && !created.isBefore(monthStart)) fresh++;
        final id = text(row, 'id');
        if (id.isNotEmpty) customerNames[id] = text(row, 'name');
        if (recent.length < 5) {
          // Rows arrive ordered newest-first; nothing is invented here.
          recent.add(
            IspRecentCustomer(
              id: id,
              name: text(row, 'name'),
              status: status,
              joined: created,
              packageId: text(row, 'package_id').isEmpty
                  ? null
                  : text(row, 'package_id'),
              packageName: packageNames[text(row, 'package_id')],
            ),
          );
        }
      }
      totalCustomers = total;
      activeCustomers = active;
      suspendedCustomers = suspended;
      inactiveCustomers = inactive;
      newCustomersThisMonth = fresh;
      recentCustomers = recent;
    }

    // --- Billing: billed this month, outstanding due, overdue amount.
    num? billedThisMonth, outstandingDue, overdueAmount;
    if (billingOn) {
      num billed = 0, outstanding = 0, overdue = 0;
      final rows = await _dashboardRows(
        'bills',
        order: 'billing_month',
        ascending: false,
      );
      for (final row in rows) {
        final status = text(row, 'status').trim().toLowerCase();
        if (_excludedInvoiceStatuses.contains(status)) continue;
        final amount = number(row, 'amount');
        final out = IspDashboardSnapshot.outstandingOf(
          amount,
          number(row, 'paid'),
        );
        final month = DateTime.tryParse(text(row, 'billing_month'));
        if (month != null &&
            month.year == now.year &&
            month.month == now.month) {
          billed += amount;
        }
        outstanding += out;
        final due = DateTime.tryParse(text(row, 'due_date'));
        // Centralized rule shared with the billing module (the single
        // source lives in IspInvoiceStatus): past the due day, still owing.
        if (IspInvoiceStatus.isOverdue(
          rawStatus: status,
          remaining: out,
          dueDate: due,
          now: now,
        )) {
          overdue += out;
        }
      }
      billedThisMonth = billed;
      outstandingDue = outstanding;
      overdueAmount = overdue;
    }

    // --- Payments: collected this month + recent payment activity.
    num? collectedThisMonth;
    List<IspRecentPayment>? recentPayments;
    if (paymentsOn) {
      num collected = 0;
      for (final row in await _dashboardRows('payments', from: monthStart)) {
        if (_failedPaymentStatuses.contains(
          text(row, 'status').trim().toLowerCase(),
        )) {
          continue;
        }
        collected += number(row, 'amount');
      }
      final recentRows = await _dashboardRows('payments', limit: 5);
      collectedThisMonth = collected;
      recentPayments = [
        for (final row in recentRows.take(5))
          IspRecentPayment(
            amount: number(row, 'amount'),
            method: label(text(row, 'method')),
            date: DateTime.tryParse(text(row, 'created_at')),
            customerId: text(row, 'customer_id').isEmpty
                ? null
                : text(row, 'customer_id'),
            customerName: customerNames[text(row, 'customer_id')],
            status: text(row, 'status').isEmpty
                ? null
                : label(text(row, 'status')),
          ),
      ];
    }

    // --- Support activity (only when the plan enables the module).
    int? openTickets;
    if (supportOn) {
      var open = 0;
      for (final row in await _dashboardRows('support_tickets')) {
        if (!_closedTicketStatuses.contains(
          text(row, 'status').trim().toLowerCase(),
        )) {
          open++;
        }
      }
      openTickets = open;
    }
    int? pendingServiceRequests;
    if (serviceRequestsOn) {
      var pending = 0;
      for (final row in await _dashboardRows('service_requests')) {
        if (!_terminalServiceRequestStatuses.contains(
          text(row, 'status').trim().toLowerCase(),
        )) {
          pending++;
        }
      }
      pendingServiceRequests = pending;
    }

    final branding = tenant?.branding ?? const <String, dynamic>{};
    return IspDashboardSnapshot(
      generatedAt: now,
      totalCustomers: totalCustomers,
      activeCustomers: activeCustomers,
      suspendedCustomers: suspendedCustomers,
      inactiveCustomers: inactiveCustomers,
      billedThisMonth: billingOn ? billedThisMonth : null,
      collectedThisMonth: paymentsOn ? collectedThisMonth : null,
      outstandingDue: billingOn ? outstandingDue : null,
      overdueAmount: billingOn ? overdueAmount : null,
      collectionRate: billingOn && paymentsOn
          ? IspDashboardSnapshot.computeCollectionRate(
              collected: collectedThisMonth,
              billed: billedThisMonth,
            )
          : null,
      activePackages: activePackages,
      newCustomersThisMonth: newCustomersThisMonth,
      recentPayments: recentPayments,
      recentCustomers: recentCustomers,
      openTickets: openTickets,
      pendingServiceRequests: pendingServiceRequests,
      currency: _optionalText(branding, 'currency'),
    );
  }

  /// Strips characters that could break the PostgREST `or()` grammar or act
  /// as unintended LIKE wildcards, and caps the length, so a search box can
  /// never craft a malformed or unbounded server filter.
  static String _searchTerm(String raw) {
    var cleaned = raw;
    // Grammar breakers of `or(...)`, LIKE wildcards and quotes are replaced
    // with spaces; a plain loop keeps this free of regex-escaping pitfalls.
    for (final character in ['(', ')', ',', "'", '"', r'\', '%', '_', '*']) {
      cleaned = cleaned.replaceAll(character, ' ');
    }
    cleaned = cleaned.replaceAll(RegExp(r'\s+'), ' ').trim();
    return cleaned.length > 40 ? cleaned.substring(0, 40) : cleaned;
  }

  /// True when [value] is a canonical UUID, so an exact `id` filter can
  /// never send a non-uuid literal that the backend would reject while
  /// casting the column.
  static bool _isUuid(String value) {
    if (value.length != 36) return false;
    for (var i = 0; i < 36; i++) {
      final code = value.codeUnitAt(i);
      final hex =
          (code >= 48 && code <= 57) ||
          (code >= 97 && code <= 102) ||
          (code >= 65 && code <= 70);
      if (i == 8 || i == 13 || i == 18 || i == 23) {
        if (value[i] != '-') return false;
      } else if (!hex) {
        return false;
      }
    }
    return true;
  }

  /// `yyyy-MM-dd` for date-only `due_date` comparisons.
  static String _dateOnly(DateTime value) =>
      '${value.year.toString().padLeft(4, '0')}-'
      '${value.month.toString().padLeft(2, '0')}-'
      '${value.day.toString().padLeft(2, '0')}';

  /// Bounded post-check for the derived due-date filters: the invoice must
  /// still owe something and be collectible — a column comparison PostgREST
  /// cannot express. Never widens the server-filtered page.
  static bool _dueFilterMatches(
    Map<String, dynamic> row,
    IspInvoiceFilter filter,
    DateTime now,
  ) {
    final remaining = IspDashboardSnapshot.outstandingOf(
      number(row, 'amount'),
      number(row, 'paid'),
    );
    if (remaining <= 0) return false;
    final raw = text(row, 'status');
    if (IspInvoiceStatus.isNonCollectible(raw)) return false;
    final due = DateTime.tryParse(text(row, 'due_date'));
    if (due == null) return false;
    return filter == IspInvoiceFilter.overdue
        ? IspInvoiceStatus.isOverdue(
            rawStatus: raw,
            remaining: remaining,
            dueDate: due,
            now: now,
          )
        : true; // dueToday: the server already matched today's date.
  }

  /// One tenant-pinned, server-side filtered page of customers: search,
  /// status and package filters run inside PostgREST, the row window is
  /// bounded with `range()`, and the exact total arrives with the same
  /// request. Packages and page dues are batched — never one query per row.
  @override
  Future<IspCustomerPage> loadIspCustomers(IspCustomerQuery query) async {
    await _adminGuard(permission: 'customers.view');
    final context = _context!;
    if (!context.hasFeature('customers')) {
      throw const PortalFailure('This feature is unavailable for your ISP.');
    }
    final tenantId = _tenantId!;
    final generation = _generation;
    final packagesOn = context.hasFeature('packages');
    final billingOn = context.hasFeature('billing');

    // One batched package read for names/charges/filter options (no N+1).
    List<Plan>? plans;
    if (packagesOn) {
      plans = (await _dashboardRows('packages')).map(_plan).toList();
    }

    var request = client.from('customers').select().eq('tenant_id', tenantId);
    final term = _searchTerm(query.search);
    if (term.isNotEmpty) {
      request = request.or(
        'name.ilike.%$term%,phone.ilike.%$term%,'
        'email.ilike.%$term%,id.ilike.%$term%',
      );
    }
    final status = query.status?.trim().toLowerCase() ?? '';
    if (status.isNotEmpty) request = request.eq('status', status);
    final packageId = query.packageId?.trim() ?? '';
    if (packageId.isNotEmpty) request = request.eq('package_id', packageId);
    final offset = query.offset < 0 ? 0 : query.offset;
    final limit = query.limit <= 0 ? IspCustomerQuery.pageSize : query.limit;
    final response = await request
        .order('created_at', ascending: false)
        .range(offset, offset + limit - 1)
        .count(CountOption.exact)
        .timeout(const Duration(seconds: 20));
    if (generation != _generation) {
      throw const PortalFailure('Session changed. Please retry.');
    }
    final rows = response.data;
    final count = response.count;

    // One batched bills read for the whole page so every row can show its
    // current due without per-customer queries (bounded — see report).
    final ids = [
      for (final row in rows)
        if (text(row, 'id').isNotEmpty) text(row, 'id'),
    ];
    final due = <String, num>{};
    if (billingOn && ids.isNotEmpty) {
      final billRows = await client
          .from('bills')
          .select()
          .eq('tenant_id', tenantId)
          .inFilter('customer_id', ids)
          .order('billing_month', ascending: false)
          .range(0, 1999)
          .timeout(const Duration(seconds: 20));
      if (generation != _generation) {
        throw const PortalFailure('Session changed. Please retry.');
      }
      for (final row in billRows) {
        if (_excludedInvoiceStatuses.contains(
          text(row, 'status').trim().toLowerCase(),
        )) {
          continue;
        }
        final cid = text(row, 'customer_id');
        if (cid.isEmpty) continue;
        due[cid] =
            (due[cid] ?? 0) +
            IspDashboardSnapshot.outstandingOf(
              number(row, 'amount'),
              number(row, 'paid'),
            );
      }
    }

    final planById = {for (final p in plans ?? const <Plan>[]) p.id: p};
    return IspCustomerPage(
      customers: [
        for (final row in rows)
          IspCustomerSummary(
            id: text(row, 'id'),
            name: text(row, 'name'),
            status: IspCustomerStatus.normalize(text(row, 'status')),
            phone: _optionalText(row, 'phone'),
            email: _optionalText(row, 'email'),
            packageId: _optionalText(row, 'package_id'),
            packageName: planById[text(row, 'package_id')]?.name,
            monthlyCharge: planById[text(row, 'package_id')]?.price,
            outstandingDue: billingOn ? (due[text(row, 'id')] ?? 0) : null,
            joinedAt: DateTime.tryParse(text(row, 'created_at')),
          ),
      ],
      total: count,
      offset: offset,
      hasMore: count >= 0 ? offset + rows.length < count : rows.length == limit,
      packages: plans,
    );
  }

  /// Loads one customer verified against BOTH the authenticated tenant and
  /// the requested id. A forged or cross-tenant id matches zero rows and
  /// fails closed with the same safe message as a missing customer.
  @override
  Future<IspCustomerDetail> loadIspCustomerDetail(String customerId) async {
    await _adminGuard(permission: 'customers.view');
    final context = _context!;
    if (!context.hasFeature('customers')) {
      throw const PortalFailure('This feature is unavailable for your ISP.');
    }
    final id = customerId.trim();
    if (id.isEmpty || id.length > 128) {
      throw const PortalFailure('Customer not found or no longer available.');
    }
    final tenantId = _tenantId!;
    final generation = _generation;
    final rows = await client
        .from('customers')
        .select()
        .eq('tenant_id', tenantId)
        .eq('id', id)
        .limit(1)
        .timeout(const Duration(seconds: 20));
    if (generation != _generation) {
      throw const PortalFailure('Session changed. Please retry.');
    }
    if (rows.isEmpty) {
      throw const PortalFailure('Customer not found or no longer available.');
    }
    final row = rows.single;
    // Belt and braces: even a backend view returning a foreign row is
    // rejected when its tenant id does not match the session.
    final rowTenant = text(row, 'tenant_id');
    if (rowTenant.isNotEmpty && rowTenant != tenantId) {
      throw const PortalFailure('Customer not found or no longer available.');
    }

    Plan? plan;
    final packageId = text(row, 'package_id');
    if (packageId.isNotEmpty && context.hasFeature('packages')) {
      final packageRows = await client
          .from('packages')
          .select()
          .eq('tenant_id', tenantId)
          .eq('id', packageId)
          .limit(1)
          .timeout(const Duration(seconds: 20));
      if (generation != _generation) {
        throw const PortalFailure('Session changed. Please retry.');
      }
      if (packageRows.isNotEmpty) plan = _plan(packageRows.single);
    }

    num? outstandingDue;
    Invoice? latestBill;
    if (context.hasFeature('billing')) {
      final billRows = await client
          .from('bills')
          .select()
          .eq('tenant_id', tenantId)
          .eq('customer_id', id)
          .order('billing_month', ascending: false)
          .range(0, 499)
          .timeout(const Duration(seconds: 20));
      if (generation != _generation) {
        throw const PortalFailure('Session changed. Please retry.');
      }
      num due = 0;
      for (final billRow in billRows) {
        if (_excludedInvoiceStatuses.contains(
          text(billRow, 'status').trim().toLowerCase(),
        )) {
          continue;
        }
        due += IspDashboardSnapshot.outstandingOf(
          number(billRow, 'amount'),
          number(billRow, 'paid'),
        );
      }
      outstandingDue = due;
      if (billRows.isNotEmpty) {
        final latest = billRows.first;
        final billingMonth = DateTime.tryParse(text(latest, 'billing_month'));
        if (billingMonth != null) {
          // Only built from a real parseable invoice row — never invented.
          final amount = number(latest, 'amount');
          final paid = number(latest, 'paid');
          latestBill = Invoice(
            text(latest, 'id'),
            billingMonth,
            amount,
            IspDashboardSnapshot.outstandingOf(amount, paid) == 0,
            status: label(text(latest, 'status')),
            due: DateTime.tryParse(text(latest, 'due_date')),
            paidAmount: paid,
          );
        }
      }
    }

    final payments = <Payment>[];
    if (context.hasFeature('payments')) {
      final paymentRows = await client
          .from('payments')
          .select()
          .eq('tenant_id', tenantId)
          .eq('customer_id', id)
          .order('created_at', ascending: false)
          .limit(5)
          .timeout(const Duration(seconds: 20));
      if (generation != _generation) {
        throw const PortalFailure('Session changed. Please retry.');
      }
      for (final paymentRow in paymentRows) {
        final created = DateTime.tryParse(text(paymentRow, 'created_at'));
        if (created == null) continue; // never fabricate a payment date
        payments.add(
          Payment(
            created,
            number(paymentRow, 'amount'),
            text(paymentRow, 'method'),
            id: text(paymentRow, 'id'),
            transactionId: paymentRow['transaction_id'],
            status: label(text(paymentRow, 'status')),
          ),
        );
      }
    }

    return IspCustomerDetail(
      id: id,
      name: text(row, 'name'),
      status: IspCustomerStatus.normalize(text(row, 'status')),
      phone: _optionalText(row, 'phone'),
      email: _optionalText(row, 'email'),
      address: _optionalText(row, 'address'),
      area: _optionalText(row, 'area'),
      joinedAt: DateTime.tryParse(text(row, 'created_at')),
      expiry: DateTime.tryParse(text(row, 'expiry_date')),
      connectionDate: DateTime.tryParse(text(row, 'connection_date')),
      // Nullable columns: absent stays null — `number()` would fabricate a
      // 0, so the raw key decides.
      billingDay: row['billing_day'] == null
          ? null
          : number(row, 'billing_day').toInt(),
      monthlyFee: row['monthly_fee'] == null
          ? null
          : number(row, 'monthly_fee'),
      notes: _optionalText(row, 'notes'),
      package: plan,
      outstandingDue: outstandingDue,
      latestBill: latestBill,
      recentPayments: payments,
    );
  }

  /// One tenant-pinned, server-side filtered page of invoices: search,
  /// status and due-date filters run inside PostgREST, the row window is
  /// bounded with `range()`, and the exact total arrives with the same
  /// request. Customer names arrive with ONE batched lookup for the page —
  /// never one query per invoice (no N+1).
  @override
  Future<IspInvoicePage> loadIspInvoices(IspInvoiceQuery query) async {
    await _adminGuard(permission: 'billing.view');
    final context = _context!;
    if (!context.hasFeature('billing')) {
      throw const PortalFailure('This feature is unavailable for your ISP.');
    }
    final tenantId = _tenantId!;
    final generation = _generation;
    final offset = query.offset < 0 ? 0 : query.offset;
    final limit = query.limit <= 0 ? IspInvoiceQuery.pageSize : query.limit;

    var request = client.from('bills').select().eq('tenant_id', tenantId);
    final customerId = query.customerId?.trim() ?? '';
    if (customerId.isNotEmpty) request = request.eq('customer_id', customerId);

    // Search resolves matching customers first (bounded to 50), then pushes
    // that id set down to the bills query; a uuid term can also match the
    // invoice id directly. Nothing is ever loaded for client-side scanning.
    final term = _searchTerm(query.search);
    if (term.isNotEmpty) {
      final matches = await client
          .from('customers')
          .select('id')
          .eq('tenant_id', tenantId)
          .or(
            'name.ilike.%$term%,phone.ilike.%$term%,email.ilike.%$term%'
            '${_isUuid(term) ? ',id.eq.$term' : ''}',
          )
          .range(0, 49)
          .timeout(const Duration(seconds: 20));
      if (generation != _generation) {
        throw const PortalFailure('Session changed. Please retry.');
      }
      final ids = [
        for (final row in matches)
          if (text(row, 'id').isNotEmpty) text(row, 'id'),
      ];
      if (ids.isEmpty && !_isUuid(term)) {
        // Nothing the search could match: skip the bills request entirely.
        return IspInvoicePage(
          invoices: const [],
          total: 0,
          offset: offset,
          hasMore: false,
        );
      }
      if (_isUuid(term)) {
        request = request.or(
          ids.isEmpty
              ? 'id.eq.$term'
              : 'customer_id.in.(${ids.join(',')}),id.eq.$term',
        );
      } else {
        request = request.inFilter('customer_id', ids);
      }
    }

    switch (query.filter) {
      case IspInvoiceFilter.all:
        break;
      case IspInvoiceFilter.overdue:
        request = request.lt('due_date', _dateOnly(DateTime.now()));
      case IspInvoiceFilter.dueToday:
        request = request.eq('due_date', _dateOnly(DateTime.now()));
      case IspInvoiceFilter.paid:
      case IspInvoiceFilter.partial:
      case IspInvoiceFilter.unpaid:
        request = request.eq('status', query.filter.rawStatus!);
    }

    final response = await request
        .order('billing_month', ascending: false)
        .range(offset, offset + limit - 1)
        .count(CountOption.exact)
        .timeout(const Duration(seconds: 20));
    if (generation != _generation) {
      throw const PortalFailure('Session changed. Please retry.');
    }
    var rows = response.data;
    final count = response.count;

    // The derived date filters also require remaining due > 0 and a
    // collectible invoice (see the centralized rules in IspInvoiceStatus);
    // that column comparison is not expressible in PostgREST, so the
    // bounded server page is refined here — never a full-table read.
    if (query.filter == IspInvoiceFilter.overdue ||
        query.filter == IspInvoiceFilter.dueToday) {
      final now = DateTime.now();
      rows = [
        for (final row in rows)
          if (_dueFilterMatches(row, query.filter, now)) row,
      ];
    }

    // One batched customer read for the whole page so every row can show
    // its customer name and phone without per-invoice queries.
    final pageIds = <String>[];
    final seenIds = <String>{};
    for (final row in rows) {
      final cid = text(row, 'customer_id');
      if (cid.isNotEmpty && seenIds.add(cid)) pageIds.add(cid);
    }
    final names = <String, String>{};
    final phones = <String, String>{};
    if (pageIds.isNotEmpty && context.hasFeature('customers')) {
      final customerRows = await client
          .from('customers')
          .select()
          .eq('tenant_id', tenantId)
          .inFilter('id', pageIds)
          .range(0, 199)
          .timeout(const Duration(seconds: 20));
      if (generation != _generation) {
        throw const PortalFailure('Session changed. Please retry.');
      }
      for (final customerRow in customerRows) {
        final id = text(customerRow, 'id');
        if (id.isEmpty) continue;
        final name = text(customerRow, 'name');
        final phone = text(customerRow, 'phone');
        if (name.isNotEmpty) names[id] = name;
        if (phone.isNotEmpty) phones[id] = phone;
      }
    }

    return IspInvoicePage(
      invoices: [
        for (final row in rows)
          IspInvoice(
            id: text(row, 'id'),
            customerId: text(row, 'customer_id'),
            amount: number(row, 'amount'),
            paidAmount: number(row, 'paid'),
            rawStatus: text(row, 'status'),
            billingMonth: DateTime.tryParse(text(row, 'billing_month')),
            dueDate: DateTime.tryParse(text(row, 'due_date')),
            customerName: names[text(row, 'customer_id')],
            customerPhone: phones[text(row, 'customer_id')],
          ),
      ],
      total: count,
      offset: offset,
      // Pagination honesty uses the SERVER page (before the bounded refine),
      // so refined-out rows never stall "load more".
      hasMore: count >= 0
          ? offset + response.data.length < count
          : response.data.length == limit,
    );
  }

  /// Loads one invoice verified against BOTH the authenticated tenant and
  /// the requested id. A forged or cross-tenant id matches zero rows and
  /// fails closed with the same safe message as a missing invoice.
  @override
  Future<IspInvoiceDetail> loadIspInvoiceDetail(String invoiceId) async {
    await _adminGuard(permission: 'billing.view');
    final context = _context!;
    if (!context.hasFeature('billing')) {
      throw const PortalFailure('This feature is unavailable for your ISP.');
    }
    final id = invoiceId.trim();
    if (id.isEmpty || id.length > 128) {
      throw const PortalFailure('Invoice not found or no longer available.');
    }
    final tenantId = _tenantId!;
    final generation = _generation;
    final rows = await client
        .from('bills')
        .select()
        .eq('tenant_id', tenantId)
        .eq('id', id)
        .limit(1)
        .timeout(const Duration(seconds: 20));
    if (generation != _generation) {
      throw const PortalFailure('Session changed. Please retry.');
    }
    if (rows.isEmpty) {
      throw const PortalFailure('Invoice not found or no longer available.');
    }
    final row = rows.single;
    // Belt and braces: even a backend view returning a foreign row is
    // rejected when its tenant id does not match the session.
    final rowTenant = text(row, 'tenant_id');
    if (rowTenant.isNotEmpty && rowTenant != tenantId) {
      throw const PortalFailure('Invoice not found or no longer available.');
    }

    String? customerName, customerPhone;
    Plan? plan;
    final customerId = text(row, 'customer_id');
    if (customerId.isNotEmpty && context.hasFeature('customers')) {
      final customerRows = await client
          .from('customers')
          .select()
          .eq('tenant_id', tenantId)
          .eq('id', customerId)
          .limit(1)
          .timeout(const Duration(seconds: 20));
      if (generation != _generation) {
        throw const PortalFailure('Session changed. Please retry.');
      }
      if (customerRows.isNotEmpty) {
        final customer = customerRows.single;
        customerName = _optionalText(customer, 'name');
        customerPhone = _optionalText(customer, 'phone');
        final packageId = text(customer, 'package_id');
        if (packageId.isNotEmpty && context.hasFeature('packages')) {
          final packageRows = await client
              .from('packages')
              .select()
              .eq('tenant_id', tenantId)
              .eq('id', packageId)
              .limit(1)
              .timeout(const Duration(seconds: 20));
          if (generation != _generation) {
            throw const PortalFailure('Session changed. Please retry.');
          }
          if (packageRows.isNotEmpty) plan = _plan(packageRows.single);
        }
      }
    }

    // Payment rows link to the customer, not to a specific invoice (the
    // backend exposes no invoice↔payment column) — displayed as the
    // account's newest payments, never as this invoice's receipts.
    final payments = <Payment>[];
    if (customerId.isNotEmpty && context.hasFeature('payments')) {
      final paymentRows = await client
          .from('payments')
          .select()
          .eq('tenant_id', tenantId)
          .eq('customer_id', customerId)
          .order('created_at', ascending: false)
          .limit(5)
          .timeout(const Duration(seconds: 20));
      if (generation != _generation) {
        throw const PortalFailure('Session changed. Please retry.');
      }
      for (final paymentRow in paymentRows) {
        final created = DateTime.tryParse(text(paymentRow, 'created_at'));
        if (created == null) continue; // never fabricate a payment date
        payments.add(
          Payment(
            created,
            number(paymentRow, 'amount'),
            text(paymentRow, 'method'),
            id: text(paymentRow, 'id'),
            transactionId: paymentRow['transaction_id'],
            status: label(text(paymentRow, 'status')),
          ),
        );
      }
    }

    return IspInvoiceDetail(
      invoice: IspInvoice(
        id: id,
        customerId: customerId,
        amount: number(row, 'amount'),
        paidAmount: number(row, 'paid'),
        rawStatus: text(row, 'status'),
        billingMonth: DateTime.tryParse(text(row, 'billing_month')),
        dueDate: DateTime.tryParse(text(row, 'due_date')),
        customerName: customerName,
        customerPhone: customerPhone,
      ),
      package: plan,
      recentPayments: payments,
    );
  }

  /// One tenant-pinned, server-side filtered page of payments: search and
  /// status filters run inside PostgREST, the row window is bounded with
  /// `range()`, and the exact total arrives with the same request. Customer
  /// names arrive with ONE batched lookup for the page — never one query
  /// per payment (no N+1).
  @override
  Future<IspPaymentPage> loadIspPayments(IspPaymentQuery query) async {
    await _adminGuard(permission: 'payments.view');
    final context = _context!;
    if (!context.hasFeature('payments')) {
      throw const PortalFailure('This feature is unavailable for your ISP.');
    }
    final tenantId = _tenantId!;
    final generation = _generation;
    final offset = query.offset < 0 ? 0 : query.offset;
    final limit = query.limit <= 0 ? IspPaymentQuery.pageSize : query.limit;

    var request = client.from('payments').select().eq('tenant_id', tenantId);
    final customerId = query.customerId?.trim() ?? '';
    if (customerId.isNotEmpty) request = request.eq('customer_id', customerId);

    // Search resolves matching customers first (bounded to 50), then pushes
    // that id set down to the payments query; a uuid term can also match the
    // payment id directly. Nothing is ever loaded for client-side scanning.
    final term = _searchTerm(query.search);
    if (term.isNotEmpty) {
      final matches = await client
          .from('customers')
          .select('id')
          .eq('tenant_id', tenantId)
          .or(
            'name.ilike.%$term%,phone.ilike.%$term%,email.ilike.%$term%'
            '${_isUuid(term) ? ',id.eq.$term' : ''}',
          )
          .range(0, 49)
          .timeout(const Duration(seconds: 20));
      if (generation != _generation) {
        throw const PortalFailure('Session changed. Please retry.');
      }
      final ids = [
        for (final row in matches)
          if (text(row, 'id').isNotEmpty) text(row, 'id'),
      ];
      if (ids.isEmpty && !_isUuid(term)) {
        // Nothing the search could match: skip the payments request
        // entirely.
        return IspPaymentPage(
          payments: const [],
          total: 0,
          offset: offset,
          hasMore: false,
        );
      }
      if (_isUuid(term)) {
        request = request.or(
          ids.isEmpty
              ? 'id.eq.$term'
              : 'customer_id.in.(${ids.join(',')}),id.eq.$term',
        );
      } else {
        request = request.inFilter('customer_id', ids);
      }
    }

    // Status filters are exact matches pushed down to PostgREST:
    // Successful = NOT IN the failed set (the dashboard's "collected"
    // rule), Failed = failed-but-not-returned rows, Refunded = money that
    // went back to the customer. No client-side status scanning.
    switch (query.filter) {
      case IspPaymentFilter.all:
        break;
      case IspPaymentFilter.successful:
        request = request.not('status', 'in', IspPaymentStatus.failed.toList());
      case IspPaymentFilter.failed:
        request = request.inFilter(
          'status',
          IspPaymentStatus.failedOnly.toList(),
        );
      case IspPaymentFilter.refunded:
        request = request.inFilter(
          'status',
          IspPaymentStatus.returned.toList(),
        );
    }

    final response = await request
        .order('created_at', ascending: false)
        .range(offset, offset + limit - 1)
        .count(CountOption.exact)
        .timeout(const Duration(seconds: 20));
    if (generation != _generation) {
      throw const PortalFailure('Session changed. Please retry.');
    }
    final rows = response.data;
    final count = response.count;

    // One batched customer read for the whole page so every row can show
    // its customer name and phone without per-payment queries.
    final pageIds = <String>[];
    final seenIds = <String>{};
    for (final row in rows) {
      final cid = text(row, 'customer_id');
      if (cid.isNotEmpty && seenIds.add(cid)) pageIds.add(cid);
    }
    final names = <String, String>{};
    final phones = <String, String>{};
    if (pageIds.isNotEmpty && context.hasFeature('customers')) {
      final customerRows = await client
          .from('customers')
          .select()
          .eq('tenant_id', tenantId)
          .inFilter('id', pageIds)
          .range(0, 199)
          .timeout(const Duration(seconds: 20));
      if (generation != _generation) {
        throw const PortalFailure('Session changed. Please retry.');
      }
      for (final customerRow in customerRows) {
        final id = text(customerRow, 'id');
        if (id.isEmpty) continue;
        final name = text(customerRow, 'name');
        final phone = text(customerRow, 'phone');
        if (name.isNotEmpty) names[id] = name;
        if (phone.isNotEmpty) phones[id] = phone;
      }
    }

    return IspPaymentPage(
      payments: [
        for (final row in rows)
          IspPayment(
            id: text(row, 'id'),
            customerId: text(row, 'customer_id'),
            amount: number(row, 'amount'),
            rawStatus: text(row, 'status'),
            method: text(row, 'method'),
            createdAt: DateTime.tryParse(text(row, 'created_at')),
            transactionId: _optionalText(row, 'transaction_id'),
            customerName: names[text(row, 'customer_id')],
            customerPhone: phones[text(row, 'customer_id')],
          ),
      ],
      total: count,
      offset: offset,
      hasMore: count >= 0
          ? offset + response.data.length < count
          : response.data.length == limit,
    );
  }

  /// Loads one payment verified against BOTH the authenticated tenant and
  /// the requested id. A forged or cross-tenant id matches zero rows and
  /// fails closed with the same safe message as a missing payment.
  @override
  Future<IspPaymentDetail> loadIspPaymentDetail(String paymentId) async {
    await _adminGuard(permission: 'payments.view');
    final context = _context!;
    if (!context.hasFeature('payments')) {
      throw const PortalFailure('This feature is unavailable for your ISP.');
    }
    final id = paymentId.trim();
    if (id.isEmpty || id.length > 128) {
      throw const PortalFailure('Payment not found or no longer available.');
    }
    final tenantId = _tenantId!;
    final generation = _generation;
    final rows = await client
        .from('payments')
        .select()
        .eq('tenant_id', tenantId)
        .eq('id', id)
        .limit(1)
        .timeout(const Duration(seconds: 20));
    if (generation != _generation) {
      throw const PortalFailure('Session changed. Please retry.');
    }
    if (rows.isEmpty) {
      throw const PortalFailure('Payment not found or no longer available.');
    }
    final row = rows.single;
    // Belt and braces: even a backend view returning a foreign row is
    // rejected when its tenant id does not match the session.
    final rowTenant = text(row, 'tenant_id');
    if (rowTenant.isNotEmpty && rowTenant != tenantId) {
      throw const PortalFailure('Payment not found or no longer available.');
    }

    String? customerName, customerPhone;
    final customerId = text(row, 'customer_id');
    if (customerId.isNotEmpty && context.hasFeature('customers')) {
      final customerRows = await client
          .from('customers')
          .select()
          .eq('tenant_id', tenantId)
          .eq('id', customerId)
          .limit(1)
          .timeout(const Duration(seconds: 20));
      if (generation != _generation) {
        throw const PortalFailure('Session changed. Please retry.');
      }
      if (customerRows.isNotEmpty) {
        final customer = customerRows.single;
        customerName = _optionalText(customer, 'name');
        customerPhone = _optionalText(customer, 'phone');
      }
    }

    // Payment rows link to the customer, not to a specific invoice (the
    // backend exposes no invoice↔payment column) — the account's newest
    // invoices are shown as context, never as this payment's receipts.
    final invoices = <IspInvoice>[];
    if (customerId.isNotEmpty && context.hasFeature('billing')) {
      final billRows = await client
          .from('bills')
          .select()
          .eq('tenant_id', tenantId)
          .eq('customer_id', customerId)
          .order('billing_month', ascending: false)
          .limit(5)
          .timeout(const Duration(seconds: 20));
      if (generation != _generation) {
        throw const PortalFailure('Session changed. Please retry.');
      }
      for (final billRow in billRows) {
        invoices.add(
          IspInvoice(
            id: text(billRow, 'id'),
            customerId: customerId,
            amount: number(billRow, 'amount'),
            paidAmount: number(billRow, 'paid'),
            rawStatus: text(billRow, 'status'),
            billingMonth: DateTime.tryParse(text(billRow, 'billing_month')),
            dueDate: DateTime.tryParse(text(billRow, 'due_date')),
            customerName: customerName,
            customerPhone: customerPhone,
          ),
        );
      }
    }

    return IspPaymentDetail(
      payment: IspPayment(
        id: id,
        customerId: customerId,
        amount: number(row, 'amount'),
        rawStatus: text(row, 'status'),
        method: text(row, 'method'),
        createdAt: DateTime.tryParse(text(row, 'created_at')),
        transactionId: _optionalText(row, 'transaction_id'),
        customerName: customerName,
        customerPhone: customerPhone,
      ),
      recentInvoices: invoices,
    );
  }

  /// Bounded post-check for the due workspace: the invoice must still owe
  /// something, still be collectible and satisfy the selected date bucket
  /// (column comparisons PostgREST cannot express). It never widens the
  /// server-filtered page — only rows already fetched are re-checked.
  static bool _dueRowMatches(
    Map<String, dynamic> row,
    IspDueFilter filter,
    DateTime now,
  ) {
    final remaining = IspDashboardSnapshot.outstandingOf(
      number(row, 'amount'),
      number(row, 'paid'),
    );
    if (remaining <= 0) return false;
    final raw = text(row, 'status');
    if (IspInvoiceStatus.isNonCollectible(raw)) return false;
    if (filter == IspDueFilter.all) return true;
    final due = DateTime.tryParse(text(row, 'due_date'));
    if (due == null) return false;
    final days = IspInvoiceStatus.daysOverdue(
      rawStatus: raw,
      remaining: remaining,
      dueDate: due,
      now: now,
    );
    return switch (filter) {
      IspDueFilter.all => true,
      IspDueFilter.dueToday => days == null && IspDueRules.sameDay(due, now),
      IspDueFilter.overdue => days != null,
      IspDueFilter.over7 => days != null && days >= 7,
      IspDueFilter.over30 => days != null && days >= 30,
    };
  }

  /// One tenant-pinned, server-side filtered page of the collections
  /// workspace: settled and non-collectible invoices are excluded inside
  /// PostgREST, every due-date filter is pushed down as a `due_date`
  /// bound, the row window is bounded with `range()`, and customer plus
  /// package context arrives with ONE batched lookup per page — never one
  /// query per due row (no N+1).
  @override
  Future<IspDuePage> loadIspDues(IspDueQuery query) async {
    await _adminGuard(permission: 'billing.view');
    final context = _context!;
    if (!context.hasFeature('billing')) {
      throw const PortalFailure('This feature is unavailable for your ISP.');
    }
    final tenantId = _tenantId!;
    final generation = _generation;
    final offset = query.offset < 0 ? 0 : query.offset;
    final limit = query.limit <= 0 ? IspDueQuery.pageSize : query.limit;

    var request = client
        .from('bills')
        .select()
        .eq('tenant_id', tenantId)
        // Never "due": settled (`paid`) and non-collectible invoices are
        // excluded server-side from the one shared set.
        .not('status', 'in', IspDueRules.neverDue.toList());

    // Search resolves matching customers first (bounded to 50), then
    // pushes that id set down to the bills query; a uuid term can also
    // match the invoice id directly (the column is a uuid, so a non-uuid
    // literal is never sent). Nothing is ever loaded for scanning.
    final term = _searchTerm(query.search);
    if (term.isNotEmpty) {
      final matches = await client
          .from('customers')
          .select('id')
          .eq('tenant_id', tenantId)
          .or(
            'name.ilike.%$term%,phone.ilike.%$term%,email.ilike.%$term%'
            '${_isUuid(term) ? ',id.eq.$term' : ''}',
          )
          .range(0, 49)
          .timeout(const Duration(seconds: 20));
      if (generation != _generation) {
        throw const PortalFailure('Session changed. Please retry.');
      }
      final ids = [
        for (final row in matches)
          if (text(row, 'id').isNotEmpty) text(row, 'id'),
      ];
      if (ids.isEmpty && !_isUuid(term)) {
        // Nothing the search could match: skip the bills request entirely.
        return IspDuePage(items: const [], offset: offset, hasMore: false);
      }
      if (_isUuid(term)) {
        request = request.or(
          ids.isEmpty
              ? 'id.eq.$term'
              : 'customer_id.in.(${ids.join(',')}),id.eq.$term',
        );
      } else {
        request = request.inFilter('customer_id', ids);
      }
    }

    // Due-date filters: one calendar-day bound each (date-only, so no
    // timezone drift inside the day).
    final today = IspDueRules.dateOnly(DateTime.now());
    switch (query.filter) {
      case IspDueFilter.all:
        break;
      case IspDueFilter.dueToday:
        request = request.eq('due_date', _dateOnly(today));
      case IspDueFilter.overdue:
        request = request.lt('due_date', _dateOnly(today));
      case IspDueFilter.over7:
        request = request.lt(
          'due_date',
          IspDueRules.dueOnOrBeforeThreshold(today, 7),
        );
      case IspDueFilter.over30:
        request = request.lt(
          'due_date',
          IspDueRules.dueOnOrBeforeThreshold(today, 30),
        );
    }

    // Oldest obligation first: the collections workspace follows up on
    // the most overdue accounts before current ones.
    final rows = await request
        .order('due_date', ascending: true)
        .range(offset, offset + limit - 1)
        .timeout(const Duration(seconds: 20));
    if (generation != _generation) {
      throw const PortalFailure('Session changed. Please retry.');
    }

    // The refined conditions (still owing, collectible, right bucket) are
    // not expressible in PostgREST, so the bounded server page is refined
    // here — never a full-table read.
    final now = DateTime.now();
    final dueRows = [
      for (final row in rows)
        if (_dueRowMatches(row, query.filter, now)) row,
    ];

    // One batched customer read for the whole page (name, phone, service
    // status and package link) — no per-row queries.
    final pageIds = <String>[];
    final seenIds = <String>{};
    for (final row in dueRows) {
      final cid = text(row, 'customer_id');
      if (cid.isNotEmpty && seenIds.add(cid)) pageIds.add(cid);
    }
    final names = <String, String>{};
    final phones = <String, String>{};
    final statuses = <String, String>{};
    final packageOfCustomer = <String, String>{};
    final packageIds = <String>[];
    final seenPackages = <String>{};
    if (pageIds.isNotEmpty && context.hasFeature('customers')) {
      final customerRows = await client
          .from('customers')
          .select()
          .eq('tenant_id', tenantId)
          .inFilter('id', pageIds)
          .range(0, 199)
          .timeout(const Duration(seconds: 20));
      if (generation != _generation) {
        throw const PortalFailure('Session changed. Please retry.');
      }
      for (final customerRow in customerRows) {
        final id = text(customerRow, 'id');
        if (id.isEmpty) continue;
        final name = text(customerRow, 'name');
        final phone = text(customerRow, 'phone');
        final status = text(customerRow, 'status');
        final packageId = text(customerRow, 'package_id');
        if (name.isNotEmpty) names[id] = name;
        if (phone.isNotEmpty) phones[id] = phone;
        if (status.isNotEmpty) statuses[id] = status;
        if (packageId.isNotEmpty) {
          packageOfCustomer[id] = packageId;
          if (seenPackages.add(packageId)) packageIds.add(packageId);
        }
      }
    }

    // One batched package read for the page's package names (only when the
    // plan enables the packages feature).
    final packageNames = <String, String>{};
    if (packageIds.isNotEmpty && context.hasFeature('packages')) {
      final packageRows = await client
          .from('packages')
          .select()
          .eq('tenant_id', tenantId)
          .inFilter('id', packageIds)
          .range(0, 199)
          .timeout(const Duration(seconds: 20));
      if (generation != _generation) {
        throw const PortalFailure('Session changed. Please retry.');
      }
      for (final packageRow in packageRows) {
        final id = text(packageRow, 'id');
        if (id.isEmpty) continue;
        final name = text(packageRow, 'name');
        if (name.isNotEmpty) packageNames[id] = name;
      }
    }

    return IspDuePage(
      items: [
        for (final row in dueRows)
          IspDueItem(
            invoiceId: text(row, 'id'),
            customerId: text(row, 'customer_id'),
            invoiceTotal: number(row, 'amount'),
            paidAmount: number(row, 'paid'),
            rawStatus: text(row, 'status'),
            dueDate: DateTime.tryParse(text(row, 'due_date')),
            billingMonth: DateTime.tryParse(text(row, 'billing_month')),
            customerName: names[text(row, 'customer_id')],
            customerPhone: phones[text(row, 'customer_id')],
            customerStatus: statuses[text(row, 'customer_id')],
            packageName:
                packageNames[packageOfCustomer[text(row, 'customer_id')]],
          ),
      ],
      offset: offset,
      // Pagination honesty uses the SERVER page (before the bounded
      // refine), so refined-out rows never stall "load more".
      hasMore: rows.length == limit,
    );
  }

  /// Internal control-flow for [recordPayment]: every business outcome
  /// leaves as a typed [RecordPaymentResult], never as a raw backend error.
  static Never _abort(RecordPaymentResult result) =>
      throw _RecordPaymentAbort(result);

  /// Records one manual collection against a tenant invoice.
  ///
  /// Backend contract (migration 202610070016): the ONLY mutation is the
  /// atomic `record_tenant_payment` RPC. The server locks the invoice,
  /// verifies identity/tenant/plan gates/money, applies the credit and
  /// inserts the ledger row in ONE transaction — so the client issues
  /// exactly one request and has no rollback, re-read or fallback-write
  /// path at all.
  ///
  /// 1. fail closed on a malformed amount or idempotency key (before any
  ///    request);
  /// 2. guard session, role, tenant and `payments.create`;
  /// 3. ONE `rpc('record_tenant_payment', …)` whose typed envelope
  ///    (`{ok, code, idempotent_replay, message, invoice, payment,
  ///    customer}`) already carries the CANONICAL post-write invoice;
  /// 4. map `code` to a [RecordPaymentResult] — every business outcome
  ///    stays a value, never a raw backend error.
  ///
  /// The request's idempotency key makes a retry of an attempt that
  /// already landed resolve as a replayed success instead of a second
  /// collection, so [RecordPaymentState.partialFailure] (and the old
  /// client-side compensation) can no longer occur.
  @override
  Future<RecordPaymentResult> recordPayment(
    RecordPaymentRequest request,
  ) async {
    try {
      return await _recordPayment(request.sanitized());
    } on _RecordPaymentAbort catch (abort) {
      return abort.result;
    } on PortalFailure catch (failure) {
      final message = failure.message;
      final denied =
          message.contains('permission') || message.contains('sign in');
      return RecordPaymentResult(
        state: denied
            ? RecordPaymentState.unauthorized
            : RecordPaymentState.backendError,
        message: message,
      );
    } on PostgrestException catch (error) {
      final code = error.code ?? '';
      final message = error.message;
      final denied =
          code == '42501' ||
          code == '401' ||
          code == 'PGRST301' ||
          message.contains('permission denied') ||
          message.contains('Authentication required') ||
          message.contains('Forbidden');
      return RecordPaymentResult(
        state: denied
            ? RecordPaymentState.unauthorized
            : RecordPaymentState.backendError,
        message: denied
            ? 'You do not have permission to record payments. '
                  'Contact your ISP administrator.'
            : 'The payment could not be recorded. Please try again.',
      );
    } on TimeoutException {
      return const RecordPaymentResult(
        state: RecordPaymentState.backendError,
        message: 'The payment could not be recorded. Please try again.',
      );
    } catch (_) {
      return const RecordPaymentResult(
        state: RecordPaymentState.backendError,
        message: 'The payment could not be recorded. Please try again.',
      );
    }
  }

  /// The single-mutation path: local validation, the data-layer guard, and
  /// exactly ONE atomic RPC. No invoice/customer re-read, no conditional
  /// UPDATE, no compensating rollback — the server owns all of that now.
  Future<RecordPaymentResult> _recordPayment(
    RecordPaymentRequest request,
  ) async {
    final invoiceId = request.invoiceId;
    final customerId = request.customerId;
    if (invoiceId.isEmpty ||
        invoiceId.length > 128 ||
        customerId.isEmpty ||
        customerId.length > 128) {
      _abort(
        const RecordPaymentResult(
          state: RecordPaymentState.validationFailed,
          message: 'Payment request is invalid. Please reopen the invoice.',
        ),
      );
    }
    // Malformed amounts fail before a single backend request.
    final amountError = RecordPaymentRules.amountError(request.amount);
    if (amountError != null) {
      _abort(
        RecordPaymentResult(
          state: RecordPaymentState.validationFailed,
          message: amountError,
        ),
      );
    }
    final cents = RecordPaymentRules.centsOf(request.amount)!;
    // A key the uuid column could never store must fail here, not in a
    // round-trip to the backend.
    final idempotencyKey = request.idempotencyKey;
    if (!RecordPaymentRules.isUuid(idempotencyKey)) {
      _abort(
        const RecordPaymentResult(
          state: RecordPaymentState.validationFailed,
          message: 'Payment request is invalid. Please reopen the invoice.',
        ),
      );
    }

    await _adminGuard(permission: RecordPaymentAccess.permission);
    final context = _context!;
    if (!context.hasFeature('payments')) {
      _abort(
        const RecordPaymentResult(
          state: RecordPaymentState.featureDisabled,
          message: 'This feature is unavailable for your ISP.',
        ),
      );
    }
    final generation = _generation;
    final reference = request.transactionId;
    final paidAt = request.paidAt;

    final dynamic response = await client
        .rpc(
          'record_tenant_payment',
          params: <String, dynamic>{
            'p_invoice_id': invoiceId,
            'p_customer_id': customerId,
            'p_amount_cents': cents,
            'p_method': request.method.backendValue,
            'p_idempotency_key': idempotencyKey,
            if (reference != null && reference.isNotEmpty)
              'p_transaction_id': reference,
            if (paidAt != null) 'p_paid_at': paidAt.toUtc().toIso8601String(),
          },
        )
        .timeout(const Duration(seconds: 20));
    if (generation != _generation) {
      _abort(
        const RecordPaymentResult(
          state: RecordPaymentState.backendError,
          message: 'Session changed. Please retry.',
        ),
      );
    }

    final envelope = response is Map
        ? Map<String, dynamic>.from(response)
        : null;
    if (envelope == null) {
      _abort(
        const RecordPaymentResult(
          state: RecordPaymentState.backendError,
          message:
              'The payment could not be recorded. No changes were saved. '
              'Please try again.',
        ),
      );
    }
    return _paymentOutcome(envelope);
  }

  /// Maps the RPC's stable typed envelope to a [RecordPaymentResult].
  /// Identity, tenant, plan gates and money were already validated inside
  /// the RPC — this only translates `code` and carries the canonical rows
  /// through untouched.
  RecordPaymentResult _paymentOutcome(Map<String, dynamic> envelope) {
    final code = envelope['code']?.toString() ?? '';
    final replay = envelope['idempotent_replay'] == true;
    final serverMessage = envelope['message']?.toString() ?? '';
    final message = serverMessage.isEmpty
        ? 'The payment could not be recorded. No changes were saved. '
              'Please try again.'
        : serverMessage;

    String? customerName, customerPhone;
    final customer = envelope['customer'];
    if (customer is Map) {
      final row = Map<String, dynamic>.from(customer);
      customerName = _optionalText(row, 'name');
      customerPhone = _optionalText(row, 'phone');
    }
    final invoiceJson = envelope['invoice'];
    final invoice = invoiceJson is Map
        ? _recordInvoice(
            Map<String, dynamic>.from(invoiceJson),
            customerName: customerName,
            customerPhone: customerPhone,
          )
        : null;
    final paymentJson = envelope['payment'];
    final payment = paymentJson is Map
        ? _canonicalPayment(Map<String, dynamic>.from(paymentJson))
        : null;

    RecordPaymentResult outcome(
      RecordPaymentState state, {
      bool replayed = false,
    }) => RecordPaymentResult(
      state: state,
      message: message,
      invoice: invoice,
      payment: payment,
      idempotentReplay: replayed,
    );

    return switch (code) {
      'applied' => outcome(RecordPaymentState.success, replayed: replay),
      'idempotent_replay' => outcome(
        RecordPaymentState.success,
        replayed: true,
      ),
      'validation_failed' => outcome(RecordPaymentState.validationFailed),
      'invoice_not_found' => outcome(RecordPaymentState.invoiceNotFound),
      'already_settled' => outcome(RecordPaymentState.alreadySettled),
      'amount_exceeds_due' => outcome(RecordPaymentState.amountExceedsDue),
      'duplicate_reference' ||
      'idempotency_conflict' => outcome(RecordPaymentState.duplicate),
      // Plan gates the server refused BEFORE (or instead of) any write: a
      // retry cannot succeed until the ISP's plan/subscription changes.
      'feature_disabled' ||
      'restricted' => outcome(RecordPaymentState.featureDisabled),
      'backend_error' => outcome(RecordPaymentState.backendError),
      _ => outcome(
        envelope['ok'] == true
            ? RecordPaymentState.success
            : RecordPaymentState.backendError,
        replayed: envelope['ok'] == true && replay,
      ),
    };
  }

  /// Invoice view built strictly from a canonical backend row.
  IspInvoice _recordInvoice(
    Map<String, dynamic> row, {
    String? customerName,
    String? customerPhone,
  }) => IspInvoice(
    id: text(row, 'id'),
    customerId: text(row, 'customer_id'),
    amount: number(row, 'amount'),
    paidAmount: number(row, 'paid'),
    rawStatus: text(row, 'status'),
    billingMonth: DateTime.tryParse(text(row, 'billing_month')),
    dueDate: DateTime.tryParse(text(row, 'due_date')),
    customerName: customerName,
    customerPhone: customerPhone,
  );

  /// Payment view of a canonical ledger row; null when the backend gave no
  /// parseable date (never fabricated).
  Payment? _canonicalPayment(Map<String, dynamic>? row) {
    if (row == null) return null;
    final created = DateTime.tryParse(text(row, 'created_at'));
    if (created == null) return null;
    return Payment(
      created,
      number(row, 'amount'),
      text(row, 'method'),
      id: text(row, 'id'),
      transactionId: row['transaction_id'],
      status: label(text(row, 'status')),
    );
  }

  /// Fallback when the backend envelope carries no message. Never claims
  /// "not saved" as a fact: these mutations are not idempotency-keyed, so a
  /// timeout can race a committed write — the copy asks the user to refresh
  /// FIRST instead of inviting a blind duplicate submit.
  static const String _customerUncertainMessage =
      'Connection problem — the change may not have been saved. Refresh to '
      'confirm before trying again.';

  /// Local validation → data-layer guard → feature pre-check → ONE atomic
  /// RPC. Every business outcome is a typed [CustomerMutationResult]; raw
  /// backend errors are translated, never surfaced. The tenant id NEVER
  /// travels: the server resolves it from the membership.
  Future<CustomerMutationResult> _mutateCustomer({
    required String rpcName,
    required String permission,
    String? customerId,
    required CustomerMutationDraft draft,
  }) async {
    final normalized = draft.sanitized();
    final validation = normalized.validate();
    if (validation != null) {
      return CustomerMutationResult(
        state: CustomerMutationState.validationFailed,
        message: validation,
      );
    }
    final id = customerId?.trim() ?? '';
    if (customerId != null && !CustomerMutationRules.isUuid(id)) {
      // A malformed id can only come from a caller bug; fail closed HERE
      // instead of letting PostgREST answer 22P02.
      return const CustomerMutationResult(
        state: CustomerMutationState.validationFailed,
        message: 'Customer not found or no longer available.',
      );
    }
    await _adminGuard(permission: permission);
    final context = _context!;
    if (!context.hasFeature('customers')) {
      return const CustomerMutationResult(
        state: CustomerMutationState.featureDisabled,
        message: 'This feature is unavailable for your ISP.',
      );
    }
    final generation = _generation;
    final response = await _rpc(rpcName, <String, dynamic>{
      if (customerId != null) 'p_customer_id': id,
      'p_name': normalized.name,
      'p_phone': normalized.phone,
      'p_email': normalized.email,
      'p_address': normalized.address,
      'p_area': normalized.area,
      'p_package_id': normalized.packageId,
      // Create only: update_tenant_customer deliberately has NO status
      // parameter — a stray named argument would fail the whole call, and
      // status moves exclusively through [setCustomerStatus].
      if (rpcName == 'create_tenant_customer') 'p_status': normalized.status,
      'p_expiry_date': normalized.expiryDate == null
          ? null
          : _dateOnly(normalized.expiryDate!),
      'p_connection_date': normalized.connectionDate == null
          ? null
          : _dateOnly(normalized.connectionDate!),
      'p_billing_day': normalized.billingDay,
      'p_monthly_fee': normalized.monthlyFee,
      'p_notes': normalized.notes,
    });
    if (generation != _generation) {
      return const CustomerMutationResult(
        state: CustomerMutationState.backendError,
        message: 'Session changed. Please retry.',
      );
    }
    final envelope = _asMap(response);
    if (envelope == null) {
      return const CustomerMutationResult(
        state: CustomerMutationState.backendError,
        message: _customerUncertainMessage,
      );
    }
    return _customerOutcome(envelope);
  }

  /// Maps the stable `{ok, code, message, customer}` envelope of
  /// create/update to a typed result — identity, tenant, plan gates and
  /// every field were already validated INSIDE the server transaction.
  CustomerMutationResult _customerOutcome(Map<String, dynamic> envelope) {
    final code = envelope['code']?.toString() ?? '';
    final serverMessage = envelope['message']?.toString() ?? '';
    final message = serverMessage.isEmpty
        ? _customerUncertainMessage
        : serverMessage;
    String? id, name;
    final customer = _asMap(envelope['customer']);
    if (customer != null) {
      id = _optionalText(customer, 'id');
      name = _optionalText(customer, 'name');
    }
    CustomerMutationResult outcome(CustomerMutationState state) =>
        CustomerMutationResult(
          state: state,
          message: message,
          customerId: id,
          customerName: name,
        );
    return switch (code) {
      'applied' => outcome(CustomerMutationState.success),
      'validation_failed' => outcome(CustomerMutationState.validationFailed),
      'invalid_status' => outcome(CustomerMutationState.invalidStatus),
      'invalid_package' => outcome(CustomerMutationState.invalidPackage),
      'permission_denied' => outcome(CustomerMutationState.permissionDenied),
      'feature_disabled' => outcome(CustomerMutationState.featureDisabled),
      'restricted' => outcome(CustomerMutationState.restricted),
      'limit_reached' => outcome(CustomerMutationState.limitReached),
      'not_found' => outcome(CustomerMutationState.customerNotFound),
      'duplicate' => outcome(CustomerMutationState.duplicateCustomer),
      'backend_error' => outcome(CustomerMutationState.backendError),
      _ => outcome(
        envelope['ok'] == true
            ? CustomerMutationState.success
            : CustomerMutationState.backendError,
      ),
    };
  }

  /// Guard/transport failures → typed values (never thrown at the UI).
  CustomerMutationResult _customerGuardFailure(PortalFailure failure) {
    final message = failure.message;
    if (message.contains('permission')) {
      return CustomerMutationResult(
        state: CustomerMutationState.permissionDenied,
        message: message,
      );
    }
    if (message.contains('feature is unavailable')) {
      return CustomerMutationResult(
        state: CustomerMutationState.featureDisabled,
        message: message,
      );
    }
    if (message.contains('sign in')) {
      return CustomerMutationResult(
        state: CustomerMutationState.unauthorized,
        message: message,
      );
    }
    return CustomerMutationResult(
      state: CustomerMutationState.backendError,
      message: message,
    );
  }

  /// SQLSTATE/raised-message mapping. The REUSED
  /// `set_customer_service_status` RPC raises plain messages (Forbidden,
  /// Unknown service status, Customer unavailable, Subscription
  /// restricted); the atomic create/update RPCs raise 42501 only for
  /// authentication (`Authentication required`, `No active ISP
  /// membership`).
  CustomerMutationResult _customerPostgrestFailure(PostgrestException error) {
    final code = error.code ?? '';
    final raw = error.message;
    if (code == '42501' || code == '401' || code == 'PGRST301') {
      if (raw.contains('Authentication required')) {
        return const CustomerMutationResult(
          state: CustomerMutationState.unauthorized,
          message: 'Please sign in again.',
        );
      }
      if (raw.contains('No active ISP membership')) {
        return const CustomerMutationResult(
          state: CustomerMutationState.tenantMismatch,
          message:
              'This account is not linked to an active ISP workspace. '
              'Contact your ISP administrator.',
        );
      }
      if (raw.contains('Forbidden') || raw.contains('permission denied')) {
        return const CustomerMutationResult(
          state: CustomerMutationState.permissionDenied,
          message:
              'You do not have permission to change customers. Contact your '
              'ISP administrator.',
        );
      }
      return const CustomerMutationResult(
        state: CustomerMutationState.unauthorized,
        message: 'Please sign in again.',
      );
    }
    if (raw.contains('Unknown service status')) {
      return const CustomerMutationResult(
        state: CustomerMutationState.invalidStatus,
        message: 'Unknown service status.',
      );
    }
    if (raw.contains('Customer unavailable')) {
      return const CustomerMutationResult(
        state: CustomerMutationState.customerNotFound,
        message: 'Customer not found or no longer available.',
      );
    }
    if (raw.contains('Subscription restricted')) {
      return CustomerMutationResult(
        state: CustomerMutationState.restricted,
        message: raw,
      );
    }
    if (raw.contains('Forbidden') || raw.contains('permission denied')) {
      return const CustomerMutationResult(
        state: CustomerMutationState.permissionDenied,
        message:
            'You do not have permission to change customers. Contact your '
            'ISP administrator.',
      );
    }
    return const CustomerMutationResult(
      state: CustomerMutationState.backendError,
      message: _customerUncertainMessage,
    );
  }

  @override
  Future<CustomerMutationResult> createCustomer(
    CustomerMutationDraft draft,
  ) async {
    try {
      return await _mutateCustomer(
        rpcName: 'create_tenant_customer',
        permission: CustomerMutationAccess.createPermission,
        draft: draft,
      );
    } on PortalFailure catch (failure) {
      return _customerGuardFailure(failure);
    } on PostgrestException catch (error) {
      return _customerPostgrestFailure(error);
    } on TimeoutException {
      return const CustomerMutationResult(
        state: CustomerMutationState.backendError,
        message: _customerUncertainMessage,
      );
    } catch (_) {
      return const CustomerMutationResult(
        state: CustomerMutationState.backendError,
        message: _customerUncertainMessage,
      );
    }
  }

  @override
  Future<CustomerMutationResult> updateCustomer(
    String customerId,
    CustomerMutationDraft draft,
  ) async {
    try {
      return await _mutateCustomer(
        rpcName: 'update_tenant_customer',
        permission: CustomerMutationAccess.editPermission,
        customerId: customerId,
        draft: draft,
      );
    } on PortalFailure catch (failure) {
      return _customerGuardFailure(failure);
    } on PostgrestException catch (error) {
      return _customerPostgrestFailure(error);
    } on TimeoutException {
      return const CustomerMutationResult(
        state: CustomerMutationState.backendError,
        message: _customerUncertainMessage,
      );
    } catch (_) {
      return const CustomerMutationResult(
        state: CustomerMutationState.backendError,
        message: _customerUncertainMessage,
      );
    }
  }

  @override
  Future<CustomerMutationResult> setCustomerStatus(
    String customerId,
    String status,
  ) async {
    try {
      final id = customerId.trim();
      final next = status.trim().toLowerCase();
      if (!CustomerMutationRules.isUuid(id)) {
        return const CustomerMutationResult(
          state: CustomerMutationState.validationFailed,
          message: 'Customer not found or no longer available.',
        );
      }
      if (!CustomerMutationRules.isServiceStatus(next)) {
        return const CustomerMutationResult(
          state: CustomerMutationState.invalidStatus,
          message: 'Unknown service status.',
        );
      }
      await _adminGuard(permission: CustomerMutationAccess.statusPermission);
      final context = _context!;
      if (!context.hasFeature('customers')) {
        return const CustomerMutationResult(
          state: CustomerMutationState.featureDisabled,
          message: 'This feature is unavailable for your ISP.',
        );
      }
      final generation = _generation;
      await _rpc('set_customer_service_status', {
        'target': id,
        'next_status': next,
      });
      if (generation != _generation) {
        return const CustomerMutationResult(
          state: CustomerMutationState.backendError,
          message: 'Session changed. Please retry.',
        );
      }
      // void RPC: reaching here without an exception IS the applied write.
      return CustomerMutationResult(
        state: CustomerMutationState.success,
        message: 'Service status updated.',
        customerId: id,
      );
    } on PortalFailure catch (failure) {
      return _customerGuardFailure(failure);
    } on PostgrestException catch (error) {
      return _customerPostgrestFailure(error);
    } on TimeoutException {
      return const CustomerMutationResult(
        state: CustomerMutationState.backendError,
        message: _customerUncertainMessage,
      );
    } catch (_) {
      return const CustomerMutationResult(
        state: CustomerMutationState.backendError,
        message: _customerUncertainMessage,
      );
    }
  }

  /// Package picker source for the customer form: every package of THIS
  /// tenant (same batched read the customer list uses for names), sorted by
  /// name. Empty when the packages feature is off — the field is optional
  /// server-side, so nothing is fabricated either way.
  @override
  Future<List<Plan>> loadIspPackages() async {
    await _adminGuard(permission: 'customers.view');
    final context = _context!;
    if (!context.hasFeature('packages')) return const [];
    final generation = _generation;
    final rows = await _dashboardRows('packages');
    if (generation != _generation) {
      throw const PortalFailure('Session changed. Please retry.');
    }
    return rows.map(_plan).toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
  }

  // --- Phase 15: tenant staff & permissions (list / add / edit / status).
  // Every call goes through `_adminGuard` and ONE SECURITY DEFINER RPC
  // that derives the tenant from the caller's membership; tenant ids and
  // role names never travel from the client, and every outcome is a typed
  // [StaffMutationResult] — raw backend errors are never surfaced. -----
  static const String _staffUncertainMessage =
      'Unable to update staff. Please try again.';
  static const String _staffNotFoundMessage =
      'Staff member not found or no longer available.';

  IspStaffSummary _staffSummary(Map<String, dynamic> row) {
    final permissions = <String>{};
    final rawPermissions = row['permissions'];
    if (rawPermissions is Iterable) {
      for (final key in rawPermissions) {
        final normalized = key?.toString().trim().toLowerCase() ?? '';
        if (normalized.isNotEmpty) permissions.add(normalized);
      }
    }
    return IspStaffSummary(
      id: text(row, 'membership_id'),
      userId: _optionalText(row, 'user_id'),
      name: text(row, 'name'),
      email: _optionalText(row, 'email'),
      phone: _optionalText(row, 'phone'),
      role: text(row, 'role'),
      status: text(row, 'status').trim().toLowerCase() == 'active'
          ? 'active'
          : 'inactive',
      permissions: permissions,
      joinedAt: DateTime.tryParse(text(row, 'joined_at')),
    );
  }

  /// One bounded, server-side filtered page of the tenant's staff. The
  /// tenant always comes from the verified membership (the RPC takes no
  /// tenant parameter), so a staff query can only ever touch the
  /// signed-in ISP's rows.
  @override
  Future<IspStaffPage> loadIspStaff(IspStaffQuery query) async {
    await _adminGuard(permission: StaffAccess.viewPermission);
    final generation = _generation;
    final response = await _rpc('tenant_staff_list', {
      // LIKE wildcards and escapes are stripped INSIDE the RPC, so user
      // text is passed through as-is (never as PostgREST grammar).
      'p_search': query.search.trim(),
      'p_status': query.status,
      'p_offset': query.offset < 0 ? 0 : query.offset,
      'p_limit': query.limit <= 0
          ? IspStaffQuery.pageSize
          : query.limit.clamp(1, IspStaffQuery.maxPageSize).toInt(),
    });
    if (generation != _generation) {
      throw const PortalFailure('Session changed. Please retry.');
    }
    final envelope = _asMap(response);
    if (envelope == null) {
      throw const PortalFailure(
        'Staff list is unavailable right now. Please retry.',
      );
    }
    final members = <IspStaffSummary>[];
    final rawItems = envelope['items'];
    if (rawItems is List) {
      for (final raw in rawItems) {
        final row = _asMap(raw);
        if (row == null) continue;
        final member = _staffSummary(row);
        if (member.id.isNotEmpty) members.add(member);
      }
    }
    final total = (envelope['total'] as num?)?.toInt() ?? members.length;
    final offset = (envelope['offset'] as num?)?.toInt() ?? query.offset;
    final hasMore =
        envelope['has_more'] == true || offset + members.length < total;
    return IspStaffPage(
      members: members,
      total: total,
      offset: offset,
      hasMore: hasMore,
    );
  }

  /// One staff member resolved from the SAME authorized, tenant-pinned
  /// list (bounded walk of 200-row pages, at most five). A forged or
  /// cross-tenant id matches nothing and fails closed with the identical
  /// not-found message — existence never leaks.
  @override
  Future<IspStaffSummary> loadIspStaffDetail(String staffId) async {
    final id = staffId.trim().toLowerCase();
    if (!CustomerMutationRules.isUuid(id)) {
      throw const PortalFailure(_staffNotFoundMessage);
    }
    var offset = 0;
    for (var attempt = 0; attempt < 5; attempt++) {
      final page = await loadIspStaff(
        IspStaffQuery(offset: offset, limit: IspStaffQuery.maxPageSize),
      );
      for (final member in page.members) {
        if (member.id == id) return member;
      }
      if (!page.hasMore || page.members.isEmpty) break;
      offset += page.members.length;
    }
    throw const PortalFailure(_staffNotFoundMessage);
  }

  /// Adds/invites ONE staff member: NO password is ever collected — the
  /// existing verified My ISP Auth identity is linked, exactly like the
  /// established provisioning contract. Validation runs here first (same
  /// ladder), then the guard, then the atomic RPC.
  @override
  Future<StaffMutationResult> addTenantStaff(StaffInviteDraft draft) async {
    try {
      final normalized = draft.sanitized();
      final validation = normalized.validate();
      if (validation != null) {
        return StaffMutationResult(
          state: StaffMutationState.validationFailed,
          message: validation,
        );
      }
      await _adminGuard(permission: StaffAccess.managePermission);
      final generation = _generation;
      final response = await _rpc('add_tenant_staff', {
        'p_email': normalized.email,
        'p_name': normalized.name,
        'p_role': normalized.role,
        'p_permissions': normalized.permissions.toList()..sort(),
      });
      if (generation != _generation) {
        return const StaffMutationResult(
          state: StaffMutationState.backendError,
          message: 'Session changed. Please retry.',
        );
      }
      final envelope = _asMap(response);
      if (envelope == null) {
        return const StaffMutationResult(
          state: StaffMutationState.backendError,
          message: _staffUncertainMessage,
        );
      }
      return _staffOutcome(envelope);
    } on PortalFailure catch (failure) {
      return _staffGuardFailure(failure);
    } on PostgrestException catch (error) {
      return _staffPostgrestFailure(error);
    } on TimeoutException {
      return const StaffMutationResult(
        state: StaffMutationState.backendError,
        message: _staffUncertainMessage,
      );
    } catch (_) {
      return const StaffMutationResult(
        state: StaffMutationState.backendError,
        message: _staffUncertainMessage,
      );
    }
  }

  /// Updates ONE member's permission set. Unknown identifiers fail HERE
  /// with the same message the backend CHECK would raise, so the UI can
  /// never silently save a different set than it displays.
  @override
  Future<StaffMutationResult> updateStaffPermissions(
    String staffId,
    Set<String> permissions,
  ) async {
    try {
      final id = staffId.trim().toLowerCase();
      if (!CustomerMutationRules.isUuid(id)) {
        return const StaffMutationResult(
          state: StaffMutationState.validationFailed,
          message: _staffNotFoundMessage,
        );
      }
      final grants = {
        for (final key in permissions)
          if (key.trim().toLowerCase().isNotEmpty) key.trim().toLowerCase(),
      };
      if (!grants.every(IspStaffPermissions.isKnown)) {
        return const StaffMutationResult(
          state: StaffMutationState.validationFailed,
          message: 'Unknown permission in the selection.',
        );
      }
      await _adminGuard(permission: StaffAccess.managePermission);
      final generation = _generation;
      final response = await _rpc('update_tenant_staff_permissions', {
        'p_target': id,
        'p_permissions': grants.toList()..sort(),
      });
      if (generation != _generation) {
        return const StaffMutationResult(
          state: StaffMutationState.backendError,
          message: 'Session changed. Please retry.',
        );
      }
      final envelope = _asMap(response);
      if (envelope == null) {
        return const StaffMutationResult(
          state: StaffMutationState.backendError,
          message: _staffUncertainMessage,
        );
      }
      return _staffOutcome(envelope);
    } on PortalFailure catch (failure) {
      return _staffGuardFailure(failure);
    } on PostgrestException catch (error) {
      return _staffPostgrestFailure(error);
    } on TimeoutException {
      return const StaffMutationResult(
        state: StaffMutationState.backendError,
        message: _staffUncertainMessage,
      );
    } catch (_) {
      return const StaffMutationResult(
        state: StaffMutationState.backendError,
        message: _staffUncertainMessage,
      );
    }
  }

  /// Enables/disables ONE member. Disabling is NOT a list cosmetic: the
  /// RPC flips `tenant_users.status` AND `admin_users.active` together, so
  /// the affected account fails closed on its very next backend call
  /// (current_tenant_id() → null, tenant_context() → null). Sessions that
  /// are already open are not force-closed instantly — the NEXT backend
  /// call of that session fails (documented limitation).
  @override
  Future<StaffMutationResult> setStaffStatus(
    String staffId, {
    required bool enabled,
  }) async {
    try {
      final id = staffId.trim().toLowerCase();
      if (!CustomerMutationRules.isUuid(id)) {
        return const StaffMutationResult(
          state: StaffMutationState.validationFailed,
          message: _staffNotFoundMessage,
        );
      }
      await _adminGuard(permission: StaffAccess.managePermission);
      final generation = _generation;
      final response = await _rpc('set_tenant_staff_status', {
        'p_target': id,
        'p_enabled': enabled,
      });
      if (generation != _generation) {
        return const StaffMutationResult(
          state: StaffMutationState.backendError,
          message: 'Session changed. Please retry.',
        );
      }
      final envelope = _asMap(response);
      if (envelope == null) {
        return const StaffMutationResult(
          state: StaffMutationState.backendError,
          message: _staffUncertainMessage,
        );
      }
      return _staffOutcome(envelope);
    } on PortalFailure catch (failure) {
      return _staffGuardFailure(failure);
    } on PostgrestException catch (error) {
      return _staffPostgrestFailure(error);
    } on TimeoutException {
      return const StaffMutationResult(
        state: StaffMutationState.backendError,
        message: _staffUncertainMessage,
      );
    } catch (_) {
      return const StaffMutationResult(
        state: StaffMutationState.backendError,
        message: _staffUncertainMessage,
      );
    }
  }

  /// Maps the stable `{ok, code, message, staff_id, …}` envelopes of the
  /// four staff RPCs to a typed result — tenant, authority, self/owner/
  /// last-admin protection and every field were already enforced INSIDE
  /// the server transaction.
  StaffMutationResult _staffOutcome(Map<String, dynamic> envelope) {
    final code = envelope['code']?.toString() ?? '';
    final serverMessage = envelope['message']?.toString() ?? '';
    final message = serverMessage.isEmpty
        ? _staffUncertainMessage
        : serverMessage;
    final staffId = _optionalText(envelope, 'staff_id');
    final status = _optionalText(envelope, 'status');
    Set<String>? permissions;
    final rawPermissions = envelope['permissions'];
    if (rawPermissions is Iterable) {
      permissions = {
        for (final key in rawPermissions)
          if (key.toString().trim().isNotEmpty)
            key.toString().trim().toLowerCase(),
      };
    }
    StaffMutationResult outcome(StaffMutationState state) =>
        StaffMutationResult(
          state: state,
          message: message,
          staffId: staffId,
          permissions: permissions,
          status: status,
        );
    return switch (code) {
      'applied' => outcome(StaffMutationState.success),
      'validation_failed' => outcome(StaffMutationState.validationFailed),
      'permission_denied' => outcome(StaffMutationState.permissionDenied),
      'identity_required' => outcome(StaffMutationState.identityRequired),
      'duplicate' => outcome(StaffMutationState.duplicate),
      'self_not_allowed' => outcome(StaffMutationState.selfNotAllowed),
      'protected' => outcome(StaffMutationState.protected),
      'last_admin' => outcome(StaffMutationState.lastAdmin),
      'not_found' => outcome(StaffMutationState.staffNotFound),
      _ => outcome(
        envelope['ok'] == true
            ? StaffMutationState.success
            : StaffMutationState.backendError,
      ),
    };
  }

  /// Guard/transport failures → typed values (never thrown at the UI).
  StaffMutationResult _staffGuardFailure(PortalFailure failure) {
    final message = failure.message;
    if (message.contains('permission')) {
      return StaffMutationResult(
        state: StaffMutationState.permissionDenied,
        message: message,
      );
    }
    if (message.contains('sign in')) {
      return StaffMutationResult(
        state: StaffMutationState.unauthorized,
        message: message,
      );
    }
    return StaffMutationResult(
      state: StaffMutationState.backendError,
      message: message,
    );
  }

  /// SQLSTATE/raised-message mapping (the staff RPCs raise 42501 only for
  /// authentication: `Authentication required`, `Forbidden`).
  StaffMutationResult _staffPostgrestFailure(PostgrestException error) {
    final code = error.code ?? '';
    final raw = error.message;
    if (code == '42501' || code == '401' || code == 'PGRST301') {
      if (raw.contains('Forbidden') || raw.contains('permission denied')) {
        return const StaffMutationResult(
          state: StaffMutationState.permissionDenied,
          message: 'You do not have permission to manage staff.',
        );
      }
      if (raw.contains('Authentication required')) {
        return const StaffMutationResult(
          state: StaffMutationState.unauthorized,
          message: 'Please sign in again.',
        );
      }
      return const StaffMutationResult(
        state: StaffMutationState.unauthorized,
        message: 'Please sign in again.',
      );
    }
    if (raw.contains('Authentication required')) {
      return const StaffMutationResult(
        state: StaffMutationState.unauthorized,
        message: 'Please sign in again.',
      );
    }
    return const StaffMutationResult(
      state: StaffMutationState.backendError,
      message: _staffUncertainMessage,
    );
  }

  // ---------------------------------------------------------------------
  // Phase 16: tenant-scoped reports & analytics.
  //
  // Every report is ONE SECURITY DEFINER RPC that aggregates server-side
  // inside the caller's tenant (the signatures carry NO tenant parameter —
  // the tenant always comes from the verified membership), so the client
  // receives exact totals plus a bounded 50-row preview and never
  // downloads production rows to compute a KPI. Range instants are
  // half-open [from, to) computed from LOCAL day boundaries, with the
  // client's UTC offset attached for timezone-safe chart bucketing.
  // ---------------------------------------------------------------------

  /// Row cap every report preview uses (the backend clamps independently).
  static const int _reportRowLimit = 50;

  /// The one reports gate + envelope fetch shared by all seven RPCs:
  /// `_adminGuard(permission: 'reports.view')` runs BEFORE any report
  /// request (a denied caller issues zero report calls), and a payload
  /// that is not a map fails closed instead of fabricating zeros.
  Future<Map<String, dynamic>> _reportEnvelope(
    String rpc,
    Map<String, dynamic> params,
  ) async {
    await _adminGuard(permission: IspReportAccess.viewPermission);
    final generation = _generation;
    final response = await _rpc(rpc, params);
    if (generation != _generation) {
      throw const PortalFailure('Session changed. Please retry.');
    }
    final envelope = _asMap(response);
    if (envelope == null) {
      throw const PortalFailure(
        'Reports are unavailable right now. Please retry.',
      );
    }
    return envelope;
  }

  @override
  Future<IspCollectionReport> loadIspCollectionReport(
    IspReportRange range,
  ) async => IspCollectionReport.fromEnvelope(
    await _reportEnvelope('tenant_collection_report', {
      'p_from': range.fromUtcIso,
      'p_to': range.toUtcIso,
      'p_offset_minutes': range.offsetMinutes,
    }),
  );

  @override
  Future<IspDueReport> loadIspDueReport({String filter = 'all'}) async {
    // Only the backend's documented age buckets travel; anything else
    // falls back to the superset 'all' (never a fabricated subset).
    const known = {'all', 'due_today', 'overdue', 'over7', 'over30'};
    final normalized = filter.trim().toLowerCase();
    return IspDueReport.fromEnvelope(
      await _reportEnvelope('tenant_due_report', {
        'p_as_of': IspReportRange.localToday(),
        'p_filter': known.contains(normalized) ? normalized : 'all',
      }),
    );
  }

  @override
  Future<IspCustomerReport> loadIspCustomerReport(IspReportRange range) async =>
      IspCustomerReport.fromEnvelope(
        await _reportEnvelope('tenant_customer_report', {
          'p_from': range.fromUtcIso,
          'p_to': range.toUtcIso,
          'p_offset_minutes': range.offsetMinutes,
        }),
      );

  @override
  Future<IspBillingReport> loadIspBillingReport(IspReportRange range) async =>
      // Invoices are anchored by billing_month, so this report takes LOCAL
      // calendar dates (inclusive both ends) instead of instants.
      IspBillingReport.fromEnvelope(
        await _reportEnvelope('tenant_billing_report', {
          'p_from': range.fromDate,
          'p_to': range.toDate,
          'p_as_of': IspReportRange.localToday(),
        }),
      );

  @override
  Future<IspPaymentReport> loadIspPaymentReport(IspReportRange range) async =>
      IspPaymentReport.fromEnvelope(
        await _reportEnvelope('tenant_payment_report', {
          'p_from': range.fromUtcIso,
          'p_to': range.toUtcIso,
          'p_offset_minutes': range.offsetMinutes,
        }),
      );

  @override
  Future<IspPackageReport> loadIspPackageReport() async =>
      IspPackageReport.fromEnvelope(
        await _reportEnvelope('tenant_package_report', const {}),
      );

  @override
  Future<IspActivityReport> loadIspActivityReport(IspReportRange range) async =>
      IspActivityReport.fromEnvelope(
        await _reportEnvelope('tenant_activity_report', {
          'p_from': range.fromUtcIso,
          'p_to': range.toUtcIso,
          // The activity report caps ROWS (no timezone bucketing), never
          // an offset — its third parameter is p_limit.
          'p_limit': _reportRowLimit,
        }),
      );

  /// The platform reports gate: a resolved SUPER ADMIN context (staff need
  /// `reports.view`, the app-side mirror of the backend's
  /// `require_platform_permission('reports')`) bound to the current auth
  /// user. Tenant roles, customers and unresolved contexts fail closed
  /// with NO platform RPC issued — the route guard stays authoritative for
  /// routing; this is the data-layer defense behind it.
  Future<void> _platformReportGuard() async {
    final context = _context;
    if (context == null ||
        !context.isResolved ||
        (context.role != AppRole.superAdmin &&
            context.role != AppRole.superAdminEmployee) ||
        _userId != client.auth.currentUser?.id) {
      throw const PortalFailure('Please sign in again.');
    }
    if (context.role.requiresExplicitPermission &&
        !context.can(IspReportAccess.viewPermission)) {
      throw const PortalFailure(
        'You do not have permission to open this section.',
      );
    }
  }

  /// One platform-wide overview: `platform_read('overview')` (flat metric
  /// map) plus the optional `platform_automation_health()` roll-up. Both
  /// carry NO tenant parameter — the backend derives platform authority
  /// from `platform_admins` alone. A non-map/non-list payload fails closed
  /// instead of fabricating zeros; the health RPC's absence degrades to a
  /// null section the screen omits, never to invented rows.
  @override
  Future<PlatformReportOverview> loadPlatformReportOverview() async {
    await _platformReportGuard();
    final generation = _generation;
    final overview = _asMap(
      await _rpc('platform_read', {
        'section': 'overview',
        'filters': <String, dynamic>{},
      }),
    );
    if (overview == null) {
      throw const PortalFailure(
        'Reports are unavailable right now. Please retry.',
      );
    }
    Object? health;
    try {
      health = await _rpc('platform_automation_health');
    } on PostgrestException {
      // Optional section only: an older backend without the RPC must not
      // blank the whole screen — automation stays null (omitted), while
      // the authoritative overview metrics still render.
      health = null;
    }
    if (generation != _generation) {
      throw const PortalFailure('Session changed. Please retry.');
    }
    return PlatformReportOverview.fromEnvelopes(
      overview: overview,
      automation: health,
    );
  }

  // ---------------------------------------------------------------------------
  // Phase 17: tenant-scoped Income & Expense bookkeeping.
  //
  // Every call is ONE gated SECURITY DEFINER RPC — the expense tables are
  // revoked from the API roles, so there is no table fallback to drift into.
  // Reads throw [PortalFailure] (the screens render the standard retry
  // state); mutations always come back as a typed [ExpenseMutationResult],
  // because the backend answers business failures as `{ok:false, code}`.
  // No feature flag exists for expenses (permission-only, like Staff), so
  // `hasFeature` is deliberately never consulted here.
  // ---------------------------------------------------------------------------

  /// Guard → one RPC → generation check → envelope. The permission travels
  /// with the call (view for reads, create/edit for writes) so a caller
  /// without that exact grant issues ZERO backend calls.
  Future<Map<String, dynamic>> _expenseEnvelope(
    String rpc,
    Map<String, dynamic> params, {
    required String permission,
  }) async {
    await _adminGuard(permission: permission);
    final generation = _generation;
    final response = await _rpc(rpc, params);
    if (generation != _generation) {
      throw const PortalFailure('Session changed. Please retry.');
    }
    final envelope = _asMap(response);
    if (envelope == null) {
      throw const PortalFailure(
        'Expenses are unavailable right now. Please retry.',
      );
    }
    return envelope;
  }

  static List<Map<String, dynamic>> _expenseRows(Object? value) => [
    if (value is List)
      for (final item in value)
        if (item is Map) Map<String, dynamic>.from(item),
  ];

  /// The shared mutation failure mapper: a guard/authorization failure
  /// becomes `unauthorized` with the honest permission copy; anything else
  /// keeps the scope-specific fallback. Never a fabricated success.
  static ExpenseMutationResult _expenseFailure(
    Object error, {
    required String fallback,
  }) {
    const deniedMessage =
        'You do not have permission to manage expenses. '
        'Contact your ISP administrator.';
    if (error is PortalFailure) {
      final message = error.message;
      final denied =
          message.contains('permission') || message.contains('sign in');
      return ExpenseMutationResult(
        state: denied
            ? ExpenseMutationState.unauthorized
            : ExpenseMutationState.backendError,
        message: denied ? deniedMessage : message,
      );
    }
    if (error is PostgrestException) {
      final code = error.code ?? '';
      final message = error.message;
      final denied =
          code == '42501' ||
          code == '401' ||
          code == 'PGRST301' ||
          message.contains('permission denied') ||
          message.contains('Authentication required') ||
          message.contains('Forbidden');
      return ExpenseMutationResult(
        state: denied
            ? ExpenseMutationState.unauthorized
            : ExpenseMutationState.backendError,
        message: denied ? deniedMessage : fallback,
      );
    }
    return ExpenseMutationResult(
      state: ExpenseMutationState.backendError,
      message: fallback,
    );
  }

  @override
  Future<IspExpensePage> loadIspExpenses(IspExpenseQuery query) async {
    final offset = query.offset < 0 ? 0 : query.offset;
    final limit = query.limit <= 0 ? IspExpenseQuery.pageSize : query.limit;
    final categoryId = query.categoryId?.trim() ?? '';
    final term = query.search.trim();
    final params = <String, dynamic>{
      'p_from': query.from?.toUtc().toIso8601String(),
      'p_to': query.to?.toUtc().toIso8601String(),
      'p_category_id': categoryId.isEmpty ? null : categoryId,
      'p_method': query.method?.trim(),
      'p_status': query.status.rpcValue,
      'p_search': term.isEmpty ? null : term,
      'p_limit': limit,
      'p_offset': offset,
    };
    // The approval filter exists on the 202610090002 signature only and
    // defaults to 'all' server-side, so it is added ONLY when actually
    // narrowing (the approval queue's query) — every other call site
    // keeps the exact pre-approval request shape.
    final approval = query.approvalFilter;
    if (approval != null) params['p_approval'] = approval;
    final envelope = await _expenseEnvelope(
      'tenant_expense_list',
      params,
      permission: ExpenseAccess.viewPermission,
    );
    final rows = [
      for (final row in _expenseRows(envelope['rows'])) IspExpense.fromRow(row),
    ];
    // Exact count for the active filters; -1 when the backend did not
    // supply one, so the UI falls back to the loaded row count instead of
    // inventing a total.
    final totalRaw = envelope['total'];
    final exactTotal = totalRaw is num
        ? totalRaw.toInt()
        : int.tryParse(totalRaw?.toString() ?? '') ?? -1;
    return IspExpensePage(
      expenses: rows,
      total: exactTotal,
      offset: offset,
      hasMore: exactTotal >= 0 && offset + rows.length < exactTotal,
    );
  }

  @override
  Future<List<IspExpenseCategory>> loadIspExpenseCategories({
    bool includeArchived = false,
  }) async {
    final envelope = await _expenseEnvelope('tenant_expense_categories', {
      'p_include_archived': includeArchived,
    }, permission: ExpenseAccess.viewPermission);
    return [
      for (final row in _expenseRows(envelope['categories']))
        IspExpenseCategory.fromRow(row),
    ];
  }

  @override
  Future<IspExpenseReport> loadIspExpenseReport(IspReportRange range) async =>
      IspExpenseReport.fromEnvelope(
        await _expenseEnvelope('tenant_expense_report', {
          'p_from': range.fromUtcIso,
          'p_to': range.toUtcIso,
          'p_offset_minutes': range.offsetMinutes,
        }, permission: ExpenseAccess.viewPermission),
      );

  @override
  Future<ExpenseMutationResult> saveExpense(ExpenseDraft draft) async {
    final normalized = draft.sanitized();
    final validation = normalized.validate();
    if (validation != null) {
      return ExpenseMutationResult(
        state: ExpenseMutationState.validationFailed,
        message: validation,
      );
    }
    try {
      final envelope = await _expenseEnvelope(
        'tenant_expense_save',
        {
          'p_id': normalized.trimmedId,
          'p_category_id': normalized.categoryId?.isEmpty == true
              ? null
              : normalized.categoryId,
          'p_amount_cents': normalized.amountCents,
          'p_method': normalized.method,
          'p_spent_at': normalized.spentAt.toUtc().toIso8601String(),
          'p_description': normalized.description,
          'p_note': normalized.note?.isEmpty == true ? null : normalized.note,
        },
        permission: normalized.isCreate
            ? ExpenseAccess.createPermission
            : ExpenseAccess.editPermission,
      );
      return ExpenseMutationResult.fromEnvelope(envelope);
    } catch (error) {
      return _expenseFailure(
        error,
        fallback: 'The expense could not be saved. Please try again.',
      );
    }
  }

  @override
  Future<ExpenseMutationResult> voidExpense(String expenseId) async {
    final id = expenseId.trim();
    if (!CustomerMutationRules.isUuid(id)) {
      return const ExpenseMutationResult(
        state: ExpenseMutationState.notFound,
        message: 'Expense not found or no longer available.',
      );
    }
    try {
      final envelope = await _expenseEnvelope('tenant_expense_void', {
        'p_id': id,
      }, permission: ExpenseAccess.editPermission);
      return ExpenseMutationResult.fromEnvelope(envelope);
    } catch (error) {
      return _expenseFailure(
        error,
        fallback: 'The expense could not be voided. Please try again.',
      );
    }
  }

  @override
  Future<ExpenseMutationResult> saveExpenseCategory(
    ExpenseCategoryDraft draft,
  ) async {
    final normalized = draft.sanitized();
    final validation = normalized.validate();
    if (validation != null) {
      return ExpenseMutationResult(
        state: ExpenseMutationState.validationFailed,
        message: validation,
      );
    }
    try {
      final envelope = await _expenseEnvelope(
        'tenant_expense_category_save',
        {
          'p_id': normalized.id,
          'p_name': normalized.name,
          'p_description': normalized.description,
          'p_active': normalized.active,
        },
        permission: normalized.isCreate
            ? ExpenseAccess.createPermission
            : ExpenseAccess.editPermission,
      );
      return ExpenseMutationResult.fromEnvelope(envelope);
    } catch (error) {
      return _expenseFailure(
        error,
        fallback: 'The category could not be saved. Please try again.',
      );
    }
  }

  // ---------------------------------------------------------------------------
  // Phase 17: the tenant Finance workspace — accounts, income books, the
  // approval decision, the true tenant P&L and the read-only journal.
  //
  // Every call is ONE gated SECURITY DEFINER RPC (migration 202610090002 /
  // 0003) — the finance tables are revoked from the API roles, so there is
  // no table fallback to drift into. Reads throw [PortalFailure] (the
  // screens render the standard retry state); mutations always come back
  // as a typed result, because the backend answers business failures as
  // `{ok:false, code}`. Permission checks run BEFORE the RPC where the
  // client can know them (zero backend calls for a caller without the
  // grant), and PostgreSQL re-checks the same gate on every single call —
  // the client check is convenience, never the boundary.
  // ---------------------------------------------------------------------------

  /// Guard → one RPC → generation check → envelope (finance twin of
  /// [_expenseEnvelope] with the finance error copy).
  Future<Map<String, dynamic>> _financeEnvelope(
    String rpc,
    Map<String, dynamic> params, {
    required String permission,
  }) async {
    await _adminGuard(permission: permission);
    return _financeCall(rpc, params);
  }

  /// One generation-checked RPC → envelope, without its own guard (the
  /// caller already ran the matching gate).
  Future<Map<String, dynamic>> _financeCall(
    String rpc,
    Map<String, dynamic> params,
  ) async {
    final generation = _generation;
    final response = await _rpc(rpc, params);
    if (generation != _generation) {
      throw const PortalFailure('Session changed. Please retry.');
    }
    final envelope = _asMap(response);
    if (envelope == null) {
      throw const PortalFailure(
        'Finance data is unavailable right now. Please retry.',
      );
    }
    return envelope;
  }

  /// Null/empty id → null, so a create draft can never send an empty
  /// string into a uuid parameter.
  static String? _uuidOrNull(String? id) {
    final value = id?.trim() ?? '';
    return value.isEmpty ? null : value;
  }

  /// True for the backend's hard authorization failures. Deliberately
  /// message-checked on top of 42501: that code also carries HONEST data
  /// failures like `Payment account not found`, which must not be
  /// misreported as a permission problem.
  static bool _isDenied(Object error) {
    if (error is PortalFailure) {
      final message = error.message.toLowerCase();
      return message.contains('permission') || message.contains('sign in');
    }
    if (error is PostgrestException) {
      final code = error.code ?? '';
      final message = error.message.toLowerCase();
      return code == '401' ||
          code == '403' ||
          code == 'PGRST301' ||
          (code == '42501' &&
              (message.contains('permission denied') ||
                  message.contains('authentication required') ||
                  message.contains('forbidden')));
    }
    return false;
  }

  /// Safe copy for a hard failure: [PortalFailure] messages are already
  /// user-facing; everything else keeps the scope-specific fallback —
  /// never a raw backend error.
  static String _safeOrFallback(Object error, String fallback) =>
      error is PortalFailure && !_isDenied(error) ? error.message : fallback;

  @override
  Future<IspFinanceContext> loadIspFinanceContext() async {
    // `finance_view_tenant()`: owner/admin OR expenses.view OR income.view.
    await _adminGuard(
      anyOfPermissions: const {
        IspStaffPermissions.expensesView,
        IspStaffPermissions.incomeView,
      },
    );
    final envelope = await _financeCall('tenant_finance_context', const {});
    final context = IspFinanceContext.fromEnvelope(envelope);
    if (!context.isUsable) {
      throw const PortalFailure(
        'The finance workspace needs an active staff membership with income '
        'or expense viewing rights. Contact your ISP administrator.',
      );
    }
    return context;
  }

  @override
  Future<List<IspFinanceAccount>> loadIspFinanceAccounts({
    bool includeArchived = false,
  }) async {
    // Read gate is `finance_view_tenant()`: owner/admin OR expenses.view
    // OR income.view — the guard runs in its OR form so an income-only
    // employee is admitted exactly like the backend admits them.
    await _adminGuard(
      anyOfPermissions: const {
        IspStaffPermissions.expensesView,
        IspStaffPermissions.incomeView,
      },
    );
    final envelope = await _financeCall('tenant_finance_accounts', {
      'p_include_archived': includeArchived,
    });
    return _accountsFrom(envelope);
  }

  List<IspFinanceAccount> _accountsFrom(Map<String, dynamic> envelope) {
    if (envelope['ok'] != true) {
      throw PortalFailure(
        envelope['message']?.toString().trim().isNotEmpty == true
            ? envelope['message'].toString().trim()
            : 'Accounts are unavailable right now. Please retry.',
      );
    }
    return [
      for (final row in _expenseRows(envelope['accounts']))
        IspFinanceAccount.fromRow(row),
    ];
  }

  @override
  Future<AccountMutationResult> saveFinanceAccount(
    FinanceAccountDraft draft,
  ) async {
    final normalized = draft.sanitized();
    final validation = normalized.validate();
    if (validation != null) {
      return AccountMutationResult(
        state: AccountMutationState.validationFailed,
        message: validation,
      );
    }
    // `require_finance_admin()` = owner/admin authority ONLY (grants never
    // widen it): a caller without it issues ZERO backend calls.
    if (!FinanceAccess.canManageAccounts(_context)) {
      return AccountMutationResult.denied();
    }
    try {
      final envelope = await _financeEnvelope('tenant_finance_account_save', {
        'p_id': _uuidOrNull(normalized.id),
        'p_name': normalized.name,
        'p_kind': normalized.kind,
        'p_opening_cents': normalized.isCreate ? normalized.openingCents : null,
        'p_overdraft_cents': normalized.overdraftCents,
        'p_active': normalized.active,
      }, permission: IspStaffPermissions.dashboardView);
      return AccountMutationResult.fromEnvelope(envelope);
    } catch (error) {
      if (_isDenied(error)) return AccountMutationResult.denied();
      return AccountMutationResult(
        state: AccountMutationState.backendError,
        message: _safeOrFallback(
          error,
          'The account could not be saved. Please try again.',
        ),
      );
    }
  }

  @override
  Future<AccountMutationResult> setExpenseApprovalRequired({
    required bool required,
  }) async {
    // Same owner/admin-only gate as the account writes.
    if (!FinanceAccess.canManageAccounts(_context)) {
      return AccountMutationResult.denied();
    }
    try {
      final envelope = await _financeEnvelope('tenant_finance_settings', {
        'p_approval_required': required,
      }, permission: IspStaffPermissions.dashboardView);
      return AccountMutationResult.fromEnvelope(envelope);
    } catch (error) {
      if (_isDenied(error)) return AccountMutationResult.denied();
      return AccountMutationResult(
        state: AccountMutationState.backendError,
        message: _safeOrFallback(
          error,
          'The approval setting could not be saved. Please try again.',
        ),
      );
    }
  }

  @override
  Future<List<IspIncomeCategory>> loadIspIncomeCategories({
    bool includeArchived = false,
  }) async {
    final envelope = await _financeEnvelope('tenant_income_categories', {
      'p_include_archived': includeArchived,
    }, permission: IspStaffPermissions.incomeView);
    if (envelope['ok'] != true) {
      throw const PortalFailure(
        'Income categories are unavailable right now. Please retry.',
      );
    }
    return [
      for (final row in _expenseRows(envelope['categories']))
        IspIncomeCategory.fromRow(row),
    ];
  }

  @override
  Future<IncomeMutationResult> saveIncomeCategory(
    IncomeCategoryDraft draft,
  ) async {
    final normalized = draft.sanitized();
    final validation = normalized.validate();
    if (validation != null) {
      return IncomeMutationResult(
        state: IncomeMutationState.validationFailed,
        message: validation,
      );
    }
    try {
      final envelope = await _financeEnvelope(
        'tenant_income_category_save',
        {
          'p_id': _uuidOrNull(normalized.id),
          'p_name': normalized.name,
          'p_description': normalized.description?.isEmpty == true
              ? null
              : normalized.description,
          'p_active': normalized.active,
        },
        permission: normalized.isCreate
            ? IspStaffPermissions.incomeCreate
            : IspStaffPermissions.incomeEdit,
      );
      return IncomeMutationResult.fromEnvelope(envelope);
    } catch (error) {
      return IncomeMutationResult(
        state: _isDenied(error)
            ? IncomeMutationState.unauthorized
            : IncomeMutationState.backendError,
        message: _isDenied(error)
            ? 'You do not have permission to manage income categories. '
                  'Contact your ISP administrator.'
            : _safeOrFallback(
                error,
                'The category could not be saved. Please try again.',
              ),
      );
    }
  }

  @override
  Future<IspIncomePage> loadIspIncomes(IspIncomeQuery query) async {
    final offset = query.offset < 0 ? 0 : query.offset;
    final limit = query.limit <= 0 ? IspIncomeQuery.pageSize : query.limit;
    final categoryId = query.categoryId?.trim() ?? '';
    final accountId = query.accountId?.trim() ?? '';
    final term = query.search.trim();
    final envelope = await _financeEnvelope('tenant_income_list', {
      'p_from': query.from?.toUtc().toIso8601String(),
      'p_to': query.to?.toUtc().toIso8601String(),
      'p_category_id': categoryId.isEmpty ? null : categoryId,
      'p_method': query.method?.trim(),
      'p_account_id': accountId.isEmpty ? null : accountId,
      'p_status': query.status.rpcValue,
      'p_search': term.isEmpty ? null : term,
      'p_limit': limit,
      'p_offset': offset,
    }, permission: IspStaffPermissions.incomeView);
    if (envelope['ok'] != true) {
      throw const PortalFailure(
        'Income is unavailable right now. Please retry.',
      );
    }
    final rows = [
      for (final row in _expenseRows(envelope['rows'])) IspIncome.fromRow(row),
    ];
    // Exact count for the active filters; -1 when the backend did not
    // supply one, so the UI falls back to the loaded row count instead of
    // inventing a total.
    final totalRaw = envelope['total'];
    final exactTotal = totalRaw is num
        ? totalRaw.toInt()
        : int.tryParse(totalRaw?.toString() ?? '') ?? -1;
    return IspIncomePage(
      incomes: rows,
      total: exactTotal,
      offset: offset,
      hasMore: exactTotal >= 0 && offset + rows.length < exactTotal,
    );
  }

  @override
  Future<IncomeMutationResult> saveIncome(IncomeDraft draft) async {
    final normalized = draft.sanitized();
    final validation = normalized.validate();
    if (validation != null) {
      return IncomeMutationResult(
        state: IncomeMutationState.validationFailed,
        message: validation,
      );
    }
    try {
      final envelope = await _financeEnvelope(
        'tenant_income_save',
        {
          'p_id': _uuidOrNull(normalized.id),
          'p_category_id': _uuidOrNull(normalized.categoryId),
          'p_amount_cents': normalized.amountCents,
          'p_method': normalized.method,
          'p_account_id': _uuidOrNull(normalized.accountId),
          'p_received_at': normalized.receivedAt.toUtc().toIso8601String(),
          'p_description': normalized.description,
          'p_reference': normalized.reference?.isEmpty == true
              ? null
              : normalized.reference,
          'p_note': normalized.note?.isEmpty == true ? null : normalized.note,
        },
        permission: normalized.isCreate
            ? IspStaffPermissions.incomeCreate
            : IspStaffPermissions.incomeEdit,
      );
      return IncomeMutationResult.fromEnvelope(envelope);
    } catch (error) {
      return IncomeMutationResult(
        state: _isDenied(error)
            ? IncomeMutationState.unauthorized
            : IncomeMutationState.backendError,
        message: _isDenied(error)
            ? 'You do not have permission to manage income. '
                  'Contact your ISP administrator.'
            : _safeOrFallback(
                error,
                'The income could not be saved. Please try again.',
              ),
      );
    }
  }

  @override
  Future<IncomeMutationResult> voidIncome(String incomeId) async {
    final id = incomeId.trim();
    if (!CustomerMutationRules.isUuid(id)) {
      return const IncomeMutationResult(
        state: IncomeMutationState.notFound,
        message: 'Income not found or no longer available.',
      );
    }
    try {
      final envelope = await _financeEnvelope('tenant_income_void', {
        'p_id': id,
      }, permission: IspStaffPermissions.incomeEdit);
      return IncomeMutationResult.fromEnvelope(envelope);
    } catch (error) {
      return IncomeMutationResult(
        state: _isDenied(error)
            ? IncomeMutationState.unauthorized
            : IncomeMutationState.backendError,
        message: _isDenied(error)
            ? 'You do not have permission to manage income. '
                  'Contact your ISP administrator.'
            : _safeOrFallback(
                error,
                'The income could not be voided. Please try again.',
              ),
      );
    }
  }

  @override
  Future<IspPnlReport> loadIspPnlReport(IspReportRange range) async {
    // Mirror the TRIPLE gate of `tenant_pnl_report` (reports.view AND
    // expenses.view AND income.view) BEFORE any call, so a staff member
    // missing one grant issues ZERO backend requests. Admins pass all
    // three by owner/admin authority, exactly like the backend.
    final context = _context;
    if (context != null &&
        context.isResolved &&
        context.role.requiresExplicitPermission &&
        !(context.can(IspStaffPermissions.reportsView) &&
            context.can(IspStaffPermissions.expensesView) &&
            context.can(IspStaffPermissions.incomeView))) {
      throw const PortalFailure(
        'You do not have permission to view profit & loss. It needs the '
        'reports, expenses and income grants.',
      );
    }
    final envelope = await _financeEnvelope('tenant_pnl_report', {
      'p_from': range.fromUtcIso,
      'p_to': range.toUtcIso,
      'p_offset_minutes': range.offsetMinutes,
    }, permission: IspStaffPermissions.reportsView);
    if (envelope['ok'] != true) {
      throw const PortalFailure(
        'Profit & loss is unavailable for this range. Please retry or '
        'choose another range.',
      );
    }
    return IspPnlReport.fromEnvelope(envelope);
  }

  @override
  Future<ApprovalMutationResult> decideExpense(
    String expenseId, {
    required ExpenseDecision decision,
    String? note,
  }) async {
    final id = expenseId.trim();
    if (!CustomerMutationRules.isUuid(id)) {
      return const ApprovalMutationResult(
        state: ApprovalMutationState.notFound,
        message: 'Expense not found or no longer available.',
      );
    }
    // `require_expenses('expenses.approve')` — without the grant (and
    // without owner/admin authority) ZERO backend calls are issued. The
    // backend independently refuses any row the caller may not decide;
    // its row-level policy stays the real boundary for self-approval.
    if (!FinanceAccess.canApprove(_context)) {
      return ApprovalMutationResult.denied();
    }
    final trimmedNote = note?.trim() ?? '';
    try {
      final envelope = await _financeEnvelope('tenant_expense_approve', {
        'p_id': id,
        'p_decision': decision == ExpenseDecision.approve
            ? 'approve'
            : 'reject',
        'p_note': trimmedNote.isEmpty ? null : trimmedNote,
      }, permission: IspStaffPermissions.expensesApprove);
      return ApprovalMutationResult.fromEnvelope(envelope);
    } catch (error) {
      if (_isDenied(error)) return ApprovalMutationResult.denied();
      return ApprovalMutationResult(
        state: ApprovalMutationState.backendError,
        message: _safeOrFallback(
          error,
          'The decision could not be saved. Please try again.',
        ),
      );
    }
  }

  // ---------------------------------------------------------------------
  // Ledger: the authorized journal. Each active source is fetched in
  // ≤100-row chunks up to the merged window (top-K of a merge of two
  // date-sorted lists is always contained in the top-K of each list),
  // merged date-descending, then sliced to the requested page. Totals are
  // the two EXACT backend counts — summed, never re-counted client-side.
  // ---------------------------------------------------------------------

  /// Top-[needed] income rows under the ledger filters, chunked at the
  /// backend's 100-row cap. Returns (rows, exactTotal).
  Future<(List<IspIncome>, int)> _ledgerIncome(
    IspLedgerQuery query,
    int needed,
  ) async {
    final rows = <IspIncome>[];
    var total = -1;
    final term = query.search.trim();
    while (rows.length < needed) {
      final envelope = await _financeEnvelope('tenant_income_list', {
        'p_from': query.from?.toUtc().toIso8601String(),
        'p_to': query.to?.toUtc().toIso8601String(),
        // The account filter exists on the income book ONLY — never
        // pretended for expense rows.
        'p_account_id': query.scope == IspLedgerScope.income
            ? _uuidOrNull(query.accountId)
            : null,
        'p_status': 'all',
        'p_search': term.isEmpty ? null : term,
        'p_limit': (needed - rows.length).clamp(1, 100),
        'p_offset': rows.length,
      }, permission: IspStaffPermissions.incomeView);
      if (envelope['ok'] != true) {
        throw const PortalFailure(
          'Income is unavailable right now. Please retry.',
        );
      }
      if (total < 0) {
        final totalRaw = envelope['total'];
        total = totalRaw is num
            ? totalRaw.toInt()
            : int.tryParse(totalRaw?.toString() ?? '') ?? -1;
      }
      final chunk = [
        for (final row in _expenseRows(envelope['rows']))
          IspIncome.fromRow(row),
      ];
      if (chunk.isEmpty) break;
      rows.addAll(chunk);
      if (total >= 0 && rows.length >= total) break;
    }
    return (rows, total);
  }

  /// Top-[needed] expense rows under the ledger filters (same chunking).
  /// Returns (rows, exactTotal).
  Future<(List<IspExpense>, int)> _ledgerExpenses(
    IspLedgerQuery query,
    int needed,
  ) async {
    final rows = <IspExpense>[];
    var total = -1;
    final term = query.search.trim();
    while (rows.length < needed) {
      final envelope = await _financeEnvelope('tenant_expense_list', {
        'p_from': query.from?.toUtc().toIso8601String(),
        'p_to': query.to?.toUtc().toIso8601String(),
        'p_status': 'all',
        'p_search': term.isEmpty ? null : term,
        'p_limit': (needed - rows.length).clamp(1, 100),
        'p_offset': rows.length,
      }, permission: IspStaffPermissions.expensesView);
      if (envelope['ok'] != true) {
        throw const PortalFailure(
          'Expenses are unavailable right now. Please retry.',
        );
      }
      if (total < 0) {
        final totalRaw = envelope['total'];
        total = totalRaw is num
            ? totalRaw.toInt()
            : int.tryParse(totalRaw?.toString() ?? '') ?? -1;
      }
      final chunk = [
        for (final row in _expenseRows(envelope['rows']))
          IspExpense.fromRow(row),
      ];
      if (chunk.isEmpty) break;
      rows.addAll(chunk);
      if (total >= 0 && rows.length >= total) break;
    }
    return (rows, total);
  }

  @override
  Future<IspLedgerPage> loadIspLedger(IspLedgerQuery query) async {
    final offset = query.offset < 0 ? 0 : query.offset;
    final limit = query.limit <= 0 ? IspLedgerQuery.pageSize : query.limit;
    if (offset > IspLedgerQuery.maxOffset) {
      throw const PortalFailure(
        'This is as far back as the journal pages. Narrow the date range '
        'to reach older records.',
      );
    }
    final wantIncome = query.scope != IspLedgerScope.expense;
    final wantExpense = query.scope != IspLedgerScope.income;

    // Guards FIRST: a caller missing a book's grant issues ZERO row calls
    // for that book, and the combined scope fails closed rather than
    // showing a partial journal.
    if (wantIncome) {
      await _adminGuard(permission: IspStaffPermissions.incomeView);
    }
    if (wantExpense) {
      await _adminGuard(permission: IspStaffPermissions.expensesView);
    }

    final needed = offset + limit;
    final income = wantIncome
        ? await _ledgerIncome(query, needed)
        : (<IspIncome>[], 0);
    final expense = wantExpense
        ? await _ledgerExpenses(query, needed)
        : (<IspExpense>[], 0);

    // Merge the two date-descending streams. Ties (and missing dates)
    // resolve deterministically — income before expense — so the order is
    // stable across reloads.
    final merged = <IspLedgerEntry>[];
    var i = 0;
    var j = 0;
    final incomes = income.$1;
    final expenses = expense.$1;
    while (i < incomes.length || j < expenses.length) {
      final takeIncome =
          j >= expenses.length ||
          (i < incomes.length &&
              _occursFirst(incomes[i].receivedAt, expenses[j].spentAt));
      if (takeIncome) {
        merged.add(IspLedgerEntry.fromIncome(incomes[i++]));
      } else {
        merged.add(IspLedgerEntry.fromExpense(expenses[j++]));
      }
    }
    final pageEntries = offset >= merged.length
        ? <IspLedgerEntry>[]
        : merged.skip(offset).take(limit).toList();

    // Exact combined total — the sum of the two EXACT backend counts.
    // A missing count on either side yields -1 (the UI falls back to the
    // loaded row count instead of inventing a total).
    final incomeTotal = income.$2;
    final expenseTotal = expense.$2;
    final total = (incomeTotal < 0 || expenseTotal < 0)
        ? -1
        : incomeTotal + expenseTotal;
    return IspLedgerPage(
      entries: pageEntries,
      total: total,
      offset: offset,
      hasMore: total >= 0
          ? offset + pageEntries.length < total
          : pageEntries.length >= limit,
    );
  }

  /// True when [a] (income) should sort before [b] (expense): later first,
  /// ties and unknown dates on the income side first — a pure ordering
  /// rule, never a value judgement.
  static bool _occursFirst(DateTime? a, DateTime? b) {
    if (a == null) return b == null;
    if (b == null) return true;
    return !a.isBefore(b);
  }

  Future<Map<String, dynamic>> _profile() async {
    final rows = await _rows(
      'customers',
      feature: 'customers',
      id: _customerId,
    );
    if (rows.length != 1 || rows.single['user_id'] != _userId) {
      throw const PortalFailure('Customer profile unavailable.');
    }
    final row = rows.single;
    final context = _context;
    if (context != null) {
      // Lazily enrich the shared context from data already fetched.
      final planId = text(row, 'package_id');
      final status = text(row, 'status');
      _context = context.copyWith(
        planId: planId.isEmpty ? null : planId,
        accountStatus: status.isEmpty ? null : status,
      );
    }
    return row;
  }

  static String text(Map r, String key) => r[key]?.toString() ?? '';
  static num number(Map r, String key) => num.tryParse(text(r, key)) ?? 0;
  static DateTime date(Map r, String key) => DateTime.parse(text(r, key));
  static String label(String value) => value
      .split('_')
      .map((s) => s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}')
      .join(' ');
  Customer _customer(Map r) => Customer(
    text(r, 'name'),
    text(r, 'id'),
    '',
    text(r, 'phone'),
    text(r, 'email'),
    text(r, 'address'),
    accountStatus: text(r, 'status'),
    joined: date(r, 'created_at'),
    expiry: DateTime.tryParse(text(r, 'expiry_date')),
  );
  Plan _plan(Map r) => Plan(
    text(r, 'name'),
    number(r, 'download_speed').toInt(),
    number(r, 'upload_speed').toInt(),
    number(r, 'monthly_price'),
    id: text(r, 'id'),
    description: text(r, 'description'),
  );
  Bill _bill(Map r, {num previousDue = 0}) => Bill(
    number(r, 'amount'),
    previousDue,
    date(r, 'due_date'),
    id: text(r, 'id'),
    paidAmount: number(r, 'paid'),
    billingMonth: date(r, 'billing_month'),
    backendStatus: text(r, 'status'),
  );
  SupportTicket _ticket(Map r) => SupportTicket(
    text(r, 'id'),
    text(r, 'subject'),
    text(r, 'description'),
    label(text(r, 'status')),
    date(r, 'created_at'),
    priority: text(r, 'priority'),
  );
  @override
  Future<Customer> profile() async => _customer(await _profile());
  @override
  Future<List<Plan>> packages() async =>
      (await _rows('packages', feature: 'packages')).map(_plan).toList();
  @override
  Future<Plan> currentPackage() async {
    final p = await _profile();
    if (p['package_id'] == null) {
      throw const PortalFailure('No package assigned.');
    }
    final rows = await _rows(
      'packages',
      feature: 'packages',
      id: p['package_id'],
    );
    if (rows.isEmpty) throw const PortalFailure('Current package unavailable.');
    final package = _plan(rows.single);
    final context = _context;
    if (context != null) {
      _context = context.copyWith(
        planId: package.id.isEmpty ? null : package.id,
        planName: package.name.isEmpty ? null : package.name,
      );
    }
    return package;
  }

  @override
  Future<Bill> currentBill() async {
    final rows = await _rows(
      'bills',
      feature: 'billing',
      own: true,
      order: 'billing_month',
    );
    if (rows.isEmpty) throw const PortalFailure('No bills issued yet.');
    return _bill(
      rows.first,
      previousDue: rows
          .skip(1)
          .fold<num>(
            0,
            (sum, r) => sum + number(r, 'amount') - number(r, 'paid'),
          ),
    );
  }

  @override
  Future<List<Invoice>> bills() async =>
      (await _rows(
        'bills',
        feature: 'billing',
        own: true,
        order: 'billing_month',
        limit: 50,
      )).map((r) {
        final b = _bill(r);
        return Invoice(
          text(r, 'id'),
          date(r, 'billing_month'),
          number(r, 'amount'),
          b.outstanding == 0,
          status: b.status,
          due: b.due,
          paidAmount: b.paidAmount,
        );
      }).toList();
  @override
  Future<List<Payment>> payments() async =>
      (await _rows('payments', feature: 'payments', own: true))
          .map(
            (r) => Payment(
              date(r, 'created_at'),
              number(r, 'amount'),
              text(r, 'method'),
              id: text(r, 'id'),
              transactionId: r['transaction_id'],
              status: label(text(r, 'status')),
              billId: r['bill_id'],
            ),
          )
          .toList();
  @override
  Future<List<SupportTicket>> tickets() async => (await _rows(
    'support_tickets',
    feature: 'support_tickets',
    own: true,
  )).map(_ticket).toList();
  @override
  Future<TicketDetail> ticket(String id) async {
    final rows = await _rows(
      'support_tickets',
      feature: 'support_tickets',
      own: true,
      id: id,
    );
    if (rows.isEmpty) throw const PortalFailure('Ticket not found.');
    final messages = await client
        .from('ticket_messages')
        .select()
        .eq('tenant_id', _tenantId!)
        .eq('ticket_id', id)
        .order('created_at');
    return TicketDetail(
      _ticket(rows.single),
      category: label(text(rows.single, 'category')),
      history: messages
          .map(
            (r) => TicketEvent(
              date(r, 'created_at'),
              text(r, 'message'),
              author: r['author_id'] == _userId ? 'You' : 'ISP support',
            ),
          )
          .toList(),
    );
  }

  @override
  Future<void> replyToTicket(String id, String message) async {
    final rows = await _rows(
      'support_tickets',
      feature: 'support_tickets',
      own: true,
      id: id,
    );
    if (rows.isEmpty || message.trim().isEmpty) {
      throw const PortalFailure('Ticket or message unavailable.');
    }
    await client
        .from('ticket_messages')
        .insert({
          'tenant_id': _tenantId,
          'ticket_id': id,
          'author_id': _userId,
          'message': message.trim(),
        })
        .timeout(const Duration(seconds: 20));
  }

  Future<String> _insert(
    String table,
    String feature,
    Map<String, dynamic> values,
  ) async {
    await _guard(feature);
    final r = await client
        .from(table)
        .insert({...values, 'tenant_id': _tenantId, 'customer_id': _customerId})
        .select('id')
        .single()
        .timeout(const Duration(seconds: 20));
    return r['id'];
  }

  @override
  Future<String> createTicket(TicketDraft draft) =>
      _insert('support_tickets', 'support_tickets', {
        'subject': draft.subject,
        'description': draft.description,
        'category': draft.category.toLowerCase().replaceAll(' ', '_'),
        'priority': draft.priority,
      });
  @override
  Future<List<ServiceRequest>> serviceRequests() async =>
      (await _rows('service_requests', feature: 'service_requests', own: true))
          .map(
            (r) => ServiceRequest(
              id: text(r, 'id'),
              type: label(text(r, 'type')),
              description: text(r, 'description'),
              status: label(text(r, 'status')),
              created: date(r, 'created_at'),
            ),
          )
          .toList();
  @override
  Future<String> createServiceRequest(String type, String description) =>
      _insert('service_requests', 'service_requests', {
        'type': type == 'Connection Relocation'
            ? 'relocation'
            : type.toLowerCase().replaceAll(' ', '_'),
        'description': description,
      });
  @override
  Future<String> requestPackageChange(String packageId) async {
    final rows = await _rows('packages', feature: 'packages', id: packageId);
    if (rows.isEmpty) throw const PortalFailure('Package unavailable.');
    return createServiceRequest(
      'Package Change',
      'Requested package: ${text(rows.single, 'name')} ($packageId)',
    );
  }

  @override
  Future<List<MaintenanceNotice>> maintenance() async =>
      (await _rows('maintenance_notices'))
          .map(
            (r) => MaintenanceNotice(
              id: text(r, 'id'),
              title: text(r, 'title'),
              description: text(r, 'description'),
              area: text(r, 'area'),
              start: date(r, 'start_time'),
              restoration: DateTime.tryParse(text(r, 'expected_end_time')),
              status: MaintenanceStatus.values.firstWhere(
                (s) => s.name == r['status'],
              ),
              emergency: r['type'] == 'emergency_outage',
            ),
          )
          .toList();
  @override
  Future<List<Offer>> offers() async =>
      (await _rows('offers', feature: 'offers'))
          .map(
            (r) => Offer(
              id: text(r, 'id'),
              title: text(r, 'title'),
              description: text(r, 'description'),
              discount: number(r, 'discount').toString(),
              validUntil: date(r, 'end_date'),
              promoCode: r['promo_code'],
            ),
          )
          .toList();
  @override
  Future<List<NotificationItem>> notifications() async {
    final rows = await _rows(
      'notification_recipients',
      feature: 'notifications',
      own: true,
      columns: 'id,read_at,created_at,notifications!notification_recipients_notification_id_fkey_tenant!inner(title,message,created_at)',
    );
    return rows.map((r) {
      final n = r['notifications'] as Map;
      return NotificationItem(
        id: text(r, 'id'),
        title: text(n, 'title'),
        body: text(n, 'message'),
        date: date(n, 'created_at'),
        type: NotificationType.announcement,
        read: r['read_at'] != null,
      );
    }).toList();
  }

  @override
  Future<void> markRead(String id) async {
    await _guard('notifications');
    await _rpc('customer_mark_notifications_read', {'recipient_id': id});
  }

  @override
  Future<void> markAllRead() async {
    await _guard('notifications');
    await _rpc('customer_mark_notifications_read');
  }

  @override
  Future<SupportConfiguration> configuration() async {
    final b = tenant?.branding ?? platformBranding;
    return SupportConfiguration(
      phone: b['support_phone'],
      whatsapp: b['whatsapp'],
      email: b['support_email'],
      liveChatUrl: b['website'],
    );
  }

  /// Phase 7 publishes safe cached telemetry; missing migration preserves Phase 6.
  Future<ConnectionDetails?> synchronizedConnection() async {
    List<Map<String, dynamic>> rows;
    try {
      rows = await _rows(
        'customer_network_status',
        own: true,
        order: 'last_sync_at',
      );
    } on PostgrestException catch (e) {
      if (e.code == '42P01' || e.code == 'PGRST205') {
        return null;
      }
      rethrow;
    }
    if (rows.isEmpty) return null;
    final row = rows.first;
    final updated = DateTime.tryParse(text(row, 'last_sync_at'));
    final fresh =
        updated != null &&
        DateTime.now().difference(updated).inSeconds >= 0 &&
        DateTime.now().difference(updated).inMinutes < 10;
    return ConnectionDetails(
      status: fresh
          ? ConnectionStatus.values.firstWhere(
              (v) => v.name == row['status'],
              orElse: () => ConnectionStatus.unknown,
            )
          : ConnectionStatus.unknown,
      ipAddress: row['ip_address'],
      uptime: fresh && row['uptime_seconds'] != null
          ? Duration(seconds: number(row, 'uptime_seconds').toInt())
          : null,
      lastConnected: DateTime.tryParse(text(row, 'last_connected')),
    );
  }

  @override
  Future<DashboardData> dashboard() async {
    final p = await _profile();
    final plans = features['packages'] == true ? await packages() : <Plan>[];
    final matching = plans.where((v) => v.id == p['package_id']);
    final billRows = features['billing'] == true
        ? await _rows(
            'bills',
            feature: 'billing',
            own: true,
            order: 'billing_month',
            limit: 50,
          )
        : <Map<String, dynamic>>[];
    final synced = await synchronizedConnection();
    final connections = await _rows('customer_connections', own: true);
    final c = connections.isEmpty ? <String, dynamic>{} : connections.first;
    return DashboardData(
      customer: _customer(p),
      plan: matching.isEmpty ? const Plan('', 0, 0, 0) : matching.first,
      bill: billRows.isEmpty
          ? Bill(0, 0, DateTime(1970))
          : _bill(
              billRows.first,
              previousDue: billRows
                  .skip(1)
                  .fold<num>(
                    0,
                    (sum, r) => sum + number(r, 'amount') - number(r, 'paid'),
                  ),
            ),
      usage: const Usage([], 0),
      hasPlan: matching.isNotEmpty,
      hasBill: billRows.isNotEmpty,
      invoices: features['billing'] == true ? await bills() : [],
      payments: features['payments'] == true ? await payments() : [],
      packages: plans,
      tickets: features['support_tickets'] == true ? await tickets() : [],
      connection: ConnectionDetails(
        status:
            !['suspended', 'expired'].contains(p['status']) && synced != null
            ? synced.status
            : ConnectionStatus.values.firstWhere(
                (s) => s.name == p['status'],
                orElse: () => ConnectionStatus.unknown,
              ),
        expiry: DateTime.tryParse(text(p, 'expiry_date')),
        ipAddress: synced?.ipAddress ?? c['ip_address'],
        uptime: synced?.uptime,
        pppoeUsername: c['pppoe_username'],
        lastConnected:
            synced?.lastConnected ?? DateTime.tryParse(text(c, 'last_seen')),
      ),
    );
  }

  @override
  Future<void> resetPassword(String identity) async {
    if (!identity.contains('@')) {
      throw const PortalFailure('Enter your email address.');
    }
    await client.auth.resetPasswordForEmail(identity);
  }

  @override
  Future<void> signOut() async {
    _clear();
    await client.auth.signOut(scope: SignOutScope.local);
  }
}
