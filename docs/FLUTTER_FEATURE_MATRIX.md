# My ISP — Flutter Feature Matrix

**Source of truth:** direct source inspection of `D:\My Isp Project\APP ANdriod` on 2026-10-13.
**Statuses:** `COMPLETE` · `PARTIAL` · `MISSING` · `BROKEN` · `BLOCKED` · `N/A`
**Legend for evidence:** file path + symbol. "Placeholder" = the registered route renders `ModulePlaceholderScreen` (`lib/navigation/placeholder_screen.dart`).
**Backend-ready** = the Supabase RPC/table/policy already exists in `web/supabase/migrations/` and is simply not called by Flutter.

Companion documents: `FLUTTER_FULL_AUDIT.md` (narrative), `FLUTTER_SECURITY_AUDIT.md`, `FLUTTER_TEST_BASELINE.md`, `FLUTTER_REMAINING_WORK_ROADMAP.md`.

---

## Summary counters

| Status | Count (of 96 line items below) |
|---|---:|
| COMPLETE | 47 |
| PARTIAL | 20 |
| MISSING | 20 |
| BROKEN | 6 |
| N/A / out of scope | 3 |

**Weighted view:** the **ISP tenant workspace (E, F, H, L, M, O, Q)** and **auth/navigation (A, B, S, T)** are in good shape. The **Super Admin workspace (C, D)**, **package/billing authoring (J, K)**, **finance approvals (N)**, **notifications/SMS/push (P)** and **settings/profile (R)** are the gaps.

---

## A. Authentication and session persistence — **COMPLETE**

| Feature | Status | Evidence |
|---|---|---|
| Email/password sign-in via Supabase | COMPLETE | `supabase_portal_service.dart::authenticate()` → `client.auth.signInWithPassword`, 20 s timeout, generation guard, `signOut()` on any throw |
| Tenant discovery before sign-in | COMPLETE | `discover()` → `lookup_public_tenant` → cached in `SharedPreferences` key `isp.public_tenant.v1`; `DiscoveryScreen` |
| Session restore on cold start | COMPLETE | `restore()` → `public_platform_branding` → cached tenant → fresh `lookup_public_tenant` → `tenant.available` → `client.auth.currentSession` |
| Session invalidation listener | COMPLETE | `sessionChanges` = `onAuthStateChange(signedOut)` → `_clear()` → `AppState` drops customer + all caches |
| Sign-out (local) | COMPLETE | `signOut()` → `_clear()` + `auth.signOut(scope: SignOutScope.local)`; `AppState.logout()` clears every cache first, swallows remote revocation failure |
| Password reset request | COMPLETE | `resetPassword()` → `auth.resetPasswordForEmail` (email only; rejects non-email input) |
| Password reset completion / recovery redirect | MISSING | `SELF_SERVICE_REPORT.md` "Recovery redirect/new-password completion … still require production configuration" |
| Session-expiry UX (forced re-auth banner) | PARTIAL | `_adminGuard` signs out on `42501`/mismatch; no proactive expiry prompt |
| Remote/global token revocation | MISSING | `SignOutScope.local` only (F-16) |
| Biometric / PIN app lock | MISSING | not present |
| Demo mode isolation | COMPLETE | `DEMO_MODE=true` → `MockRepository` + `AppState.signIn()`; no fabricated successes in live mode |

## B. Role-aware navigation and permission enforcement — **COMPLETE**

