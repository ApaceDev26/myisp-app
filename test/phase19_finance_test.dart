import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:apace_isp/core/models/isp_expenses.dart';
import 'package:apace_isp/core/models/isp_finance.dart';
import 'package:apace_isp/core/models/isp_reports.dart';
import 'package:apace_isp/core/models/tenant.dart';
import 'package:apace_isp/core/widgets/components.dart';
import 'package:apace_isp/features/expenses/expense_form_screen.dart';
import 'package:apace_isp/features/reports/collection_page_screen.dart';
import 'package:apace_isp/features/reports/reports_home_screen.dart';

import 'customers_module_test.dart' show screenHost;
import 'navigation_test.dart' show customerContext, ispStaffContext;
import 'phase17_test.dart'
    show FakeExpenseSession, stateWith, settle, teardownState;
import 'phase18_finance_contract_test.dart' show FinanceContractHarness;

const account = IspFinanceAccount(
  id: '11111111-1111-4111-8111-111111111111',
  name: 'Office cash',
  kind: 'cash',
  balance: 200,
);
const expense = IspExpense(
  id: '22222222-2222-4222-8222-222222222222',
  amount: 50,
  description: 'Fuel',
  method: 'cash',
);
Map<String, dynamic> overviewEnvelope() => {
  for (final key in IspReportsOverview.keys) key: 0,
  'collection_total': 1250,
  'collection_success_rate': null,
};
Map<String, dynamic> pageEnvelope({int offset = 0}) => {
  'total': 1200,
  'count': 51,
  'rows_total': 51,
  'offset': offset,
  'limit': 50,
  'rows': [
    for (var i = offset; i < (offset == 0 ? 50 : 51); i++)
      {
        'id': 'pay-$i',
        'customer': 'Customer $i',
        'amount': 10,
        'method': 'cash',
      },
  ],
};

class ReportSession extends FakeExpenseSession {
  final pageQueries = <IspCollectionPageQuery>[];
  int overviewLoads = 0;
  bool fail = false;
  @override
  Future<IspReportsOverview> loadIspReportsOverview(
    IspReportRange range,
  ) async {
    overviewLoads++;
    if (fail) throw const PortalFailure('Report unavailable.');
    return IspReportsOverview.fromEnvelope(overviewEnvelope());
  }

  @override
  Future<IspCollectionPage> loadIspCollectionPage(
    IspCollectionPageQuery query,
  ) async {
    pageQueries.add(query);
    if (fail) throw const PortalFailure('Report unavailable.');
    return IspCollectionPage.fromEnvelope(pageEnvelope(offset: query.offset));
  }
}

class DelayedReportHarness extends FinanceContractHarness {
  final entered = Completer<void>();
  final release = Completer<void>();
  @override
  Future<http.Response> handle(http.Request request) async {
    final response = await super.handle(request);
    if (request.url.path.endsWith('/tenant_reports_overview')) {
      entered.complete();
      await release.future;
    }
    return response;
  }
}

Future<void> fillExpense(WidgetTester tester) async {
  await tester.enterText(find.byType(TextFormField).at(0), '50');
  await tester.enterText(find.byType(TextFormField).at(1), 'Fuel');
}

