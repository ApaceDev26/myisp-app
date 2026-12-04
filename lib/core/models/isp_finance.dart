import 'money_input.dart';

import 'package:flutter/foundation.dart';

import 'isp_expenses.dart';
import 'isp_reports.dart';
import 'isp_staff.dart';
import 'user_context.dart';

// ---------------------------------------------------------------------------
// Phase 17 — tenant Finance workspace: accounts, income books, the expense
// approval decision, the true tenant P&L and the read-only transaction
// journal (ledger).
//
// Every model here is parsed from a backend envelope produced by the
// SECURITY DEFINER RPCs of migration `202610090002_tenant_finance.sql`
// (+ `202610090003` for the reports roll-up). Nothing is invented locally:
// a malformed payload may only produce zeros, empty lists or a fail-closed
// access result — never a fabricated balance or permission.
//
// Mirrors — never replaces — the backend gates:
//   * `app_private.finance_view_tenant()`  → expenses.view OR income.view
//   * `app_private.require_expenses(p)`    → owner/admin authority OR the
//                                            exact grant
//   * `app_private.require_finance_admin()`→ owner/admin authority ONLY
//   * `tenant_pnl_report`                  → reports.view AND expenses.view
//                                            AND income.view
// Hiding a tab is UI convenience; the service's guards and the PostgreSQL
// gates stay the real boundary.
// ---------------------------------------------------------------------------

/// Tolerant parsing primitives (private twins of the expense/report ones —
/// each model file owns its own so a shape change never silently re-typings
/// another module's rows).
num _numOf(Map<dynamic, dynamic> row, String key) {
  final value = row[key];
  if (value is num) return value;
  return num.tryParse(value?.toString() ?? '') ?? 0;
}

int _intOf(Map<dynamic, dynamic> row, String key) => _numOf(row, key).toInt();

String _textOf(Map<dynamic, dynamic> row, String key) =>
    row[key]?.toString() ?? '';

DateTime? _dateOf(Map<dynamic, dynamic> row, String key) =>
    DateTime.tryParse(row[key]?.toString() ?? '');

List<Map<String, dynamic>> _mapsOf(Object? value) => [
  if (value is List)
    for (final item in value)
      if (item is Map) Map<String, dynamic>.from(item),
];

// ---------------------------------------------------------------------------
// Permission keys — the FOUR finance keys the 00090002 catalog adds on top
// of the expenses trio. Same source of truth as the staff editor catalog.
// ---------------------------------------------------------------------------

abstract final class FinancePermissions {
  static const String expensesView = IspStaffPermissions.expensesView;
  static const String expensesApprove = IspStaffPermissions.expensesApprove;
  static const String incomeView = IspStaffPermissions.incomeView;
  static const String incomeCreate = IspStaffPermissions.incomeCreate;
  static const String incomeEdit = IspStaffPermissions.incomeEdit;
}

/// The ONE place that decides whether a finance surface may be SHOWN.
///
/// Presentation only — every method mirrors a PostgreSQL gate and can only
/// ever produce FEWER affordances than the backend would allow. Admins are
/// admitted by role (the backend's owner/admin authority), employees only
/// by the exact grant, customers and platform roles are always out.
abstract final class FinanceAccess {
  /// `finance_view_tenant()`: owner/admin OR `expenses.view` OR
  /// `income.view`. Powers the workspace entry and the accounts list.
  static bool canViewWorkspace(UserContext? context) =>
      _staff(context) &&
      (_isAdmin(context) ||
          _anyGrant(context, const {
            FinancePermissions.expensesView,
            FinancePermissions.incomeView,
          }));

  /// Income book read: `require_expenses('income.view')`.
  static bool canViewIncome(UserContext? context) =>
      _staff(context) &&
      (_isAdmin(context) || _grant(context, FinancePermissions.incomeView));

  /// Income create: `require_expenses('income.create')`.
  static bool canCreateIncome(UserContext? context) =>
      _staff(context) &&
      (_isAdmin(context) || _grant(context, FinancePermissions.incomeCreate));

  /// Income edit/void: `require_expenses('income.edit')`.
  static bool canEditIncome(UserContext? context) =>
      _staff(context) &&
      (_isAdmin(context) || _grant(context, FinancePermissions.incomeEdit));

  /// Expense decision: `require_expenses('expenses.approve')` — the grant
  /// IS the explicit authorisation; owners/admins pass by authority.
  static bool canApprove(UserContext? context) =>
      _staff(context) &&
      (_isAdmin(context) ||
          _grant(context, FinancePermissions.expensesApprove));

  /// The pending-expense queue VIEW: `require_expenses('expenses.view')`.
  /// Deciding additionally needs [canApprove] — a viewer without the
  /// approve grant sees the queue read-only, exactly like the web app.
  static bool canViewApprovalQueue(UserContext? context) =>
      _staff(context) &&
      (_isAdmin(context) || _grant(context, FinancePermissions.expensesView));

