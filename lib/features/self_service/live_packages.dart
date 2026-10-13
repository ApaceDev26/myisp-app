import 'package:flutter/material.dart';

import '../../core/models/tenant.dart';
import '../../core/models/models.dart';

import '../../core/services/app_state.dart';
import '../../core/widgets/components.dart';
import '../../core/widgets/async_panel.dart';
import 'portal_screens.dart';

class LivePackages extends StatelessWidget {
  const LivePackages({super.key});
  @override
  Widget build(BuildContext context) {
    final api = AppScope.of(context).service;
    return PageBody(
      children: [
        const SectionTitle('Internet Packages'),
        AsyncPanel(
          load: () async {
            try {
              return await api.currentPackage();
            } on PortalFailure catch (e) {
              if (e.message == 'No package assigned.') {
                return const Plan('No package assigned', 0, 0, 0);
              }
              rethrow;
            }
          },
          builder: (current) => AsyncPanel(
            load: api.packages,
            empty: (v) => v.isEmpty,
            emptyLabel: 'No packages available',
            builder: (items) => Column(
              children: [
                for (final p in items)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (p.popular)
                        const Align(
                          alignment: Alignment.centerLeft,
                          child: StatusBadge(
                            'Popular',
                            color: AppColors.purple,
                          ),
                        ),
                      PackageCard(
                        p,
                        current: p.id == current.id,
                        onTap: p.id == current.id
                            ? null
                            : () => openPage(
                                context,
                                PortalPage(
                                  p.price > current.price
                                      ? 'Upgrade Package'
                                      : p.price < current.price
                                      ? 'Downgrade Request'
                                      : 'Change Package',
                                  children: [
                                    InfoCard(
                                      child: DetailRows({
                                        'Current Package': current.name,
                                        'Selected Package': p.name,
                                        'New Price':
                                            '${money(p.price)} / ${p.billingPeriod}',
                                        'Speed Difference':
                                            '${p.download - current.download} Mbps',
                                        'Description': p.description,
                                      }),
                                    ),
                                    const Text(
                                      'Your current package stays active until your ISP approves and applies this request.',
                                    ),
                                    const SizedBox(height: 20),
                                    RemoteActionButton(
                                      'Request package change',
                                      action: () async {
                                        await api.requestPackageChange(p.id);
                                      },
                                    ),
                                  ],
                                ),
                              ),
                      ),
                      Text(p.description),
                      Text('${money(p.price)} / ${p.billingPeriod}'),
                      const SizedBox(height: 16),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
