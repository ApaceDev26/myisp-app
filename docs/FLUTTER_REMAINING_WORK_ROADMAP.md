# My ISP — Flutter Remaining Work Roadmap

**Basis:** evidence-based, derived from `FLUTTER_FULL_AUDIT.md`, `FLUTTER_FEATURE_MATRIX.md`, `FLUTTER_SECURITY_AUDIT.md` and `FLUTTER_TEST_BASELINE.md`. Every "reuse" entry was verified in source; every "backend dependency" was verified to exist (or not) in `web/supabase/migrations/`.

**Ordering principle (as instructed):** broken core functionality → authentication & security → role/tenant isolation → customer & billing operations → payment & finance → reports & management → UI/UX → production readiness. A **Phase 0** enabler precedes them because the project has no version control, no release signing and a red format gate — nothing below can be safely delivered without it.

**Effort scale:** S ≈ 0.5–1 day · M ≈ 2–4 days · L ≈ 1–2 weeks · XL ≈ 2–4 weeks.

---

## Phase overview

| Phase | Name | Priority | Effort | Unblocks |
|---|---|---|---|---|
| **0** | Foundation, hygiene & release hardening | Enabler | M | everything |
| **1** | Fix broken core functionality | 1 (highest) | L | production usability |
| **2** | Authentication & security hardening | 2 | M | production trust |
| **3** | Role & tenant isolation — Super Admin workspace | 3 | L | platform operations |
| **4** | Customer & billing operations | 4 | L | daily ISP work |
| **5** | Payment & finance books | 5 | L | accounting |
| **6** | Reports, notifications & SMS | 6 | M | engagement |
| **7** | Premium UI/UX (white + orange) | 7 | M | brand, polish |
| **8** | Production release readiness | 8 | M | launch |

---

# Phase 0 — Foundation, hygiene & release hardening

**Why first:** `git` is absent (F-01), the format gate is red (F-10), release builds are debug-signed (F-02), and there is no CI. Every later phase needs a safe revert point and a green gate.

**Features**
1. Initialise Git for `APP ANdriod` (or add it to a repo) with a `.gitignore` that already excludes `build/`, `.dart_tool/`, `android/.gradle`, and — after SEC-01 — `config/supabase.public.json`.
2. One review-only `dart format lib test` commit (59 files, whitespace-only).
3. Bump the Supabase SDK patch line (`supabase_flutter 2.18.0 → 2.18.3` and friends).
4. Create a release keystore outside the repo; wire `key.properties` via env vars; set `signingConfig` per build type.
5. Add a CI workflow: `pub get` → `format --set-exit-if-changed` → `analyze` → `test` → `build apk --debug`.
6. Accept Android SDK licenses; resolve the duplicate `adb` on PATH.
7. Add lint rules `avoid_print` / `avoid_debug_print` (there are already zero prints — lock it in).

**Reuse:** existing `analysis_options.yaml`, existing `README.md` run instructions, existing `artifacts/` convention.
**Missing:** everything in the list above.
**Files:** `.gitignore`, `android/app/build.gradle.kts`, `android/key.properties` (git-ignored), `.github/workflows/flutter-ci.yml`, `analysis_options.yaml`, `pubspec.yaml`, `pubspec.lock`.
**Backend dependencies:** none.
**Security risks:** do **not** commit the keystore or its passwords; keep `config/supabase.public.json` out of history once VCS exists.
**Acceptance criteria:** `git log` exists; `dart format --set-exit-if-changed lib test` = 0; `flutter analyze` = 0; `flutter test` ≥ 416 passed; `flutter build apk --debug` = 0; `flutter build apk --release` = 0 **and** `apksigner verify` shows the new certificate; CI green.
**Tests:** CI itself is the gate; add a `format` check job.

---

# Phase 1 — Fix broken core functionality (priority 1)

The app currently **lies by omission**: it renders live screens whose every submit returns *"Your ISP has not connected this service yet."* This is the highest-value work in the project.

## 1A. Customer self-service write paths (F-04, Module G/R)

