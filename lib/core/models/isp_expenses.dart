import 'money_input.dart';

import 'package:flutter/foundation.dart';

import 'isp_reports.dart';
import 'isp_staff.dart';
import 'user_context.dart';

// ---------------------------------------------------------------------------
// Phase 17 — tenant-scoped Income & Expense bookkeeping.
//
// Every model here is parsed from a backend envelope or row; nothing is
// invented locally. The access rules mirror — never replace — the service's
// `_adminGuard(permission: ...)` and the backend gate
// `app_private.require_expenses()`: hiding a menu entry is UI convenience,
// not the security boundary.
//
// Money reaches the backend as INTEGER CENTS (the record_tenant_payment
// contract) and rests as numeric(12,2); [ExpenseDraft.amountCents] is the
// single conversion point so a float can never round-trip a wrong value.
// ---------------------------------------------------------------------------

/// Tolerant envelope parsing primitives (private twins of the report
/// parsers — a malformed payload may only produce zeros and empty lists,
/// never an exception that masks the shape failure at the service edge).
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

/// The payout methods an expense accepts — the exact set the backend CHECK
/// pins on `expenses.method` (identical to the payment method vocabulary,
/// so a bookkeeper never meets a second list of money channels).
abstract final class IspExpenseMethods {
  static const List<String> all = [
    'cash',
    'bkash',
    'nagad',
    'rocket',
    'bank',
    'card',
  ];

  static bool isKnown(String method) => all.contains(method.trim());

  /// Presentation casing only — the raw value stays authoritative.
  static String labelOf(String method) {
    final value = method.trim();
    if (value.isEmpty) return 'Other';
    return value
        .split('_')
        .map((s) => s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}')
        .join(' ');
  }
}

/// The ONE place that decides whether the expenses surface may be SHOWN.
///
/// It mirrors — never replaces — `_adminGuard(permission: 'expenses.*')`
/// and `app_private.require_expenses()`: admins are admitted by role,
/// employees additionally need the exact grant, and customers are always
/// out. There is deliberately no plan feature flag (permission-only, like
/// the Staff module), so a tenant's books are gated by grants alone.
abstract final class ExpenseAccess {
  static const String viewPermission = IspStaffPermissions.expensesView;
  static const String createPermission = IspStaffPermissions.expensesCreate;
  static const String editPermission = IspStaffPermissions.expensesEdit;

  static bool canView(UserContext? context) => _can(context, viewPermission);

  static bool canCreate(UserContext? context) =>
      _can(context, createPermission);

  static bool canEdit(UserContext? context) => _can(context, editPermission);

  static bool _can(UserContext? context, String permission) {
    if (context == null || !context.isResolved) return false;
    if (context.role != AppRole.ispAdmin &&
        context.role != AppRole.ispEmployee) {
      return false;
    }
    if (!context.hasTenant) return false;
    if (context.role.requiresExplicitPermission && !context.can(permission)) {
      return false;
    }
    return true;
  }
}

/// Status filter of the expense list. `void` never disappears from the
/// module — the books stay inspectable — it is only excluded from totals.
enum IspExpenseFilter {
  all('All'),
  active('Active'),
  voided('Void');

  const IspExpenseFilter(this.label);

  final String label;

  /// The exact `p_status` value the backend accepts ('all' = no narrowing).
  String get rpcValue => switch (this) {
    IspExpenseFilter.all => 'all',
    IspExpenseFilter.active => 'active',
    IspExpenseFilter.voided => 'void',
  };

  static IspExpenseFilter parse(String raw) => switch (raw.trim()) {
    'active' => IspExpenseFilter.active,
    'void' => IspExpenseFilter.voided,
    _ => IspExpenseFilter.all,
  };
}

/// One bounded, server-side filtered page of the tenant's expenses.
/// Filters are pushed down to the single `tenant_expense_list` RPC; the
/// exact total comes back with the same call, so the app never downloads
/// rows to count them.
@immutable
class IspExpenseQuery {
  const IspExpenseQuery({
    this.search = '',
    this.categoryId,
    this.method,
    this.status = IspExpenseFilter.all,
    this.approval,
    this.from,
    this.to,
    this.offset = 0,
    this.limit = pageSize,
  });

  static const int pageSize = 20;

  /// Raw user text; the backend strips and bounds it server-side.
  final String search;
  final String? categoryId;
  final String? method;
  final IspExpenseFilter status;

