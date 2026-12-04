# Phase 18 — hosted finance verification and Flutter readiness

Date: 2026-10-16 (Asia/Dhaka). **BLOCKED — Phase 18 is not complete.**

## Baseline and scope

- Flutter HEAD: `0b56a1943823af0ad5a8d7ff9d3d116f68baa90d` — Add Phase 17 finance integration: models, service, workspace UI and tests.
- Flutter working tree was clean before this task. No existing edits were overwritten; no commit or push was made.
- Backend reference HEAD: `0d0337c2c4bf8e8baaf97aacc8791f310b6375f5`, clean before and after inspection. `../web` was read only.
- Flutter 3.47.1, framework `6655482ec0`; Dart 3.13.1. Dependencies include supabase_flutter 2.18.0, shared_preferences 2.5.5 and url_launcher 6.3.2. No dependency upgrades or lockfile changes.
- Baseline reproduced: analyze clean; 452 tests passed, 2 skipped; debug APK built.
- Inspected Phase 17 documentation, finance models/service/screens, expense integration, route guards, tests, finance/report migrations and their membership/security helpers. There are no SQL migrations in the Flutter repository; the backend reference contains them.

## Evidence and hosted limitations

The reproducible `tools/phase18_readonly_probe.ps1` uses only the configured public key, GET requests, seven SQL-STABLE read RPCs and four table requests with `limit=0`. It does not authenticate, call write RPCs, retain row data or print credentials. Its receipt is `docs/phase18_hosted_probe.json`, checked at 2026-10-16T07:31:56Z (13:31:56 Bangladesh time).

- Auth health: HTTP 200. The hosted project is reachable.
- REST OpenAPI root: HTTP 401, with "Secret API key required". No secret was obtained or used to bypass that restriction.
- All seven read RPCs: HTTP 404 / `PGRST202` (not found in the caller-visible schema cache).
- `finance_accounts`, `account_entries`, `income_categories`, `incomes`: HTTP 404 / `PGRST205` for the anonymous caller.
- These responses do **not** distinguish absent migrations from privilege-based invisibility/cache state. They do not prove correct authenticated grants or RLS. No missing migration is conclusively established.
- No authenticated role session or database connection was supplied to this run; no MYISP/SUPABASE/DATABASE/PG credential environment variables were present. No account-password files, browser tokens or privileged credentials were harvested. No JWT was forged and no role was impersonated.
- The existing backend `finance-test-result.json` says `project_ref: local-dryrun`. Its pass is historical local evidence only. Its verification script creates fixtures and performs writes, including a committed concurrency fixture; it was not run.
- Existing Phase 6/10 opt-in Flutter hosted tests include writes. They remained skipped.

`tools/phase18_catalog_audit.sql` is prepared, **not executed**: it uses a read-only transaction to inspect signatures/defaults, execution privileges and RLS policies through an already-authorized database connection. Catalog results alone still would not prove live five-role/two-tenant behavior.

## RPC verification matrix

All 13 definitions were found in the actual current migrations. Full argument names, types, defaults and migration SHA-256 hashes are in `test/fixtures/phase18_finance_contract.json`. All return JSONB, use SECURITY DEFINER with an empty search path, revoke execution from PUBLIC/anon and grant execution to authenticated in local SQL. The internal gates below remain mandatory despite that execution grant.

`002` = `202610090002_tenant_finance.sql`; `003` = `202610090003_tenant_reports_overview.sql`. **Every hosted signature, authenticated permission and tenant behavior is UNVERIFIED.** "404" below records only the anonymous probe; "not invoked" preserves the no-write gate.

