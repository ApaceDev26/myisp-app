import 'package:flutter/material.dart';

import '../../core/models/tenant.dart';
import '../../core/models/workspace_account.dart';
import '../../core/services/app_state.dart';
import '../../core/services/profile_contract.dart';
import '../../core/services/push/push_coordinator.dart';
import '../../core/widgets/components.dart';
import '../../navigation/module_scaffold.dart';

/// Profile/account for the ISP workspace and the platform workspace.
///
/// Tenant staff can edit their own name/phone through `staff_update_own_profile`
/// and change their password through GoTrue. Platform identities have no
/// staff row on that contract, so their display stays read-only.
class WorkspaceProfileScreen extends StatefulWidget {
  const WorkspaceProfileScreen({super.key, this.platform = false});

  final bool platform;

  @override
  State<WorkspaceProfileScreen> createState() => _WorkspaceProfileScreenState();
}

class _WorkspaceProfileScreenState extends State<WorkspaceProfileScreen> {
  PlatformAccount? _platformAccount;
  StaffSelfProfile? _staffProfile;
  String? _platformError;
  String? _staffError;
  bool _loadingPlatform = false;
  bool _loadingStaff = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.platform && _platformAccount == null && !_loadingPlatform) {
      _loadPlatform();
    }
    if (!widget.platform && _staffProfile == null && !_loadingStaff) {
      _loadStaff();
    }
  }

  Future<void> _loadStaff() async {
    setState(() => _loadingStaff = true);
    try {
      final profile = await AppScope.of(context).service.loadStaffSelfProfile();
      if (!mounted) return;
      setState(() {
        _staffProfile = profile;
        _staffError = null;
        _loadingStaff = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _staffError = error is PortalFailure
            ? error.message
            : 'Profile details could not be loaded.';
        _loadingStaff = false;
      });
    }
  }

  Future<void> _editStaffProfile() async {
    final profile = _staffProfile;
    if (profile == null) return;
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _StaffProfileDialog(profile: profile),
    );
    if (saved == true && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Profile saved.')));
      await _loadStaff();
    }
  }

  Future<void> _loadPlatform() async {
    setState(() => _loadingPlatform = true);
    try {
      final account = await AppScope.of(context).service.loadPlatformAccount();
      if (!mounted) return;
      setState(() {
        _platformAccount = account;
        _platformError = null;
        _loadingPlatform = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _platformError = error is PortalFailure
            ? error.message
            : 'Account details could not be loaded.';
        _loadingPlatform = false;
      });
    }
  }

  Future<void> _changePassword() async {
    final changed = await showDialog<bool>(
      context: context,
      builder: (_) => const _PasswordDialog(),
    );
    if (changed == true && mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Password changed.')));
    }
  }

  Future<void> _enablePush() async {
    final state = AppScope.of(context);
    await state.push.enable(accessToken: state.currentAccessToken);
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final user = state.userContext;
    final account = _platformAccount;
    final title = widget.platform ? 'Profile / Account' : 'Profile';
    final staff = _staffProfile;
    final displayName = widget.platform
        ? (account?.name.isNotEmpty == true
              ? account!.name
              : 'Platform account')
        : (staff?.name.isNotEmpty == true
              ? staff!.name
              : user?.role.label ?? 'Account');
    return ModuleScaffold(
      title: title,
      subtitle: widget.platform ? 'Platform Control' : 'ISP workspace',
      body: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          InfoCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    CircleAvatar(
                      radius: 24,
                      backgroundColor: AppColors.blue.withValues(alpha: .12),
                      child: const Icon(Icons.person, color: AppColors.blue),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            displayName,
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              color: AppColors.navy,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            user?.role.label ?? 'Unknown role',
                            style: const TextStyle(
                              color: AppColors.muted,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                _row(
                  'Email',
                  staff?.email ??
                      user?.email ??
                      account?.email ??
                      'Not provided',
                ),
                if (!widget.platform)
                  _row('Phone', staff?.phone ?? 'Not provided'),
                if (!widget.platform) _row('ISP', state.branding.name),
                if (!widget.platform && _loadingStaff)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: LinearProgressIndicator(minHeight: 2),
                  ),
                if (_staffError != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      _staffError!,
                      style: const TextStyle(
                        color: AppColors.red,
                        fontSize: 12,
                      ),
                    ),
                  ),
                if (widget.platform && _loadingPlatform)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: LinearProgressIndicator(minHeight: 2),
                  ),
                if (_platformError != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      _platformError!,
                      style: const TextStyle(
                        color: AppColors.red,
                        fontSize: 12,
                      ),
                    ),
                  ),
                if (widget.platform && account != null)
                  _row(
                    'Platform grants',
                    account.permissions.isEmpty
                        ? 'None'
                        : (account.permissions.toList()..sort()).join(', '),
                  ),
                if (!widget.platform)
                  _row(
                    'Access',
                    user?.permissions.isEmpty ?? true
                        ? 'Role-based'
                        : '${user!.permissions.length} permissions',
                  ),
                if (!widget.platform && staff != null) ...[
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: _editStaffProfile,
                    icon: const Icon(Icons.edit_outlined, size: 18),
                    label: const Text('Edit name and phone'),
                  ),
                ],
                const SizedBox(height: 10),
                Text(
                  widget.platform
                      ? 'Platform identity fields are managed by the platform '
                            'administrator. Passwords use the authentication '
                            'service.'
                      : 'Email, role, permissions and tenant are managed by your '
                            'ISP. Password changes use the authentication '
                            'service.',
                  style: const TextStyle(color: AppColors.muted, fontSize: 12),
                ),
              ],
            ),
          ),
          InfoCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Notifications',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 6),
                ListenableBuilder(
                  listenable: state.push,
                  builder: (context, _) => Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _pushCopy(state.push.status),
                        style: const TextStyle(
                          color: AppColors.muted,
                          fontSize: 12,
                        ),
                      ),
                      const SizedBox(height: 10),
                      if (state.push.status == PushStatus.notDetermined ||
                          state.push.status == PushStatus.permissionDenied ||
                          state.push.status == PushStatus.failed)
                        OutlinedButton.icon(
                          onPressed: _enablePush,
                          icon: const Icon(Icons.notifications_active_outlined),
                          label: Text(
                            state.push.status == PushStatus.permissionDenied
                                ? 'Review permission'
                                : 'Enable notifications',
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          InfoCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                OutlinedButton.icon(
                  onPressed: _changePassword,
                  icon: const Icon(Icons.lock_outline),
                  label: const Text('Change password'),
                ),
                const SizedBox(height: 10),
                PrimaryButton('Sign out', onPressed: () => state.logout()),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static String _pushCopy(PushStatus status) => switch (status) {
    PushStatus.inactive => 'Notifications are off.',
    PushStatus.unconfigured => 'Push is not configured in this build. Ask your ISP to finish Firebase provisioning.',
    PushStatus.backendNotConfigured =>
      'Push is not configured for this server yet.',
    PushStatus.unsupportedRole =>
      'Push is unavailable for platform identities in this app.',
    PushStatus.accessDenied =>
      'Your staff role does not include notification access.',
    PushStatus.permissionDenied => 'Notification permission is denied. Allow it in Android settings, then retry.',
    PushStatus.notDetermined =>
      'Enable notifications to receive bill and service alerts.',
    PushStatus.registering => 'Registering this device…',
    PushStatus.registered => 'This device receives notifications.',
    PushStatus.failed => 'This device could not be registered. Retry.',
  };

  Widget _row(String label, String value) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 104,
          child: Text(
            label,
            style: const TextStyle(color: AppColors.muted, fontSize: 12),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
          ),
        ),
      ],
    ),
  );
}

