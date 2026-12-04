# Phase 20: Staging preparation, security framework and Android release audit

Date: 2026-10-16 (Asia/Dhaka). **Safely executable local work completed. Authenticated staging and signed release gates remain BLOCKED. This is not production readiness or hosted verification approval.**

## 1. Verified baseline

Read the complete Phase 18 and Phase 19 reports before implementation. Independently reran their reported local QA rather than accepting prior counts as current evidence.

- Flutter repository branch: `main`; HEAD: `0b56a1943823af0ad5a8d7ff9d3d116f68baa90d` (Phase 17).
- Recent history: `0b56a19`, `c2576e1`, `aff68aa`, `07776a6`, `d16de31`. Phase 18/19 remain working-tree changes, not commits.
- Authoritative backend: `D:/My Isp Project/web/supabase/migrations`; Web HEAD `0d0337c2c4bf8e8baaf97aacc8791f310b6375f5`. Its working tree was clean and remains unchanged. It was read only.
- Flutter 3.47.1, framework `6655482ec0`, Dart 3.13.1. Node 24.19.0. Dependency manifests/lockfile unchanged. Dependency resolution reports 13 newer incompatible packages; no upgrade attempted.
- No applicable AGENTS.md or checked-in CI workflow was found. Automated CI/release enforcement is therefore not established by this audit.

## 2. Existing changes preserved

The starting tree was dirty. Preserved modifications to `docs/PHASE_17_IMPLEMENTATION_READINESS.md`, `lib/core/models/isp_expenses.dart`, `isp_reports.dart`, `lib/core/services/app_state.dart`, `portal_service.dart`, `supabase_portal_service.dart`, `lib/features/expenses/expense_form_screen.dart`, `lib/features/reports/report_screens.dart`, `reports_home_screen.dart`, and `test/phase17_test.dart`.

Preserved untracked Phase 18/19 reports and probe receipts, `lib/features/reports/collection_page_screen.dart`, `test/fixtures/phase18_finance_contract.json`, Phase 18/19 tests and tools. Reviewed the finance integration changes and reran their contract/widget/security suites. No Flutter product source, approved UX, dependencies or backend migration was changed in Phase 20. No reset, commit, push, deployment or publication occurred.

## 3. Staging discovery

**BLOCKED:** the user confirmed no approved staging project or existing read-only QA session. No dedicated approved local staging config or relevant session environment variables were available. The existing app endpoint was treated as protected, never inferred to be staging. No hosted requests were made.

Prepared example-only configs for identity approval, Flutter public config and existing role-session references. The preflight has a built-in protected project denylist, exact staging host allowlist, owner approval marker/reference, HTTPS canonical project URL checks, project match, public-client-key type restriction, expected user/issuer/audience/role/expiry checks and redirect refusal. Approval markers record human decisions; the utility cannot independently prove ownership or that an owner mislabeled an environment. Unknown environments remain blocked until a responsible owner confirms them.

`node tools/phase20_preflight.mjs` exited **2**, recording `APPROVED_LOCAL_STAGING_CONFIG_MISSING` and **0 hosted requests** in `docs/phase20_preflight.json`. Auth verification is opt-in and limited to one existing-user Auth GET. A session success does not pass finance, tenant or migration gates. Synthetic test tokens are invalid unsigned fixtures, not created credentials.

Historical Phase 18 anonymous probes and Phase 19 tools are not current staging evidence. Use the Phase 20 identity guard/protocol for future work; do not run the older probes against the existing app endpoint.

## 4. Human-approved setup prerequisites

