/// Deep-link parsing and redirect validation for authentication callbacks.
///
/// Supports the two secure Supabase callback shapes:
///  * implicit/PKCE recovery: `myisp://auth/recovery#access_token=…`
///  * token-hash recovery/invite: `myisp://auth/recovery?token_hash=…&type=recovery`
///
/// Only the app scheme and the `auth` host are accepted. The raw URI is kept
/// in memory for the SDK exchange and is never logged or displayed.
library;

enum AuthLinkKind { recovery, invite, confirmation, unknown }

enum AuthLinkResult { recovered, signedIn, expired, invalid, unsupported }

/// Internal destinations only. An external `redirect` is ignored, never
/// followed, so a crafted link cannot bounce the user to another origin.
const authRedirectAllowlist = {
  'reset-password',
  'profile',
  'home',
  'notifications',
};

class AuthLink {
  const AuthLink({
    required this.kind,
    required this.callbackUri,
    required this.redirect,
    this.tokenHash,
    this.error,
    this.expired = false,
  });

  final AuthLinkKind kind;
  final Uri callbackUri;
  final String redirect;
  final String? tokenHash;
  final String? error;
  final bool expired;

  bool get isUsable =>
      !expired && error == null && kind != AuthLinkKind.unknown;

  @override
  String toString() => 'AuthLink(${kind.name}, usable: $isUsable)';
}

class AuthLinkParser {
  const AuthLinkParser({required this.scheme});

  final String scheme;

  /// Returns null when the URI belongs to another app or is not a valid auth
  /// callback (external http links, wrong host, malformed path).
  AuthLink? parse(Uri uri) {
    if (uri.scheme.toLowerCase() != scheme.toLowerCase()) return null;
    if (uri.host.toLowerCase() != 'auth') return null;
    final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    if (segments.length != 1) return null;
    final kind = switch (segments.single.toLowerCase()) {
      'recovery' || 'reset-password' => AuthLinkKind.recovery,
      'invite' => AuthLinkKind.invite,
      'confirm' || 'confirmation' => AuthLinkKind.confirmation,
      _ => null,
    };
    if (kind == null) return null;
    final params = <String, String>{
      ...uri.queryParameters,
      ..._fragmentParameters(uri),
    };
    final error = params['error_description'] ?? params['error'];
    final redirectRaw = (params['redirect'] ?? '').trim();
    final redirect = authRedirectAllowlist.contains(redirectRaw)
        ? redirectRaw
        : (kind == AuthLinkKind.recovery ? 'reset-password' : 'profile');
    final tokenHash = (params['token_hash'] ?? '').trim();
    final expiresRaw = params['expires_at'] ?? params['expires_in'];
    var expired = false;
    final expiresAt = int.tryParse(expiresRaw ?? '');
    if (expiresAt != null && params.containsKey('expires_at')) {
      final instant = DateTime.fromMillisecondsSinceEpoch(
        expiresAt * 1000,
        isUtc: true,
      );
      expired = instant.isBefore(DateTime.now().toUtc());
    }
    return AuthLink(
      kind: kind,
      callbackUri: uri,
      redirect: redirect,
      tokenHash: tokenHash.isEmpty ? null : tokenHash,
      error: error == null || error.trim().isEmpty ? null : 'callback_error',
      expired: expired,
    );
  }

  static Map<String, String> _fragmentParameters(Uri uri) {
    final fragment = uri.fragment;
    if (fragment.isEmpty) return const {};
    return Uri.splitQueryString(fragment);
  }
}

/// Implemented by the Supabase-backed service. Kept separate from
/// `PortalService` so test doubles and demo mode cannot claim link support.
abstract interface class AuthLinkConsumer {
  Future<AuthLinkResult> completeAuthLink(AuthLink link);
}