  /// Financial infrastructure (accounts, approval policy):
  /// `require_finance_admin()` — owner/admin authority ONLY, grants never
  /// widen it, so this one never consults the permission set.
  static bool canManageAccounts(UserContext? context) =>
      _staff(context) && _isAdmin(context);

  /// Accounts + workspace context read: `finance_view_tenant()`.
  static bool canViewAccounts(UserContext? context) =>
      canViewWorkspace(context);

  /// Ledger over BOTH books: the merge needs `income.view` AND
  /// `expenses.view` (an employee missing either would get a partial —
  /// and therefore dishonest — journal, so the tab stays closed).
  static bool canViewLedger(UserContext? context) =>
      _staff(context) &&
      (_isAdmin(context) ||
          (_grant(context, FinancePermissions.incomeView) &&
              _grant(context, FinancePermissions.expensesView)));

  /// True P&L: `tenant_pnl_report` runs require_reports() AND
  /// expenses.view AND income.view — owner/admin pass all by authority.
  static bool canViewPnl(UserContext? context) =>
      _staff(context) &&
      (_isAdmin(context) ||
          (_grant(context, IspStaffPermissions.reportsView) &&
              _grant(context, FinancePermissions.expensesView) &&
              _grant(context, FinancePermissions.incomeView)));

  static bool _staff(UserContext? context) =>
      context != null &&
      context.isResolved &&
      (context.role == AppRole.ispAdmin ||
          context.role == AppRole.ispEmployee) &&
      context.hasTenant;

  static bool _isAdmin(UserContext? context) =>
      context != null && context.role == AppRole.ispAdmin;

  static bool _grant(UserContext? context, String key) =>
      context != null && context.can(key);

  static bool _anyGrant(UserContext? context, Set<String> keys) =>
      context != null && keys.any(context.can);
}

// ---------------------------------------------------------------------------
// Finance workspace context — `tenant_finance_context()`.
// ---------------------------------------------------------------------------

/// What this staff member may see and DO in the finance workspace, exactly
/// as the backend reports it. Fail-closed: every capability defaults to
/// false and an `ok != true` envelope never produces a usable context (the
/// service throws instead of showing an empowered shell over denied data).
@immutable
class IspFinanceContext {
  const IspFinanceContext({
    this.role = '',
    this.authority = '',
    this.permissions = const {},
    this.ownerOrAdmin = false,
    this.canApprove = false,
    this.canCreateIncome = false,
    this.canEditIncome = false,
    this.canCreateExpense = false,
    this.canEditExpense = false,
    this.approvalRequired = false,
    this.readOnly = false,
  });

  /// Not-yet-resolved sentinel: `ok` never parsed true.
  static const IspFinanceContext empty = IspFinanceContext();

  final String role;
  final String authority;
  final Set<String> permissions;
  final bool ownerOrAdmin;
  final bool canApprove;
  final bool canCreateIncome;
  final bool canEditIncome;
  final bool canCreateExpense;
  final bool canEditExpense;

  /// Tenant-local approval policy (`expense_approval = required`).
  final bool approvalRequired;

  /// Subscription-restricted mode: every write answers `restricted`
  /// server-side; the UI disables forms instead of failing after submit.
  final bool readOnly;

  bool get isUsable => ownerOrAdmin || permissions.isNotEmpty;

  static IspFinanceContext fromEnvelope(Map<String, dynamic> envelope) {
    if (envelope['ok'] != true) return IspFinanceContext.empty;
    final rawPermissions = envelope['permissions'];
    final permissions = <String>{
      if (rawPermissions is Iterable)
        for (final value in rawPermissions)
          if (value is String && value.trim().isNotEmpty)
            value.trim().toLowerCase(),
    };
    return IspFinanceContext(
      role: _textOf(envelope, 'role'),
      authority: _textOf(envelope, 'authority'),
      permissions: Set<String>.unmodifiable(permissions),
      ownerOrAdmin: envelope['owner_or_admin'] == true,
      canApprove: envelope['can_approve'] == true,
      canCreateIncome: envelope['can_create_income'] == true,
      canEditIncome: envelope['can_edit_income'] == true,
      canCreateExpense: envelope['can_create_expense'] == true,
      canEditExpense: envelope['can_edit_expense'] == true,
      approvalRequired: envelope['approval_required'] == true,
      readOnly: envelope['read_only'] == true,
    );
  }
}

// ---------------------------------------------------------------------------
// Finance accounts — `tenant_finance_accounts` / `_account_save`.
// ---------------------------------------------------------------------------

/// The account kinds the backend CHECK pins on `finance_accounts.kind`.
abstract final class FinanceAccountKinds {
  static const List<String> all = [
    'cash',
    'bkash',
    'nagad',
    'rocket',
    'bank',
    'card',
  ];

  static bool isKnown(String kind) => all.contains(kind.trim());

  static String labelOf(String kind) => switch (kind.trim()) {
    'cash' => 'Cash',
    'bkash' => 'bKash',
    'nagad' => 'Nagad',
    'rocket' => 'Rocket',
    'bank' => 'Bank',
    'card' => 'Card',
    _ => 'Other',
  };

