import '../../core/models/money_input.dart';

import 'package:flutter/material.dart';

import '../../core/models/isp_expenses.dart';
import '../../core/models/isp_finance.dart';
import '../../core/services/app_state.dart';
import '../../core/services/portal_service.dart';
import '../../core/widgets/components.dart';
import '../../navigation/module_scaffold.dart';

/// Create or edit ONE expense (and void it from here — the books never
/// hard-delete).
///
/// Every write goes through the atomic `tenant_expense_save` /
/// `tenant_expense_void` RPC, so there is no partial write to undo: the
/// form either lands completely or reports the typed refusal. Validation
/// runs here FIRST (the backend repeats it) and a voided row is frozen —
/// shown read-only, with no save path at all.
class ExpenseFormScreen extends StatefulWidget {
  const ExpenseFormScreen({super.key, this.expense});

  /// Null = create mode. An already-void expense opens read-only.
  final IspExpense? expense;

  @override
  State<ExpenseFormScreen> createState() => _ExpenseFormScreenState();
}

enum _Action { save, voidExpense }

class _ExpenseFormScreenState extends State<ExpenseFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _amountController = TextEditingController();
  final _descriptionController = TextEditingController();
  final _noteController = TextEditingController();
  String? _categoryId;
  String? _accountId;
  List<IspFinanceAccount> _accounts = const [];
  IspFinanceContext? _finance;
  bool _financeLoading = true;
  String? _financeError;
  bool _postedRefusal = false;
  String _method = 'cash';
  late DateTime _spentAt;
  List<IspExpenseCategory> _categories = const [];
  bool _contextRead = false;
  bool _submitting = false;
  String? _error;
  ExpenseMutationResult? _result;
  _Action _lastAction = _Action.save;

  bool get _isCreate => widget.expense == null;
  bool get _frozen =>
      (widget.expense?.isVoid ?? false) ||
      (widget.expense?.isPosted ?? false) ||
      _postedRefusal;
  bool get _canSave =>
      !_frozen &&
      !_financeLoading &&
      _finance != null &&
      !_finance!.readOnly &&
      (_isCreate
          ? ExpenseAccess.canCreate(AppScope.of(context).userContext)
          : ExpenseAccess.canEdit(AppScope.of(context).userContext));
  bool get _canVoid =>
      widget.expense != null &&
      !widget.expense!.isVoid &&
      !_financeLoading &&
      _finance != null &&
      !_finance!.readOnly &&
      ExpenseAccess.canEdit(AppScope.of(context).userContext);

  /// The picker entries, ALWAYS including the row's own category when the
  /// backend hasn't returned it (a slow or failed category load must never
  /// crash the dropdown — and must never silently drop the expense's
  /// link). The name comes from the expense row itself, never a guess.
  List<IspExpenseCategory> get _pickerCategories {
    final entries = List<IspExpenseCategory>.of(_categories);
    final id = _categoryId;
    if (id != null && !entries.any((category) => category.id == id)) {
      final fromRow = widget.expense?.category ?? '';
      entries.add(
        IspExpenseCategory(
          id: id,
          name: fromRow.isEmpty ? 'Current category' : fromRow,
        ),
      );
    }
    return entries;
  }

  @override
  void initState() {
    super.initState();
    final expense = widget.expense;
    if (expense != null) {
      _amountController.text = expense.amount.toStringAsFixed(
        expense.amount % 1 == 0 ? 0 : 2,
      );
      _descriptionController.text = expense.description;
      _noteController.text = expense.note ?? '';
      _categoryId = expense.categoryId;
      _accountId = expense.accountId;
      _method = IspExpenseMethods.isKnown(expense.method)
          ? expense.method
          : 'cash';
      _spentAt = expense.spentAt ?? DateTime.now();
    } else {
      _spentAt = DateTime.now();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_contextRead) return;
    _contextRead = true;
    _loadCategories(AppScope.of(context));
    _loadFinance(AppScope.of(context));
  }

  @override
  void dispose() {
    _amountController.dispose();
    _descriptionController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _loadCategories(AppState state) async {
    if (!ExpenseAccess.canView(state.userContext)) return;
    try {
      final categories = await state.loadIspExpenseCategories();
      if (!mounted) return;
      setState(() => _categories = categories);
    } catch (_) {
      // The picker stays empty rather than offering fabricated options;
      // an expense may always be saved uncategorised.
    }
  }

  Future<void> _loadFinance(AppState state) async {
    if (!FinanceAccess.canViewAccounts(state.userContext)) {
      setState(() {
        _financeLoading = false;
        _financeError = 'You do not have permission to view expense accounts.';
      });
      return;
    }
    setState(() {
      _financeLoading = true;
      _financeError = null;
    });
    try {
      final finance = await state.loadIspFinanceContext(refresh: true);
      final accounts = await state.loadIspFinanceAccounts(refresh: true);
      if (!mounted) return;
      setState(() {
        _finance = finance;
        _accounts = accounts.where((a) => a.active).toList();
        _financeLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _finance = null;
        _financeLoading = false;
        _financeError =
            'Expense accounts or approval policy could not be loaded.';
      });
    }
  }

  /// Wraps a mutation so an UNCONNECTED service (or an unexpected throw)
  /// lands as a typed result instead of an unhandled error — the form has
  /// exactly one result path.
  Future<ExpenseMutationResult> _guard(
    Future<ExpenseMutationResult> future,
  ) async {
    try {
      return await future;
    } on ServiceUnavailable {
      return const ExpenseMutationResult(
        state: ExpenseMutationState.backendError,
        message: 'Your ISP has not connected this service yet.',
      );
    } catch (_) {
      return const ExpenseMutationResult(
        state: ExpenseMutationState.backendError,
        message: 'The change could not be saved. Please try again.',
      );
    }
  }

  Future<void> _submit() async {
    if (_submitting || !_canSave) return;
    final form = _formKey.currentState;
    if (form != null && !form.validate()) return;
    final draft = ExpenseDraft(
      id: widget.expense?.id,
      categoryId: _categoryId,
      accountId: _accountId,
      amount: num.tryParse(_amountController.text.trim()) ?? 0,
      amountText: _amountController.text,
      method: _method,
      spentAt: _spentAt,
      description: _descriptionController.text,
      note: _noteController.text,
    ).sanitized();
    final validation = draft.validate();
    if (validation != null) {
      setState(() => _error = validation);
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
      _lastAction = _Action.save;
    });
    final state = AppScope.of(context);
    final result = await _guard(state.saveExpense(draft));
    if (!mounted) return;
    setState(() {
      _submitting = false;
      _result = result;
      if (result.state == ExpenseMutationState.alreadyPosted) {
        _postedRefusal = true;
      }
    });
  }

  Future<void> _void() async {
    final expense = widget.expense;
    if (_submitting || expense == null || !_canVoid) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Void this expense?'),
        content: const Text(
          'It leaves every total and report but stays in the list (and in '
          'the audit trail) as a void row. This cannot be undone here.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Void expense'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _submitting = true;
      _error = null;
      _lastAction = _Action.voidExpense;
    });
    final state = AppScope.of(context);
    final result = await _guard(state.voidExpense(expense.id));
    if (!mounted) return;
    setState(() {
      _submitting = false;
      _result = result;
    });
  }

  void _retry() {
    setState(() => _result = null);
    if (_lastAction == _Action.voidExpense) {
      _void();
    } else {
      _submit();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ModuleScaffold(
      title: _isCreate
          ? 'Add expense'
          : (_frozen ? 'Expense detail' : 'Edit expense'),
      body: _result != null
          ? _buildResult(context, _result!)
          : _buildForm(context),
    );
  }

  // ------------------------------------------------------------- result
  Widget _buildResult(BuildContext context, ExpenseMutationResult result) {
    final success = result.isSuccess;
    final title = !success
        ? 'Change not applied'
        : _lastAction == _Action.voidExpense
        ? 'Expense voided'
        : _isCreate
        ? 'Expense recorded'
        : 'Expense updated';
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.background,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      success
                          ? Icons.check_circle_outline
                          : Icons.error_outline,
                      color: success ? AppColors.green : AppColors.red,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        title,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  result.message,
                  style: const TextStyle(fontSize: 13, color: AppColors.navy),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          if (!success) ...[
            PrimaryButton('Try again', onPressed: _submitting ? null : _retry),
            const SizedBox(height: 10),
          ],
          PrimaryButton('Done', onPressed: () => Navigator.of(context).pop()),
        ],
      ),
    );
  }

  // --------------------------------------------------------------- form
  Widget _buildForm(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_frozen) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.red.withValues(alpha: .08),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  widget.expense?.isVoid == true
                      ? 'This expense is void, so it is read-only: voided rows stay in the books but can never be edited again.'
                      : 'This expense has already moved money and is read-only. To correct it, void it and record a new expense.',
                  style: const TextStyle(fontSize: 12.5, color: AppColors.red),
                ),
              ),
              const SizedBox(height: 12),
            ],
            TextFormField(
              controller: _amountController,
              enabled: !_submitting && !_frozen,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Amount',
                prefixText: '৳ ',
                isDense: true,
              ),
              validator: (raw) => MoneyInput.positiveError(raw ?? ''),
            ),
            const SizedBox(height: 12),
            if (_financeLoading) const LinearProgressIndicator(),
            if (_financeError != null) ...[
              Text(_financeError!),
              TextButton(
                onPressed: () => _loadFinance(AppScope.of(context)),
                child: const Text('Retry accounts'),
              ),
            ],
            if (_finance?.readOnly == true)
              const Text('Subscription restricted: expenses are read-only.'),
            DropdownButtonFormField<String>(
              key: ValueKey(('expenseAccount', _accountId, _accounts.length)),
              initialValue: _accountId,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: 'Payment account',
                helperText: _finance?.approvalRequired == true
                    ? 'Required for expense approval.'
                    : 'Optional for direct expenses.',
              ),
              items: [
                const DropdownMenuItem<String>(
                  value: null,
                  child: Text('No account'),
                ),
                for (final account in _accounts)
                  DropdownMenuItem(
                    value: account.id,
                    child: Text(account.name),
                  ),
                if (_accountId != null &&
                    !_accounts.any((a) => a.id == _accountId))
                  DropdownMenuItem(
                    value: _accountId,
                    enabled: false,
                    child: Text(
                      '${widget.expense?.account.isNotEmpty == true ? widget.expense!.account : 'Current account'} (unavailable)',
                    ),
                  ),
              ],
              onChanged: _submitting || !_canSave
                  ? null
                  : (value) => setState(() => _accountId = value),
              validator: (value) {
                if (_frozen) return null;
                if (_finance?.approvalRequired == true && value == null) {
                  return 'Select a payment account.';
                }
                if (value != null && !_accounts.any((a) => a.id == value)) {
                  return 'Select an active payment account.';
                }
                if (!_isCreate &&
                    widget.expense?.accountId != null &&
                    value == null) {
                  return 'Select an account; the current account cannot be removed.';
                }
                return null;
              },
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _categoryId,
              isDense: true,
              decoration: const InputDecoration(
                labelText: 'Category',
                helperText: 'Optional — uncategorised expenses still count.',
                isDense: true,
              ),
              items: [
                const DropdownMenuItem<String>(
                  value: null,
                  child: Text('Uncategorised'),
                ),
                for (final category in _pickerCategories)
                  DropdownMenuItem<String>(
                    value: category.id,
                    child: Text(category.name),
                  ),
              ],
              onChanged: (_submitting || _frozen)
                  ? null
                  : (value) => setState(() => _categoryId = value),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _method,
              isDense: true,
              decoration: const InputDecoration(
                labelText: 'Paid with',
                isDense: true,
              ),
              items: [
                for (final method in IspExpenseMethods.all)
                  DropdownMenuItem<String>(
                    value: method,
                    child: Text(IspExpenseMethods.labelOf(method)),
                  ),
              ],
              onChanged: (_submitting || _frozen)
                  ? null
                  : (value) => setState(() => _method = value ?? 'cash'),
            ),
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: (_submitting || _frozen)
                    ? null
                    : () async {
                        final now = DateTime.now();
                        final initial = _spentAt.isAfter(now)
                            ? DateTime(now.year, now.month, now.day)
                            : _spentAt;
                        final picked = await showDatePicker(
                          context: context,
                          initialDate: initial,
                          firstDate: DateTime(2000, 1, 1),
                          lastDate: DateTime(now.year, now.month, now.day),
                        );
                        if (picked != null && mounted) {
                          setState(() {
                            _spentAt = DateTime(
                              picked.year,
                              picked.month,
                              picked.day,
                              _spentAt.hour,
                              _spentAt.minute,
                            );
                          });
                        }
                      },
                icon: const Icon(Icons.calendar_today_outlined, size: 16),
                label: Text(
                  'Date: ${dateLabel(_spentAt)}',
                  style: const TextStyle(fontSize: 13),
                ),
              ),
            ),
            TextFormField(
              controller: _descriptionController,
              enabled: !_submitting && !_frozen,
              maxLength: 300,
              decoration: const InputDecoration(
                labelText: 'What was it for?',
                helperText: 'Required — up to 300 characters.',
                isDense: true,
              ),
              validator: (raw) {
                final value = (raw ?? '').trim();
                if (value.isEmpty || value.length > 300) {
                  return 'A description is required (up to 300 characters).';
                }
                return null;
              },
            ),
            const SizedBox(height: 6),
            TextFormField(
              controller: _noteController,
              enabled: !_submitting && !_frozen,
              maxLength: 500,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Note',
                helperText: 'Optional — up to 500 characters.',
                isDense: true,
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.red.withValues(alpha: .08),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  _error!,
                  style: const TextStyle(fontSize: 12.5, color: AppColors.red),
                ),
              ),
            ],
            const SizedBox(height: 18),
            if (!_frozen) ...[
              PrimaryButton(
                _submitting
                    ? (_isCreate ? 'Saving…' : 'Saving…')
                    : (_isCreate ? 'Record expense' : 'Save changes'),
                onPressed: _submitting || !_canSave ? null : _submit,
              ),
            ],
            if (_canVoid) ...[
              const SizedBox(height: 10),
              TextButton.icon(
                onPressed: _submitting ? null : _void,
                icon: const Icon(Icons.block_outlined, size: 18),
                label: const Text('Void expense'),
                style: TextButton.styleFrom(foregroundColor: AppColors.red),
              ),
            ],
            if (_submitting) ...[
              const SizedBox(height: 12),
              const Center(
                child: SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2.5),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
