import 'package:flutter/services.dart';

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:apace_isp/main.dart';
import 'package:apace_isp/core/models/isp_billing.dart';
import 'package:apace_isp/core/models/isp_customers.dart';
import 'package:apace_isp/core/models/isp_due.dart';
import 'package:apace_isp/core/models/isp_payments.dart';
import 'package:apace_isp/core/models/user_context.dart';
import 'package:apace_isp/core/services/tenant_session.dart';
import 'package:apace_isp/core/services/portal_service.dart';

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:apace_isp/core/services/supabase_portal_service.dart';
import 'package:apace_isp/core/services/app_state.dart';
import 'package:apace_isp/core/services/snapshot_repository.dart';
import 'package:apace_isp/core/models/tenant.dart';
import 'package:apace_isp/core/models/portal_models.dart';
import 'package:apace_isp/core/widgets/async_panel.dart';
import 'package:apace_isp/core/services/admission_policy.dart';
import 'package:apace_isp/features/customers/customers_screen.dart';
import 'package:apace_isp/features/due/isp_due_screen.dart';
import 'package:apace_isp/features/payments/isp_payments_screen.dart';
import 'package:apace_isp/navigation/admin_shell.dart';
import 'package:apace_isp/navigation/app_navigation.dart';
import 'package:apace_isp/navigation/app_shell.dart';
import 'package:apace_isp/navigation/landing.dart';
import 'package:apace_isp/navigation/placeholder_screen.dart';
import 'package:apace_isp/navigation/route_guard.dart';

const tenantId = '11111111-1111-4111-8111-111111111111';
const customerId = '22222222-2222-4222-8222-222222222222';
const userId = '33333333-3333-4333-8333-333333333333';
const reference = '44444444-4444-4444-8444-444444444444';

/// Platform overview fixture: the flat `{label: number}` map the deployed
/// `platform_read('overview')` section returns (a representative subset of
/// its 11 real labels — one money metric, the rest counts).
const platformOverviewFixture = <String, Object?>{
  'Total ISP tenants': 12,
  'Active tenants': 9,
  'Trial tenants': 2,
  'Suspended tenants': 1,
  'SaaS subscriptions': 10,
  'End customers': 340,
  'Support tickets': 3,
  'New tenants this month': 4,
  'Expiring within 30 days': 2,
  'Monthly recurring value': 48000,
};

/// Automation health fixture: one tenant that NEEDS attention (dead job)
/// and one healthy tenant, so the exception list is derived, not assumed.
/// Fresh copies per harness — a test may mutate rows freely.
List<Map<String, dynamic>> platformAutomationFixture() => [
  {
    'tenant_id': tenantId,
    'name': 'Fixture ISP',
    'network_feature': true,
    'billing_feature': true,
    'dry_run': false,
    'maintenance_mode': false,
    'failed_jobs': 2,
    'pending_jobs': 1,
    'scheduler_checked_at': '2026-10-09T00:00:00Z',
  },
  {
    'tenant_id': '99999999-9999-4999-8999-999999999999',
    'name': 'Healthy ISP',
    'network_feature': true,
    'billing_feature': false,
    'dry_run': false,
    'maintenance_mode': false,
    'failed_jobs': 0,
    'pending_jobs': 0,
    'scheduler_checked_at': '2026-10-09T00:00:00Z',
  },
];

/// A valid, fully-shaped fixture envelope for EVERY tenant report RPC —
/// exactly the keys the client parsers read, so an unset
/// [Harness.reportEnvelopes] entry still exercises real parsing (totals,
/// slices, bounded rows) instead of returning `[]` → a fabricated failure.
Map<String, dynamic> defaultReportEnvelope(String rpc) => switch (rpc) {
  'tenant_collection_report' => {
    'total': 1500,
    'count': 3,
    'average': 500,
    'methods': [
      {'label': 'cash', 'amount': 600, 'count': 1},
      {'label': 'bkash', 'amount': 900, 'count': 2},
    ],
    'daily': [
      {'label': '06 Oct', 'amount': 600, 'count': 1},
      {'label': '07 Oct', 'amount': 900, 'count': 2},
    ],
    'rows': [
      {
        'id': 'pay-1',
        'amount': 600,
        'method': 'cash',
        'status': 'paid',
        'customer': 'Customer A',
        'customer_id': customerId,
        'bill_id': 'bill-a',
        'collector': 'Ops Admin',
        'created_at': '2026-10-06T10:00:00Z',
      },
    ],
    'rows_total': 3,
  },
  'tenant_due_report' => {
    'as_of': '2026-10-09',
    'filter': 'all',
    'invoice_count': 2,
    'total_outstanding': 1200,
    'total_overdue': 500,
    'customers_with_due': 1,
    'due_today': 200,
    'overdue_7': 300,
    'overdue_30': 500,
    'rows': [
      {
        'id': 'bill-a',
        'amount': 1000,
        'paid': 300,
        'remaining': 700,
        'days_overdue': 12,
        'customer': 'Customer A',
        'customer_id': customerId,
        'due_date': '2026-09-27',
        'package': 'Starter 10',
      },
    ],
    'rows_total': 2,
  },
  'tenant_customer_report' => {
    'total': 42,
    'new_in_period': 5,
    'statuses': [
      {'label': 'active', 'count': 40},
      {'label': 'suspended', 'count': 2},
    ],
    'packages': [
      {'label': 'Starter 10', 'count': 30},
      {'label': 'Pro 20', 'count': 12},
    ],
    'growth': [
      {'label': 'Aug', 'count': 3},
      {'label': 'Sep', 'count': 5},
    ],
  },
  'tenant_billing_report' => {
    'invoice_count': 6,
    'total_billed': 5000,
    'paid_count': 3,
    'partial_count': 1,
    'unpaid_count': 2,
    'overdue_count': 1,
    'overdue_amount': 800,
    'collected': 3500,
    'remaining_due': 1500,
    'monthly': [
      {'label': 'Sep', 'billed': 2000, 'paid': 1500},
      {'label': 'Oct', 'billed': 3000, 'paid': 2000},
    ],
  },
  'tenant_payment_report' => {
    'collected_total': 1500,
    'collected_count': 3,
    'failed_total': 100,
    'failed_count': 1,
    'methods': [
      {'label': 'cash', 'amount': 600, 'count': 1},
      {'label': 'bkash', 'amount': 900, 'count': 2},
    ],
    'statuses': [
      {'label': 'paid', 'amount': 1500, 'count': 3},
      {'label': 'failed', 'amount': 100, 'count': 1},
    ],
    'collectors': [
      {'label': 'Ops Admin', 'amount': 1000, 'count': 2},
      {'label': 'Field Rider', 'amount': 500, 'count': 1},
    ],
    'rows': [
      {
        'id': 'pay-1',
        'amount': 600,
        'method': 'cash',
        'status': 'paid',
        'transaction_id': 'tx-1',
        'customer': 'Customer A',
        'customer_id': customerId,
        'created_at': '2026-10-06T10:00:00Z',
      },
    ],
    'rows_total': 4,
  },
  'tenant_package_report' => {
    'active_total': 42,
    'monthly_recurring_total': 4200,
    'unassigned': 3,
    'packages': [
      {
        'id': 'pkg-1',
        'name': 'Starter 10',
        'status': 'active',
        'monthly_price': 100,
        'active_customers': 30,
        'total_customers': 32,
        'share': 71.4,
        'monthly_recurring': 3000,
      },
    ],
  },
  'tenant_activity_report' => {
    'rows_total': 2,
    'rows': [
      {
        'id': 'act-1',
        'actor': 'Ops Admin',
        'action': 'payment.recorded',
        'target': 'Invoice',
        'target_id': 'bill-a',
        'created_at': '2026-10-06T10:00:00Z',
      },
    ],
    'actors': [
      {'label': 'Ops Admin', 'count': 2},
    ],
    'actions': [
      {'label': 'payment.recorded', 'count': 2},
    ],
  },
  // Any other endpoint keeps the historical empty-list behaviour.
  _ => <String, dynamic>{},
};