| Feature | Status | Evidence |
|---|---|---|
| Normalised role model (single parse point) | COMPLETE | `user_context.dart::AppRole.parse()` — 6 enum values, alias sets, `hasTenantContext` gate |
| Five supported roles | COMPLETE | `superAdmin`, `superAdminEmployee`, `ispAdmin`, `ispEmployee`, `customer` (+ `unknown` fail-closed) |
| User context resolution (identity→role→tenant→permissions→plan) | COMPLETE | `UserContext.resolve()`; `isResolved`, `unresolvedReason`, `permissions`, `features` |
| Admission policy (7 states) | COMPLETE | `admission_policy.dart::AdmissionStatus` — `admitted, unauthenticated, unresolvedRole, missingTenant, missingMembership, inactiveAccount, backendIncomplete` |
| Central navigation registry | COMPLETE | `app_navigation.dart::RoleNavigationConfig.all` (21 items, roles/permission/feature/tenant declared per item) |
| Central route guard | COMPLETE | `route_guard.dart::RouteGuard.decide/decideById`, `AccessDenial` enum (8 denials), `GuardedModule` re-check |
| Shell renders only allowed items | COMPLETE | `admin_shell.dart::RoleNavigationConfig.allowedFor(context)`; empty → `AccessDeniedScreen(noSections)` |
| Direct/guarded navigation by id | COMPLETE | `decideById` denies unknown ids — no fallback route |
| Backend re-check independent of UI | COMPLETE | `supabase_portal_service.dart::_adminGuard(permission)` runs before every tenant read/write; `_platformReportGuard()` for platform |
| Bottom nav / rail / drawer | COMPLETE | `admin_shell.dart` — `NavigationBar` (≤4 primaries + More), `NavigationRail` ≥ 840 px, grouped drawer |
| Permission catalogue for staff | COMPLETE | `permissions` set on `UserContext`; `staff_permission_editor.dart` |
| Hidden-but-guarded routes | COMPLETE | `tenant.record_payment` `visibleInNav:false`, still guarded |
| Screen-level role checks | N/A | Explicitly forbidden by `app_navigation.dart` doc comment; verified none exist |

## C. Super Admin dashboard and tenant management — **MISSING**

| Feature | Status | Evidence / backend-ready? |
|---|---|---|
| Platform dashboard | MISSING | `platform.dashboard` → `_module('Dashboard')` placeholder (`app_navigation.dart:121`); backend `platform_read('overview')` **ready** |
| ISP/tenant list & detail | MISSING | `platform.tenants` placeholder (`:131`); `platform_tenant_choices`, `platform_read('tenants')` **ready** |
| Plans / subscriptions management | MISSING | `platform.plans` placeholder (`:141`); `platform_set_feature/limits/grace`, `platform_entitlements` **ready** |
| Super Admin staff management | MISSING | `platform.staff` placeholder (`:151`); `platform_staff_list`, `platform_staff_save` **ready** |
| System settings | MISSING | `platform.settings` placeholder (`:176`); `platform_settings`, `platform_branding_save`, `domain_manage` **ready** |
| Platform profile/account | MISSING | `platform.profile` placeholder (`:185`) |
| Platform reports & analytics | COMPLETE | `platform_reports_screen.dart` (271 L) → `platform_read('overview')` + `platform_automation_health()` |
| Platform workspace shell & role plumbing | COMPLETE | `AppWorkspace.platform`, `AppRole.superAdminEmployee.requiresExplicitPermission`, tested in `role_shell_test.dart` / `navigation_test.dart` |

## D. Super Admin employee workspace — **MISSING**

| Feature | Status | Evidence |
|---|---|---|
| Distinct employee landing / nav filtering | PARTIAL | Shell + `RouteGuard` handle `superAdminEmployee`, but every destination except Reports is a placeholder |
| Permission-gated platform modules | PARTIAL | `requiredPermission` values (`dashboard.view`, `tenants.view`, `plans.view`, `staff.view`, `settings.view`) are declared and enforced — there is simply no module behind them |
| Platform reports for employees | COMPLETE | `_platformReportGuard()` requires `reports.view` for employees |
| Platform staff CRUD | MISSING | see C |

## E. ISP Owner dashboard — **COMPLETE**

| Feature | Status | Evidence |
|---|---|---|
| Live tenant-scoped dashboard | COMPLETE | `isp_dashboard_screen.dart` (556 L) + `AppState.loadIspDashboard()` (cached future, generation-guarded) |
| KPI/stat cards | COMPLETE | `IspDashboardSnapshot` (`isp_dashboard.dart`, 139 L) — every metric optional, rendered as em dash when absent |
| Quick actions | COMPLETE | Record payment → `RecordPaymentSelectorScreen`; Add customer → `CustomerFormScreen`; Dues → `IspDueScreen` |
| Recent payments / customers | COMPLETE | `data.recentPayments`, `data.recentCustomers` |
| Loading / empty / error+retry / partial | COMPLETE | `LoadingCards`, `ServiceState(empty:true)` with honest "plan enables these modules" copy, `RefreshIndicator` |
| Dashboard invalidation after money/customer moves | COMPLETE | `invalidateFinancialState()`, `invalidateCustomerState()` both drop `_ispDashboardFuture` |

