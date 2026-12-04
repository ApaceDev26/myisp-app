# Dedicated staging setup and synthetic QA runbook

Prepared only. No provisioning, migration, account creation or fixture write is authorized or executed. The owner must approve each write category separately. Follow Phase 20's read-only protocol as well as this runbook.

## Approval and environment identity

1. Owner selects an existing isolated Supabase project, or explicitly approves provisioning a new project with organization, billing owner, region and cost limit. A name containing staging is insufficient. Record the project ref, exact HTTPS URL, owner confirmation of non-production status and approval reference. Do not clone production databases, authentication, keys or customer records.
2. For a new project, an authorized human provisions it after approval. Keep production integrations disconnected: no live SMS, email delivery, payments, routers, cron/automation targets or webhooks. Use only separately approved sandbox integrations. Do not enable external side effects as part of finance QA.
3. Confirm the project ref against the dashboard and local allowlist independently. The protected existing project `fcwiqwrwftgssifrkibk` is denied even if allowlisted. Custom domains and ambiguous URLs fail closed. Never modify the denylist to make a check succeed.
4. Populate ignored `config/phase20.staging.local.json` from its example. Keep all passwords/access/refresh tokens outside the repo through the approved process environment. Flutter public config may contain only staging URL/public client key. The runner deliberately supports a publishable key, not a legacy JWT anon key; request the staging publishable key rather than weakening key checks. No service-role/admin API access is authorized.
5. A read-only database connection, if supplied separately, must have its destination identity independently checked before connection; neither prepared SQL nor the HTTP runner validates arbitrary database connection strings. Do not paste connection strings in chat/logs. Never reuse production credentials.

## Migration execution order and prerequisites

The complete 28-file order and hashes are in `phase21b_migration_inventory.json`. Use that exact chronological order, including the date prefix; the suffix resets on later dates and is not the sorting key. The conservative dependency graph is a chain through every migration, plus eight checked finance edges. It is not an exhaustive PostgreSQL dependency solver.

Supabase-provided auth schema, auth.uid(), auth.users, authenticated/anon roles and any referenced storage/services must exist. A vanilla PostgreSQL database is not sufficient without its own separately reviewed platform setup. The initial migration defines business tables; tenant foundation adds tenants/memberships and backfills a Legacy plan/tenant. Its embedded inserts are writes, not approved QA fixtures. Review migration bodies, platform storage objects, external-provider defaults and any seed data before authorizing a fresh staging replay.

Key dependencies: initial → tenant foundation → tenant isolation/current_tenant_id; tenant isolation → staff management (permissions/staff_actor); staff management → reports and expenses; expenses + reports → finance; reports → reports overview. Finance extends the staff permission CHECK and catalog together, drops old expense save/list signatures and recreates them with trailing defaulted parameters. Re-running it blindly can conflict with existing tables/constraints/functions. Read-only migration metadata must be compared before deciding what is pending; do not use repair, force, drop, reset or replay to conceal mismatches.

No duplicate migration versions, missing declared finance dependency files or backward edges were found locally. That does not prove fresh-database replay: no SQL server was used. Existing hosted migration versions, extension availability and schema conflicts are BLOCKED. An authorized operator should rehearse the reviewed full history on the approved empty staging database only after explicit migration approval; stop on the first failure and retain sanitized errors. Do not run a bulk push command from this runbook without that approval.

After separately approved migration execution, use the prepared Phase 20 migration/catalog SQL with a read-only connection. Verify all signatures/defaults/overloads, grants, owners, RLS and deployed function bodies/dependencies. Record the reviewed migration hashes and timestamp in an external approval record; `reviewReference` must point to that record. A true boolean in a JSON file is an operator attestation, not automatic deployed-code verification.

## Synthetic fixtures: specification only

Use two fresh synthetic tenants A and B with distinct IDs and no shared membership/user/account/category/customer IDs. Give each QA user a single active tenant membership; current_tenant_id relies on membership lookup rather than a caller tenant parameter. Both tenants need active/trial status and known subscription/plan features. Freeze test ranges in UTC with explicit offset minutes and as-of date; isolate fixtures from background jobs.

| Fixture | Required synthetic data and purpose |
|---|---|
| Accounts A/B | One active cash and bank account and one archived account per tenant; distinct names/IDs, known balances; no real bank details |
| Categories A/B | Active and archived income/expense categories; foreign category filter expected empty |
| Customers/bills/payments | At least 3 synthetic customers and 5 payment rows per tenant, including successful/failed and due/overdue examples; stable sort ties and UTC boundary examples; no real phone/email delivery |
| Income | Active and void examples, both account choices, distinct received_at ordering and known cents |
| Expenses | Pending, rejected, approved/posted, direct/not_required, void, and archived-account reference examples |
| Reports | Precalculated collection, due, counts, P&L and filtered paging expectations; distinguish range totals from filtered rows_total |
| Isolation | Expected own-tenant row IDs and forbidden opposite-tenant IDs, plus positive B reads proving its fixtures exist |