| Broken op | Fix | Backend dependency |
|---|---|---|
| `updateProfile` | Implement via Supabase `auth.updateUser` for identity fields + `update_tenant_customer` (or a profile RPC) for customer fields | `update_tenant_customer` **exists** (`202610070018`); confirm which columns a customer may self-edit via RLS |
| `changePassword` | `client.auth.updateUser(password: …)` with current-password re-auth | Supabase Auth — **no migration needed** |
| `documentUrl` | Short-lived signed URL, or a `SECURITY DEFINER` RPC returning a scoped path | **Requires a new backend function** (do not invent one client-side) |
| `requestPayment` | Either (a) integrate a gateway, or (b) replace the CTA with an honest "pay at your ISP / record in the staff app" state | **No hosted gateway exists** — `endpoints.dart` is explicit. Product decision required |
| `requestConnection` | Wire `NewConnectionScreen` to `new_connection_requests` insert (RLS `customer_create_request` policy already exists) | Table + policy **exist** |
| `claimOffer` | Decide: offers are display-only in the backend. Either implement `offers` claim action server-side or remove the button | **No hosted claim action** |

**Reuse:** `ProfileSettingsScreen`, the password form in `account_screen.dart`, `RemoteActionButton`, `CustomerMutationResult` mapping, `_adminGuard`.
**Missing:** the 6 implementations above plus their tests.
**Files:** `lib/core/services/supabase_portal_service.dart`, `lib/features/account/account_screen.dart`, `lib/features/self_service/portal_screens.dart`, `lib/features/self_service/request_screens.dart`, `test/customer_mutations_test.dart`.
**Security risks:** customer self-edit must be constrained by RLS, not by the form; never let a customer set `tenant_id`, `user_id` or `status`.
**Acceptance criteria:** each screen's submit produces a real, server-acknowledged state change or an honest typed error — never `ServiceUnavailable` for a hosted capability; a customer still cannot edit another customer's row (backend-verified).
**Tests:** unit tests for each new service method (success/42501/malformed); one widget test per screen asserting the failure path.

## 1B. Tenant settings, profile & packages placeholders (F-06, Modules R/J)

Replace `ModulePlaceholderScreen` for `tenant.settings`, `tenant.profile`, `tenant.packages` with real screens backed by:
* `save_isp_profile(jsonb)` (exists, `202610030009`) → ISP profile/settings;
* the `packages` table + `available_packages` policy (exist) → package CRUD;
* `branding_read(uuid)` / `branding_save(uuid,jsonb,boolean)` (exist, `202610020006`) → branding settings.

**Reuse:** `ModuleScaffold`, list/detail/form patterns from `staff_list_screen.dart` / `staff_form_screen.dart`, `_adminGuard`, `AppState` cache + revision pattern.
**Missing:** 3 screens, 3 service methods, models, tests.
**Files:** `lib/navigation/app_navigation.dart` (swap builders), new `lib/features/packages/isp_packages_screen.dart`, new `lib/features/settings/*`, `portal_service.dart`, `supabase_portal_service.dart`.
**Backend dependencies:** `save_isp_profile`, `branding_read`, `branding_save` — **verify they are deployed on the hosted project**, not only present in the repo.
**Security risks:** `branding_save` and `domain_manage` must remain admin/owner-gated; package prices affect every invoice, so `packages` writes should be owner-only.
**Acceptance criteria:** no `_module('…')` remains for the three tenant items; each has list/form/empty/error/retry and a dedicated test file; route guard still denies without permission.
**Tests:** ≥ 25 new widget/unit tests mirroring `phase15_test.dart`.

## 1C. Dead customer affordances

Remove or gate UI that can never work: `UsageScreen` (no telemetry), Referral, Equipment/device actions, Notification preferences, Account deletion, Attachment upload, Connection-request history.

**Reuse:** `endpoints.dart::unavailable` map — it already documents each one honestly.
**Acceptance criteria:** the customer shell never offers an action that is guaranteed to fail; the map in `endpoints.dart` is refreshed (F-18) to reflect which capabilities are now hosted.

---

# Phase 2 — Authentication & security hardening (priority 2)