/// A valid, fully-shaped fixture envelope for EVERY tenant expense RPC —
/// exactly the keys the client parsers read, so an unset
/// [Harness.expenseEnvelopes] entry still exercises real parsing (totals,
/// slices, rows, typed mutation codes) instead of failing on `[]`.
Map<String, dynamic> defaultExpenseEnvelope(String rpc) => switch (rpc) {
  'tenant_expense_categories' => {
    'ok': true,
    'categories': [
      {
        'id': 'cat-1',
        'name': 'Rent',
        'description': 'Premises',
        'active': true,
        'created_at': '2026-10-01T00:00:00Z',
      },
      {
        'id': 'cat-2',
        'name': 'Utilities',
        'description': 'Power and internet',
        'active': true,
        'created_at': '2026-10-02T00:00:00Z',
      },
      {
        'id': 'cat-3',
        'name': 'Retired',
        'description': null,
        'active': false,
        'created_at': '2026-09-01T00:00:00Z',
      },
    ],
  },
  'tenant_expense_category_save' => {
    'ok': true,
    'code': 'created',
    'message': 'Category added.',
    'category': {
      'id': 'cat-new',
      'name': 'Transport',
      'description': null,
      'active': true,
      'created_at': '2026-10-09T00:00:00Z',
    },
  },
  'tenant_expense_list' => {
    'ok': true,
    'rows': [
      {
        'id': 'exp-1',
        'category_id': 'cat-1',
        'category': 'Rent',
        'amount': 300,
        'method': 'cash',
        'spent_at': '2026-10-06T09:00:00Z',
        'description': 'Office rent',
        'note': 'October',
        'status': 'active',
        'voided_at': null,
        'created_by': 'user-1',
        'created_by_name': 'Ops Admin',
        'created_at': '2026-10-06T09:05:00Z',
        'updated_at': '2026-10-06T09:05:00Z',
      },
      {
        'id': 'exp-2',
        'category_id': null,
        'category': '',
        'amount': 150,
        'method': 'bkash',
        'spent_at': '2026-10-07T14:30:00Z',
        'description': 'Diesel for the field bike',
        'note': null,
        'status': 'active',
        'voided_at': null,
        'created_by': 'user-1',
        'created_by_name': 'Ops Admin',
        'created_at': '2026-10-07T14:35:00Z',
        'updated_at': '2026-10-07T14:35:00Z',
      },
    ],
    'total': 2,
    'offset': 0,
    'limit': 20,
  },
  'tenant_expense_save' => {
    'ok': true,
    'code': 'created',
    'message': 'Expense recorded.',
    'expense': {
      'id': 'exp-new',
      'category_id': 'cat-1',
      'category': 'Rent',
      'amount': 123.45,
      'method': 'bkash',
      'spent_at': '2026-10-08T10:00:00Z',
      'description': 'Diesel',
      'note': 'two cans',
      'status': 'active',
      'voided_at': null,
      'created_by': 'user-1',
      'created_at': '2026-10-08T10:00:00Z',
      'updated_at': '2026-10-08T10:00:00Z',
    },
  },
  'tenant_expense_void' => {
    'ok': true,
    'code': 'voided',
    'message': 'Expense voided.',
    'expense': {
      'id': 'exp-1',
      'category_id': 'cat-1',
      'amount': 300,
      'method': 'cash',
      'spent_at': '2026-10-06T09:00:00Z',
      'description': 'Office rent',
      'note': 'October',
      'status': 'void',
      'voided_at': '2026-10-09T08:00:00Z',
      'voided_by': 'user-1',
      'created_at': '2026-10-06T09:05:00Z',
      'updated_at': '2026-10-09T08:00:00Z',
    },
  },
  'tenant_expense_report' => {
    'from': '2026-10-02T00:00:00Z',
    'to': '2026-10-10T00:00:00Z',
    'total': 450,
    'count': 3,
    'by_category': [
      {'label': 'Rent', 'amount': 300, 'count': 2},
      {'label': 'Uncategorised', 'amount': 150, 'count': 1},
    ],
    'by_method': [
      {'label': 'cash', 'amount': 450, 'count': 3},
      {'label': 'bkash', 'amount': 150, 'count': 1},
    ],
    'by_day': [
      {'label': '06 Oct', 'amount': 300, 'count': 2},
      {'label': '07 Oct', 'amount': 150, 'count': 1},
    ],
    'rows': [
      {
        'id': 'exp-1',
        'spent_at': '2026-10-06T09:00:00Z',
        'amount': 300,
        'method': 'cash',
        'description': 'Office rent',
        'category': 'Rent',
        'status': 'active',
      },
      {
        'id': 'exp-2',
        'spent_at': '2026-10-07T14:30:00Z',
        'amount': 150,
        'method': 'bkash',
        'description': 'Diesel',
        'category': '',
        'status': 'active',
      },
    ],
    'rows_total': 3,
  },
  // Any other endpoint keeps the historical empty-list behaviour.
  _ => <String, dynamic>{},
};

class Harness {
  bool mismatch = false, unavailable = false, invalid = false, billing = true;
  String role = 'customer';

  /// Admission scenarios: drop the tenant membership from the backend
  /// response, inject an authoritative account status, or hide the customer
  /// profile row.
  bool omitTenant = false;
  bool invalidCustomer = false;
  String? membershipStatus;

  /// Staff permission payload returned by `tenant_context` (ISP employee
  /// dashboard access tests). Null keeps the deny-all default.
  List<String>? permissions;

  /// Per-feature overrides for `tenant_feature_enabled`.
  final Map<String, bool> featureFlags = {};

  /// Record-payment mutation knobs (phase 10).
  /// - [missConditionalUpdate]: the bills UPDATE predicate matched zero
  ///   rows — a rival collector committed first; [rivalPaid] is then the
  ///   rival's value the fresh re-read must observe.
  /// - [paymentsInsertError]: PostgREST error code returned by the
  ///   payments INSERT ('23505' unique violation, 'XX000' generic).
  /// - [failRollback]: the compensating bills UPDATE (identified by its
  ///   `paid=eq.` predicate) also fails — the residual multi-write window
  ///   the client must surface, never hide.
  bool missConditionalUpdate = false;
  num? rivalPaid;
  String? paymentsInsertError;
  bool failRollback = false;

  /// Phase-11 knobs: the ONE atomic `record_tenant_payment` RPC.
  /// - [rpcError]: every RPC call fails with this SQLSTATE-shaped error
  ///   (the transaction rolls back, so no fixture row changes) — the
  ///   shape a failed migration-era write used to produce, now only ever
  ///   raised at the transport edge.
  /// - [rpcForceCode]: return this typed envelope code instead of
  ///   applying the write (the canonical invoice is attached for the
  ///   settlement outcomes), so every code→state mapping stays testable.
  String? rpcError;
  String? rpcForceCode;

  /// Applied attempts by idempotency key: key → (payload signature,
  /// envelope). A retried attempt replays the stored envelope; the same
  /// key with a changed payload conflicts — the server's dedup, exercised
  /// here exactly as the deployed RPC implements it.
  final _rpcApplied = <String, (String, Map<String, dynamic>)>{};

  /// Phase-12 knobs: the tenant-scoped customer mutations.
  /// - [customerMutationError]: the create/update RPC fails with this
  ///   SQLSTATE-shaped transport error (nothing is written) — the message
  ///   is what the client's typed mapping keys on.
  /// - [customerMutationForceCode]: return this typed envelope code instead
  ///   of applying the write, so every code→state mapping stays testable.
  /// - [statusRpcError]: the REUSED set_customer_service_status RPC RAISES
  ///   this message (P0001) — Forbidden / Customer unavailable /
  ///   Subscription restricted — before any status write.
  String? customerMutationError;
  String customerMutationErrorMessage = 'unexpected error while writing';
  String? customerMutationForceCode;
  String? statusRpcError;

  /// Phase-15 knobs: the tenant staff & permissions RPCs.
  /// - [staffListError]: `tenant_staff_list` fails with this SQLSTATE
  ///   transport error (e.g. 42501) before any row is returned.
  /// - [staffMutationForceCode]: the add/update/status RPCs answer this
  ///   typed envelope code instead of applying, so every code→state
  ///   mapping stays testable.
  /// - [staffRows]: the bounded staff-list fixture; [staffId] seeds
  ///   `tenant_context.staff_id` (self-protection checks).
  List<Map<String, dynamic>> staffRows = [];
  String? staffId;
  String? staffListError;
  String? staffMutationForceCode;
  String staffMutationMessage = 'unexpected error while writing';

  /// How many times one staff RPC was invoked — the security-critical
  /// "exactly one mutation / zero denied requests" assertion.
  int staffRpcCount(String rpc) => [
    for (final r in requests)
      if (r.method == 'POST' && r.url.path.endsWith('/$rpc')) r,
  ].length;

  /// Phase-16 knobs: the seven tenant report RPCs + the two platform
  /// report RPCs.
  /// - [reportEnvelopes]: per-RPC envelope fixtures; an unset RPC falls
  ///   back to [defaultReportEnvelope], so report screens always render
  ///   parsed data instead of fabricating zeros.
  /// - [reportRpcError]: every report RPC fails with this SQLSTATE-shaped
  ///   transport error — the typed failure + retry contract.
  /// - [platformOverview] / [platformAutomation]: platform fixtures;
  ///   [platformAutomationMissing] answers a PostgREST "undefined
  ///   function" for the OPTIONAL health RPC, the degradation path the
  ///   platform screen must survive (metrics render, health omitted).
  final Map<String, Map<String, dynamic>> reportEnvelopes = {};
  String? reportRpcError;
  String? customerOutstandingError;

  /// Phase-17 knobs: the six tenant expense RPCs. Same contract as
  /// [reportEnvelopes] — an unset RPC falls back to
  /// [defaultExpenseEnvelope] (a fully-shaped envelope, so screens parse
  /// real values instead of fabricating zeros), and [expenseRpcError]
  /// fails them at the transport edge with a SQLSTATE-shaped
  /// PostgrestException.
  final Map<String, Map<String, dynamic>> expenseEnvelopes = {};
  String? expenseRpcError;
  Map<String, Object?> platformOverview = Map.of(platformOverviewFixture);
  Object? platformAutomation = platformAutomationFixture();
  bool platformAutomationMissing = false;
  String? platformReadError;
  List<Map<String, dynamic>> platformTenantRows = [];
  List<Map<String, dynamic>> platformStaffRows = [];
  Map<String, dynamic>? platformSettings;
  Map<String, dynamic>? platformTenantDetail;
  List<Map<String, dynamic>> platformPlanRows = [];
  int? platformPlanTotal;
  List<Map<String, dynamic>> platformSubscriptionRows = [];
  int? platformSubscriptionTotal;

  /// Last request body per RPC endpoint — the p_from / p_to /
  /// p_offset_minutes sanity assertions (params must travel exactly as
  /// the client computed them).
  final Map<String, Map<String, dynamic>> rpcParams = {};

