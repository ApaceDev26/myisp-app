# Phase 22A: Dedicated staging and physical Android real login

Date: 2026-10-16 (Asia/Dhaka). **BLOCKED: staging identity/provisioning approval is unavailable. No project created, migration executed, account/tenant/financial fixture written, or phone login attempted. Zero production or staging Supabase requests.**

## 1. Baseline and preservation

Flutter `main`, HEAD `0b56a1943823af0ad5a8d7ff9d3d116f68baa90d`. Web HEAD `0d0337c2c4bf8e8baaf97aacc8791f310b6375f5`. Both have existing uncommitted work. All Phase 18–21C Flutter/configuration diagnosis changes were preserved: finance/expense/payment/report models and forms, services/cache, collection screen, tests, fixtures, scripts, examples and reports. No reset, clean, stash, revert, commit or push occurred.

Web was inspected read-only. Its finance/login source/tests, documentation/tools and new migrations belong to the existing external working tree, not this task. Two new migration files appeared after the first inventory observation: the candidate count rose from 30 to 32 during this audit. Source must be frozen and rehashed before any migration approval. No claim is made that the Web tree was clean or unchanged by other work.

The prior Phase 18/19/20/21B reports, runbook, Phase 21C report, startup diagnosis and config README were reviewed alongside startup logic, precision models, SQL definitions and existing guards/runner. No Flutter product source was edited in Phase 22A.

## 2. Actual Phase 21C state and new compatibility finding

Flutter's exact decimal parser and storage-safe limit of 999999999999 cents are present. Raw form text reaches integer-cent serialization without rounding; negative opening balances still require authorized overdraft. Payment remaining-due arithmetic uses cents. Existing posted locks, permissions and self-approval semantics remain unchanged. New regression tests are present and rerun below.

Historical income pagination lacks the unique tie-breaker; the local non-executed proposal and external `202610160001_finance_precision_pagination.sql` add ID ordering to selection and aggregation. Deployment, fixed-snapshot database behavior, overflow/concurrency and offset behavior under changing data remain UNVERIFIED.

**New FAIL: latest local contract drift.** External `202610160003_finance_request_integrity.sql` moves old save implementations into app_private and adds public wrappers with `p_request_key uuid default null`. A missing key returns validation failure: this is semantically required despite the default. `tenant_income_save` is now incompatible with the earlier Flutter fixture/caller; related `tenant_expense_save`, outside the 13-RPC list, has the same change. Current Flutter does not send or preserve this request key. The old mocked all-13 test still passes against its historical snapshot; it is not proof of latest backend compatibility.

The audit records **12/13 unchanged signatures and 1 FAIL_SIGNATURE_DRIFT** rather than rewriting the fixture or weakening tests. Resolving the save-request lifecycle/idempotency/error handling is a coordinated local integration follow-up before applying the new backend contract; not a reason to invoke writes or modify the read-only Web repository. No deployment of any new migration is inferred.

## 3. Isolation and staging discovery

Only authorized local metadata was inspected. `config/phase20.staging.local.json` and `config/supabase.staging.local.json` are absent; no relevant MYISP/SUPABASE environment-variable names were present. The existing populated public configuration is protected and was not opened, copied, used or sent to a backend in this phase. No Dashboard organization listing, CLI login or project discovery request was attempted.

Existing preflight validates canonical HTTPS project URL/ref, explicit host allowlist, non-production approval/reference and a built-in protected-project denylist before any HTTP. The new **offline-only** compile-config check reuses that gate and requires exactly SUPABASE_URL and SUPABASE_PUBLISHABLE_KEY; extra tokens, secret keys, wrong names, demo flags and mismatched/protected targets fail closed. It has no network, process-launch, provisioning or migration path. Passing the syntax/identity guard is local evidence, not independently proven project ownership or hosted access.

Missing app compile variables: **SUPABASE_URL**, **SUPABASE_PUBLISHABLE_KEY**, from the same independently approved staging project. Missing verification inputs include approved project identity/ref and approval record, existing QA subjects/sessions, deployed catalog evidence, reviewed read-function dependencies, and two-tenant fixture expectations. Never paste secret values to clear these blockers.

## 4. Approval gates and ready-to-use proposal

See [PHASE_22A_APPROVAL_AND_SETUP.md](PHASE_22A_APPROVAL_AND_SETUP.md) for the concrete Dashboard checklist, exact migration snapshot, recovery strategy, synthetic identities/tenants and staged phone procedure.