**Features**
1. **Step-up authentication** before money movement (`record_tenant_payment`) and before staff permission edits (SEC-04).
2. **Session-expiry UX**: on `AuthException`/`401` from any guarded call, show a re-auth prompt instead of a generic retry (currently the session is silently cleared).
3. **Supabase Auth server settings** (dashboard, outside the repo): enable refresh-token rotation + idle timeout, MFA for `super_admin`, and failed-attempt lockout.
4. **Android hardening** (SEC-05): `android:allowBackup="false"` (or `dataExtractionRules` excluding auth storage), `FLAG_SECURE` on payment/record-payment screens.
5. **Password-reset completion flow**: recovery redirect + new-password screen (currently only the *request* works).
6. Confirm `SignOutScope` decision (SEC-03): either accept local-only + short idle timeout, or move to global scope.

**Reuse:** `_adminGuard`, `AdmissionPolicy`, `AppState.logout()`, `RouteGuard`, `sessionChanges` listener.
**Missing:** a re-auth dialog widget, a recovery-redirect screen, Android XML rules.
**Files:** `lib/features/payments/record_payment_screen.dart`, `lib/features/staff/staff_permission_editor.dart`, `lib/features/auth/*`, `android/app/src/main/AndroidManifest.xml`, new `android/res/xml/backup_rules.xml`, `lib/core/widgets/async_panel.dart`.
**Backend dependencies:** Supabase Auth configuration only; **no new migration**.
**Security risks:** `FLAG_SECURE` must not break legitimate screenshots for support; step-up auth must not deadlock the app on session expiry.
**Acceptance criteria:** an expired token mid-flow lands on a re-auth screen, not a dead retry loop; `adb shell dumpsys package` shows `allowBackup=false`; money movement requires a fresh credential within the last N minutes; cross-tenant read/write still returns 0 rows / `42501` (see Phase 2 test note).
**Tests:** add the **first backend integration tests** (from `FLUTTER_TEST_BASELINE.md` §3.3) against a dedicated QA Supabase project: cross-tenant read, cross-tenant write, disabled staff, customer-calls-admin-RPC.

---

# Phase 3 — Role & tenant isolation: Super Admin workspace (priority 3)

Today six of seven platform modules are placeholders (F-03). The shell, role plumbing, permission model and `PlatformReportsScreen` already exist and are tested — this phase fills the modules.

| Module | Backend functions ready & unused |
|---|---|
| Platform dashboard | `platform_read('overview')` (**already consumed** by reports), `platform_automation_health` |
| ISPs / tenants list + detail | `platform_tenant_choices`, `platform_read('tenants')`, `platform_set_feature`, `platform_set_limits`, `platform_set_grace` |
| Plans / subscriptions | `platform_entitlements`, `plan_features`, `platform_set_feature` |
| Super Admin staff | `platform_staff_list`, `platform_staff_save` |
| System settings | `platform_settings`, `platform_branding_save`, `domain_manage`, `change_isp_code` |
| Profile / account | Supabase Auth + own membership read |
| ISP self-registration queue | `public_registration_context`, `submit_isp_registration`, `approve_isp_registration`, `reject_isp_registration`, `registration_documents` (web has `/super-admin/registrations`) |

**Reuse:** `RoleAppShell`, `RouteGuard` with the already-declared `platform.*` permissions, `PlatformReportsScreen` as the screen template, `_platformReportGuard()` as the service template, `AppState.loadPlatformReportOverview` caching pattern.
**Missing:** 6 screens + `loadPlatform*` service methods + models + a platform cache section in `AppState`.
**Files:** new `lib/features/platform/*`, `lib/core/services/supabase_portal_service.dart`, `lib/navigation/app_navigation.dart` (swap 6 builders), new `lib/core/models/platform_*.dart`.
**Backend dependencies:** all listed above — **verify hosted deployment state first**, especially anything from `202610070015`/`202610070017`.
**Security risks:** this is the *platform* blast radius. `platform_mutate` must stay behind `require_platform_permission`; never call it from a cached/stale context; `super_admin_employee` must keep failing closed without `tenants.view`/`plans.view`/etc. Registration approval must not leak application documents to non-approvers.
**Acceptance criteria:** zero `_module('…')` remain on the platform side; every platform screen denies gracefully for a non-platform role; a `super_admin_employee` without `tenants.view` cannot open the tenants module by direct navigation; `PlatformReportsScreen` gains the test it currently lacks.
**Tests:** a new `platform_modules_test.dart` (≥ 30 tests) mirroring `phase15_test.dart`.