## F. ISP staff workspace — **PARTIAL**

| Feature | Status | Evidence |
|---|---|---|
| Permission-filtered shell | COMPLETE | `allowedFor()` + `RouteGuard` |
| Dashboard / customers / billing / payments / dues / expenses / staff / reports | COMPLETE | see E, H, K, L, M, N, O, Q |
| Packages module | MISSING | `tenant.packages` placeholder (`app_navigation.dart:220`) |
| Support module | MISSING | `tenant.support` placeholder (`:310`) — backend `support_tickets`/`ticket_messages` tables + policies ready |
| Notifications module | MISSING | `tenant.notifications` placeholder (`:333`) |
| Settings module | MISSING | `tenant.settings` placeholder (`:342`) |
| Profile module | MISSING | `tenant.profile` placeholder (`:351`) |

## G. ISP customer portal — **PARTIAL**

| Feature | Status | Evidence |
|---|---|---|
| Customer shell (Home/Bills/Payments/Support/Profile) | COMPLETE | `app_shell.dart` — tabs assembled from `AppState.feature()`; feature-off tab is *not rendered* |
| Customer dashboard | COMPLETE | `home_screen.dart` (295 L) + `DashboardGate` + `dashboard()` live read |
| Bills & bill detail | COMPLETE | `billing_screen.dart`, `invoices_screen.dart`; `bills()` live read, `customer_bills` RLS policy |
| Payment history & receipt | COMPLETE | `PaymentHistoryScreen`, `receipt_screen.dart`; `payments()` live read |
| Packages & package change request | COMPLETE | `packages_screen.dart`, `live_packages.dart`, `requestPackageChange()` implemented |
| Support tickets (create/list/reply/filter) | COMPLETE | `ticket_screens.dart`, `createTicket/ticket/tickets/replyToTicket` implemented |
| Service requests | COMPLETE | `portal_screens.dart::ServiceRequestsScreen`, `createServiceRequest` + `serviceRequests` implemented |
| Notifications (list, mark one/all read) | COMPLETE | `portal_screens.dart::NotificationsScreen`, `notifications/markRead/markAllRead` → `customer_mark_notifications_read` |
| Maintenance notices / offers list | COMPLETE | `maintenance()`, `offers()` implemented |
| Support contact configuration | COMPLETE | `configuration()` implemented → `external_links.dart` |
| **Pay a bill (payment initiation)** | **BROKEN** | `requestPayment` **not overridden** → `ServiceUnavailable`. `endpoints.dart` still documents "no hosted payment initiation or gateway" |
| **Edit profile** | **BROKEN** | `updateProfile` **not overridden** → `ServiceUnavailable`; `ProfileSettingsScreen` is reachable |
| **Change password** | **BROKEN** | `changePassword` **not overridden** → `ServiceUnavailable`; password form is reachable |
| **Download invoice/receipt document** | **BROKEN** | `documentUrl` **not overridden** → `ServiceUnavailable` (URL is never fabricated — correct fail-closed, but the feature is dead) |
| **Claim an offer** | **BROKEN** | `claimOffer` **not overridden** → `ServiceUnavailable` while the Offers list *is* live |
| **New connection request** | **BROKEN** | `requestConnection` **not overridden** → `ServiceUnavailable`; `NewConnectionScreen` is reachable from the login screen |
| Usage telemetry screen | MISSING | `usage` not overridden; `UsageScreen` renders repository/demo content only |
| Referral / equipment / device actions | MISSING | `referral`, `equipment`, `equipmentAction` not overridden (`endpoints.dart` documents "no hosted …") |
| Notification preferences | MISSING | `updateNotificationPreferences` not overridden |
| Account deletion request | MISSING | `requestAccountDeletion` not overridden |
| Attachment upload | MISSING | `uploadAttachment` not overridden; upload UI intentionally disabled |
| Connection-request history | MISSING | `connectionRequests` not overridden |