| Gate | Proposed action | Status |
|---|---|---|
| 1 Project | `my-isp-staging-qa`, proposed Singapore, user-selected organization; available Free option only, no paid resources; create empty isolated project only | AWAITING EXPLICIT APPROVAL and organization |
| 2 Migrations | Exact frozen candidate inventory to a named staging ref, after request-key compatibility resolution and platform prerequisite review | BLOCKED; ref unassigned, source not frozen, not authorized |
| 3 Auth identities | Eight synthetic users spanning five roles/two tenants, approved test inbox/credential delivery | BLOCKED; separately authorized account creation required |
| 4 Tenants/roles | QA A/B, platform role assignments, membership, grant and feature fixtures | BLOCKED; separate fixture-write approval required |
| 5 Finance | Explicit synthetic account/income/expense/payment/status fixtures and any selected mutation cases | BLOCKED; separate financial-write approval required |

No paid plan/upgrade was chosen. Actual availability, free quota and pricing have not been checked in a hosted account; stop if any charge is required. No authenticated provisioning account/tool session was supplied; the prepared Dashboard checklist is human-executable after approval. Gate 1 approval does not approve Gates 2–5. Migration/account/fixture request templates intentionally require the real staging ref and exact scope before submission.

## 5. Migration inventory and RPC matrix

[phase22a_migration_inventory.json](phase22a_migration_inventory.json) records SHA-256 for **32 files**, chronological order, predecessor chain, **12 checked dependency edges**, latest finance definition location/signature and the original Flutter fixture signature. Static checks validate unique versions and declared predecessor presence/order. They do not execute PostgreSQL or prove exhaustive dependency resolution.

| Order | Candidate migration |
|---:|---|
| 1 | `202610020001_initial.sql` |
| 2 | `202610020002_tenant_foundation.sql` |
| 3 | `202610020003_tenant_isolation.sql` |
| 4 | `202610020004_platform_admin.sql` |
| 5 | `202610020005_feature_limits.sql` |
| 6 | `202610020006_white_label_domains.sql` |
| 7 | `202610020007_customer_notification_read.sql` |
| 8 | `202610020008_network_backend.sql` |
| 9 | `202610030009_admin_operations.sql` |
| 10 | `202610030010_platform_www_host.sql` |
| 11 | `202610030011_portal_architecture.sql` |
| 12 | `202610030012_network_operations.sql` |
| 13 | `202610060013_admin_operations_layer.sql` |
| 14 | `202610070014_tenant_automation_status.sql` |
| 15 | `202610070015_isp_self_registration.sql` |
| 16 | `202610070016_record_tenant_payment.sql` |
| 17 | `202610070017_registration_documents.sql` |
| 18 | `202610070018_tenant_customer_mutations.sql` |
| 19 | `202610080001_registration_notification_message_id.sql` |
| 20 | `202610080002_sms_provider_config.sql` |
| 21 | `202610080003_tenant_sms_gateway.sql` |
| 22 | `202610080004_tenant_staff_management.sql` |
| 23 | `202610080005_data_migration.sql` |
| 24 | `202610080006_tenant_reports.sql` |
| 25 | `202610090001_tenant_expenses.sql` |
| 26 | `202610090002_tenant_finance.sql` |
| 27 | `202610090003_tenant_reports_overview.sql` |
| 28 | `202610140001_login_throttling.sql` |
| 29 | `202610160001_finance_precision_pagination.sql` |
| 30 | `202610160002_login_lock_duration.sql` |
| 31 | `202610160003_finance_request_integrity.sql` |
| 32 | `202610160004_login_first_failure.sql` |

Foundations include initial tables/auth references, tenant/membership/backfill, restrictive RLS, platform roles, entitlements, staff permission catalog, report/expense gates and finance security-definer functions. The new precision migration depends on original finance; request-key wrappers depend on precision; login-lock correction depends on login-throttling, and first-failure serialization follows it. Supabase auth schema/roles/functions and referenced storage/platform objects are external prerequisites. Embedded migration inserts are writes; there is no permission to run them now.

Recovery: stop on first error, retain sanitized file/version/SQLSTATE, re-read staging metadata, never auto-repair/drop/reset/disable RLS. Earlier migration files may already have committed. Before execution, establish a reviewed recoverable staging baseline; do not assume Free includes backup/PITR. Recreate/restore only under separate explicit recovery authorization. Production is never a recovery source.

