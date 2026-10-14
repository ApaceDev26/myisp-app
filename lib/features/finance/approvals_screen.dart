import 'package:flutter/material.dart';

import '../../core/models/isp_expenses.dart';
import '../../core/models/isp_finance.dart';
import '../../core/models/tenant.dart';
import '../../core/services/app_state.dart';
import '../../core/services/portal_service.dart';
import '../../core/widgets/async_panel.dart';
import '../../core/widgets/components.dart';
import '../../navigation/module_scaffold.dart';
import 'finance_theme.dart';

/// The expense approval queue — pending expenses from
/// `tenant_expense_list(p_approval='pending')` with the ONE decision RPC
/// `tenant_expense_approve` per row.
///
/// Authorization: viewing needs `expenses.view`; deciding needs
/// `expenses.approve` (or owner/admin authority) — mirrored here purely
/// as affordances, with PostgreSQL re-checking both gates on every call.
/// Backend facts that stay backend facts:
///   * approval posts the deduction EXACTLY once (row lock + unique
///     ledger key server-side), rejection never posts;
///   * a repeat decision returns `already_decided` without moving money;
///   * self-approval policy is the backend's (the approve grant IS the
///     explicit authorisation) — nothing is decided client-side;
///   * a subscription-restricted tenant answers `restricted`.
/// The client only adds double-submit protection (one in-flight decision
/// per row) and typed result copy.
class ApprovalsScreen extends StatefulWidget {
  const ApprovalsScreen({super.key});

  @override
  State<ApprovalsScreen> createState() => _ApprovalsScreenState();
}

class _ApprovalsScreenState extends State<ApprovalsScreen> {
  bool _started = false;
  int _revision = 0;
  List<IspExpense> _items = const [];
  int _total = -1;
  bool _loaded = false;
  IspFinanceContext? _financeContext;

  /// One in-flight decision per row — the double-submit guard.
  String? _submittingId;
  late Future<IspExpensePage> _future;

  /// The queue query: active rows waiting for a decision, newest first.
  IspExpenseQuery get _query => const IspExpenseQuery(
    status: IspExpenseFilter.active,
    approval: 'pending',
    limit: 100,
  );

  bool get _canDecide {
    final userContext = AppScope.of(context).userContext;
    return FinanceAccess.canApprove(userContext);
  }

