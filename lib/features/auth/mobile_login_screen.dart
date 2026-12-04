import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/services/app_state.dart';
import '../../core/widgets/async_panel.dart';
import '../../core/widgets/components.dart';

/// Sign in with a mobile number only. The number alone tells the server
/// whether the person is a super admin, ISP admin/staff or a customer, and
/// which ISP they belong to; an SMS code proves they hold the number.
class MobileLoginScreen extends StatefulWidget {
  const MobileLoginScreen({super.key});
  @override
  State<MobileLoginScreen> createState() => _MobileLoginScreenState();
}

class _MobileLoginScreenState extends State<MobileLoginScreen> {
  static const _resendSeconds = 60;
  final form = GlobalKey<FormState>();
  final phone = TextEditingController();
  final code = TextEditingController();
  bool codeSent = false;
  int cooldown = 0;
  Timer? timer;

  @override
  void dispose() {
    timer?.cancel();
    phone.dispose();
    code.dispose();
    super.dispose();
  }

  void _startCooldown() {
    timer?.cancel();
    setState(() {
      codeSent = true;
      cooldown = _resendSeconds;
    });
    timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      setState(() => cooldown = cooldown > 0 ? cooldown - 1 : 0);
      if (cooldown == 0) t.cancel();
    });
  }

  String? _validatePhone(String? v) {
    final digits = (v ?? '').replaceAll(RegExp(r'[^0-9]'), '');
    final ok =
        RegExp(r'^01[3-9][0-9]{8}$').hasMatch(digits) ||
        RegExp(r'^8801[3-9][0-9]{8}$').hasMatch(digits);
    return ok ? null : 'Enter an 11-digit mobile number (01XXXXXXXXX)';
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final logo = state.branding.logo;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Form(
              key: form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (logo != null)
                    Image.network(
                      logo,
                      height: 100,
                      errorBuilder: (_, e, st) =>
                          const Icon(Icons.wifi, size: 80),
                    )
                  else
                    const Icon(Icons.wifi, size: 80),
                  const SizedBox(height: 12),
                  Text(
                    state.branding.name,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 28),
                  Text(
                    codeSent ? 'Enter the code' : 'Sign in with your mobile',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    codeSent
                        ? 'We sent a 6-digit code to ${phone.text.trim()}.'
                        : 'Enter your registered mobile number. '
                              'We will send you a code by SMS.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: AppColors.muted),
                  ),
                  const SizedBox(height: 22),
                  TextFormField(
                    controller: phone,
                    enabled: !codeSent,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(
                      labelText: 'Mobile number',
                      hintText: '01XXXXXXXXX',
                      prefixIcon: Icon(Icons.phone_outlined),
                    ),
                    validator: _validatePhone,
                  ),
                  const SizedBox(height: 14),
                  if (!codeSent)
                    RemoteActionButton(
                      'Send code',
                      validate: () => form.currentState!.validate(),
                      action: () => state.requestLoginOtp(phone.text.trim()),
                      onSuccess: _startCooldown,
                    )
                  else ...[
                    TextFormField(
                      controller: code,
                      keyboardType: TextInputType.number,
                      maxLength: 6,
                      decoration: const InputDecoration(
                        labelText: '6-digit code',
                        prefixIcon: Icon(Icons.sms_outlined),
                        counterText: '',
                      ),
                      validator: (v) =>
                          RegExp(r'^[0-9]{6}$').hasMatch((v ?? '').trim())
                          ? null
                          : 'Enter the 6-digit code',
                    ),
                    const SizedBox(height: 14),
                    RemoteActionButton(
                      'Verify and sign in',
                      validate: () => form.currentState!.validate(),
                      action: () => state.authenticateWithOtp(
                        phone.text.trim(),
                        code.text.trim(),
                      ),
                    ),
                    const SizedBox(height: 6),
                    TextButton(
                      onPressed: cooldown > 0
                          ? null
                          : () async {
                              final messenger = ScaffoldMessenger.of(context);
                              try {
                                await state.requestLoginOtp(phone.text.trim());
                                _startCooldown();
                              } catch (_) {
                                messenger.showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'Could not send the code. Try again shortly.',
                                    ),
                                  ),
                                );
                              }
                            },
                      child: Text(
                        cooldown > 0
                            ? 'Resend code in ${cooldown}s'
                            : 'Resend code',
                      ),
                    ),
                    TextButton(
                      onPressed: () {
                        timer?.cancel();
                        code.clear();
                        setState(() {
                          codeSent = false;
                          cooldown = 0;
                        });
                      },
                      child: const Text('Use a different number'),
                    ),
                  ],
                  const SizedBox(height: 8),
                  const Text(
                    'If the number is registered, the code arrives within a minute.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 11, color: AppColors.muted),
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