1. Owner identifies an existing dedicated staging project and confirms its exact host, non-production identity, authorized operator and read-only scope. If none exists, obtain separate explicit provisioning approval; no project was provisioned here.
2. An authorized human reviews desired migration inventory and environment isolation. If staging requires migrations, obtain separate approval and have the responsible backend operator apply them in a later phase. This task does not authorize migration execution.
3. Copy example approval config to ignored `config/phase20.staging.local.json`; replace placeholders, explicitly allow only the approved host, and record the approval reference. Do not remove the protected-host denylist to make a test pass.
4. Supply existing sessions through an approved secret mechanism: `MYISP_STAGING_URL`, `MYISP_STAGING_PUBLISHABLE_KEY`, `MYISP_STAGING_ACCESS_TOKEN`, `MYISP_STAGING_EXPECTED_USER_ID`. Never paste or commit tokens, passwords or service-role keys. Example session manifest lists all five roles and two tenant owners; expand staff permission variants as described in the protocol. No sessions/accounts were created.
5. Provide approved existing fixture expectations for two tenants, membership/grants/entitlements, account/category IDs, statuses and report totals. Provide a read-only catalog connection or privately reviewed catalog output. Missing fixtures mean isolation is BLOCKED, even if lists return empty.
6. Run offline preflight first, then the explicitly scoped existing-session check. Review deployed definitions and helper dependencies before any finance read. Follow [the bounded verification protocol](PHASE_20_READONLY_VERIFICATION_PROTOCOL.md).
7. For a future staging app run, use ignored `config/supabase.staging.local.json` with only the staging URL/public key and `--dart-define-from-file`. Never embed access tokens. The example intentionally fails until replaced with approved values. The current APK is a plain debug build, not authenticated staging acceptance.

## 5. Migration and 13-RPC matrix

`tools/phase20_contract_inventory.mjs` found **28 local migrations** and verified all 13 exact signatures against the actual SQL and Phase 18 SHA-256 fixture. The full version/filename/hash inventory is [phase20_contract_inventory.json](phase20_contract_inventory.json). It includes the tenant/auth foundations, reports `202610080006`, expenses `202610090001`, finance `202610090002`, report overview `202610090003`, and latest local login-throttling migration `202610140001`.

Eleven RPC definitions originate in `202610090002_tenant_finance.sql`; the two additive reports originate in `202610090003_tenant_reports_overview.sql`. All 13 return JSONB. Current source uses SECURITY DEFINER with empty search_path, revokes PUBLIC/anon execution and grants authenticated execution with internal permission checks. The seven read candidates are declared STABLE; six mutations must never be invoked in this phase. A stability declaration alone does not establish safety.

| Exact SQL signature (returns JSONB) | Mode | Local / hosted |
|---|---|---|
| `tenant_finance_accounts(p_include_archived boolean default false)` | Read candidate | PASS / BLOCKED |
| `tenant_finance_account_save(p_id uuid default null, p_name text default null, p_kind text default null, p_opening_cents bigint default null, p_overdraft_cents bigint default null, p_active boolean default true)` | Mutation: never invoke | PASS / BLOCKED |
| `tenant_finance_settings(p_approval_required boolean)` | Mutation: never invoke | PASS / BLOCKED |
| `tenant_income_categories(p_include_archived boolean default false)` | Read candidate | PASS / BLOCKED |
| `tenant_income_category_save(p_id uuid default null, p_name text default null, p_description text default null, p_active boolean default true)` | Mutation: never invoke | PASS / BLOCKED |
| `tenant_income_list(p_from timestamp with time zone default null, p_to timestamp with time zone default null, p_category_id uuid default null, p_method text default null, p_account_id uuid default null, p_status text default 'all', p_search text default null, p_limit integer default 20, p_offset integer default 0)` | Read candidate | PASS / BLOCKED |
| `tenant_income_save(p_id uuid default null, p_category_id uuid default null, p_amount_cents bigint default null, p_method text default null, p_account_id uuid default null, p_received_at timestamp with time zone default null, p_description text default null, p_reference text default null, p_note text default null)` | Mutation: never invoke | PASS / BLOCKED |
| `tenant_income_void(p_id uuid)` | Mutation: never invoke | PASS / BLOCKED |
| `tenant_expense_approve(p_id uuid, p_decision text default 'approve', p_note text default null)` | Mutation: never invoke | PASS / BLOCKED |
| `tenant_pnl_report(p_from timestamp with time zone, p_to timestamp with time zone, p_offset_minutes integer default 0)` | Read candidate | PASS / BLOCKED |
| `tenant_finance_context()` | Read candidate | PASS / BLOCKED |
| `tenant_reports_overview(p_from timestamp with time zone, p_to timestamp with time zone, p_as_of date, p_offset_minutes integer default 0)` | Read candidate | PASS / BLOCKED |
| `tenant_collection_report_page(p_from timestamp with time zone, p_to timestamp with time zone, p_offset_minutes integer default 0, p_limit integer default 50, p_offset integer default 0, p_search text default null, p_sort text default 'created_at', p_dir text default 'desc')` | Read candidate | PASS / BLOCKED |

