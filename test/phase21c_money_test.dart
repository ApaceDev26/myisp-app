import 'dart:convert';

import 'package:apace_isp/core/models/money_input.dart';
import 'package:apace_isp/core/models/isp_expenses.dart';
import 'package:apace_isp/core/models/isp_finance.dart';
import 'package:apace_isp/core/models/isp_record_payment.dart';
import 'package:apace_isp/features/expenses/expense_form_screen.dart';
import 'package:apace_isp/features/finance/income_form_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'customers_module_test.dart' show screenHost;
import 'phase17_test.dart' as expenses;
import 'phase17_finance_test.dart' as finance;
import 'phase18_finance_contract_test.dart' show FinanceContractHarness;
import 'phase6_test.dart' show reference;

IncomeDraft income(String text) => IncomeDraft(
  amount: 0,
  amountText: text,
  method: 'cash',
  accountId: reference,
  receivedAt: DateTime(2026, 10, 1),
  description: 'Synthetic fee',
);
ExpenseDraft expense(String text) => ExpenseDraft(
  amount: 0,
  amountText: text,
  method: 'cash',
  spentAt: DateTime(2026, 10, 1),
  description: 'Synthetic cost',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test('storage max and first overflowing cent for every draft', () {
    expect(income('9999999999.99').sanitized().amountCents, 999999999999);
    expect(expense('9999999999.99').sanitized().amountCents, 999999999999);
    expect(income('10000000000.00').amountCents, isNull);
    expect(expense('10000000000.00').amountCents, isNull);
    expect(RecordPaymentRules.centsOf(9999999999.99), 999999999999);
    expect(RecordPaymentRules.centsOf(10000000000), isNull);
  });
  for (final text in [
    '1.005',
    '1.000',
    '0.001',
    '1e2',
    'NaN',
    'Infinity',
    '1,000.00',
    '৳ 10',
    '+1',
    '.50',
    '1.',
    '999999999999999999999999999999999',
  ]) {
    test('unsupported or inexact input rejected: $text', () {
      expect(MoneyInput.cents(text), isNull);
      expect(income(text).sanitized().validate(), isNotNull);
      expect(expense(text).sanitized().validate(), isNotNull);
    });
  }
  test('positive books and signed opening with authorized overdraft', () {
    for (final text in ['0', '-1', '-0.00']) {
      expect(income(text).amountCents, isNull);
      expect(expense(text).amountCents, isNull);
    }
    const draft = FinanceAccountDraft(
      name: 'Cash',
      kind: 'cash',
      openingText: '-9999999999.99',
      overdraftText: '9999999999.99',
    );
    expect(draft.sanitized().openingCents, -999999999999);
    expect(draft.validate(), isNull);
    expect(
      const FinanceAccountDraft(
        name: 'Cash',
        kind: 'cash',
        openingText: '-1',
        overdraftText: '0',
      ).validate(),
      isNotNull,
    );
    expect(
      const FinanceAccountDraft(
        name: 'Cash',
        kind: 'cash',
        overdraftText: 'invalid',
      ).validate(),
      isNotNull,
    );
    expect(
      const FinanceAccountDraft(name: 'Cash', kind: 'cash').validate(),
      isNull,
    );
  });
  test('decimal round trips exact and arithmetic noise refused', () {
    for (final cents in [0, 1, 29, 12345, 999999999999, -999999999999]) {
      expect(MoneyInput.cents(MoneyInput.decimal(cents), signed: true), cents);
    }
    expect(MoneyInput.cents('0.10')! + MoneyInput.cents('0.20')!, 30);
    expect(MoneyInput.fromNumber(0.1 + 0.2), isNull);
    expect(
      MoneyInput.cents(MoneyInput.decimal(MoneyInput.maxCents + 1)),
      isNull,
    );
    for (final value in [
      double.nan,
      double.infinity,
      double.negativeInfinity,
      1.005,
    ]) {
      expect(MoneyInput.fromNumber(value), isNull);
      expect(RecordPaymentRules.centsOf(value), isNull);
    }
  });
  test('payment raw text survives normalization without rounding', () {
    RecordPaymentRequest request(String text) => RecordPaymentRequest(
      invoiceId: reference,
      customerId: reference,
      amount: 0,
      amountText: text,
      method: IspPaymentMethod.cash,
      idempotencyKey: reference,
    );
    expect(request('9999999999.99').sanitized().amountCents, 999999999999);
    expect(request('0.29').sanitized().amountCents, 29);
    for (final text in ['10000000000.00', '1.005', '1e2', 'NaN', '-1', '0']) {
      expect(request(text).sanitized().amountError, isNotNull);
    }
    // Invoice balance arithmetic operates on cents, not 0.3 - 0.1 doubles.
    expect(
      RecordPaymentRules.centsOf(0.3)! - RecordPaymentRules.centsOf(0.1)!,
      20,
    );
  });
  test(
    'raw decimal survives sanitation and integer RPC serialization',
    () async {
      final h = FinanceContractHarness()..role = 'isp_admin';
      addTearDown(h.client.dispose);
      await h.login();
      await h.api.saveIncome(income('9999999999.99'));
      final body = jsonDecode(h.calls.single.body) as Map<String, dynamic>;
      expect(body['p_amount_cents'], 999999999999);
      expect(body.containsKey('amountText'), isFalse);
      h.calls.clear();
      await h.api.saveIncome(income('1.005'));
      expect(h.calls, isEmpty);
    },
  );
  testWidgets('expense form rejects precision and overflow before save', (
    tester,
  ) async {
    final session = expenses.FakeExpenseSession()..categories = [];
    final state = expenses.stateWith(session);
    await tester.pumpWidget(screenHost(state, const ExpenseFormScreen()));
    await expenses.settle(tester, 8);
    for (final text in ['1.005', '10000000000.00', '1e2']) {
      await tester.enterText(find.byType(TextFormField).first, text);
      final form = tester.state<FormState>(find.byType(Form));
      expect(form.validate(), isFalse);
      await tester.pump();
      expect(find.text(MoneyInput.error), findsOneWidget);
    }
    expect(session.savedDrafts, isEmpty);
    await expenses.teardownState(tester, state);
  });
  testWidgets('income form rejects precision and overflow before save', (
    tester,
  ) async {
    final session = finance.FakeFinanceSession();
    final state = finance.stateWith(session);
    await tester.pumpWidget(screenHost(state, const IncomeFormScreen()));
    await finance.settle(tester, 8);
    for (final text in ['1.005', '10000000000.00', '1e2']) {
      await tester.enterText(find.byType(TextFormField).first, text);
      expect(tester.state<FormState>(find.byType(Form)).validate(), isFalse);
      await tester.pump();
      expect(find.text(MoneyInput.error), findsOneWidget);
    }
    expect(session.incomeDrafts, isEmpty);
    await finance.teardownState(tester, state);
  });
}
