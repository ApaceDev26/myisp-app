import '../../core/models/money_input.dart';

import 'package:flutter/material.dart';

import '../../core/models/isp_finance.dart';
import '../../core/models/tenant.dart';
import '../../core/services/app_state.dart';
import '../../core/services/portal_service.dart';
import '../../core/widgets/async_panel.dart';
import '../../core/widgets/components.dart';
import '../../navigation/module_scaffold.dart';
import 'finance_theme.dart';

/// Finance accounts + the tenant approval-policy toggle.
///
/// READS are open to any bookkeeper (`finance_view_tenant` = owner/admin
/// OR expenses.view OR income.view); every WRITE (create/edit account,
/// approval policy) is owner/admin authority only —
/// `app_private.require_finance_admin()` — and this screen hides those
/// actions without [canManage] purely as UI convenience: the service
/// refuses the call before any RPC and PostgreSQL re-checks it anyway.
class FinanceAccountsScreen extends StatefulWidget {
  const FinanceAccountsScreen({super.key, required this.canManage});

  /// Owner/admin authority, decided by the workspace from the backend
  /// `tenant_finance_context`.
  final bool canManage;

  @override
  State<FinanceAccountsScreen> createState() => _FinanceAccountsScreenState();
}

class _FinanceAccountsScreenState extends State<FinanceAccountsScreen> {
  bool _started = false;
  int _revision = 0;
  List<IspFinanceAccount> _items = const [];
  bool _loaded = false;
  IspFinanceContext? _context;
  late Future<List<IspFinanceAccount>> _future;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final state = AppScope.of(context);
    if (!_started) {
      _started = true;
      _revision = state.financeRevision;
      _future = _track(state.loadIspFinanceAccounts(includeArchived: true));
      _loadContext(state);
    } else if (state.financeRevision != _revision) {
      _revision = state.financeRevision;
      _future = _track(
        state.loadIspFinanceAccounts(includeArchived: true, refresh: true),
      );
      _loadContext(state, refresh: true);
    }
  }

  Future<List<IspFinanceAccount>> _track(
    Future<List<IspFinanceAccount>> source,
  ) {
    final tracked = source.then((accounts) {
      if (!mounted) return accounts;
      setState(() {
        _items = accounts;
        _loaded = true;
      });
      return accounts;
    });
    tracked.ignore();
    return tracked;
  }

  Future<List<IspFinanceAccount>> _reload() {
    final state = AppScope.of(context);
    final next = _track(
      state.loadIspFinanceAccounts(includeArchived: true, refresh: true),
    );
    setState(() => _future = next);
    return next;
  }

  Future<void> _loadContext(AppState state, {bool refresh = false}) async {
    try {
      final context = await state.loadIspFinanceContext(refresh: refresh);
      if (!mounted) return;
      setState(() => _context = context);
    } catch (_) {
      // The approval toggle simply stays hidden until the context loads —
      // no fabricated setting state either way.
    }
  }

  String _errorMessage(Object error) => error is PortalFailure
      ? error.message
      : error is ServiceUnavailable
      ? 'Your ISP has not connected this service yet. Please try again later.'
      : 'Unable to load data. Please try again.';

  Future<void> _toggleApprovalRequired(bool value) async {
    if (!widget.canManage || _submittingSetting) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          value ? 'Require expense approval?' : 'Switch to direct posting?',
        ),
        content: Text(
          value
              ? 'New expenses will be recorded as PENDING and move no money '
                    'until an authorised approver accepts them.'
              : 'New expenses will post to their account immediately on '
                    'save (no approval step).',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(value ? 'Enable' : 'Switch'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _submittingSetting = true);
    final state = AppScope.of(context);
    AccountMutationResult result;
    try {
      result = await state.setExpenseApprovalRequired(required: value);
    } on ServiceUnavailable {
      result = const AccountMutationResult(
        state: AccountMutationState.backendError,
        message: 'Your ISP has not connected this service yet.',
      );
    } catch (_) {
      result = const AccountMutationResult(
        state: AccountMutationState.backendError,
        message: 'The setting could not be saved. Please try again.',
      );
    }
    if (!mounted) return;
    setState(() => _submittingSetting = false);
    if (result.isSuccess) {
      await _loadContext(state, refresh: true);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(result.message),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } else {
      _showFailure(result.message);
    }
  }

  bool _submittingSetting = false;

  void _showFailure(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
    );
  }

  Future<void> _openForm({IspFinanceAccount? account}) async {
    if (!widget.canManage) return;
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => FinanceAccountFormScreen(account: account),
      ),
    );
    if (saved == true && mounted) _reload();
  }

  @override
  Widget build(BuildContext context) {
    return ModuleScaffold(
      title: 'Finance accounts',
      actions: [
        IconButton(
          tooltip: 'Refresh',
          icon: const Icon(Icons.refresh, size: 22),
          onPressed: _reload,
        ),
        if (widget.canManage)
          IconButton(
            tooltip: 'Add account',
            icon: const Icon(Icons.add, size: 24),
            onPressed: () => _openForm(),
          ),
      ],
      body: RefreshIndicator(
        onRefresh: () async {
          try {
            await _reload();
          } catch (_) {
            // The FutureBuilder renders the retry state for the failure.
          }
        },
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.canManage && _context != null)
                _buildApprovalSetting(_context!),
              if (widget.canManage && _context != null)
                const SizedBox(height: 12),
              _buildAccounts(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildApprovalSetting(IspFinanceContext ctx) => Container(
    padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: FinanceColors.line),
    ),
    child: Material(
      // Transparent material IN the card so the switch's ink splash has
      // a surface (no "ink splashes may be invisible" debug error).
      color: Colors.transparent,
      child: SwitchListTile(
        value: ctx.approvalRequired,
        onChanged: _submittingSetting ? null : _toggleApprovalRequired,
        contentPadding: EdgeInsets.zero,
        title: const Text(
          'Require approval for expenses',
          style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          ctx.approvalRequired
              ? 'On — new expenses wait for an authorised decision before '
                    'money moves.'
              : 'Off — new expenses post to their account immediately.',
          style: const TextStyle(fontSize: 11.5, color: AppColors.muted),
        ),
      ),
    ),
  );

  Widget _buildAccounts() {
    return FutureBuilder<List<IspFinanceAccount>>(
      future: _future,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 18),
            child: LoadingCards(),
          );
        }
        if (snapshot.hasError && !_loaded) {
          return ServiceState(
            message: _errorMessage(snapshot.error!),
            onRetry: _reload,
          );
        }
        if (_items.isEmpty) {
          return ServiceState(
            message: widget.canManage
                ? 'No finance accounts yet. Add one — cash, bKash, Nagad, '
                      'Rocket, bank or card — to start booking money.'
                : 'No finance accounts yet. They appear here once your ISP '
                      'creates one.',
            onRetry: _reload,
            empty: true,
          );
        }
        final totalBalance = _items.fold<num>(
          0,
          (sum, account) => sum + (account.active ? account.balance : 0),
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              decoration: BoxDecoration(
                color: FinanceColors.soft,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: FinanceColors.line),
              ),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Total balance (active accounts)',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Text(
                    money(totalBalance),
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                      color: FinanceColors.deep,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            for (final account in _items) ...[
              _AccountTile(
                account: account,
                canManage: widget.canManage,
                onTap: widget.canManage
                    ? () => _openForm(account: account)
                    : null,
              ),
              const SizedBox(height: 8),
            ],
          ],
        );
      },
    );
  }
}

