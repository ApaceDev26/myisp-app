import 'package:flutter/material.dart';

import '../../core/localization/app_strings.dart';
import '../../core/models/platform_settings.dart';
import '../../core/models/tenant.dart';
import '../../core/models/user_context.dart';
import '../../core/services/app_state.dart';
import '../../core/widgets/async_panel.dart';
import '../../navigation/module_scaffold.dart';

bool canReadPlatformSettings(UserContext? context) {
  if (context == null || !context.isResolved) return false;
  if (context.role == AppRole.superAdmin) return true;
  return context.role == AppRole.superAdminEmployee && context.can('settings');
}

String? _settingsPrincipal(UserContext? context) {
  if (context == null) return null;
  final grants = context.permissions.toList()..sort();
  return '${context.userId}|${context.role.value}|${grants.join(',')}';
}

class PlatformSettingsScreen extends StatefulWidget {
  const PlatformSettingsScreen({super.key});

  @override
  State<PlatformSettingsScreen> createState() => _PlatformSettingsScreenState();
}

class _PlatformSettingsScreenState extends State<PlatformSettingsScreen> {
  PlatformSettingsSnapshot? _settings;
  String? _error;
  String? _principal;
  bool _loaded = false;
  bool _loading = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final user = AppScope.of(context).userContext;
    final principal = _settingsPrincipal(user);
    if (_principal == principal) return;
    _principal = principal;
    _settings = null;
    _error = null;
    _loaded = false;
    if (canReadPlatformSettings(user)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _principal == principal) _load();
      });
    }
  }

  Future<void> _load() async {
    final state = AppScope.of(context);
    if (!canReadPlatformSettings(state.userContext)) {
      setState(() {
        _settings = null;
        _loaded = false;
        _loading = false;
        _error = 'You do not have permission to view platform settings.';
      });
      return;
    }
    final principal = _settingsPrincipal(state.userContext);
    setState(() {
      _loading = true;
      _settings = null;
      _loaded = false;
      _error = null;
    });
    try {
      final settings = await state.service.loadPlatformSettings();
      if (!mounted ||
          principal != _settingsPrincipal(AppScope.of(context).userContext)) {
        return;
      }
      setState(() {
        _settings = settings;
        _loaded = true;
        _loading = false;
      });
    } catch (error) {
      if (!mounted ||
          principal != _settingsPrincipal(AppScope.of(context).userContext)) {
        return;
      }
      setState(() {
        _error = error is PortalFailure
            ? error.message
            : 'Platform settings could not be loaded. Retry.';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = AppScope.of(context).userContext;
    if (!canReadPlatformSettings(user)) {
      return const ModuleScaffold(
        title: 'Platform Settings',
        body: Padding(
          padding: EdgeInsets.all(18),
          child: ServiceState(
            message: 'You do not have permission to view platform settings.',
          ),
        ),
      );
    }
    return ModuleScaffold(
      title: 'Platform Settings',
      subtitle: 'Read-only configuration',
      actions: [
        IconButton(
          tooltip: AppStrings.text(context, 'Refresh'),
          onPressed: _loading ? null : _load,
          icon: const Icon(Icons.refresh, size: 22),
        ),
      ],
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? ListView(
              padding: const EdgeInsets.all(18),
              children: [ServiceState(message: _error!, onRetry: _load)],
            )
          : !_loaded || _settings == null || _visibleValues(_settings!).isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(20),
                child: ServiceState(
                  message: 'No platform settings are available.',
                  empty: true,
                ),
              ),
            )
          : ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Platform identity',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        if (_settings!.name != null)
                          _SettingValue(
                            label: 'Platform name',
                            value: _settings!.name!,
                          ),
                        if (_settings!.logoUrl != null)
                          _SettingValue(
                            label: 'Logo URL',
                            value: _settings!.logoUrl!,
                          ),
                        if (_settings!.supportEmail != null)
                          _SettingValue(
                            label: 'Support email',
                            value: _settings!.supportEmail!,
                          ),
                        if (_settings!.supportPhone != null)
                          _SettingValue(
                            label: 'Support phone',
                            value: _settings!.supportPhone!,
                          ),
                        if (_settings!.currency != null)
                          _SettingValue(
                            label: 'Default currency',
                            value: _settings!.currency!,
                          ),
                        if (_settings!.privacyUrl != null)
                          _SettingValue(
                            label: 'Privacy URL',
                            value: _settings!.privacyUrl!,
                          ),
                        if (_settings!.termsUrl != null)
                          _SettingValue(
                            label: 'Terms URL',
                            value: _settings!.termsUrl!,
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Platform policies',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        if (_settings!.trialDays != null)
                          _SettingValue(
                            label: 'Default trial days',
                            value: '${_settings!.trialDays}',
                          ),
                        if (_settings!.subscriptionGraceDays != null)
                          _SettingValue(
                            label: 'Subscription grace days',
                            value: '${_settings!.subscriptionGraceDays}',
                          ),
                        if (_settings!.registrationEnabled != null)
                          _SettingValue(
                            label: 'Public registration',
                            value: _enabled(_settings!.registrationEnabled!),
                          ),
                        if (_settings!.maintenanceMode != null)
                          _SettingValue(
                            label: 'Maintenance mode',
                            value: _enabled(_settings!.maintenanceMode!),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  static String _enabled(bool value) => value ? 'Enabled' : 'Disabled';

  static List<Object?> _visibleValues(PlatformSettingsSnapshot value) => [
    value.name,
    value.logoUrl,
    value.supportEmail,
    value.supportPhone,
    value.currency,
    value.trialDays,
    value.registrationEnabled,
    value.maintenanceMode,
    value.privacyUrl,
    value.termsUrl,
    value.subscriptionGraceDays,
  ];
}

class _SettingValue extends StatelessWidget {
  const _SettingValue({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 2,
          child: Text(label, style: Theme.of(context).textTheme.bodyMedium),
        ),
        const SizedBox(width: 12),
        Expanded(flex: 3, child: SelectableText(value)),
      ],
    ),
  );
}
