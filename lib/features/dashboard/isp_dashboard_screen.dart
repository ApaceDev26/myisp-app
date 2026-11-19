import 'package:flutter/material.dart';

import '../../core/localization/app_strings.dart';
import '../../core/models/isp_customer_mutations.dart';
import '../../core/models/isp_dashboard.dart';
import '../../core/models/isp_record_payment.dart';
import '../../core/models/tenant.dart';
import '../../core/models/user_context.dart';
import '../../core/services/app_state.dart';
import '../../core/services/portal_service.dart';
import '../../core/widgets/async_panel.dart';
import '../../core/widgets/components.dart';
import '../../navigation/module_scaffold.dart';
import '../../navigation/route_guard.dart';
import '../customers/customer_form_screen.dart';
import '../due/isp_due_screen.dart';
import '../network/upstream_bandwidth.dart';
import '../payments/record_payment_selector_screen.dart';

/// Tenant-scoped operational dashboard of the ISP workspace.
///
/// Replaces the former `tenant.dashboard` placeholder with live, aggregated
/// data from [AppState.loadIspDashboard]. Every metric is optional: values
/// the backend cannot supply are omitted or rendered as an em dash, never
/// fabricated. Loading, error (with retry), empty and partial states are all
/// handled here without a second state framework.
class IspDashboardScreen extends StatelessWidget {
  const IspDashboardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    // Root module header: ONE header system inside the shell — the page
    // title 'Dashboard' + refresh sit inline under the brand header
    // (never a second AppBar, never a duplicated branding line).
    return ModuleScaffold(
      title: 'Dashboard',
      actions: [
        IconButton(
          tooltip: AppStrings.text(context, 'Refresh'),
          icon: const Icon(Icons.refresh, size: 22),
          onPressed: state.invalidateIspDashboard,
        ),
      ],
      body: RefreshIndicator(
        onRefresh: () async {
          // Invalidate first so a failed refresh replaces the visible state
          // with the retry action instead of silently keeping stale data.
          state.invalidateIspDashboard();
          try {
            await state.loadIspDashboard(refresh: true);
          } catch (_) {
            // The rebuild picks up the cached failure and renders retry.
          }
        },
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 24),
          child: FutureBuilder<IspDashboardSnapshot>(
            future: state.loadIspDashboard(),
            builder: (context, snapshot) {
              if (snapshot.connectionState != ConnectionState.done) {
                return const LoadingCards();
              }
              if (snapshot.hasError) {
                final error = snapshot.error;
                return ServiceState(
                  message: error is PortalFailure
                      ? error.message
                      : error is ServiceUnavailable
                      ? 'Your ISP has not connected this service yet. '
                            'Please try again later.'
                      : 'Unable to load data. Please try again.',
                  onRetry: state.invalidateIspDashboard,
                );
              }
              final data = snapshot.data;
              if (data == null || !data.hasData) {
                return ServiceState(
                  message:
                      'No dashboard data is available yet. It appears as '
                      'soon as your ISP plan enables these modules.',
                  onRetry: state.invalidateIspDashboard,
                  empty: true,
                );
              }
              return _IspDashboardBody(data: data, state: state);
            },
          ),
        ),
      ),
    );
  }
}

class _IspDashboardBody extends StatelessWidget {
  const _IspDashboardBody({required this.data, required this.state});

  final IspDashboardSnapshot data;
  final AppState state;

