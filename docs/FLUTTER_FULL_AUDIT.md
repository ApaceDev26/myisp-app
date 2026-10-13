# My ISP — Flutter Full Technical Audit

**Audit type:** Audit & planning only. No feature implementation, no database changes, no web-app changes, no deploy, no push, no commit.
**Audit date:** 2026-10-13
**Auditor:** Buffy (Codebuff) — Senior Flutter Architect / Supabase Engineer / Mobile Security Engineer / QA Lead

---

## 0. Source-control status (reported as found)

| Repository | Branch | Commit | Working tree |
|---|---|---|---|
| Flutter app — `D:\My Isp Project\APP ANdriod` | **N/A — not a Git repository** | **N/A** | **N/A** |
| Web app — `D:\My Isp Project\web` (read-only) | `master` | `c287d3a9497c473448e1257c82e474ac3b549c1b` | 12 entries dirty (`git status --porcelain`) |

`git rev-parse` in the Flutter project returns `fatal: not a git repository (or any of the parent directories)`.
**Finding G-01:** the Flutter application has **no version control at all**. Every "phase report", "commit history" and "test baseline" claim in the historical notes is therefore *not* independently verifiable against history. The working tree *was* verified directly, file by file, as described below.

Web repo recent history (for context only):

```
c287d3a Add tenant finance workspace: books, expense approval and P&L
16d8481 Align Phase 2A report commit ledger with actual git history
305dc1c Document the scan-gate false positive in the Phase 2A report
352b8c8 Add GitHub Actions CI workflow and Phase 2A documentation
bfda91b Establish Git foundation with secure .gitignore (Phase 2A)
```

Web working tree at audit **start** (22:5x): 12 entries dirty — `supabase/migrations/202610090002_tenant_finance.sql` (M), `supabase/rollout/verify-tenant-expenses.mjs` (M), `supabase/migrations/202610090003_tenant_reports_overview.sql` (??), `docs/finance-deployment/` (??), 5× `.tmp-*.mjs` (??), 3× rollout artefacts (??).

> **Observation (concurrent activity, not caused by this audit).** By audit **end** (23:3x) the web working tree had grown to 19 dirty entries — `src/app/globals.css`, `src/app/portal/page.tsx`, `tests/portal-architecture.test.mjs`, `tests/tenant-finance.test.mjs`, `src/components/portal-support.tsx`, `src/features/portal-actions.ts` and `.tmp-probe-purge.mjs` were added to the dirty set. `HEAD` is unchanged (`c287d3a`). Every command this audit issued against `D:\My Isp Project\web` was read-only (`ls`, `find`, `cat`, `grep`, `perl -ne`, `git status`/`rev-parse`/`log`); nothing in this audit can have written to that repository. Someone (or some other agent) is actively developing the web app concurrently. **Consequence for this audit:** the backend contract is a moving target; any Flutter work that depends on the newest finance/report migrations must re-verify the hosted schema at the moment development starts, not rely on this snapshot.

---

## 1. Executive summary

The Flutter application is a **real, substantial, working codebase** — not a scaffold and not a mock-up. It contains **79 Dart source files / 26,821 lines** in `lib/`, **21 test files / 16,262 lines** in `test/`, a centralised navigation + permission guard, a 3,651-line Supabase service layer, and **416 passing tests with 0 failures** on the current toolchain.

However, the historical development reports overstate completeness in two specific ways, both verified from source:

1. **11 of the 21 registered navigation modules are placeholders** — they render `ModulePlaceholderScreen` ("Module foundation ready … planned and will be connected in a later phase"). Six of the seven **Super Admin** modules are placeholders; the only real platform screen is `PlatformReportsScreen`.
2. **15 of the 69 `PortalService` operations are not implemented** by `SupabasePortalService` and therefore fail closed with `ServiceUnavailable`. Several of them are reachable from live screens (customer payment initiation, profile edit, password change, document download, new-connection request, offer claim).

Everything that *is* implemented is implemented well: fail-closed guards, typed mutation results, idempotent payment recording, server-side aggregation for reports, and consistent loading / empty / error / retry states.

**Overall status: the ISP (tenant) workspace is roughly production-shaped; the Super Admin workspace and the customer self-service write paths are not.**

---

## 2. Audit Task 1 — Project discovery

### 2.1 Toolchain

```
$ flutter --version
Flutter 3.47.1 • channel stable • https://github.com/flutter/flutter.git
Framework • revision 6655482ec0 (8 weeks ago) • 2026-08-19
Engine • hash 11d79658c444477b06513d32b52c8c4ccb7276b0
Tools • Dart 3.13.1 • DevTools 2.60.0
```

```
$ flutter doctor     (DOCTOR_EXIT=0)
[✓] Flutter (Channel stable, 3.47.1, Windows 10.0.26300.9457)
[✓] Windows Version (Windows 11 or higher, 26H2, 2009)
[!] Android toolchain - Android SDK 36.0.0
      ! Multiple adb binaries found (D:\Sdk\platform-tools\adb.exe and a WinGet scrcpy adb)
      ✗ Android license status unknown (needs `flutter doctor --android-licenses`)
[✓] Chrome
[✗] Visual Studio - not installed (Windows desktop builds unavailable)
[✓] Connected device (3 available)
[✓] Network resources
! Doctor found issues in 2 categories.
```