  /// How many times ANY RPC endpoint was invoked (phase-16: report call
  /// counts, "denied caller issues zero report calls").
  int rpcCount(String rpc) => [
    for (final r in requests)
      if (r.method == 'POST' && r.url.path.endsWith('/$rpc')) r,
  ].length;

  /// Tenant-scoped table fixtures. Customer admission keeps reading
  /// [customerRows] (single verified row); admin dashboard reads aggregate
  /// these lists like the real backend would.
  List<Map<String, dynamic>> customerRows = [
    {
      'id': customerId,
      'user_id': userId,
      'tenant_id': tenantId,
      'name': 'Customer A',
      'phone': '0123',
      'email': 'customer@example.test',
      'created_at': '2026-01-01T00:00:00Z',
      'status': 'active',
    },
  ];
  List<Map<String, dynamic>> billRows = [
    {
      'id': 'bill-a',
      'amount': 100.25,
      'paid': 25.10,
      'billing_month': '2026-10-01',
      'due_date': '2099-10-20',
      'status': 'partial',
    },
  ];
  List<Map<String, dynamic>> paymentRows = [];
  List<Map<String, dynamic>> packageRows = [];
  List<Map<String, dynamic>> ticketRows = [];
  List<Map<String, dynamic>> serviceRequestRows = [];
  final requests = <http.Request>[];
  List<Map<String, dynamic>> networkRows = [];

  /// Minimal Postgrest query fidelity for admin reads: honours `order`,
  /// `gte.` ranges, `eq.` columns (rows lacking the column are kept so
  /// older fixtures stay valid) and `or(...ilike...)` search, so fixtures
  /// behave like the real API. Pagination (`limit`/`offset`) and the
  /// `Content-Range` count header are applied in [_finalizeList].
  static List<Map<String, dynamic>> _applyQuery(
    List<Map<String, dynamic>> rows,
    http.Request req,
  ) {
    // Strips PostgREST array quoting (`in.("a","b")`) from one element.
    String unquote(String value) =>
        value.length >= 2 && value.startsWith('"') && value.endsWith('"')
        ? value.substring(1, value.length - 1)
        : value;
    final params = req.url.queryParameters;
    var result = rows;
    for (final entry in params.entries) {
      final value = entry.value;
      if (entry.key == 'or') {
        // Server-side filters: `(...ilike...)` search, plus `in.(…)` /
        // `eq.` conditions the invoice search pushes down. Terms are
        // comma-free (the service strips grammar characters), but `in.(…)`
        // lists carry their own commas, so the split is paren-aware.
        var body = value;
        if (body.startsWith('(') && body.endsWith(')')) {
          body = body.substring(1, body.length - 1);
        }
        final conditions = <String>[];
        final buffer = StringBuffer();
        var depth = 0;
        for (final character in body.split('')) {
          if (character == '(') depth++;
          if (character == ')') depth--;
          if (character == ',' && depth == 0) {
            conditions.add(buffer.toString());
            buffer.clear();
          } else {
            buffer.write(character);
          }
        }
        if (buffer.isNotEmpty) conditions.add(buffer.toString());
        result = result.where((row) {
          for (final condition in conditions) {
            final first = condition.indexOf('.');
            final second = first < 0 ? -1 : condition.indexOf('.', first + 1);
            if (first < 0 || second < 0) continue;
            final field = condition.substring(0, first);
            final operator = condition.substring(first + 1, second);
            final operand = condition.substring(second + 1);
            if (operator == 'ilike') {
              final needle = operand
                  .replaceAll('%', '')
                  .replaceAll('*', '')
                  .toLowerCase();
              final haystack = row[field]?.toString().toLowerCase() ?? '';
              if (needle.isEmpty || haystack.contains(needle)) return true;
            } else if (operator == 'eq') {
              if ((row[field]?.toString() ?? '') == operand) return true;
            } else if (operator == 'in') {
              var values = operand;
              if (values.startsWith('(') && values.endsWith(')')) {
                values = values.substring(1, values.length - 1);
              }
              final allowed = [
                for (final item in values.split(',')) unquote(item),
              ];
              if (allowed.contains(row[field]?.toString())) {
                return true;
              }
            }
          }
          return false;
        }).toList();
      } else if (value.startsWith('not.in.')) {
        // `.not(col, 'in', [...])`: `col=not.in.("a","b")` — rows whose
        // value is in the list drop out, and NULL/missing columns are
        // excluded as well (real PostgREST `NOT IN` null semantics).
        var values = value.substring(7);
        if (values.startsWith('(') && values.endsWith(')')) {
          values = values.substring(1, values.length - 1);
        }
        final denied = [for (final item in values.split(',')) unquote(item)];
        result = [
          for (final row in result)
            if (row.containsKey(entry.key) &&
                row[entry.key] != null &&
                !denied.contains(row[entry.key]?.toString()))
              row,
        ];
      } else if (value.startsWith('in.')) {
        // `inFilter`: `col=in.("a","b")` — postgrest quotes non-numeric
        // elements, so each one is unquoted before comparison (NULL/
        // missing columns never match, like real PostgREST).
        var values = value.substring(3);
        if (values.startsWith('(') && values.endsWith(')')) {
          values = values.substring(1, values.length - 1);
        }
        final allowed = [for (final item in values.split(',')) unquote(item)];
        result = [
          for (final row in result)
            if (allowed.contains(row[entry.key]?.toString())) row,
        ];
      } else if (value.startsWith('lt.')) {
        final threshold = value.substring(3);
        // Real PostgREST drops rows whose filtered column is NULL.
        result = [
          for (final row in result)
            if (row.containsKey(entry.key) &&
                row[entry.key] != null &&
                row[entry.key].toString().compareTo(threshold) < 0)
              row,
        ];
      } else if (value.startsWith('lte.')) {
        // `lte.` — the record-payment overpayment guard (`paid <= total -
        // amount`). Money compares as NUMBERS: as text '100.25' would
        // sort below '75.15' and the guard would misfire.
        final operand = value.substring(4);
        final target = num.tryParse(operand);
        final kept = <Map<String, dynamic>>[];
        for (final row in result) {
          final cell = row[entry.key];
          if (cell == null) continue; // NULL never satisfies `lte.`
          final numericCell = num.tryParse(cell.toString());
          if (target != null && numericCell != null) {
            if (numericCell <= target) kept.add(row);
          } else if (cell.toString().compareTo(operand) <= 0) {
            kept.add(row);
          }
        }
        result = kept;
      } else if (value.startsWith('gte.')) {
        final threshold = value.substring(4);
        result = [
          for (final row in result)
            if ((row[entry.key]?.toString() ?? '').compareTo(threshold) >= 0)
              row,
        ];
      } else if (value.startsWith('eq.')) {
        final expected = value.substring(3);
        result = [
          for (final row in result)
            if (!row.containsKey(entry.key) ||
                row[entry.key]?.toString() == expected)
              row,
        ];
      }
    }
    final order = params['order'];
    if (order != null) {
      final parts = order.split('.');
      final field = parts.first;
      final descending = parts.length > 1 && parts[1] == 'desc';
      result = [...result]
        ..sort((a, b) {
          final compare = (a[field]?.toString() ?? '').compareTo(
            b[field]?.toString() ?? '',
          );
          return descending ? -compare : compare;
        });
    }
    return result;
  }

  /// Applies PostgREST `range()` (`limit`/`offset`) and, when the request
  /// asked for `Prefer: count=exact`, returns the `Content-Range` header
  /// value (`0-19/123`) whose last segment is the exact filtered total.
  static (List<dynamic>, String?) _finalizeList(
    List<dynamic> rows,
    http.Request req,
  ) {
    final params = req.url.queryParameters;
    final offset = int.tryParse(params['offset'] ?? '') ?? 0;
    final limit = int.tryParse(params['limit'] ?? '');
    final total = rows.length;
    var sliced = rows;
    if (offset > 0 || limit != null) {
      final start = offset <= 0 ? 0 : (offset > total ? total : offset);
      final end = limit == null
          ? total
          : (start + limit > total ? total : start + limit);
      sliced = start >= total ? <dynamic>[] : rows.sublist(start, end);
    }
    final prefer = StringBuffer();
    req.headers.forEach((key, value) {
      if (key.toLowerCase() == 'prefer') prefer.write(value);
    });
    if (!prefer.toString().contains('count=exact')) return (sliced, null);
    final range = sliced.isEmpty
        ? '*/$total'
        : '$offset-${offset + sliced.length - 1}/$total';
    return (sliced, range);
  }