Every row: **local signature/hash and Flutter request contract PASS; hosted availability/signature/grants/behavior BLOCKED**. No deployed migration version was observed. Prepared `tools/phase20_migration_catalog.sql` and existing `tools/phase18_catalog_audit.sql` use read-only transactions and no RPC execution. Missing or inaccessible migration metadata must remain BLOCKED. Historical PGRST202/404 observations cannot identify a missing deployed migration conclusively.

## 6. Role, permissions and tenant isolation

| Role | Local UI/service and SQL-source findings | Hosted result |
|---|---|---|
| Super Admin | Platform role alone grants no tenant-finance authority; service negative tests send zero finance requests | BLOCKED |
| Super Admin Employee | Same platform/tenant boundary; no implicit tenant finance access | BLOCKED |
| ISP Owner/Admin | Active tenant membership and owner/admin authority satisfy finance permission gates; all 13 request shapes tested locally | BLOCKED |
| ISP Employee/Staff | Exact grants required; expenses.view OR income.view for context/accounts; income.view for categories/list; reports.view for reports; P&L requires reports.view AND expenses.view AND income.view. Account/settings administration remains owner/admin only | BLOCKED |
| ISP Customer/User | Membership does not confer staff authority; finance access and expense-form writes denied locally | BLOCKED |

Role, membership authority, exact permission, plan entitlement and subscription write status are separate conditions. Flutter's report overview requires billing/payments/customers features; feature gating is not proof of backend plan enforcement. Income category/save permission is create or edit according to operation; income void requires income.edit; expense approval requires expenses.approve. Restricted subscription and view-only states block local writes.

SQL derives tenant from authentication/active membership; the 13 finance APIs do not accept a caller-controlled tenant ID. Account/category/income/expense predicates and report joins constrain derived tenant. The four new finance tables (`finance_accounts`, `account_entries`, `income_categories`, `incomes`) have RLS tenant policies and direct table privileges revoked. SECURITY DEFINER ownership can bypass RLS: explicit tenant checks and deployed helper review are essential, not optional substitutes for live isolation evidence.

Local tests cover wrong-tenant confirmation, logout during an in-flight read, grant omissions, disabled report features, customer/platform denials and staff denial of owner-only operations. The protocol adds two-tenant positive reads, foreign account/category filters, authenticated denied-read cases and direct-table privilege checks. No mutation is sent to prove denial. Deployed RLS, actual membership selection and real five-role results remain UNVERIFIED.

## 7. Financial integrity without writes

Prepared a concrete read-only runner **design**, not an executed hosted runner: [PHASE_20_READONLY_VERIFICATION_PROTOCOL.md](PHASE_20_READONLY_VERIFICATION_PROTOCOL.md). It covers seven bounded reads, response shapes, account filtering, report paging/search/sort, existing status fixtures, expected totals and tenant leakage. Any new read function requires deployed-body/dependency review before allowlisting.

The existing regression tests validate account selection/retention, account-load failure, posted entry locking, concurrent already_posted refusal, status parsing and permission-gated void UI using mocks. Actual SQL explicitly permits self-approval for expenses.approve/owner/admin; no creator comparison forbids it. No invented maker/checker rule was introduced.

No income/expense save, approval, void, payment, account setting, transfer or fixture write occurred. Real posting/reversal, idempotency, overdraft and concurrency remain UNVERIFIED and require separately approved synthetic staging transactions in a future task. Local mock success does not establish hosted financial correctness.

## 8. Android release readiness

