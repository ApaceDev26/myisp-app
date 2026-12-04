import 'package:flutter/material.dart';

import '../../core/models/tenant.dart';
import '../../core/models/workspace_account.dart';
import '../../core/services/app_state.dart';
import '../../core/services/portal_service.dart';
import '../../core/widgets/async_panel.dart';
import '../../core/widgets/components.dart';
import '../../navigation/module_scaffold.dart';

/// Tenant business settings backed by the existing `tenants` read and
/// `save_isp_profile` RPC. Employees with `settings.view` see the values
/// read-only; only owner/admin can save, mirroring the SQL gate.
class TenantSettingsScreen extends StatefulWidget {
  const TenantSettingsScreen({super.key});

  @override
  State<TenantSettingsScreen> createState() => _TenantSettingsScreenState();
}

class _TenantSettingsScreenState extends State<TenantSettingsScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _phone = TextEditingController();
  final _address = TextEditingController();
  TenantBusinessProfile? _profile;
  String? _error;
  bool _loading = true;
  bool _saving = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loading && _profile == null && _error == null) _load();
  }

  @override
  void dispose() {
    _name.dispose();
    _email.dispose();
    _phone.dispose();
    _address.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final profile = await AppScope.of(context).service
          .loadTenantBusinessProfile();
      if (!mounted) return;
      setState(() {
        _profile = profile;
        _name.text = profile.name;
        _email.text = profile.email ?? '';
        _phone.text = profile.phone ?? '';
        _address.text = profile.address ?? '';
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error is PortalFailure
            ? error.message
            : error is BackendContractMissing
            ? 'Tenant settings are not available on this backend.'
            : 'Settings could not be loaded. Check your connection and retry.';
      });
    }
  }

  Future<void> _save() async {
    if (!(_form.currentState?.validate() ?? false)) return;
    setState(() => _saving = true);
    try {
      await AppScope.of(context).service.saveTenantBusinessProfile(
        TenantBusinessProfile(
          name: _name.text.trim(),
          email: _email.text.trim(),
          phone: _phone.text.trim(),
          address: _address.text.trim(),
        ),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Business settings saved.')));
      await _load();
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            error is PortalFailure
                ? error.message
                : 'Settings could not be saved. Retry.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final canEdit = _profile?.canEdit ?? false;
    return ModuleScaffold(
      title: 'Settings',
      subtitle: 'ISP business details',
      actions: [
        IconButton(
          tooltip: 'Refresh',
          onPressed: _loading ? null : _load,
          icon: const Icon(Icons.refresh, size: 22),
        ),
      ],
      body: _loading
          ? Padding(padding: const EdgeInsets.all(18), child: LoadingCards())
          : _error != null
          ? ListView(
              padding: const EdgeInsets.all(18),
              children: [ServiceState(message: _error!, onRetry: _load)],
            )
          : ListView(
              padding: const EdgeInsets.all(18),
              children: [
                InfoCard(
                  child: Form(
                    key: _form,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text(
                          'Business profile',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: AppColors.navy,
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _name,
                          enabled: canEdit && !_saving,
                          textCapitalization: TextCapitalization.words,
                          decoration: const InputDecoration(
                            labelText: 'Business name',
                          ),
                          validator: (value) {
                            final text = value?.trim() ?? '';
                            return text.isEmpty || text.length > 120
                                ? 'Enter 1-120 characters.'
                                : null;
                          },
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _email,
                          enabled: canEdit && !_saving,
                          keyboardType: TextInputType.emailAddress,
                          decoration: const InputDecoration(
                            labelText: 'Business email',
                          ),
                          validator: (value) {
                            final text = value?.trim() ?? '';
                            if (text.isEmpty) return null;
                            return RegExp(r'^[^@ ]+@[^@ ]+\.[^@ ]+$')
                                    .hasMatch(text)
                                ? null
                                : 'Enter a valid email.';
                          },
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _phone,
                          enabled: canEdit && !_saving,
                          keyboardType: TextInputType.phone,
                          decoration: const InputDecoration(
                            labelText: 'Business phone',
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _address,
                          enabled: canEdit && !_saving,
                          maxLines: 3,
                          decoration: const InputDecoration(
                            labelText: 'Business address',
                          ),
                        ),
                        const SizedBox(height: 16),
                        if (canEdit)
                          PrimaryButton(
                            _saving ? 'Saving…' : 'Save settings',
                            onPressed: _saving ? null : _save,
                          )
                        else
                          const Text(
                            'Only the ISP owner or an administrator can change '
                            'these details.',
                            style: TextStyle(color: AppColors.muted),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}