  static String iconOf(String kind) => switch (kind.trim()) {
    'cash' => '💵',
    'bkash' => '📱',
    'nagad' => '📱',
    'rocket' => '📱',
    'bank' => '🏦',
    'card' => '💳',
    _ => '💰',
  };
}

/// One finance account row. [balance] is derived state maintained ONLY by
/// the backend's posting path — the client never computes it.
@immutable
class IspFinanceAccount {
  const IspFinanceAccount({
    required this.id,
    required this.kind,
    required this.name,
    required this.balance,
    this.overdraftLimit = 0,
    this.active = true,
    this.entries = 0,
    this.createdAt,
  });

  final String id;
  final String kind;
  final String name;
  final num balance;
  final num overdraftLimit;
  final bool active;
  final int entries;
  final DateTime? createdAt;

  static IspFinanceAccount fromRow(Map<String, dynamic> row) =>
      IspFinanceAccount(
        id: _textOf(row, 'id'),
        kind: _textOf(row, 'kind'),
        name: _textOf(row, 'name'),
        balance: _numOf(row, 'balance'),
        overdraftLimit: _numOf(row, 'overdraft_limit'),
        active: row['active'] != false,
        entries: _intOf(row, 'entries'),
        createdAt: _dateOf(row, 'created_at'),
      );
}

/// Create/edit input for ONE account. [openingAmount] is only honoured on
/// create (the backend never rewrites an existing balance).
@immutable
class FinanceAccountDraft {
  const FinanceAccountDraft({
    this.id,
    required this.name,
    required this.kind,
    this.openingAmount = 0,
    this.openingText,
    this.overdraftText,
    this.overdraftLimit = 0,
    this.active = true,
  });

  final String? id;
  final String name;
  final String kind;
  final num openingAmount;
  final String? openingText;
  final String? overdraftText;
  final num overdraftLimit;
  final bool active;

  bool get isCreate => (id ?? '').trim().isEmpty;

  /// Integer cents for `p_opening_cents` / `p_overdraft_cents` — null when
  /// the value cannot be represented exactly (never a silently rounded
  /// write).
  int? get openingCents => !isCreate
      ? null
      : openingText == null
      ? MoneyInput.fromNumber(openingAmount, signed: true)
      : MoneyInput.cents(
          openingText!.trim().isEmpty ? '0' : openingText!,
          signed: true,
        );
  int? get overdraftCents => overdraftText == null
      ? MoneyInput.fromNumber(overdraftLimit)
      : MoneyInput.cents(overdraftText!.trim().isEmpty ? '0' : overdraftText!);

  FinanceAccountDraft sanitized() => FinanceAccountDraft(
    id: id?.trim(),
    name: name.trim(),
    kind: kind.trim(),
    openingAmount: openingAmount,
    openingText: openingText,
    overdraftText: overdraftText,
    overdraftLimit: overdraftLimit,
    active: active,
  );

  /// The exact copy the backend would answer, so the UI fails before any
  /// request. Null = valid.
  String? validate() {
    final trimmedName = name.trim();
    if (trimmedName.isEmpty || trimmedName.length > 80) {
      return 'An account name is required (up to 80 characters).';
    }
    if (!FinanceAccountKinds.isKnown(kind)) return 'Unknown account type.';
    final overdraft = overdraftCents;
    if (overdraft == null || overdraft < 0 || overdraft > MoneyInput.maxCents) {
      return 'The overdraft limit must be zero or a positive amount.';
    }
    if (isCreate) {
      final opening = openingCents;
      if (opening == null ||
          opening < -MoneyInput.maxCents ||
          opening > MoneyInput.maxCents) {
        return 'The opening balance is out of range.';
      }
      if (opening < 0 && opening < -overdraft) {
        return 'A negative opening balance requires an authorised overdraft '
            'limit.';
      }
    }
    return null;
  }
}

// ---------------------------------------------------------------------------
// Income categories — `tenant_income_categories` / `_category_save`.
// ---------------------------------------------------------------------------

@immutable
class IspIncomeCategory {
  const IspIncomeCategory({
    required this.id,
    required this.name,
    this.description = '',
    this.active = true,
    this.createdAt,
  });

  final String id;
  final String name;
  final String description;
  final bool active;
  final DateTime? createdAt;

  static IspIncomeCategory fromRow(Map<String, dynamic> row) =>
      IspIncomeCategory(
        id: _textOf(row, 'id'),
        name: _textOf(row, 'name'),
        description: _textOf(row, 'description'),
        active: row['active'] != false,
        createdAt: _dateOf(row, 'created_at'),
      );
}

/// Create/update/archive input for ONE income category.
@immutable
class IncomeCategoryDraft {
  const IncomeCategoryDraft({
    this.id,
    required this.name,
    this.description,
    this.active = true,
  });

  final String? id;
  final String name;
  final String? description;
  final bool active;

  bool get isCreate => (id ?? '').trim().isEmpty;

