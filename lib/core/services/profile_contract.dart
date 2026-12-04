/// Client-side mirror of the narrow profile RPC checks. The database remains
/// authoritative; these rules only avoid a pointless request and give the
/// user the same limits the server enforces.
library;

final _email = RegExp(r'^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$');

String? profileNameError(String value, {int max = 200}) {
  final v = value.trim();
  if (v.isEmpty) return 'Enter your name.';
  if (v.length > max) return 'Use at most $max characters.';
  return null;
}

String? profilePhoneError(String value) {
  final v = value.trim();
  if (v.isEmpty) return 'Enter your phone number.';
  if (v.length > 50) return 'Use at most 50 characters.';
  return null;
}

String? profileEmailError(String value, {bool optional = true}) {
  final v = value.trim();
  if (v.isEmpty) return optional ? null : 'Enter your email address.';
  if (v.length > 320 || !_email.hasMatch(v)) return 'Enter a valid email.';
  return null;
}

String? profileAddressError(String value, {int max = 500}) =>
    value.trim().length > max ? 'Use at most $max characters.' : null;