  @override
  Widget build(BuildContext context) {
    final role = state.userContext?.role.label ?? AppRole.unknown.label;
    final payments = data.recentPayments;
    final customers = data.recentCustomers;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Compact welcome banner — restrained tint, never a heavy hero.
        Container(
          margin: const EdgeInsets.only(bottom: AppSpacing.md + 2),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                AppColors.blue.withValues(alpha: .10),
                AppColors.cyan.withValues(alpha: .08),
              ],
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
            ),
            borderRadius: BorderRadius.circular(AppRadius.xl),
            boxShadow: AppShadow.soft,
          ),
          child: Row(
            children: [
              const IconBubble(Icons.router_outlined),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      AppStrings.text(context, 'Welcome back'),
                      style: Theme.of(context).textTheme.titleMedium,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'Updated ${dateLabel(data.generatedAt)}',
                      style: const TextStyle(
                        fontSize: 11,
                        color: AppColors.muted,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              StatusBadge(role),
            ],
          ),
        ),
        ..._kpiSection(context),
        ..._upstreamSection(context),
        ..._quickActions(context),
        if (payments != null) ..._paymentSection(context, payments),
        if (customers != null) ..._customerSection(context, customers),
      ],
    );
  }

  // ---------------------------------------------------------------------
  // Live upstream bandwidth. Visibility matches the server: owner/admin, or an
  // explicit network.view / mikrotik.view / olt.view grant. The card is absent
  // (not disabled) for anyone else, and the package must include MikroTik.
  // ---------------------------------------------------------------------
  List<Widget> _upstreamSection(BuildContext context) {
    final ctx = state.userContext;
    if (ctx == null) return const <Widget>[];
    final permitted =
        ctx.role == AppRole.ispAdmin ||
        ctx.permissions.contains('network.view') ||
        ctx.permissions.contains('mikrotik.view') ||
        ctx.permissions.contains('olt.view');
    if (!permitted || !state.feature('mikrotik')) return const <Widget>[];
    return const [
      SectionTitle('Upstream Bandwidth'),
      UpstreamBandwidthCard(),
    ];
  }

  // ---------------------------------------------------------------------
  // Quick actions: rendered ONLY when the existing access model allows the
  // action (CustomerMutationAccess / RecordPaymentAccess / RouteGuard).
  // A denied action is absent entirely — never disabled or placeholdered.
  // ---------------------------------------------------------------------
  List<Widget> _quickActions(BuildContext context) {
    final ctx = state.userContext;
    final actions = <Widget>[];
    if (RouteGuard.decideById(ctx, 'tenant.customers').allowed &&
        CustomerMutationAccess.canCreate(ctx)) {
      actions.add(
        ActionTile(
          AppStrings.text(context, 'Add Customer'),
          Icons.person_add_alt_outlined,
          () => openPage(context, const CustomerFormScreen()),
        ),
      );
    }
    if (RouteGuard.decideById(ctx, 'tenant.record_payment').allowed &&
        RecordPaymentAccess.canRecord(ctx)) {
      actions.add(
        ActionTile(
          AppStrings.text(context, 'Record Payment'),
          Icons.add_card_outlined,
          // Smart flow: opens the lightweight invoice selector — never a
          // blank RecordPaymentScreen and never the billing list.
          () => openPage(context, const RecordPaymentSelectorScreen()),
          color: AppColors.green,
        ),
      );
    }
    if (RouteGuard.decideById(ctx, 'tenant.due').allowed) {
      actions.add(
        ActionTile(
          AppStrings.text(context, 'View Due'),
          Icons.schedule_outlined,
          () => openPage(context, const IspDueScreen()),
          color: AppColors.purple,
        ),
      );
    }
    if (actions.isEmpty) return const <Widget>[];
    return [
      const Padding(
        padding: EdgeInsets.only(bottom: 8, top: 6),
        child: SectionTitle('Quick Actions'),
      ),
      InfoCard(
        padding: 10,
        // IntrinsicHeight + stretch: every action tile shares ONE height
        // at any width (labels may wrap to different line counts), so the
        // icons and labels stay aligned on 320 px phones and tablets.
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < actions.length; i++) ...[
                if (i > 0) const SizedBox(width: AppSpacing.sm),
                Expanded(child: actions[i]),
              ],
            ],
          ),
        ),
      ),
    ];
  }

  // ---------------------------------------------------------------------
  // KPI overview: only metrics the backend actually supplied are rendered,
  // ordered by operational priority (customers → money → everything else).
  // ---------------------------------------------------------------------
  List<Widget> _kpiSection(BuildContext context) {
    final cards = <_Kpi>[
      if (data.totalCustomers != null)
        _Kpi(
          'Total Customers',
          '${data.totalCustomers}',
          Icons.people_outline,
          AppColors.blue,
        ),
      if (data.activeCustomers != null)
        _Kpi(
          'Active Customers',
          '${data.activeCustomers}',
          Icons.check_circle_outline,
          AppColors.green,
        ),
      if (data.outstandingDue != null)
        _Kpi(
          'Outstanding Due',
          money(data.outstandingDue!),
          Icons.pending_actions_outlined,
          AppColors.purple,
        ),
      if (data.collectedThisMonth != null)
        _Kpi(
          'Current Month Collected',
          money(data.collectedThisMonth!),
          Icons.payments_outlined,
          AppColors.green,
        ),
      if (data.suspendedCustomers != null)
        _Kpi(
          'Suspended Customers',
          '${data.suspendedCustomers}',
          Icons.person_off_outlined,
          AppColors.red,
        ),
      if (data.inactiveCustomers != null)
        _Kpi(
          'Inactive Customers',
          '${data.inactiveCustomers}',
          Icons.person_remove_outlined,
          AppColors.muted,
        ),
      if (data.billedThisMonth != null)
        _Kpi(
          'Current Month Billed',
          money(data.billedThisMonth!),
          Icons.receipt_long_outlined,
          AppColors.blue,
        ),
      if (data.overdueAmount != null)
        _Kpi(
          'Overdue Amount',
          money(data.overdueAmount!),
          Icons.error_outline,
          AppColors.red,
        ),
      if (data.billedThisMonth != null && data.collectedThisMonth != null)
        _Kpi(
          'Collection Rate',
          // Safe unavailable state when billed is zero (no division occurs).
          data.collectionRate == null
              ? '—'
              : '${data.collectionRate!.toStringAsFixed(1)}%',
          Icons.percent,
          AppColors.cyan,
        ),
      if (data.activePackages != null)
        _Kpi(
          'Active Packages',
          '${data.activePackages}',
          Icons.wifi,
          AppColors.cyan,
        ),
      if (data.newCustomersThisMonth != null)
        _Kpi(
          'New Customers This Month',
          '${data.newCustomersThisMonth}',
          Icons.person_add_alt_outlined,
          AppColors.blue,
        ),
      if (data.openTickets != null)
        _Kpi(
          'Open Support Tickets',
          '${data.openTickets}',
          Icons.headset_mic_outlined,
          AppColors.purple,
        ),
      if (data.pendingServiceRequests != null)
        _Kpi(
          'Pending Service Requests',
          '${data.pendingServiceRequests}',
          Icons.engineering_outlined,
          AppColors.cyan,
        ),
    ];
    if (cards.isEmpty) return const <Widget>[];
    return [
      const Padding(
        padding: EdgeInsets.only(bottom: 8),
        child: SectionTitle('Overview'),
      ),
      LayoutBuilder(
        builder: (context, constraints) {
          final columns = constraints.maxWidth >= 720 ? 4 : 2;
          final cardWidth =
              (constraints.maxWidth - (columns - 1) * 12) / columns;
          return GridView.count(
            crossAxisCount: columns,
            // Fixed card height (~100px) at any width: no overflow on
            // narrow phones or wide tablets.
            childAspectRatio: cardWidth / 100,
            crossAxisSpacing: 12,
            mainAxisSpacing: 12,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            children: [
              for (final card in cards)
                StatCard(
                  label: card.label,
                  value: card.value,
                  icon: card.icon,
                  color: card.color,
                ),
            ],
          );
        },
      ),
    ];
  }

  // ---------------------------------------------------------------------
  // Recent activity: capped at 5 rows, compact and skimmable.
  // ---------------------------------------------------------------------
  List<Widget> _paymentSection(
    BuildContext context,
    List<IspRecentPayment> payments,
  ) => [
    SectionTitle(AppStrings.text(context, 'Recent Payments')),
    if (payments.isEmpty)
      const _EmptyLine('No recent payments yet.')
    else
      InfoCard(
        padding: 12,
        child: Column(
          children: [
            for (var i = 0; i < payments.length; i++) ...[
              if (i > 0) const Divider(height: 14, color: AppColors.line),
              _paymentRow(context, payments[i]),
            ],
          ],
        ),
      ),
  ];

  Widget _paymentRow(BuildContext context, IspRecentPayment payment) {
    final title = payment.customerName?.isNotEmpty == true
        ? payment.customerName!
        : payment.customerId != null && payment.customerId!.isNotEmpty
        ? _shortId(payment.customerId!)
        : AppStrings.text(context, 'Customer');
    final details = [
      if (payment.date != null) dateLabel(payment.date!),
      if (payment.method.isNotEmpty) payment.method,
      if (payment.status != null) payment.status!,
    ].join(' • ');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          const IconBubble(Icons.currency_exchange, color: AppColors.green),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  details.isEmpty ? '—' : details,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11, color: AppColors.muted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            money(payment.amount),
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
          ),
        ],
      ),
    );
  }

  List<Widget> _customerSection(
    BuildContext context,
    List<IspRecentCustomer> customers,
  ) => [
    SectionTitle(AppStrings.text(context, 'Recent Customers')),
    if (customers.isEmpty)
      const _EmptyLine('No customers yet.')
    else
      InfoCard(
        padding: 12,
        child: Column(
          children: [
            for (var i = 0; i < customers.length; i++) ...[
              if (i > 0) const Divider(height: 14, color: AppColors.line),
              _customerRow(context, customers[i]),
            ],
          ],
        ),
      ),
  ];

  Widget _customerRow(BuildContext context, IspRecentCustomer customer) {
    final title = customer.name.isNotEmpty
        ? customer.name
        : _shortId(customer.id);
    final details = [
      if (customer.packageName?.isNotEmpty == true) customer.packageName!,
      if (customer.joined != null) 'Joined ${dateLabel(customer.joined!)}',
    ].join(' • ');
    final style = _statusStyle(customer.status);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          const IconBubble(Icons.person_outline, color: AppColors.blue),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  details.isEmpty ? '—' : details,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11, color: AppColors.muted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          StatusBadge(style.$1, color: style.$2),
        ],
      ),
    );
  }

  /// Display-only mapping of existing backend statuses. Unknown values are
  /// shown as their own label with a neutral color — never as "Active".
  (String, Color) _statusStyle(String status) => switch (status) {
    'active' => ('Active', AppColors.green),
    'suspended' => ('Suspended', AppColors.red),
    'expired' => ('Expired', AppColors.red),
    'inactive' => ('Inactive', AppColors.muted),
    '' => ('Unknown', AppColors.muted),
    _ => (_humanize(status), AppColors.muted),
  };

  String _humanize(String value) => value
      .split('_')
      .map(
        (part) => part.isEmpty
            ? part
            : '${part[0].toUpperCase()}${part.substring(1)}',
      )
      .join(' ');

  String _shortId(String id) => id.length > 12 ? '${id.substring(0, 12)}…' : id;
}

class _Kpi {
  const _Kpi(this.label, this.value, this.icon, this.color);

  final String label, value;
  final IconData icon;
  final Color color;
}

class _EmptyLine extends StatelessWidget {
  const _EmptyLine(this.label);

  final String label;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Text(
      AppStrings.text(context, label),
      style: const TextStyle(fontSize: 12, color: AppColors.muted),
    ),
  );
}