class _StaffProfileDialog extends StatefulWidget {
  const _StaffProfileDialog({required this.profile});

  final StaffSelfProfile profile;

  @override
  State<_StaffProfileDialog> createState() => _StaffProfileDialogState();
}

class _StaffProfileDialogState extends State<_StaffProfileDialog> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.profile.name);
  late final _phone = TextEditingController(text: widget.profile.phone ?? '');
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!(_form.currentState?.validate() ?? false)) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await AppScope.of(context).service
          .saveStaffSelfProfile(_name.text, _phone.text);
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = error is PortalFailure
            ? error.message
            : 'The profile could not be saved. Try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Edit profile'),
    content: Form(
      key: _form,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              controller: _name,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(labelText: 'Name'),
              validator: (value) => profileNameError(value ?? ''),
            ),
            const SizedBox(height: 10),
            TextFormField(
              controller: _phone,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: 'Phone'),
              validator: (value) => profilePhoneError(value ?? ''),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(
                _error!,
                style: const TextStyle(color: AppColors.red, fontSize: 12),
              ),
            ],
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: _saving ? null : () => Navigator.of(context).pop(false),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _saving ? null : _save,
        child: _saving
            ? const SizedBox(
                height: 16,
                width: 16,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Text('Save'),
      ),
    ],
  );
}

class _PasswordDialog extends StatefulWidget {
  const _PasswordDialog();

  @override
  State<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<_PasswordDialog> {
  final _form = GlobalKey<FormState>();
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _confirm = TextEditingController();
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _current.dispose();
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
      await AppScope.of(context).service
          .changePassword(_current.text, _next.text);
      if (mounted) Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = error is PortalFailure
            ? error.message
            : 'The password could not be changed. Try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Change password'),
    content: Form(
      key: _form,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              controller: _current,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'Current password'),
              validator: (value) =>
                  (value ?? '').isEmpty ? 'Enter your current password.' : null,
            ),
            const SizedBox(height: 10),
            TextFormField(
              controller: _next,
              obscureText: true,
              decoration: const InputDecoration(labelText: 'New password'),
              validator: (value) {
                final length = (value ?? '').length;
                return length < 6 || length > 72
                    ? 'Use 6–72 characters (letters, digits or symbols).'
                    : null;
              },
            ),
            const SizedBox(height: 10),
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
                style: const TextStyle(color: AppColors.red, fontSize: 12),
              ),
            ],
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: _saving ? null : () => Navigator.of(context).pop(false),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed: _saving ? null : _submit,
        child: Text(_saving ? 'Saving…' : 'Change'),
      ),
    ],
  );
}
