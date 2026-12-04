# Phase 22A: approval packet and human-run staging setup

Prepared 2026-10-16. **No hosted operation is authorized or executed by this packet.** No authenticated Dashboard/CLI provisioning session was supplied. Follow this human-run checklist only after the corresponding separate approval.

## Gate 1 — proposed project, not yet approved

| Decision | Proposal |
|---|---|
| Project name | `my-isp-staging-qa` |
| Organization | User must identify the approved organization; none selected |
| Region | Singapore, subject to owner approval and actual availability |
| Plan/cost ceiling | Free option only if available and no additional charges; **no paid resources or upgrades authorized**. Actual quota/price not checked against a hosted account. Stop if the form requires payment. |
| Boundary | New independent non-production project; no production clone, auth import, credentials, real customers or finance data |
| Requested action | Create only this empty isolated project. No migrations, accounts, tenant records or finance fixtures included. |

Approval question: **Do you approve creating `my-isp-staging-qa` in Singapore using only an available Free option with no paid resources, and which organization should own it?** If staging already exists, identify its approved local metadata location instead; do not paste secrets.

After approval, an authorized human:

1. Opens their Supabase Dashboard and selects the explicitly approved organization. Do not open/query the production project for discovery or copying.
2. Opens the project creation form; uses the approved name, region and free/no-charge option. If unavailable or any cost is required, stop for a revised approval. Do not infer an organization from prior production setup.
3. Supplies the required new staging database password directly through their approved password manager/UI. This agent does not generate, view, print or store it. Confirm creation of this project only.
4. Records the new project ref and canonical HTTPS project URL privately, and independently confirms it differs from the protected project. Names containing staging are not evidence of isolation.
5. Keeps all production payment/SMS/router/email/webhook/automation integrations disconnected. Do not restore production backups or import auth users. Restrict project membership to approved operators.
6. Records the approval reference, exact host and allowlist in ignored `config/phase20.staging.local.json`. Add only public client compile variables to ignored `config/supabase.staging.local.json`: exactly SUPABASE_URL and SUPABASE_PUBLISHABLE_KEY. No passwords, access/refresh tokens, service-role keys or demo flag.
7. Runs `node tools/phase22a_local_readiness.mjs` offline. It does not provision, fetch, connect, authenticate, launch the app or execute SQL. A signature-drift exit 1 still blocks migration/finance acceptance even if config becomes valid.

Do not run CLI login, projects create, link, db push, migration repair/reset or deploy as part of the current approval request. No CLI token is available or required for this preparation.

## Gate 2 — migrations, separate approval

Target ref: **UNASSIGNED** until Gate 1 succeeds. Exact candidate files, order, hashes, dependency edges and latest finance signatures are in `phase22a_migration_inventory.json`. Current snapshot has 32 files. This is a review candidate, not a ready-to-apply approved set: the latest request-key migration changes client contracts.

Before requesting execution, freeze/re-hash the final Web files with the backend owner, reconcile the income/expense request-key client mismatch, identify the staging target ref, and review Supabase auth/storage/platform prerequisites. The initial migrations define business tables, tenant foundation, membership/RLS, platform roles, plans/features, reports, expenses and finance; the latest four depend on the older finance/login foundations. The full chronological chain is the conservative execution order, not a proven minimal dependency graph. Supabase auth roles/functions are external prerequisites. Historical migrations contain data/backfill writes, including Legacy tenant/plan inserts.

Separate migration approval wording, only when target is known: **Approve applying the frozen files and SHA-256 inventory to staging project `<approved-ref>`, in listed order, stopping on first error, with the reviewed recovery plan. No production target, schema repair or reset is included.** A blanket approval now cannot select an unknown target or changing source snapshot.

No local PostgreSQL replay or hosted SQL was run. Existing metadata/catalog queries remain prepared read-only scripts, executable only after identity/access authorization. Do not assume production migration state describes a fresh staging project. Inspect exact signatures, defaults, owners, effective ACLs, SECURITY DEFINER search paths, restrictive RLS and helper dependencies after any separately approved application.

### Recovery plan

