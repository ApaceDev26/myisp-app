import 'package:flutter/material.dart';

import '../core/models/isp_staff.dart';
import '../core/models/user_context.dart';
import '../features/billing/isp_billing_screen.dart';
import '../features/customers/customers_screen.dart';
import '../features/due/isp_due_screen.dart';
import '../features/dashboard/isp_dashboard_screen.dart';
import '../features/dashboard/platform_dashboard_screen.dart';
import '../features/expenses/expenses_screen.dart';
import '../features/finance/finance_workspace_screen.dart';
import '../features/account/workspace_profile_screen.dart';
import '../features/notifications/tenant_notifications_screen.dart';
import '../features/settings/tenant_settings_screen.dart';
import '../features/plans/platform_plans_screen.dart';
import '../features/plans/platform_subscriptions_screen.dart';
import '../features/packages/isp_packages_screen.dart';
import '../features/payments/isp_payments_screen.dart';
import '../features/payments/record_payment_selector_screen.dart';
import '../features/reports/platform_reports_screen.dart';
import '../features/reports/reports_home_screen.dart';
import '../features/staff/staff_list_screen.dart';
import '../features/staff/platform_staff_screen.dart';
import '../features/settings/platform_settings_screen.dart';
import '../features/support/isp_support_screen.dart';
import '../features/tenants/platform_tenants_screen.dart';
import 'route_guard.dart';

/// Workspace a shell belongs to: platform level (Super Admin) or ISP/tenant
/// level (ISP Admin and ISP staff). Customer and unknown roles never map to a
/// workspace.
enum AppWorkspace {
  platform('Super Admin'),
  tenant('ISP Workspace');

  const AppWorkspace(this.title);

  /// Human-readable workspace title used by the shell and drawer header.
  final String title;

  /// The single role → workspace mapping for the unified app.
  static AppWorkspace? of(AppRole role) => switch (role) {
    AppRole.superAdmin || AppRole.superAdminEmployee => AppWorkspace.platform,
    AppRole.ispAdmin || AppRole.ispEmployee => AppWorkspace.tenant,
    AppRole.customer || AppRole.unknown => null,
  };
}

/// One navigation entry of the unified app.
///
/// Visibility is decided centrally by [RouteGuard.decide] from:
/// allowed roles AND (for staff) permission AND plan feature AND tenant.
/// Never add screen-level role checks — extend this model instead.
@immutable
class AppNavigationItem {
  const AppNavigationItem({
    required this.id,
    required this.label,
    required this.icon,
    required this.allowedRoles,
    required this.screenBuilder,
    this.requiredPermission,
    this.requiredFeature,
    this.requiresTenant = true,
    this.primary = false,
    this.section,
    this.visibleInNav = true,
  });

  /// Stable identifier used for guarded direct navigation by id.
  final String id;

  /// Display label (also the bottom-navigation / drawer label).
  final String label;

  final IconData icon;

  /// Roles that may ever see this item. Any other role is denied.
  final Set<AppRole> allowedRoles;

  /// Builds the module screen. The route guard runs before this is invoked.
  final WidgetBuilder screenBuilder;

  /// Permission key enforced for staff roles ([AppRole.requiresExplicitPermission]).
  /// Full admin roles are admitted by role itself (the backend currently
  /// supplies no admin permission payload — see the phase report).
  final String? requiredPermission;

  /// Tenant/plan feature flag. Enforced for every role of the tenant: if the
  /// plan disables the module, nobody in that tenant sees it.
  final String? requiredFeature;

  /// Whether the item only makes sense with a verified tenant membership.
  /// Own-account items (Profile) and platform-level items set this to false.
  final bool requiresTenant;

  /// Eligible for the bottom navigation bar (capped so it never crowds).
  /// Non-primary items live in the More/Drawer section.
  final bool primary;

  /// Logical "More" drawer group (Operations / Team / Insights / Account).
  /// Null keeps the item in the ungrouped top block (the primary bar
  /// modules). The drawer skips groups that end up with no allowed item.
  final String? section;

  /// Whether this item is rendered as a menu entry at all. Routes with
  /// [visibleInNav] = false are real, guarded routes (decideById works,
  /// GuardedModule admits/denies them) that are opened through in-app
  /// flows instead of the navigation UI — e.g. the record-payment
  /// selector, which must never appear as a standalone menu entry.
  final bool visibleInNav;
}