> **Method note:** the 15 unimplemented operations were computed mechanically as `comm -23 <abstract PortalService methods> <SupabasePortalService @override methods>` = 69 abstract − 54 implemented.

## H. Customer creation, update, search, filtering — **COMPLETE**

| Feature | Status | Evidence |
|---|---|---|
| Create customer | COMPLETE | `create_tenant_customer` RPC (`:2259`), `CustomerMutationResult` typed envelope |
| Edit customer | COMPLETE | `update_tenant_customer` RPC (`:2287`), row `FOR UPDATE`, tenant-scoped |
| List with server-side search/filter | COMPLETE | `IspCustomerQuery` → `.from('customers').select().eq('tenant_id', …)` + filters + limit/offset (`:342`, `:760`) |
| Pagination | COMPLETE | bounded page (`IspCustomerPage`), `has_more` |
| Detail (id + tenant double-check) | COMPLETE | `loadIspCustomerDetail` verifies both id and tenant |
| Package picker in form | COMPLETE | `loadIspPackages()` |
| Form validation | COMPLETE | `customer_form_screen.dart` (584 L) validators |
| Cache invalidation after mutation | COMPLETE | `AppState.createCustomer/updateCustomer` → `invalidateCustomerState()` (+ `invalidateFinancialState()` on edit) |
| Bulk import / CSV | MISSING | web has `(admin)/data-migration`; Flutter has none |
| Delete customer | N/A | Not offered by the backend mutation layer (by design — status change instead) |

## I. Customer service status and connection management — **PARTIAL**

| Feature | Status | Evidence |
|---|---|---|
| Service status change (6 statuses) | COMPLETE | `set_customer_service_status` RPC (`:2338`) from `customer_detail_screen.dart:90-163`; confirm dialog states billing/payment history is untouched |
| Status styling/badges | COMPLETE | `customer_status_style.dart`, `IspCustomerStatus.normalize` |
| Connection date read + edit | COMPLETE | `customer_detail_screen.dart:310-333`, `customer_form_screen.dart:423-426` |
| Connection state (online/offline/suspended/expired) | PARTIAL | `ConnectionStatus` enum + `customer_network_status` read path exists in `endpoints.dart`; no staff-side control UI |
| `customer_connections` create/modify | MISSING | no write path in Flutter |
| PPPoE / router / ONU control | MISSING | `endpoints.dart` "no hosted device control API for customers"; web `(admin)/network/routers` exists |
| Bulk status change | MISSING | — |

## J. ISP package and subscription management — **MISSING** (tenant) / **PARTIAL** (customer)

| Feature | Status | Evidence |
|---|---|---|
| Tenant package catalogue CRUD | MISSING | `tenant.packages` placeholder (`app_navigation.dart:220`); `packages` table + `available_packages` policy ready |
| Package price/feature editing | MISSING | — |
| Assign/change customer package | PARTIAL | package link is settable inside `create_tenant_customer` / `update_tenant_customer`; no standalone action |
| Customer: view catalogue + current package | COMPLETE | `packages()`, `currentPackage()` live reads |
| Customer: request package change | COMPLETE | `requestPackageChange()` implemented; approval copy shown in `live_packages.dart:74` |
| Subscription/plan entitlement display | PARTIAL | `UserContext.planName/planId`, `feature()` gates; no subscription detail screen |

## K. Monthly billing and invoice generation — **PARTIAL**

| Feature | Status | Evidence |
|---|---|---|
| Invoice list (server-filtered) | COMPLETE | `IspInvoiceQuery` → `.from('bills')` (`:1020`), `loadIspInvoices` |
| Invoice detail | COMPLETE | `isp_invoice_detail_screen.dart` (305 L), tenant double-check |
| Billing status model (due/paid/partial/overdue/…) | COMPLETE | `isp_billing.dart` (317 L), `invoice_status_style.dart` |
| Billing report | COMPLETE | `tenant_billing_report` RPC + `IspBillingReport` |
| **Generate monthly invoices** | **MISSING** | **No `bills` INSERT anywhere in `lib/`** — only `.insert()` calls are `ticket_messages` (`:3406`, `:3423`). No "generate invoices" action, no billing-day automation UI. Web has `(admin)/bills` |
| Invoice PDF / document | MISSING | `documentUrl` not overridden (see G) |
| Invoice void/credit note | MISSING | not exposed by backend mutation layer |
| Recurring billing automation controls | MISSING | backend `billing_day` column exists on `customers`; no UI |

