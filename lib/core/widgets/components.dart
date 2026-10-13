import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../models/models.dart';
import '../utils/format.dart';
export '../theme/app_theme.dart';
export '../utils/format.dart';

class InfoCard extends StatelessWidget {
  const InfoCard({super.key, required this.child, this.padding = 18});
  final Widget child;
  final double padding;
  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: AppSpacing.md + 2),
    padding: EdgeInsets.all(padding),
    decoration: BoxDecoration(
      color: AppColors.white,
      borderRadius: BorderRadius.circular(AppRadius.xl),
      boxShadow: AppShadow.soft,
    ),
    child: Material(color: Colors.transparent, child: child),
  );
}

/// Compact stat/KPI tile used by dashboards and summaries: icon, value
/// (scales down instead of overflowing) and a two-line label. One fixed
/// height keeps every grid row aligned at any width.
class StatCard extends StatelessWidget {
  const StatCard({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    this.color = AppColors.blue,
  });

  final String label, value;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(AppSpacing.md),
    decoration: BoxDecoration(
      color: AppColors.white,
      borderRadius: BorderRadius.circular(AppRadius.lg),
      boxShadow: AppShadow.soft,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(icon, size: 16, color: color),
        const SizedBox(height: AppSpacing.sm - 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            value,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: AppColors.navy,
            ),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 10.5,
            height: 1.2,
            color: AppColors.muted,
          ),
        ),
      ],
    ),
  );
}

class PrimaryButton extends StatelessWidget {
  const PrimaryButton(this.label, {super.key, required this.onPressed});
  final String label;
  final VoidCallback? onPressed;
  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: FilledButton(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: Theme.of(context).colorScheme.primary,
        foregroundColor: AppColors.white,
        padding: const EdgeInsets.symmetric(vertical: 17),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      child: Text(
        label,
        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
      ),
    ),
  );
}

class StatusBadge extends StatelessWidget {
  const StatusBadge(this.text, {super.key, this.color = AppColors.green});
  final String text;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .1),
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(
      text,
      style: TextStyle(color: color, fontSize: 11, fontWeight: FontWeight.w700),
    ),
  );
}

class IconBubble extends StatelessWidget {
  const IconBubble(this.icon, {super.key, this.color = AppColors.blue});
  final IconData icon;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(11),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .09),
      shape: BoxShape.circle,
    ),
    child: Icon(icon, color: color, size: 24),
  );
}

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.title, {super.key, this.onViewAll});
  final String title;
  final VoidCallback? onViewAll;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 10, top: 4),
    child: Row(
      children: [
        // Shared section-header language: a small blue accent bar plus the
        // title, so every module starts sections the same way.
        Container(
          width: 4,
          height: 16,
          decoration: BoxDecoration(
            color: AppColors.blue,
            borderRadius: BorderRadius.circular(AppRadius.sm),
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Text(title, style: Theme.of(context).textTheme.titleMedium),
        ),
        if (onViewAll != null)
          TextButton(onPressed: onViewAll, child: const Text('View All')),
      ],
    ),
  );
}