class _AccountTile extends StatelessWidget {
  const _AccountTile({
    required this.account,
    required this.canManage,
    this.onTap,
  });

  final IspFinanceAccount account;
  final bool canManage;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tile = Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: account.active ? FinanceColors.line : AppColors.muted,
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: FinanceColors.soft,
              borderRadius: BorderRadius.circular(9),
            ),
            child: Text(
              FinanceAccountKinds.iconOf(account.kind),
              style: const TextStyle(fontSize: 16),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        account.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    if (!account.active)
                      const StatusBadge('Archived', color: AppColors.muted),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  '${FinanceAccountKinds.labelOf(account.kind)} · '
                  '${account.entries} ledger entries · '
                  'overdraft ${money(account.overdraftLimit)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11, color: AppColors.muted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                money(account.balance),
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: FontWeight.w800,
                  color: account.balance < 0
                      ? AppColors.red
                      : FinanceColors.deep,
                ),
              ),
              if (canManage)
                const Text(
                  'Edit',
                  style: TextStyle(fontSize: 10.5, color: FinanceColors.deep),
                ),
            ],
          ),
        ],
      ),
    );
    if (onTap == null) return tile;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: tile,
    );
  }
}

/// Create/edit ONE finance account (owner/admin only; the service refuses
/// anyone else before any RPC).
class FinanceAccountFormScreen extends StatefulWidget {
  const FinanceAccountFormScreen({super.key, this.account});

  final IspFinanceAccount? account;

  @override
  State<FinanceAccountFormScreen> createState() =>
      _FinanceAccountFormScreenState();
}