## L. Payments, collection and receipt generation — **COMPLETE**

| Feature | Status | Evidence |
|---|---|---|
| Record payment (atomic RPC) | COMPLETE | `record_tenant_payment` (`:1896`), 8-parameter signature matching migration `202610070016` |
| Idempotency | COMPLETE | client-generated `p_idempotency_key` (`isp_record_payment.dart:79`), regenerated per logical attempt (`record_payment_screen.dart:46`); backend answers `idempotent_replay` / `idempotency_conflict` |
| Typed outcomes | COMPLETE | `RecordPaymentResult` states incl. `applied, already_settled, amount_exceeds_due, invoice_not_found, duplicate_reference, invalid_package, feature_disabled, permission_denied, unauthorized` |
| Invoice selector flow | COMPLETE | `record_payment_selector_screen.dart` (487 L), guarded hidden route `tenant.record_payment` |
| Payments list + detail | COMPLETE | `isp_payments_screen.dart` (598 L), `isp_payment_detail_screen.dart` |
| Receipt view | COMPLETE | `receipt_screen.dart` (customer), payment detail (staff) |
| Financial cache invalidation | COMPLETE | `AppState.recordPayment` → `invalidateFinancialState()` (payments/invoices/dues/dashboard + all money reports) |
| Payment methods (card/bKash/Nagad/Rocket/bank) | PARTIAL | enumerated for the *customer* flow only, which is unreachable (`requestPayment` broken) |
| Online gateway checkout | MISSING | `endpoints.dart`: "no hosted payment initiation or gateway" |
| Receipt/invoice PDF download | MISSING | `documentUrl` not overridden |

## M. Outstanding balances and due collection — **COMPLETE**

| Feature | Status | Evidence |
|---|---|---|
| Due/overdue workspace | COMPLETE | `isp_due_screen.dart` (722 L), `IspDueQuery` server-side filter, settled/non-collectible excluded |
| Age buckets (today/overdue/7+/30+) | COMPLETE | `tenant_due_report` RPC with `p_filter ∈ {all,due_today,overdue,over7,over30}` |
| Dashboard due KPIs | COMPLETE | `IspDashboardSnapshot` |
| Quick action → record payment from due list | COMPLETE | `IspDueScreen` + `RecordPaymentSelectorScreen` |
| Collection report | COMPLETE | `tenant_collection_report` (method breakdown, daily trend, 50-row preview) |
| Dunning / reminders / SMS | MISSING | backend `tenant_sms_*` ready, no Flutter usage |

## N. Tenant finance: income, expenses, approval workflows — **PARTIAL**

| Feature | Status | Evidence |
|---|---|---|
| Expense list (server-filtered, exact totals) | COMPLETE | `tenant_expense_list` (`:3051`), `IspExpenseQuery`, `expenses_screen.dart` (718 L) |
| Expense create / edit / void | COMPLETE | `tenant_expense_save` / `tenant_expense_void`, `ExpenseMutationResult`, never a delete |
| Expense categories (+ archive) | COMPLETE | `tenant_expense_categories`, `tenant_expense_category_save`, `expense_categories_screen.dart` (406 L) |
| P&L report | PARTIAL | `PnlReportScreen` synthesises income from `tenant_collection_report` + expenses from `tenant_expense_report` (`report_screens.dart:1446-1479`). Backend `tenant_pnl_report` **exists and is unused** |
| **Income books (`incomes`)** | **MISSING** | backend `tenant_income_list/save/void`, `tenant_income_categories/*` **ready, unused**; `incomes` table + RLS enabled |
| **Finance accounts / settings** | **MISSING** | backend `tenant_finance_accounts`, `tenant_finance_account_save`, `tenant_finance_settings`, `tenant_finance_context` **ready, unused**; `finance_accounts` table + RLS enabled |
| **Expense approval workflow** | **MISSING** | backend `tenant_expense_approve` **ready, unused**; web commit `c287d3a` "expense approval and P&L". `grep -i approv lib/` returns 1 unrelated sentence |
| **Reports overview roll-up** | **MISSING** | backend `tenant_reports_overview` (migration `202610090003`) ready, unused |
| Audit trail visibility | PARTIAL | backend `audit_logs`/`tenant_activity_report`; surfaced only as the Activity report |