| RPC | Migration | Local authorization gate | Flutter | Hosted observation |
|---|---|---|---|---|
| tenant_finance_context | 002 | Owner/admin or expenses.view or income.view | Parameter contract tested | 404/PGRST202 |
| tenant_finance_accounts | 002 | Same finance view gate | Parameter contract tested | 404/PGRST202 |
| tenant_finance_account_save | 002 | Owner/admin only | Parameter contract tested | Write RPC not invoked |
| tenant_finance_settings | 002 | Owner/admin only | Parameter contract tested | Write RPC not invoked |
| tenant_income_categories | 002 | income.view | Parameter contract tested | 404/PGRST202 |
| tenant_income_category_save | 002 | income.create for create; income.edit for edit | Parameter contract tested | Write RPC not invoked |
| tenant_income_list | 002 | income.view | Parameter contract tested | 404/PGRST202 |
| tenant_income_save | 002 | income.create for create; income.edit for edit | Parameters, cents and UTC tested | Write RPC not invoked |
| tenant_income_void | 002 | income.edit | Parameter contract tested | Write RPC not invoked |
| tenant_expense_approve | 002 | expenses.approve | Parameter contract tested | Write RPC not invoked |
| tenant_pnl_report | 002 | reports.view AND expenses.view AND income.view | Parameter contract and missing-grant tests | 404/PGRST202 |
| tenant_reports_overview | 003 | reports.view | No caller; integration gap | 404/PGRST202 |
| tenant_collection_report_page | 003 | reports.view | No caller; integration gap | 404/PGRST202 |

Owner/admin authority satisfies the permission gates; grants cannot confer finance administration on staff. The P&L SQL excludes void rows, separates pending/rejected expenses, and includes only approved/not_required active expenses in expense totals. Live aggregates were not verified.

The readiness document's income-save signature omitted `p_description`; current Flutter correctly sends it. Related expense RPC changes also matter: `tenant_expense_list` accepts `p_approval` (already forwarded), and `tenant_expense_save` accepts trailing optional `p_account_id` (forwarding added in this task).

## Role and tenant security

| Role | Local source/test result | Hosted result |
|---|---|---|
| Super Admin | Tenant finance denied by Flutter; zero finance requests in new negative test. Platform authority alone does not satisfy SQL tenant membership. | UNVERIFIED |
| Super Admin Employee | Same denial; no platform-to-tenant privilege escalation in tested client path. | UNVERIFIED |
| ISP Owner/Admin | Current-tenant authority allows finance; all 11 implemented RPC parameter sets exercised through mocked HTTP. | UNVERIFIED |
| ISP Employee/Staff | No grants: zero finance requests. Account/settings administration denied even with all tested finance grants. P&L denied when any one of its three grants is absent. | UNVERIFIED |
| ISP Customer/User | Finance reads and tested writes denied locally with zero finance calls. | UNVERIFIED |

SQL derives the tenant from `auth.uid()` and active membership through `current_tenant_id()` / `staff_actor()`. It rejects missing authentication, missing membership and customer actors. The RPCs do not accept a caller-selected tenant ID; account/category/expense/income references are checked against the derived tenant. Platform users with an independent tenant membership must be assessed by that membership, not assumed globally forbidden merely because they also hold a platform role.

The four new finance tables enable RLS, have restrictive tenant-isolation USING/WITH CHECK policies and revoke direct table access from PUBLIC, anon and authenticated. SECURITY DEFINER RPCs require explicit tenant predicates and gates; table RLS alone is not the proof of RPC isolation. These are source findings, not hosted policy verification. Cross-tenant IDs, revoked memberships, forged tenant context, suspended tenants, real role permission payloads and authenticated direct-table denial remain UNVERIFIED on hosted Supabase.

**Self-approval discrepancy:** the older readiness checklist says an approver cannot approve their own expense. The current SQL explicitly treats `expenses.approve` as authorization for self-approval; owner/admin authority also permits it. There is no creator-versus-approver denial. No backend policy was changed. The required business policy must be reconciled before security acceptance; Flutter must not claim maker/checker separation that the backend does not enforce.

The approved Finance route remains stricter than the account/context RPC: it requires income.view for staff plus billing entitlement; expense-only staff can pass the read RPC gate but cannot enter that route. This existing documented navigation choice was preserved.

