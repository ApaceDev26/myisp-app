# Phase 21B: Dedicated staging and authenticated finance verification

Date: 2026-10-16. **Phase 21B remains BLOCKED / incomplete: no approved staging project or authenticated QA sessions are available. Safely executable local preparation and QA are complete. No hosted request was made.**

## 1. Git baseline and preservation

Flutter branch `main`, HEAD `0b56a1943823af0ad5a8d7ff9d3d116f68baa90d`. Web HEAD `0d0337c2c4bf8e8baaf97aacc8791f310b6375f5`, clean and unchanged. Authoritative SQL lives in `../web/supabase/migrations`; no Web file was modified. Recent Flutter commits remain 0b56a19, c2576e1, aff68aa, 07776a6 and d16de31.

Read Phase 18/19/20 reports, staging examples/preflight, authoritative finance/report/membership/RLS definitions, finance models and existing regression tests. Existing dirty tree was preserved: Phase 17 readiness documentation, expense/report models, AppState/PortalService/Supabase service, expense form/report screens, Phase 17 test modifications, plus untracked Phase 18–20 reports, receipts, fixtures, tools, collection screen and tests. No reset, clean, revert, stash, commit or push. No Flutter product source or UX was changed in this phase.

## 2. Staging discovery and missing inputs

`config/phase20.staging.local.json` is absent; no relevant MYISP/SUPABASE environment-variable names were present. No approved local staging project or session was discovered. No cloud organization listing or administrator API was attempted, so this is a local discovery result, not proof no project exists anywhere.

Missing: owner-approved project ref/URL and allowlist, public staging key, existing user tokens and expected user IDs, approved two-tenant fixture manifest, migration/catalog access/results, reviewed deployed function/helper definitions, and per-role execution plans. An environment name alone does not establish isolation. Existing app configuration was not reused as staging.

## 3. Production isolation safeguards

Protected configured project ref: `fcwiqwrwftgssifrkibk` (identifier only, not a credential). Phase 20's built-in denylist overrides an allowlist; Phase 21B imports that guard. Exact canonical HTTPS Supabase project identity and supplied URL must match before any request. No production SQL, migration, REST, RPC, Auth request, financial read/write, data copy, privileged key or fallback was used.

New runner is offline by default. Live mode requires explicit `--execute`, approved environment, approved fixture plan, deployed-body/dependency review attestation, and an existing session verified via Auth. It rejects mutation RPCs and unknown parameters before authentication, disables redirects and checks expected tenant before finance reads. Tokens remain in process memory only and are never serialized. Unit tests use invalid unsigned synthetic strings, not real credentials or generated sessions.

## 4. Provisioning requirements and approvals

See [the human-executable setup runbook](PHASE_21B_STAGING_SETUP_RUNBOOK.md) for ordered provisioning, migration, identity, fixture and verification steps. No hosted project was provisioned. Separate explicit approval is required for provisioning (organization/region/billing scope), migration execution, account creation, synthetic financial fixture creation, and any administrator API use. The current task authorizes preparation and approved existing-session reads, not those writes.

Examples remain nonfunctional. Local Phase 21B plans are now git-ignored. Use a staging publishable key; the tooling intentionally rejects legacy JWT anon keys and secret/service-role keys. No secret value was copied, printed, embedded or generated.

## 5. Migration inventory, dependencies and conflicts

Generated [phase21b_migration_inventory.json](phase21b_migration_inventory.json): 28 unique chronological migration versions, SHA-256 per file, predecessor execution chain, eight explicit finance dependency edges and all 13 exact RPC signatures. No duplicate version, missing declared dependency file, backward edge or source hash/signature drift was found.

| Order | Migration |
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

The graph is deliberately conservative: execute the full ordered history, not an inferred finance-only subset. Important edges are initial→tenant foundation→tenant isolation; tenant isolation→staff management; staff→reports/expenses; reports+expenses→finance; reports→report overview. Supabase auth schema/functions/roles and referenced platform objects are external prerequisites. The tenant foundation migration inserts a Legacy plan/tenant and backfills memberships; these are writes requiring migration approval and are not the proposed synthetic A/B fixtures.

Finance intentionally drops/recreates older expense save/list signatures with trailing defaulted parameters and extends both the permission CHECK and helper catalog. Reapplication to an already migrated database can conflict; do not blindly replay. Actual hosted version order, missing deployed migrations, extension prerequisites and fresh replay compatibility remain BLOCKED. The static graph is not exhaustive SQL dependency resolution or successful migration execution. Prepared Phase 20 read-only catalog queries remain unexecuted.