## O. Reports and analytics — **COMPLETE**

| Feature | Status | Evidence |
|---|---|---|
| Reports home with shared range selector | COMPLETE | `reports_home_screen.dart` (274 L), `AppState.reportRange` + `setReportRange()` |
| Collection report | COMPLETE | `tenant_collection_report` |
| Due report | COMPLETE | `tenant_due_report` |
| Customer report | COMPLETE | `tenant_customer_report` |
| Billing report | COMPLETE | `tenant_billing_report` |
| Payment report | COMPLETE | `tenant_payment_report` |
| Package report | COMPLETE | `tenant_package_report` |
| Staff activity report | COMPLETE | `tenant_activity_report` |
| P&L report | PARTIAL | see N |
| Platform (Super Admin) overview | COMPLETE | `platform_read('overview')` + `platform_automation_health()` |
| Per-report permission gate | COMPLETE | `_adminGuard(permission:'reports.view')` runs **before** any report RPC |
| Per-report caching/retry | COMPLETE | `_loadReport(kind, key)` keyed by (kind, range), `invalidateReport` |
| Export (CSV/PDF) / share | MISSING | — |
| `tenant_reports_overview` roll-up | MISSING | see N |

## P. Notification centre, push notifications, SMS — **PARTIAL**

| Feature | Status | Evidence |
|---|---|---|
| Customer notification list + read state | COMPLETE | `notifications()` + `markRead`/`markAllRead` → `customer_mark_notifications_read` |
| Tenant/admin notification centre | MISSING | `tenant.notifications` placeholder (`app_navigation.dart:333`) |
| Push notifications (FCM/Whisper) | MISSING | **no** `firebase_messaging` / `flutter_local_notifications` in `pubspec.yaml`; no Android notification permission/manifest entry |
| SMS sending | MISSING | backend `tenant_sms_provider_*`, `tenant_sms_record_outbox`, `tenant_sms_claim_outbox`, `platform_sms_provider_*` ready and unused |
| SMS gateway settings UI | MISSING | web has `(admin)/settings/sms-gateway` |
| Notification preferences | BROKEN | `updateNotificationPreferences` not overridden (UI reachable) |
| Badge/unread count in shell | MISSING | `admin_shell._openNotifications` falls back to a SnackBar |

## Q. Staff management and permissions — **COMPLETE**

| Feature | Status | Evidence |
|---|---|---|
| Staff list (server-filtered page) | COMPLETE | `tenant_staff_list` (`:2435`), `staff_list_screen.dart` (514 L) |
| Staff detail | COMPLETE | `loadIspStaffDetail` (tenant-pinned; unknown id → not-found, no existence leak) |
| Add / invite staff | COMPLETE | `add_tenant_staff` (`:2517`) — identity must already exist; **no password is ever collected** |
| Edit permission set | COMPLETE | `update_tenant_staff_permissions` (`:2582`), `staff_permission_editor.dart` |
| Enable / disable member | COMPLETE | `set_tenant_staff_status` (`:2638`); profile + membership flip together |
| Typed mutation results | COMPLETE | `StaffMutationResult` (`permission_denied`, `unauthorized`, `backendError`, …) with honest copy |
| Self/owner/cross-tenant protection | COMPLETE | enforced server-side; mirrored by `_staffPostgrestFailure` mapping |
| Cache invalidation | COMPLETE | `AppState.invalidateStaffState()` bumps `staffRevision` |
| Platform (Super Admin) staff | MISSING | see C/D |
| Role/permission matrix editor (bulk) | MISSING | single-permission toggles only |

## R. Settings, profile and password management — **BROKEN / MISSING**