  IncomeCategoryDraft sanitized() => IncomeCategoryDraft(
    id: id?.trim(),
    name: name.trim(),
    description: description?.trim(),
    active: active,
  );

  String? validate() {
    final text = name.trim();
    if (text.isEmpty || text.length > 80) {
      return 'Category name is required (up to 80 characters).';
    }
    if ((description ?? '').trim().length > 300) {
      return 'The description is too long (up to 300 characters).';
    }
    return null;
  }
}

// ---------------------------------------------------------------------------
// Income book — `tenant_income_list` / `_save` / `_void`.
// ---------------------------------------------------------------------------

/// One bounded, server-side filtered page of the tenant's income. Filters
/// are pushed down to `tenant_income_list`; the EXACT total comes back
/// with the same call, so the app never downloads rows to count them.
@immutable
class IspIncomeQuery {
  const IspIncomeQuery({
    this.search = '',
    this.categoryId,
    this.accountId,
    this.method,
    this.status = IspExpenseFilter.all,
    this.from,
    this.to,
    this.offset = 0,
    this.limit = pageSize,
  });

  static const int pageSize = 20;

  final String search;
  final String? categoryId;
  final String? accountId;
  final String? method;

  /// Status vocabulary is identical to the expense books ('all' / 'active'
  /// / 'void'), so the ONE backend-pinned enum serves both lists.
  final IspExpenseFilter status;

  /// Optional half-open local window (both null = all time).
  final DateTime? from;
  final DateTime? to;

  final int offset, limit;

  bool get hasWindow => from != null && to != null;

  @override
  bool operator ==(Object other) =>
      other is IspIncomeQuery &&
      other.search == search &&
      other.categoryId == categoryId &&
      other.accountId == accountId &&
      other.method == method &&
      other.status == status &&
      other.from == from &&
      other.to == to &&
      other.offset == offset &&
      other.limit == limit;

  @override
  int get hashCode => Object.hash(
    search,
    categoryId,
    accountId,
    method,
    status,
    from,
    to,
    Object.hash(offset, limit),
  );
}

