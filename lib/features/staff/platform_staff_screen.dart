import 'package:flutter/material.dart';

import '../../core/localization/app_strings.dart';
import '../../core/models/platform_staff_directory.dart';
import '../../core/models/tenant.dart';
import '../../core/models/user_context.dart';
import '../../core/services/app_state.dart';
import '../../core/widgets/async_panel.dart';
import '../../navigation/module_scaffold.dart';

bool canReadPlatformStaff(UserContext? context) =>
    context != null && context.isResolved && context.role == AppRole.superAdmin;

String? _staffPrincipal(UserContext? value) {
  if (value == null) return null;
  final grants = value.permissions.toList()..sort();
  return '${value.userId}|${value.role.value}|${grants.join(',')}';
}

class PlatformStaffScreen extends StatefulWidget {
  const PlatformStaffScreen({super.key});

  @override
  State<PlatformStaffScreen> createState() => _PlatformStaffScreenState();
}

class _PlatformStaffScreenState extends State<PlatformStaffScreen> {
  List<PlatformStaffSummary>? _staff;
  String? _error;
  String? _principal;
  bool _loading = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final current = _staffPrincipal(AppScope.of(context).userContext);
    if (current == _principal) return;
    _principal = current;
    _staff = null;
    _error = null;
    if (canReadPlatformStaff(AppScope.of(context).userContext)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _principal == current) _load();
      });
    }
  }

  Future<void> _load() async {
    final app = AppScope.of(context);
    if (!canReadPlatformStaff(app.userContext)) {
      setState(() {
        _staff = null;
        _error = 'Only the platform owner can view platform staff.';
        _loading = false;
      });
      return;
    }
    final principal = _staffPrincipal(app.userContext);
    setState(() {
      _loading = true;
      _staff = null;
      _error = null;
    });
    try {
      final result = await app.service.loadPlatformStaffDirectory();
      if (!mounted ||
          principal != _staffPrincipal(AppScope.of(context).userContext)) {
        return;
      }
      setState(() {
        _staff = result;
        _loading = false;
      });
    } catch (error) {
      if (!mounted ||
          principal != _staffPrincipal(AppScope.of(context).userContext)) {
        return;
      }
      setState(() {
        _error = error is PortalFailure
            ? error.message
            : 'Platform staff could not be loaded. Retry.';
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!canReadPlatformStaff(AppScope.of(context).userContext)) {
      return const ModuleScaffold(
        title: 'Platform Staff',
        body: Padding(
          padding: EdgeInsets.all(18),
          child: ServiceState(
            message: 'Only the platform owner can view platform staff.',
          ),
        ),
      );
    }
    final staff = _staff;
    return ModuleScaffold(
      title: 'Platform Staff',
      subtitle: 'Read-only directory',
      actions: [
        IconButton(
          tooltip: AppStrings.text(context, 'Refresh'),
          onPressed: _loading ? null : _load,
          icon: const Icon(Icons.refresh),
        ),
      ],
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(20),
              children: [
                ServiceState(message: _error!),
                Center(
                  child: TextButton(
                    onPressed: _load,
                    child: const Text('Retry'),
                  ),
                ),
              ],
            )
          : staff == null || staff.isEmpty
          ? const Center(child: Text('No platform staff found.'))
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView.separated(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                itemCount: staff.length,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (context, index) =>
                    _StaffCard(staff: staff[index]),
              ),
            ),
    );
  }
}

class _StaffCard extends StatelessWidget {
  const _StaffCard({required this.staff});
  final PlatformStaffSummary staff;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const CircleAvatar(child: Icon(Icons.person_outline)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      staff.name,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    SelectableText(staff.email),
                  ],
                ),
              ),
              Chip(
                label: Text(staff.active ? 'Active' : 'Inactive'),
                avatar: Icon(
                  staff.active
                      ? Icons.check_circle_outline
                      : Icons.pause_circle_outline,
                  size: 18,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text('Platform staff', style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: 6),
          if (staff.permissions.isEmpty)
            const Text('No permissions assigned')
          else
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final permission in staff.permissions)
                  Chip(label: Text(permission)),
              ],
            ),
        ],
      ),
    ),
  );
}
