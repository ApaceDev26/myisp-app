# Phase 19 — Finance Integration Completion and Authenticated Staging Verification

Date: 2026-10-16 (Asia/Dhaka).

**Local integration completed. Authenticated staging acceptance: BLOCKED / UNVERIFIED. Phase 19 is not fully complete and is not a release approval.**

The user confirmed that no approved staging Supabase project or existing read-only QA session has been identified. Production was not used as staging. No hosted requests were made in this phase, and no hosted database changes or financial transactions were performed.

## 1. Baseline and working-tree audit

- Read the complete `docs/PHASE_18_FINANCE_VERIFICATION.md` before implementation.
- Flutter Git HEAD remains `0b56a1943823af0ad5a8d7ff9d3d116f68baa90d` (Phase 17 finance integration).
- The starting working tree was **not clean**: Phase 18's edits to the readiness document, expense draft and Supabase service, plus its untracked report, probe receipt, test/contract fixture and tools were present. They were preserved and extended; nothing was reset, committed or pushed.
- Backend reference: `D:/My Isp Project/web`, HEAD `0d0337c2c4bf8e8baaf97aacc8791f310b6375f5`. It remained clean and read-only.
- Both current finance migration SHA-256 hashes match the Phase 18 contract fixture: 11 RPCs in `202610090002_tenant_finance.sql`, two in `202610090003_tenant_reports_overview.sql`. No local migration is missing for the 13 expected RPC definitions.
- Flutter 3.47.1 / Dart 3.13.1; dependency files and lockfile unchanged. Phase 18 QA baseline was 463 passed / 2 skipped.

## 2. Completed local integration

### Report overview

Implemented `PortalService.loadIspReportsOverview`, its unavailable-service fallback, Supabase RPC call, typed envelope parser and AppState cache. Reports home now displays server-derived lifetime/today/month collections, due/overdue balances, customer status/payment counts, and range collection success rate. A null success rate remains distinct from zero. Missing numeric envelope fields fail rather than creating zero-valued financial results.

The call sends range UTC instants, the client's local current date and current UTC offset. The overview requires tenant reports access and the billing, payments and customers entitlements because it exposes all three data sources. Existing report cards and detail screens remain available under their existing individual gates.

### Paginated collection report

Implemented `PortalService.loadIspCollectionPage`, typed query/result models, an unavailable fallback, the RPC caller and query-aware cache. The existing collection screen retains charts, totals and its preview; **View all payments** opens the new drill-down.

The drill-down uses server paging, search, date/amount/customer sorting and ascending/descending direction. Page size is 50; the service clamps requested limits to 1–200 and offsets to nonnegative values. Search and sort changes reset the page; changing the shared report range also resets it. It renders the server's filtered `rows_total` separately from range-wide collection totals, matching the actual SQL. Empty and failed loads are distinct, with refresh/retry.

No tenant ID can be supplied through either new query API. The service uses reports permission checks, membership confirmation and generation checks. Caches clear on range changes, relevant refreshes, financial invalidation, session changes and logout. A delayed response after logout is rejected by regression test.

### Expense accounts

Expense forms load finance context and active account options. The selected account is passed through the existing Phase 18 draft/service support to `p_account_id`.

- Account selection is required when the server says expense approval is required.
- Direct-mode expenses retain the SQL's optional-account behavior; no account is guessed from payment method.
- Editing retains the existing account. Missing/archived current accounts remain identifiable, but a save requires an active selection; clearing an existing link is not offered as a successful removal because SQL retains the old account on null.
- Failed account/policy loads disable saves and offer retry. A restricted subscription and insufficient permissions also disable writes.
- Existing categories, dates, description, notes and mutation result flows are preserved.

### Posted-state handling

`IspExpense` now parses account ID/name, approval status and posted timestamp. Posted entries open as read-only details with no save path. A user with expenses.edit can still use the existing confirmation-based void action when the subscription permits writes. Voided entries remain frozen without a void or save action.

Added typed handling for `already_posted`, `account_required` and `account_not_found`. If a concurrent posting is first discovered through an `already_posted` response, retry returns to a locked form and cannot issue another edit. These behaviors were exercised with mocks only; no real expense was saved or voided.

## 3. Thirteen-RPC contract matrix

The current local signatures, types, defaults and source hashes are in `test/fixtures/phase18_finance_contract.json`. The expanded HTTP contract test exercises the exact parameter set of **all 13** callers. This proves client request shape against the local source snapshot, **not** deployment or hosted behavior.

