import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';

/// Display label + color for an invoice status label produced by
/// `IspInvoiceStatus.labelOf`.
///
/// Paid reads green, Partial blue, Unpaid purple, Overdue red, and every
/// non-collectible/unknown state (Cancelled, Void, Waived, Other) stays
/// muted — an unknown status is never dressed up as a positive one.
(String, Color) invoiceStatusStyle(String label) {
  final color = switch (label) {
    'Paid' => AppColors.green,
    'Partial' => AppColors.blue,
    'Unpaid' => AppColors.purple,
    'Overdue' => AppColors.red,
    _ => AppColors.muted,
  };
  return (label, color);
}
