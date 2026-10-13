import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';

/// Display label + color for a payment status label produced by
/// `IspPaymentStatus.labelOf`.
///
/// Successful reads green, Failed red, Refunded purple and Reversed blue;
/// every other state (Cancelled, Void, Other) stays muted — an unknown
/// status is never dressed up as a positive one.
(String, Color) paymentStatusStyle(String label) {
  final color = switch (label) {
    'Successful' => AppColors.green,
    'Failed' => AppColors.red,
    'Refunded' => AppColors.purple,
    'Reversed' => AppColors.blue,
    _ => AppColors.muted,
  };
  return (label, color);
}
