import 'package:flutter/material.dart';

import '../../core/models/isp_expenses.dart';
import '../../core/models/isp_finance.dart';
import '../../core/services/app_state.dart';
import '../../core/services/portal_service.dart';
import '../../core/widgets/components.dart';
import '../../navigation/module_scaffold.dart';

/// Create or edit ONE income entry (and void it from here — the books
/// never hard-delete).
///
/// Every write goes through the atomic `tenant_income_save` /
/// `tenant_income_void` RPC, so there is no partial write to undo: a
/// create posts to the chosen account exactly once, an edit posts signed
/// adjustments (history is never rewritten), and a void posts one
/// compensating entry. Validation runs here FIRST (the backend repeats
/// it) and a voided row is frozen — shown read-only, with no save path.
/// The account is REQUIRED (money must land somewhere) and only accounts
/// the backend returned are ever offered.
class IncomeFormScreen extends StatefulWidget {
  const IncomeFormScreen({super.key, this.income});

  /// Null = create mode. Already-void income opens read-only.
  final IspIncome? income;

  @override
  State<IncomeFormScreen> createState() => _IncomeFormScreenState();
}

enum _Action { save, voidIncome }

class _IncomeFormScreenState extends State<IncomeFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _amountController = TextEditingController();
  final _descriptionController = TextEditingController();
  final _referenceController = TextEditingController();
  final _noteController = TextEditingController();
  String? _categoryId;
  String? _accountId;
  String _method = 'cash';
  late DateTime _receivedAt;
  List<IspIncomeCategory> _categories = const [];
  List<IspFinanceAccount> _accounts = const [];
  bool _contextRead = false;
  bool _submitting = false;
  String? _error;
  IncomeMutationResult? _result;
  _Action _lastAction = _Action.save;

  bool get _isCreate => widget.income == null;
  bool get _frozen => widget.income?.isVoid ?? false;

  /// The category picker entries, ALWAYS including the row's own category
  /// when the backend hasn't returned it (a slow or failed load must
  /// never crash the dropdown or silently drop the link).
  List<IspIncomeCategory> get _pickerCategories {
    final entries = List<IspIncomeCategory>.of(_categories);
    final id = _categoryId;
    if (id != null && !entries.any((category) => category.id == id)) {
      final fromRow = widget.income?.category ?? '';
      entries.add(
        IspIncomeCategory(
          id: id,
          name: fromRow.isEmpty ? 'Current category' : fromRow,
        ),
      );
    }
    return entries;
  }

  /// Same rule for accounts: the row's own account is always pickable.
  List<IspFinanceAccount> get _pickerAccounts {
    final entries = List<IspFinanceAccount>.of(_accounts);
    final id = _accountId;
    if (id != null && !entries.any((account) => account.id == id)) {
      final fromRow = widget.income?.account ?? '';
      entries.add(
        IspFinanceAccount(
          id: id,
          kind: 'bank',
          name: fromRow.isEmpty ? 'Current account' : fromRow,
          balance: 0,
        ),
      );
    }
    return entries;
  }

  @override
  void initState() {
    super.initState();
    final income = widget.income;
    if (income != null) {
      _amountController.text = income.amount.toStringAsFixed(
        income.amount % 1 == 0 ? 0 : 2,
      );
      _descriptionController.text = income.description;
      _referenceController.text = income.reference ?? '';
      _noteController.text = income.note ?? '';
      _categoryId = income.categoryId;
      _accountId = income.accountId;
      _method = IspExpenseMethods.isKnown(income.method)
          ? income.method
          : 'cash';
      _receivedAt = income.receivedAt ?? DateTime.now();
    } else {
      _receivedAt = DateTime.now();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_contextRead) return;
    _contextRead = true;
    _loadPickers(AppScope.of(context));
  }

  @override
  void dispose() {
    _amountController.dispose();
    _descriptionController.dispose();
    _referenceController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _loadPickers(AppState state) async {
    try {
      final categories = await state.loadIspIncomeCategories();
      if (!mounted) return;
      setState(() => _categories = categories);
    } catch (_) {
      // The picker stays empty rather than offering fabricated options;
      // a category is optional server-side.
    }
    try {
      final accounts = await state.loadIspFinanceAccounts();
      if (!mounted) return;
      setState(() => _accounts = accounts);
    } catch (_) {
      // Without real accounts the form fails validation honestly — it
      // never invents a destination for money.
    }
  }

  /// Wraps a mutation so an UNCONNECTED service (or an unexpected throw)
  /// lands as a typed result instead of an unhandled error — the form has
  /// exactly one result path.
  Future<IncomeMutationResult> _guard(
    Future<IncomeMutationResult> future,
  ) async {
    try {
      return await future;
    } on ServiceUnavailable {
      return const IncomeMutationResult(
        state: IncomeMutationState.backendError,
        message: 'Your ISP has not connected this service yet.',
      );
    } catch (_) {
      return const IncomeMutationResult(
        state: IncomeMutationState.backendError,
        message: 'The change could not be saved. Please try again.',
      );
    }
  }

  Future<void> _submit() async {
    if (_submitting || _frozen) return;
    final form = _formKey.currentState;
    if (form != null && !form.validate()) return;
    final draft = IncomeDraft(
      id: widget.income?.id,
      categoryId: _categoryId,
      amount: num.tryParse(_amountController.text.trim()) ?? 0,
      method: _method,
      accountId: _accountId,
      receivedAt: _receivedAt,
      description: _descriptionController.text,
      reference: _referenceController.text,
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
    final result = await _guard(state.saveIncome(draft));
    if (!mounted) return;
    setState(() {
      _submitting = false;
      _result = result;
    });
  }

  Future<void> _void() async {
    final income = widget.income;
    if (_submitting || income == null || _frozen) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Void this income?'),
        content: const Text(
          'One compensating entry credits the account back, and the row '
          'stays in the books (and in the audit trail) as void. This '
          'cannot be undone here.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Void income'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _submitting = true;
      _error = null;
      _lastAction = _Action.voidIncome;
    });
    final state = AppScope.of(context);
    final result = await _guard(state.voidIncome(income.id));
    if (!mounted) return;
    setState(() {
      _submitting = false;
      _result = result;
    });
  }

  void _retry() {
    setState(() => _result = null);
    if (_lastAction == _Action.voidIncome) {
      _void();
    } else {
      _submit();
    }
  }

  @override
  Widget build(BuildContext context) {
    return ModuleScaffold(
      title: _isCreate ? 'Record income' : 'Edit income',
      body: _result != null
          ? _buildResult(context, _result!)
          : _buildForm(context),
    );
  }

  // ------------------------------------------------------------- result
  Widget _buildResult(BuildContext context, IncomeMutationResult result) {
    final success = result.isSuccess;
    final title = !success
        ? 'Change not applied'
        : _lastAction == _Action.voidIncome
        ? 'Income voided'
        : _isCreate
        ? 'Income recorded'
        : 'Income updated';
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
                child: const Text(
                  'This income is void, so it is read-only: voided rows '
                  'stay in the books but can never be edited again.',
                  style: TextStyle(fontSize: 12.5, color: AppColors.red),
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
              validator: (raw) {
                final value = num.tryParse((raw ?? '').trim());
                if (value == null || value <= 0) {
                  return 'Enter a valid amount.';
                }
                if (value > 999999999999.99) {
                  return 'Amount is too large.';
                }
                return null;
              },
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _accountId,
              isDense: true,
              decoration: const InputDecoration(
                labelText: 'Received into account',
                hintText: 'Select an account',
                helperText: 'Required — money must land in a real account.',
                isDense: true,
              ),
              items: [
                const DropdownMenuItem<String>(
                  value: null,
                  child: Text('Select an account'),
                ),
                for (final account in _pickerAccounts)
                  DropdownMenuItem<String>(
                    value: account.id,
                    child: Text(
                      '${account.name} · ${money(account.balance)}',
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
              ],
              onChanged: (_submitting || _frozen)
                  ? null
                  : (value) => setState(() => _accountId = value),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _categoryId,
              isDense: true,
              decoration: const InputDecoration(
                labelText: 'Category',
                helperText: 'Optional — uncategorised income still counts.',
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
                labelText: 'Received with',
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
                        final initial = _receivedAt.isAfter(now)
                            ? DateTime(now.year, now.month, now.day)
                            : _receivedAt;
                        final picked = await showDatePicker(
                          context: context,
                          initialDate: initial,
                          firstDate: DateTime(2000, 1, 1),
                          lastDate: DateTime(now.year, now.month, now.day),
                        );
                        if (picked != null && mounted) {
                          setState(() {
                            _receivedAt = DateTime(
                              picked.year,
                              picked.month,
                              picked.day,
                              _receivedAt.hour,
                              _receivedAt.minute,
                            );
                          });
                        }
                      },
                icon: const Icon(Icons.calendar_today_outlined, size: 16),
                label: Text(
                  'Date: ${dateLabel(_receivedAt)}',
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
              controller: _referenceController,
              enabled: !_submitting && !_frozen,
              maxLength: 100,
              decoration: const InputDecoration(
                labelText: 'Reference',
                helperText: 'Optional — transaction ID, receipt no., etc.',
                isDense: true,
              ),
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
                    ? 'Saving…'
                    : (_isCreate ? 'Record income' : 'Save changes'),
                onPressed: _submitting ? null : _submit,
              ),
              if (widget.income != null) ...[
                const SizedBox(height: 10),
                TextButton.icon(
                  onPressed: _submitting ? null : _void,
                  icon: const Icon(Icons.block_outlined, size: 18),
                  label: const Text('Void income'),
                  style: TextButton.styleFrom(foregroundColor: AppColors.red),
                ),
              ],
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
