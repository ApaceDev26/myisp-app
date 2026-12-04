import 'package:apace_isp/core/services/auth/auth_link.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const parser = AuthLinkParser(scheme: 'myisp');

  test('recovery links parse fragment tokens without exposing them', () {
    final link = parser.parse(
      Uri.parse(
        'myisp://auth/recovery#access_token=secret-token&refresh_token=r&'
        'expires_in=3600&type=recovery&redirect=reset-password',
      ),
    );
    expect(link, isNotNull);
    expect(link!.kind, AuthLinkKind.recovery);
    expect(link.redirect, 'reset-password');
    expect(link.isUsable, isTrue);
    expect(link.toString(), isNot(contains('secret-token')));
  });

  test('token-hash invites and confirmations are accepted', () {
    final invite = parser.parse(
      Uri.parse('myisp://auth/invite?token_hash=abc&type=invite'),
    );
    expect(invite!.kind, AuthLinkKind.invite);
    expect(invite.tokenHash, 'abc');
    expect(invite.redirect, 'profile');

    final confirm = parser.parse(
      Uri.parse('myisp://auth/confirm?token_hash=def&type=signup'),
    );
    expect(confirm!.kind, AuthLinkKind.confirmation);
  });

  test('external and malformed links are rejected', () {
    expect(parser.parse(Uri.parse('https://auth/recovery?code=x')), isNull);
    expect(parser.parse(Uri.parse('otherapp://auth/recovery')), isNull);
    expect(parser.parse(Uri.parse('myisp://evil/recovery')), isNull);
    expect(parser.parse(Uri.parse('myisp://auth/recovery/extra')), isNull);
    expect(parser.parse(Uri.parse('myisp://auth/unknown')), isNull);
  });

  test('redirect targets are allowlisted, never followed externally', () {
    final link = parser.parse(
      Uri.parse('myisp://auth/recovery?redirect=https://evil.example'),
    );
    expect(link!.redirect, 'reset-password');
    final invite = parser.parse(
      Uri.parse('myisp://auth/invite?redirect=https://evil.example'),
    );
    expect(invite!.redirect, 'profile');
  });

  test('expired and errored links are unusable', () {
    final expired = parser.parse(
      Uri.parse('myisp://auth/recovery?expires_at=1000000000&token_hash=abc'),
    );
    expect(expired!.expired, isTrue);
    expect(expired.isUsable, isFalse);

    final failed = parser.parse(
      Uri.parse('myisp://auth/recovery?error=access_denied'),
    );
    expect(failed!.error, isNotNull);
    expect(failed.isUsable, isFalse);
  });
}