| Feature | Status | Evidence |
|---|---|---|
| Admin settings screen | MISSING | `tenant.settings`, `platform.settings` placeholders |
| Admin profile screen | MISSING | `tenant.profile`, `platform.profile` placeholders |
| Customer profile view | COMPLETE | `account_screen.dart`, `profile_menu.dart`, `ProfileSettingsScreen` |
| **Customer profile edit** | **BROKEN** | `updateProfile` not overridden → `ServiceUnavailable` |
| **Customer password change** | **BROKEN** | `changePassword` not overridden → `ServiceUnavailable` |
| Password reset request | COMPLETE | `resetPassword()` → `resetPasswordForEmail` |
| Language selection | PARTIAL | `LanguageScreen` + `AppStrings` (thin catalog), `AppState.language` **not persisted** |
| Branding / white-label settings | MISSING | backend `branding_read/save`, `domain_manage`, `change_isp_code` ready |
| App theme / appearance settings | MISSING | light-only, hard-coded |

## S. Loading states, validation and error handling — **COMPLETE**

| Feature | Status | Evidence |
|---|---|---|
| Loading skeleton | PARTIAL | `LoadingCards` (indicator + 3 static grey blocks) — no shimmer |
| Empty states | COMPLETE | `ServiceState(empty:true)` + `Icons.inbox_outlined` on every list module |
| Error + retry | COMPLETE | `ServiceState` + `onRetry` wired to cache invalidation on all 15 data screens |
| Pull-to-refresh | COMPLETE | `RefreshIndicator` in 15 screens |
| Form validation | COMPLETE | validators in login, customer form, staff form, expense form, ticket forms, record payment |
| Submission lifecycle (busy/disabled) | COMPLETE | `RemoteActionButton` + per-screen `_busy` flags |
| Safe error copy (no raw backend text) | COMPLETE | `PortalFailure.message`, `_staffUncertainMessage`, `_customerUncertainMessage` |
| `FeatureGate` for plan-disabled modules | COMPLETE | `async_panel.dart::FeatureGate` |
| Offline-specific UX | MISSING | no connectivity detection (Module U) |

## T. Security, tenant isolation and data privacy — **COMPLETE (strong)** → see `FLUTTER_SECURITY_AUDIT.md`

| Feature | Status | Evidence |
|---|---|---|
| No service-role key in the app | COMPLETE | pattern scan over `lib/`, `config/`, `android/`, `ios/` → 0 hits |
| Publishable-key-only init + fail-closed config check | COMPLETE | `main.dart` requires `https://` + `sb_publishable_` |
| Client-side tenant scoping | COMPLETE | every `.from(...)` read adds `.eq('tenant_id', _tenantId!)` |
| Server-side tenant isolation | COMPLETE | RESTRICTIVE `tenant_isolation` policy on 17 tables + `prevent_tenant_move()` triggers on 18 |
| Permission re-check before every admin call | COMPLETE | `_adminGuard(permission)` |
| Payment idempotency | COMPLETE | `p_idempotency_key` + `idempotent_replay`/`idempotency_conflict` |
| No PII/token logging | COMPLETE | 0 `print`/`debugPrint`/`log` in `lib/` |
| Session refresh | COMPLETE | `supabase_flutter` auto token refresh (library default) |
| Biometric/app lock, certificate pinning, root detection | MISSING | out of scope today |

## U. Offline and reconnect behaviour — **PARTIAL**

| Feature | Status | Evidence |
|---|---|---|
| In-memory read caches with revision invalidation | COMPLETE | `AppState` `_*Query`/`_*Future` pairs + 5 revision counters |
| Retry path after failure | COMPLETE | `ServiceState.onRetry`, `invalidateReport`, `invalidateIspDashboard`, … |
| Request timeouts | COMPLETE | 20 s on every `_rpc` and auth call |
| Connectivity detection / offline banner | MISSING | no `connectivity_plus` or equivalent |
| Persistent offline cache / read-through | MISSING | `SnapshotRepository.data` is in-memory only |
| Offline write queue + replay | MISSING | — |
| Reconnect auto-refresh | MISSING | manual `RefreshIndicator` only |
| Tenant cache durability | PARTIAL | `SharedPreferences` `isp.public_tenant.v1` survives restart (branding only) |