  /// Optional approval-state filter for the `p_approval` parameter of
  /// `tenant_expense_list` (migration 202610090002): one of
  /// `not_required` / `pending` / `approved` / `rejected`. Null (or
  /// `all`) sends NO parameter at all, so the request stays byte-identical
  /// to the pre-approval contract the older call sites recorded.
  final String? approval;

  /// Optional half-open local window (both null = all time).
  final DateTime? from;
  final DateTime? to;

  final int offset, limit;

  bool get hasWindow => from != null && to != null;

  /// The exact `p_approval` value sent (null = the parameter is omitted).
  String? get approvalFilter {
    final value = approval?.trim().toLowerCase() ?? '';
    if (value.isEmpty || value == 'all') return null;
    const known = {'not_required', 'pending', 'approved', 'rejected'};
    return known.contains(value) ? value : null;
  }

  @override
  bool operator ==(Object other) =>
      other is IspExpenseQuery &&
      other.search == search &&
      other.categoryId == categoryId &&
      other.method == method &&
      other.status == status &&
      other.approval == approval &&
      other.from == from &&
      other.to == to &&
      other.offset == offset &&
      other.limit == limit;

  @override
  int get hashCode => Object.hash(
    search,
    categoryId,
    method,
    status,
    approval,
    from,
    to,
    Object.hash(offset, limit),
  );
}

/// One row of the admin expenses list. Values are only present when the
/// backend supplied them — a row without a parseable date keeps
/// `spentAt == null` and is never given one.
@immutable
class IspExpense {
  const IspExpense({
    required this.id,
    required this.amount,
    required this.description,
    this.categoryId,
    this.category = '',
    this.method = '',
    this.spentAt,
    this.note,
    this.status = 'active',
    this.voidedAt,
    this.createdBy,
    this.createdByName = '',
    this.createdAt,
    this.accountId,
    this.account = '',
    this.approvalStatus = '',
    this.postedAt,
  });

  final String id;
  final num amount;
  final String description;
  final String? categoryId;

  /// Category name resolved server-side for the row; '' when the expense
  /// is uncategorised or the category was removed.
  final String category;
  final String method;
  final DateTime? spentAt;
  final String? note;
  final String status;
  final DateTime? voidedAt;
  final String? createdBy;
  final String createdByName;
  final DateTime? createdAt;
  final String? accountId;
  final String account;
  final String approvalStatus;
  final DateTime? postedAt;
  bool get isPosted => postedAt != null;

  bool get isVoid => status == 'void';

  static IspExpense fromRow(Map<String, dynamic> row) => IspExpense(
    id: _textOf(row, 'id'),
    amount: _numOf(row, 'amount'),
    description: _textOf(row, 'description'),
    categoryId: row['category_id']?.toString(),
    category: _textOf(row, 'category'),
    method: _textOf(row, 'method'),
    spentAt: _dateOf(row, 'spent_at'),
    note: row['note']?.toString(),
    status: _textOf(row, 'status'),
    voidedAt: _dateOf(row, 'voided_at'),
    createdBy: row['created_by']?.toString(),
    createdByName: _textOf(row, 'created_by_name'),
    createdAt: _dateOf(row, 'created_at'),
    accountId: row['account_id']?.toString(),
    account: _textOf(row, 'account'),
    approvalStatus: _textOf(row, 'approval_status'),
    postedAt: _dateOf(row, 'posted_at'),
  );
}

/// One page of expenses with the EXACT backend count for the active
/// filters (never a client-side tally over a partial page).
@immutable
class IspExpensePage {
  const IspExpensePage({
    required this.expenses,
    required this.total,
    required this.offset,
    required this.hasMore,
  });

  final List<IspExpense> expenses;

  /// Exact count for the active filters; -1 when the backend did not
  /// provide one (the UI then falls back to the loaded row count).
  final int total;
  final int offset;
  final bool hasMore;
}

