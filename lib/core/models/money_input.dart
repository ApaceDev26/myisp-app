/// Exact decimal input for PostgreSQL numeric(12,2) and bigint cents RPCs.
/// No floating point multiplication, rounding, truncation or clamping.
abstract final class MoneyInput {
  static const maxCents = 999999999999;
  static const error =
      'Enter an amount up to 9999999999.99 with at most 2 decimal places.';

  static int? cents(String text, {bool signed = false}) {
    final value = text.trim();
    if (!RegExp(r'^-?[0-9]+(?:\.[0-9]{1,2})?$').hasMatch(value)) {
      return null;
    }
    if (!signed && value.startsWith('-')) return null;
    final parts = value.replaceFirst('-', '').split('.');
    // BigInt prevents overflow even for arbitrarily large submitted digits.
    final whole = BigInt.parse(parts[0]);
    final fraction = parts.length == 1 ? '00' : parts[1].padRight(2, '0');
    var result = whole * BigInt.from(100) + BigInt.parse(fraction);
    if (value.startsWith('-')) result = -result;
    if (result.abs() > BigInt.from(maxCents)) return null;
    return result.toInt();
  }

  static int? fromNumber(num value, {bool signed = false}) =>
      value.isFinite ? cents(value.toString(), signed: signed) : null;

  static String decimal(int cents) {
    final value = cents.abs();
    return '${cents < 0 ? '-' : ''}${value ~/ 100}.'
        '${(value % 100).toString().padLeft(2, '0')}';
  }

  static String? positiveError(String text) {
    final value = cents(text, signed: true);
    if (text.trim().isEmpty || (value != null && value <= 0)) {
      return 'Enter a valid amount.';
    }
    return value == null ? error : null;
  }

  static String positiveDraftError(String text) {
    final value = cents(text, signed: true);
    return value != null && value <= 0
        ? 'Amount must be greater than zero.'
        : error;
  }
}
