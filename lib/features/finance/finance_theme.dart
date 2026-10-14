import 'package:flutter/material.dart';

import '../../core/widgets/components.dart';

/// The My ISP finance identity: white cards on the app background with a
/// warm orange accent — compact, modern, never oversized. Scoped to the
/// finance feature so the rest of the app's blue theme stays untouched.
abstract final class FinanceColors {
  /// Primary orange (brand accent for finance surfaces).
  static const orange = Color(0xFFF97316);

  /// Deeper orange for pressed/emphasis states.
  static const deep = Color(0xFFEA580C);

  /// Tinted surface for soft highlights (badges, chips, bar tracks).
  static const soft = Color(0xFFFFF3E6);

  /// Hairline border for the white cards.
  static const line = Color(0xFFF2E4D8);
}

/// One compact white stat card with an orange accent bar — the finance
/// workspace's signature block. Deliberately dense (no oversized hero
/// cards, no wasted vertical space) so three of them fit side by side on
/// a phone.
class FinanceStatCard extends StatelessWidget {
  const FinanceStatCard({
    super.key,
    required this.label,
    required this.value,
    this.caption,
    this.icon,
    this.tone = FinanceColors.orange,
    this.positive,
    this.onTap,
  });

  final String label;
  final String value;
  final String? caption;
  final IconData? icon;
  final Color tone;

  /// Null = no sign colouring; true = positive money (green), false =
  /// negative money (red). Only ever derived from a backend value — a
  /// net position of zero stays neutral.
  final bool? positive;

  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final Color valueColor = positive == null
        ? AppColors.navy
        : positive!
        ? AppColors.green
        : AppColors.red;
    final card = Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: FinanceColors.line),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0F101638),
            blurRadius: 8,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          if (icon != null) ...[
            Container(
              width: 30,
              height: 30,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: FinanceColors.soft,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Icon(icon, size: 17, color: tone),
            ),
            const SizedBox(width: 10),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: AppColors.muted,
                    letterSpacing: .2,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: valueColor,
                  ),
                ),
                if (caption != null && caption!.isNotEmpty) ...[
                  const SizedBox(height: 1),
                  Text(
                    caption!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 10.5,
                      color: AppColors.muted,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
    if (onTap == null) return card;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: card,
    );
  }
}