/// One expense category of the picker (active rows by default; archived
/// rows only appear when explicitly requested).
@immutable
class IspExpenseCategory {
  const IspExpenseCategory({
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

  static IspExpenseCategory fromRow(Map<String, dynamic> row) =>
      IspExpenseCategory(
        id: _textOf(row, 'id'),
        name: _textOf(row, 'name'),
        description: _textOf(row, 'description'),
        active: row['active'] != false,
        createdAt: _dateOf(row, 'created_at'),
      );
}

/// Create/update input for ONE expense. Validation here is the FIRST line
/// (the backend repeats it — a malformed amount must never reach a write),
/// and [amountCents] is the only place taka become integer cents.
@immutable
class ExpenseDraft {
  const ExpenseDraft({
    this.id,
    this.categoryId,
    this.accountId,
    required this.amount,
    this.amountText,
    required this.method,
    required this.spentAt,
    required this.description,
    this.note,
  });

  /// Null/empty = create; set = edit that row.
  final String? id;
  final String? categoryId;

  /// Optional for legacy direct expenses; required by the finance backend
  /// when the tenant requires approval. Never infer an account from method.
  final String? accountId;
  final num amount;
  final String? amountText;
  final String method;
  final DateTime spentAt;
  final String description;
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

  ExpenseDraft sanitized() => ExpenseDraft(
    id: trimmedId,
    categoryId: categoryId?.trim(),
    accountId: accountId?.trim(),
    amount: amount,
    amountText: amountText,
    method: method.trim(),
    spentAt: spentAt,
    description: description.trim(),
    note: note?.trim(),
  );

  /// The exact copy the backend would answer, so the UI fails before any
  /// request. Null = valid.
  String? validate() {
    if (amountCents == null) {
      return MoneyInput.positiveDraftError(amountText ?? amount.toString());
    }
    if (!IspExpenseMethods.isKnown(method)) return 'Unknown payment method.';
    final text = description.trim();
    if (text.isEmpty || text.length > 300) {
      return 'A description is required (up to 300 characters).';
    }
    if ((note ?? '').trim().length > 500) {
      return 'The note is too long (up to 500 characters).';
    }
    if (spentAt.isAfter(DateTime.now().add(const Duration(days: 1))) ||
        spentAt.isBefore(DateTime(2000))) {
      return 'The expense date is out of range.';
    }
    return null;
  }
}

/// Create/update/archive input for ONE category.
@immutable
class ExpenseCategoryDraft {
  const ExpenseCategoryDraft({
    this.id,
    required this.name,
    this.description,
    this.active = true,
  });

  /// Null/empty = create; set = edit that category.
  final String? id;
  final String name;
  final String? description;
  final bool active;

  bool get isCreate => (id ?? '').trim().isEmpty;

  ExpenseCategoryDraft sanitized() => ExpenseCategoryDraft(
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

/// Typed outcome of every expense mutation. The backend answers business
/// failures as `{ok:false, code}` (HTTP 200); only hard authentication /
/// authorization failures raise, and both paths land here as one enum the
/// screens switch over exhaustively.
enum ExpenseMutationState {
  success,
  validationFailed,
  unauthorized,
  notFound,
  categoryNotFound,
  alreadyVoid,
  alreadyPosted,
  accountRequired,
  accountNotFound,
  duplicateName,
  restricted,
  backendError,
}

@immutable
class ExpenseMutationResult {
  const ExpenseMutationResult({
    required this.state,
    required this.message,
    this.expense,
    this.category,
  });

  final ExpenseMutationState state;
  final String message;
  final IspExpense? expense;
  final IspExpenseCategory? category;

  bool get isSuccess => state == ExpenseMutationState.success;

  /// Parses one `{ok, code, message, expense?, category?}` envelope — the
  /// ONE mapping from the backend's typed vocabulary to a state. `ok` and
  /// `code` are read together on purpose: `already_void` is a success when
  /// the void RPC repeats itself and a refusal when an edit hits a frozen
  /// row, and only the pair tells them apart. Unknown codes fall back to
  /// [ExpenseMutationState.backendError] — never to a guessed success.
  factory ExpenseMutationResult.fromEnvelope(Map<String, dynamic> envelope) {
    final ok = envelope['ok'] == true;
    final code = envelope['code']?.toString() ?? '';
    final state = ok
        ? switch (code) {
            'created' ||
            'updated' ||
            'voided' ||
            'already_void' => ExpenseMutationState.success,
            _ => ExpenseMutationState.backendError,
          }
        : switch (code) {
            'validation_failed' => ExpenseMutationState.validationFailed,
            'not_found' => ExpenseMutationState.notFound,
            'category_not_found' => ExpenseMutationState.categoryNotFound,
            'already_void' => ExpenseMutationState.alreadyVoid,
            'already_posted' => ExpenseMutationState.alreadyPosted,
            'account_required' => ExpenseMutationState.accountRequired,
            'account_not_found' => ExpenseMutationState.accountNotFound,
            'duplicate_name' => ExpenseMutationState.duplicateName,
            'restricted' => ExpenseMutationState.restricted,
            _ => ExpenseMutationState.backendError,
          };
    final expense = envelope['expense'];
    final category = envelope['category'];
    final message = envelope['message']?.toString().trim() ?? '';
    return ExpenseMutationResult(
      state: state,
      message: message.isNotEmpty ? message : _fallbackMessage(state),
      expense: expense is Map
          ? IspExpense.fromRow(Map<String, dynamic>.from(expense))
          : null,
      category: category is Map
          ? IspExpenseCategory.fromRow(Map<String, dynamic>.from(category))
          : null,
    );
  }

  /// Honest copy for an envelope that arrived without a message: never a
  /// fabricated detail, only the generic statement of the mapped state.
  static String _fallbackMessage(ExpenseMutationState state) => switch (state) {
    ExpenseMutationState.success => 'Saved.',
    ExpenseMutationState.validationFailed =>
      'The request is invalid. Please review the form.',
    ExpenseMutationState.unauthorized =>
      'You do not have permission to manage expenses.',
    ExpenseMutationState.notFound =>
      'Expense not found or no longer available.',
    ExpenseMutationState.categoryNotFound =>
      'Category not found or no longer available.',
    ExpenseMutationState.alreadyVoid =>
      'This expense is void and can no longer be edited.',
    ExpenseMutationState.alreadyPosted =>
      'This expense has already moved money. Void it and record a new one.',
    ExpenseMutationState.accountRequired => 'Select a payment account.',
    ExpenseMutationState.accountNotFound =>
      'The payment account is no longer active.',
    ExpenseMutationState.duplicateName =>
      'A category with this name already exists.',
    ExpenseMutationState.restricted =>
      'Subscription restricted: operational writes are disabled. '
          'Contact platform support.',
    ExpenseMutationState.backendError =>
      'The change could not be saved. Please try again.',
  };
}

// ---------------------------------------------------------------------------
// Expense side of the P&L report — `tenant_expense_report`.
// ---------------------------------------------------------------------------

/// One expense of the bounded drill-down preview.
@immutable
class IspExpenseReportRow {
  const IspExpenseReportRow({
    required this.id,
    required this.amount,
    required this.description,
    this.spentAt,
    this.method = '',
    this.category = '',
    this.status = '',
  });

  final String id;
  final num amount;
  final String description;
  final DateTime? spentAt;
  final String method;
  final String category;
  final String status;

  static IspExpenseReportRow fromJson(Map<String, dynamic> row) =>
      IspExpenseReportRow(
        id: _textOf(row, 'id'),
        amount: _numOf(row, 'amount'),
        description: _textOf(row, 'description'),
        spentAt: _dateOf(row, 'spent_at'),
        method: _textOf(row, 'method'),
        category: _textOf(row, 'category'),
        status: _textOf(row, 'status'),
      );
}

/// Envelope of `tenant_expense_report`: exact ACTIVE totals for the
/// half-open range plus category/method/day slices (the same
/// `{label, amount, count}` shape every other report uses) and a bounded
/// 50-row preview. Voided rows are excluded everywhere — they are not money.
@immutable
class IspExpenseReport {
  const IspExpenseReport({
    required this.total,
    required this.count,
    required this.categories,
    required this.methods,
    required this.daily,
    required this.rows,
    required this.rowsTotal,
    this.from,
    this.to,
  });

  factory IspExpenseReport.fromEnvelope(Map<String, dynamic> envelope) =>
      IspExpenseReport(
        total: _numOf(envelope, 'total'),
        count: _intOf(envelope, 'count'),
        categories: IspReportSlice.list(
          envelope['by_category'],
          IspReportSlice.fromAmount,
        ),
        methods: IspReportSlice.list(
          envelope['by_method'],
          IspReportSlice.fromAmount,
        ),
        daily: IspReportSlice.list(
          envelope['by_day'],
          IspReportSlice.fromAmount,
        ),
        rows: [
          for (final row in _mapsOf(envelope['rows']))
            IspExpenseReportRow.fromJson(row),
        ],
        rowsTotal: _intOf(envelope, 'rows_total'),
        from: _dateOf(envelope, 'from'),
        to: _dateOf(envelope, 'to'),
      );

  final num total;
  final int count;
  final List<IspReportSlice> categories;
  final List<IspReportSlice> methods;
  final List<IspReportSlice> daily;
  final List<IspExpenseReportRow> rows;
  final int rowsTotal;
  final DateTime? from;
  final DateTime? to;

  /// Spend per expense — null when nothing was recorded (never a
  /// fabricated average of an empty set).
  num? get average => count == 0 ? null : total / count;

  bool get isEmpty => count == 0 && total == 0;
}
