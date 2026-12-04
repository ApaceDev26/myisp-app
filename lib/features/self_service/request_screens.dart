import 'package:flutter/material.dart';

import '../../core/models/portal_models.dart';
import '../../core/services/app_state.dart';
import '../../core/services/profile_contract.dart';
import '../../core/widgets/components.dart';
import '../../core/widgets/async_panel.dart';
import 'portal_screens.dart';

const serviceTypes = [
  'Router Replacement',
  'ONU Replacement',
  'Cable Problem',
  'Connection Relocation',
  'Temporary Suspension',
  'Reconnection',
  'Package Change',
  'Address Change',
  'Other',
];
const complaintCategories = [
  'No Internet',
  'Slow Internet',
  'Line Problem',
  'Router Problem',
  'Billing Problem',
  'Package Problem',
  'Other',
];
String? requiredValue(String? value) =>
    (value?.trim().isEmpty ?? true) ? 'This field is required' : null;

class ServiceRequestForm extends StatefulWidget {
  const ServiceRequestForm({super.key});
  @override
  State<ServiceRequestForm> createState() => _ServiceRequestFormState();
}

class _ServiceRequestFormState extends State<ServiceRequestForm> {
  final form = GlobalKey<FormState>();
  String type = serviceTypes.first, description = '';
  @override
  Widget build(BuildContext context) => PortalPage(
    'New service request',
    children: [
      InfoCard(
        child: Form(
          key: form,
          child: Column(
            children: [
              DropdownButtonFormField<String>(
                initialValue: type,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Request type'),
                items: [
                  for (final t in serviceTypes)
                    DropdownMenuItem(value: t, child: Text(t)),
                ],
                onChanged: (v) => type = v!,
              ),
              const SizedBox(height: 16),
              TextFormField(
                decoration: const InputDecoration(
                  labelText: 'Describe your request',
                ),
                minLines: 4,
                maxLines: 8,
                validator: requiredValue,
                onChanged: (v) => description = v,
              ),
              const SizedBox(height: 20),
              RemoteActionButton(
                'Submit',
                validate: () => form.currentState!.validate(),
                action: () async {
                  await AppScope.of(context).service
                      .createServiceRequest(type, description.trim());
                },
                onSuccess: () => Navigator.pop(context),
              ),
            ],
          ),
        ),
      ),
    ],
  );
}

class NewConnectionScreen extends StatefulWidget {
  const NewConnectionScreen({super.key});
  @override
  State<NewConnectionScreen> createState() => _NewConnectionScreenState();
}