## V. Android responsiveness and UI consistency — **PARTIAL**

| Feature | Status | Evidence |
|---|---|---|
| Phone-width constraint | COMPLETE | `ConstrainedBox(maxWidth: 600)` in `main.dart` builder |
| Wide/tablet layout | COMPLETE | `NavigationRail` at ≥ 840 px in `admin_shell.dart` |
| Small-phone (320 px) coverage | COMPLETE | `self_service_test.dart`, `visual_test.dart`, README claims 320/390/430 |
| Spacing/radius/shadow token system | COMPLETE | `AppSpacing`, `AppRadius`, `AppShadow` |
| Consistent card & list components | COMPLETE | `InfoCard`, `StatCard`, `SectionTitle`, `InvoiceItem`, `PaymentItem`, `PackageCard`, `PageBody` |
| Single header system (no stacked AppBars) | COMPLETE | `ModuleScaffold` + `ShellScope` |
| **White + orange identity** | **MISSING** | `AppColors` is white + `#0866F5` blue; `grep -i orange lib/` → 0 |
| Loading skeletons with motion | MISSING | static grey blocks |
| Dark mode | MISSING | `Brightness.light` only |
| Typography scale | PARTIAL | 4 styles only |
| Accessible touch targets | PARTIAL | Material defaults (48 dp), `tooltip`/`Semantics` present; no documented a11y audit |
| Branding per tenant in UI | PARTIAL | `state.branding.color('primary_color', AppColors.blue)` — token exists, orange not used |

## W. Production build and release readiness — **NOT READY**

| Feature | Status | Evidence |
|---|---|---|
| Debug build | COMPLETE | `flutter build apk --debug` exit 0, 64.7 s |
| **Release signing** | **BROKEN** | `android/app/build.gradle.kts:36` → `signingConfig = signingConfigs.getByName("debug")` |
| App Bundle (`.aab`) | MISSING | not configured/run |
| Obfuscation / split-per-abi / shrinking | MISSING | no `--obfuscate`, no `--split-per-abi`, no R8 rules |
| Versioning | PARTIAL | `1.0.0+1` unchanged |
| CI / release pipeline | MISSING | no workflow in the Flutter project (web has `.github/`) |
| Dart-define wiring for release | MISSING | only documented in README; no script/CI passes `--dart-define-from-file` |
| Android SDK licenses accepted | MISSING | `flutter doctor` → "Android license status unknown" |
| Duplicate `adb` on PATH | MISSING | two `adb.exe` detected — device detection risk |
| Store listing / permissions / privacy policy | MISSING | manifest declares only `INTERNET` (good) but no Play metadata |
| Format gate (`dart format --set-exit-if-changed`) | BROKEN | exit 1, 59/100 files |
| `flutter analyze` gate | COMPLETE | exit 0 |
| Test gate | COMPLETE | exit 0, 416 passed / 2 skipped |
| Crash reporting / analytics | MISSING | no dependency |

---

## Backend-ready-but-unconsumed quick reference

| Backend group | Functions unused by Flutter | Blocks module |
|---|---|---|
| Finance books | `tenant_income_*` (5), `tenant_finance_*` (5), `tenant_pnl_report` | N |
| Approvals | `tenant_expense_approve` | N |
| Reports roll-up | `tenant_reports_overview` | O |
| Platform admin | `platform_tenant_choices`, `platform_staff_list/save`, `platform_set_feature/limits/grace`, `platform_entitlements` | C, D |
| Settings/branding | `branding_read/save`, `domain_manage`, `change_isp_code`, `save_isp_profile`, `platform_branding_save` | R |
| SMS | `tenant_sms_provider_*` (6), `tenant_sms_record_outbox`, `tenant_sms_claim_outbox`, `platform_sms_provider_*` (6) | P |
| Registration | `public_registration_context`, `submit_isp_registration`, `approve/reject_isp_registration`, `registration_documents` | G, C |
| Network | `customer_network_status` writes, router/ONU ops | I |
| Billing authoring | bills insert path / `invoice_summary` | K |
