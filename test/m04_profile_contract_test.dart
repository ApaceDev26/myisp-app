import 'package:apace_isp/core/services/profile_contract.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('name and phone match the server limits', () {
    expect(profileNameError(''), 'Enter your name.');
    expect(profileNameError('   '), 'Enter your name.');
    expect(profileNameError('A' * 201), contains('200'));
    expect(profileNameError('Valid Name'), isNull);
    expect(profilePhoneError(''), 'Enter your phone number.');
    expect(profilePhoneError('1' * 51), contains('50'));
    expect(profilePhoneError('01700000000'), isNull);
  });

  test('email is optional but must be valid when present', () {
    expect(profileEmailError(''), isNull);
    expect(profileEmailError('   '), isNull);
    expect(profileEmailError('not-an-email'), 'Enter a valid email.');
    expect(profileEmailError('user@example.test'), isNull);
    expect(profileEmailError('', optional: false), isNotNull);
  });

  test('address has the same 500 character bound as the RPC', () {
    expect(profileAddressError(''), isNull);
    expect(profileAddressError('A' * 501), contains('500'));
    expect(profileAddressError('House 1, Dhaka'), isNull);
  });
}
