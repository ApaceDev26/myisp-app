# Phase 20 authenticated read-only verification protocol

Status: DESIGN PREPARED; EXECUTION BLOCKED. No approved staging or existing QA sessions are available. This is not a completed hosted test runner. The implemented preflight checks identity and optionally an existing Auth session only.

## Required gates, in order

1. Owner confirms a separate, non-production project and records approval reference, exact HTTPS host and allowed scope in ignored `config/phase20.staging.local.json`, using the example. The configured app project is permanently denied by the preflight. Custom domains/local Supabase are intentionally unsupported. Extend the reviewed utility only under explicit authorization if such an environment is needed.
2. An authorized operator supplies existing staging public client key and unexpired user access token through the process environment, never command-line arguments, checked-in files, Flutter assets, logs or chat. Variables: `MYISP_STAGING_URL`, `MYISP_STAGING_PUBLISHABLE_KEY`, `MYISP_STAGING_ACCESS_TOKEN`, `MYISP_STAGING_EXPECTED_USER_ID`. Tokens must belong to that exact project/user. No login, refresh, impersonation or new credentials.
3. Run `node tools/phase20_preflight.mjs` from the Flutter root. This performs input checks without network. Only after identity approval, use `node tools/phase20_preflight.mjs --verify-session`. This makes one fixed GET to `/auth/v1/user`, rejects redirects, and verifies the returned user ID. Decoded JWT claims alone are never authentication evidence. PASS at this step establishes a session only, not tenant or finance authorization. Failure stops downstream checks.
4. Through an already authorized staging read-only catalog connection, review `tools/phase20_migration_catalog.sql` and `tools/phase18_catalog_audit.sql`. Neither has been executed here. Compare all 28 local migration versions from `docs/phase20_contract_inventory.json`; flag missing, unexpected and inaccessible versions separately. Migration names alone cannot prove identical deployed definitions.
5. Privately compare exact deployed signatures, overloads, defaults, JSONB result, stability, SECURITY DEFINER, empty search path, owner, effective ACL including PUBLIC, and RLS definitions with local source. Review deployed bodies and their entire helper dependency chain for reads and side effects. Helpers include `current_tenant_id`, `staff_actor`, `require_reports`, `require_expenses`, `finance_view_tenant`, `expenses_read_only` and `expense_approval_required`, plus their callees. An inaccessible or different definition blocks invocation. STABLE and HTTP GET are supporting constraints, never the sole safety proof.
6. Approve an existing fixture manifest: expected authenticated user, membership authority, tenant, exact staff grants, subscription/plan entitlements, time range, timezone offset, active/archived account and category IDs, known income/expense statuses and expected report totals. Use at least two tenants. `config/phase20.sessions.example.json` is a manifest design, not loaded by the single-session preflight. Supply actual manifests privately; do not commit IDs or response bodies.
7. Only then implement/execute the bounded runner below with existing sessions. Retain sanitized case IDs, status, SQLSTATE, row counts and boolean assertions. Do not retain tokens, customer names, amounts, transaction bodies or real IDs. Report unexpected results as FAIL, network/access/setup issues as BLOCKED, and unexecuted cases as UNVERIFIED.

## Bounded runner design

Use a hard-coded seven-function read allowlist, fixed staging origin, GET only, redirects disabled, short timeouts and bounded page sizes. No arbitrary RPC argument/URL execution. Revalidate project and session for each identity; confirm tenant membership against an independently reviewed read-only context before finance reads. Never retry using a privileged identity, set JWT claims, SET ROLE, or disable RLS. No token refresh.