class ActionTile extends StatelessWidget {
  const ActionTile(
    this.label,
    this.icon,
    this.onTap, {
    super.key,
    this.color = AppColors.blue,
    this.filled = false,
  });
  final String label;
  final IconData icon;
  final VoidCallback onTap;
  final Color color;
  final bool filled;
  @override
  Widget build(BuildContext context) => Material(
    color: filled ? color : AppColors.white,
    borderRadius: BorderRadius.circular(17),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(17),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 4),
        child: Column(
          children: [
            Icon(icon, color: filled ? AppColors.white : color, size: 27),
            const SizedBox(height: 10),
            Text(
              label,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: filled ? AppColors.white : AppColors.navy,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class GradientHeader extends StatelessWidget {
  const GradientHeader({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    padding: const EdgeInsets.fromLTRB(22, 24, 22, 24),
    decoration: BoxDecoration(
      gradient: LinearGradient(
        colors: [
          Theme.of(context).colorScheme.tertiary,
          Theme.of(context).colorScheme.primary,
          Theme.of(context).colorScheme.secondary,
        ],
        begin: Alignment.bottomLeft,
        end: Alignment.topRight,
      ),
      borderRadius: const BorderRadius.vertical(bottom: Radius.circular(30)),
    ),
    child: child,
  );
}

class UsageChart extends StatelessWidget {
  const UsageChart(this.values, {super.key});
  final List<double> values;
  @override
  Widget build(BuildContext context) {
    final max = values.fold<double>(1, (a, b) => a > b ? a : b);
    return Semantics(
      label: 'Daily usage in gigabytes: ${values.join(', ')}',
      child: SizedBox(
        height: 82,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (var i = 0; i < values.length; i++)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 3),
                  child: Container(
                    height: 74 * values[i] / max,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(4),
                      color: (i % 3 == 0 ? AppColors.blue : AppColors.cyan)
                          .withValues(alpha: .55),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class InvoiceItem extends StatelessWidget {
  const InvoiceItem(this.invoice, {super.key, required this.onTap});
  final Invoice invoice;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: EdgeInsets.zero,
    onTap: onTap,
    leading: const IconBubble(
      Icons.description_outlined,
      color: AppColors.purple,
    ),
    title: Text(
      invoice.id,
      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
    ),
    subtitle: Text(
      dateLabel(invoice.date),
      style: const TextStyle(fontSize: 11, color: AppColors.muted),
    ),
    trailing: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          money(invoice.amount),
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        StatusBadge(
          invoice.status ?? (invoice.paid ? 'Paid' : 'Due'),
          color: invoice.paid ? AppColors.green : AppColors.red,
        ),
      ],
    ),
  );
}

class PaymentItem extends StatelessWidget {
  const PaymentItem(this.payment, {super.key});
  final Payment payment;
  @override
  Widget build(BuildContext context) => ListTile(
    contentPadding: EdgeInsets.zero,
    leading: const IconBubble(Icons.currency_exchange, color: AppColors.green),
    title: Text(
      dateLabel(payment.date),
      style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
    ),
    subtitle: Text(
      payment.method,
      style: const TextStyle(fontSize: 11, color: AppColors.muted),
    ),
    trailing: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          money(payment.amount),
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        Text(
          // Server-authoritative status; demo fixtures default to Successful.
          payment.status,
          style: TextStyle(
            color:
                [
                  'successful',
                  'verified',
                ].contains(payment.status.toLowerCase())
                ? AppColors.green
                : AppColors.muted,
            fontSize: 11,
          ),
        ),
      ],
    ),
  );
}

class PackageCard extends StatelessWidget {
  const PackageCard(this.plan, {super.key, this.current = false, this.onTap});
  final Plan plan;
  final bool current;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => InfoCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                plan.name,
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            if (current) const StatusBadge('Active'),
          ],
        ),
        const SizedBox(height: 18),
        Row(
          children: [
            const Icon(Icons.wifi, color: AppColors.cyan, size: 45),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${plan.download} Mbps',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const Text(
                    'Unlimited possibilities',
                    style: TextStyle(color: AppColors.muted, fontSize: 12),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        Row(
          children: [
            Expanded(
              child: Text(
                '↓ ${plan.download} Mbps download',
                style: const TextStyle(fontSize: 12),
              ),
            ),
            Expanded(
              child: Text(
                '↑ ${plan.upload} Mbps upload',
                style: const TextStyle(fontSize: 12),
              ),
            ),
          ],
        ),
        if (onTap != null) ...[
          const SizedBox(height: 16),
          PrimaryButton(
            '${money(plan.price)} / month  •  Select',
            onPressed: onTap,
          ),
        ],
      ],
    ),
  );
}

class PageBody extends StatelessWidget {
  const PageBody({super.key, required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    padding: const EdgeInsets.all(18),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    ),
  );
}

void openPage(BuildContext context, Widget page) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
void demoNotice(BuildContext context, String title, String message) =>
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Got it'),
          ),
        ],
      ),
    );