| RPC and latest SQL signature (JSONB) | Local match | Hosted |
|---|---|---|
| `tenant_finance_accounts(p_include_archived boolean default false)` | PASS | BLOCKED |
| `tenant_finance_account_save(p_id uuid default null, p_name text default null, p_kind text default null, p_opening_cents bigint default null, p_overdraft_cents bigint default null, p_active boolean default true)` | PASS | BLOCKED |
| `tenant_finance_settings(p_approval_required boolean)` | PASS | BLOCKED |
| `tenant_income_categories(p_include_archived boolean default false)` | PASS | BLOCKED |
| `tenant_income_category_save(p_id uuid default null, p_name text default null, p_description text default null, p_active boolean default true)` | PASS | BLOCKED |
| `tenant_income_list(p_from timestamp with time zone default null, p_to timestamp with time zone default null, p_category_id uuid default null, p_method text default null, p_account_id uuid default null, p_status text default 'all', p_search text default null, p_limit integer default 20, p_offset integer default 0)` | PASS | BLOCKED |
| `tenant_income_save(p_id uuid default null, p_category_id uuid default null, p_amount_cents bigint default null, p_method text default null, p_account_id uuid default null, p_received_at timestamp with time zone default null, p_description text default null, p_reference text default null, p_note text default null , p_request_key uuid default null)` | FAIL_SIGNATURE_DRIFT | BLOCKED |
| `tenant_income_void(p_id uuid)` | PASS | BLOCKED |
| `tenant_expense_approve(p_id uuid, p_decision text default 'approve', p_note text default null)` | PASS | BLOCKED |
| `tenant_pnl_report(p_from timestamp with time zone, p_to timestamp with time zone, p_offset_minutes integer default 0)` | PASS | BLOCKED |
| `tenant_finance_context()` | PASS | BLOCKED |
| `tenant_reports_overview(p_from timestamp with time zone, p_to timestamp with time zone, p_as_of date, p_offset_minutes integer default 0)` | PASS | BLOCKED |
| `tenant_collection_report_page(p_from timestamp with time zone, p_to timestamp with time zone, p_offset_minutes integer default 0, p_limit integer default 50, p_offset integer default 0, p_search text default null, p_sort text default 'created_at', p_dir text default 'desc')` | PASS | BLOCKED |

All hosted rows remain BLOCKED. Current SQL grants authenticated execution with internal staff/authority/permission gates, empty search_path and explicit tenant predicates. Direct finance table access is revoked and restrictive RLS applies; SECURITY DEFINER still requires its own predicate/ownership review. The six mutations are not invoked, even for negative authorization. The seven reviewed read candidates remain unchanged in the latest snapshot. Exact deployed signatures, grants and read-only helper chains require authorized catalog evidence before execution.

`login_throttle` is excluded from read-only finance verification: its check path can delete/update rows. Auth login also changes session/security state; future invalid-login tests are scoped to approved QA accounts, never production identities.

## 6. Android/configuration status and actual launch

`flutter devices --machine` detected one supported physical Android ARM device (emulator=false), plus Windows and two web targets. Device identifiers were retained only in command memory and omitted from this report. `flutter doctor -v` completed exit 0 but reported **two issue categories**: Android SDK license status unknown and Visual Studio absent for Windows desktop builds. Android SDK 36 and JDK 17 are installed; debug APK build succeeds. No licenses were accepted or toolchains installed. Doctor's standard network-resource diagnostics are not Supabase requests.

Startup still uses compile-time String.fromEnvironment for the two required variables, checks them before Supabase.initialize and awaits initialization before normal AppState/session routing. Plain QA APK builds omit those variables and intentionally do not prove login readiness. There is no staging product flavor/application-ID suffix. The existing package/sandbox is shared, so a future staging run must address existing-session isolation without harvesting tokens or wiping app data without approval.

**Phone launch: NOT RUN. Splash/login, actual role routing, logout/resume and network-error handling: BLOCKED / UNVERIFIED.** No local staging file was created with placeholders or protected values. The prepared run command is in the approval packet; only after prerequisites pass will it use the freshly detected actual ID. No uninstall, data clearing or phone installation occurred.

## 7. Five-role real login and tenant evidence

| Role | Local expectation | Real login / RLS / tenant evidence |
|---|---|---|
| Super Admin | Platform-only authority does not grant tenant finance; separately held tenant membership must be assessed independently | BLOCKED / UNVERIFIED |
| Super Admin Employee | Same platform/tenant boundary | BLOCKED / UNVERIFIED |
| ISP Owner/Admin | Active membership and authority; own tenant only; feature/subscription gates separate | BLOCKED / UNVERIFIED |
| ISP Staff | Exact grants; P&L requires reports.view + expenses.view + income.view; account/settings administration remains owner/admin-only | BLOCKED / UNVERIFIED |
| ISP Customer/User | Membership does not grant finance staff authority | BLOCKED / UNVERIFIED |