  bool get _readOnly => _financeContext?.readOnly ?? false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final state = AppScope.of(context);
    if (!_started) {
      _started = true;
      _revision = state.financeRevision;
      _future = _track(state.loadIspExpenses(_query));
      _loadContext(state);
    } else if (state.financeRevision != _revision) {
      // A decision landed (or another finance/expense write): reload the
      // queue — the decided row leaves it server-side.
      _revision = state.financeRevision;
      _future = _track(state.loadIspExpenses(_query, refresh: true));
      _loadContext(state, refresh: true);
    }
  }

  Future<IspExpensePage> _track(Future<IspExpensePage> source) {
    final tracked = source.then((page) {
      if (!mounted) return page;
      setState(() {
        _items = page.expenses;
        if (page.total >= 0) _total = page.total;
        _loaded = true;
      });
      return page;
    });
    tracked.ignore();
    return tracked;
  }

  Future<IspExpensePage> _reload() {
    final state = AppScope.of(context);
    final next = _track(state.loadIspExpenses(_query, refresh: true));
    setState(() => _future = next);
    return next;
  }

  Future<void> _loadContext(AppState state, {bool refresh = false}) async {
    try {
      final context = await state.loadIspFinanceContext(refresh: refresh);
      if (!mounted) return;
      setState(() => _financeContext = context);
    } catch (_) {
      // Decisions still work from the local permission mirror; the
      // read-only flag simply stays false until the context arrives.
    }
  }

  String _errorMessage(Object error) => error is PortalFailure
      ? error.message
      : error is ServiceUnavailable
      ? 'Your ISP has not connected this service yet. Please try again later.'
      : 'Unable to load data. Please try again.';

  Future<void> _decide(IspExpense expense, ExpenseDecision decision) async {
    // Local guard BEFORE the dialog: no affordance without the grant, and
    // no backend call ever starts from a disabled control.
    if (!_canDecide || _readOnly || _submittingId != null) return;
    final noteController = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          decision == ExpenseDecision.approve
              ? 'Approve this expense?'
              : 'Reject this expense?',
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              decision == ExpenseDecision.approve
                  ? 'The amount is deducted from the chosen account '
                        'EXACTLY ONCE from this moment.'
                  : 'No money is deducted. The expense stays rejected in '
                        'the books.',
              style: const TextStyle(fontSize: 13),
            ),
            const SizedBox(height: 8),
            Text(
              '${expense.description} · ${money(expense.amount)}',
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: noteController,
              maxLength: 300,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Decision note',
                helperText: 'Optional — up to 300 characters.',
                isDense: true,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(
              decision == ExpenseDecision.approve ? 'Approve' : 'Reject',
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final note = noteController.text.trim();
    setState(() => _submittingId = expense.id);
    final state = AppScope.of(context);
    ApprovalMutationResult result;
    try {
      result = await state.decideExpense(
        expense.id,
        decision: decision,
        note: note.isEmpty ? null : note,
      );
    } on ServiceUnavailable {
      result = const ApprovalMutationResult(
        state: ApprovalMutationState.backendError,
        message: 'Your ISP has not connected this service yet.',
      );
    } catch (_) {
      result = const ApprovalMutationResult(
        state: ApprovalMutationState.backendError,
        message: 'The decision could not be saved. Please try again.',
      );
    }
    if (!mounted) return;
    setState(() => _submittingId = null);
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(
      SnackBar(
        content: Text(result.message),
        behavior: SnackBarBehavior.floating,
        backgroundColor: result.isSuccess ? null : AppColors.red,
      ),
    );
    // Success already bumped financeRevision (queue reloads above);
    // failures keep the row so the same decision can be retried.
    if (!result.isSuccess) {
      try {
        await _reload();
      } catch (_) {
        // The FutureBuilder renders the retry state for the failure.
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final canDecide = _canDecide;
    return ModuleScaffold(
      title: 'Approvals',
      actions: [
        IconButton(
          tooltip: 'Refresh',
          icon: const Icon(Icons.refresh, size: 22),
          onPressed: _reload,
        ),
      ],
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 4),
            child: Container(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              decoration: BoxDecoration(
                color: FinanceColors.soft,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: FinanceColors.line),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.how_to_vote_outlined,
                    size: 18,
                    color: FinanceColors.deep,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      canDecide
                          ? 'Pending expenses. Approving deducts the amount '
                                'from its account exactly once.'
                          : 'Pending expenses — you can view this queue but '
                                'need the approve permission to decide.',
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AppColors.navy,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          _buildCountLine(),
          Expanded(child: _buildResults(context)),
        ],
      ),
    );
  }

  Widget _buildCountLine() {
    final count = _total >= 0 ? _total : _items.length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 6, 20, 2),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Text(
          count == 1 ? '1 pending expense' : '$count pending expenses',
          style: const TextStyle(fontSize: 12, color: AppColors.muted),
        ),
      ),
    );
  }

  Widget _buildResults(BuildContext context) => RefreshIndicator(
    onRefresh: () async {
      try {
        await _reload();
      } catch (_) {
        // The FutureBuilder renders the retry state for the failure.
      }
    },
    child: FutureBuilder<IspExpensePage>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Padding(
            padding: EdgeInsets.all(18),
            child: LoadingCards(),
          );
        }
        if (snapshot.hasError && !_loaded) {
          return SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(18),
            child: ServiceState(
              message: _errorMessage(snapshot.error!),
              onRetry: _reload,
            ),
          );
        }
        if (_items.isEmpty) {
          return SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(18),
            child: ServiceState(
              message:
                  'Nothing is waiting for approval. Pending expenses '
                  'appear here when approval is required.',
              onRetry: _reload,
              empty: true,
            ),
          );
        }
        return ListView.separated(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(18, 4, 18, 18),
          itemCount: _items.length,
          separatorBuilder: (_, _) => const SizedBox(height: 8),
          itemBuilder: (context, index) => _buildCard(context, _items[index]),
        );
      },
    ),
  );

  Widget _buildCard(BuildContext context, IspExpense expense) {
    final canAct = _canDecide && !_readOnly && _submittingId == null;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: FinanceColors.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const IconBubble(
                Icons.pending_actions_outlined,
                color: FinanceColors.orange,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      expense.description.isEmpty
                          ? 'Expense pending decision'
                          : expense.description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      [
                        if (expense.spentAt != null)
                          dateLabel(expense.spentAt!),
                        if (expense.category.isNotEmpty) expense.category,
                        if (expense.method.isNotEmpty)
                          IspExpenseMethods.labelOf(expense.method),
                        if (expense.createdByName.isNotEmpty)
                          'by ${expense.createdByName}',
                      ].join(' • '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                money(expense.amount),
                style: const TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w800,
                  color: FinanceColors.deep,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: canAct
                      ? () => _decide(expense, ExpenseDecision.reject)
                      : null,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.red,
                    visualDensity: VisualDensity.compact,
                  ),
                  child: const Text('Reject'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton(
                  onPressed: canAct
                      ? () => _decide(expense, ExpenseDecision.approve)
                      : null,
                  style: FilledButton.styleFrom(
                    backgroundColor: FinanceColors.orange,
                    foregroundColor: Colors.white,
                    visualDensity: VisualDensity.compact,
                  ),
                  child: Text(
                    _submittingId == expense.id ? 'Working…' : 'Approve',
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
