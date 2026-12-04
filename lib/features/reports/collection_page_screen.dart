import 'package:flutter/material.dart';

import '../../core/models/isp_reports.dart';
import '../../core/services/app_state.dart';
import '../../core/widgets/async_panel.dart';
import '../../core/widgets/components.dart';
import '../../navigation/module_scaffold.dart';
import '../payments/isp_payment_detail_screen.dart';
import 'report_screens.dart';
import 'reports_home_screen.dart';

class CollectionPageScreen extends StatefulWidget {
  const CollectionPageScreen({super.key});
  @override
  State<CollectionPageScreen> createState() => _CollectionPageScreenState();
}

class _CollectionPageScreenState extends State<CollectionPageScreen> {
  final _search = TextEditingController();
  String _term = '';
  int _offset = 0;
  CollectionPageSort _sort = CollectionPageSort.createdAt;
  bool _ascending = false;
  IspReportRange? _range;
  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    if (!IspReportAccess.canOpen(state.userContext, IspReportKind.collection)) {
      return const ModuleScaffold(
        title: 'Payments',
        body: ServiceState(
          message: 'You do not have permission to view this report.',
        ),
      );
    }
    if (_range != state.reportRange) {
      _range = state.reportRange;
      _offset = 0;
    }
    final query = IspCollectionPageQuery(
      range: state.reportRange,
      search: _term,
      offset: _offset,
      sort: _sort,
      ascending: _ascending,
    );
    return ModuleScaffold(
      title: 'Payments',
      actions: [reportRefreshAction(context, state, IspReportKind.collection)],
      body: reportBody<IspCollectionPage>(
        context: context,
        state: state,
        kind: IspReportKind.collection,
        load: () => state.loadIspCollectionPage(query),
        prefix: (_) => Column(
          children: [
            const ReportRangeSelector(),
            TextField(
              controller: _search,
              decoration: InputDecoration(
                labelText: 'Search customer, reference or method',
                suffixIcon: IconButton(
                  tooltip: 'Search payments',
                  icon: const Icon(Icons.search),
                  onPressed: () => setState(() {
                    _term = _search.text;
                    _offset = 0;
                  }),
                ),
              ),
              onSubmitted: (value) => setState(() {
                _term = value;
                _offset = 0;
              }),
            ),
            Row(
              children: [
                Expanded(
                  child: DropdownButton<CollectionPageSort>(
                    value: _sort,
                    isExpanded: true,
                    items: const [
                      DropdownMenuItem(
                        value: CollectionPageSort.createdAt,
                        child: Text('Date'),
                      ),
                      DropdownMenuItem(
                        value: CollectionPageSort.amount,
                        child: Text('Amount'),
                      ),
                      DropdownMenuItem(
                        value: CollectionPageSort.customer,
                        child: Text('Customer'),
                      ),
                    ],
                    onChanged: (value) => setState(() {
                      _sort = value!;
                      _offset = 0;
                    }),
                  ),
                ),
                TextButton(
                  onPressed: () => setState(() {
                    _ascending = !_ascending;
                    _offset = 0;
                  }),
                  child: Text(_ascending ? 'Ascending' : 'Descending'),
                ),
              ],
            ),
          ],
        ),
        content: (page) => [
          Text(
            'Range collected: ${money(page.total)} • ${page.count} payments',
          ),
          Text('${page.rowsTotal} matching payments'),
          if (page.rows.isEmpty) const Text('No matching payments.'),
          for (final row in page.rows)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(row.customer ?? 'Payment'),
              subtitle: Text(
                '${row.method} • ${row.createdAt == null ? '' : dateLabel(row.createdAt!)}',
              ),
              trailing: Text(money(row.amount)),
              onTap: row.id.isEmpty
                  ? null
                  : () => openPage(
                      context,
                      IspPaymentDetailScreen(paymentId: row.id),
                    ),
            ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              TextButton(
                onPressed: _offset == 0
                    ? null
                    : () => setState(
                        () => _offset = (_offset - 50).clamp(0, _offset),
                      ),
                child: const Text('Previous'),
              ),
              Text('Page ${_offset ~/ 50 + 1}'),
              TextButton(
                onPressed: !page.hasMore
                    ? null
                    : () => setState(() => _offset += 50),
                child: const Text('Next'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
