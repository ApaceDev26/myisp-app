import 'package:flutter/material.dart';

import '../../core/widgets/components.dart';
import '../../core/services/app_state.dart';
import '../self_service/request_screens.dart';
import 'mobile_login_screen.dart';
import '../../core/widgets/async_panel.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});
  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final form = GlobalKey<FormState>();
  final identity = TextEditingController();
  final password = TextEditingController();
  bool email = true, hidden = true;
  bool configured = false;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!configured) {
      email = !AppScope.of(context).demoMode;
      configured = true;
    }
  }

  @override
  void dispose() {
    identity.dispose();
    password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => !AppScope.of(context).demoMode
      ? const MobileLoginScreen()
      : _demoBuild(context);

  Widget _demoBuild(BuildContext context) => Scaffold(
    body: SafeArea(
      child: SingleChildScrollView(
        child: Column(
          children: [
            const SizedBox(height: 24),
            if (AppScope.of(context).branding.logo != null)
              Image.network(
                AppScope.of(context).branding.logo!,
                height: 110,
                errorBuilder: (_, e, st) => const Icon(Icons.wifi, size: 80),
              ),
            Text(
              AppScope.of(context).branding.name,
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            if (AppScope.of(context).tenantSession != null)
              TextButton(
                onPressed: AppScope.of(context).changeIsp,
                child: const Text('Change ISP'),
              ),
            const SizedBox(height: 12),
            const Text(
              'A Better',
              style: TextStyle(fontSize: 30, fontWeight: FontWeight.w800),
            ),
            const Text(
              'Connected You',
              style: TextStyle(
                fontSize: 30,
                fontWeight: FontWeight.w800,
                color: AppColors.blue,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Fast. Reliable. Always with you.',
              style: TextStyle(color: AppColors.muted),
            ),
            const SizedBox(height: 12),
            const _ConnectionArt(),
            Container(
              padding: const EdgeInsets.all(22),
              decoration: const BoxDecoration(
                color: AppColors.white,
                borderRadius: BorderRadius.vertical(top: Radius.circular(30)),
              ),
              child: Form(
                key: form,
                child: Column(
                  children: [
                    if (AppScope.of(context).demoMode)
                      SegmentedButton<bool>(
                        segments: const [
                          ButtonSegment(value: false, label: Text('Phone')),
                          ButtonSegment(value: true, label: Text('Email')),
                        ],
                        selected: {email},
                        onSelectionChanged: (s) => setState(() {
                          email = s.first;
                          identity.clear();
                        }),
                      ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: identity,
                      keyboardType: email
                          ? TextInputType.emailAddress
                          : TextInputType.phone,
                      decoration: InputDecoration(
                        labelText: email ? 'Email address' : 'Phone number',
                        prefixIcon: Icon(
                          email ? Icons.mail_outline : Icons.phone_outlined,
                        ),
                      ),
                      validator: (v) {
                        final value = v?.trim() ?? '';
                        if (email) {
                          return RegExp(r'^[^@ ]+@[^@ ]+\.[^@ ]+$')
                                  .hasMatch(value)
                              ? null
                              : 'Enter a valid email';
                        }
                        return value.replaceAll(RegExp(r'[^0-9]'), '').length >=
                                10
                            ? null
                            : 'Enter a valid phone number';
                      },
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: password,
                      obscureText: hidden,
                      decoration: InputDecoration(
                        labelText: 'Password',
                        prefixIcon: const Icon(Icons.lock_outline),
                        suffixIcon: IconButton(
                          tooltip: hidden ? 'Show password' : 'Hide password',
                          onPressed: () => setState(() => hidden = !hidden),
                          icon: Icon(
                            hidden
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined,
                          ),
                        ),
                      ),
                      validator: (v) => (v?.length ?? 0) >= 6
                          ? null
                          : 'Use at least 6 characters',
                    ),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton(
                        onPressed: () =>
                            openPage(context, const AuthHelpScreen()),
                        child: const Text('Forgot password?'),
                      ),
                    ),
                    if (!AppScope.of(context).demoMode)
                      RemoteActionButton(
                        'Sign In',
                        validate: () => form.currentState!.validate(),
                        action: () => AppScope.of(context)
                            .authenticate(identity.text.trim(), password.text),
                      )
                    else
                      PrimaryButton(
                        'Sign In  →',
                        onPressed: () {
                          if (form.currentState!.validate()) {
                            AppScope.of(context).signIn();
                          }
                        },
                      ),
                    const SizedBox(height: 8),
                    const Text(
                      'Sign in with your account • service availability '
                      'depends on your ISP',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 11, color: AppColors.muted),
                    ),
                    TextButton(
                      onPressed: () =>
                          openPage(context, const NewConnectionScreen()),
                      child: const Text('New to My ISP?  Create an account'),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _ConnectionArt extends StatelessWidget {
  const _ConnectionArt();
  @override
  Widget build(BuildContext context) => Container(
    height: 170,
    width: double.infinity,
    decoration: BoxDecoration(
      gradient: LinearGradient(
        colors: [AppColors.background, AppColors.cyan.withValues(alpha: .16)],
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
      ),
    ),
    child: const Stack(
      alignment: Alignment.center,
      children: [
        Positioned(
          left: 25,
          bottom: 0,
          child: Icon(
            Icons.location_city_rounded,
            size: 115,
            color: Color(0xFFBCD9FF),
          ),
        ),
        Positioned(
          right: 20,
          bottom: 0,
          child: Icon(Icons.park_rounded, size: 90, color: Color(0xFF62C8DD)),
        ),
        Positioned(
          top: 0,
          child: Icon(Icons.wifi_rounded, size: 96, color: AppColors.cyan),
        ),
        Positioned(
          bottom: 0,
          child: Icon(Icons.home_rounded, size: 104, color: AppColors.blue),
        ),
      ],
    ),
  );
}

class AuthHelpScreen extends StatefulWidget {
  const AuthHelpScreen({super.key, this.create = false});
  final bool create;
  @override
  State<AuthHelpScreen> createState() => _AuthHelpScreenState();
}

class _AuthHelpScreenState extends State<AuthHelpScreen> {
  String contact = "";
  final form = GlobalKey<FormState>();
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.create ? 'Create account' : 'Reset password'),
    ),
    body: PageBody(
      children: [
        InfoCard(
          child: Form(
            key: form,
            child: Column(
              children: [
                Text(
                  widget.create
                      ? 'Let’s get you connected'
                      : 'Find your My ISP account',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 20),
                if (widget.create) ...[
                  TextFormField(
                    decoration: const InputDecoration(labelText: 'Full name'),
                    validator: (v) => v == null || v.trim().isEmpty
                        ? 'Enter your name'
                        : null,
                  ),
                  const SizedBox(height: 12),
                ],
                TextFormField(
                  onChanged: (v) => contact = v,
                  decoration: const InputDecoration(
                    labelText: 'Phone or email',
                  ),
                  validator: (v) => v == null || v.trim().length < 6
                      ? 'Enter your contact details'
                      : null,
                ),
                const SizedBox(height: 18),
                if (!AppScope.of(context).demoMode)
                  RemoteActionButton(
                    'Request reset',
                    validate: () => form.currentState!.validate(),
                    action: () =>
                        AppScope.of(context).service
                            .resetPassword(contact.trim()),
                  )
                else
                  PrimaryButton(
                    widget.create ? 'Request connection' : 'Request reset',
                    onPressed: () {
                      if (form.currentState!.validate()) {
                        demoNotice(
                          context,
                          'Preview only',
                          'This form is ready for backend integration. No account was created and no message was sent.',
                        );
                      }
                    },
                  ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}