| Allowed read candidate | Inputs and assertions after deployed-body approval |
|---|---|
| tenant_finance_context | No arguments; compare read-only/approval policy and actor context with fixture. Do not assume its response alone establishes tenant identity. |
| tenant_finance_accounts | `p_include_archived=false`, then true; validate account array/envelope against Flutter parser, unique IDs and numeric balances; default selection contains only active fixture accounts. Tenant A must contain no B account IDs. |
| tenant_income_categories | false/true archive flag; validate category shape and tenant-specific IDs. |
| tenant_income_list | Approved UTC range; limit 2, offset 0 then 2; account/category filters from A; repeat with B's IDs while authenticated as A and require no B rows. Validate status filters active/void and consistent parser envelope; no invented totals. |
| tenant_pnl_report | Approved `p_from`, `p_to`, offset minutes; validate typed aggregates, income/expense treatment against existing status fixtures and known totals. |
| tenant_reports_overview | Same range plus fixed `p_as_of`; validate all numeric envelope fields and nullable success rate; compare approved due/collection/customer baselines. Missing fields are failure, not zero. |
| tenant_collection_report_page | Same range, limit 2, offsets 0/2, approved search fixture; sort `created_at`/amount/customer and dir asc/desc; validate rows_total vs range totals, stable pagination and no B customer/payment IDs. Bound requests; concurrent fixture changes make totals inconclusive, not passed. |

Each response schema must use the current Dart parsers in `isp_finance.dart`, `isp_reports.dart` and associated service parsing (inspect actual class/file locations before implementing adapters). Do not invent a shared `ok` envelope: the two additive reports do not have one. An empty response is not proof of tenant isolation; fixtures must include known A and B records and positive reads for both tenants under their own sessions.

Run missing-grant/customer/platform-only denial cases only against these approved reads. Require expected authorization failure (`42501` / corresponding 401 or 403), with no data. A 404/PGRST202, missing schema/table, invalid JWT or unavailable service is BLOCKED, not successful role denial. Distinguish an unauthenticated 401 from an authenticated role denial. SQL-level table SELECT denial may be checked with a zero-row query after catalog review; permission failure proves direct-table denial, not functional RLS filtering. Do not grant table access just to test policies.

## Mutations and financial integrity

Never invoke `tenant_finance_account_save`, `tenant_finance_settings`, `tenant_income_category_save`, `tenant_income_save`, `tenant_income_void`, or `tenant_expense_approve`, including for negative tests. Do not invoke expense save/void or any other money mutation. Verify their signatures/grants from catalogs and denial routing with local mocks only.

Local widget tests cover expense account requirement/retention, load failures, posted-entry locking, concurrent already_posted refusal, and void-button permission. Existing posted/pending/rejected/void fixtures may be read after separate approval of any additional expense-list function. Adding that RPC requires explicit allowlist and deployed-body review; it is not silently part of the seven-read design.

Account balance consistency, known reports and existing status fields can be compared without writes. Posting, reversal, overdraft, self-approval execution, idempotency and concurrency cannot be functionally proven by this protocol. Self-approval is permitted by the current local SQL for expenses.approve/owner/admin; there is no creator exclusion. A maker/checker policy is a separately approved backend change.

## Five-role and isolation cases

| Case | Expected local/source behavior | Hosted execution |
|---|---|---|
| Super Admin / Super Admin Employee, platform-only | No tenant-finance authority; reads denied | BLOCKED |
| Owner/admin A and owner/admin B | Authorized reads within own active membership; no opposite-tenant rows | BLOCKED |
| Staff, no grants | Finance/report reads denied | BLOCKED |
| Staff expenses.view only | Context/accounts allowed; income and P&L denied | BLOCKED |
| Staff income.view only | Context/accounts/categories/income allowed; P&L denied | BLOCKED |
| Staff reports.view only | Two report reads allowed by SQL; Flutter also requires corresponding feature entitlements; P&L denied | BLOCKED |
| Staff reports.view + income.view + expenses.view | P&L read allowed; account/settings administration remains denied locally | BLOCKED |
| Customer, with tenant context | Finance authority denied despite membership | BLOCKED |
| Wrong tenant confirmation / logout during response | Flutter refuses response and clears tenant-bound caches | Local regression PASS; hosted BLOCKED |
| Tenant A supplying B account/category IDs | Approved income read returns no B data; never submit B IDs to mutation | BLOCKED |
| Missing/disabled plan features or restricted subscription | Flutter feature/write gates fail closed; backend permissions and plan checks must be evaluated independently | Local regression PASS; hosted BLOCKED |

Do not use historical Phase 18/19 probes as the Phase 20 environment guard: they predate explicit protected-host allow/deny checks. Do not enable opt-in Phase 6/10 hosted tests; they contain writes.
