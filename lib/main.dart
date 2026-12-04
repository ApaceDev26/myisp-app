import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/config/app_config.dart';
import 'core/models/user_context.dart';
import 'core/theme/app_theme.dart';
import 'core/mock/mock_repository.dart';
import 'core/services/snapshot_repository.dart';
import 'core/services/portal_service.dart';
import 'core/services/push/device_token_api.dart';
import 'core/services/push/firebase_push_messaging.dart';
import 'core/services/push/push_coordinator.dart';
import 'core/services/push/push_messaging.dart';
import 'core/services/push/push_payload.dart';
import 'core/services/auth/auth_link.dart';
import 'core/services/supabase_portal_service.dart';
import 'core/services/app_state.dart';
import 'features/auth/login_screen.dart';
import 'features/auth/discovery_screen.dart';
import 'features/auth/reset_password_screen.dart';
import 'features/notifications/tenant_notifications_screen.dart';
import 'features/self_service/portal_screens.dart';
import 'navigation/landing.dart';

final navigatorKey = GlobalKey<NavigatorState>();
final messengerKey = GlobalKey<ScaffoldMessengerState>();

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  const demoMode = bool.fromEnvironment('DEMO_MODE');
  if (demoMode) {
    runApp(const ApaceApp(demoMode: true));
    return;
  }

  late final AppConfig config;
  try {
    config = AppConfig.fromDartDefines();
  } on AppConfigError catch (error) {
    runApp(_ConfigErrorApp(message: error.message));
    return;
  }

  await Supabase.initialize(
    url: config.supabaseUrl.toString(),
    publishableKey: config.publishableKey,
    authOptions: const FlutterAuthClientOptions(
      // Deep links are validated by AuthLinkParser before the SDK sees them;
      // implicit flow is required for mobile recovery links delivered by
      // email (the PKCE verifier is not present on a cold start).
      authFlowType: AuthFlowType.implicit,
      detectSessionInUri: false,
    ),
  );

  final firebase = FirebasePushMessaging(
    options: config.firebaseOptions,
    backgroundHandler: firebaseBackgroundMessageHandler,
  );
  final firebaseReady = await firebase.initialize();
  final pushMessaging = firebaseReady
      ? firebase
      : const UnavailablePushMessaging();
  final portal = SupabasePortalService(
    Supabase.instance.client,
    apiBaseUrl: config.apiBaseUrl,
    portalBaseUrl: config.portalBaseUrl ?? config.apiBaseUrl,
  );
  final deviceApi = config.apiBaseUrl == null
      ? null
      : DeviceTokenApi(
          baseUrl: config.apiBaseUrl!,
          accessToken: portal.accessToken,
        );
  final push = PushCoordinator(messaging: pushMessaging, deviceApi: deviceApi);
  runApp(
    ApaceApp(
      service: portal,
      config: config,
      push: push,
      pushMessagingReady: firebaseReady,
    ),
  );
}

class ApaceApp extends StatefulWidget {
  const ApaceApp({
    super.key,
    this.demoMode = const bool.fromEnvironment('DEMO_MODE'),
    this.service,
    this.push,
    this.config,
    this.pushMessagingReady = false,
  });
  final bool demoMode;
  final PortalService? service;
  final PushCoordinator? push;
  final AppConfig? config;
  final bool pushMessagingReady;

  @override
  State<ApaceApp> createState() => _ApaceAppState();
}

class _ApaceAppState extends State<ApaceApp> {
  late final state = AppState(
    widget.demoMode ? MockRepository() : SnapshotRepository(),
    demoMode: widget.demoMode,
    service: widget.service,
    push: widget.push,
  );
  StreamSubscription<Uri>? _linkSub;
  StreamSubscription<PushMessage>? _foregroundSub;
  StreamSubscription<PushMessage>? _openedSub;
  final PushDeduplicator _linkDedupe = PushDeduplicator(capacity: 20);
  bool _handlingLink = false;

  @override
  void initState() {
    super.initState();
    state.initialize();
    _listenPush();
    if (!widget.demoMode) _listenLinks();
  }

