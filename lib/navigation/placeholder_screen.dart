import 'package:flutter/material.dart';

import '../core/models/user_context.dart';
import '../core/services/app_state.dart';
import '../core/widgets/components.dart';
import 'module_scaffold.dart';

/// Lightweight placeholder for a module that is not implemented yet.
///
/// Shows only the module title (app bar), the signed-in role and a short
/// "module foundation ready" state. It never fabricates statistics, lists or
/// any business data.
class ModulePlaceholderScreen extends StatelessWidget {
  const ModulePlaceholderScreen({super.key, required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final role =
        AppScope.of(context).userContext?.role.label ?? AppRole.unknown.label;
    // ONE header system inside the shell: the title renders as the compact
    // inline header row; pushed/standalone usage keeps a classic AppBar.
    return ModuleScaffold(
      title: title,
      body: PageBody(
        children: [
          InfoCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(
                      Icons.construction_outlined,
                      color: AppColors.muted,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        role,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                const Text(
                  'Module foundation ready',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 8),
                Text(
                  'The $title module for the $role workspace is planned and '
                  'will be connected in a later phase. No data is shown '
                  'until it is available.',
                  style: const TextStyle(color: AppColors.muted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