Creating any of these records, even synthetic, needs separate approval. Financial postings must use a separately reviewed workflow; do not insert fake ledger success rows, disable RLS/triggers or use ledger purge flags. No seed execution script is provided because account/financial writes are outside this phase. Store fixture IDs/expected rows in ignored local plans, never sanitized reports.

## Existing QA identities and permissions

| Identity | Exact requirements |
|---|---|
| Super Admin | Existing platform super-admin, no tenant membership for platform-only denial case |
| Super Admin Employee | Existing platform employee, no tenant membership for platform-only denial case |
| ISP Owner/Admin A/B | Separate users in each active tenant, authority owner/admin; known plan/subscription; independent admin variant if needed |
| ISP Employee/Staff A/B | Separate approved sessions with no grants, expenses.view only, income.view only, reports.view only, full P&L triple, and expenses.approve; admin account/settings remain unavailable regardless of grants |
| ISP Customer A/B | Existing customer membership/customer binding in own tenant; no staff authority |

An actor with both platform and tenant membership must be evaluated by actual membership, not assumed denied because of the platform label. JWT role `authenticated` is not the application's five-role identity; SQL membership/authority/grants establish that. Plan features and subscription write restrictions are separate from role grants. The current permission catalog has 22 keys; four finance additions are expenses.approve and income.view/create/edit. Validate actual context and grants privately before recording approval.

Required session variables per invocation: `MYISP_STAGING_URL`, `MYISP_STAGING_PUBLISHABLE_KEY`, `MYISP_STAGING_ACCESS_TOKEN`, `MYISP_STAGING_EXPECTED_USER_ID`. Use existing unexpired tokens supplied through the approved secret mechanism. Do not generate/refresh/log in/create accounts unless separately authorized. The runner validates issuer, audience, authenticated role, subject and expiry locally, then verifies subject via Auth GET. It checks current_tenant_id against the approved expected tenant before finance reads. Role/grant-specific expected context values should be asserted in a tenant_finance_context case when that read is permitted; denied actors use denial cases. The runner does not automatically prove all role/entitlement combinations.

## Read-only execution after prerequisites pass

1. Create ignored `config/phase21b.plan.local.json` from the nonfunctional example. Record approved fixtures and deployed read/body dependency review, including current_tenant_id. Limit each invocation to one reviewed QA session and at most 40 cases.
2. For allowed reads, supply exact SQL parameter names and exact expected top-level fields in `equals`. It compares nested arrays/objects deeply, so complete account/row arrays prove IDs, status, order and account references for that fixture window. Do not use an empty fixture to claim isolation. Unknown parameter names, mutations and large/unbounded pages are rejected before Auth.
3. Build cases for context, active/archived accounts/categories, income active/void/account/category filters, P&L, overview and collection pagination/sort/search. Page size must be explicit and at most 20 for lists. Keep synthetic data stable so exact expected rows are meaningful. Cross-check overview range_collected with collection total for identical range, and P&L income/expense/net with known fixture totals. The runner checks specified expectations; it does not automatically derive financial totals or relational invariants.
4. For foreign account/category filters, use tenant A's session with B fixture IDs and require exact empty rows/zero total, alongside positive A/B reads. For denied roles/grants, set expect=deny only on an allowlisted read; success requires HTTP403 with SQLSTATE42501. Empty HTTP200 is FAIL for a denial case. HTTP401 means session/access problem, not role proof. Authenticated 404 is BLOCKED and remains distinct from historical anonymous 404.
5. `node tools/phase21b_finance_runner.mjs` validates offline; `--execute` explicitly enables only Auth GET, current_tenant_id GET, and the seven hard-coded finance reads. Every URL derives from the validated origin; redirects are rejected. No arbitrary URL, SQL, mutation, login or refresh path exists. Stop on first failed/blocked case. Unexecuted cases remain UNVERIFIED; a PASS covers only executed cases.
6. The sanitized receipt stores status, request count, RPC, case number and HTTP status only. It excludes IDs, response bodies, tokens and financial values. Archive approved sanitized receipts separately per role/run; the utility writes the current receipt path each invocation. Never label the whole phase complete from a single passing invocation.

All six mutation RPCs remain unexecuted even for denial testing. Real idempotency, reversal, approval and overdraft behavior requires a separately approved financial-write phase. Release signing, publication and production access are not part of this runbook.
