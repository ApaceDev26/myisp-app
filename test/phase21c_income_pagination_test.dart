import 'dart:convert';
import 'dart:io';

import 'package:apace_isp/core/models/isp_finance.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'phase18_finance_contract_test.dart' show FinanceContractHarness;

// Models the PROPOSED SQL order only. No production/client sorting is added.
final fixture = [
  for (final id in ['003', '001', '004', '002'])
    {
      'id': id,
      'received_at': '2026-10-01T00:00:00Z',
      'created_at': '2026-10-01T00:00:00Z',
      'amount': 1,
      'description': 'Synthetic',
    },
];
List<Map<String, Object>> proposedOrder() => [...fixture]
  ..sort((a, b) {
    for (final key in ['received_at', 'created_at', 'id']) {
      final comparison = (b[key] as String).compareTo(a[key] as String);
      if (comparison != 0) return comparison;
    }
    return 0;
  });

class PagingHarness extends FinanceContractHarness {
  final queries = <Map<String, dynamic>>[];
  @override
  Future<http.Response> handle(http.Request request) async {
    if (request.url.path.endsWith('/tenant_income_list')) {
      final params = jsonDecode(request.body) as Map<String, dynamic>;
      queries.add(params);
      final offset = params['p_offset'] as int;
      final limit = params['p_limit'] as int;
      return http.Response(
        jsonEncode({
          'ok': true,
          'rows': proposedOrder().skip(offset).take(limit).toList(),
          'total': 4,
          'offset': offset,
          'limit': limit,
        }),
        200,
        headers: {'content-type': 'application/json'},
        request: request,
      );
    }
    return super.handle(request);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));
  test(
    'non-executed SQL proposal preserves function except both tie-breakers',
    () {
      final source = File(
        '../web/supabase/migrations/202610090002_tenant_finance.sql',
      ).readAsStringSync();
      final start = source.indexOf(
        'create function public.tenant_income_list(',
      );
      final original = source.substring(
        start,
        source.indexOf('end;\$\$;', start) + 7,
      );
      final expected = original
          .replaceFirst('create function', 'create or replace function')
          .replaceFirst(
            'x.received_at desc, x.created_at desc',
            'x.received_at desc, x.created_at desc, x.id desc',
          )
          .replaceFirst(
            'i.received_at desc, i.created_at desc',
            'i.received_at desc, i.created_at desc, i.id desc',
          );
      final proposal = File('docs/proposals/phase21c_income_order.sql')
          .readAsStringSync();
      expect(
        proposal
            .substring(proposal.indexOf('create or replace function'))
            .trim(),
        expected.trim(),
      );
    },
  );
  test('proposed unique tie-breaker yields disjoint fixed-snapshot pages', () {
    final ordered = proposedOrder();
    expect(ordered.map((r) => r['id']), ['004', '003', '002', '001']);
    final first = ordered.take(2).toList(),
        next = ordered.skip(2).take(2).toList();
    expect({
      ...first.map((r) => r['id']),
      ...next.map((r) => r['id']),
    }, hasLength(4));
    expect(proposedOrder().take(2).toList(), first);
  });
  test(
    'client preserves server order, filters and first-next-previous windows',
    () async {
      final h = PagingHarness()..role = 'isp_admin';
      addTearDown(h.client.dispose);
      await h.login();
      for (final offset in [0, 2, 0]) {
        final page = await h.api.loadIspIncomes(
          IspIncomeQuery(
            offset: offset,
            limit: 2,
            search: ' fee ',
            method: 'cash',
            accountId: 'account-a',
            categoryId: 'category-a',
          ),
        );
        expect(
          page.incomes.map((r) => r.id),
          offset == 0 ? ['004', '003'] : ['002', '001'],
        );
        expect(h.queries.last['p_search'], 'fee');
        expect(h.queries.last['p_account_id'], 'account-a');
        expect(h.queries.last['p_category_id'], 'category-a');
        expect(h.queries.last.containsKey('p_sort'), isFalse);
        expect(h.queries.last.containsKey('p_tenant_id'), isFalse);
      }
      expect(h.queries.map((q) => q['p_offset']), [0, 2, 0]);
      await h.api.loadIspIncomes(
        const IspIncomeQuery(search: 'changed', limit: 2),
      );
      expect(h.queries.last['p_offset'], 0);
      expect(h.queries.last['p_search'], 'changed');
    },
  );
}
