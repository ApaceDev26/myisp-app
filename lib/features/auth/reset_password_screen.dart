import 'package:flutter/material.dart';

import '../../core/models/tenant.dart';
import '../../core/services/app_state.dart';
import '../../core/widgets/components.dart';

/// Completion screen for a password-recovery deep link. The link already
/// established a short-lived recovery session; the user chooses the new
/// password here. Nothing is shown until the session is proven by the service.
class ResetPasswordScreen extends StatefulWidget {
  const ResetPasswordScreen({super.key});

  @override
  State<ResetPasswordScreen> createState() => _ResetPasswordScreenState();
}

class _ResetPasswordScreenState extends State<ResetPasswordScreen> {
  final _form = GlobalKey<FormState>();
  final _next = TextEditingController();
  final _confirm = TextEditingController();
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _next.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!(_form.currentState?.validate() ?? false)) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final state = AppScope.of(context);
      await state.service.changePassword('', _next.text);
      await state.completePasswordRecovery();
      if (!mounted) return;
      Navigator.of(context).popUntil((route) => route.isFirst);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = error is PortalFailure
            ? error.message
            : 'The password could not be updated. Request a new link.';
      });
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Set a new password')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          const InfoCard(
            child: Text(
              'Choose a new password for your account. The recovery link can '
              'only be used once.',
            ),
          ),
          InfoCard(
            child: Form(
              key: _form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextFormField(
                    controller: _next,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'New password',
                    ),
                    validator: (value) {
                      final length = (value ?? '').length;
                      return length < 6 || length > 72
                          ? 'Use 6–72 characters (letters, digits or symbols).'
                          : null;
                    },
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _confirm,
                    obscureText: true,
                    decoration: const InputDecoration(
                      labelText: 'Confirm new password',
                    ),
                    validator: (value) =>
                        value != _next.text ? 'Passwords do not match.' : null,
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      _error!,
                      style: const TextStyle(
                        color: AppColors.red,
                        fontSize: 12,
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  PrimaryButton(
                    _saving ? 'Saving…' : 'Update password',
                    onPressed: _saving ? null : _submit,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
