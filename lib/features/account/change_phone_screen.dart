import 'package:flutter/material.dart';

import '../../core/services/app_state.dart';
import '../../core/widgets/async_panel.dart';
import '../../core/widgets/components.dart';

/// A signed-in customer changes their own mobile number. The new number gets
/// an SMS code; the number changes only after the code is confirmed. The old
/// number stops signing in to this account at that moment.
class ChangePhoneScreen extends StatefulWidget {
  const ChangePhoneScreen({super.key});
  @override
  State<ChangePhoneScreen> createState() => _ChangePhoneScreenState();
}

class _ChangePhoneScreenState extends State<ChangePhoneScreen> {
  final form = GlobalKey<FormState>();
  final phone = TextEditingController();
  final code = TextEditingController();
  bool codeSent = false;
  bool done = false;

  @override
  void dispose() {
    phone.dispose();
    code.dispose();
    super.dispose();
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
    return Scaffold(
      appBar: AppBar(title: const Text('Change mobile number')),
      body: PageBody(
        children: [
          InfoCard(
            child: Form(
              key: form,
              child: done
                  ? Column(
                      children: [
                        const Icon(
                          Icons.check_circle_outline,
                          size: 56,
                          color: AppColors.green,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Your mobile number was changed. Use ${phone.text.trim()} the next time you sign in.',
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 16),
                        PrimaryButton(
                          'Done',
                          onPressed: () => Navigator.of(context).pop(),
                        ),
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          codeSent
                              ? 'Enter the 6-digit code sent to ${phone.text.trim()}.'
                              : 'Enter the new mobile number. We will send a code to it. '
                                    'The number must not be used by another account.',
                        ),
                        const SizedBox(height: 16),
                        TextFormField(
                          controller: phone,
                          enabled: !codeSent,
                          keyboardType: TextInputType.phone,
                          decoration: const InputDecoration(
                            labelText: 'New mobile number',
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
                            action: () =>
                                state.requestPhoneChange(phone.text.trim()),
                            onSuccess: () => setState(() => codeSent = true),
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
                            'Confirm new number',
                            validate: () => form.currentState!.validate(),
                            action: () =>
                                state.confirmPhoneChange(code.text.trim()),
                            onSuccess: () => setState(() => done = true),
                          ),
                          TextButton(
                            onPressed: () => setState(() {
                              codeSent = false;
                              code.clear();
                            }),
                            child: const Text('Use a different number'),
                          ),
                        ],
                      ],
                    ),
            ),
          ),
        ],
      ),
    );
  }
}
