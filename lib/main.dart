import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'core/theme/app_theme.dart';
import 'core/mock/mock_repository.dart';
import 'core/services/snapshot_repository.dart';
import 'core/services/portal_service.dart';
import 'core/services/supabase_portal_service.dart';
import 'core/services/app_state.dart';
import 'features/auth/login_screen.dart';
import 'features/auth/discovery_screen.dart';
import 'navigation/landing.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  const demoMode = bool.fromEnvironment('DEMO_MODE');
  if (demoMode) {
    runApp(const ApaceApp(demoMode: true));
    return;
  }

  const url = String.fromEnvironment('SUPABASE_URL');
  const key = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');
  if (!url.startsWith('https://') || !key.startsWith('sb_publishable_')) {
    runApp(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: Text('App configuration is missing. Contact your ISP.'),
          ),
        ),
      ),
    );
    return;
  }
  await Supabase.initialize(
    url: const String.fromEnvironment('SUPABASE_URL'),
    publishableKey: const String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY'),
  );

  runApp(ApaceApp(service: SupabasePortalService(Supabase.instance.client)));
}

class ApaceApp extends StatefulWidget {
  const ApaceApp({
    super.key,
    this.demoMode = const bool.fromEnvironment('DEMO_MODE'),
    this.service,
  });
  final bool demoMode;
  final PortalService? service;
  @override
  State<ApaceApp> createState() => _ApaceAppState();
}

class _ApaceAppState extends State<ApaceApp> {
  late final state = AppState(
    widget.demoMode ? MockRepository() : SnapshotRepository(),
    demoMode: widget.demoMode,
    service: widget.service,
  );
  @override
  void initState() {
    super.initState();
    state.initialize();
  }

  @override
  void dispose() {
    state.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AppScope(
    state: state,
    child: ListenableBuilder(
      listenable: state,
      builder: (context, _) => MaterialApp(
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
                    state.tenantSession!.tenant == null
              ? const DiscoveryScreen()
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