  Future<void> _listenLinks() async {
    final config = widget.config;
    if (config == null) return;
    final parser = AuthLinkParser(scheme: config.deepLinkScheme);
    final links = AppLinks();
    try {
      final initial = await links.getInitialLink();
      if (initial != null) await _handleUri(parser, initial);
    } catch (_) {
      // No link or platform channel unavailable: normal startup continues.
    }
    _linkSub = links.uriLinkStream.listen((uri) => _handleUri(parser, uri));
  }

  Future<void> _handleUri(AuthLinkParser parser, Uri uri) async {
    final link = parser.parse(uri);
    if (link == null) return;
    if (!_linkDedupe.first(uri.toString())) return;
    if (_handlingLink) return;
    _handlingLink = true;
    try {
      final result = await state.completeAuthLink(link);
      if (!mounted) return;
      switch (result) {
        case AuthLinkResult.recovered:
          await navigatorKey.currentState?.push(
            MaterialPageRoute<void>(
              builder: (_) => const ResetPasswordScreen(),
            ),
          );
        case AuthLinkResult.signedIn:
          break;
        case AuthLinkResult.expired:
          _message('This link has expired. Request a new one.');
        case AuthLinkResult.invalid:
          _message('This link is invalid or has already been used.');
        case AuthLinkResult.unsupported:
          _message('This build cannot complete account links.');
      }
    } finally {
      _handlingLink = false;
    }
  }

  void _listenPush() {
    _foregroundSub = state.push.foregroundMessages.listen((message) {
      final messenger = messengerKey.currentState;
      if (messenger == null) return;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            message.title.isEmpty ? 'New notification' : message.title,
          ),
          action: SnackBarAction(
            label: 'Open',
            onPressed: () => _openPush(message),
          ),
          duration: const Duration(seconds: 5),
        ),
      );
    });
    _openedSub = state.push.openedMessages.listen(_openPush);
  }

  void _openPush(PushMessage message) {
    if (!mounted) return;
    final context = state.userContext;
    if (context == null) return;
    Widget? screen;
    if (context.role == AppRole.customer) {
      screen = const NotificationsScreen();
    } else if (context.role == AppRole.ispAdmin ||
        context.role == AppRole.ispEmployee) {
      screen = const TenantNotificationsScreen();
    }
    if (screen == null) {
      _message('Open the app to view this update.');
      return;
    }
    navigatorKey.currentState?.push(
      MaterialPageRoute<void>(builder: (_) => screen!),
    );
  }

  void _message(String text) {
    messengerKey.currentState?.showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  void dispose() {
    _linkSub?.cancel();
    _foregroundSub?.cancel();
    _openedSub?.cancel();
    state.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AppScope(
    state: state,
    child: ListenableBuilder(
      listenable: state,
      builder: (context, _) => MaterialApp(
        navigatorKey: navigatorKey,
        scaffoldMessengerKey: messengerKey,
        key: ValueKey(
          '${state.signedIn}-${state.tenantSession?.tenant?.reference}',
        ),
        title: state.branding.name,
        debugShowCheckedModeBanner: false,
        theme: appTheme(
          primary: state.branding.color('primary_color', AppColors.blue),
          secondary: state.branding.color('secondary_color', AppColors.navy),
          accent: state.branding.color('accent_color', AppColors.cyan),
        ),
        builder: (context, child) => ColoredBox(
          color: AppColors.background,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 600),
              child: child!,
            ),
          ),
        ),
        home: ListenableBuilder(
          listenable: state,
          builder: (context, _) => state.starting || state.startupError != null
              ? const StartupScreen()
              : state.tenantSession != null &&
                    state.tenantSession!.tenant == null &&
                    !state.signedIn
              ? const LoginScreen()
              : state.tenantSession?.tenant?.available == false
              ? const UnavailableTenantScreen()
              : state.signedIn
              ? resolveLanding(state)
              : const LoginScreen(),
        ),
      ),
    ),
  );
}

class _ConfigErrorApp extends StatelessWidget {
  const _ConfigErrorApp({required this.message});
  final String message;

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    home: Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.settings_ethernet, size: 44),
                const SizedBox(height: 12),
                const Text(
                  'App configuration is missing. Contact your ISP.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.black54),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