---

# Phase 4 — Customer & billing operations (priority 4)

## 4A. Monthly invoice generation (Module K — the single biggest functional gap)

The app can **read** and **collect** invoices but cannot **create** them: the only `.insert()` calls in all of `lib/` are `ticket_messages`.

| Decision | Option A | Option B |
|---|---|---|
| Shape | Client-side "Generate invoices for month X" action calling a new `SECURITY DEFINER` RPC | Rely on a Postgres scheduled job (`billing_day` already exists on `customers`) and expose only a status/preview UI |
| Pros | Simple, matches existing RPC-only style | No client in the loop; safer for large tenants |
| Cons | Long-running for big tenants | Needs `pg_cron` and more backend work |
| Recommendation | **B preferred, A acceptable** — either way the write must be a server function, never a client `bills` insert |

**Reuse:** `IspBillingScreen`, `IspInvoiceQuery`, `tenant_billing_report` for post-generation verification, the `ExpenseMutationResult`-style typed envelope pattern, `_adminGuard(permission: 'billing.create')`.
**Missing:** the RPC itself (**new backend work — do not invent it client-side**), a `Generate invoices` action + confirmation + progress state, and a `billing.create` permission key.
**Files:** new migration in `web/supabase/migrations/` (backend owner), `lib/features/billing/isp_billing_screen.dart`, `portal_service.dart`, `supabase_portal_service.dart`, `app_navigation.dart` permission entry.
**Backend dependencies:** `bills`, `customers.billing_day`, `packages.monthly_price`; an idempotency key ("month + tenant + customer" must never bill twice).
**Security risks:** double-billing is the worst possible defect. The RPC must lock rows, be idempotent per `(tenant, customer, billing_month)`, and be owner/admin-only.
**Acceptance criteria:** generating twice for the same month creates no duplicates; invoice count equals active customers with a package; `tenant_billing_report` totals match immediately after; a staff member without the new permission sees no button and gets `42501` if forced.
**Tests:** ≥ 20 tests including a duplicate-generation regression test.

## 4B. Package & subscription management (Module J)

Full tenant-side package CRUD: name, speed, price, active/popular flags, and the assignment flow to a customer.

**Reuse:** `loadIspPackages()` (already implemented, currently only feeds the customer form), `packages_screen.dart` (customer view), staff CRUD screen patterns.
**Missing:** `tenant_packages_list/save` service methods (table + `available_packages` policy exist), a package list/form/archive screen.
**Files:** new `lib/features/packages/isp_packages_screen.dart`, `lib/features/packages/isp_package_form_screen.dart`, `app_navigation.dart`.
**Backend dependencies:** `packages` table (RLS on, `available_packages` read policy) — decide whether writes go through direct CRUD (`admin_insert`/`admin_update` + `can_manage('packages')`) or a new RPC.
**Security risks:** a package price change must not silently rewrite historical invoices (backend `protect_invoice_history` exists — verify it covers this).
**Acceptance criteria:** packages can be created/edited/archived from the app; archiving never deletes; the customer form picker reflects changes immediately after cache invalidation.
**Tests:** ≥ 15 tests.

## 4C. Connection management (Module I — currently read-only)

Staff-side connection control: view `customer_connections`, toggle service state, view `customer_network_status`.

**Reuse:** `ConnectionStatus` enum, `set_customer_service_status` flow as the template.
**Missing:** connection list/detail screens and their service methods.
**Backend dependencies:** `customer_connections`, `customer_network_status` tables + policies exist; **writes may need a new RPC** — verify first.
**Acceptance criteria:** a status toggle is server-acknowledged and audit-logged; a technician role cannot bill.
**Tests:** ≥ 10 tests.

---

# Phase 5 — Payment & finance books (priority 5)

Closes Module N. The backend already ships the whole finance workspace (web commit `c287d3a`); Flutter consumes none of it.