class _NewConnectionScreenState extends State<NewConnectionScreen> {
  final form = GlobalKey<FormState>();
  final values = <String, String>{};
  String? packageId;
  @override
  Widget build(BuildContext context) => PortalPage(
    'New Connection',
    children: [
      InfoCard(
        child: Form(
          key: form,
          child: Column(
            children: [
              for (final key in [
                'Full name',
                'Mobile number',
                'Email (optional)',
                'Address',
                'Area',
                'Note (optional)',
              ])
                Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: TextFormField(
                    decoration: InputDecoration(labelText: key),
                    keyboardType: key == 'Mobile number'
                        ? TextInputType.phone
                        : key.startsWith('Email')
                        ? TextInputType.emailAddress
                        : TextInputType.text,
                    validator: (v) {
                      if (key.contains('optional')) {
                        return v != null &&
                                v.isNotEmpty &&
                                key.startsWith('Email') &&
                                !v.contains('@')
                            ? 'Enter a valid email'
                            : null;
                      }
                      if (key == 'Mobile number' &&
                          (v ?? '').replaceAll(RegExp(r'[^0-9]'), '').length <
                              10) {
                        return 'Enter a valid phone number';
                      }
                      return requiredValue(v);
                    },
                    onChanged: (v) => values[key] = v,
                  ),
                ),
              AsyncPanel(
                load: AppScope.of(context).service.packages,
                empty: (v) => v.isEmpty,
                emptyLabel: 'No packages available',
                builder: (items) => DropdownButtonFormField<String>(
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Preferred package',
                  ),
                  items: [
                    for (final p in items)
                      DropdownMenuItem(value: p.id, child: Text(p.name)),
                  ],
                  validator: (v) => v == null ? 'Select a package' : null,
                  onChanged: (v) => packageId = v,
                ),
              ),
              const SizedBox(height: 20),
              RemoteActionButton(
                'Submit',
                validate: () {
                  if (!form.currentState!.validate()) return false;
                  if (packageId == null) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Available packages must be loaded before submitting.',
                        ),
                      ),
                    );
                    return false;
                  }
                  return true;
                },
                action: () async {
                  await AppScope.of(context).service.requestConnection(
                    NewConnectionDraft(
                      name: values['Full name']!.trim(),
                      mobile: values['Mobile number']!.trim(),
                      address: values['Address']!.trim(),
                      area: values['Area']!.trim(),
                      packageId: packageId!,
                      email: values['Email (optional)'],
                      note: values['Note (optional)'],
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
      TextButton(
        onPressed: () => openPage(context, const ConnectionRequestHistory()),
        child: const Text('View request status'),
      ),
    ],
  );
}

class ConnectionRequestHistory extends StatelessWidget {
  const ConnectionRequestHistory({super.key});
  @override
  Widget build(BuildContext context) => PortalPage(
    'Connection requests',
    children: [
      AsyncPanel(
        load: AppScope.of(context).service.connectionRequests,
        empty: (v) => v.isEmpty,
        emptyLabel: 'No connection requests',
        builder: (items) => Column(
          children: [
            for (final r in items)
              InfoCard(
                child: DetailRows({
                  'Request ID': r.id,
                  'Status': r.status.name,
                  'Created': dateLabel(r.created),
                }),
              ),
          ],
        ),
      ),
    ],
  );
}

class ProfileEditForm extends StatefulWidget {
  const ProfileEditForm({super.key});
  @override
  State<ProfileEditForm> createState() => _ProfileEditFormState();
}

class _ProfileEditFormState extends State<ProfileEditForm> {
  final form = GlobalKey<FormState>();
  final values = <String, String>{};
  @override
  Widget build(BuildContext context) => PortalPage(
    'Edit Profile',
    children: [
      const ServiceState(
        message:
            'You can update your name, phone, email and address. '
            'Package, service status and billing are managed by your ISP.',
      ),
      AsyncPanel(
        load: AppScope.of(context).service.profile,
        builder: (p) {
          final initial = {
            'Name': p.name,
            'Phone': p.phone,
            'Email': p.email,
            'Address': p.address,
          };
          return InfoCard(
            child: Form(
              key: form,
              child: Column(
                children: [
                  for (final e in initial.entries)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: TextFormField(
                        initialValue: e.value,
                        decoration: InputDecoration(labelText: e.key),
                        validator: (v) => switch (e.key) {
                          'Name' => profileNameError(v ?? ''),
                          'Phone' => profilePhoneError(v ?? ''),
                          'Email' => profileEmailError(v ?? ''),
                          _ => profileAddressError(v ?? ''),
                        },
                        onChanged: (v) => values[e.key] = v,
                      ),
                    ),
                  RemoteActionButton(
                    'Save',
                    validate: () => form.currentState!.validate(),
                    action: () => AppScope.of(context).service.updateProfile(
                      ProfileUpdate(
                        values['Name'] ?? p.name,
                        values['Phone'] ?? p.phone,
                        values['Email'] ?? p.email,
                        values['Address'] ?? p.address,
                      ),
                    ),
                    onSuccess: () {
                      AppScope.of(context).invalidateDashboard();
                      Navigator.pop(context);
                    },
                  ),
                ],
              ),
            ),
          );
        },
      ),
    ],
  );
}

class PasswordForm extends StatefulWidget {
  const PasswordForm({super.key});
  @override
  State<PasswordForm> createState() => _PasswordFormState();
}

class _PasswordFormState extends State<PasswordForm> {
  final form = GlobalKey<FormState>();
  String current = '', next = '', confirmation = '';
  @override
  Widget build(BuildContext context) => PortalPage(
    'Change Password',
    children: [
      InfoCard(
        child: Form(
          key: form,
          child: Column(
            children: [
              TextFormField(
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Current password',
                ),
                validator: requiredValue,
                onChanged: (v) => current = v,
              ),
              const SizedBox(height: 16),
              TextFormField(
                obscureText: true,
                decoration: const InputDecoration(labelText: 'New password'),
                validator: (v) {
                  final length = (v ?? '').length;
                  return length < 6 || length > 72
                      ? 'Use 6–72 characters (letters, digits or symbols).'
                      : null;
                },
                onChanged: (v) => next = v,
              ),
              const SizedBox(height: 16),
              TextFormField(
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Confirm new password',
                ),
                validator: (v) => v != next ? 'Passwords must match' : null,
                onChanged: (v) => confirmation = v,
              ),
              const SizedBox(height: 20),
              RemoteActionButton(
                'Change Password',
                validate: () => form.currentState!.validate(),
                action: () =>
                    AppScope.of(context).service.changePassword(current, next),
                onSuccess: () => Navigator.pop(context),
              ),
            ],
          ),
        ),
      ),
    ],
  );
}

class DeleteAccountForm extends StatefulWidget {
  const DeleteAccountForm({super.key});
  @override
  State<DeleteAccountForm> createState() => _DeleteAccountFormState();
}

class _DeleteAccountFormState extends State<DeleteAccountForm> {
  final form = GlobalKey<FormState>();
  String reason = '';
  bool confirmed = false;
  @override
  Widget build(BuildContext context) => PortalPage(
    'Delete Account Request',
    children: [
      InfoCard(
        child: Form(
          key: form,
          child: Column(
            children: [
              const Text(
                'Send a deletion request to your ISP. Your ISP must review the request and any outstanding service obligations.',
              ),
              const SizedBox(height: 20),
              TextFormField(
                decoration: const InputDecoration(labelText: 'Reason'),
                validator: requiredValue,
                onChanged: (v) => reason = v,
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('I want to request account deletion'),
                value: confirmed,
                onChanged: (v) => setState(() => confirmed = v ?? false),
              ),
              RemoteActionButton(
                'Submit',
                validate: () => form.currentState!.validate() && confirmed,
                action: () =>
                    AppScope.of(context).service
                        .requestAccountDeletion(reason.trim()),
              ),
            ],
          ),
        ),
      ),
    ],
  );
}
