import 'package:firebase_core/firebase_core.dart';

/// Deployment target of a build. Every endpoint is classified before use so a
/// local/debug build cannot silently talk to a production host.
enum AppEnvironment {
  local,
  staging,
  production;

  static AppEnvironment parse(String? raw) => switch (raw
      ?.trim()
      .toLowerCase()) {
    'local' || 'dev' || 'development' => AppEnvironment.local,
    'staging' || 'stage' => AppEnvironment.staging,
    'production' || 'prod' => AppEnvironment.production,
    null || '' => AppEnvironment.production,
    _ => throw AppConfigError('APP_ENV must be local, staging or production.'),
  };
}

class AppConfigError implements Exception {
  const AppConfigError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// All compile-time configuration in one place.
///
/// * `SUPABASE_URL` / `SUPABASE_PUBLISHABLE_KEY` keep their existing names so
///   current launch commands continue to work.
/// * `API_BASE_URL` is the VPS backend (device registration, payment
///   initiation). It is optional: features that need it fail closed with an
///   explicit "not configured" state instead of inventing an endpoint.
/// * Auth and storage URLs default to the Supabase origin; they are exposed
///   separately so the VPS compatibility services can be repointed without
///   touching call sites.
class AppConfig {
  const AppConfig({
    required this.environment,
    required this.supabaseUrl,
    required this.publishableKey,
    this.apiBaseUrl,
    this.portalBaseUrl,
    this.authBaseUrl,
    this.storageBaseUrl,
    this.deepLinkScheme = 'myisp',
    this.firebaseOptions,
    this.allowProductionEndpoints = false,
  });

  final AppEnvironment environment;
  final Uri supabaseUrl;
  final String publishableKey;
  final Uri? apiBaseUrl;

  /// Portal origin that serves the mobile-number sign-in API
  /// (/api/app/login/*). Falls back to [apiBaseUrl] when not set.
  final Uri? portalBaseUrl;
  final Uri? authBaseUrl;
  final Uri? storageBaseUrl;
  final String deepLinkScheme;
  final FirebaseOptions? firebaseOptions;

  /// Explicit opt-in used only by release tooling that must point a local
  /// verification build at a non-loopback host. It never weakens key checks.
  final bool allowProductionEndpoints;

  bool get isProduction => environment == AppEnvironment.production;
  bool get isLocal => environment == AppEnvironment.local;

  /// Whether FCM can be initialised in this build. Credentials are supplied by
  /// provisioning; their absence is a BLOCKED external dependency, not an
  /// invitation to embed placeholders.
  bool get hasFirebaseOptions => firebaseOptions != null;

  /// Whether the VPS backend base URL is configured. Without it, device
  /// registration and payment initiation report "unavailable".
  bool get hasBackend => apiBaseUrl != null;

  Uri get authBase => authBaseUrl ?? supabaseUrl.replace(path: '/auth/v1');
  Uri get storageBase =>
      storageBaseUrl ?? supabaseUrl.replace(path: '/storage/v1');

  factory AppConfig.fromDartDefines() {
    const rawEnvironment = String.fromEnvironment('APP_ENV');
    const supabaseUrl = String.fromEnvironment('SUPABASE_URL');
    const publishableKey = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');
    const apiBaseUrl = String.fromEnvironment('API_BASE_URL');
    const portalBaseUrl = String.fromEnvironment('PORTAL_BASE_URL');
    const authBaseUrl = String.fromEnvironment('AUTH_BASE_URL');
    const storageBaseUrl = String.fromEnvironment('STORAGE_BASE_URL');
    const deepLinkScheme = String.fromEnvironment(
      'DEEP_LINK_SCHEME',
      defaultValue: 'myisp',
    );
    const allowProduction = bool.fromEnvironment('ALLOW_PRODUCTION_ENDPOINTS');
    const firebaseApiKey = String.fromEnvironment('FIREBASE_API_KEY');
    const firebaseAppId = String.fromEnvironment('FIREBASE_APP_ID');
    const firebaseSender = String.fromEnvironment(
      'FIREBASE_MESSAGING_SENDER_ID',
    );
    const firebaseProject = String.fromEnvironment('FIREBASE_PROJECT_ID');
    const firebaseBucket = String.fromEnvironment('FIREBASE_STORAGE_BUCKET');
    final firebaseReady =
        firebaseApiKey.isNotEmpty &&
        firebaseAppId.isNotEmpty &&
        firebaseSender.isNotEmpty &&
        firebaseProject.isNotEmpty;
    return AppConfig.parse(
      environment: rawEnvironment,
      supabaseUrl: supabaseUrl,
      publishableKey: publishableKey,
      apiBaseUrl: apiBaseUrl,
      portalBaseUrl: portalBaseUrl,
      authBaseUrl: authBaseUrl,
      storageBaseUrl: storageBaseUrl,
      deepLinkScheme: deepLinkScheme,
      allowProductionEndpoints: allowProduction,
      firebaseOptions: firebaseReady
          ? FirebaseOptions(
              apiKey: firebaseApiKey,
              appId: firebaseAppId,
              messagingSenderId: firebaseSender,
              projectId: firebaseProject,
              storageBucket: firebaseBucket.isEmpty ? null : firebaseBucket,
            )
          : null,
    );
  }