| Backend function | Purpose | Flutter status |
|---|---|---|
| `tenant_income_list` / `tenant_income_save` / `tenant_income_void` | Income books | unused |
| `tenant_income_categories` / `tenant_income_category_save` | Income categories | unused |
| `tenant_finance_accounts` / `tenant_finance_account_save` / `tenant_finance_settings` / `tenant_finance_context` | Chart of accounts + settings | unused |
| `tenant_expense_approve` | **Expense approval workflow** | unused (F-08) |
| `tenant_pnl_report` | True P&L | unused — Flutter currently synthesises P&L from collection + expense reports |

**Features:** Income list/form/categories; finance accounts + settings screen; expense approval queue (submit → approve/reject → post); replace the synthesised P&L with `tenant_pnl_report`.
**Reuse:** the entire Phase 17 expense stack (`expenses_screen.dart`, `expense_form_screen.dart`, `expense_categories_screen.dart`, `ExpenseMutationResult`, `_expenseEnvelope`, `expenseRevision`) is a near-exact template — mirror it for income.
**Missing:** ~5 screens, ~10 service methods, models, and an `incomeRevision`/`financeRevision` pair in `AppState`.
**Files:** new `lib/features/finance/*`, `lib/core/models/isp_income.dart`, `isp_finance_accounts.dart`, `portal_service.dart`, `supabase_portal_service.dart`, `app_state.dart`, `app_navigation.dart` (new `tenant.finance` route).
**Backend dependencies:** all the functions above — **verify they are deployed on the hosted project** (migration `202610090002` was still modified in the web working tree at audit time).
**Security risks:** approvals must be owner/approver-gated server-side; an approver must not approve their own expense (verify backend); voided rows must stay excluded from every total.
**Acceptance criteria:** income can be recorded/edited/voided; an expense created by staff cannot be self-approved; the P&L screen's income equals `tenant_pnl_report` totals; voiding updates every total on refresh.
**Tests:** ≥ 40 tests mirroring `phase17_test.dart`.

---

# Phase 6 — Reports, notifications & SMS (priority 6)

**Features**
1. **Tenant notification centre** (`tenant.notifications` placeholder) — backend `notification_recipients` + `customer_mark_notifications_read` already exist; an admin-side read/trigger surface is needed.
2. **Push notifications** — add `firebase_messaging` (or Supabase Realtime) + a `notification_recipients` write path; register the FCM token; Android manifest + notification channel.
3. **SMS** — surface the existing `tenant_sms_provider_*` / `tenant_sms_record_outbox` / `tenant_sms_claim_outbox` stack as a settings screen + "send reminder" actions on the due list.
4. **Reports overview roll-up** — consume `tenant_reports_overview` (new migration `202610090003`) as the reports home hero, replacing the current hand-composed header.
5. **Export** — CSV/PDF for reports and the customer list.
6. **Support module** for the tenant workspace (`tenant.support` placeholder) backed by `support_tickets` / `ticket_messages`.

**Reuse:** `ReportsHomeScreen` + `_loadReport` caching, the customer `NotificationsScreen`, `IspDueScreen` rows for "send reminder" buttons.
**Missing:** push dependency + channel, SMS settings screen, tenant notification centre, export plumbing.
**Files:** `pubspec.yaml`, `lib/features/reports/*`, new `lib/features/notifications/*`, new `lib/features/sms/*`, `android/app/src/main/AndroidManifest.xml`, `app_navigation.dart`.
**Backend dependencies:** `tenant_sms_*`, `platform_sms_*`, `notification_recipients`, `tenant_reports_overview` — **verify hosted deployment**.
**Security risks:** SMS costs money — gate send actions by permission and rate-limit server-side; never log message bodies (phone numbers are PII); push tokens are account-bound and must be deleted on sign-out.
**Acceptance criteria:** an admin sees tenant notifications; a due customer can be reminded by SMS with the send recorded in the outbox; reports home renders the server roll-up; exports contain only the caller's tenant rows.
**Tests:** ≥ 25 tests; SMS tests must use a fake sender, never a real gateway.

---

# Phase 7 — Premium mobile UI/UX: white + orange (priority 7)

No working screen is redesigned gratuitously — the token system means a re-skin lands everywhere at once.