| RPC | Local SQL gate | Local Flutter status | Authenticated staging |
|---|---|---|---|
| tenant_finance_context | Owner/admin or expenses.view or income.view | Existing caller tested | BLOCKED |
| tenant_finance_accounts | Same finance-view gate | Caller and expense picker integrated | BLOCKED |
| tenant_finance_account_save | Owner/admin only | Existing caller and role denial tested | BLOCKED; not invoked |
| tenant_finance_settings | Owner/admin only | Existing caller and role denial tested | BLOCKED; not invoked |
| tenant_income_categories | income.view | Existing caller and role denial tested | BLOCKED |
| tenant_income_category_save | income.create / income.edit | Existing caller and role denial tested | BLOCKED; not invoked |
| tenant_income_list | income.view | Existing caller tested | BLOCKED |
| tenant_income_save | income.create / income.edit | Existing caller, cents/UTC contract tested | BLOCKED; not invoked |
| tenant_income_void | income.edit | Existing caller and role denial tested | BLOCKED; not invoked |
| tenant_expense_approve | expenses.approve | Existing caller and role denial tested | BLOCKED; not invoked |
| tenant_pnl_report | reports.view AND expenses.view AND income.view | Existing caller; missing-grant negatives tested | BLOCKED |
| tenant_reports_overview | reports.view | New service, model, cache and home KPIs | BLOCKED |
| tenant_collection_report_page | reports.view | New service, model, cache and drill-down | BLOCKED |

Owner/admin authority satisfies the permission gates; grants cannot turn staff into finance administrators. The two report functions return JSONB without an `ok` flag; their parsers match that contract. Additional expense contract fields (`p_account_id`, `p_approval`, `posted_at`, `approval_status`) were inspected and integrated where relevant.

## 4. Five-role security, tenant isolation and RLS

| Role | Local result | Hosted result |
|---|---|---|
| Super Admin | Tenant-finance service calls denied; zero finance RPC requests in negative tests | UNVERIFIED / BLOCKED |
| Super Admin Employee | Same tenant-finance denial; platform role does not confer ISP authority | UNVERIFIED / BLOCKED |
| ISP Owner/Admin | All 13 request contracts exercised under authorized tenant context | UNVERIFIED / BLOCKED |
| ISP Employee/Staff | Exact grants required; report-only staff can read the two reports; account/settings administration still denied; missing P&L grants denied | UNVERIFIED / BLOCKED |
| ISP Customer/User | Tenant-finance service calls and direct expense-form writes denied | UNVERIFIED / BLOCKED |

New tests cover disabled report entitlements, wrong tenant confirmation, a response arriving after logout, query cache separation and financial refresh. Direct expense form tests exercise view-only staff/customer denial and subscription restriction. None of these mocks establishes hosted RLS correctness.

Current SQL source continues to:

- Derive tenant scope from `auth.uid()` and active membership via `current_tenant_id()` / `staff_actor()`, rather than accepting a tenant parameter.
- Reject absent authentication/membership and customer actors at internal finance/report gates.
- Scope account/category/expense/income identifiers and report joins to the derived tenant.
- Enable RLS on the four new finance tables, apply restrictive tenant-isolation USING/WITH CHECK policies and revoke direct table access from PUBLIC, anon and authenticated.
- Grant RPC execution to authenticated while enforcing the internal authorization gates. SECURITY DEFINER functions use an empty search path and explicit tenant predicates; RLS alone is not sufficient evidence of RPC isolation.

These findings were checked against the unchanged local backend source. Deployed catalog grants, deployed function definitions, direct-table denial, real five-role sessions, cross-tenant identifiers and two-tenant data separation remain BLOCKED. The Phase 18 anonymous 404 observations were not repeated or relabeled as staging evidence.

## 5. Actual self-approval policy

`202610090002_tenant_finance.sql`, section 5i (`tenant_expense_approve`), explicitly says the expenses.approve grant authorizes self-approval. Its function calls `require_expenses('expenses.approve')`; it does not compare the creator/submitter with the approver to forbid self-approval. Owner/admin authority also passes this gate.

Flutter preserves this actual rule. It does not add an invented creator restriction or claim maker/checker separation. A future separation-of-duties requirement would need an explicitly authorized backend policy change, which is outside this task. Hosted deployment of the same rule is UNVERIFIED.

## 6. Regression tests and QA

Expanded the Phase 18 contract/security suite from 11 to all 13 RPC callers and retained its role negatives. Added `test/phase19_finance_test.dart` covering envelope parsing, pagination parameters and UI, permission/feature gates, tenant confirmation, logout races, caches, account selection and load recovery, account retention, posted locking/void, concurrent posted refusal, restricted subscriptions and a narrow-screen overview.

The existing Phase 17 expense test double now explicitly supplies the SQL-default direct-expense finance context. Two tests now scroll to submit after the added account field. No previous assertions were removed to hide failures.