/// One row of the income list. Amounts rest as numeric(12,2) major units —
/// the write path converts to integer cents exactly once (see
/// [IncomeDraft.amountCents]).
@immutable
class IspIncome {
  const IspIncome({
    required this.id,
    required this.amount,
    required this.description,
    this.categoryId,
    this.category = '',
    this.accountId,
    this.account = '',
    this.method = '',
    this.receivedAt,
    this.reference,
    this.note,
    this.status = 'active',
    this.voidedAt,
    this.postedAt,
    this.createdBy,
    this.createdByName = '',
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final num amount;
  final String description;
  final String? categoryId;
  final String category;
  final String? accountId;
  final String account;
  final String method;
  final DateTime? receivedAt;
  final String? reference;
  final String? note;
  final String status;
  final DateTime? voidedAt;
  final DateTime? postedAt;
  final String? createdBy;
  final String createdByName;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  bool get isVoid => status == 'void';

  static IspIncome fromRow(Map<String, dynamic> row) => IspIncome(
    id: _textOf(row, 'id'),
    amount: _numOf(row, 'amount'),
    description: _textOf(row, 'description'),
    categoryId: row['category_id']?.toString(),
    category: _textOf(row, 'category'),
    accountId: row['account_id']?.toString(),
    account: _textOf(row, 'account'),
    method: _textOf(row, 'method'),
    receivedAt: _dateOf(row, 'received_at'),
    reference: row['reference']?.toString(),
    note: row['note']?.toString(),
    status: _textOf(row, 'status'),
    voidedAt: _dateOf(row, 'voided_at'),
    postedAt: _dateOf(row, 'posted_at'),
    createdBy: row['created_by']?.toString(),
    createdByName: _textOf(row, 'created_by_name'),
    createdAt: _dateOf(row, 'created_at'),
    updatedAt: _dateOf(row, 'updated_at'),
  );
}

/// One page of income with the EXACT backend count for the active filters.
@immutable
class IspIncomePage {
  const IspIncomePage({
    required this.incomes,
    required this.total,
    required this.offset,
    required this.hasMore,
  });

  final List<IspIncome> incomes;

  /// Exact count for the active filters; -1 when the backend did not
  /// provide one (the UI then falls back to the loaded row count).
  final int total;
  final int offset;
  final bool hasMore;
}

/// Create/edit input for ONE income entry. [amountCents] is the single
/// conversion point so a float can never round-trip a wrong value.
@immutable
class IncomeDraft {
  const IncomeDraft({
    this.id,
    this.categoryId,
    required this.amount,
    this.amountText,
    required this.method,
    required this.accountId,
    required this.receivedAt,
    required this.description,
    this.reference,
    this.note,
  });

  final String? id;
  final String? categoryId;
  final num amount;
  final String? amountText;
  final String method;
  final String? accountId;
  final DateTime receivedAt;
  final String description;
  final String? reference;
  final String? note;

  bool get isCreate => (id ?? '').trim().isEmpty;

  String? get trimmedId => id?.trim();

  /// Integer cents for `p_amount_cents`, or null when the amount cannot be
  /// represented exactly (never a silently rounded write).
  int? get amountCents {
    final cents = amountText == null
        ? MoneyInput.fromNumber(amount)
        : MoneyInput.cents(amountText!);
    return cents != null && cents > 0 ? cents : null;
  }

  IncomeDraft sanitized() => IncomeDraft(
    id: trimmedId,
    categoryId: categoryId?.trim(),
    amount: amount,
    amountText: amountText,
    method: method.trim(),
    accountId: accountId?.trim(),
    receivedAt: receivedAt,
    description: description.trim(),
    reference: reference?.trim(),
    note: note?.trim(),
  );

  /// The exact copy the backend would answer, so the UI fails before any
  /// request. Null = valid.
  String? validate() {
    if (amountCents == null) {
      return MoneyInput.positiveDraftError(amountText ?? amount.toString());
    }
    if (!IspExpenseMethods.isKnown(method)) return 'Unknown payment method.';
    if ((accountId ?? '').trim().isEmpty) {
      return 'Select the account this money was received into.';
    }
    final text = description.trim();
    if (text.isEmpty || text.length > 300) {
      return 'A description is required (up to 300 characters).';
    }
    if ((reference ?? '').trim().length > 100) {
      return 'The reference is too long (up to 100 characters).';
    }
    if ((note ?? '').trim().length > 500) {
      return 'The note is too long (up to 500 characters).';
    }
    if (receivedAt.isAfter(DateTime.now().add(const Duration(days: 1))) ||
        receivedAt.isBefore(DateTime(2000))) {
      return 'The income date is out of range.';
    }
    return null;
  }
}

// ---------------------------------------------------------------------------
// Typed mutation outcomes. The backend answers business failures as
// `{ok:false, code}` (HTTP 200); only hard authentication/authorization
// failures raise, and both paths land here as one enum the screens switch
// over exhaustively — never an exception for a business outcome, never a
// guessed success.
// ---------------------------------------------------------------------------

enum IncomeMutationState {
  success,
  validationFailed,
  unauthorized,
  notFound,
  categoryNotFound,
  accountNotFound,
  accountRequired,
  alreadyVoid,
  duplicateName,
  restricted,
  backendError,
}

@immutable
class IncomeMutationResult {
  const IncomeMutationResult({
    required this.state,
    required this.message,
    this.income,
  });

  final IncomeMutationState state;
  final String message;
  final IspIncome? income;

  bool get isSuccess => state == IncomeMutationState.success;

  /// Parses one `{ok, code, message, income?}` envelope — the ONE mapping
  /// from the backend's typed vocabulary to a state. `already_void` is a
  /// success when the void RPC repeats itself and a refusal when an edit
  /// hits a frozen row, and only the `ok`/`code` pair tells them apart.
  factory IncomeMutationResult.fromEnvelope(Map<String, dynamic> envelope) {
    final ok = envelope['ok'] == true;
    final code = envelope['code']?.toString() ?? '';
    final state = ok
        ? switch (code) {
            'created' ||
            'updated' ||
            'voided' ||
            'already_void' => IncomeMutationState.success,
            _ => IncomeMutationState.backendError,
          }
        : switch (code) {
            'validation_failed' => IncomeMutationState.validationFailed,
            'not_found' => IncomeMutationState.notFound,
            'category_not_found' => IncomeMutationState.categoryNotFound,
            'account_not_found' => IncomeMutationState.accountNotFound,
            'account_required' => IncomeMutationState.accountRequired,
            'already_void' => IncomeMutationState.alreadyVoid,
            'duplicate_name' => IncomeMutationState.duplicateName,
            'restricted' => IncomeMutationState.restricted,
            _ => IncomeMutationState.backendError,
          };
    final income = envelope['income'];
    final message = envelope['message']?.toString().trim() ?? '';
    return IncomeMutationResult(
      state: state,
      message: message.isNotEmpty ? message : _fallback(state),
      income: income is Map
          ? IspIncome.fromRow(Map<String, dynamic>.from(income))
          : null,
    );
  }

  static String _fallback(IncomeMutationState state) => switch (state) {
    IncomeMutationState.success => 'Saved.',
    IncomeMutationState.validationFailed =>
      'The request is invalid. Please review the form.',
    IncomeMutationState.unauthorized =>
      'You do not have permission to manage income.',
    IncomeMutationState.notFound => 'Income not found or no longer available.',
    IncomeMutationState.categoryNotFound =>
      'Category not found or no longer available.',
    IncomeMutationState.accountNotFound =>
      'Payment account not found or no longer active.',
    IncomeMutationState.accountRequired =>
      'Select the account this money was received into.',
    IncomeMutationState.alreadyVoid =>
      'This income is void and can no longer be edited.',
    IncomeMutationState.duplicateName =>
      'A record with this name already exists.',
    IncomeMutationState.restricted =>
      'Subscription restricted: operational writes are disabled. '
          'Contact platform support.',
    IncomeMutationState.backendError =>
      'The change could not be saved. Please try again.',
  };
}

/// Outcomes of the finance-infrastructure mutations (account save +
/// approval-policy toggle). One state covers both because both RPCs share
/// the backend's `{ok, code}` vocabulary.
enum AccountMutationState {
  success,
  validationFailed,
  unauthorized,
  notFound,
  duplicateName,
  insufficientFunds,
  restricted,
  backendError,
}

@immutable
class AccountMutationResult {
  const AccountMutationResult({
    required this.state,
    required this.message,
    this.account,
    this.approvalRequired,
  });

  final AccountMutationState state;
  final String message;
  final IspFinanceAccount? account;

  /// Set only by the settings RPC (`tenant_finance_settings`).
  final bool? approvalRequired;

  bool get isSuccess => state == AccountMutationState.success;

  factory AccountMutationResult.fromEnvelope(Map<String, dynamic> envelope) {
    final ok = envelope['ok'] == true;
    final code = envelope['code']?.toString() ?? '';
    final state = ok
        ? switch (code) {
            'created' || 'updated' => AccountMutationState.success,
            _ => AccountMutationState.backendError,
          }
        : switch (code) {
            'validation_failed' => AccountMutationState.validationFailed,
            'not_found' => AccountMutationState.notFound,
            'duplicate_name' => AccountMutationState.duplicateName,
            'insufficient_funds' => AccountMutationState.insufficientFunds,
            'restricted' => AccountMutationState.restricted,
            _ => AccountMutationState.backendError,
          };
    final account = envelope['account'];
    final message = envelope['message']?.toString().trim() ?? '';
    final approval = envelope['approval_required'];
    return AccountMutationResult(
      state: state,
      message: message.isNotEmpty ? message : _fallback(state),
      account: account is Map
          ? IspFinanceAccount.fromRow(Map<String, dynamic>.from(account))
          : null,
      approvalRequired: approval is bool ? approval : null,
    );
  }

  /// A guard-level refusal raised BEFORE any backend call (the caller never
  /// held the permission) — the same honest `unauthorized` state the
  /// backend's 42501 lands in.
  static AccountMutationResult denied({String? message}) =>
      AccountMutationResult(
        state: AccountMutationState.unauthorized,
        message:
            message ??
            'Only the ISP owner or admin can manage finance settings. '
                'Contact your ISP administrator.',
      );

  static String _fallback(AccountMutationState state) => switch (state) {
    AccountMutationState.success => 'Saved.',
    AccountMutationState.validationFailed =>
      'The request is invalid. Please review the form.',
    AccountMutationState.unauthorized =>
      'Only the ISP owner or admin can manage finance settings.',
    AccountMutationState.notFound =>
      'Account not found or no longer available.',
    AccountMutationState.duplicateName =>
      'An account with this name already exists.',
    AccountMutationState.insufficientFunds =>
      'The selected account does not have enough balance for this entry.',
    AccountMutationState.restricted =>
      'Subscription restricted: operational writes are disabled. '
          'Contact platform support.',
    AccountMutationState.backendError =>
      'The change could not be saved. Please try again.',
  };
}

// ---------------------------------------------------------------------------
// Approval workflow — `tenant_expense_approve(p_id, p_decision, p_note)`.
// ---------------------------------------------------------------------------

/// The two decisions the backend accepts ('approve' posts exactly once,
/// 'reject' never posts).
enum ExpenseDecision { approve, reject }

@immutable
class ApprovalMutationResult {
  const ApprovalMutationResult({
    required this.state,
    required this.message,
    this.expense,
  });

  final ApprovalMutationState state;
  final String message;
  final IspExpense? expense;

  bool get isSuccess =>
      state == ApprovalMutationState.approved ||
      state == ApprovalMutationState.rejected ||
      state == ApprovalMutationState.alreadyDecided;

  factory ApprovalMutationResult.fromEnvelope(Map<String, dynamic> envelope) {
    final ok = envelope['ok'] == true;
    final code = envelope['code']?.toString() ?? '';
    final state = ok
        ? switch (code) {
            'approved' => ApprovalMutationState.approved,
            'rejected' => ApprovalMutationState.rejected,
            'already_decided' => ApprovalMutationState.alreadyDecided,
            _ => ApprovalMutationState.backendError,
          }
        : switch (code) {
            'validation_failed' => ApprovalMutationState.validationFailed,
            'not_found' => ApprovalMutationState.notFound,
            'already_void' => ApprovalMutationState.alreadyVoid,
            'not_pending' => ApprovalMutationState.notPending,
            'account_required' => ApprovalMutationState.accountRequired,
            'restricted' => ApprovalMutationState.restricted,
            _ => ApprovalMutationState.backendError,
          };
    final expense = envelope['expense'];
    final message = envelope['message']?.toString().trim() ?? '';
    return ApprovalMutationResult(
      state: state,
      message: message.isNotEmpty ? message : _fallback(state),
      expense: expense is Map
          ? IspExpense.fromRow(Map<String, dynamic>.from(expense))
          : null,
    );
  }

  static ApprovalMutationResult denied({String? message}) =>
      ApprovalMutationResult(
        state: ApprovalMutationState.unauthorized,
        message:
            message ??
            'You do not have permission to approve expenses. '
                'Contact your ISP administrator.',
      );

  static String _fallback(ApprovalMutationState state) => switch (state) {
    ApprovalMutationState.approved =>
      'Expense approved and deducted from the account.',
    ApprovalMutationState.rejected =>
      'Expense rejected. No money was deducted.',
    ApprovalMutationState.alreadyDecided =>
      'This expense has already been decided.',
    ApprovalMutationState.validationFailed =>
      'The decision is invalid. Please review it and try again.',
    ApprovalMutationState.unauthorized =>
      'You do not have permission to approve expenses.',
    ApprovalMutationState.notFound =>
      'Expense not found or no longer available.',
    ApprovalMutationState.alreadyVoid =>
      'This expense is void; it cannot be decided.',
    ApprovalMutationState.notPending =>
      'This expense is not waiting for approval.',
    ApprovalMutationState.accountRequired =>
      'Set a payment account before approving this expense.',
    ApprovalMutationState.restricted =>
      'Subscription restricted: operational writes are disabled. '
          'Contact platform support.',
    ApprovalMutationState.backendError =>
      'The decision could not be saved. Please try again.',
  };
}

/// Every possible decision outcome, mapped 1:1 from the backend vocabulary.
enum ApprovalMutationState {
  approved,
  rejected,
  alreadyDecided,
  validationFailed,
  unauthorized,
  notFound,
  alreadyVoid,
  notPending,
  accountRequired,
  restricted,
  backendError,
}

// ---------------------------------------------------------------------------
// True tenant P&L — `tenant_pnl_report(p_from, p_to, p_offset_minutes)`.
// ---------------------------------------------------------------------------

/// One bucket of the `by_day` series (daily ≤ 92-day ranges, monthly
/// beyond). Income and expense are the SERVER's own sums for the bucket —
/// the client never recomposes them from rows.
@immutable
class IspPnlDay {
  const IspPnlDay({
    required this.label,
    required this.income,
    required this.expense,
    required this.net,
  });

  final String label;
  final num income;
  final num expense;
  final num net;

  static IspPnlDay fromRow(Map<String, dynamic> row) => IspPnlDay(
    label: _textOf(row, 'label'),
    income: _numOf(row, 'income'),
    expense: _numOf(row, 'expense'),
    net: _numOf(row, 'net'),
  );
}

/// Envelope of `tenant_pnl_report`: exact server-side aggregates for the
/// half-open range. Expense counts POSTED money only (approved or direct,
/// never pending or rejected); pending is reported separately so the books
/// and the approval queue can both be read honestly. Voided rows are
/// excluded everywhere — they are not money.
@immutable
class IspPnlReport {
  const IspPnlReport({
    required this.income,
    required this.expense,
    required this.net,
    required this.pending,
    required this.rejected,
    required this.incomeCount,
    required this.expenseCount,
    required this.pendingCount,
    required this.incomeCategories,
    required this.expenseCategories,
    required this.days,
    this.from,
    this.to,
  });

  factory IspPnlReport.fromEnvelope(Map<String, dynamic> envelope) =>
      IspPnlReport(
        income: _numOf(envelope, 'income'),
        expense: _numOf(envelope, 'expense'),
        net: _numOf(envelope, 'net'),
        pending: _numOf(envelope, 'pending'),
        rejected: _numOf(envelope, 'rejected'),
        incomeCount: _intOf(envelope, 'income_count'),
        expenseCount: _intOf(envelope, 'expense_count'),
        pendingCount: _intOf(envelope, 'pending_count'),
        incomeCategories: IspReportSlice.list(
          envelope['by_income_category'],
          IspReportSlice.fromAmount,
        ),
        expenseCategories: IspReportSlice.list(
          envelope['by_expense_category'],
          IspReportSlice.fromAmount,
        ),
        days: [
          for (final row in _mapsOf(envelope['by_day'])) IspPnlDay.fromRow(row),
        ],
        from: _dateOf(envelope, 'from'),
        to: _dateOf(envelope, 'to'),
      );

  final num income;
  final num expense;
  final num net;
  final num pending;
  final num rejected;
  final int incomeCount;
  final int expenseCount;
  final int pendingCount;
  final List<IspReportSlice> incomeCategories;
  final List<IspReportSlice> expenseCategories;
  final List<IspPnlDay> days;
  final DateTime? from;
  final DateTime? to;

  /// Empty ranges arrive as real zeros with zero counts — the UI shows the
  /// no-data state from the counts, never a fabricated "missing" value.
  bool get isEmpty => incomeCount == 0 && expenseCount == 0;
}

// ---------------------------------------------------------------------------
// Transaction ledger — a read-only journal assembled ONLY from authorized,
// tenant-scoped RPC rows.
//
// NOTE on the immutable `account_entries` table: it is deliberately NOT
// exposed through any RPC (no API role holds a table privilege and no
// function lists it), so the true double-entry trail has no authorized
// read path today. The ledger below therefore merges the two authorized
// books — `tenant_income_list` and `tenant_expense_list` — into one
// date-ordered journal. Every entry IS a real backend row; the exact total
// is the sum of the two exact backend totals; nothing is synthesised. The
// missing `account_entries` listing RPC is recorded as a deployment
// blocker in the Phase 17 report.
// ---------------------------------------------------------------------------

/// Which book(s) the journal draws from — also the "transaction type"
/// filter.
enum IspLedgerScope {
  all('All'),
  income('Money in'),
  expense('Money out');

  const IspLedgerScope(this.label);

  final String label;
}

/// One journal row: a real income or expense record presented with an
/// explicit debit/credit direction. Amounts are always positive — the
/// [isCredit] flag carries the direction, so a filter can never flip a
/// sign.
@immutable
class IspLedgerEntry {
  const IspLedgerEntry({
    required this.sourceId,
    required this.scope,
    required this.amount,
    required this.description,
    this.occurredAt,
    this.category = '',
    this.method = '',
    this.reference = '',
    this.status = '',
    this.approvalStatus = '',
    this.createdByName = '',
  });

  final String sourceId;

  /// Which book this row came from (`income` = credit, `expense` = debit).
  final IspLedgerScope scope;
  final num amount;
  final String description;
  final DateTime? occurredAt;
  final String category;
  final String method;
  final String reference;
  final String status;
  final String approvalStatus;
  final String createdByName;

  /// Money in.
  bool get isCredit => scope == IspLedgerScope.income;

  /// The sign shown to the reader: credits positive, debits negative —
  /// DERIVED from scope, never parsed from user input.
  num get signedAmount => isCredit ? amount : -amount;

  bool get isVoid => status == 'void';

  static IspLedgerEntry fromIncome(IspIncome income) => IspLedgerEntry(
    sourceId: income.id,
    scope: IspLedgerScope.income,
    amount: income.amount,
    description: income.description,
    occurredAt: income.receivedAt,
    category: income.category,
    method: income.method,
    reference: income.reference ?? '',
    status: income.status,
    createdByName: income.createdByName,
  );

  static IspLedgerEntry fromExpense(IspExpense expense) => IspLedgerEntry(
    sourceId: expense.id,
    scope: IspLedgerScope.expense,
    amount: expense.amount,
    description: expense.description,
    occurredAt: expense.spentAt,
    category: expense.category,
    method: expense.method,
    status: expense.status,
    createdByName: expense.createdByName,
  );
}

/// Ledger filters. [accountId] is honored ONLY for [IspLedgerScope.income]
/// (the backend's account filter exists on `tenant_income_list` alone —
/// `tenant_expense_list` has no account parameter), so the UI disables it
/// for the other scopes instead of pretending to filter expense rows.
@immutable
class IspLedgerQuery {
  const IspLedgerQuery({
    this.scope = IspLedgerScope.all,
    this.search = '',
    this.accountId,
    this.from,
    this.to,
    this.offset = 0,
    this.limit = pageSize,
  });

  static const int pageSize = 20;

  /// Hard client bound on merged depth: reaching merged offset N requires
  /// fetching the top N rows from EACH source (in ≤100-row chunks), so the
  /// window is capped rather than allowing an unbounded fan-out. Beyond it
  /// the UI stops paging honestly (it never shows a wrong row).
  static const int maxOffset = 980;

  final IspLedgerScope scope;
  final String search;
  final String? accountId;
  final DateTime? from;
  final DateTime? to;
  final int offset;
  final int limit;

  IspLedgerQuery copyWith({
    IspLedgerScope? scope,
    String? search,
    String? accountId,
    DateTime? from,
    DateTime? to,
    int? offset,
  }) => IspLedgerQuery(
    scope: scope ?? this.scope,
    search: search ?? this.search,
    accountId: accountId ?? this.accountId,
    from: from ?? this.from,
    to: to ?? this.to,
    offset: offset ?? this.offset,
    limit: limit,
  );

  @override
  bool operator ==(Object other) =>
      other is IspLedgerQuery &&
      other.scope == scope &&
      other.search == search &&
      other.accountId == accountId &&
      other.from == from &&
      other.to == to &&
      other.offset == offset &&
      other.limit == limit;

  @override
  int get hashCode => Object.hash(
    scope,
    search,
    accountId,
    from,
    to,
    Object.hash(offset, limit),
  );
}

/// One merged page of the journal with the EXACT combined backend count
/// (income total + expense total for [IspLedgerScope.all]).
@immutable
class IspLedgerPage {
  const IspLedgerPage({
    required this.entries,
    required this.total,
    required this.offset,
    required this.hasMore,
  });

  final List<IspLedgerEntry> entries;
  final int total;
  final int offset;
  final bool hasMore;
}