**Features**
1. **White + orange identity (F-12):** introduce `AppColors.primary` in the orange family, a tinted near-white background, and keep `navy`/`muted` for text. Because `appTheme()` already takes `primary/secondary/accent` and `state.branding.color('primary_color', …)` already feeds it, the change is one-token-wide. Keep `amber #D97706` distinct from the new primary so "due today" never reads as "overdue".
2. **Animated loading skeletons** — replace `LoadingCards`' static grey blocks with a shimmer/pulse (hand-rolled `AnimationController`, no new dependency).
3. **Dark mode** — `ThemeData.dark` + `useMaterial3` colour roles; respect `MediaQuery.platformBrightness`.
4. **Typography scale** — full `display/headline/title/body/label` set with the existing `Nirmala`/`Noto Sans Bengali` fallback.
5. **Motion polish** — implicit animations on `StatCard` value changes, drawer/rail selection, and the record-payment success state.
6. **Offline & reconnect (F-11, Module U)** — add `connectivity_plus`, a persistent reconnect banner, auto-refresh on reconnect, and a "showing cached data" tag.
7. **Accessibility pass** — explicit 48 dp minimums, contrast audit of the new orange on white, `Semantics` on financial figures, screen-reader labels on every icon-only button.

**Reuse:** `AppColors`/`AppSpacing`/`AppRadius`/`AppShadow` token structure, `ServiceState`, `InfoCard`/`StatCard`, the branding override path.
**Missing:** dark theme data, animation controllers, `connectivity_plus`, an a11y checklist.
**Files:** `lib/core/theme/app_theme.dart`, `lib/core/widgets/async_panel.dart`, `lib/core/widgets/components.dart`, `lib/main.dart`, `pubspec.yaml`, `lib/features/dashboard/isp_dashboard_screen.dart`.
**Backend dependencies:** none.
**Security risks:** none; but do not add analytics while doing this.
**Acceptance criteria:** no `#0866F5` remains as the primary; the app renders correctly in light **and** dark; skeletons animate ≤ 1.5 s loops without jank; a 320 px phone shows no overflow; `flutter test` stays green including the existing 320 px tests.
**Tests:** re-run `visual_test.dart`; add a dark-mode render test and a semantics test.

---

# Phase 8 — Production readiness (priority 8)

**Features**
1. Signed **`.aab`** with `--obfuscate --split-debug-info`; enable R8 shrinking and resource shrinking.
2. Version strategy beyond `1.0.0+1`; release notes.
3. Play Store metadata, privacy policy, data-safety form, permission declarations (only `INTERNET` today — good).
4. Crash reporting (e.g. Sentry/Crashlytics) with PII scrubbing; a performance/ANR monitoring baseline.
5. Release smoke test on a physical device (the Samsung SM-E135F used in the self-service phase is a known-good target).
6. End-to-end QA against a **dedicated QA Supabase project** for all five roles.
7. Runbook: key rotation, publishable-key rotation, keystore custody, rollback.

**Reuse:** existing `artifacts/` convention for release logs; existing debug-build pipeline.
**Missing:** all of the above.
**Files:** `android/app/build.gradle.kts`, `pubspec.yaml`, new `tool/release.sh`, `.github/workflows/release.yml`, store assets.
**Backend dependencies:** none.
**Security risks:** keystore custody; ensure obfuscation mapping files are retained; verify no PII reaches crash reports.
**Acceptance criteria:** a signed `.aab` passes Google Play pre-launch checks; a fresh install on Android 14 completes sign-in for all five roles; crash-free session rate is measurable; the release pipeline is reproducible from a clean checkout.
**Tests:** a manual five-role QA script + an automated `flutter drive` smoke flow.

---

## Cross-cutting rules for every phase

1. **Never invent a backend endpoint.** If a feature needs a new RPC, it is authored in `web/supabase/migrations/` by the backend owner and verified deployed before the Flutter work starts.
2. **Never weaken a guard.** `_adminGuard`, `RouteGuard` and `UnconnectedPortalService`'s fail-closed behaviour are load-bearing.
3. **Never duplicate schema.** The Flutter app is a strict subset of the web app's backend.
4. **Keep the three-layer fail-closed model** and add a test at each layer touched.
5. **Every phase ends with:** `flutter analyze` = 0, `flutter test` = 0 (≥ the previous count), `dart format --set-exit-if-changed lib test` = 0, `flutter build apk --debug` = 0.