## 6. Thirteen-RPC verification matrix

Every local exact signature/hash matched authoritative SQL. Existing mocked Flutter HTTP tests cover all 13 request contracts. All return JSONB and use SECURITY DEFINER/empty search_path with authenticated execute grants and internal authorization. This says nothing about deployment state.

| Exact signature (JSONB) | Local contract | Hosted |
|---|---|---|
| `tenant_finance_accounts(p_include_archived boolean default false)` | PASS | BLOCKED |
| `tenant_finance_account_save(p_id uuid default null, p_name text default null, p_kind text default null, p_opening_cents bigint default null, p_overdraft_cents bigint default null, p_active boolean default true)` | PASS | BLOCKED |
| `tenant_finance_settings(p_approval_required boolean)` | PASS | BLOCKED |
| `tenant_income_categories(p_include_archived boolean default false)` | PASS | BLOCKED |
| `tenant_income_category_save(p_id uuid default null, p_name text default null, p_description text default null, p_active boolean default true)` | PASS | BLOCKED |
| `tenant_income_list(p_from timestamp with time zone default null, p_to timestamp with time zone default null, p_category_id uuid default null, p_method text default null, p_account_id uuid default null, p_status text default 'all', p_search text default null, p_limit integer default 20, p_offset integer default 0)` | PASS | BLOCKED |
| `tenant_income_save(p_id uuid default null, p_category_id uuid default null, p_amount_cents bigint default null, p_method text default null, p_account_id uuid default null, p_received_at timestamp with time zone default null, p_description text default null, p_reference text default null, p_note text default null)` | PASS | BLOCKED |
| `tenant_income_void(p_id uuid)` | PASS | BLOCKED |
| `tenant_expense_approve(p_id uuid, p_decision text default 'approve', p_note text default null)` | PASS | BLOCKED |
| `tenant_pnl_report(p_from timestamp with time zone, p_to timestamp with time zone, p_offset_minutes integer default 0)` | PASS | BLOCKED |
| `tenant_finance_context()` | PASS | BLOCKED |
| `tenant_reports_overview(p_from timestamp with time zone, p_to timestamp with time zone, p_as_of date, p_offset_minutes integer default 0)` | PASS | BLOCKED |
| `tenant_collection_report_page(p_from timestamp with time zone, p_to timestamp with time zone, p_offset_minutes integer default 0, p_limit integer default 50, p_offset integer default 0, p_search text default null, p_sort text default 'created_at', p_dir text default 'desc')` | PASS | BLOCKED |

The seven read candidates are hard-coded in the runner; current_tenant_id is the additional reviewed tenant-context read. All deployed bodies and dependencies must be reviewed before live use. STABLE or GET alone is not accepted as safety evidence. Six mutation functions are never invoked, including to test denials. No anonymous or authenticated 404 was observed in Phase 21B; Phase 18 historical anonymous 404s do not prove a missing migration. A future authenticated 404 is separately recorded and BLOCKED.

## 7. Five-role permission matrix

| Role | Actual local SQL/client rule | Hosted |
|---|---|---|
| Super Admin | Platform role alone supplies no active tenant authority. Flutter denies tenant finance. A separate tenant membership must be assessed independently. | UNVERIFIED |
| Super Admin Employee | Same platform/tenant separation; no implicit global finance admission. | UNVERIFIED |
| ISP Owner/Admin | Active tenant, owner/admin authority passes permission gates. Plan/subscription restrictions remain separate. | UNVERIFIED |
| ISP Employee/Staff | Exact permission keys: context/accounts expenses.view OR income.view; categories/list income.view; two reports reports.view; P&L reports.view AND expenses.view AND income.view. Account/settings admin cannot be granted to ordinary staff. | UNVERIFIED |
| ISP Customer/User | Customer actor explicitly denied by staff finance gates despite membership. | UNVERIFIED |

Mutation source gates: category/income create uses income.create; edits/void income.edit; approval expenses.approve; account save/settings owner/admin only. The 22-key permission catalog and membership CHECK both include the four finance additions. SQL authority is derived from membership, not JWT role authenticated or a claimed UI label. Existing route UX can be stricter: Finance workspace requires income.view/billing entitlement; expense-only staff still use the account picker. Report overview also requires billing/payments/customers features in Flutter. These UI gates do not prove hosted plan enforcement.