Effective configuration was inspected with the new Gradle audit task, without printing keystore contents, aliases, passwords or paths.

| Property | Verified local value |
|---|---|
| Namespace/application ID | `com.apace.apace_isp` |
| Version | `1.0.0`, code `1` |
| SDK | compile 36; target 36; minimum 24 |
| Java source/target | 17 |
| Tooling | AGP 9.1.0; Gradle 9.3.1; Kotlin plugin 2.4.0 |
| Product flavors | None |
| Release debuggable | false |
| Release minification / resource shrinking | true / true, supplied by Flutter Gradle defaults |
| ProGuard inputs | `proguard-android-optimize.txt-9.1.0`, `flutter_proguard_rules.pro` |
| Release signing configuration | Absent; release build BLOCKED |

Signing supports four ANDROID_KEYSTORE/KEY environment inputs or ignored `android/key.properties`; relevant variables and candidate files are absent. Presence checks were used; no secret file was read. No key was generated. Existing guard refuses release assembly/package tasks without signing and does not fall back to debug signing. `assembleRelease --dry-run` exited 1 with the expected missing-signing block; no release build was performed. Existing release intermediates in build/ were not accepted as fresh release evidence.

Two configuration limitations remain for later review: comments suggest a repository-root `key.properties` fallback, but current candidate expressions resolve to the Android-level file; and the file-based signing presence flag checks storeFile text without proving file/certificate/password validity. Full signer validation is UNVERIFIED until authorized existing credentials are supplied. They were not fabricated or bypassed.

Current merged debug manifest has INTERNET plus AndroidX's signature-protected dynamic-receiver permission. Launcher activity is exported; URL launcher activity and startup provider are not exported; AndroidX profile receiver is exported with DUMP permission. No location/contact/storage permission was observed. Main manifest has no explicit backup or cleartext policy; release merged-manifest and platform-default behavior require later validation. The debug manifest is explicitly debuggable and does not prove release artifact policy.

There is no staging flavor/application-ID suffix or enforced release environment identity. Startup checks HTTPS/key syntax, not an owner-approved environment allowlist. Demo/config selection and target environment must be reviewed before a release build. The preflight does not silently alter application behavior. Package ownership, version upgrade path, runtime shrinking behavior, signed APK/AAB signature, install/upgrade/device smoke tests and current distribution-policy compliance remain UNVERIFIED. No checked-in CI release gate or wrapper distribution checksum was observed.

## 9. QA results

| Command/check | Exit | Exact final result |
|---|---:|---|
| `flutter analyze` | 0 | No issues; 26.7 seconds |
| `flutter test -j 3 --reporter expanded` | 0 | 484 passed, 2 skipped; 1:09 |
| `flutter build apk --debug` | 0 | APK built; assembleDebug 30.3 seconds |
| `flutter test test/phase17_finance_test.dart test/phase18_finance_contract_test.dart test/phase19_finance_test.dart --reporter expanded` | 0 | 68 passed, 0 skipped; 13 seconds; subset of 484, not additional tests |
| `dart format --output=none --set-exit-if-changed` on changed/new Dart paths | 0 | 12 files, 0 changes |
| `node --test tools/phase20_preflight.test.mjs` | 0 | 24 passed, 0 failed/skipped; network mocked |
| `node tools/phase20_contract_inventory.mjs` | 0 | 28 migration hashes inventoried; 13 exact signature/hash matches |
| `node tools/phase20_preflight.mjs` | 2 | Expected BLOCKED, missing approved staging config; 0 hosted requests |
| Gradle `-I ../tools/phase20_android_audit.init.gradle :app:phase20AndroidAudit --console=plain -q` | 0 | Effective release settings inspected |
| Gradle `:app:assembleRelease --dry-run --console=plain` | 1 | Expected signing guard failure; release BLOCKED |
| `git diff --check` | 0 | No whitespace errors |
| Web `git status --short` | 0 | Empty; backend unchanged |