  /// Pure parser used by [fromDartDefines] and tests.
  factory AppConfig.parse({
    required String environment,
    required String supabaseUrl,
    required String publishableKey,
    String apiBaseUrl = '',
    String portalBaseUrl = '',
    String authBaseUrl = '',
    String storageBaseUrl = '',
    String deepLinkScheme = 'myisp',
    bool allowProductionEndpoints = false,
    FirebaseOptions? firebaseOptions,
  }) {
    final env = AppEnvironment.parse(environment);
    if (supabaseUrl.trim().isEmpty || publishableKey.trim().isEmpty) {
      throw const AppConfigError(
        'App configuration is missing. Contact your ISP.',
      );
    }
    final supabase = _parseEndpoint('SUPABASE_URL', supabaseUrl, env);
    final key = publishableKey.trim();
    // A service-role/secret key must never ship in a client build. Publishable
    // keys (new format) and legacy anon JWTs are the only accepted classes.
    if (_looksSecret(key)) {
      throw const AppConfigError(
        'The configured client key is not a publishable key.',
      );
    }
    if (!key.startsWith('sb_publishable_') && !key.startsWith('eyJ')) {
      throw const AppConfigError(
        'SUPABASE_PUBLISHABLE_KEY must be a publishable or anon key.',
      );
    }
    final api = apiBaseUrl.trim().isEmpty
        ? null
        : _parseEndpoint('API_BASE_URL', apiBaseUrl, env);
    final portal = portalBaseUrl.trim().isEmpty
        ? null
        : _parseEndpoint('PORTAL_BASE_URL', portalBaseUrl, env);
    final auth = authBaseUrl.trim().isEmpty
        ? null
        : _parseEndpoint('AUTH_BASE_URL', authBaseUrl, env);
    final storage = storageBaseUrl.trim().isEmpty
        ? null
        : _parseEndpoint('STORAGE_BASE_URL', storageBaseUrl, env);
    final scheme = deepLinkScheme.trim().toLowerCase();
    const reservedSchemes = {
      'http',
      'https',
      'file',
      'content',
      'mailto',
      'tel',
      'sms',
      'intent',
      'ftp',
    };
    if (!RegExp(r'^[a-z][a-z0-9+.-]{2,31}$').hasMatch(scheme) ||
        reservedSchemes.contains(scheme)) {
      throw const AppConfigError('DEEP_LINK_SCHEME is not a valid scheme.');
    }
    // Local builds may only reach loopback. Anything else must be classified
    // explicitly as staging/production (or opt in for release verification).
    if (env == AppEnvironment.local &&
        !allowProductionEndpoints &&
        (!_isLoopback(supabase) ||
            (api != null && !_isLoopback(api)) ||
            (portal != null && !_isLoopback(portal)) ||
            (auth != null && !_isLoopback(auth)) ||
            (storage != null && !_isLoopback(storage)))) {
      throw const AppConfigError(
        'APP_ENV=local only permits loopback endpoints. '
        'Use APP_ENV=staging or production for this host.',
      );
    }
    return AppConfig(
      environment: env,
      supabaseUrl: supabase,
      publishableKey: key,
      apiBaseUrl: api,
      portalBaseUrl: portal,
      authBaseUrl: auth,
      storageBaseUrl: storage,
      deepLinkScheme: scheme,
      firebaseOptions: firebaseOptions,
      allowProductionEndpoints: allowProductionEndpoints,
    );
  }

  static Uri _parseEndpoint(
    String name,
    String raw,
    AppEnvironment environment,
  ) {
    final uri = Uri.tryParse(raw.trim());
    final loopback = uri != null && _isLoopback(uri);
    final allowedScheme =
        uri != null &&
        (uri.scheme == 'https' ||
            (uri.scheme == 'http' &&
                loopback &&
                environment != AppEnvironment.production));
    if (uri == null ||
        !allowedScheme ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasFragment) {
      throw AppConfigError(
        '$name must be an https URL without credentials or fragment.',
      );
    }
    if (uri.hasQuery) {
      throw AppConfigError('$name must not contain a query string.');
    }
    return uri.replace(path: uri.path == '/' ? '' : uri.path);
  }

  static bool _isLoopback(Uri uri) =>
      uri.host == 'localhost' ||
      uri.host == '127.0.0.1' ||
      uri.host == '::1' ||
      uri.host.endsWith('.localhost');

  /// Rejects JWTs whose payload names a service/secret role, plus obvious
  /// secret-key prefixes. Publishable keys are public by design.
  static bool _looksSecret(String key) {
    final lower = key.toLowerCase();
    if (lower.contains('service_role') ||
        lower.contains('service-role') ||
        lower.startsWith('sbp_') ||
        lower.startsWith('sb_secret_')) {
      return true;
    }
    if (!key.startsWith('eyJ')) return false;
    final parts = key.split('.');
    if (parts.length < 2) return false;
    try {
      final payload = parts[1].replaceAll('-', '+').replaceAll('_', '/');
      final padded = payload.padRight(
        payload.length + (4 - payload.length % 4) % 4,
        '=',
      );
      final decoded = String.fromCharCodes(_base64Decode(padded));
      final lowerPayload = decoded.toLowerCase();
      return lowerPayload.contains('"role":"service_role"') ||
          lowerPayload.contains('"role": "service_role"');
    } catch (_) {
      return false;
    }
  }

  static List<int> _base64Decode(String input) {
    const alphabet =
        'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
    final output = <int>[];
    var buffer = 0;
    var bits = 0;
    for (final rune in input.codeUnits) {
      if (rune == 61 /* = */ ) break;
      final value = alphabet.indexOf(String.fromCharCode(rune));
      if (value < 0) continue;
      buffer = (buffer << 6) | value;
      bits += 6;
      if (bits >= 8) {
        bits -= 8;
        output.add((buffer >> bits) & 0xff);
      }
    }
    return output;
  }
}
