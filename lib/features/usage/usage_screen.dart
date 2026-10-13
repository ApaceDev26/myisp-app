import 'package:flutter/material.dart';

import '../../core/widgets/components.dart';
import '../../core/services/app_state.dart';
import '../self_service/dashboard_extras.dart';

class UsageSummary extends StatelessWidget {
  const UsageSummary({super.key});
  @override
  Widget build(BuildContext context) {
    final u = AppScope.of(context).repository.usage;
    return InfoCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SectionTitle('This Month Usage'),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${u.total.toStringAsFixed(1)} GB',
                      style: const TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const Text(
                      'of Unlimited',
                      style: TextStyle(color: AppColors.muted, fontSize: 12),
                    ),
                  ],
                ),
              ),
              StatusBadge(
                'Avg. ${u.average.toStringAsFixed(1)} GB/day',
                color: AppColors.blue,
              ),
            ],
          ),
          const SizedBox(height: 16),
          UsageChart(u.daily),
        ],
      ),
    );
  }
}

class UsageScreen extends StatelessWidget {
  const UsageScreen({super.key});
  @override
  Widget build(BuildContext context) {
    if (!AppScope.of(context).demoMode) {
      return Scaffold(
        appBar: AppBar(title: const Text('Connection information')),
        body: const PageBody(
          children: [
            Text('Usage and uptime telemetry are not available yet.'),
            ConnectionDetailsCard(),
          ],
        ),
      );
    }
    final u = AppScope.of(context).repository.usage;
    return Scaffold(
      appBar: AppBar(title: const Text('Data Usage')),
      body: PageBody(
        children: [
          const UsageSummary(),
          const ConnectionDetailsCard(),
          InfoCard(
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    children: [
                      const IconBubble(Icons.south, color: AppColors.cyan),
                      const SizedBox(height: 12),
                      Text('${(u.total - u.uploadGb).toStringAsFixed(1)} GB'),
                      const Text('Download'),
                    ],
                  ),
                ),
                Expanded(
                  child: Column(
                    children: [
                      const IconBubble(Icons.north, color: AppColors.purple),
                      const SizedBox(height: 12),
                      Text('${u.uploadGb.toStringAsFixed(1)} GB'),
                      const Text('Upload'),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SectionTitle('Daily usage'),
          InfoCard(
            child: Column(
              children: [
                for (var i = 0; i < u.daily.length; i++)
                  ListTile(
                    dense: true,
                    title: Text('Day ${i + 1}'),
                    trailing: Text('${u.daily[i].toStringAsFixed(1)} GB'),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