Future<void> submitExpense(WidgetTester tester) async {
  final button = find.widgetWithText(PrimaryButton, 'Record expense');
  await tester.ensureVisible(button);
  await tester.tap(button);
  await settle(tester, 8);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'report parsers reject incomplete money envelopes and preserve null rate',
    () {
      expect(() => IspReportsOverview.fromEnvelope({}), throwsFormatException);
      expect(() => IspCollectionPage.fromEnvelope({}), throwsFormatException);
      final overview = IspReportsOverview.fromEnvelope(overviewEnvelope());
      expect(overview.successRate, isNull);
      expect(overview.values['collection_total'], 1250);
      expect(IspCollectionPage.fromEnvelope(pageEnvelope()).hasMore, isTrue);
      expect(
        IspCollectionPage.fromEnvelope(pageEnvelope(offset: 50)).hasMore,
        isFalse,
      );
    },
  );

  test(
    'expense parses posted/account/approval metadata and typed refusals',
    () {
      final row = IspExpense.fromRow({
        'id': expense.id,
        'amount': 50,
        'account_id': account.id,
        'account': account.name,
        'approval_status': 'approved',
        'posted_at': '2026-10-01T00:00:00Z',
      });
      expect(row.isPosted, isTrue);
      expect(row.accountId, account.id);
      expect(row.approvalStatus, 'approved');
      for (final (code, state) in [
        ('already_posted', ExpenseMutationState.alreadyPosted),
        ('account_required', ExpenseMutationState.accountRequired),
        ('account_not_found', ExpenseMutationState.accountNotFound),
      ]) {
        final result = ExpenseMutationResult.fromEnvelope({
          'ok': false,
          'code': code,
        });
        expect(result.state, state);
        expect(result.isSuccess, isFalse);
      }
    },
  );

  test(
    'paged RPC sends search/sort/bounds without caller tenant scope',
    () async {
      final h = FinanceContractHarness()..role = 'isp_admin';
      addTearDown(h.client.dispose);
      await h.login();
      final range = IspReportRange.today();
      await h.api.loadIspCollectionPage(
        IspCollectionPageQuery(
          range: range,
          search: ' cash% ',
          offset: -3,
          limit: 500,
          sort: CollectionPageSort.amount,
          ascending: true,
        ),
      );
      final body = jsonDecode(h.calls.single.body) as Map<String, dynamic>;
      expect(body['p_limit'], 200);
      expect(body['p_offset'], 0);
      expect(body['p_search'], 'cash%');
      expect(body['p_sort'], 'amount');
      expect(body['p_dir'], 'asc');
      expect(body['p_from'], range.fromUtcIso);
      expect(body, isNot(contains('p_tenant_id')));
    },
  );

  test('report-only staff can read both additive report RPCs', () async {
    final h = FinanceContractHarness()
      ..role = 'isp_employee'
      ..permissions = ['reports.view'];
    addTearDown(h.client.dispose);
    await h.login();
    await h.api.loadIspReportsOverview(IspReportRange.today());
    await h.api.loadIspCollectionPage(
      IspCollectionPageQuery(range: IspReportRange.today()),
    );
    expect(h.calls, hasLength(2));
  });

  for (final feature in ['payments', 'customers', 'billing']) {
    test('overview refuses disabled $feature before report RPC', () async {
      final h = FinanceContractHarness()..role = 'isp_admin';
      h.featureFlags[feature] = false;
      addTearDown(h.client.dispose);
      await h.login();
      await expectLater(
        h.api.loadIspReportsOverview(IspReportRange.today()),
        throwsA(isA<PortalFailure>()),
      );
      expect(h.calls, isEmpty);
    });
  }

  test('changed tenant confirmation prevents report access', () async {
    final h = FinanceContractHarness()..role = 'isp_admin';
    addTearDown(h.client.dispose);
    await h.login();
    h.mismatch = true;
    await expectLater(
      h.api.loadIspReportsOverview(IspReportRange.today()),
      throwsA(isA<PortalFailure>()),
    );
    expect(h.calls, isEmpty);
  });

  test('in-flight report response is rejected after logout', () async {
    final h = DelayedReportHarness()..role = 'isp_admin';
    addTearDown(h.client.dispose);
    await h.login();
    final pending = h.api.loadIspReportsOverview(IspReportRange.today());
    final assertion = expectLater(pending, throwsA(isA<PortalFailure>()));
    await h.entered.future;
    await h.api.signOut();
    h.release.complete();
    await assertion;
  });

  test(
    'report cache keys separate pages and refresh clears both RPCs',
    () async {
      final session = ReportSession();
      final state = stateWith(session);
      addTearDown(state.dispose);
      final range = state.reportRange;
      await state.loadIspReportsOverview(range);
      await state.loadIspReportsOverview(range);
      await state.loadIspCollectionPage(IspCollectionPageQuery(range: range));
      await state.loadIspCollectionPage(
        IspCollectionPageQuery(range: range, offset: 50),
      );
      expect(session.overviewLoads, 1);
      expect(session.pageQueries.map((q) => q.offset), [0, 50]);
      state.invalidateReportsState();
      await state.loadIspReportsOverview(range);
      expect(session.overviewLoads, 2);
      state.invalidateFinancialState();
      await state.loadIspCollectionPage(IspCollectionPageQuery(range: range));
      expect(session.pageQueries, hasLength(3));
    },
  );

  testWidgets(
    'approval requires explicit active account; selected id reaches draft',
    (tester) async {
      final session = FakeExpenseSession()
        ..categories = []
        ..finance = const IspFinanceContext(
          ownerOrAdmin: true,
          approvalRequired: true,
        )
        ..accounts = [
          account,
          const IspFinanceAccount(
            id: 'old',
            name: 'Archived cash',
            kind: 'cash',
            balance: 0,
            active: false,
          ),
        ];
      final state = stateWith(session);
      await tester.pumpWidget(screenHost(state, const ExpenseFormScreen()));
      await settle(tester, 8);
      await fillExpense(tester);
      await submitExpense(tester);
      expect(session.savedDrafts, isEmpty);
      expect(find.text('Select a payment account.'), findsOneWidget);
      final picker = find.byWidgetPredicate(
        (w) =>
            w is DropdownButtonFormField<String> &&
            w.decoration.labelText == 'Payment account',
      );
      await tester.ensureVisible(picker);
      await tester.tap(picker);
      await tester.pumpAndSettle();
      expect(find.text('Archived cash'), findsNothing);
      await tester.tap(find.text('Office cash').last);
      await tester.pumpAndSettle();
      await submitExpense(tester);
      expect(session.savedDrafts.single.accountId, account.id);
      await teardownState(tester, state);
    },
  );

  testWidgets('account load failure disables writes and retry recovers', (
    tester,
  ) async {
    final session = FakeExpenseSession()
      ..categories = []
      ..accounts = null;
    final state = stateWith(session);
    await tester.pumpWidget(screenHost(state, const ExpenseFormScreen()));
    await settle(tester, 8);
    await fillExpense(tester);
    await submitExpense(tester);
    expect(session.savedDrafts, isEmpty);
    expect(find.text('Retry accounts'), findsOneWidget);
    session.accounts = [account];
    await tester.ensureVisible(find.text('Retry accounts'));
    await tester.tap(find.text('Retry accounts'));
    await settle(tester, 8);
    await submitExpense(tester);
    expect(session.savedDrafts, hasLength(1));
    expect(session.savedDrafts.single.accountId, isNull); // direct-mode default
    await teardownState(tester, state);
  });

  testWidgets('posted expense locks editing but permits authorized void', (
    tester,
  ) async {
    final session = FakeExpenseSession()
      ..categories = []
      ..accounts = [account];
    final state = stateWith(session);
    final posted = IspExpense(
      id: expense.id,
      amount: 50,
      description: 'Posted fuel',
      postedAt: DateTime.utc(2026, 10, 1),
      accountId: account.id,
      account: account.name,
    );
    await tester.pumpWidget(
      screenHost(state, ExpenseFormScreen(expense: posted)),
    );
    await settle(tester, 8);
    expect(find.text('Save changes'), findsNothing);
    expect(find.textContaining('already moved money'), findsOneWidget);
    expect(
      tester.widget<TextFormField>(find.byType(TextFormField).first).enabled,
      isFalse,
    );
    await tester.ensureVisible(find.text('Void expense'));
    await tester.tap(find.text('Void expense'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Void expense').last);
    await settle(tester, 8);
    expect(session.voidedIds, [expense.id]);
    expect(session.savedDrafts, isEmpty);
    await teardownState(tester, state);
  });

  for (final context in [
    customerContext(),
    ispStaffContext(permissions: ['expenses.view']),
  ]) {
    testWidgets('direct expense form cannot grant writes to ${context.role}', (
      tester,
    ) async {
      final session = FakeExpenseSession(context: context)..categories = [];
      final state = stateWith(session);
      await tester.pumpWidget(screenHost(state, const ExpenseFormScreen()));
      await settle(tester, 8);
      await fillExpense(tester);
      await submitExpense(tester);
      expect(session.savedDrafts, isEmpty);
      await teardownState(tester, state);
    });
  }

  testWidgets('existing expense account is retained when editing', (
    tester,
  ) async {
    final session = FakeExpenseSession()
      ..categories = []
      ..accounts = [account];
    final state = stateWith(session);
    await tester.pumpWidget(
      screenHost(
        state,
        ExpenseFormScreen(
          expense: IspExpense(
            id: expense.id,
            amount: 50,
            description: 'Fuel',
            method: 'cash',
            accountId: account.id,
            account: account.name,
          ),
        ),
      ),
    );
    await settle(tester, 8);
    final save = find.widgetWithText(PrimaryButton, 'Save changes');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await settle(tester, 8);
    expect(session.savedDrafts.single.accountId, account.id);
    await teardownState(tester, state);
  });

  testWidgets('server posted refusal prevents a second edit attempt', (
    tester,
  ) async {
    final session = FakeExpenseSession()
      ..categories = []
      ..saveResult = const ExpenseMutationResult(
        state: ExpenseMutationState.alreadyPosted,
        message: 'Already posted.',
      );
    final state = stateWith(session);
    await tester.pumpWidget(
      screenHost(state, const ExpenseFormScreen(expense: expense)),
    );
    await settle(tester, 8);
    final save = find.widgetWithText(PrimaryButton, 'Save changes');
    await tester.ensureVisible(save);
    await tester.tap(save);
    await settle(tester, 8);
    await tester.tap(find.text('Try again'));
    await settle(tester, 8);
    expect(find.text('Save changes'), findsNothing);
    expect(session.savedDrafts, hasLength(1));
    expect(find.text('Void expense'), findsOneWidget);
    await teardownState(tester, state);
  });

  testWidgets('collection error retries without substituting zero totals', (
    tester,
  ) async {
    final session = ReportSession()..fail = true;
    final state = stateWith(session);
    await tester.pumpWidget(screenHost(state, const CollectionPageScreen()));
    await settle(tester, 8);
    expect(find.text('Report unavailable.'), findsOneWidget);
    expect(find.textContaining('Range collected:'), findsNothing);
    session.fail = false;
    await tester.tap(find.text('Retry'));
    await settle(tester, 8);
    expect(session.pageQueries, hasLength(2));
    expect(find.text('51 matching payments'), findsOneWidget);
    await teardownState(tester, state);
  });

  testWidgets('restricted subscription cannot save expense', (tester) async {
    final session = FakeExpenseSession()
      ..categories = []
      ..finance = const IspFinanceContext(ownerOrAdmin: true, readOnly: true);
    final state = stateWith(session);
    await tester.pumpWidget(screenHost(state, const ExpenseFormScreen()));
    await settle(tester, 8);
    await fillExpense(tester);
    await submitExpense(tester);
    expect(session.savedDrafts, isEmpty);
    await teardownState(tester, state);
  });

  testWidgets('overview shows server total and honest null rate', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(320, 760));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final session = ReportSession();
    final state = stateWith(session);
    await tester.pumpWidget(screenHost(state, const ReportsHomeScreen()));
    await settle(tester, 8);
    expect(find.text('No attempts'), findsOneWidget);
    expect(find.text(money(1250)), findsOneWidget);
    expect(session.overviewLoads, 1);
    expect(tester.takeException(), isNull);
    await teardownState(tester, state);
  });

  testWidgets('collection next page and search reset use server windows', (
    tester,
  ) async {
    final session = ReportSession();
    final state = stateWith(session);
    await tester.pumpWidget(screenHost(state, const CollectionPageScreen()));
    await settle(tester, 8);
    await tester.ensureVisible(find.text('Next'));
    await tester.tap(find.text('Next'));
    await settle(tester, 8);
    expect(session.pageQueries.last.offset, 50);
    expect(find.text('Customer 50'), findsOneWidget);
    await tester.ensureVisible(find.byType(TextField));
    await tester.enterText(find.byType(TextField), 'cash');
    await tester.tap(find.byTooltip('Search payments'));
    await settle(tester, 8);
    expect(session.pageQueries.last.offset, 0);
    expect(session.pageQueries.last.search, 'cash');
    await teardownState(tester, state);
  });
}
