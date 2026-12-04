import 'money_input.dart';

import 'dart:math';

import 'package:flutter/foundation.dart';

import 'isp_billing.dart';
import 'models.dart';
import 'user_context.dart';

/// Payment methods the current backend/project contract actually stores
/// (the existing customer payment sheet offers card, mobile banking
/// — bKash/Nagad/Rocket — and bank payment; manual cash collection is the
/// admin flow's native method). No other value is ever sent.
enum IspPaymentMethod {
  cash('cash', 'Cash'),
  bkash('bkash', 'bKash'),
  nagad('nagad', 'Nagad'),
  rocket('rocket', 'Rocket'),
  bank('bank', 'Bank'),
  card('card', 'Card');

  const IspPaymentMethod(this.backendValue, this.label);

  /// Value written to `payments.method`.
  final String backendValue;
  final String label;

  static IspPaymentMethod parse(String? raw) {
    final value = (raw ?? '').trim().toLowerCase();
    for (final method in values) {
      if (method.backendValue == value) return method;
    }
    return IspPaymentMethod.cash;
  }
}

/// Money rules for the record-payment mutation. Amounts are normalized to
/// integer cents (the same2-decimal precision `money()` renders), so
/// validation never depends on floating-point comparison and a settlement
/// can never leave rounding noise behind.
abstract final class RecordPaymentRules {
  /// Cents for [value], or null when the value is not a finite number or
  /// exceeds a sane money magnitude (a malformed amount must fail closed
  /// before any backend write).
  static int? centsOf(num value) => MoneyInput.fromNumber(value, signed: true);

  static double fromCents(int cents) => cents / 100;

  /// `amount > 0` and representable at money precision; null when valid,
  /// otherwise the user-safe message.
  static String? amountError(num amount) {
    final cents = centsOf(amount);
    if (cents == null) return 'Enter a valid payment amount.';
    if (cents <= 0) return 'Payment amount must be greater than zero.';
    return null;
  }

  static String moneyOf(int cents) =>
      '৳ ${fromCents(cents).toStringAsFixed(cents % 100 == 0 ? 0 : 2)}';

  static final RegExp _uuidPattern = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );

  /// The backend column is `uuid`: a malformed key must fail closed HERE,
  /// before any request, instead of surfacing as a backend error.
  static bool isUuid(String value) => _uuidPattern.hasMatch(value);

  /// A fresh RFC-4122 v4 idempotency key for ONE logical collection
  /// attempt. The project ships no uuid dependency, so the random bits
  /// come from [Random.secure]; the backend additionally scopes keys per
  /// tenant, so a collision cannot cross ISPs.
  static String newIdempotencyKey() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40; // version 4
    bytes[8] = (bytes[8] & 0x3f) | 0x80; // variant 10xx
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }
}

/// Why a record-payment attempt was accepted or rejected. Business outcomes
/// are returned as values (never as thrown raw backend errors): the UI can
/// only ever show [RecordPaymentResult.message].
enum RecordPaymentState {
  success,
  validationFailed,
  unauthorized,
  featureDisabled,
  tenantMismatch,
  invoiceNotFound,
  alreadySettled,
  amountExceedsDue,
  duplicate,

  /// An Inactive customer's mobile number now belongs to another customer;
  /// the number must change before money can be taken.
  phoneInUse,
  backendConflict,
  backendError,

  /// Compatibility value only: with the single atomic
  /// `record_tenant_payment` RPC a half-written state can no longer exist,
  /// so the client never emits this state anymore (existing handling is
  /// kept for safety, not for a reachable path).
  partialFailure,
}

/// One record-payment attempt. [invoice] carries the CANONICAL state the
/// atomic payment RPC returns (server-side truth, never a locally
/// computed optimistic value); [payment] is the ledger row the same call
/// created — or, for a replay, the row created by the attempt being
/// replayed.
@immutable
class RecordPaymentResult {
  const RecordPaymentResult({
    required this.state,
    required this.message,
    this.invoice,
    this.payment,
    this.idempotentReplay = false,
    this.holderCustomerId,
    this.holderCustomerCode,
  });