## Changes and integration readiness

1. Added optional `ExpenseDraft.accountId`, preserved by normalization and forwarded as `p_account_id` when explicitly supplied. Empty/unspecified accounts retain the previous request shape; no account is guessed from payment method. This fixes service support for the finance migration without changing screens.
2. Corrected the service comment that could imply a backend self-approval prohibition.
3. Added 11 targeted tests covering all 11 implemented RPC parameter sets, expense account forwarding, integer cents, UTC timestamps, five-role client access, staff administration denial, P&L grants, and a server authorization rejection after client admission. These use mocked HTTP and do not prove hosted compatibility.
4. Added the 13-RPC migration contract snapshot, read-only probe/receipt, catalog audit query and this report.

Unresolved Flutter gaps:

- Reports overview and paginated collection RPCs are not consumed. Existing report screens still use earlier report RPCs; no new report UX was invented.
- The expense form has no finance-account selector. Although the service can now forward an explicitly supplied account, approval-enabled expense creation from the existing form remains blocked by the backend's `account_required` response. No real transaction was attempted.
- The expense model/form predates posted/approval metadata: posted expense edits can still be offered and then refused by SQL (`already_posted`). The existing form supports voided-row read-only behavior, but complete posted-row UI readiness remains outstanding.
- Hosted response envelopes, permission catalogue, error behavior, totals and timezone boundaries have not been validated with authenticated data.

## QA

| Final command | Result |
|---|---|
| `flutter analyze` | Exit 0; no issues found (11.8 seconds) |
| `flutter test test/phase18_finance_contract_test.dart --reporter expanded` | 11 passed; no skips |
| `flutter test -j 3 --reporter expanded` | Exit 0; **463 passed, 2 skipped** (1 minute 16 seconds) |
| `flutter build apk --debug` | Exit 0; APK built; Gradle task 38.4 seconds |
| `git diff --check` | Exit 0; no whitespace errors |

The two skipped tests are opt-in hosted suites that perform writes. Baseline was 452 passed / 2 skipped; the 11 added tests account for the final 463. Early new test-harness compilation/setup errors were corrected before the final passing runs. Relevant Dart files were formatted.

APK: `build/app/outputs/flutter-apk/app-debug.apk`.
SHA-256: `fe9782f80b4ad89e8325a9b83ed835756ae628fdcb3962cb7525fdfe5f0891d1`.
Local command logs (ignored by Git): `phase18-analyze.log`, `phase18-targeted.log`, `phase18-test-final.log`, `phase18-build-final.log`.

## Blockers, remaining work and Phase 19 proposal

1. Supply an already-authorized read-only catalog connection/result and dedicated authenticated QA sessions spanning all five roles and two tenants. No service-role credential should be embedded in Flutter or reports.
2. Confirm deployment/signatures/grants of 002 and 003, dependent membership/report/expense migrations, and the p_approval/p_account_id extensions. The anonymous 404 results are insufficient to select a migration to apply.
3. Run authenticated read-only RPC checks, role negatives, own-versus-other-tenant filtering and direct-table denial with pre-existing non-sensitive fixtures. Verify returned tenant context and permission keys. A read-only test cannot prove mutation side effects, concurrency, balance posting or idempotency.
4. Reconcile the intended self-approval policy with the explicit authorization model in SQL.
5. Complete account selection/posted-state expense integration and the two report RPC integrations within an approved UX scope. Do not fabricate success or enable release based on mocks.
6. Proposed Phase 19: finish those integration gaps, then perform dedicated staging financial acceptance for posting, void/reversal, approval, overdraft, idempotency and concurrency only under separate authorization for test transactions. Re-run Flutter QA and capture signed-off release evidence.

No deployment, publishing, push, hosted schema change, financial transaction, credential generation, security bypass or backend repository modification occurred. **Release remains NO-GO; Phase 18 remains BLOCKED.**