class _FinanceAccountFormScreenState extends State<FinanceAccountFormScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _openingController = TextEditingController();
  final _overdraftController = TextEditingController();
  String _kind = 'cash';
  bool _active = true;
  bool _submitting = false;
  String? _error;
  AccountMutationResult? _result;

  bool get _isCreate => widget.account == null;

  @override
  void initState() {
    super.initState();
    final account = widget.account;
    if (account != null) {
      _nameController.text = account.name;
      _kind = FinanceAccountKinds.isKnown(account.kind) ? account.kind : 'cash';
      _overdraftController.text = account.overdraftLimit.toStringAsFixed(
        account.overdraftLimit % 1 == 0 ? 0 : 2,
      );
      _active = account.active;
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _openingController.dispose();
    _overdraftController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final form = _formKey.currentState;
    if (form != null && !form.validate()) return;
    final draft = FinanceAccountDraft(
      id: widget.account?.id,
      name: _nameController.text,
      kind: _kind,
      openingAmount: _isCreate
          ? (num.tryParse(_openingController.text.trim()) ?? 0)
          : 0,
      overdraftLimit: num.tryParse(_overdraftController.text.trim()) ?? 0,
      openingText: _openingController.text,
      overdraftText: _overdraftController.text,
      active: _active,
    ).sanitized();
    final validation = draft.validate();
    if (validation != null) {
      setState(() => _error = validation);
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    AccountMutationResult result;
    try {
      result = await AppScope.of(context).saveFinanceAccount(draft);
    } on ServiceUnavailable {
      result = const AccountMutationResult(
        state: AccountMutationState.backendError,
        message: 'Your ISP has not connected this service yet.',
      );
    } catch (_) {
      result = const AccountMutationResult(
        state: AccountMutationState.backendError,
        message: 'The change could not be saved. Please try again.',
      );
    }
    if (!mounted) return;
    setState(() {
      _submitting = false;
      _result = result;
    });
  }

  @override
  Widget build(BuildContext context) {
    final result = _result;
    if (result != null) {
      final success = result.isSuccess;
      return ModuleScaffold(
        title: _isCreate ? 'Add account' : 'Edit account',
        body: SingleChildScrollView(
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
                            success
                                ? (_isCreate
                                      ? 'Account added'
                                      : 'Account updated')
                                : 'Change not applied',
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
                      style: const TextStyle(
                        fontSize: 13,
                        color: AppColors.navy,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              if (!success)
                PrimaryButton(
                  'Try again',
                  onPressed: _submitting
                      ? null
                      : () {
                          setState(() => _result = null);
                          _submit();
                        },
                ),
              PrimaryButton(
                'Done',
                onPressed: () => Navigator.pop(context, success),
              ),
            ],
          ),
        ),
      );
    }
    return ModuleScaffold(
      title: _isCreate ? 'Add account' : 'Edit account',
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                controller: _nameController,
                enabled: !_submitting,
                maxLength: 80,
                decoration: const InputDecoration(
                  labelText: 'Account name',
                  helperText: 'Required — up to 80 characters.',
                  isDense: true,
                ),
                validator: (raw) {
                  final value = (raw ?? '').trim();
                  if (value.isEmpty || value.length > 80) {
                    return 'An account name is required (up to 80 characters).';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 6),
              DropdownButtonFormField<String>(
                initialValue: _kind,
                isDense: true,
                decoration: const InputDecoration(
                  labelText: 'Account type',
                  isDense: true,
                ),
                items: [
                  for (final kind in FinanceAccountKinds.all)
                    DropdownMenuItem<String>(
                      value: kind,
                      child: Text(FinanceAccountKinds.labelOf(kind)),
                    ),
                ],
                onChanged: _submitting
                    ? null
                    : (value) => setState(() => _kind = value ?? 'cash'),
              ),
              if (_isCreate) ...[
                const SizedBox(height: 12),
                TextFormField(
                  controller: _openingController,
                  enabled: !_submitting,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Opening balance',
                    prefixText: '৳ ',
                    helperText: 'Optional — posts once through the ledger.',
                    isDense: true,
                  ),
                  validator: (raw) {
                    final value = (raw ?? '').trim();
                    if (value.isEmpty) return null;
                    final parsed = MoneyInput.cents(value, signed: true);
                    if (parsed == null || parsed.abs() > MoneyInput.maxCents) {
                      return 'Enter a valid opening balance.';
                    }
                    return null;
                  },
                ),
              ],
              const SizedBox(height: 12),
              TextFormField(
                controller: _overdraftController,
                enabled: !_submitting,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Overdraft limit',
                  prefixText: '৳ ',
                  helperText:
                      '0 = the balance may never go negative. Default 0.',
                  isDense: true,
                ),
                validator: (raw) {
                  final value = (raw ?? '').trim();
                  if (value.isEmpty) return null;
                  final parsed = MoneyInput.cents(value);
                  if (parsed == null ||
                      parsed < 0 ||
                      parsed > MoneyInput.maxCents) {
                    return 'The overdraft limit must be zero or a positive amount.';
                  }
                  return null;
                },
              ),
              SwitchListTile(
                value: _active,
                onChanged: _submitting
                    ? null
                    : (value) => setState(() => _active = value),
                contentPadding: EdgeInsets.zero,
                title: const Text('Active', style: TextStyle(fontSize: 13.5)),
                subtitle: const Text(
                  'Archived accounts stay in history but are not offered '
                  'for new entries.',
                  style: TextStyle(fontSize: 11.5, color: AppColors.muted),
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.red.withValues(alpha: .08),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    _error!,
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: AppColors.red,
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 18),
              PrimaryButton(
                _submitting
                    ? 'Saving…'
                    : (_isCreate ? 'Add account' : 'Save changes'),
                onPressed: _submitting ? null : _submit,
              ),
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
      ),
    );
  }
}