  late final client = SupabaseClient(
    'https://fixture.example',
    'public-key',
    httpClient: MockClient(handle),
    authOptions: const AuthClientOptions(autoRefreshToken: false),
  );
  late final api = SupabasePortalService(client);
  Future<http.Response> handle(http.Request req) async {
    requests.add(req);
    final path = req.url.path;
    final user = {
      'id': userId,
      'aud': 'authenticated',
      'role': 'authenticated',
      'email': 'customer@example.test',
      'app_metadata': {},
      'user_metadata': {},
      'created_at': '2026-01-01T00:00:00Z',
    };
    Object? data;
    if (path.endsWith('/token')) {
      data = {
        'access_token':
            '${base64Url.encode(utf8.encode('{}'))}.${base64Url.encode(utf8.encode(jsonEncode({'sub': userId, 'exp': DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600})))}.signature',
        'refresh_token': 'fixture-refresh',
        'expires_in': 3600,
        'token_type': 'bearer',
        'user': user,
      };
    } else if (path.endsWith('/user')) {
      data = user;
    } else if (path.endsWith('/logout')) {
      data = {};
    } else if (path.endsWith('/lookup_public_tenant')) {
      data = invalid
          ? null
          : {
              'reference': reference,
              'status': unavailable ? 'unavailable' : 'available',
              'branding': {
                'app_name': 'Fixture ISP',
                'primary_color': '#123456',
              },
            };
    } else if (path.endsWith('/public_platform_branding')) {
      data = {'app_name': 'Platform'};
    } else if (path.endsWith('/platform_access_context')) {
      data = switch (role) {
        'super_admin' => {
          'name': 'Fixture Platform Owner',
          'role': 'owner',
          'permissions': permissions ?? <String>[],
        },
        'super_admin_employee' => {
          'name': 'Fixture Platform Staff',
          'role': 'staff',
          'permissions': permissions ?? <String>[],
        },
        _ => null,
      };
    } else if (path.endsWith('/confirm_tenant_context')) {
      data = {
        'reference': mismatch ? 'other' : reference,
        'role': role,
        'status': unavailable ? 'unavailable' : 'available',
      };
    } else if (path.endsWith('/tenant_context')) {
      data = {
        'tenant_id': omitTenant ? '' : tenantId,
        'user_id': userId,
        'role': role,
        if (staffId != null) 'staff_id': staffId,
        if (permissions != null) 'permissions': permissions,
        if (membershipStatus != null) 'status': membershipStatus,
      };
    } else if (path.endsWith('/tenant_feature_enabled')) {
      final key = jsonDecode(req.body)['feature_key'].toString();
      data = featureFlags[key] ?? (key == 'billing' ? billing : true);
    } else if (path.endsWith('/record_tenant_payment')) {
      final failure = rpcError == null ? null : _error(req, rpcError!);
      if (failure != null) return failure;
      data = _recordTenantPayment(req);
    } else if (path.endsWith('/create_tenant_customer')) {
      final failure = customerMutationError == null
          ? null
          : _error(
              req,
              customerMutationError!,
              message: customerMutationErrorMessage,
            );
      if (failure != null) return failure;
      data = _createTenantCustomer(req);
    } else if (path.endsWith('/update_tenant_customer')) {
      final failure = customerMutationError == null
          ? null
          : _error(
              req,
              customerMutationError!,
              message: customerMutationErrorMessage,
            );
      if (failure != null) return failure;
      data = _updateTenantCustomer(req);
    } else if (path.endsWith('/set_customer_service_status')) {
      data = _setCustomerServiceStatus(req);
      if (data is http.Response) return data;
    } else if (path.endsWith('/tenant_staff_list')) {
      if (staffListError != null) {
        return _error(req, '42501', message: staffListError);
      }
      // Typed `{items,total,offset,has_more}` envelope with the same
      // search/status/offset/limit semantics the deployed RPC applies.
      final staffBody = jsonDecode(req.body) as Map<String, dynamic>;
      final term = (staffBody['p_search'] ?? '')
          .toString()
          .trim()
          .toLowerCase();
      final wanted = (staffBody['p_status'] ?? 'all').toString();
      var rows = staffRows;
      if (wanted != 'all') {
        rows = [
          for (final row in rows)
            if (row['status'] == wanted) row,
        ];
      }
      if (term.isNotEmpty) {
        rows = [
          for (final row in rows)
            if ([row['name'], row['email'], row['phone']]
                .whereType<String>()
                .any((value) => value.toLowerCase().contains(term)))
              row,
        ];
      }
      final staffOffset = (staffBody['p_offset'] as num?)?.toInt() ?? 0;
      final staffLimit = (staffBody['p_limit'] as num?)?.toInt() ?? 20;
      final page = rows.skip(staffOffset).take(staffLimit).toList();
      data = {
        'items': page,
        'total': rows.length,
        'offset': staffOffset,
        'has_more': staffOffset + page.length < rows.length,
      };
    } else if (path.endsWith('/add_tenant_staff') ||
        path.endsWith('/update_tenant_staff_permissions') ||
        path.endsWith('/set_tenant_staff_status')) {
      if (staffMutationForceCode != null &&
          staffMutationForceCode != 'applied') {
        data = {
          'ok': false,
          'code': staffMutationForceCode,
          'message': staffMutationMessage,
        };
      } else {
        final staffBody = jsonDecode(req.body) as Map<String, dynamic>;
        final isAdd = path.endsWith('/add_tenant_staff');
        final isStatus = path.endsWith('/set_tenant_staff_status');
        data = {
          'ok': true,
          'code': 'applied',
          'message': isAdd
              ? 'Staff member added.'
              : isStatus
              ? (staffBody['p_enabled'] == true
                    ? 'Staff access enabled.'
                    : 'Staff access disabled.')
              : 'Permissions updated.',
          'staff_id':
              (staffBody['p_target'] ?? '00000000-0000-4000-8000-000000000099')
                  .toString(),
          if (path.endsWith('/update_tenant_staff_permissions'))
            'permissions': staffBody['p_permissions'] ?? <String>[],
          if (isStatus)
            'status': staffBody['p_enabled'] == true ? 'active' : 'inactive',
        };
      }
    } else if (path.endsWith('/customers')) {
      if (invalidCustomer) {
        data = null;
      } else if (req.headers['accept'].toString().contains('object')) {
        // `maybeSingle` admission reads expect exactly one verified row.
        data = customerRows.isEmpty ? null : customerRows.single;
      } else {
        data = _applyQuery(customerRows, req);
      }
    } else if (path.endsWith('/customer_network_status')) {
      data = networkRows;
    } else if (path.endsWith('/customer_outstanding')) {
      if (customerOutstandingError != null) {
        return _error(req, customerOutstandingError!);
      }
      final body = jsonDecode(req.body) as Map<String, dynamic>;
      rpcParams['customer_outstanding'] = body;
      final target = body['target']?.toString();
      data = billRows
          .where(
            (row) =>
                row['customer_id']?.toString() == target &&
                (row['tenant_id'] == null ||
                    row['tenant_id']?.toString() == tenantId),
          )
          .fold<num>(
            0,
            (sum, row) =>
                sum +
                (num.tryParse(row['amount']?.toString() ?? '') ?? 0) -
                (num.tryParse(row['paid']?.toString() ?? '') ?? 0),
          );
    } else if (path.endsWith('/bills')) {
      if (req.method == 'PATCH') {
        // The only invoice write the app performs: the conditional
        // record-payment credit (and its compensating rollback, which is
        // identified by its `paid=eq.` value predicate).
        final isRollback = (req.url.queryParameters['paid'] ?? '').startsWith(
          'eq.',
        );
        if (failRollback && isRollback) {
          return _error(req, 'XX000');
        }
        final matched = _applyQuery(billRows, req);
        if (missConditionalUpdate && !isRollback) {
          // A concurrent collector committed first: the `paid <= total -
          // amount` guard matched no row, so PostgREST updates ZERO rows —
          // and the rival's value is what the fresh re-read must observe.
          if (rivalPaid != null) {
            for (final row in matched) {
              row['paid'] = rivalPaid;
            }
          }
          data = <Map<String, dynamic>>[];
        } else {
          final body = jsonDecode(req.body) as Map<String, dynamic>;
          for (final row in matched) {
            row.addAll(body);
          }
          data = matched;
        }
      } else {
        data = _applyQuery(billRows, req);
      }
    } else if (path.endsWith('/support_tickets') && req.method == 'POST') {
      data = {'id': 'ticket-a'};
    } else if (path.endsWith('/support_tickets')) {
      data = _applyQuery(ticketRows, req);
    } else if (path.endsWith('/payments')) {
      if (req.method == 'POST') {
        if (paymentsInsertError != null) {
          return _error(req, paymentsInsertError!);
        }
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        final row = <String, dynamic>{
          'id': 'pay-${paymentRows.length + 1}',
          ...body,
        };
        paymentRows = [...paymentRows, row];
        data = <Map<String, dynamic>>[row];
      } else {
        data = _applyQuery(paymentRows, req);
      }
    } else if (path.endsWith('/packages')) {
      data = _applyQuery(packageRows, req);
    } else if (path.endsWith('/service_requests')) {
      data = req.method == 'POST'
          ? {'id': 'service-a'}
          : _applyQuery(serviceRequestRows, req);
    } else if (path.endsWith('/tenant_collection_report') ||
        path.endsWith('/tenant_due_report') ||
        path.endsWith('/tenant_customer_report') ||
        path.endsWith('/tenant_billing_report') ||
        path.endsWith('/tenant_payment_report') ||
        path.endsWith('/tenant_package_report') ||
        path.endsWith('/tenant_activity_report')) {
      // Phase-16: the seven tenant report RPCs answer a fully-shaped
      // envelope (never the historical `[]`, which the client fails
      // closed on); [reportRpcError] fails them at the transport edge.
      final rpc = path.split('/').last;
      if (reportRpcError != null) {
        return _error(req, reportRpcError!);
      }
      final reportBody = jsonDecode(req.body) as Map<String, dynamic>;
      rpcParams[rpc] = reportBody;
      data = reportEnvelopes[rpc] ?? defaultReportEnvelope(rpc);
    } else if (path.endsWith('/tenant_expense_categories') ||
        path.endsWith('/tenant_expense_category_save') ||
        path.endsWith('/tenant_expense_list') ||
        path.endsWith('/tenant_expense_save') ||
        path.endsWith('/tenant_expense_void') ||
        path.endsWith('/tenant_expense_report')) {
      // Phase-17: the six expense RPCs answer their own shaped envelope
      // (never `[]`, which the client fails closed on); params are
      // recorded for the exact-payload assertions and [expenseRpcError]
      // fails them at the transport edge.
      final rpc = path.split('/').last;
      if (expenseRpcError != null) {
        return _error(req, expenseRpcError!);
      }
      final expenseBody = jsonDecode(req.body) as Map<String, dynamic>;
      rpcParams[rpc] = expenseBody;
      data = expenseEnvelopes[rpc] ?? defaultExpenseEnvelope(rpc);
    } else if (path.endsWith('/platform_read')) {
      if (platformReadError != null) {
        return _error(req, platformReadError!);
      }
      final platformBody = jsonDecode(req.body) as Map<String, dynamic>;
      rpcParams['platform_read'] = platformBody;
      final section = platformBody['section']?.toString();
      if (section == 'tenants') {
        final filters = platformBody['filters'] as Map<String, dynamic>? ?? {};
        data = {
          'rows': platformTenantRows,
          'total': platformTenantRows.length,
          'page': int.tryParse(filters['page']?.toString() ?? '') ?? 1,
        };
      } else if (section == 'tenant') {
        final filters = platformBody['filters'] as Map<String, dynamic>? ?? {};
        data =
            platformTenantDetail != null &&
                platformTenantDetail!['id']?.toString() ==
                    filters['id']?.toString()
            ? platformTenantDetail
            : null;
      } else if (section == 'plans') {
        final filters = platformBody['filters'] as Map<String, dynamic>? ?? {};
        data = {
          'rows': platformPlanRows,
          'total': platformPlanTotal ?? platformPlanRows.length,
          'page': int.tryParse(filters['page']?.toString() ?? '') ?? 1,
        };
      } else if (section == 'subscriptions') {
        final filters = platformBody['filters'] as Map<String, dynamic>? ?? {};
        data = {
          'rows': platformSubscriptionRows,
          'total': platformSubscriptionTotal ?? platformSubscriptionRows.length,
          'page': int.tryParse(filters['page']?.toString() ?? '') ?? 1,
        };
      } else if (section == 'settings') {
        data = platformSettings;
      } else {
        data = platformOverview;
      }
    } else if (path.endsWith('/platform_staff_list')) {
      data = platformStaffRows;
    } else if (path.endsWith('/platform_automation_health')) {
      if (platformAutomationMissing) {
        // The shape of a backend that predates the OPTIONAL health RPC:
        // the client must degrade to a null section, not a dead screen.
        return _error(
          req,
          '42883',
          message:
              'function public.platform_automation_health() does not exist',
        );
      }
      data = platformAutomation;
    } else {
      data = [];
    }
    final headers = <String, String>{'content-type': 'application/json'};
    if (data is List) {
      final result = _finalizeList(data, req);
      data = result.$1;
      if (result.$2 != null) headers['content-range'] = result.$2!;
    }
    return http.Response(jsonEncode(data), 200, headers: headers, request: req);
  }