### 2.2 Dependencies (`pubspec.yaml`)

```yaml
name: apace_isp
description: My ISP customer billing UI preview.
version: 1.0.0+1
environment: { sdk: ^3.13.1 }
dependencies:
  flutter: {sdk: flutter}
  supabase_flutter: ^2.18.0
  shared_preferences: ^2.5.3
  url_launcher: ^6.3.2
dev_dependencies:
  http: ^1.6.0
  flutter_test: {sdk: flutter}
  flutter_lints: ^6.0.0
flutter:
  uses-material-design: true
  assets: [assets/images/my_isp_logo.png]
```

Observations:

* **Deliberately minimal dependency surface** — no state-management package (ChangeNotifier/`AppScope` is used throughout, per the project's own "no second state-management package" rule), no router package, no offline/queue package, no push package, no charts package (charts are hand-painted in `components.dart::UsageChart`).
* `flutter pub get` → **exit 0**, with `13 packages have newer versions incompatible with dependency constraints` (`supabase_flutter 2.18.0 → 2.18.3`, `supabase 2.16.2 → 2.16.5`, `gotrue 2.27.2 → 2.27.3`, `realtime_client 2.13.0 → 2.13.2`, `shared_preferences 2.5.5 → 2.5.6`, `url_launcher 6.3.2 → 6.3.3`, plus test/meta/vector_math/material_color_utilities/app_links*). None are security-flagged here, but the Supabase SDK patch line should be refreshed before release.
* `http` sits in `dev_dependencies` although it is a runtime-shaped package; it is only used by hosted tests.
* `analysis_options.yaml` includes `package:flutter_lints/flutter.yaml` and excludes `backups/`, `build/` and every platform folder from analysis. No custom lint rules, no `prefer_const`, no `avoid_print` enforcement (there happen to be zero `print`/`debugPrint` calls in `lib/`).

### 2.3 Architecture (verified)

```
main.dart
 ├─ String.fromEnvironment('SUPABASE_URL' / 'SUPABASE_PUBLISHABLE_KEY' / 'DEMO_MODE')
 ├─ Supabase.initialize(url, publishableKey)                 ← publishable key only
 ├─ ApaceApp  →  AppState (ChangeNotifier)  →  AppScope (InheritedNotifier)
 │                ├─ PortalService  ← SupabasePortalService (live) | UnconnectedPortalService (fail-closed)
 │                ├─ CustomerRepository ← SnapshotRepository (live) | MockRepository (demo)
 │                └─ TenantSession ← SupabasePortalService
 └─ home: StartupScreen | DiscoveryScreen | UnavailableTenantScreen
          | LoginScreen | resolveLanding(state) → AppShell (customer) | RoleAppShell (admin/staff)
          | ContextUnresolvedScreen
```

| Concern | Implementation | File |
|---|---|---|
| State management | `AppState extends ChangeNotifier` + `AppScope extends InheritedNotifier<AppState>`; per-module futures cached keyed by query, invalidated by revision counters (`financialRevision`, `customerRevision`, `staffRevision`, `expenseRevision`, `reportsRevision`) | `lib/core/services/app_state.dart` (778 L) |
| Service boundary | `abstract class PortalService` (69 operations) + `UnconnectedPortalService` (every method → `ServiceUnavailable`, never a fake success) | `lib/core/services/portal_service.dart` |
| Live adapter | `SupabasePortalService extends UnconnectedPortalService implements TenantSession` | `lib/core/services/supabase_portal_service.dart` (3,651 L) |
| Repository (legacy customer widgets) | `SnapshotRepository` / `MockRepository` | `lib/core/services/snapshot_repository.dart`, `lib/core/mock/mock_repository.dart` |
| Role model | `AppRole` enum with a **single** normalisation point `AppRole.parse()` (raw backend string → enum), `UserContext` with fail-closed `resolve()` | `lib/core/models/user_context.dart` (327 L) |
| Admission | `AdmissionPolicy.evaluate()` with **7 states** (`admitted`, `unauthenticated`, `unresolvedRole`, `missingTenant`, `missingMembership`, `inactiveAccount`, `backendIncomplete`) | `lib/core/services/admission_policy.dart` (150 L) |
| Navigation registry | `RoleNavigationConfig.all` — one `List<AppNavigationItem>` with `allowedRoles`, `requiredPermission`, `requiredFeature`, `requiresTenant`, `primary`, `section`, `visibleInNav` | `lib/navigation/app_navigation.dart` (371 L) |
| Route guard | `RouteGuard.decide()` / `decideById()` + `GuardedModule` (re-checks every module even though the shell only lists allowed items) | `lib/navigation/route_guard.dart` (119 L) |
| Shells | `AppShell` (customer, 5 tabs), `RoleAppShell` (admin/staff, bottom bar ≥ 4 primaries + "More", `NavigationRail` at ≥ 840 px, drawer with logical groups) | `lib/navigation/app_shell.dart`, `lib/navigation/admin_shell.dart` |
| Async UX | `AsyncPanel`, `DashboardGate`, `ServiceState`, `LoadingCards`, `RemoteActionButton`, `FeatureGate` | `lib/core/widgets/async_panel.dart` |
| Theme | `AppColors` / `AppSpacing` / `AppRadius` / `AppShadow`, Material 3, `ColorScheme.fromSeed` | `lib/core/theme/app_theme.dart` (126 L) |
| Localisation | `AppStrings` — English/Bangla fallback catalog (46 L, intentionally thin) | `lib/core/localization/app_strings.dart` |

### 2.4 Source inventory

```
lib/  = 79 files, 26,821 lines
  core/localization      1 file      core/mock             1 file
  core/models           16 files     core/services          9 files
  core/theme             1 file      core/utils             1 file
  core/widgets           2 files     features/*            38 files
  navigation              8 files     main.dart              1 file

test/ = 21 files, 16,262 lines
docs/ = 1 file  (SELF_SERVICE_REPORT.md)   ← this audit adds 6 more
config/ = 1 file (supabase.public.json)
artifacts/ = 52 historical logs + screenshots/
```

Largest files (a maintenance-risk signal — the service layer is one 3,651-line class):

| LOC | File |
|---:|---|
| 3,651 | `lib/core/services/supabase_portal_service.dart` |
| 1,494 | `lib/features/reports/report_screens.dart` |
| 1,014 | `lib/core/models/isp_reports.dart` |
| 778 | `lib/core/services/app_state.dart` |
| 722 | `lib/features/due/isp_due_screen.dart` |
| 718 | `lib/features/expenses/expenses_screen.dart` |

### 2.5 Routes and screens

21 registered navigation items. **10 real screens, 11 placeholders.**

| Id | Label | Screen | Status |
|---|---|---|---|
| `platform.dashboard` | Dashboard | `ModulePlaceholderScreen` | **PLACEHOLDER** |
| `platform.tenants` | ISPs / Tenants | `ModulePlaceholderScreen` | **PLACEHOLDER** |
| `platform.plans` | Plans / Subscriptions | `ModulePlaceholderScreen` | **PLACEHOLDER** |
| `platform.staff` | Super Admin Staff | `ModulePlaceholderScreen` | **PLACEHOLDER** |
| `platform.reports` | Reports | `PlatformReportsScreen` | real |
| `platform.settings` | System Settings | `ModulePlaceholderScreen` | **PLACEHOLDER** |
| `platform.profile` | Profile / Account | `ModulePlaceholderScreen` | **PLACEHOLDER** |
| `tenant.dashboard` | Dashboard | `IspDashboardScreen` | real |
| `tenant.customers` | Customers | `IspCustomersScreen` | real |
| `tenant.packages` | Packages | `ModulePlaceholderScreen` | **PLACEHOLDER** |
| `tenant.billing` | Billing & Invoices | `IspBillingScreen` | real |
| `tenant.payments` | Payments | `IspPaymentsScreen` | real |
| `tenant.due` | Due & Overdue | `IspDueScreen` | real |
| `tenant.expenses` | Expenses | `ExpensesScreen` | real |
| `tenant.record_payment` | Record Payment (hidden, `visibleInNav: false`) | `RecordPaymentSelectorScreen` | real |
| `tenant.staff` | Staff | `StaffListScreen` | real |
| `tenant.support` | Support | `ModulePlaceholderScreen` | **PLACEHOLDER** |
| `tenant.reports` | Reports | `ReportsHomeScreen` | real |
| `tenant.notifications` | Notifications | `ModulePlaceholderScreen` | **PLACEHOLDER** |
| `tenant.settings` | Settings | `ModulePlaceholderScreen` | **PLACEHOLDER** |
| `tenant.profile` | Profile | `ModulePlaceholderScreen` | **PLACEHOLDER** |

Unregistered screens reachable by `Navigator.push` (they exist as real widgets but are **not** guarded routes): the whole `lib/features/self_service/*` set (Notifications, Maintenance, Offers, Referral, Equipment, ServiceRequests, ProfileSettings, Language, Legal, About, NotificationSettings, Receipt, NewConnection, LiveTickets), plus `AuthHelpScreen`, `UsageScreen`, `PackagesScreen`, `BillingScreen`, `AccountScreen`, `SupportScreen`, `InvoicesScreen`.

### 2.6 Supabase configuration

* `config/supabase.public.json` holds `SUPABASE_URL` and `SUPABASE_PUBLISHABLE_KEY` (`sb_publishable_…`). **Publishable** key only — no service-role key anywhere in `lib/`, `config/`, `android/` or `ios/` (pattern scan for `service_role|sb_secret|eyJhbGciOi|api_key=` returned nothing).
* Injection is via `--dart-define-from-file=config/supabase.public.json` (documented in `README.md`).
* `main.dart` **fails closed**: if `SUPABASE_URL` does not start with `https://` or the key does not start with `sb_publishable_`, it renders *"App configuration is missing. Contact your ISP."* and never initialises a client.
* `DEMO_MODE=true` switches to `MockRepository` + `AppState.signIn()`; there is no third mode.

### 2.7 Build configuration

* `android/app/build.gradle.kts`: `applicationId com.apace.apace_isp`, Java/Kotlin 17, `minSdk/targetSdk/compileSdk = flutter.*`.
* **Release build type signs with the DEBUG keystore** (`signingConfig = signingConfigs.getByName("debug")`) — the Gradle file still carries the Flutter `TODO: Add your own signing config for the release build.` comment.
* `AndroidManifest.xml` declares only `android.permission.INTERNET`, `android:launchMode="singleTop"`, `taskAffinity=""`, and a `PROCESS_TEXT` query. No deep links, no permissions beyond internet, no `BACKUP` rules, no network-security config.
* No `--dart-define` wiring, CI job, Fastlane, or release script exists in the Flutter project.

### 2.8 Error handling / offline / environment

* Central error taxonomy: `PortalFailure` (safe, user-facing copy), `ServiceUnavailable`, `PostgrestException` mapped to typed results (`RecordPaymentResult`, `CustomerMutationResult`, `StaffMutationResult`, `ExpenseMutationResult`). Raw backend text never reaches the UI in mutation paths.
* Zero `print`/`debugPrint`/`log` calls in `lib/` → no accidental PII/token logging.
* **No connectivity package, no offline cache, no request queue.** Offline behaviour is: request fails → `ServiceState` with a Retry button. `RefreshIndicator` pull-to-refresh exists on 15 screens.
* Every RPC has a 20-second timeout (`supabase_portal_service.dart:67`).

---

## 3. Audit Task 2 — Web & backend compatibility (READ-ONLY)

Nothing in `D:\My Isp Project\web` was modified by this audit.

### 3.1 Backend surface

* `supabase/migrations/` — **26 migrations**, 8,808 lines of SQL, `202610020001_initial.sql` → `202610090003_tenant_reports_overview.sql`.
* **53 tables**, **~180 functions**, **58 RLS policies**.
* RLS is enabled on every business table — some directly, the rest through `DO … FOREACH … EXECUTE FORMAT('alter table public.%I enable row level security', t)` loops in migrations `0001`, `0002`, `0003` and `0005`.
* A **RESTRICTIVE** `tenant_isolation` policy (`tenant_id = current_tenant_id()`) is ANDed onto 17 core tables, plus `prevent_tenant_move()` immutability triggers on 18 tables.
* No `service_role` references in migrations; role model is `anon` / `authenticated` / `authenticated + admin_role()` / custom `isp_worker` (`nologin nosuperuser nobypassrls`).

### 3.2 RPC contract comparison — Flutter vs. backend

**Every one of the 29 RPCs the Flutter app calls exists in the migrations.** No invented endpoints.

| Flutter call | Backend function | Migration |
|---|---|---|
| `lookup_public_tenant` | ✓ | `202610020006` |
| `public_platform_branding` | ✓ | `202610020006` |
| `confirm_tenant_context` | ✓ | `202610020006` |
| `tenant_context` | ✓ | `202610020003` |
| `tenant_feature_enabled` | ✓ | `202610020005` |
| `set_customer_service_status` | ✓ | `202610060013` |
| `create_tenant_customer` / `update_tenant_customer` | ✓ | `202610070018` |
| `record_tenant_payment` | ✓ | `202610070016` |
| `tenant_staff_list` / `add_tenant_staff` / `update_tenant_staff_permissions` / `set_tenant_staff_status` | ✓ | `202610080004` |
| `tenant_collection_report` `tenant_due_report` `tenant_customer_report` `tenant_billing_report` `tenant_payment_report` `tenant_package_report` `tenant_activity_report` | ✓ | `202610080006` |
| `tenant_expense_list` `tenant_expense_report` `tenant_expense_categories` `tenant_expense_save` `tenant_expense_void` `tenant_expense_category_save` | ✓ | `202610090001` |
| `platform_read` / `platform_automation_health` | ✓ | `202610020004` / `202610030012` |
| `customer_mark_notifications_read` | ✓ | `202610020007` |

**Backend RPCs the Flutter app does NOT call (feature gap, backend already ready):**

| Group | Functions | Impact |
|---|---|---|
| Finance books | `tenant_income_list`, `tenant_income_save`, `tenant_income_void`, `tenant_income_categories`, `tenant_income_category_save`, `tenant_finance_accounts`, `tenant_finance_account_save`, `tenant_finance_settings`, `tenant_finance_context`, `tenant_pnl_report` | Module N incomplete — Flutter derives "income" from the *collection* report instead of real income records |
| Expense approval | `tenant_expense_approve` | Approval workflow exists in the backend (web commit `c287d3a`), **no Flutter UI** |
| Report roll-up | `tenant_reports_overview` (migration `202610090003`, untracked in web) | Web has a new overview; Flutter does not |
| Platform administration | `platform_tenant_choices`, `platform_staff_list`, `platform_staff_save`, `platform_set_feature`, `platform_set_limits`, `platform_set_grace`, `platform_entitlements`, `platform_mutation…` | Modules C & D are placeholders |
| ISP self-registration | `public_registration_context`, `submit_isp_registration`, `approve_isp_registration`, `reject_isp_registration`, `registration_documents`, … | Web `/registration` + `/super-admin/registrations` exist; Flutter's "Create an account" button opens a **new-connection** form, not ISP registration |
| SMS | `tenant_sms_provider_*`, `tenant_sms_record_outbox`, `tenant_sms_claim_outbox`, `platform_sms_provider_*` | Module P — no Flutter surface |
| Operations (legacy admin layer) | `operations_report`, `operations_overview`, `operations_billing`, `due_invoices`, `admin_dashboard`, `invoice_summary` | Superseded by the `tenant_*_report` layer Flutter already uses |
| Settings / branding | `branding_read`, `branding_save`, `domain_manage`, `change_isp_code`, `save_isp_profile` | Module R placeholder |
| Network | `customer_network_status`, router/ONU endpoints in `202610030012`, `202610030012` network ops | Module I partial |

### 3.3 Web module surface vs. Flutter

| Web area | Route | Flutter equivalent |
|---|---|---|
| Admin dashboard/customers/bills/due/reports/finance/network | `(admin)/…` | dashboard, customers, billing, due, reports, expenses ✓ / **finance ✗, network ✗** |
| Data migration | `(admin)/data-migration/*` | **absent** |
| Branding, settings, SMS gateway, subscription | `(admin)/branding|settings|subscription` | **placeholders** |
| Super admin: tenants, plans, staff, registrations, subscriptions, support, activity, reports, settings | `/super-admin/*` | **only reports exists (platform)** |
| Portal (customer) | `/portal` | `AppShell` + self-service ✓ (write paths broken) |
| Registration | `/registration` | **absent** |

**Compatibility conclusion:** the Flutter app is a *strict subset* of the web app. It is backend-compatible (no duplicate tables, no alternate business logic, no invented RPCs), but it covers approximately the tenant-operations slice plus the customer read slice. It does not duplicate any schema.

---

## 4. Audit Task 3 — Module checklist

Statuses: **COMPLETE / PARTIALLY COMPLETE / MISSING / BROKEN / BLOCKED**. Full per-feature detail is in `FLUTTER_FEATURE_MATRIX.md`; this is the headline.

| # | Module | Status | Evidence (source) |
|---|---|---|---|
| **A** | Authentication & session persistence | **COMPLETE** | `login_screen.dart`; `supabase_portal_service.dart` `authenticate()` (generation-guarded, `signOut()` on any failure), `restore()` (platform branding → cached tenant → fresh `lookup_public_tenant` → availability check → session presence), `onAuthStateChange(signedOut)` → `_clear()`, `sessionChanges` subscription in `AppState` ctor |
| **B** | Role-aware navigation & permission enforcement | **COMPLETE** | `user_context.dart` (single `AppRole.parse`), `route_guard.dart`, `app_navigation.dart`, `admin_shell.dart` (renders only `allowedFor`), `GuardedModule` re-check, `_adminGuard()` re-check in the service layer, RLS as the final boundary |
| **C** | Super Admin dashboard & tenant management | **MISSING** | 6/7 `platform.*` items are `_module('…')` → `ModulePlaceholderScreen` (`app_navigation.dart:121,131,141,151,176,185`). Backend `platform_read`, `platform_tenant_choices`, `platform_set_feature` are ready and unused |
| **D** | Super Admin employee workspace | **MISSING** | Same placeholders; only `PlatformReportsScreen` is real. `AppRole.superAdminEmployee` + `requiresExplicitPermission` plumbing exists and is tested (`role_shell_test.dart`, `navigation_test.dart`) — the *shell* is ready, the *modules* are not |
| **E** | ISP Owner dashboard | **COMPLETE** | `isp_dashboard_screen.dart` (556 L): live `loadIspDashboard()`, loading/empty/error-retry/partial states, quick actions (Record payment, Add customer, Dues), 18 dedicated tests |
| **F** | ISP staff workspace | **PARTIALLY COMPLETE** | Real: dashboard, customers, billing, payments, dues, expenses, staff, reports. Placeholder: packages, support, notifications, settings, profile (5 of 14 tenant items) |
| **G** | ISP customer portal | **PARTIALLY COMPLETE** | Real reads: dashboard, bills, payments, packages, tickets, service requests, notifications, offers, maintenance, profile, receipt. **Fails closed with `ServiceUnavailable`:** `requestPayment`, `updateProfile`, `changePassword`, `documentUrl`, `claimOffer`, `usage`, `requestConnection`, `connectionRequests`, `updateNotificationPreferences`, `requestAccountDeletion`, `referral`, `equipment`, `equipmentAction`, `uploadAttachment` |
| **H** | Customer create / update / search / filter | **COMPLETE** | `create_tenant_customer` / `update_tenant_customer` RPCs, `IspCustomerQuery` with server-side search/filter/pagination, `customer_form_screen.dart` (584 L), `customer_mutations_test.dart` (30 tests) |
| **I** | Customer service status & connection management | **PARTIALLY COMPLETE** | Status change via REUSED `set_customer_service_status` RPC is complete (detail screen sheet + 6 statuses + confirm copy). **Connection management is read-only** — `connection_date` is displayed/edited as a form field; no `customer_connections` write path, no PPPoE/online-offline control, no device management |
| **J** | ISP package & subscription management | **MISSING** (tenant) / **PARTIAL** (customer) | `tenant.packages` is a placeholder; `loadIspPackages()` is implemented but only feeds the customer-form package picker. Customer side: `packages()`, `currentPackage()`, `requestPackageChange()` live; package create/edit/price change has **no** Flutter UI |
| **K** | Monthly billing & invoice generation | **PARTIALLY COMPLETE** | List/detail/filter/`billing` report/`tenant_billing_report` are complete. **No invoice generation anywhere**: the only `.insert()` calls in `lib/` are `ticket_messages` (`supabase_portal_service.dart:3406,3423`). Web has `(admin)/bills`. No `bills` insert, no "generate invoices" action, no billing-day automation UI |
| **L** | Payments, collection & receipts | **COMPLETE** | `record_tenant_payment` RPC with client-generated **idempotency key** (`isp_record_payment.dart`), typed `RecordPaymentResult` (`applied|idempotent_replay|idempotency_conflict|already_settled|amount_exceeds_due|invoice_not_found|duplicate_reference|invalid_package|feature_disabled|…`), `RecordPaymentSelectorScreen` + `RecordPaymentScreen`, `ReceiptScreen`, 50 tests in `record_payment_test.dart` |
| **M** | Outstanding balances & due collection | **COMPLETE** | `IspDueScreen` (722 L) + `IspDueQuery` server-side filter + `tenant_due_report` age buckets + dashboard quick action |
| **N** | Tenant finance: income, expenses, approvals | **PARTIALLY COMPLETE** | Expenses: full CRUD/void/categories/`tenant_expense_*` (Phase 17, 43 tests). **Missing:** income books (`tenant_income_*`), finance accounts/settings (`tenant_finance_*`), **expense approval** (`tenant_expense_approve` — zero occurrences of "approv" in `lib/` except one unrelated sentence), `tenant_pnl_report` (Flutter synthesises P&L from collection + expense reports) |
| **O** | Reports & analytics | **COMPLETE** | 7 tenant reports + `ReportsHomeScreen` (7 cards, feature-gated) + `PlatformReportsScreen`; all `SECURITY DEFINER`, server-aggregated, bounded 50-row previews, `_adminGuard('reports.view')` before any call |
| **P** | Notification centre / push / SMS | **PARTIALLY COMPLETE** | Customer notification centre + mark-one/mark-all read: **COMPLETE**. Tenant notification centre: **MISSING** (placeholder). Push notifications: **MISSING** (no `firebase_messaging` / `flutter_local_notifications` in `pubspec.yaml`). SMS: **MISSING** (backend `tenant_sms_*` ready, zero Flutter usage) |
| **Q** | Staff management & permissions | **COMPLETE** | `staff_list/detail/form/permission_editor` (1,159 L total), `tenant_staff_list`, `add_tenant_staff`, `update_tenant_staff_permissions`, `set_tenant_staff_status`, `StaffMutationResult` typed outcomes, 30 tests in `phase15_test.dart` |
| **R** | Settings, profile & password | **BROKEN / MISSING** | Admin: `tenant.settings`, `tenant.profile`, `platform.settings`, `platform.profile` are placeholders. Customer: `ProfileSettingsScreen` and the password form **exist and are reachable**, but `updateProfile`/`changePassword` are **not implemented** → every submit yields "Your ISP has not connected this service yet." Backend has `save_isp_profile`, `branding_save`, Supabase `updateUser` |
| **S** | Loading, validation, error handling | **COMPLETE** | `AsyncPanel` / `DashboardGate` / `ServiceState` / `LoadingCards` / `RemoteActionButton` / `FeatureGate`; `Form` validators on every form; pull-to-refresh on 15 screens; empty states on all list modules |
| **T** | Security, tenant isolation, data privacy | **STRONG (see `FLUTTER_SECURITY_AUDIT.md`)** | `_adminGuard()` + `RouteGuard` + RLS restrictive `tenant_isolation` + `SECURITY DEFINER` RPCs + typed results; no service-role key; no logging of PII |
| **U** | Offline & reconnect behaviour | **PARTIALLY COMPLETE** | In-memory caches + revision invalidation + Retry states + 20 s timeouts. **No connectivity detection, no offline queue/persistence, no read-through cache, no reconnect banner** |
| **V** | Android responsiveness & UI consistency | **PARTIALLY COMPLETE** | `maxWidth: 600` phone constraint, `NavigationRail` ≥ 840 px, drawer grouping, `NavigationBar` height 72 with 11 px labels, 320/390/430 px tests. **Identity is white + blue (`#0866F5`), not the required white + orange**; no skeletons-with-shimmer (static grey blocks), no dark mode, no typography scale beyond 4 styles |
| **W** | Production build & release readiness | **NOT READY** | Release `signingConfig` = **debug keystore**; no keystore/CI/release script; Android licenses unaccepted; two `adb` binaries conflict; `dart format --set-exit-if-changed` fails; no obfuscation/split-abi config; no `.aab`; no versioning beyond `1.0.0+1` |

---

## 5. Audit Task 4 — Run verification (actual results)

All commands run from `D:\My Isp Project\APP ANdriod`. Logs: `artifacts/audit/*.log`.

| # | Command | Exit code | Result |
|---:|---|---:|---|
| 1 | `flutter doctor` | **0** | 2 issue categories: Android toolchain (unknown license status + duplicate `adb`), Visual Studio missing |
| 2 | `flutter pub get` | **0** | `Got dependencies!` — 13 packages have newer incompatible versions |
| 3 | `dart format --output=none --set-exit-if-changed lib test` | **1** | `Formatted 100 files (59 changed) in 1.22 seconds` |
| 4 | `flutter analyze` | **0** | `No issues found! (ran in 43.6s)` |
| 5 | `flutter test` | **0** | `+416 ~2: All tests passed!` — **416 passed, 2 skipped** |
| 6 | `flutter build apk --debug` | **0** | `✓ Built build\app\outputs\flutter-apk\app-debug.apk` (64.7 s) |

**Not run** (and why): `flutter build apk --release` (would succeed but is signed with the debug key — meaningless as a release gate until a keystore exists), `flutter build appbundle`, `flutter build web`, iOS build (no macOS), `flutter test --coverage` (not requested), live/`hosted` tests (`test/phase6_hosted_test.dart`, `test/phase10_hosted_test.dart` self-skip without credentials/fixtures — they are 2 of the 2 skips).

### 5.1 Note on the format check (exit 1)

A sample diff shows the differences are **line-wrapping only**, e.g.:

```diff
- onPressed: () => setState(
-   () => _selectedId = '${_idPrefix()}.profile',
- ),
+ onPressed: () =>
+     setState(() => _selectedId = '${_idPrefix()}.profile'),
```

This is **formatter-version drift**, not inconsistent hand-formatting: the tree was formatted with an earlier Dart formatter style and Dart 3.13.1's formatter rewraps it. It is a *process* failure (CI would go red), not a correctness failure. Fix by running `dart format lib test` once, as a standalone, review-only commit.

### 5.2 Test suite composition

| File | `test()/testWidgets()` | Focus |
|---|---:|---|
| `record_payment_test.dart` | 50 | Payment idempotency, envelopes, conflict states |
| `phase17_test.dart` | 43 | Expenses & categories |
| `billing_module_test.dart` | 30 | Billing list/detail |
| `customer_mutations_test.dart` | 30 | Create/edit/status RPCs |
| `due_module_test.dart` | 30 | Due workspace |
| `phase15_test.dart` | 30 | Staff management |
| `phase6_test.dart` | 27 | Legacy/self-service |
| `phase16_test.dart` | 27 | Reports |
| `payments_module_test.dart` | 26 | Payments list/detail |
| `phase14_test.dart` | 25 | Admission/navigation |
| `customers_module_test.dart` | 19 | Customers list |
| `isp_dashboard_test.dart` | 18 | ISP dashboard |
| `role_shell_test.dart` | 16 | Role → shell mapping |
| `navigation_test.dart` | 15 | Route guard |
| `phase10_screens_test.dart` | 10 | Self-service screens |
| `user_context_test.dart` | 9 | Role normalisation |
| `self_service_test.dart` | 7 | Portal screens at 320 px |
| `widget_test.dart` | 2 | Login validation, layouts |
| `visual_test.dart` | 1 | Windows-only golden-ish capture |
| `phase6_hosted_test.dart` | 1 | **skips** without fixture |
| `phase10_hosted_test.dart` | 1 | **skips** without credentials |

The historical claim of "Phase 14: 316 passed, 2 environment skips" is **superseded**: the current suite is **416 passed, 2 skipped**.

---

## 6. Audit Task 6 — Premium mobile UI review

*(No screen was redesigned, per instruction.)*

| Requirement | Current state | Verdict |
|---|---|---|
| Professional **white and orange** identity | `AppColors` = `blue #0866F5`, `bright #258FFF`, `cyan #04BCE0`, `background #F4F8FD`, `navy #101638`, `muted #7C879C`, `green #15B88A`, `red #D9457C`, `amber #D97706`, `purple #8854F7`, `white`, `line #E6ECF4`. **No orange anywhere** (`grep -i orange lib/` → 0 hits besides `0xFFF4F8FD`) | **MISMATCH** — white + *blue* |
| Compact premium dashboards | `IspDashboardScreen`: compact welcome banner (restrained 10 %/8 % tint, never a hero), stat cards, recent lists, quick actions; `StatCard`/`InfoCard`/`SectionTitle` components | Good |
| Responsive layouts | `ConstrainedBox(maxWidth: 600)` centred; `NavigationRail` at ≥ 840 px; tests at 320/390/430 px | Good (phone/tablet, not desktop) |
| Consistent typography | 4 `TextStyle`s only (`titleLarge 22`, `titleMedium 16`, `titleSmall 13`, `labelMedium 12`), all `navy`; rest falls back to Material defaults. `fontFamilyFallback: ['Nirmala','Noto Sans Bengali']` for Bangla | Adequate, thin |
| Sidebar/drawer + bottom navigation | `RoleAppShell`: `NavigationBar` (4 primaries + "More"), `NavigationRail` + drawer on wide, grouped drawer (Operations/Team/Insights/Account), sign-out confirm dialog | Good |
| Modern cards & financial summaries | `InfoCard`, `StatCard`, `GradientHeader`, soft `AppShadow.soft` (blue 3.5 %, blur 20, offset 0/6), `AppRadius` scale 10/13/17/20/999, `AppSpacing` scale | Good |
| Smooth, restrained animation | Only built-in Material transitions and `RefreshIndicator`. No custom curves/hero/implicit animations | Plain — acceptable, room for polish |
| Empty states | `ServiceState(empty: true)` with `Icons.inbox_outlined` + Retry on every list module | Good |
| Loading skeletons | `LoadingCards` = `LinearProgressIndicator` + 3 static grey rounded boxes. **No shimmer/pulse, no `Skeletonizer`** | Basic |
| Error & retry states | `ServiceState` with `Icons.cloud_off_outlined` + Retry, wired to cache invalidation on every module | Good |
| Accessible touch targets | `IconButton` default 48 dp; `NavigationBar` 72 dp with 11 px labels; `Semantics(label:)` on `LoadingCards`; `tooltip:` on icon-only buttons | Good; no explicit `minWidth`/`minHeight` audit, no contrast audit, no screen-reader pass |
| Bottom navigation | Yes (`NavigationBar`) | Good |
| Dark mode | `Brightness.light` hard-coded; no `darkTheme` | Missing |

**UI improvement candidates (queued for the roadmap, not applied now):**
1. Re-skin `AppColors` to the required **white + orange** identity (keep `navy`/`muted` for text, define `primary #F97316`-family + a tinted background), keeping the existing token *structure* so every screen updates at once.
2. Upgrade `LoadingCards` to an animated skeleton.
3. Add `ThemeData.dark` / `useMaterial3` colour roles, and a real type scale (`display/headline/title/body/label`).
4. Animate stat-card value transitions and drawer/rail selection.
5. Add an offline/reconnect banner (ties to Module U).

---

## 7. Findings register

| ID | Severity | Finding | Evidence |
|---|---|---|---|
| **F-01** | **High** | Flutter project is not under version control | `git rev-parse` → `fatal: not a git repository` |
| **F-02** | **High** | Release build signs with the debug keystore | `android/app/build.gradle.kts:36` |
| **F-03** | **High** | Super Admin workspace is 6/7 placeholders | `app_navigation.dart:121,131,141,151,176,185` |
| **F-04** | **High** | Customer write paths broken: `updateProfile`, `changePassword`, `documentUrl`, `requestPayment`, `requestConnection`, `claimOffer`, … not overridden | `comm -23` over abstract vs. implemented method sets (15 methods) |
| **F-05** | **High** | No invoice generation in the app (Module K) | only `.insert()` in `lib/` are `ticket_messages` |
| **F-06** | **Medium** | `tenant.settings` / `tenant.profile` / `platform.settings` / `platform.profile` placeholders → no settings/profile surface for admins | `app_navigation.dart:342,351,176,185` |
| **F-07** | **Medium** | No push notifications, no SMS, no tenant notification centre | `pubspec.yaml` (no messaging deps); `tenant.notifications` placeholder |
| **F-08** | **Medium** | No expense-approval UI though `tenant_expense_approve` exists | `grep -i approv lib/` → 1 unrelated hit |
| **F-09** | **Medium** | No income books / finance accounts in Flutter (`tenant_income_*`, `tenant_finance_*` unused) | same |
| **F-10** | **Medium** | `dart format --set-exit-if-changed` exits 1 (59/100 files) | `artifacts/audit/format.log` |
| **F-11** | **Medium** | No offline/reconnect handling beyond Retry | no connectivity package in `pubspec.yaml` |
| **F-12** | **Medium** | Visual identity is white+blue, requirement is white+orange | `app_theme.dart:3-17` |
| **F-13** | **Low** | `android` toolchain: licenses unaccepted, duplicate `adb` | `artifacts/audit/doctor.log` |
| **F-14** | **Low** | 13 dependencies behind their compatible patch/minor versions | `artifacts/audit/pub_get.log` |
| **F-15** | **Low** | `SupabasePortalService` is a 3,651-line class; `app_state.dart` 778 lines | `wc -l` |
| **F-16** | **Low** | `signOut` uses `SignOutScope.local` — remote session not revoked | `supabase_portal_service.dart` `signOut()` |
| **F-17** | **Low** | No `.aab`, no obfuscation, no split-per-abi, version stuck at `1.0.0+1` | `build.gradle.kts`, `pubspec.yaml` |
| **F-18** | **Info** | `EndpointDefinitions.unavailable` still documents operations as "no hosted …", now stale for several entries (hosted RPCs exist since `20261007*`) | `lib/core/services/endpoints.dart` |

---

## 8. Deliverables produced by this audit

| File | Contents |
|---|---|
| `docs/FLUTTER_FULL_AUDIT.md` | this document |
| `docs/FLUTTER_FEATURE_MATRIX.md` | per-module, per-feature COMPLETE/PARTIAL/MISSING/BROKEN/BLOCKED matrix with file references |
| `docs/FLUTTER_REMAINING_WORK_ROADMAP.md` | 8-phase prioritised roadmap with reuse/missing/files/backend deps/risks/acceptance/tests |
| `docs/FLUTTER_SECURITY_AUDIT.md` | tenant isolation, RLS, auth lifecycle, keys, payments, privacy |
| `docs/FLUTTER_TEST_BASELINE.md` | executed commands, exit codes, suite composition, coverage gaps |
| `docs/FLUTTER_NEXT_PHASE_PLAN.md` | the single recommended next phase, scoped and estimable |

Run logs: `artifacts/audit/{doctor,pub_get,format,analyze,test,build_debug}.log`.