  final RecordPaymentState state;
  final String message;
  final IspInvoice? invoice;
  final Payment? payment;

  /// For [RecordPaymentState.phoneInUse]: the customer now using the number.
  final String? holderCustomerId, holderCustomerCode;

  /// True when the backend recognized this attempt's idempotency key and
  /// replayed the ALREADY-APPLIED canonical result instead of writing a
  /// second time — i.e. a retry whose first attempt actually landed.
  final bool idempotentReplay;

  bool get isSuccess => state == RecordPaymentState.success;

  /// Canonical financial state was (possibly) changed — the caller must
  /// drop cached financial reads and re-fetch.
  bool get affectsFinancialState => switch (state) {
    RecordPaymentState.success ||
    RecordPaymentState.backendConflict ||
    RecordPaymentState.partialFailure ||
    RecordPaymentState.duplicate => true,
    _ => false,
  };
}

/// The mutation payload. Customer and invoice identity come from LOADED
/// authoritative context (the invoice detail the form was opened from) —
/// never from editable text — and the atomic `record_tenant_payment` RPC
/// re-verifies both against the authenticated tenant inside its own
/// transaction before anything is written.
@immutable
class RecordPaymentRequest {
  const RecordPaymentRequest({
    required this.invoiceId,
    required this.customerId,
    required this.amount,
    this.amountText,
    required this.method,
    required this.idempotencyKey,
    this.transactionId,
    this.paidAt,
  });

  final String invoiceId, customerId;

  /// Requested amount in currency units; validated in cents before any
  /// request and re-validated against the locked remaining due server-side.
  final num amount;
  final String? amountText;
  int? get amountCents => amountText == null
      ? RecordPaymentRules.centsOf(amount)
      : MoneyInput.cents(amountText!);
  String? get amountError => amountCents == null
      ? MoneyInput.error
      : amountCents! <= 0
      ? 'Payment amount must be greater than zero.'
      : null;
  final IspPaymentMethod method;

  /// One logical attempt = one key. Reused verbatim when the user retries
  /// an unchanged form (so a retry of an attempt that already landed
  /// resolves as a replayed success, never a second collection) and
  /// regenerated whenever any field changes.
  final String idempotencyKey;

  /// Optional reference — the current contract has no required-reference
  /// rule, so it is stored only when supplied.
  final String? transactionId;

  /// Collection date/time; defaults to now inside the RPC.
  final DateTime? paidAt;

  String get _reference => (transactionId ?? '').trim();

  RecordPaymentRequest sanitized() => RecordPaymentRequest(
    invoiceId: invoiceId.trim(),
    customerId: customerId.trim(),
    amount: amount,
    amountText: amountText,
    method: method,
    idempotencyKey: idempotencyKey.trim(),
    transactionId: _reference.isEmpty ? null : _reference,
    paidAt: paidAt,
  );
}

/// The one place that decides whether the Record Payment action may be
/// SHOWN. It mirrors — never replaces — the service's data-layer guard
/// (`_adminGuard(permission: 'payments.create')` + the `payments` feature):
/// hiding the button is UI convenience, not the security boundary.
abstract final class RecordPaymentAccess {
  static const String permission = 'payments.create';

  static bool canRecord(UserContext? context) {
    if (context == null || !context.isResolved) return false;
    if (context.role != AppRole.ispAdmin &&
        context.role != AppRole.ispEmployee) {
      return false;
    }
    if (!context.hasTenant) return false;
    // Staff need the explicit grant; owners are admitted by role — the
    // same rule RouteGuard applies to navigation permissions.
    if (context.role.requiresExplicitPermission && !context.can(permission)) {
      return false;
    }
    return context.hasFeature('payments');
  }
}