  /// PostgREST-shaped failure: non-2xx status + structured body, so the
  /// client raises a real `PostgrestException` carrying the SQL code —
  /// the same shape the live backend returns for a failed write.
  http.Response _error(http.Request req, String code, {String? message}) =>
      http.Response(
        jsonEncode({
          'code': code,
          'message':
              message ??
              (code == '23505'
                  ? 'duplicate key value violates unique constraint'
                  : 'unexpected error while writing'),
          'details': null,
          'hint': null,
        }),
        code == '23505'
            ? 409
            : code == '42501'
            ? 403
            : code == 'P0001'
            ? 400
            : 500,
        headers: {'content-type': 'application/json'},
        request: req,
      );

  Map<String, dynamic> _rpcEnvelope({
    required bool ok,
    required String code,
    required String message,
    bool replay = false,
    Map<String, dynamic>? invoice,
    Map<String, dynamic>? payment,
    Map<String, dynamic>? customer,
  }) => {
    'ok': ok,
    'code': code,
    'idempotent_replay': replay,
    'message': message,
    'invoice': invoice,
    'payment': payment,
    'customer': customer,
  };

  static int _centsOf(Object? value) =>
      ((num.tryParse(value?.toString() ?? '') ?? 0) * 100).round();

  static String _dueLabel(int cents) =>
      '৳ ${cents % 100 == 0 ? cents ~/ 100 : (cents / 100).toStringAsFixed(2)}';

  Map<String, dynamic> _rpcInvoice(Map<String, dynamic> bill) => {
    'id': bill['id'],
    'tenant_id': bill['tenant_id'] ?? tenantId,
    'customer_id': bill['customer_id'],
    'amount': bill['amount'],
    'paid': bill['paid'],
    'status': bill['status'],
    'billing_month': bill['billing_month'],
    'due_date': bill['due_date'],
  };

  /// The atomic RPC's deployed contract, mirrored against the fixtures:
  /// idempotency first (replay / conflict, never a second write), then
  /// the canonical tenant-pinned invoice, then the money checks, then
  /// BOTH writes or neither. Applied straight to [billRows] /
  /// [paymentRows] so tests observe exactly what the real transaction
  /// would leave behind.
  Map<String, dynamic> _recordTenantPayment(http.Request req) {
    final params = jsonDecode(req.body) as Map<String, dynamic>;
    final key = params['p_idempotency_key']?.toString() ?? '';
    final signature = jsonEncode({
      'invoice': params['p_invoice_id'],
      'customer': params['p_customer_id'],
      'amount': params['p_amount_cents'],
      'method': params['p_method'],
      'reference': params['p_transaction_id'],
    });
    final applied = _rpcApplied[key];
    if (applied != null) {
      if (applied.$1 == signature) {
        final stored = applied.$2;
        return _rpcEnvelope(
          ok: true,
          code: 'idempotent_replay',
          replay: true,
          message: 'Payment already recorded.',
          invoice: stored['invoice'] as Map<String, dynamic>?,
          payment: stored['payment'] as Map<String, dynamic>?,
          customer: stored['customer'] as Map<String, dynamic>?,
        );
      }
      return _rpcEnvelope(
        ok: false,
        code: 'idempotency_conflict',
        message:
            'This idempotency key was already used for a different payment.',
      );
    }

    Map<String, dynamic>? bill;
    for (final row in billRows) {
      if (row['id']?.toString() == params['p_invoice_id']?.toString() &&
          (row['tenant_id']?.toString() ?? tenantId) == tenantId) {
        bill = row;
        break;
      }
    }
    if (bill == null) {
      return _rpcEnvelope(
        ok: false,
        code: 'invoice_not_found',
        message: 'Invoice not found or no longer available.',
      );
    }
    final invoiceRow = _rpcInvoice(bill);
    Map<String, dynamic>? customer;
    if (featureFlags['customers'] ?? true) {
      for (final row in customerRows) {
        if (row['id']?.toString() == params['p_customer_id']?.toString()) {
          customer = {'name': row['name'], 'phone': row['phone']};
          break;
        }
      }
    }
    final totalCents = _centsOf(bill['amount']);
    final paidCents = _centsOf(bill['paid']);
    final dueCents = totalCents - paidCents;
    if (rpcForceCode != null) {
      return _forcedRpcOutcome(rpcForceCode!, invoiceRow, customer, dueCents);
    }
    if (bill['customer_id']?.toString() !=
        params['p_customer_id']?.toString()) {
      return _rpcEnvelope(
        ok: false,
        code: 'validation_failed',
        message: 'This invoice belongs to a different customer.',
        invoice: invoiceRow,
        customer: customer,
      );
    }
    if (dueCents <= 0) {
      return _rpcEnvelope(
        ok: false,
        code: 'already_settled',
        message: 'This invoice is already settled.',
        invoice: invoiceRow,
        customer: customer,
      );
    }
    final cents = int.tryParse(params['p_amount_cents']?.toString() ?? '') ?? 0;
    if (cents <= 0) {
      return _rpcEnvelope(
        ok: false,
        code: 'validation_failed',
        message: 'Payment request is invalid. Please reopen the invoice.',
        customer: customer,
      );
    }
    if (cents > dueCents) {
      return _rpcEnvelope(
        ok: false,
        code: 'amount_exceeds_due',
        message:
            'Payment amount exceeds the remaining due of ${_dueLabel(dueCents)}.',
        invoice: invoiceRow,
        customer: customer,
      );
    }

    // The two writes land together: only `paid` changes (status
    // recomputes exactly like the generated column), then the ledger row.
    final newPaidCents = paidCents + cents;
    bill['paid'] = newPaidCents / 100;
    bill['status'] = newPaidCents >= totalCents
        ? 'paid'
        : (newPaidCents > 0 ? 'partial' : 'unpaid');
    final payment = <String, dynamic>{
      'id': 'pay-${paymentRows.length + 1}',
      'tenant_id': bill['tenant_id'] ?? tenantId,
      'customer_id': params['p_customer_id'],
      'bill_id': params['p_invoice_id'],
      'amount': cents / 100,
      'method': params['p_method'],
      if (params['p_transaction_id'] != null &&
          params['p_transaction_id'].toString().isNotEmpty)
        'transaction_id': params['p_transaction_id'],
      'status': 'verified',
      'idempotency_key': key,
      'collected_by': userId,
      'verified_by': userId,
      'created_at': DateTime.now().toUtc().toIso8601String(),
    };
    paymentRows = [...paymentRows, payment];
    final envelope = _rpcEnvelope(
      ok: true,
      code: 'applied',
      message: 'Payment recorded successfully.',
      invoice: _rpcInvoice(bill),
      payment: payment,
      customer: customer,
    );
    _rpcApplied[key] = (signature, envelope);
    return envelope;
  }

