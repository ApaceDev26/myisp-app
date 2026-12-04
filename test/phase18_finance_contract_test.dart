import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:http/http.dart' as http;
import 'package:apace_isp/core/models/isp_finance.dart';
import 'package:apace_isp/core/models/isp_expenses.dart';
import 'package:apace_isp/core/models/isp_reports.dart';
import 'package:apace_isp/core/models/tenant.dart';

import 'phase6_test.dart' show Harness, reference;

// Transport-level client tests, NOT hosted compatibility evidence.
// Parameter names are snapshotted from the actual backend migrations.
class FinanceContractHarness extends Harness {
  final calls = <http.Request>[];
  String? errorCode;

  @override
  Future<http.Response> handle(http.Request req) async {
    final name = req.url.pathSegments.last;
    if (name.startsWith('tenant_finance_') ||
        name.startsWith('tenant_income_') ||
        name == 'tenant_expense_approve' ||
        name == 'tenant_pnl_report' ||
        name == 'tenant_reports_overview' ||
        name == 'tenant_collection_report_page') {
      calls.add(req);
      return http.Response(
        jsonEncode(
          errorCode != null
              ? {'code': errorCode, 'message': 'Forbidden'}
              : {
                  'ok': true,
                  'code': 'created',
                  'owner_or_admin': true,
                  'accounts': [],
                  'categories': [],
                  'rows': [],
                  'total': 0,
                  'count': 0,
                  'rows_total': 0,
                  'offset': 0,
                  'limit': 50,
                  for (final key in IspReportsOverview.keys) key: 0,
                  'collection_success_rate': null,
                },
        ),
        errorCode == null ? 200 : 403,
        headers: {'content-type': 'application/json'},
        request: req,
      );
    }
    return super.handle(req);
  }
}