Self-approval is explicitly authorized by current SQL for expenses.approve or owner/admin; no creator exclusion exists. No policy was changed or claimed to provide maker/checker separation.

## 8. Tenant isolation and financial integrity findings

Local SQL derives tenant from auth.uid()/active membership; the 13 RPCs accept no tenant selector. Composite tenant/account/category foreign keys and explicit predicates constrain related records. RLS restrictive policies and direct table privilege revocation protect the four finance tables. SECURITY DEFINER requires reviewing its own predicates/ownership; RLS alone does not prove RPC isolation.

Local regressions cover wrong tenant confirmation, logout races, denied roles/grants, account requirements, archived account handling, posted locking and subscription restrictions. The new runner stops before finance if current_tenant_id differs, distinguishes masked empty success from permission denial, and can compare exact approved nested fixture rows for filters/sort/page/account references. Actual A/B own-versus-foreign reads, revoked membership behavior and deployed RLS remain UNVERIFIED. The runner verifies specified assertions only; it does not automatically establish full role, plan or relational correctness.

Static integrity review: ledger uniqueness `(tenant_id, source_type, source_id, seq)`, account row locks and compensating entries support idempotent posting/reversal. Posted expense edits are refused. Ledger UPDATE is prohibited; DELETE has an explicit operator-only teardown exception requiring app.ledger_purge=on and no auth identity. No bypass flag was used. These are source findings, not demonstrated concurrent financial behavior.

**Open static contract defect (FAIL):** numeric(12,2) columns hold at most 9,999,999,999.99 (999,999,999,999 cents), while Flutter income/expense/account input upper bounds allow 99,999,999,999,999 cents; some SQL validation checks also exceed column capacity. Very large inputs can pass validation and fail storage. No overflow was executed. A reviewed local validation correction and boundary tests are required; broadening database precision would require separate backend/migration approval. Existing code was preserved rather than silently choosing a new financial limit.

Flutter converts finite monetary input to rounded integer cents, while SQL divides bigint cents by 100 using numeric/round; stored arithmetic is fixed decimal. Existing finance parsers retain tolerant numeric-to-zero fallbacks in some models, unlike the stricter additive report envelope parsers; malformed hosted payloads must be treated as contract failure by verification. Runner shape checks require finite numeric aggregate fields and exact fixture values. Sub-cent input policy, large-amount overflow, cumulative balance overflow, true idempotency and concurrent posting remain unresolved execution gates.

P&L excludes void income and sums active approved/not_required expenses, reporting pending/rejected separately. Overview and page range totals must be compared over the same UTC boundaries/offset; filtered rows_total is not the range-wide count. Income pagination uses received_at/created_at ordering without an ID tie-breaker, whereas collection pagination includes p.id. Equal income timestamps can make offset ordering unstable; include that case in later fixture acceptance and review a backend tie-breaker separately. No backend change was made.

## 9. QA session availability

All five roles and both tenant sessions are BLOCKED. The runbook specifies owners A/B, platform-only identities, customers A/B and staff grant variants, with distinct synthetic memberships and known entitlements. No login, refresh, account creation or production token usage occurred. Local JWT consistency checks are not signature verification; Auth GET verifies subject only after environment approval. Membership role/permissions must additionally match reviewed fixtures/context assertions.

## 10. Actual hosted evidence and runner limits

`node tools/phase21b_finance_runner.mjs` exited **2**, writing [phase21b_hosted_verification.json](phase21b_hosted_verification.json): BLOCKED because approved staging config/plan is missing, **hostedRequests=0**. No live execution flag was used.

The implemented runner supports seven reads, bounded cases/pages, exact fixture assertions, authenticated SQL denial cases, tenant check, safe receipts and first-failure stop. HTTP401/404/429/5xx are BLOCKED, not role PASS; expected denial requires HTTP403 and SQLSTATE42501. A PASS is explicitly limited to executed cases. Remaining cases after a stop are unexecuted/UNVERIFIED. Deployed read review is a human attestation referencing private evidence, not an automated catalog comparison. Full all-role orchestration, automatically computed totals and exhaustive row schemas are not claimed.

## 11. Fresh local QA results