  /// [rpcForceCode] as a typed no-write outcome; settlement codes carry
  /// the canonical invoice exactly like the deployed RPC returns it.
  Map<String, dynamic> _forcedRpcOutcome(
    String code,
    Map<String, dynamic> invoiceRow,
    Map<String, dynamic>? customer,
    int dueCents,
  ) {
    final settlement =
        code == 'already_settled' ||
        code == 'amount_exceeds_due' ||
        code == 'validation_failed';
    final message = switch (code) {
      'already_settled' => 'This invoice is already settled.',
      'amount_exceeds_due' =>
        'Payment amount exceeds the remaining due of ${_dueLabel(dueCents)}.',
      'validation_failed' => 'This invoice belongs to a different customer.',
      'invoice_not_found' => 'Invoice not found or no longer available.',
      'duplicate_reference' => 'This payment reference was already recorded.',
      'idempotency_conflict' =>
        'This idempotency key was already used for a different payment.',
      'feature_disabled' => 'This feature is unavailable for your ISP.',
      'restricted' => 'Subscription restricted: operational writes are disabled. Contact platform support.',
      _ => 'The payment could not be recorded. No changes were saved. Please try again.',
    };
    return _rpcEnvelope(
      ok: false,
      code: code,
      message: message,
      invoice: settlement ? invoiceRow : null,
      customer: customer,
    );
  }

  /// Shared 4-key envelope of the Phase-12 customer mutation RPCs
  /// ({ok, code, message, customer}) — no idempotency key, by contract.
  Map<String, dynamic> _customerEnvelope({
    required bool ok,
    required String code,
    required String message,
    Map<String, dynamic>? customer,
  }) => {'ok': ok, 'code': code, 'message': message, 'customer': customer};

  static const List<String> _serviceStatuses = [
    'pending',
    'active',
    'offline',
    'suspended',
    'expired',
    'disconnected',
  ];

  String _customerCodeMessage(String code) => switch (code) {
    'permission_denied' => 'Your role cannot change customers.',
    'feature_disabled' => 'This feature is unavailable for your ISP.',
    'restricted' => 'Subscription restricted: operational writes are disabled. Contact platform support.',
    'invalid_package' =>
      'Selected package is unavailable. Choose another package.',
    'invalid_status' => 'Unknown service status.',
    'not_found' => 'Customer not found or no longer available.',
    'limit_reached' => 'Upgrade required: customers limit reached (100 / 100).',
    'duplicate' => 'A matching record already exists.',
    'validation_failed' =>
      'Customer details are invalid. Please review the form and try again.',
    _ => 'The customer could not be saved. No changes were saved. Please try again.',
  };

  /// The deployed create_tenant_customer ladder against the fixtures:
  /// status vocabulary → field validation → plan gates (forced codes) →
  /// same-tenant package → THE write (appends to [customerRows], exactly
  /// like the real transaction commits one row).
  Map<String, dynamic> _createTenantCustomer(http.Request req) {
    final params = jsonDecode(req.body) as Map<String, dynamic>;
    final name = (params['p_name'] ?? '').toString().trim();
    final phone = (params['p_phone'] ?? '').toString().trim();
    final rawStatus = (params['p_status'] ?? '')
        .toString()
        .trim()
        .toLowerCase();
    final status = rawStatus.isEmpty ? 'pending' : rawStatus;
    if (!_serviceStatuses.contains(status)) {
      return _customerEnvelope(
        ok: false,
        code: 'invalid_status',
        message: 'Unknown service status.',
      );
    }
    if (name.isEmpty ||
        name.length > 200 ||
        phone.isEmpty ||
        phone.length > 50) {
      return _customerEnvelope(
        ok: false,
        code: 'validation_failed',
        message: _customerCodeMessage('validation_failed'),
      );
    }
    if (customerMutationForceCode != null) {
      return _customerEnvelope(
        ok: false,
        code: customerMutationForceCode!,
        message: _customerCodeMessage(customerMutationForceCode!),
      );
    }
    final packageId = (params['p_package_id'] ?? '').toString();
    if (packageId.isNotEmpty &&
        !packageRows.any((row) => row['id']?.toString() == packageId)) {
      return _customerEnvelope(
        ok: false,
        code: 'invalid_package',
        message: _customerCodeMessage('invalid_package'),
      );
    }
    final now = DateTime.now().toUtc().toIso8601String();
    final row = <String, dynamic>{
      'id':
          '99999999-4444-4844-8444-${(customerRows.length + 1).toString().padLeft(12, '0')}',
      'tenant_id': tenantId,
      'user_id': null,
      'name': name,
      'phone': phone,
      'email': params['p_email'],
      'address': params['p_address'],
      'area': params['p_area'],
      'package_id': packageId.isEmpty ? null : packageId,
      'status': status,
      'expiry_date': params['p_expiry_date'],
      'connection_date': params['p_connection_date'],
      'billing_day': params['p_billing_day'],
      'monthly_fee': params['p_monthly_fee'],
      'notes': params['p_notes'],
      'created_at': now,
      'updated_at': now,
    };
    customerRows = [...customerRows, row];
    return _customerEnvelope(
      ok: true,
      code: 'applied',
      message: 'Customer created successfully.',
      customer: row,
    );
  }

  /// The deployed update_tenant_customer ladder: validation → plan gates →
  /// tenant-scoped lookup (unknown AND cross-tenant ids are not_found) →
  /// same-tenant package → THE write of EDITABLE PROFILE FIELDS ONLY
  /// (status, user_id, tenant_id, created_at never move).
  Map<String, dynamic> _updateTenantCustomer(http.Request req) {
    final params = jsonDecode(req.body) as Map<String, dynamic>;
    final name = (params['p_name'] ?? '').toString().trim();
    final phone = (params['p_phone'] ?? '').toString().trim();
    if (params['p_customer_id'] == null ||
        name.isEmpty ||
        name.length > 200 ||
        phone.isEmpty ||
        phone.length > 50) {
      return _customerEnvelope(
        ok: false,
        code: 'validation_failed',
        message: _customerCodeMessage('validation_failed'),
      );
    }
    if (customerMutationForceCode != null) {
      return _customerEnvelope(
        ok: false,
        code: customerMutationForceCode!,
        message: _customerCodeMessage(customerMutationForceCode!),
      );
    }
    Map<String, dynamic>? target;
    for (final row in customerRows) {
      if (row['id']?.toString() == params['p_customer_id'].toString() &&
          (row['tenant_id']?.toString() ?? tenantId) == tenantId) {
        target = row;
        break;
      }
    }
    if (target == null) {
      return _customerEnvelope(
        ok: false,
        code: 'not_found',
        message: _customerCodeMessage('not_found'),
      );
    }
    final packageId = (params['p_package_id'] ?? '').toString();
    if (packageId.isNotEmpty &&
        !packageRows.any((row) => row['id']?.toString() == packageId)) {
      return _customerEnvelope(
        ok: false,
        code: 'invalid_package',
        message: _customerCodeMessage('invalid_package'),
      );
    }
    final updated = <String, dynamic>{
      ...target,
      'name': name,
      'phone': phone,
      'email': params['p_email'],
      'address': params['p_address'],
      'area': params['p_area'],
      'package_id': packageId.isEmpty ? null : packageId,
      'expiry_date': params['p_expiry_date'],
      'connection_date': params['p_connection_date'],
      'billing_day': params['p_billing_day'],
      'monthly_fee': params['p_monthly_fee'],
      'notes': params['p_notes'],
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    };
    customerRows = [
      for (final row in customerRows) row['id'] == target['id'] ? updated : row,
    ];
    return _customerEnvelope(
      ok: true,
      code: 'applied',
      message: 'Customer updated successfully.',
      customer: updated,
    );
  }

  /// The REUSED set_customer_service_status contract: it RAISES (P0001,
  /// HTTP 400) instead of returning an envelope — Forbidden knob → invalid
  /// status → unknown/cross-tenant target — and only then writes the one
  /// status column. Success is an empty (null) body, like `returns void`.
  Object? _setCustomerServiceStatus(http.Request req) {
    if (statusRpcError != null) {
      return _error(req, 'P0001', message: statusRpcError);
    }
    final params = jsonDecode(req.body) as Map<String, dynamic>;
    final next = (params['next_status'] ?? '').toString();
    if (!_serviceStatuses.contains(next)) {
      return _error(req, 'P0001', message: 'Unknown service status.');
    }
    final targetId = (params['target'] ?? '').toString();
    var found = false;
    final rows = <Map<String, dynamic>>[];
    for (final row in customerRows) {
      if (row['id']?.toString() == targetId &&
          (row['tenant_id']?.toString() ?? tenantId) == tenantId) {
        found = true;
        rows.add({
          ...row,
          'status': next,
          'updated_at': DateTime.now().toUtc().toIso8601String(),
        });
      } else {
        rows.add(row);
      }
    }
    if (!found) return _error(req, 'P0001', message: 'Customer unavailable.');
    customerRows = rows;
    return null;
  }

  Future<void> login() async {
    await api.discover('ISPA');
    await api.authenticate('customer@example.test', 'password');
  }
}

class DisabledService extends UnconnectedPortalService
    implements TenantSession {
  @override
  UserContext? get userContext => null;
  @override
  TenantConfig? get tenant => null;
  @override
  Map<String, dynamic> get platformBranding => {};
  @override
  Map<String, bool> get features => {'billing': false};
  @override
  Stream<bool> get sessionChanges => const Stream.empty();
  @override
  Future<bool> restore() async => false;
  @override
  Future<void> discover(String identifier) async {}
  @override
  Future<void> changeTenant() async {}
}