Existing local tests cover missing grants, disabled features, wrong-tenant confirmation, delayed response after logout, posted-state locking and unauthorized roles. No elevated identity was used to substitute for end-user RLS. Tenant A/B own-row positive reads and foreign-ID negative reads, real balances/reports, session resume and current hosted monetary rules remain unexecuted. Mock empty results do not establish tenant isolation, and anonymous 404 is not a missing-migration diagnosis.

## 8. Fresh QA and evidence

| Command/check | Exit | Result |
|---|---:|---|
| `flutter analyze --no-pub` | 0 | No issues; 22.8 seconds |
| `flutter test --no-pub -j 3 --reporter expanded` | 0 | **506 passed, 2 skipped, 0 failed**; 2:09 |
| `flutter test --no-pub test/phase21c_money_test.dart test/phase21c_income_pagination_test.dart test/phase17_finance_test.dart test/phase18_finance_contract_test.dart test/phase19_finance_test.dart test/record_payment_test.dart --reporter expanded` | 0 | **140 passed**, no skips/failures; 24 seconds; subset of full suite |
| `node --test tools/phase20_preflight.test.mjs tools/phase21b_finance_runner.test.mjs tools/phase22a_local_readiness.test.mjs` | 0 | **55 passed**, no skips/failures: 46 prior + 9 new offline tests |
| `flutter build apk --debug --no-pub` | 0 | Debug APK built; assembleDebug 27.2 seconds; no staging defines |
| Dart format check on modified/new Dart files | 0 | 21 files; zero changes |
| `git diff --check` | 0 | No whitespace errors |
| `flutter devices --machine` | 0 | One supported physical Android device; IDs omitted |
| `flutter doctor -v` | 0 | Two issue categories noted above; exit 0 is not a clean doctor result |
| `node tools/phase22a_local_readiness.mjs` | **1** | **FAIL** latest income signature drift, 12/13 match; staging config **BLOCKED**, 0 hosted requests |

The two Flutter skips are the existing opt-in hosted suites containing writes. They were not enabled. Initial local audit stopped on the newly discovered signature mismatch; the tool now records the failed matrix and still exits nonzero instead of suppressing it. All automated Flutter/mock tests pass, but the independent latest-contract check **fails**. This distinction is intentional and prevents an incorrect staging readiness claim.

Logs: ignored `phase22a-analyze.log`, `phase22a-tests.log`, `phase22a-focused.log`, `phase22a-build.log`, `phase22a-runner-tests.log`, `phase22a-doctor-sanitized.log`. Sanitized local receipt: [phase22a_local_readiness.json](phase22a_local_readiness.json). No real tokens, passwords, financial rows or device identifiers are written into the new reports/receipts.

## 9. Edited files, blockers and next action

New files only: `tools/phase22a_local_readiness.mjs`, its `.test.mjs`, `docs/phase22a_migration_inventory.json`, `docs/phase22a_local_readiness.json`, `docs/PHASE_22A_APPROVAL_AND_SETUP.md`, and this report. No existing Flutter source, Web file, migration or protected configuration was modified by this task.

Blockers: project approval/organization and confirmed zero-charge availability; staging identity/public config; frozen migration review and new request-key client integration; separate migration/account/tenant/finance approvals; existing QA sessions and fixture/cross-tenant expectations; deployed catalog/read-only review; physical app session isolation; Android license-status warning. Windows Visual Studio absence does not block this successful Android debug build.

**Next requested decision is Gate 1 only:** approve or decline the empty `my-isp-staging-qa` project proposal (Singapore, available Free option only, no paid resources), and name the approved organization. If an existing separate staging project already exists, supply only its approved metadata location instead. No secret is requested. Gates 2–5 will require separate target-specific approval after prerequisites are concrete.

## 10. Gate summary

| Gate | Status |
|---|---|
| Preserved local work, Phase 21C Flutter regression, debug build | PASS |
| Offline protection/config tests | PASS |
| Full latest 13-RPC Flutter compatibility | **FAIL: 1 signature drift; expense save also affected outside list** |
| Migration inventory/declared dependency ordering | Local static PASS; replay UNVERIFIED |
| Approved staging/provisioning and all hosted write gates | BLOCKED / NOT APPROVED |
| Device detection | PASS; actual staging app launch BLOCKED |
| Five-role real login, deployed RLS and A/B finance verification | BLOCKED / UNVERIFIED |
| Production access/changes | None |

Phase 22A is not complete and does not establish release readiness.
