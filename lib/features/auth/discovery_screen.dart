import 'package:flutter/material.dart';

import '../../core/services/app_state.dart';
import '../../core/widgets/async_panel.dart';

class DiscoveryScreen extends StatefulWidget {
  const DiscoveryScreen({super.key});
  @override
  State<DiscoveryScreen> createState() => _DiscoveryScreenState();
}

class _DiscoveryScreenState extends State<DiscoveryScreen> {
  final code = TextEditingController();
  @override
  void dispose() {
    code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Icon(
                  Icons.hub_outlined,
                  size: 76,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(height: 24),
                Text(
                  s.branding.name,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
                const SizedBox(height: 12),
                const Text(
                  'Your connection starts here',
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 32),
                TextField(
                  controller: code,
                  textCapitalization: TextCapitalization.characters,
                  decoration: const InputDecoration(
                    labelText: 'ISP Code',
                    hintText: 'Enter the code from your provider',
                    prefixIcon: Icon(Icons.business_outlined),
                  ),
                ),
                const SizedBox(height: 18),
                RemoteActionButton(
                  'Continue',
                  action: () => s.selectTenant(code.text),
                ),
                const SizedBox(height: 12),
                const OutlinedButton(
                  onPressed: null,
                  child: Text('Scan QR — coming soon'),
                ),
                const Text(
                  'You can also paste a myisp://tenant/ link.',
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class StartupScreen extends StatelessWidget {
  const StartupScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: s.startupError == null
                ? const CircularProgressIndicator()
                : ServiceState(message: s.startupError!, onRetry: s.initialize),
          ),
        ),
      ),
    );
  }
}

class UnavailableTenantScreen extends StatelessWidget {
  const UnavailableTenantScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final b = s.branding.values;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.business_outlined, size: 56),
                Text(
                  s.branding.name,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 16),
                const Text(
                  'Your provider is temporarily unavailable. Contact your ISP for help.',
                  textAlign: TextAlign.center,
                ),
                if (b['support_phone'] != null)
                  SelectableText(b['support_phone'].toString()),
                if (b['support_email'] != null)
                  SelectableText(b['support_email'].toString()),
                TextButton(onPressed: s.initialize, child: const Text('Retry')),
                TextButton(
                  onPressed: s.changeIsp,
                  child: const Text('Change ISP'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
