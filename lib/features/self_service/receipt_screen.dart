import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/models/models.dart';
import '../../core/services/app_state.dart';
import '../../core/widgets/components.dart';
import '../../core/widgets/async_panel.dart';
import 'portal_screens.dart';
import '../../core/services/external_links.dart';

class ReceiptScreen extends StatelessWidget {
  const ReceiptScreen(this.payment, {super.key});
  final Payment payment;
  @override
  Widget build(BuildContext context) => PortalPage(
    'Receipt Details',
    children: [
      InfoCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              money(payment.amount),
              style: Theme.of(context).textTheme.titleLarge,
            ),
            StatusBadge(payment.status),
            DetailRows({
              'Receipt ID': payment.id.isEmpty ? null : payment.id,
              'Transaction ID': payment.transactionId,
              'Payment method': payment.method,
              'Payment date': dateLabel(payment.date),
              'Related invoice': payment.billId,
            }),
          ],
        ),
      ),
      DocumentAction(payment.id, receipt: true),
    ],
  );
}

class DocumentAction extends StatelessWidget {
  const DocumentAction(this.id, {super.key, this.receipt = false});
  final String id;
  final bool receipt;
  @override
  Widget build(BuildContext context) => RemoteActionButton(
    'Get document link',
    action: () async {
      final url = await AppScope.of(context).service
          .documentUrl(id, receipt: receipt);
      if (url.scheme != 'https') throw StateError('Invalid document URL');
      if (!context.mounted) return;
      await showDialog<void>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Download / share document'),
          content: SelectableText(url.toString()),
          actions: [
            RemoteActionButton(
              "Open document",
              action: () => openExternal(url),
            ),
            TextButton(
              onPressed: () =>
                  Clipboard.setData(ClipboardData(text: url.toString())),
              child: const Text('Copy link'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(c),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    },
  );
}
