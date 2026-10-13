import '../models/tenant.dart';

import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:flutter/material.dart';

import 'components.dart';
import '../services/portal_service.dart';
import '../services/app_state.dart';
import '../localization/app_strings.dart';

class AsyncPanel<T> extends StatefulWidget {
  const AsyncPanel({
    super.key,
    required this.load,
    required this.builder,
    this.empty,
    this.emptyLabel = 'No data available',
  });
  final Future<T> Function() load;
  final Widget Function(T) builder;
  final bool Function(T)? empty;
  final String emptyLabel;
  @override
  State<AsyncPanel<T>> createState() => _AsyncPanelState<T>();
}

class _AsyncPanelState<T> extends State<AsyncPanel<T>> {
  late Future<T> future;
  @override
  void initState() {
    super.initState();
    future = Future.sync(widget.load);
  }

  void retry() {
    final next = Future.sync(widget.load);
    setState(() {
      future = next;
    });
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<T>(
    future: future,
    builder: (context, s) {
      if (s.connectionState != ConnectionState.done) {
        return const LoadingCards();
      }
      if (s.hasError) {
        return ServiceState(
          message: s.error is PortalFailure
              ? (s.error as PortalFailure).message
              : s.error is ServiceUnavailable
              ? 'Your ISP has not connected this service yet. Please try again later.'
              : 'Unable to connect or access this data. Check your connection and retry.',
          onRetry: retry,
        );
      }
      if (!s.hasData || widget.empty?.call(s.data as T) == true) {
        return ServiceState(
          message: widget.emptyLabel,
          onRetry: retry,
          empty: true,
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerRight,
            child: IconButton(
              tooltip: 'Refresh',
              onPressed: retry,
              icon: const Icon(Icons.refresh, size: 20),
            ),
          ),
          widget.builder(s.data as T),
        ],
      );
    },
  );
}

class LoadingCards extends StatelessWidget {
  const LoadingCards({super.key});
  @override
  Widget build(BuildContext context) => Semantics(
    label: AppStrings.text(context, 'Loading'),
    child: Column(
      children: [
        const LinearProgressIndicator(),
        for (var i = 0; i < 3; i++)
          Padding(
            padding: const EdgeInsets.only(top: 14),
            child: Container(
              height: 90,
              decoration: BoxDecoration(
                color: AppColors.line,
                borderRadius: BorderRadius.circular(18),
              ),
            ),
          ),
      ],
    ),
  );
}

class ServiceState extends StatelessWidget {
  const ServiceState({
    super.key,
    required this.message,
    this.onRetry,
    this.empty = false,
  });
  final String message;
  final VoidCallback? onRetry;
  final bool empty;
  @override
  Widget build(BuildContext context) => InfoCard(
    child: Column(
      children: [
        Icon(
          empty ? Icons.inbox_outlined : Icons.cloud_off_outlined,
          size: 36,
          color: AppColors.muted,
        ),
        const SizedBox(height: 14),
        Text(AppStrings.text(context, message), textAlign: TextAlign.center),
        if (onRetry != null)
          TextButton(
            onPressed: onRetry,
            child: Text(AppStrings.text(context, 'Retry')),
          ),
      ],
    ),
  );
}

class DashboardGate extends StatelessWidget {
  const DashboardGate({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    if (s.demoMode) return child;
    return FutureBuilder(
      future: s.loadDashboard(),
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const PageBody(children: [LoadingCards()]);
        }
        if (snapshot.hasError) {
          return PageBody(
            children: [
              ServiceState(
                message: snapshot.error is ServiceUnavailable
                    ? 'Your ISP has not connected this service yet. Please try again later.'
                    : 'Unable to load data. Please try again.',
                onRetry: () {
                  s.invalidateDashboard();
                },
              ),
            ],
          );
        }
        return child;
      },
    );
  }
}

class RemoteActionButton extends StatefulWidget {
  const RemoteActionButton(
    this.label, {
    super.key,
    required this.action,
    this.validate,
    this.onSuccess,
  });
  final String label;
  final Future<void> Function() action;
  final bool Function()? validate;
  final VoidCallback? onSuccess;
  @override
  State<RemoteActionButton> createState() => _RemoteActionButtonState();
}

class _RemoteActionButtonState extends State<RemoteActionButton> {
  bool busy = false;
  String? error;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (error != null)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Text(
            AppStrings.text(context, error!),
            style: const TextStyle(color: AppColors.red),
          ),
        ),
      PrimaryButton(
        busy
            ? AppStrings.text(context, 'Loading')
            : AppStrings.text(context, widget.label),
        onPressed: busy
            ? null
            : () async {
                if (widget.validate?.call() == false) return;
                setState(() {
                  busy = true;
                  error = null;
                });
                final messenger = ScaffoldMessenger.of(context);
                try {
                  await widget.action();
                  if (!mounted) return;
                  widget.onSuccess?.call();
                  if (context.mounted) {
                    messenger.showSnackBar(
                      const SnackBar(
                        content: Text('Request received by your ISP.'),
                      ),
                    );
                  }
                } catch (e) {
                  if (mounted) {
                    setState(
                      () => error = e is PortalFailure
                          ? e.message
                          : e is AuthException
                          ? 'Sign-in failed. Check your email and password.'
                          : e is PostgrestException && e.code == '42501'
                          ? 'Selected ISP does not match your account, or access is restricted.'
                          : e is ServiceUnavailable
                          ? 'Your ISP has not connected this service yet. Please try again later.'
                          : 'Unable to load data. Please try again.',
                    );
                  }
                } finally {
                  if (mounted) setState(() => busy = false);
                }
              },
      ),
    ],
  );
}

class FeatureGate extends StatelessWidget {
  const FeatureGate(this.feature, {super.key, required this.child});
  final String feature;
  final Widget child;
  @override
  Widget build(BuildContext context) => AppScope.of(context).feature(feature)
      ? child
      : const ServiceState(
          message: 'This feature is unavailable for your ISP.',
        );
}
