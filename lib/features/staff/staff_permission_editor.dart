import 'package:flutter/material.dart';

import '../../core/models/isp_staff.dart';
import '../../core/theme/app_theme.dart';

/// The grouped permission editor: readable labels on switches, grouped by
/// module, with convenience preset chips on top.
///
/// Presentation only — the value is ALWAYS the flat permission identifier
/// set from [IspStaffPermissions] (the same ids the route guards and the
/// backend CHECK consume), so a preset can never become a second
/// authorization model. The technical id shows as a subtle subtitle so the
/// exact identifier is always reviewable before saving, while the label
/// stays the primary UX.
class StaffPermissionEditor extends StatelessWidget {
  const StaffPermissionEditor({
    super.key,
    required this.selected,
    required this.onChanged,
  });

  /// Currently checked permission ids.
  final Set<String> selected;

  /// The editor never mutates its input: every change produces a NEW set.
  final ValueChanged<Set<String>> onChanged;

  void _toggle(String id, bool enabled) {
    final next = Set<String>.from(selected);
    if (enabled) {
      next.add(id);
    } else {
      next.remove(id);
    }
    onChanged(next);
  }

  void _applyPreset(StaffPermissionPreset preset, bool enabled) {
    if (enabled) {
      onChanged(Set<String>.from(preset.permissions));
    } else {
      onChanged(<String>{});
    }
  }

  @override
  Widget build(BuildContext context) {
    final activePreset = StaffPermissionPresets.match(selected);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Quick presets',
          style: Theme.of(
            context,
          ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
        ),
        const SizedBox(height: 4),
        Text(
          'Presets fill the switches below — review the resulting '
          'permissions before saving.',
          style: Theme.of(
            context,
          ).textTheme.bodySmall?.copyWith(color: AppColors.muted),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final preset in StaffPermissionPresets.all)
              FilterChip(
                label: Text(preset.label),
                selected: activePreset?.id == preset.id,
                visualDensity: VisualDensity.compact,
                onSelected: (enabled) => _applyPreset(preset, enabled),
              ),
          ],
        ),
        const SizedBox(height: 6),
        for (final group in StaffPermissionLabels.groups) ...[
          const SizedBox(height: 10),
          Text(
            group.title,
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
              color: AppColors.muted,
            ),
          ),
          const SizedBox(height: 2),
          Container(
            decoration: BoxDecoration(
              border: Border.all(color: AppColors.line),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              children: [
                for (final entry in group.entries)
                  SwitchListTile(
                    value: selected.contains(entry.id),
                    onChanged: (enabled) => _toggle(entry.id, enabled),
                    dense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 2,
                    ),
                    title: Text(
                      entry.label,
                      style: const TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    subtitle: Text(
                      entry.id,
                      style: TextStyle(fontSize: 10.5, color: AppColors.muted),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