| Command | Exit | Result |
|---|---:|---|
| flutter analyze | 0 | No issues; 11.6 s |
| flutter test -j 3 --reporter expanded | 0 | 484 passed, 2 skipped; 2:08 |
| flutter build apk --debug | 0 | Built APK; assembleDebug 97.6 s |
| flutter test test/phase17_finance_test.dart test/phase18_finance_contract_test.dart test/phase19_finance_test.dart --reporter expanded | 0 | 68 passed, 0 skipped; 12 s; subset of full suite |
| dart format --output=none --set-exit-if-changed on all changed/new Dart files | 0 | 12 files; 0 changes |
| node --test tools/phase20_preflight.test.mjs tools/phase21b_finance_runner.test.mjs | 0 | 46 passed: 24 existing preflight + 22 new runner tests; 0 failed/skipped |
| node tools/phase21b_migration_inventory.mjs | 0 | 28 versions, 8 checked dependency edges, 13 exact contracts |
| node tools/phase21b_finance_runner.mjs | 2 | Expected operational BLOCKED; zero hosted requests |
| git diff --check | 0 | No whitespace errors |
| Web git status --short | 0 | Clean; HEAD unchanged |

Two existing opt-in Phase 6/10 hosted tests include writes and remained skipped. No tests were silently disabled or weakened. Logs are ignored local phase21b-*.log files. No automated test failed. An initial rg search used an unsupported Windows wildcard path and was corrected to directory plus glob; it was not a QA failure.

Debug APK `build/app/outputs/flutter-apk/app-debug.apk`, SHA-256 `5a86bdd150790d52ca5950771366a8c0b1c5141c014a219697552553c535324a`. This is not signed-release or hosted compatibility evidence. No release signing/build/publication was attempted; the prior missing-signing blocker remains.

## 12. Gates

| Gate | Status |
|---|---|
| Local audit/preservation, analyze/tests/debug build | PASS |
| Local 13 request contracts, migration inventory and explicit dependency checks | PASS |
| Fail-closed runner/preflight mock tests | PASS |
| Monetary upper bound vs numeric storage precision | FAIL: static mismatch; no executed overflow |
| Migration fresh replay and complete dependency/schema compatibility | UNVERIFIED |
| Approved isolated staging, catalog access, identities and synthetic fixtures | BLOCKED |
| Authenticated 13-RPC deployment/grants and five-role/two-tenant behavior | BLOCKED / UNVERIFIED |
| Financial mutation behavior/idempotency/concurrency | BLOCKED for execution; static review only |
| Signed release / production readiness | BLOCKED; outside phase |

## 13. Phase 21B changed files

- `.gitignore`: adds local Phase 21B plan exclusion.
- `config/phase21b.plan.example.json`: nonfunctional fixture/review example.
- `tools/phase21b_finance_runner.mjs`, `.test.mjs`: bounded read runner and 22 tests.
- `tools/phase21b_migration_inventory.mjs`: source contract/migration checks.
- `docs/phase21b_migration_inventory.json`, `phase21b_hosted_verification.json`: local-only/blocked receipts.
- `docs/PHASE_21B_STAGING_SETUP_RUNBOOK.md` and this report.

## 14. Remaining blockers

No approved environment, sessions, fixture data, read-only catalog access or deployed-read review exists locally. A name/URL alone cannot clear those gates. No production or elevated identity may substitute. Fresh migration replay is unverified; amount-limit mismatch and income sort ties need review. A green mocked suite cannot clear hosted behavior, SQL transaction/concurrency or release signing gates.

## 15. Phase 22 proposal and exact next approvals

1. Owner supplies an existing approved non-production project ref and authorized scope, or explicitly authorizes provisioning with organization/region/billing details. Provisioning is not currently authorized.
2. Separately approve migration execution against that identified staging project after reviewing the 28-file order, platform prerequisites and potential existing-state conflicts. Do not authorize production or blind repair/reset.
3. Supply existing five-role/two-tenant sessions and fixture evidence through a secret mechanism; if absent, separately authorize account creation and synthetic seed/financial transactions. No admin API or financial-write authority is implied by read-only verification.
4. Review and resolve amount-limit policy with boundary tests; review income tie-breaking. Any backend schema/SQL changes require their own approved scope and separate repository authorization.
5. With catalog evidence and reviewed read-only definitions, run the prepared authenticated cases, role/grant negatives and A/B isolation windows. Archive sanitized per-role receipts and report any unexecuted case UNVERIFIED. Do not mark Phase 21B complete until this succeeds.
6. Release signing, app deployment, production access, Git push and publication remain separately gated and are not requested or performed here.