The two Flutter skips are existing opt-in hosted Phase 6/10 tests that contain writes. They were not enabled. Debug APK: `build/app/outputs/flutter-apk/app-debug.apk`; SHA-256 `39a244f3f9f4f777c2d8d5ab25810ff6ce0586c913249d700bb96e80e2843b69`.

Intermediate tooling failures were corrected, not hidden: the first Gradle init-script audit exited 1 because it also saw an included build with no :app; it now ignores such builds. The inventory initially exited 1 for the existing fixture UTF-8 BOM and then for plain CREATE FUNCTION syntax; both supported forms now parse and unchanged source hashes match. No application test failure was suppressed. Gradle emitted Java native-access warnings; these did not fail the successful audit/debug build.

Local ignored logs: `phase20-analyze.log`, `phase20-test.log`, `phase20-debug-build.log`, `phase20-finance-tests.log`, `phase20-preflight-tests.log`, `phase20-android-audit.log`, `phase20-release-guard.log`. No credential values or hosted financial bodies were logged.

## 10. Phase 20 changes

- `.gitignore`: ignore local staging approval/session/config files while retaining examples.
- `config/phase20.staging.example.json`, `phase20.sessions.example.json`, `supabase.staging.example.json`: nonfunctional placeholders only.
- `tools/phase20_preflight.mjs` and `.test.mjs`: fail-closed identity/session boundary and 24 negative/positive local tests.
- `tools/phase20_contract_inventory.mjs`: local migration hashing and exact contract/source-drift check.
- `tools/phase20_migration_catalog.sql`: prepared read-only metadata queries; not executed hosted.
- `tools/phase20_android_audit.init.gradle`: non-secret effective build configuration audit.
- `docs/phase20_preflight.json`, `phase20_contract_inventory.json`: sanitized blocked/local-only evidence.
- This report and `docs/PHASE_20_READONLY_VERIFICATION_PROTOCOL.md`.

## 11. Gate summary

| Gate | Status |
|---|---|
| Baseline audit, preserved source, local regression and debug build | PASS |
| Exact local 13-RPC contracts and local permission tests | PASS |
| Staging guard unit tests / safe read-only framework preparation | PASS |
| Approved dedicated staging identity, sessions and fixtures | BLOCKED |
| Hosted migration/RPC grants, role behavior, tenant isolation and RLS | BLOCKED / UNVERIFIED |
| Signed release artifact build | BLOCKED: signing absent |
| Release guard behavior | PASS: deliberately refused missing credentials |
| Effective release shrinking configuration | PASS; artifact/runtime behavior UNVERIFIED |
| Enforced build environment separation and checked-in CI release gates | UNVERIFIED readiness; controls not present |
| Real financial mutation correctness / device acceptance / store readiness | UNVERIFIED |

No final automated application tests failed. Expected operational blockers are not relabeled as passing acceptance gates. Phase 20 local preparation is complete; overall staging/release acceptance is not complete.

## 12. Proposed Phase 21 and separate approvals

1. **Environment approval:** owner confirms an existing isolated staging project and existing QA identities. Provisioning, if necessary, is a separate explicit approval, not implicit in a verification request.
2. **Backend preparation approval:** responsible backend operator reviews missing migrations/fixtures. Applying migrations or creating synthetic data requires separate authorization; remain read-only until then.
3. **Read-only verification approval/access:** supply existing sessions, catalog access and fixture manifest; implement the bounded seven-read runner, verify deployed read safety, execute all five roles/two tenants, and retain sanitized evidence. Stop on identity/catalog drift. Do not include mutation denials as hosted calls.
4. **Release configuration approval:** confirm package/version and staging separation strategy; supply an existing approved signing identity through the secret mechanism. Validate signer, release APK/AAB, shrinker behavior and device install/upgrade without publication. Add reviewed CI/build identity gates as a separate local implementation task.
5. **Financial acceptance approval:** only if explicitly authorized later, test synthetic posting/reversal/overdraft/concurrency in isolated staging with a reviewed cleanup strategy. This is outside read-only verification.
6. **Publication approval:** deployment/store publication/Git push require their own explicit instruction after all applicable evidence passes. No release readiness declaration before that evidence exists.
