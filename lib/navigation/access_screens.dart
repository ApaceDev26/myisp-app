import 'package:flutter/material.dart';

import '../core/localization/app_strings.dart';
import '../core/services/app_state.dart';
import '../core/widgets/components.dart';
import 'route_guard.dart';

/// Denied state body. Safe inside a shell body or as its own screen; shows
/// only the guard's user-facing message — never raw backend errors.
class AccessDeniedContent extends StatelessWidget {
  const AccessDeniedContent({
    super.key,
    required this.decision,
    this.showHeader = true,
  });

  final RouteDecision decision;

  /// The standalone [AccessDeniedScreen] already titles itself in its app bar.
  final bool showHeader;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.all(18),
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: InfoCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Icon(Icons.lock_outline, size: 40, color: AppColors.muted),
              if (showHeader) ...[
                const SizedBox(height: 14),
                Text(
                  AppStrings.text(context, 'Access Denied'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ],
              const SizedBox(height: 8),
              Text(
                AppStrings.text(context, decision.message),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              if (Navigator.of(context).canPop())
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(AppStrings.text(context, 'Go back')),
                ),
              PrimaryButton(
                AppStrings.text(context, 'Sign out'),
                onPressed: () => AppScope.of(context).logout(),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Full-screen Access Denied route (direct navigation denied by the guard).
class AccessDeniedScreen extends StatelessWidget {
  const AccessDeniedScreen({super.key, required this.decision});

  final RouteDecision decision;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(AppStrings.text(context, 'Access Denied'))),
    body: AccessDeniedContent(decision: decision, showHeader: false),
  );
}

/// Shown when the signed-in account cannot be resolved into a safe context:
/// missing tenant, unsupported/unknown role or incomplete backend role
/// configuration. Never grants customer or admin access, never exposes raw
/// backend errors, and always offers a safe way out.
class ContextUnresolvedScreen extends StatelessWidget {
  const ContextUnresolvedScreen({super.key, this.reason});

  /// The fail-closed [UserContext.unresolvedReason] when one exists.
  final String? reason;

  String get _message => switch (reason) {
    'missing_tenant' =>
      'Your account is not linked to an ISP yet. Select your ISP or contact '
          'them to finish signing in.',
    'missing_customer_profile' =>
      'Your customer profile is not ready yet. Contact your ISP to finish '
          'setting up your account.',
    'missing_user_id' =>
      'Your session could not be verified. Please sign out and sign in again.',
    _ =>
      'Your account is not configured for this app yet. Contact your ISP to '
          'finish setup.',
  };

  @override
  Widget build(BuildContext context) {
    final canPop = Navigator.of(context).canPop();
    return Scaffold(
      appBar: AppBar(
        title: Text(AppStrings.text(context, 'Account Not Configured')),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(18),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: InfoCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Icon(
                    Icons.account_circle_outlined,
                    size: 44,
                    color: AppColors.muted,
                  ),
                  const SizedBox(height: 14),
                  Text(
                    AppStrings.text(context, _message),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 18),
                  if (canPop)
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: Text(AppStrings.text(context, 'Go back')),
                    ),
                  PrimaryButton(
                    AppStrings.text(context, 'Sign out'),
                    onPressed: () => AppScope.of(context).logout(),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