Before migration execution, record target identity and baseline schema/migration versions. If staging is not empty, require an owner-approved recoverable snapshot/export and verify available restore procedure; do not assume backup/PITR is included in Free. Each migration's transaction boundaries must be reviewed; failure can leave earlier files committed even if the current file rolls back.

Stop on first failure; retain sanitized SQLSTATE/file/version, re-read metadata and diagnose locally. Never automatically drop tables, repair history, disable RLS, set ledger purge flags, or continue after an inconsistent partial apply. On an empty disposable staging project, replacing/recreating it requires separate approval and a newly validated ref; on a populated project, restore requires explicit recovery approval. Production is never a recovery source or target. No teardown/destructive command is provided or executed here.

## Gate 3 — authentication identities, separate approval

Propose eight synthetic staging users spanning five roles: platform super-admin, platform employee, owner/admin A, owner/admin B, staff A, staff B, customer A and customer B. Names are fixture labels, not credentials. Owner supplies approved test inbox aliases or another reviewed staging authentication method; no invented working email addresses or real credentials are embedded.

Separate request, once target known: **Approve creation of these eight staging-only Auth users in `<approved-ref>` using approved test inboxes and a secure credential delivery method; no tenant/role assignment or financial records included.** Existing approved identities may be used instead, with no new account creation. Any administrator API method needs explicit authorization; it is not a substitute for least-privilege session tests.

## Gate 4 — tenants/membership/role fixtures, separate approval

Propose `My ISP QA A` / `qa-a` and `My ISP QA B` / `qa-b`, distinct IDs, users and account/category references. Assign owner/admin, staff and customer memberships only to the intended tenant; platform-only users have no tenant membership. Use known active/trial status and approved feature/subscription fixtures. Add only reviewed permissions; staff variants include none, income.view, expenses.view, reports.view and the full P&L read triple. Permission changes are writes and must be separately approved, not silently performed while testing.

Separate request: **Approve the listed two synthetic tenants, platform role assignments, tenant memberships and named permission/plan fixtures in `<approved-ref>` for the approved Auth IDs. No financial fixture records included.** Never use elevated database sessions to impersonate end-user RLS behavior.

## Gate 5 — finance fixtures/transactions, separate approval

Prepare only: active/archived A/B accounts/categories; distinct synthetic invoices/customers; known report totals; active/void income; pending/rejected/posted/direct/void expenses; duplicate timestamp page groups; zero/minimum/maximum/over-limit and sub-cent input cases. Reuse the detailed Phase 21B fixture specification and Phase 21C precision cases. No accounts, balances, ledger entries, payments, approvals or voids are inserted now.

Separate request must list the exact permitted creation/mutation cases, amounts, IDs or fixture labels and recovery procedure for `<approved-ref>`. Approval for fixtures does not automatically approve arbitrary mutating RPC tests. Even denial tests must not invoke finance writes under the read-only test scope.

## Phone launch and real-login acceptance

After approved identity, valid public config and approved QA accounts/memberships exist, re-detect the actual device ID and validate the ignored config offline. Use the exact current ID locally, not a guessed/redacted report identifier:

```powershell
flutter run --debug --no-pub -d <ACTUAL_DETECTED_DEVICE_ID> --dart-define-from-file=config/supabase.staging.local.json
```

Not executed. Do not uninstall or clear app data. Current package has no staging application-ID suffix; it shares the existing app sandbox. Before launch, assess existing session restoration: do not restore a production session into a staging app or erase user data without permission. If isolation cannot be established safely, stop and obtain an approved staging package/flavor strategy or explicit data-reset permission. Do not harvest stored tokens to inspect them.

Verify splash/startup/login, valid and bounded invalid QA credentials, role and tenant resolution, permissions/dashboard, logout/resume and network failure separately for each role. Credentials are entered only through an approved secure process, never logs/chat. Invalid attempts can change Auth security state and trigger lockouts; execute only on the approved QA account under login-test scope. `login_throttle`, even its check mode, deletes/updates rows in local SQL and is **not** an allowlisted read-only RPC.

Finance verification uses the existing seven-read allowlist only after deployed-body/dependency review, session/tenant validation and approved fixtures. Catalog review covers the six mutations without calling them. Record read results per case/role; a passing mock or anonymous 404 cannot clear hosted gates.
