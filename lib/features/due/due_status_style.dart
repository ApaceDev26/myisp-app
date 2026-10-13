import 'package:flutter/material.dart';

import '../../core/models/isp_due.dart';
import '../../core/theme/app_theme.dart';

/// Display label + color for a collection-priority bucket produced by
/// `IspDueItem.bucket()`.
///
/// Severity is expressed carefully: due today is a neutral AMBER attention
/// tone (money owed, not yet late), every overdue bucket is red, and future
/// or undated invoices stay neutral — they owe money but are never dressed
/// up as overdue. Only the chip and the amounts carry the color; the screen
/// surface itself stays light.
(String, Color) dueStatusStyle(IspDueBucket bucket) {
  final color = switch (bucket) {
    IspDueBucket.dueToday => AppColors.amber,
    IspDueBucket.overdue1to6 => AppColors.red,
    IspDueBucket.overdue7to29 => AppColors.red,
    IspDueBucket.overdue30plus => AppColors.red,
    IspDueBucket.upcoming => AppColors.navy,
    IspDueBucket.noDueDate => AppColors.muted,
  };
  return (bucket.label, color);
}
