import 'package:flutter/material.dart';

import '../../core/models/isp_customers.dart';
import '../../core/theme/app_theme.dart';

/// Display label + color for the existing backend customer statuses.
///
/// Unknown or blank values always render as a neutral "Other" chip with a
/// muted color — they are never presented as Active. No new status values
/// are invented here.
(String, Color) customerStatusStyle(String status) {
  final normalized = IspCustomerStatus.normalize(status);
  final color = switch (normalized) {
    'active' => AppColors.green,
    'pending' || 'offline' => AppColors.amber,
    'suspended' || 'expired' || 'disconnected' => AppColors.red,
    _ => AppColors.muted,
  };
  return (IspCustomerStatus.labelOf(status), color);
}