class DiscoveryService extends DisabledService {
  TenantConfig? selected;
  @override
  TenantConfig? get tenant => selected;
  @override
  Map<String, dynamic> get platformBranding => {'app_name': 'My ISP'};
  @override
  Future<void> discover(String identifier) async {
    TenantConfig.identifier(identifier);
    selected = TenantConfig({
      'reference': 'fixture',
      'status': 'available',
      'branding': {'app_name': 'Fixture ISP', 'primary_color': '#345678'},
    });
  }

  @override
  Future<void> changeTenant() async {
    selected = null;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test('valid discovery and public branding are cached', () async {
    final h = Harness();
    await h.api.discover('ISPA');
    expect(h.api.tenant!.reference, reference);
    expect(TenantBranding(h.api.tenant!.branding).name, 'Fixture ISP');
    expect(
      (await SharedPreferences.getInstance()).getString(
        SupabasePortalService.cacheKey,
      ),
      isNot(contains('password')),
    );
    await h.client.dispose();
  });
  test('invalid code never establishes selected tenant', () async {
    final h = Harness()..invalid = true;
    await expectLater(h.api.discover('missing'), throwsA(isA<PortalFailure>()));
    expect(h.api.tenant, isNull);
    await h.client.dispose();
  });
  test('deep-link parser is strict', () {
    expect(TenantConfig.identifier('myisp://tenant/ISPA'), 'ISPA');
    expect(
      () => TenantConfig.identifier('https://evil.test/ISPA'),
      throwsA(isA<PortalFailure>()),
    );
  });
  test('branding colors fall back safely', () {
    expect(
      TenantBranding({'primary_color': 'bad'})
          .color('primary_color', Colors.blue),
      Colors.blue,
    );
    expect(
      TenantBranding({'primary_color': '#123456'})
          .color('primary_color', Colors.blue),
      const Color(0xff123456),
    );
  });
  test(
    'tenant mismatch rejects login and clears auth before customer reads',
    () async {
      final h = Harness()..mismatch = true;
      await h.api.discover('ISPA');
      await expectLater(
        h.api.authenticate('customer@example.test', 'password'),
        throwsA(isA<PortalFailure>()),
      );
      expect(h.client.auth.currentSession, isNull);
      expect(
        h.requests.where((r) => r.url.path.endsWith('/customers')),
        isEmpty,
      );
      await h.client.dispose();
    },
  );
  test('customer profile uses verified tenant and own user', () async {
    final h = Harness();
    await h.login();
    expect((await h.api.profile()).name, 'Customer A');
    final q = h.requests.last.url.queryParameters;
    expect(q['tenant_id'], 'eq.$tenantId');
    expect(q['id'], 'eq.$customerId');
    await h.client.dispose();
  });
  test(
    'bill list scopes customer and tenant and preserves decimal amounts',
    () async {
      final h = Harness();
      await h.login();
      final bills = await h.api.bills();
      expect(bills.single.amount, 100.25);
      expect(bills.single.paidAmount, 25.10);
      final q = h.requests.last.url.queryParameters;
      expect(q['tenant_id'], 'eq.$tenantId');
      expect(q['customer_id'], 'eq.$customerId');
      await h.client.dispose();
    },
  );
  test('ticket insertion sets verified ownership and category', () async {
    final h = Harness();
    await h.login();
    await h.api.createTicket(
      const TicketDraft('No Internet', 'Test', 'No internet connection'),
    );
    final body = jsonDecode(h.requests.last.body);
    expect(body['tenant_id'], tenantId);
    expect(body['customer_id'], customerId);
    expect(body['category'], 'no_internet');
    await h.client.dispose();
  });
  test('logout clears sensitive app and adapter state', () async {
    final h = Harness();
    final s = AppState(SnapshotRepository(), service: h.api);
    await s.selectTenant('ISPA');
    await s.authenticate('customer@example.test', 'password');
    await s.logout();
    expect(s.signedIn, false);
    expect(s.dashboard, isNull);
    expect(s.tickets, isEmpty);
    expect(h.client.auth.currentSession, isNull);
    await expectLater(h.api.profile(), throwsA(isA<PortalFailure>()));
    s.dispose();
    await h.client.dispose();
  });
  test('tenant switch clears session and public cache', () async {
    final h = Harness();
    await h.login();
    await h.api.changeTenant();
    expect(h.api.tenant, isNull);
    expect(h.client.auth.currentSession, isNull);
    expect(
      (await SharedPreferences.getInstance()).getString(
        SupabasePortalService.cacheKey,
      ),
      isNull,
    );
    await h.client.dispose();
  });
  for (final status in ['suspended', 'expired']) {
    test('$status public unavailable state blocks login', () async {
      final h = Harness()..unavailable = true;
      await h.api.discover('ISPA');
      expect(h.api.tenant!.available, false);
      await expectLater(
        h.api.authenticate('customer@example.test', 'password'),
        throwsA(isA<PortalFailure>()),
      );
      expect(h.requests.where((r) => r.url.path.endsWith('/token')), isEmpty);
      await h.client.dispose();
    });
  }
  testWidgets('disabled billing does not build customer data UI', (
    tester,
  ) async {
    final state = AppState(SnapshotRepository(), service: DisabledService());
    await tester.pumpWidget(
      AppScope(
        state: state,
        child: const MaterialApp(
          home: Scaffold(
            body: FeatureGate('billing', child: Text('Sensitive bills')),
          ),
        ),
      ),
    );
    expect(find.text('Sensitive bills'), findsNothing);
    expect(
      find.text('This feature is unavailable for your ISP.'),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });
  testWidgets('Discovery, tenant branding and ISP reset fit phone sizes', (
    tester,
  ) async {
    if (Platform.isWindows) {
      await (FontLoader('Roboto')..addFont(
            Future.value(
              ByteData.sublistView(
                File('C:/Windows/Fonts/arial.ttf').readAsBytesSync(),
              ),
            ),
          ))
          .load();
      await (FontLoader(
        'MaterialIcons',
      )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
    }
    for (final width in [320.0, 390.0, 430.0]) {
      tester.view.physicalSize = Size(width, 844);
      tester.view.devicePixelRatio = 1;
      final key = GlobalKey();
      final api = DiscoveryService();
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: ApaceApp(service: api),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('ISP Code'), findsOneWidget);
      if (width == 390) {
        await tester.runAsync(() async {
          final image =
              await (key.currentContext!.findRenderObject()!
                      as RenderRepaintBoundary)
                  .toImage();
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          await Directory('artifacts/screenshots').create(recursive: true);
          await File('artifacts/screenshots/phase6-discovery.png')
              .writeAsBytes(data!.buffer.asUint8List());
          image.dispose();
        });
      }
      await tester.enterText(find.byType(TextField).first, 'ISPA');
      await tester.ensureVisible(find.text('Continue'));
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(find.text('Fixture ISP'), findsOneWidget);
      expect(find.text('Email address'), findsOneWidget);
      await tester.ensureVisible(find.text('Change ISP'));
      await tester.tap(find.text('Change ISP'));
      await tester.pumpAndSettle();
      expect(find.text('ISP Code'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    }
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
  test(
    'Phase 7 cached telemetry is scoped and stale online status expires',
    () async {
      final h = Harness();
      await h.login();
      h.networkRows = [
        {
          'status': 'online',
          'ip_address': '10.0.0.1',
          'uptime_seconds': 60,
          'last_sync_at': DateTime.now().toUtc().toIso8601String(),
        },
      ];
      expect(
        (await h.api.synchronizedConnection())!.status,
        ConnectionStatus.online,
      );
      expect(
        h.requests.last.url.queryParameters['customer_id'],
        'eq.$customerId',
      );
      h.networkRows.first['last_sync_at'] = DateTime.now()
          .subtract(const Duration(minutes: 11))
          .toUtc()
          .toIso8601String();
      expect(
        (await h.api.synchronizedConnection())!.status,
        ConnectionStatus.unknown,
      );
      await h.client.dispose();
    },
  );

  test('customer login exposes one normalized user context', () async {
    final h = Harness();
    final state = AppState(SnapshotRepository(), service: h.api);
    await state.selectTenant('ISPA');
    await state.authenticate('customer@example.test', 'password');
    final context = state.userContext!;
    expect(context.isResolved, isTrue);
    expect(context.role, AppRole.customer);
    expect(context.exposesCustomerPortal, isTrue);
    expect(context.userId, userId);
    expect(context.tenantId, tenantId);
    expect(context.tenantReference, reference);
    expect(context.customerId, customerId);
    expect(context.email, 'customer@example.test');
    expect(context.hasFeature('billing'), isTrue);
    expect(context.hasFeature('not_enabled'), isFalse);
    expect(context.can('customers.manage'), isFalse);
    expect(state.feature('billing'), isTrue);
    expect(state.feature('not_enabled'), isFalse);
    await state.logout();
    expect(state.userContext, isNull);
    state.dispose();
    await h.client.dispose();
  });

  test('unknown backend role fails closed before any customer read', () async {
    final h = Harness()..role = 'root';
    await h.api.discover('ISPA');
    await expectLater(
      h.api.authenticate('customer@example.test', 'password'),
      throwsA(isA<PortalFailure>()),
    );
    expect(h.api.userContext, isNull);
    expect(h.client.auth.currentSession, isNull);
    expect(h.requests.where((r) => r.url.path.endsWith('/customers')), isEmpty);
    await h.client.dispose();
  });

  // ---------------------------------------------------------------------
  // Unified live role admission (the old customer-only rejection test was
  // replaced by the tests below because the product now admits every
  // authoritatively resolved role while keeping customer data closed).
  // ---------------------------------------------------------------------
  test('resolved ISP Admin with tenant membership is admitted', () async {
    final h = Harness()..role = 'isp_admin';
    await h.login();
    final context = h.api.userContext!;
    expect(context.isResolved, isTrue);
    expect(context.role, AppRole.ispAdmin);
    expect(context.hasTenant, isTrue);
    expect(context.exposesCustomerPortal, isFalse);
    expect(h.client.auth.currentSession, isNotNull);
    // Admission never opens customer data reads for an admin role: the
    // customer guard still fails closed without touching the backend.
    await expectLater(h.api.profile(), throwsA(isA<PortalFailure>()));
    expect(h.requests.where((r) => r.url.path.endsWith('/customers')), isEmpty);
    await h.client.dispose();
  });

  test('ISP Admin without a tenant membership is rejected', () async {
    final h = Harness()
      ..role = 'isp_admin'
      ..omitTenant = true;
    await h.api.discover('ISPA');
    await expectLater(
      h.api.authenticate('customer@example.test', 'password'),
      throwsA(isA<PortalFailure>()),
    );
    expect(h.api.userContext, isNull);
    expect(h.client.auth.currentSession, isNull);
    expect(h.requests.where((r) => r.url.path.endsWith('/customers')), isEmpty);
    await h.client.dispose();
  });

  test('valid Super Admin is admitted without an ISP tenant', () async {
    final h = Harness()
      ..role = 'super_admin'
      ..omitTenant = true;
    await h.login();
    final context = h.api.userContext!;
    expect(context.isResolved, isTrue);
    expect(context.role, AppRole.superAdmin);
    expect(context.hasTenant, isFalse);
    expect(h.client.auth.currentSession, isNotNull);
    // Platform admins never read customer rows or tenant feature flags.
    expect(h.requests.where((r) => r.url.path.endsWith('/customers')), isEmpty);
    expect(
      h.requests.where((r) => r.url.path.endsWith('/tenant_feature_enabled')),
      isEmpty,
    );
    await h.client.dispose();
  });

  test(
    'valid Super Admin Employee is admitted without an ISP tenant',
    () async {
      final h = Harness()
        ..role = 'super_admin_employee'
        ..omitTenant = true;
      await h.login();
      expect(h.api.userContext?.role, AppRole.superAdminEmployee);
      expect(h.api.userContext?.isResolved, isTrue);
      expect(h.api.userContext?.hasTenant, isFalse);
      expect(h.client.auth.currentSession, isNotNull);
      await h.client.dispose();
    },
  );

  test('valid ISP Employee with tenant membership is admitted', () async {
    final h = Harness()..role = 'isp_employee';
    await h.login();
    final context = h.api.userContext!;
    expect(context.isResolved, isTrue);
    expect(context.role, AppRole.ispEmployee);
    expect(context.hasTenant, isTrue);
    expect(h.client.auth.currentSession, isNotNull);
    await h.client.dispose();
  });

  test(
    'ISP Employee with zero permissions gets no protected navigation',
    () async {
      final h = Harness()..role = 'isp_employee';
      await h.login();
      final context = h.api.userContext!;
      expect(context.isResolved, isTrue);
      expect(context.permissions, isEmpty);
      expect(context.can('customers.view'), isFalse);
      final ids = [
        for (final item in RoleNavigationConfig.allowedFor(context)) item.id,
      ];
      expect(ids, ['tenant.profile']);
      expect(
        RouteGuard.decideById(context, 'tenant.customers').denial,
        AccessDenial.missingPermission,
      );
      expect(
        RouteGuard.decideById(context, 'tenant.settings').denial,
        AccessDenial.missingPermission,
      );
      await h.client.dispose();
    },
  );

  test('invalid customer profile remains rejected', () async {
    final h = Harness()..invalidCustomer = true;
    await h.api.discover('ISPA');
    await expectLater(
      h.api.authenticate('customer@example.test', 'password'),
      throwsA(isA<PortalFailure>()),
    );
    expect(h.api.userContext, isNull);
    expect(h.client.auth.currentSession, isNull);
    await h.client.dispose();
  });

  test(
    'inactive privileged account is rejected when status is authoritative',
    () async {
      final h = Harness()
        ..role = 'isp_admin'
        ..membershipStatus = 'suspended';
      await h.api.discover('ISPA');
      await expectLater(
        h.api.authenticate('customer@example.test', 'password'),
        throwsA(isA<PortalFailure>()),
      );
      expect(h.api.userContext, isNull);
      expect(h.client.auth.currentSession, isNull);
      await h.client.dispose();
    },
  );

  test('unauthenticated and unresolved contexts are never admitted', () {
    final unauthenticated = AdmissionPolicy.evaluate(authenticated: false);
    expect(unauthenticated.admitted, isFalse);
    expect(unauthenticated.status, AdmissionStatus.unauthenticated);

    final noMembership = AdmissionPolicy.evaluate(authenticated: true);
    expect(noMembership.admitted, isFalse);
    expect(noMembership.status, AdmissionStatus.missingMembership);

    final unresolved = AdmissionPolicy.evaluate(
      authenticated: true,
      context: UserContext.unresolved(reason: 'unknown_role'),
    );
    expect(unresolved.admitted, isFalse);
    expect(unresolved.status, AdmissionStatus.unresolvedRole);
  });

  test('generic ambiguous admin is never promoted to Super Admin', () async {
    expect(AppRole.parse('admin'), AppRole.unknown);
    expect(AppRole.parse('admin', hasTenantContext: true), AppRole.ispAdmin);
    final h = Harness()..role = 'admin';
    await h.login();
    final context = h.api.userContext!;
    expect(context.role, AppRole.ispAdmin);
    expect(context.role, isNot(AppRole.superAdmin));
    expect(AppWorkspace.of(context.role), AppWorkspace.tenant);
    expect(
      AdmissionPolicy.evaluate(authenticated: true, context: context).admitted,
      isTrue,
    );
    await h.client.dispose();
  });

  testWidgets('admitted ISP Admin lands in the ISP Admin shell', (
    tester,
  ) async {
    // The service/session must live in the real (non fake-async) zone so its
    // teardown can complete inside runAsync.
    late final Harness h;
    late final AppState state;
    await tester.runAsync(() async {
      h = Harness()..role = 'isp_admin';
      state = AppState(SnapshotRepository(), service: h.api);
      await state.selectTenant('ISPA');
      await state.authenticate('customer@example.test', 'password');
      // The dashboard is a real module that loads live data on first build,
      // and mock HTTP started inside the fake-async test zone never flushes
      // — so prime the load here, in the real zone. The screen then renders
      // the cached snapshot without touching the network during pumps.
      await state.loadIspDashboard();
      // Same for the customers module: its first page is AppState-cached,
      // so priming here prevents a shell rebuild from loading in the
      // fake-async zone.
      await state.loadIspCustomers(const IspCustomerQuery());
      // The billing module also loads on first build (it now renders real
      // invoices) — prime it for the same reason.
      await state.loadIspInvoices(const IspInvoiceQuery());
      // Same for the payments module: it is a real screen now, so its
      // first page is primed here (fake-async zone never flushes HTTP and
      // the service's 20s timeouts would linger as pending timers).
      await state.loadIspPayments(const IspPaymentQuery());
      // …and for the due / overdue workspace (also a real screen).
      await state.loadIspDues(const IspDueQuery());
    });
    expect(state.userContext?.role, AppRole.ispAdmin);
    await tester.pumpWidget(
      AppScope(
        state: state,
        child: MaterialApp(home: resolveLanding(state)),
      ),
    );
    // The dashboard future was primed in the real zone (runAsync above), and
    // Dart delivers listeners of an already-completed future on the completing
    // zone's microtask queue — which the fake-async test zone cannot drain.
    // Yield to the real event loop once so the FutureBuilder receives its
    // value, then let frames settle normally.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pumpAndSettle();
    expect(find.byType(RoleAppShell), findsOneWidget);
    expect(
      tester.widget<RoleAppShell>(find.byType(RoleAppShell)).workspace,
      AppWorkspace.tenant,
    );
    expect(find.byType(AppShell), findsNothing);
    final bar = tester.widget<NavigationBar>(find.byType(NavigationBar));
    final labels = [
      for (final d in bar.destinations) (d as NavigationDestination).label,
    ];
    expect(labels, containsAll(['Dashboard', 'Customers', 'Payments']));
    // The dashboard module itself renders real KPI content, not a placeholder.
    expect(find.text('Total Customers'), findsOneWidget);
    expect(find.byType(ModulePlaceholderScreen), findsNothing);
    // Every allowed module stays mounted in the shell's IndexedStack beside
    // the dashboard, but default finders only traverse the selected (onstage)
    // child — so the customers module must be selected through the bottom bar
    // (the drawer reuses the same label, hence the NavigationBar scoping).
    expect(
      find.byType(IspCustomersScreen, skipOffstage: false),
      findsOneWidget,
    );
    // …and so does the payments module (a real screen since this phase).
    expect(find.byType(IspPaymentsScreen, skipOffstage: false), findsOneWidget);
    // …and the due / overdue collections workspace.
    expect(find.byType(IspDueScreen, skipOffstage: false), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Customers'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(IspCustomersScreen), findsOneWidget);
    expect(find.byType(ModulePlaceholderScreen), findsNothing);
    expect(find.text('Customer A'), findsOneWidget);
    expect(find.text('1 customer'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
    await tester.runAsync(() => h.client.dispose());
  });
}