| Final check | Exact result |
|---|---|
| `flutter analyze` | Exit 0; no issues found; 14.2 seconds |
| `flutter test -j 3 --reporter expanded` | Exit 0; **484 passed, 2 skipped**; 1 minute 32 seconds |
| `flutter build apk --debug` | Exit 0; APK built; Gradle assembleDebug 34.3 seconds |
| Dart formatting check on all changed/new Dart files | Exit 0; no formatting changes |
| `git diff --check` | Exit 0; no whitespace errors |
| Backend reference working tree | Clean; HEAD unchanged |

The 21 new Phase 19 tests bring the Phase 18 total from 463 to 484. The two skipped tests are existing opt-in Phase 6/10 hosted tests containing writes; they were deliberately not enabled. The expanded all-13 contract test is counted within the existing Phase 18 test suite. Initial intermediate analyzer style findings and test fixture/viewport failures were resolved before the final passing run.

APK: `build/app/outputs/flutter-apk/app-debug.apk`.
SHA-256: `d900b816a964ce21896f35f7bb7388c071c4e67a5e0c03301dcd69c4387a76b3`.
Local ignored QA logs: `phase19-analyze.log`, `phase19-test-final.log`, `phase19-build.log`. These results verify a debug build and local tests, not staging connectivity, production compatibility or release signing.

## 7. Exact staging configuration and access requirements

**Status: BLOCKED, confirmed by the user.** `docs/phase19_staging_verification.json` records missing configuration and zero hosted observations. The prepared `tools/phase19_staging_readonly.ps1` exited BLOCKED before any network request.

To perform future authenticated read-only verification, provide through an approved local secret mechanism:

| Environment variable | Required value/purpose |
|---|---|
| MYISP_STAGING_URL | Explicitly approved non-production HTTPS Supabase project URL |
| MYISP_STAGING_PUBLISHABLE_KEY | That staging project's `sb_publishable_` API key |
| MYISP_STAGING_ACCESS_TOKEN | Existing, unexpired QA access token for that staging project; no privileged service-role token |
| MYISP_STAGING_EXPECTED_TENANT_ID | Known tenant of that QA membership, used to stop on a mismatch |

The helper allows only GET calls to a fixed list of stable read RPCs and zero-row table probes. It disables redirects, does not log bodies/tokens/IDs, does not sign in or refresh tokens, and never calls the six mutation RPCs. It verifies tenant context before finance reads. It supports a tenant-session observation pass, **not** complete five-role acceptance: platform-only or mismatched sessions stop at the context check. Even recorded observations are labeled as observations, not a blanket pass.

Further required access and fixtures:

1. Owner-confirmed staging identity and assurance that it is separate from production. Do not point the helper at `config/supabase.public.json` or assume that project's environment.
2. Existing sessions for all five roles, including owner/admin and staff memberships in two separate QA tenants; staff variants with no grants, view-only grants, reports.view, the three P&L grants, and expenses.approve. Platform sessions must be tested separately from tenant membership authority.
3. Existing non-sensitive fixtures in both tenants: active/archived accounts, income/category IDs, active/void income, pending/rejected/approved/posted/void expense rows, and known report totals/date ranges. Supply expected IDs/totals securely so read filtering and tenant leakage can be asserted without creating fixtures.
4. An approved read-only catalog connection or independently supplied catalog output for all 13 signatures/defaults, execute grants, RLS policies, membership helpers and deployed function definitions. `tools/phase18_catalog_audit.sql` is prepared for catalog reads; it has not been executed. Compare deployed definitions as well as signatures to the reviewed local SQL.
5. For a future staging Flutter run, a separate local config containing only the staging `SUPABASE_URL` and `SUPABASE_PUBLISHABLE_KEY` can be passed with `--dart-define-from-file`. Never put an access token, password or service-role key in Flutter assets/defines. The APK built here is the requested plain debug build, not a staging-authenticated acceptance build.

Do not enable the older Phase 6/10 hosted test suites: they contain writes. No migration, fixture creation, financial write, approval, void, account-setting update or credential creation is authorized by this phase. Catalog inspection can establish write-RPC signatures and privileges; it cannot prove posting, reversal, idempotency or concurrency behavior. Those functional financial acceptance checks require a separately authorized future task.

## 8. Remaining blockers and release decision

The two missing report integrations, expense account selection and posted-state handling are locally implemented. Remaining acceptance gates are the unavailable staging project/sessions, hosted contract and RLS evidence, real tenant/role response verification and deployed self-approval-policy confirmation. Do not mark them PASSED based on mocks, local migration files or the historical local-dryrun backend receipt.

No Git push, deployment, hosted change, migration, credential generation/exposure or real financial transaction occurred. **Local work is ready for review; authenticated staging and release readiness remain BLOCKED.**
