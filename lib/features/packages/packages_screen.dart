import 'package:flutter/material.dart';

import '../../core/widgets/components.dart';
import '../../core/services/app_state.dart';
import '../self_service/live_packages.dart';

class PackagesScreen extends StatelessWidget {
  const PackagesScreen({super.key, this.embedded = false});
  final bool embedded;
  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    if (!state.demoMode) {
      return embedded
          ? const LivePackages()
          : Scaffold(
              appBar: AppBar(title: const Text("Packages")),
              body: const LivePackages(),
            );
    }
    return Scaffold(
      appBar: embedded ? null : AppBar(title: const Text('Package Upgrade')),
      body: PageBody(
        children: [
          const Text(
            'Find your next connection',
            style: TextStyle(fontSize: 23, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          const Text(
            'Unlimited internet. More room for everything you love.',
            style: TextStyle(color: AppColors.muted),
          ),
          const SizedBox(height: 20),
          if (state.requestedPackage != null)
            InfoCard(
              child: Text('Demo request saved: ${state.requestedPackage!}'),
            ),
          for (final p in state.repository.packages)
            PackageCard(
              p,
              current: p.name == state.repository.plan.name,
              onTap: p.name == state.repository.plan.name
                  ? null
                  : () async {
                      final confirmed = await showDialog<bool>(
                        context: context,
                        builder: (c) => AlertDialog(
                          title: Text('Request ${p.name}?'),
                          content: Text(
                            '${money(p.price)} per month. This saves a local demo request; your active plan will not change.',
                          ),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(c, false),
                              child: const Text('Cancel'),
                            ),
                            FilledButton(
                              onPressed: () => Navigator.pop(c, true),
                              child: const Text('Request upgrade'),
                            ),
                          ],
                        ),
                      );
                      if (confirmed == true) state.requestPackage(p.name);
                    },
            ),
        ],
      ),
    );
  }
}