IncomeDraft incomeDraft() => IncomeDraft(
  amount: 12.34,
  method: 'cash',
  accountId: reference,
  receivedAt: DateTime.parse('2026-10-01T12:00:00+06:00'),
  description: 'Installation',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  final range = IspReportRange.of(IspReportRangePreset.today);

  test('13 finance RPCs send the exact migration parameter sets', () async {
    final h = FinanceContractHarness()..role = 'isp_admin';
    addTearDown(h.client.dispose);
    await h.login();
    await h.api.loadIspFinanceContext();
    await h.api.loadIspFinanceAccounts();
    await h.api.saveFinanceAccount(
      const FinanceAccountDraft(name: 'Cash', kind: 'cash'),
    );
    await h.api.setExpenseApprovalRequired(required: true);
    await h.api.loadIspIncomeCategories();
    await h.api.saveIncomeCategory(const IncomeCategoryDraft(name: 'Fees'));
    await h.api.loadIspIncomes(const IspIncomeQuery());
    await h.api.saveIncome(incomeDraft());
    await h.api.voidIncome(reference);
    await h.api.decideExpense(reference, decision: ExpenseDecision.reject);
    await h.api.loadIspPnlReport(range);
    await h.api.loadIspReportsOverview(range);
    await h.api.loadIspCollectionPage(IspCollectionPageQuery(range: range));

    final raw = File('test/fixtures/phase18_finance_contract.json')
        .readAsStringSync()
        .replaceFirst('\uFEFF', '');
    final contracts = {
      for (final row in jsonDecode(raw) as List)
        row['rpc'] as String: (row['parameters'] as List).cast<String>(),
    };
    expect(contracts, hasLength(13));
    expect(h.calls, hasLength(13));
    for (final call in h.calls) {
      final name = call.url.pathSegments.last;
      final body = jsonDecode(call.body) as Map<String, dynamic>;
      expect(body.keys, unorderedEquals(contracts[name]!), reason: name);
      expect(body, isNot(contains('p_tenant_id')));
    }
    final income = jsonDecode(
      h.calls
          .singleWhere((r) => r.url.path.endsWith('/tenant_income_save'))
          .body,
    ) as Map<String, dynamic>;
    expect(income['p_amount_cents'], 1234);
    expect(income['p_received_at'], '2026-10-01T06:00:00.000Z');
    expect(income['p_description'], 'Installation');
    expect(income['p_id'], isNull);
  });

  test(
    'expense account survives normalization and reaches the finance RPC',
    () async {
      final h = FinanceContractHarness()..role = 'isp_admin';
      addTearDown(h.client.dispose);
      await h.login();
      await h.api.saveExpense(
        ExpenseDraft(
          amount: 12.34,
          method: 'cash',
          spentAt: DateTime(2026, 10, 1),
          description: 'Fuel',
          accountId: ' $reference ',
        ),
      );
      final request = h.requests.singleWhere(
        (r) => r.url.path.endsWith('/tenant_expense_save'),
      );
      final params = jsonDecode(request.body) as Map<String, dynamic>;
      expect(params['p_account_id'], reference);
      expect(params['p_amount_cents'], 1234);
      expect(params, isNot(contains('p_tenant_id')));
    },
  );

  for (final role in [
    'super_admin',
    'super_admin_employee',
    'customer',
    'isp_employee',
  ]) {
    test(
      '$role without tenant finance grants issues zero finance requests',
      () async {
        final h = FinanceContractHarness()..role = role;
        addTearDown(h.client.dispose);
        await h.login();
        await expectLater(
          h.api.loadIspReportsOverview(range),
          throwsA(isA<PortalFailure>()),
        );
        await expectLater(
          h.api.loadIspCollectionPage(IspCollectionPageQuery(range: range)),
          throwsA(isA<PortalFailure>()),
        );
        await expectLater(
          h.api.loadIspFinanceContext(),
          throwsA(isA<PortalFailure>()),
        );
        await expectLater(
          h.api.loadIspFinanceAccounts(),
          throwsA(isA<PortalFailure>()),
        );
        await expectLater(
          h.api.loadIspIncomeCategories(),
          throwsA(isA<PortalFailure>()),
        );
        expect(
          (await h.api.saveIncomeCategory(
            const IncomeCategoryDraft(name: 'Fees'),
          )).state,
          IncomeMutationState.unauthorized,
        );
        expect(
          (await h.api.voidIncome(reference)).state,
          IncomeMutationState.unauthorized,
        );
        expect(
          (await h.api.saveFinanceAccount(
            const FinanceAccountDraft(name: 'Cash', kind: 'cash'),
          )).state,
          AccountMutationState.unauthorized,
        );
        await expectLater(
          h.api.loadIspIncomes(const IspIncomeQuery()),
          throwsA(isA<PortalFailure>()),
        );
        await expectLater(
          h.api.loadIspPnlReport(range),
          throwsA(isA<PortalFailure>()),
        );
        expect(
          (await h.api.saveIncome(incomeDraft())).state,
          IncomeMutationState.unauthorized,
        );
        expect(
          (await h.api.setExpenseApprovalRequired(required: true)).state,
          AccountMutationState.unauthorized,
        );
        expect(
          (await h.api.decideExpense(
            reference,
            decision: ExpenseDecision.approve,
          )).state,
          ApprovalMutationState.unauthorized,
        );
        expect(h.calls, isEmpty);
      },
    );
  }

  test(
    'staff cannot turn finance grants into account administration',
    () async {
      final h = FinanceContractHarness()
        ..role = 'isp_employee'
        ..permissions = [
          'income.view',
          'income.create',
          'income.edit',
          'expenses.view',
          'expenses.approve',
          'reports.view',
        ];
      addTearDown(h.client.dispose);
      await h.login();
      final result = await h.api.saveFinanceAccount(
        const FinanceAccountDraft(name: 'Cash', kind: 'cash'),
      );
      expect(result.state, AccountMutationState.unauthorized);
      expect(
        (await h.api.setExpenseApprovalRequired(required: true)).state,
        AccountMutationState.unauthorized,
      );
      expect(h.calls, isEmpty);
    },
  );

  for (final grants in [
    ['reports.view', 'income.view'],
    ['reports.view', 'expenses.view'],
    ['income.view', 'expenses.view'],
  ]) {
    test('P&L requires all three grants: $grants', () async {
      final h = FinanceContractHarness()
        ..role = 'isp_employee'
        ..permissions = grants;
      addTearDown(h.client.dispose);
      await h.login();
      await expectLater(
        h.api.loadIspPnlReport(range),
        throwsA(isA<PortalFailure>()),
      );
      expect(h.calls, isEmpty);
    });
  }

  test(
    'server authorization denial remains denied after client admission',
    () async {
      final h = FinanceContractHarness()
        ..role = 'isp_admin'
        ..errorCode = '42501';
      addTearDown(h.client.dispose);
      await h.login();
      final result = await h.api.saveIncome(incomeDraft());
      expect(result.state, IncomeMutationState.unauthorized);
      expect(h.calls, hasLength(1));
    },
  );
}