/// The single registry of navigation entries per role.
abstract final class RoleNavigationConfig {
  /// All navigation entries of the app in display order. Ordered so each
  /// workspace's primary items appear first for its bottom navigation.
  static final List<AppNavigationItem> all = [
    // ---------------------------------------------------------------------
    // Super Admin workspace (platform level, no ISP tenant required).
    // ---------------------------------------------------------------------
    AppNavigationItem(
      id: 'platform.dashboard',
      label: 'Dashboard',
      icon: Icons.dashboard_outlined,
      allowedRoles: const {AppRole.superAdmin, AppRole.superAdminEmployee},
      requiredPermission: 'dashboard.view',
      requiresTenant: false,
      primary: true,
      screenBuilder: (_) => const PlatformDashboardScreen(),
    ),
    AppNavigationItem(
      id: 'platform.tenants',
      label: 'ISPs / Tenants',
      icon: Icons.apartment_outlined,
      allowedRoles: const {AppRole.superAdmin, AppRole.superAdminEmployee},
      // The platform RPC contract uses the exact grant `tenants` (the `.view`
      // suffix belongs to tenant-workspace permissions and is not accepted by
      // require_platform_permission).
      requiredPermission: 'tenants',
      requiresTenant: false,
      primary: true,
      screenBuilder: (_) => const PlatformTenantsScreen(),
    ),
    AppNavigationItem(
      id: 'platform.plans',
      label: 'Plans',
      icon: Icons.workspace_premium_outlined,
      allowedRoles: const {AppRole.superAdmin, AppRole.superAdminEmployee},
      requiredPermission: 'plans',
      requiresTenant: false,
      primary: true,
      screenBuilder: (_) => const PlatformPlansScreen(),
    ),
    AppNavigationItem(
      id: 'platform.subscriptions',
      label: 'Subscriptions',
      icon: Icons.receipt_long_outlined,
      allowedRoles: const {AppRole.superAdmin, AppRole.superAdminEmployee},
      requiredPermission: 'subscriptions',
      requiresTenant: false,
      section: 'Operations',
      screenBuilder: (_) => const PlatformSubscriptionsScreen(),
    ),
    AppNavigationItem(
      id: 'platform.staff',
      label: 'Platform Staff',
      icon: Icons.groups_outlined,
      allowedRoles: const {AppRole.superAdmin},
      requiresTenant: false,
      section: 'Team',
      screenBuilder: (_) => const PlatformStaffScreen(),
    ),
    AppNavigationItem(
      id: 'platform.reports',
      label: 'Reports',
      icon: Icons.analytics_outlined,
      allowedRoles: const {AppRole.superAdmin, AppRole.superAdminEmployee},
      requiredPermission: 'reports.view',
      requiresTenant: false,
      // Primary per the platform control-center nav: Dashboard, Tenants,
      // Plans, Reports, More. Profile lives in the More/Drawer section.
      primary: true,
      section: 'Insights',
      // Real platform-level Reports screen (Super Admin analytics):
      // platform overview metrics + automation health exceptions.
      screenBuilder: (_) => const PlatformReportsScreen(),
    ),
    AppNavigationItem(
      id: 'platform.settings',
      label: 'System Settings',
      icon: Icons.settings_outlined,
      allowedRoles: const {AppRole.superAdmin, AppRole.superAdminEmployee},
      // Platform settings uses `require_platform_permission('settings')`.
      requiredPermission: 'settings',
      requiresTenant: false,
      section: 'Account',
      screenBuilder: (_) => const PlatformSettingsScreen(),
    ),
    AppNavigationItem(
      id: 'platform.profile',
      label: 'Profile / Account',
      icon: Icons.person_outline,
      allowedRoles: const {AppRole.superAdmin, AppRole.superAdminEmployee},
      requiresTenant: false,
      section: 'Account',
      screenBuilder: (_) => const WorkspaceProfileScreen(platform: true),
    ),
    // ---------------------------------------------------------------------
    // ISP workspace (tenant scoped: admin + staff, always tenant bound).
    // ---------------------------------------------------------------------
    AppNavigationItem(
      id: 'tenant.dashboard',
      label: 'Dashboard',
      icon: Icons.dashboard_outlined,
      allowedRoles: const {AppRole.ispAdmin, AppRole.ispEmployee},
      requiredPermission: 'dashboard.view',
      primary: true,
      // First real ISP workspace module: tenant-scoped live operational
      // dashboard. The route guard above still decides who may open it.
      screenBuilder: (_) => const IspDashboardScreen(),
    ),
    AppNavigationItem(
      id: 'tenant.customers',
      label: 'Customers',
      icon: Icons.people_outline,
      allowedRoles: const {AppRole.ispAdmin, AppRole.ispEmployee},
      requiredPermission: 'customers.view',
      requiredFeature: 'customers',
      primary: true,
      // Real tenant-scoped customer management module (list + detail).
      // Route guard above still decides role/permission/feature access.
      screenBuilder: (_) => const IspCustomersScreen(),
    ),
    AppNavigationItem(
      id: 'tenant.packages',
      label: 'Packages',
      icon: Icons.wifi,
      allowedRoles: const {AppRole.ispAdmin, AppRole.ispEmployee},
      requiredPermission: 'packages.view',
      requiredFeature: 'packages',
      // Read-only tenant package catalog with the same permission and feature
      // gate as this navigation entry.
      screenBuilder: (_) => const IspPackagesScreen(),
    ),
    AppNavigationItem(
      id: 'tenant.billing',
      label: 'Billing & Invoices',
      icon: Icons.receipt_long_outlined,
      allowedRoles: const {AppRole.ispAdmin, AppRole.ispEmployee},
      requiredPermission: 'billing.view',
      requiredFeature: 'billing',
      // Primary per the ISP operational nav: Dashboard, Customers,
      // Billing, Payments, More.
      primary: true,
      // Real tenant-scoped billing & invoices module (list + detail).
      // Route guard above still decides role/permission/feature access.
      screenBuilder: (_) => const IspBillingScreen(),
    ),
    AppNavigationItem(
      id: 'tenant.payments',
      label: 'Payments',
      icon: Icons.account_balance_wallet_outlined,
      allowedRoles: const {AppRole.ispAdmin, AppRole.ispEmployee},
      requiredPermission: 'payments.view',
      requiredFeature: 'payments',
      primary: true,
      // Real tenant-scoped payments & collections module (list + detail).
      // Route guard above still decides role/permission/feature access.
      screenBuilder: (_) => const IspPaymentsScreen(),
    ),
    AppNavigationItem(
      id: 'tenant.due',
      label: 'Due & Overdue',
      icon: Icons.schedule_outlined,
      allowedRoles: const {AppRole.ispAdmin, AppRole.ispEmployee},
      requiredPermission: 'billing.view',
      requiredFeature: 'billing',
      section: 'Operations',
      // Real tenant-scoped due / overdue collections workspace. Route
      // guard above still decides role/permission/feature access.
      screenBuilder: (_) => const IspDueScreen(),
    ),
    AppNavigationItem(
      id: 'tenant.expenses',
      label: 'Expenses',
      icon: Icons.request_quote_outlined,
      allowedRoles: const {AppRole.ispAdmin, AppRole.ispEmployee},
      requiredPermission: 'expenses.view',
      section: 'Operations',
      // Real tenant-scoped expense books (list + add/edit/void form +
      // category manager). Permission-only by design — there is NO plan
      // feature for expenses (like Staff), so the route guard enforces
      // role + tenant + `expenses.view`, and the service's _adminGuard +
      // app_private.require_expenses() stay the real boundary.
      screenBuilder: (_) => const ExpensesScreen(),
    ),
    // Guarded flow route: the dashboard's smart "Record Payment" quick
    // action opens this invoice selector. Hidden from the menus on purpose
    // (visibleInNav = false) — it is reached through in-app flows — but it
    // stays a fully guarded route: RouteGuard.decideById enforces role +
    // tenant + `payments.create` + the `payments` feature, mirroring
    // RecordPaymentAccess, so direct navigation is denied without them.
    AppNavigationItem(
      id: 'tenant.record_payment',
      label: 'Record Payment',
      icon: Icons.add_card_outlined,
      allowedRoles: const {AppRole.ispAdmin, AppRole.ispEmployee},
      requiredPermission: 'payments.create',
      requiredFeature: 'payments',
      visibleInNav: false,
      screenBuilder: (_) => const RecordPaymentSelectorScreen(),
    ),
    AppNavigationItem(
      id: 'tenant.staff',
      label: 'Staff',
      icon: Icons.groups_outlined,
      allowedRoles: const {AppRole.ispAdmin, AppRole.ispEmployee},
      requiredPermission: 'staff.view',
      section: 'Team',
      // Real tenant-scoped staff & permissions module (list + detail +
      // add/edit forms). Route guard above still decides role/
      // permission access; no feature flag gates staff membership.
      screenBuilder: (_) => const StaffListScreen(),
    ),
    AppNavigationItem(
      id: 'tenant.support',
      label: 'Support',
      icon: Icons.headset_mic_outlined,
      allowedRoles: const {AppRole.ispAdmin, AppRole.ispEmployee},
      requiredPermission: 'support.view',
      requiredFeature: 'support_tickets',
      section: 'Operations',
      screenBuilder: (_) => const IspSupportScreen(),
    ),
    AppNavigationItem(
      id: 'tenant.finance',
      label: 'Finance',
      icon: Icons.account_balance_outlined,
      allowedRoles: const {AppRole.ispAdmin, AppRole.ispEmployee},
      // Entry = the finance gate: `income.view` for staff (owners are
      // admitted by role itself, like the backend's owner/admin
      // authority), plus the tenant's `billing` entitlement — the exact
      // mirror of the web Finance workspace. Inside, the
      // `tenant_finance_context` read decides which tabs exist, and every
      // RPC re-checks its own PostgreSQL gate regardless.
      requiredPermission: IspStaffPermissions.incomeView,
      requiredFeature: 'billing',
      section: 'Insights',
      screenBuilder: (_) => const FinanceWorkspaceScreen(),
    ),
    AppNavigationItem(
      id: 'tenant.reports',
      label: 'Reports',
      icon: Icons.analytics_outlined,
      allowedRoles: const {AppRole.ispAdmin, AppRole.ispEmployee},
      requiredPermission: 'reports.view',
      section: 'Insights',
      // Real tenant-scoped reports & analytics home (range selector +
      // seven feature-gated report cards). Route guard above still decides
      // role/permission access; each card re-checks its source plan
      // feature before it is offered.
      screenBuilder: (_) => const ReportsHomeScreen(),
    ),
    AppNavigationItem(
      id: 'tenant.notifications',
      label: 'Notifications',
      icon: Icons.notifications_outlined,
      allowedRoles: const {AppRole.ispAdmin, AppRole.ispEmployee},
      requiredPermission: 'notifications.view',
      requiredFeature: 'notifications',
      section: 'Account',
      screenBuilder: (_) => const TenantNotificationsScreen(),
    ),
    AppNavigationItem(
      id: 'tenant.settings',
      label: 'Settings',
      icon: Icons.settings_outlined,
      allowedRoles: const {AppRole.ispAdmin, AppRole.ispEmployee},
      requiredPermission: 'settings.view',
      section: 'Account',
      screenBuilder: (_) => const TenantSettingsScreen(),
    ),
    AppNavigationItem(
      id: 'tenant.profile',
      label: 'Profile',
      icon: Icons.person_outline,
      allowedRoles: const {AppRole.ispAdmin, AppRole.ispEmployee},
      requiresTenant: false,
      section: 'Account',
      screenBuilder: (_) => const WorkspaceProfileScreen(),
    ),
  ];

  /// Looks an item up by its stable id (used by guarded direct navigation).
  static AppNavigationItem? byId(String id) {
    for (final item in all) {
      if (item.id == id) return item;
    }
    return null;
  }

  /// The items this context is allowed to see, in display order.
  /// This is the only visibility filter: shells must render exactly this.
  /// Routes hidden from the menu ([AppNavigationItem.visibleInNav] = false)
  /// stay out of the shell UI but remain fully guarded routes.
  static List<AppNavigationItem> allowedFor(UserContext? context) => [
    for (final item in all)
      if (item.visibleInNav && RouteGuard.decide(context, item).allowed) item,
  ];
}
