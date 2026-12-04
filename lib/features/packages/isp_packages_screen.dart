import 'package:flutter/material.dart';

import '../../core/models/models.dart';
import '../../core/services/app_state.dart';
import '../../core/widgets/async_panel.dart';
import '../../core/widgets/components.dart';
import '../../navigation/module_scaffold.dart';

/// Read-only catalog of the current ISP's available packages.
///
/// Route visibility is enforced by RoleNavigationConfig / RouteGuard. The
/// service checks the same `packages.view` grant, plan feature and tenant
/// context before it issues the tenant-filtered PostgREST read.
class IspPackagesScreen extends StatelessWidget {
  const IspPackagesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final service = AppScope.of(context).service;
    return ModuleScaffold(
      title: 'Packages',
      subtitle: 'Available plans for this ISP',
      body: ListView(
        padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
        children: [
          AsyncPanel<List<Plan>>(
            load: service.loadTenantPackages,
            empty: (packages) => packages.isEmpty,
            emptyLabel: 'No available packages',
            builder: (packages) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [for (final package in packages) _PackageCard(package)],
            ),
          ),
        ],
      ),
    );
  }
}

class _PackageCard extends StatelessWidget {
  const _PackageCard(this.package);

  final Plan package;

  @override
  Widget build(BuildContext context) => InfoCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.wifi, color: AppColors.blue),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                package.name,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            Text(
              '${money(package.price)} / month',
              style: const TextStyle(
                color: AppColors.navy,
                fontWeight: FontWeight.w800,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 16,
          runSpacing: 8,
          children: [
            _PackageFact(label: 'Download', value: '${package.download} Mbps'),
            _PackageFact(label: 'Upload', value: '${package.upload} Mbps'),
          ],
        ),
        if (package.description.trim().isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(package.description.trim()),
        ],
      ],
    ),
  );
}

class _PackageFact extends StatelessWidget {
  const _PackageFact({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(label, style: const TextStyle(color: AppColors.muted, fontSize: 12)),
      Text(value, style: const TextStyle(fontWeight: FontWeight.w700)),
    ],
  );
}
