import 'package:flutter/material.dart';

class PlatformCatalogNavigation extends StatelessWidget {
  const PlatformCatalogNavigation({
    super.key,
    required this.selected,
    required this.canPlans,
    required this.canSubscriptions,
    required this.onOpenPlans,
    required this.onOpenSubscriptions,
  });

  final String selected;
  final bool canPlans;
  final bool canSubscriptions;
  final VoidCallback onOpenPlans;
  final VoidCallback onOpenSubscriptions;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    children: [
      if (canPlans)
        ChoiceChip(
          label: const Text('Plans'),
          selected: selected == 'plans',
          onSelected: selected == 'plans' ? null : (_) => onOpenPlans(),
        ),
      if (canSubscriptions)
        ChoiceChip(
          label: const Text('Subscriptions'),
          selected: selected == 'subscriptions',
          onSelected: selected == 'subscriptions'
              ? null
              : (_) => onOpenSubscriptions(),
        ),
    ],
  );
}
