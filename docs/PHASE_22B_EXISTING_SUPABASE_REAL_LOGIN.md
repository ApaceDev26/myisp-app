# Phase 22B: Existing Supabase safety audit and Android real-login readiness

Date: 2026-10-16 (Asia/Dhaka). **MCP connected and read-only; hosted metadata audit completed with compatibility gaps; Android debug installed and launched. Owner confirms Apace Internet discovery opened the login screen. No Apace Internet admin/owner membership exists; authenticated login remains untested. Phase 22B is not complete.**

## Current continuation results (supersedes the historical record below)

### Existing administrator identification (masked, read-only)

At the owner's request, inspected Auth/role schema and enumerated only administrator candidates from platform_admins, administrative admin_users roles and owner/admin tenant memberships. Email masking occurred in SQL; no full email, password/hash, token or authentication secret was returned. The scoped MCP remains read-only.

| Auth ID prefix | Masked email | Authority | Association |
|---|---|---|---|
| 59338a42 | s***@myisp.local | Active platform owner / Super Admin | No tenant membership or admin_users record |
| 86a39ff0 | i***@myisp.local | Active ISP owner | QA TEST ISP (non-production label) |
| f2822f5c | q***@myisp.local | Active ISP owner | QA Phase16 One |
| fc2593f1 | q***@myisp.local | Active ISP owner | QA Reg One ISP |

All four Auth identities exist, have confirmed email status, are not currently banned/deleted, and are not flagged SSO-only or anonymous. No separate ISP-admin membership was found. The three ISP owners have active matching admin_users rows with legacy role `super_admin`; this is tenant-level authority, not a platform Super Admin assignment. Their explicit permission arrays are empty; owner authority is role-based. The platform owner also has an empty explicit permission array, but platform_has_permission grants active owners authority by role. Password validity was not checked.

None of these accounts is associated with Apace Internet. Hosted tenant_users enforces UNIQUE(auth_user_id); tenant_users/admin_users have tenant-immutable triggers. Reassigning the three existing ISP owners would conflict with their existing associations and is not a safe additive assignment.

Although platform and tenant role records are separate, the hosted `platform_mutate` owner-provisioning guard explicitly rejects an identity already present in platform_admins or tenant_users. Local Web tenant-login code also rejects accounts with platform context. Therefore the platform owner cannot be recommended for ISP-owner assignment through the supported current workflow while preserving intended platform/tenant separation. No direct-SQL workaround, role removal or constraint bypass is proposed.

Safest next step: identify the intended identity locally in this exact project's Supabase Authentication Users page using the Auth ID prefix, or compare it with a locally saved Web login. The two q*** addresses are distinguished by ID prefix and existing tenant; do not guess passwords. Preserve all four identities and memberships. For Apace Internet, first consider a separately verified, unassigned, non-platform Auth identity; if none exists, dedicated ISP-owner provisioning for the existing tenant requires a separately reviewed and approved change. No account creation, reassignment, reset, hosted mutation, Git push or deployment occurred.

### Account compatibility and admission follow-up

The owner confirms entering the Apace Internet public code successfully opened the physical Android login screen. This supersedes the earlier outstanding ISP-code/login-screen step. No credentials were submitted by the agent.

The owner separately authorized narrowly scoped account-status, membership, permission and subscription-eligibility reads. Read-only MCP checks for the exact Apace Internet tenant found **zero non-customer tenant memberships and zero admin_users records linked to that tenant**, including no owner/admin membership. The target tenant exists exactly once. The audit role reports BYPASSRLS=true and transaction_read_only=on, so the empty results are not anonymous RLS filtering. No passwords, password hashes, session tokens, secrets, customer rows or financial transactions were selected. Joins requested only abbreviated account identifiers, role/status/permission fields and Auth status booleans; they returned no account rows. No account identifier can therefore be reported for an Apace Internet administrator.

Subscription status-only evidence: tenant active, latest subscription active, subscription plan matches tenant plan, lifetime billing cycle. No deadline exists, which is allowed for this active non-trial lifetime case by the inspected access policy. Thus current provider/subscription availability is not the blocker; missing account-to-tenant administration linkage is.

Flutter production login uses `client.auth.signInWithPassword(email: identity, password: password)` at `lib/core/services/supabase_portal_service.dart:149`; `login_screen.dart:160` submits through that service. Local Web source uses the same Supabase email/password API in `../web/src/lib/login-security.ts:13`. The Web `.env.local` URL matches the exact Flutter project; this was checked as a boolean without printing configuration values. Deployed Web configuration and the identity of the owner's particular Web account were not independently established.

After authentication, Flutter requires `confirm_tenant_context` and `tenant_context`. Hosted definitions require an active matching tenant membership and, for non-customers, an active admin_users row for the same Auth user and tenant. These RPCs exist and authenticated EXECUTE grants are present. Owner/admin membership roles normalize to Flutter ISP Admin; staff permissions gate navigation, while subscription/features govern availability. Currently no relevant membership, role assignment or permission set exists for Apace Internet to validate.

Web platform sign-in has a separate `platform_access_context` path and can redirect to `/super-admin` without tenant membership. Flutter's current service calls tenant confirmation before role admission, so a platform-only Web account does not automatically qualify for the selected Apace Internet login. This is a source-based explanation, not a claim that the owner's unspecified Web account is a platform account. No broader platform-account or Auth-user enumeration was performed.

Conclusion: Web email/password credentials are technically reusable for the same Supabase Auth identity, but **current Apace Internet ISP Admin/Owner access cannot succeed with the missing tenant linkage**. Exact next step is to identify the intended existing Web account using its Auth user ID or login email (never its password) for a targeted read-only identity check, then separately review and approve any required membership/admin provisioning. No account creation, password reset, database change, login attempt, Git push or deployment occurred. Missing Finance RPCs remain a separate post-login capability issue.

### Provider-code discovery follow-up

The owner subsequently authorized reading existing public provider codes and associated ISP names. This extends the earlier metadata-only scope solely for provider discovery; customer and financial records remain excluded. The same exact-project MCP connection again reported `supabase_read_only_user` and `transaction_read_only=on`.

Source trace: `lib/features/auth/discovery_screen.dart:52` defines the ISP Code field; line 60 calls `AppState.selectTenant`. `lib/core/services/app_state.dart:75` delegates to discovery. `lib/core/services/supabase_portal_service.dart:75` validates input, clears local sign-in state, calls `lookup_public_tenant` with `{identifier: code}`, and caches the returned tenant. `lib/core/models/tenant.dart:14` treats only status `available` as available. `lib/main.dart:101` routes selected, available, signed-out tenants to `LoginScreen` at line 111.

Hosted metadata confirms `public.tenants.isp_code` is text, alongside `name`, `slug`, `status` (text) and `public_ref` (uuid). `public.lookup_public_tenant(identifier text)` performs case-insensitive exact ISP-code lookup first, then slug/public-reference lookup. It rejects cancelled tenants and derives available/unavailable status through its subscription-access helper. The inspected function and helper definitions contain reads only. `anon` has EXECUTE permission. Its available public response explicitly includes `isp_code` and a `myisp://tenant/<code>` QR payload: these codes are public routing identifiers, not passwords or invitation tokens.

An explicitly authorized, bounded SELECT of tenant name, code and lifecycle status found:

| ISP | Public code | Tenant lifecycle status |
|---|---|---|
| Apace Internet | `ISPA87C93C5C15D` | active |
| QA Phase16 One | `ISP4C54B56DAF49` | trial |
| QA Reg One ISP | `ISP48A75EABDA61` | trial |
| QA TEST ISP (non-production label) | `ISPFE94352C18EF` | trial |

The last name's stored separator rendered as a replacement character; the table normalizes that label only. A QA name is not proof that a tenant contains synthetic data.

Attempting a status-only SELECT through `lookup_public_tenant` returned PostgreSQL 42501, permission denied for function, under the MCP audit role. No permission changes, role impersonation or alternate credential retrieval followed. **Lifecycle active/trial does not prove discovery availability**: subscription state/expiry can still produce unavailable. No subscription, customer, financial, membership or Auth records were retrieved during this follow-up.

Exact next phone step: enter **`ISPA87C93C5C15D`** in ISP Code and tap **Continue**. The normal anonymous app request is permitted by the inspected function ACL. If its response is `available`, the Apace Internet login form should open; no Finance RPC is involved in this transition. If it shows unavailable or another error, record only the displayed message for diagnosis; do not enter credentials or create a replacement tenant. No synthetic ISP setup is needed merely to obtain a discovery code, because existing codes were found. Physical login-form verification and live availability remain unconfirmed until this step succeeds.

### Safety reconfirmation and repeat verification

On 2026-10-16, following the owner's explicit instructions to preserve changes, avoid destructive database changes, and perform no Git push or production deployment, repeated a bounded metadata-only connection check. The live role remains `supabase_read_only_user`; both read-only settings remain `on`; hosted migration history remains at 14 entries and the 14 required Finance RPC names still have zero public overloads. No business records were queried.

Rechecked the ignored local configuration: exact target URL and publishable-key format pass without printing values. All 33 inventoried migration hashes remain unchanged. The configured APK hash is unchanged from the successful build below. ADB reports an authorized device and the previously launched app process is still running. Existing analysis and 37 focused test passes remain applicable; no implementation change or new failure justified repeating them. No reinstall, app-data clear, session inspection, credential submission, hosted mutation, Git reset/stash/revert/push, or production deployment was performed in this repeat verification. Existing changes were preserved; only this report was updated.

The remaining physical login-screen step requires the owner's ISP code. It cannot safely be completed by guessing a tenant or enumerating tenant records. The previous request for that code remains outstanding; no password is needed for screen verification.

### Connection and safety evidence

- Discovered exactly five `myisp_readonly` tools: `execute_sql`, `list_migrations`, `list_tables`, `list_extensions`, `search_docs`.
- Local MCP endpoint is `https://mcp.supabase.com/mcp?project_ref=fcwiqwrwftgssifrkibk&read_only=true&features=database,docs`. Only this project-scoped connection was used; no project-list or other-project requests occurred.
- Authenticated catalog SELECT succeeded: database `postgres`, role `supabase_read_only_user`, `transaction_read_only=on`, `default_transaction_read_only=on`. Read-only enforcement is evidenced by the live role/settings and scoped endpoint; no write probe or attempt to disable read-only mode was made.
- OAuth is working; no new login is needed. Project reference is confirmed by the configured scope, not by the generic database name. Organization, region, plan and dashboard label remain owner-supplied/unverified because management tools are not exposed.
- Hosted audit used only migration history and PostgreSQL catalog/function-definition metadata. No customer, financial, user, password, token or membership records or counts were retrieved. No application function was invoked through MCP. No hosted writes, migrations, account/tenant creation, financial transactions, reset, export or policy changes occurred.
- Android startup additionally performed its ordinary unauthenticated public-branding read. No credentials were entered or submitted. A local sign-out message was observed for the empty session; no hosted authenticated logout was requested.

### Hosted migration findings

All **33 local files re-hashed unchanged** against `phase22b_local_inventory.json`. Hosted history contains **14 matching versions and names**, **19 unrecorded local versions**, and **zero extra hosted versions**. See [per-file comparison](phase22b_migration_comparison.json).

Recorded: `202610020008`; `202610030009` through `202610030012`; `202610060013`; `202610070014` through `202610070018`; `202610080004` through `202610080006`.

Unrecorded: `202610020001` through `202610020007`; `202610080001` through `202610080003`; `202610090001` through `202610090003`; `202610140001`; `202610160001` through `202610160005`.

**Unrecorded does not mean wholly unapplied.** Foundational tenants, users, isolation and SMS objects exist despite corresponding history gaps. Recorded version/name matches do not establish deployed SQL byte equality. Reconcile actual definitions before proposing any migration; do not replay the 19 files wholesale or repair history speculatively.

### Finance compatibility and request keys

Catalog inspection found **zero public overloads for all 14 required RPCs**:

| Required RPC | Hosted status |
|---|---|
| tenant_finance_context | ABSENT |
| tenant_finance_accounts | ABSENT |
| tenant_finance_account_save | ABSENT |
| tenant_finance_settings | ABSENT |
| tenant_income_categories | ABSENT |
| tenant_income_category_save | ABSENT |
| tenant_income_list | ABSENT |
| tenant_income_save | ABSENT |
| tenant_income_void | ABSENT |
| tenant_expense_approve | ABSENT |
| tenant_pnl_report | ABSENT |
| tenant_reports_overview | ABSENT |
| tenant_collection_report_page | ABSENT |
| tenant_expense_save | ABSENT |

Consequently there are no deployed signatures/defaults/grants to validate for these RPCs. `finance_accounts`, `account_entries`, `income_categories`, `incomes`, `expenses`, and `finance_requests` are also absent. Finance acceptance is blocked by missing deployed objects, not merely by a request-key mismatch.

The independent local mismatch remains: migration `202610160003_finance_request_integrity.sql` adds `p_request_key uuid default null` to both save wrappers, then returns `request_key_required` when omitted after authorization gates. Current Flutter income and expense callers omit that parameter. A future compatible implementation must preserve a UUID and identical payload across uncertain retries, scope it to the tenant/session/operation, and handle `idempotency_conflict` and `retry_transaction`. No caller change or financial RPC execution was made during this audit.

### Auth, tenant security and permission catalog

`auth`, `public`, and `app_private` exist. `auth.users`, `auth.sessions`, `public.tenants`, `public.tenant_users`, and `public.admin_users` exist; this application uses `tenant_users`, not a `tenant_memberships` table. Catalog evidence contains 73 tables across those schemas and 126 public policies. Every inspected public table has RLS enabled; none has FORCE RLS. Some Supabase-managed Auth tables and `app_private.access_observations` lack RLS; this alone does not establish client access.

Inspected full policy definitions and modes: 18 `tenant_isolation` policies are RESTRICTIVE and constrain `tenant_id` to `current_tenant_id()`. Feature/customer-app restrictions are also RESTRICTIVE. `membership_self` constrains `auth_user_id` to `auth.uid()`; `tenant_read` constrains tenant identity. Helpers require active memberships and active/trial tenants; staff administration roles are resolved separately from platform permissions. These are static findings, not a two-tenant behavioral security pass.

Effective privilege checks confirm `authenticated` SELECT on `tenants`/`tenant_users`, with INSERT/UPDATE/DELETE false; `anon` SELECT false. Bills/payments permit authenticated SELECT but not INSERT/UPDATE. Several legacy tables retain broad ACLs (including anon SELECT and authenticated DELETE), which remain subject to RLS; grants alone do not prove data exposure. Finance grants/policies cannot be evaluated because their objects are absent. An initial `information_schema.role_table_grants` query returned no visible grants under the audit role; direct `has_table_privilege` checks supplied effective privilege evidence instead.

Deployed `app_private.staff_permission_keys()` contains **15 keys**: dashboard.view, customers.view/create/edit/status, billing.view, payments.view/create, packages.view, staff.view/manage, support.view, reports.view, notifications.view, settings.view. It lacks all seven local Finance additions: expenses.view/create/edit/approve and income.view/create/edit. The catalog function definition was read, not executed; no users' actual permissions were retrieved.

Evidence: [hosted catalog](phase22b_hosted_metadata.json), [policy modes, effective grants and helper definitions](phase22b_hosted_security_metadata.json). Startup `public_platform_branding` and its `effective_branding(null)` path were reviewed as read-only definitions before launch.

### Backup availability

**UNVERIFIED / capability unavailable.** The five exposed database/docs tools provide no backup-inventory or management endpoint. No other account/project was accessed and no credentials were harvested to bypass this limitation. Latest successful backup, retention, PITR and restore readiness require non-sensitive evidence from the exact project's Dashboard backup page or an explicitly scoped read-only management capability. No backup/export/restore operation was attempted.

### Android configuration and startup evidence

- `config/supabase.existing.local.json` is Git-ignored, targets exactly `https://fcwiqwrwftgssifrkibk.supabase.co`, and has the expected publishable-key format. Values were never printed.
- Debug compilation explicitly used `--dart-define-from-file=config/supabase.existing.local.json`. Inspection of the resulting APK's `assets/flutter_assets/kernel_blob.bin` confirmed that **both actual configuration values match** the ignored file, reporting booleans only. Startup logged `Supabase init completed` and loaded public platform branding.
- One authorized physical Samsung **SM-E135F** was detected. Before launch, the installed debug app had no Supabase session preference file: only the Android ActivityThread preferences file appeared, and app_flutter contained assets/timestamp files. No cached token contents were opened and no app data was cleared.
- Build/install/launch succeeded. Build took 89.3 seconds; installation 25.0 seconds. The app remains running after a cold restart. The initial debug run logged skipped frames; no Flutter/Android fatal error was observed in the inspected startup output. This is not a performance certification.
- Verified **ISP discovery** visually on the phone, showing platform branding, ISP Code and Continue. An initial frame displayed an ISP-not-found message; the agent had submitted no code. After the controlled cold restart, discovery displayed cleanly. No tenant code was guessed or enumerated.
- **Splash check is partial:** launch resources specify a centered splash logo, but the three captured early cold-start frames were plain white. The branded splash was not visually confirmed; later discovery rendered successfully. Do not report the intended splash appearance as passed.
- **Login form remains unverified on the physical phone:** startup intentionally routes an unselected installation to discovery. An owner-provided ISP code is required to select the tenant. Requested that code separately; no credentials or account creation were requested. No route bypass or synthetic tenant was introduced.
- Ignored screenshots: `artifacts/phase22b-startup.png`, `artifacts/phase22b-launch-0.png` through `-2.png`, `artifacts/phase22b-after-restart.png`.
- Current APK SHA-256: `221be2bae3cf8b6a7c3a0a51cec7069ec00418f48c5e1aee130f283ba21472b9`.

### Fresh validation

| Check | Result |
|---|---|
| flutter analyze --no-pub | PASS, no issues, 49.2 seconds |
| node --test tools/phase22a_local_readiness.test.mjs | PASS, 9 tests |
| flutter test --no-pub test/phase6_test.dart --reporter expanded | PASS, 28 mocked tests |
| Configured flutter run --debug --no-pub | Built, installed, initialized and displayed discovery |
| APK compiled configuration comparison | Both URL and publishable key match; values withheld |
| Local migration re-hash | All 33 unchanged |

Initial sandbox Flutter analysis/test processes stalled without output; equivalent approved runs outside the sandbox passed. The two stalled processes started by this continuation were then stopped. No SDK lock files were removed. Existing opt-in hosted tests were not enabled; mocked tests do not prove hosted authentication.

### Remaining blockers and changes

Remaining: owner-provided ISP code for physical login-form verification; branded splash visual confirmation; 19 migration-history gaps and absent Finance objects; local request-key integration; absent Finance permission keys; backup/recovery evidence; organization/region/plan verification; separately approved real-login and tenant-isolation acceptance. Real credentials must not be submitted until separately authorized.

This continuation updates this report and adds three metadata/comparison JSON evidence files. It makes no application-source or Web changes. Existing dirty-tree work is preserved. Local ignored APK/screenshots were generated. No hosted writes or Git commit/push occurred.

---

## Historical preparation record (before MCP connection; superseded above)

The following sections preserve earlier evidence and historical commands. Their statements about unavailable MCP, blocked startup and zero requests describe the earlier run only; they are not current status.

## 1. Authorization and exact Git baseline

The owner now authorizes development/testing against the existing project, superseding the separate-staging requirement for this task. It remains marked PRODUCTION; lack of commercial sales does not establish an empty database or synthetic data. All data is treated as valuable. The owner subsequently confirmed that no management/read-only connection has been configured for Codex.

- Flutter branch main, HEAD `0b56a1943823af0ad5a8d7ff9d3d116f68baa90d`.
- Web HEAD `0d0337c2c4bf8e8baaf97aacc8791f310b6375f5`.
- Both trees already contained substantial uncommitted work. Existing changes were preserved; Web was read only. No reset, stash, revert, commit or push.
- Reviewed the Phase 18, 19, 20, 21B, 21C and 22A reports, their read-only/setup/approval documents, startup/configuration code, current finance callers and latest SQL. No applicable AGENTS.md was found.

## 2. Project identity and access

| Field | Owner-confirmed target | Independent verification |
|---|---|---|
| Project | My ISP project | BLOCKED |
| Organization | Apace DEV | BLOCKED |
| Reference | fcwiqwrwftgssifrkibk | Local configured URL matches; management verification BLOCKED |
| Region | Tokyo, Japan | BLOCKED |
| Environment | Currently labeled PRODUCTION | Owner-supplied; not relabeled as staging |
| Plan/backups/status | Unknown | BLOCKED |

No Supabase management tool is connected in this session. Supabase CLI and psql were not found on PATH; no relevant MYISP/SUPABASE/database credential environment-variable names were present. No credential files, browser sessions or stored auth tokens were harvested. The existing publishable Flutter key is not management/catalog access and cannot establish organization, region, migration history or Auth user inventory.

**Zero project management, Auth, REST, RPC or SQL requests were made by this phase.** Public documentation was browsed for connection and backup guidance. Historic Phase 18 anonymous probes are not new evidence and cannot diagnose missing migrations. Existing staging-only denylist tools remain unchanged; this project is not falsely marked staging to bypass them.

## 3. Data safety and backup assessment

Existing Auth users, tenants, memberships, customers, bills, payments, income, expenses, finance accounts and ledger row counts are **UNKNOWN / BLOCKED**. No data was exported. No conclusion about real versus synthetic records is possible. Even an authorized count would require owner classification; an RLS-filtered zero cannot prove emptiness.

Prepared `tools/phase22b_catalog_audit.sql` for later execution only after independent identity/access verification. It wraps metadata reads in a read-only transaction with timeouts, covers migration versions, all 13 finance functions plus expense save, overloads/defaults/ACLs, table privileges, RLS policies and numeric precision. It invokes no application functions. Aggregate-only inventory instructions are included; missing/inaccessible tables must remain distinct. This SQL has not been executed or PostgreSQL-replay-tested.

Actual backup availability, most recent successful backup, retention, PITR configuration, export permissions and recovery procedure are UNVERIFIED. Supabase documents daily backups for paid plans and recommends logical exports for Free projects; database backups exclude Storage object contents. These general options do not establish this project's recoverability. See [official backup documentation](https://supabase.com/docs/guides/platform/backups). No paid feature, backup job, export, restore or clone was enabled.

Before any separately approved migration, establish the actual backup inventory, protected export destination, required schema/data/Auth/Storage coverage and reviewed restore procedure. Never reset this project as a testing shortcut.

## 4. Local and hosted migration compatibility

New offline evidence: `docs/phase22b_local_inventory.json`, generated by `node tools/phase22b_local_audit.mjs`. It records every filename/version/SHA-256 and latest 13 signatures without modifying prior phase receipts.

- **33 current migrations**, unique versions.
- All **32 Phase 22A files are present and hash-identical** to that inventory.
- One addition: `202610160005_registration_upload_boundary.sql`.
- No prior file removed or changed in this snapshot.
- All 33 hosted applied/missing/outdated statuses: **BLOCKED**, not assumed missing.

The addition revokes direct public/anon/authenticated registration submission and removes the direct Storage insert policy, adding a server-mediated upload reservation path. It is unrelated to the 13 finance signatures but matters for any direct-client registration workflow. No deployment is inferred, and no Web migration was changed. Freeze/re-hash this working tree before any future application proposal; do not blindly replay all files into an existing database.

## 5. Finance RPC matrix

"Match" means latest local argument signature equals the historical Flutter contract fixture; mocked caller coverage is separate from deployed compatibility. Full signatures and source filenames are in the new inventory. **Every hosted signature, body, grant and behavior remains BLOCKED.**

| RPC | Local signature/caller finding | Hosted |
|---|---|---|
| tenant_finance_context | Match | BLOCKED |
| tenant_finance_accounts | Match | BLOCKED |
| tenant_finance_account_save | Match; mutation not invoked | BLOCKED |
| tenant_finance_settings | Match; mutation not invoked | BLOCKED |
| tenant_income_categories | Match | BLOCKED |
| tenant_income_category_save | Match; mutation not invoked | BLOCKED |
| tenant_income_list | Signature match; latest local SQL adds ID tie-breaker | BLOCKED |
| tenant_income_save | **FAIL_SIGNATURE_DRIFT: missing client p_request_key** | BLOCKED |
| tenant_income_void | Match; mutation not invoked | BLOCKED |
| tenant_expense_approve | Match; mutation not invoked | BLOCKED |
| tenant_pnl_report | Match | BLOCKED |
| tenant_reports_overview | Match | BLOCKED |
| tenant_collection_report_page | Match | BLOCKED |

### Request-key investigation

`202610160003_finance_request_integrity.sql` adds public save wrappers with `p_request_key uuid default null` and moves older implementations into app_private. After permission/subscription gates, omitted keys return **request_key_required**. The key is semantically required despite its nullable SQL default. Both Flutter callers currently omit it: income save and expense save (the latter is outside the original 13).

The wrapper stores requests by tenant/operation/key, binds actor and payload, replays a saved successful response, and returns idempotency_conflict for a changed actor/payload. Returned unsuccessful results delete the request row. A correct future client implementation must retain a UUID and identical payload over uncertain retries, manage changed submissions explicitly, preserve tenant/session boundaries and handle request_key_required, idempotency_conflict and retry_transaction. Generating a fresh key on every retry would defeat the protection. No speculative contract switch was made while hosted version is unknown; no write RPC was called. The historical mock suite remains green but does not clear this independent latest-contract failure.

### Precision and pagination

Flutter uses exact decimal-to-integer-cent parsing with maximum 999999999999 cents, matching numeric(12,2) capacity and local migration 202610160001. That migration orders income selection and aggregation by received_at, created_at, then id, descending. Migration 003 retains corrected limits in its private implementation. These are local findings only. Deployed precision/order, resulting balance overflow and database concurrency remain UNVERIFIED. Offset paging can still shift under concurrent dataset changes.

## 6. Role security and tenant isolation

| Role | Local source/test expectation | Hosted |
|---|---|---|
| Super Admin | Platform role alone grants no tenant finance authority; independent tenant membership must be assessed separately | BLOCKED |
| Super Admin Employee | Same platform/tenant boundary | BLOCKED |
| ISP Owner/Admin | Active tenant membership/authority; entitlement/subscription checks separate | BLOCKED |
| ISP Staff | Exact grants; P&L requires reports.view + income.view + expenses.view; account/settings administration remains owner/admin-only | BLOCKED |
| ISP Customer/User | Customer membership does not confer staff finance access | BLOCKED |

Local SQL derives tenant scope from authenticated membership, applies explicit tenant predicates and restricts direct finance-table access with RLS/privilege revocation. The new finance_requests table also enables RLS and revokes direct public/anon/authenticated access. SECURITY DEFINER functions still require body/helper/owner inspection; RLS alone is not proof of their isolation. Current SQL explicitly permits self-approval for an authorized expenses.approve actor or owner/admin. No maker/checker prohibition was invented.

Existing regression coverage includes role/grant negatives, wrong tenant confirmation, logout races, restricted subscriptions and posted expense locking. Real A/B positive and foreign-tenant negative reads, revoked membership, deployed policies and actual role navigation remain UNVERIFIED. No role impersonation or privileged-session substitute was used.

`login_throttle`, including its check path, writes in local SQL and is excluded from read-only verification. Login/refresh/logout also affect session state and must be confined to a separately approved test identity.

## 7. Configuration, phone and authentication

The exact message is at `lib/main.dart:30`. Startup reads compile-time `SUPABASE_URL` and `SUPABASE_PUBLISHABLE_KEY`; a plain debug build does not load a JSON file or shell environment automatically. Missing defines trigger the message before Supabase.initialize. Initialization is awaited; no ordering defect was found. There are no product flavors supplying these values.

Prepared ignored `config/supabase.existing.local.json` from the existing ignored public config. Validated exactly the two expected property names, exact owner-approved canonical URL and publishable-key format; no secret/service-role credential was added. The original config was preserved. Both variables are now present for the configured build; hosted key validity remains UNVERIFIED. `.gitignore` explicitly excludes the new file and `git check-ignore` confirms exclusion. A publishable key is public client configuration, not a secret; APKs necessarily contain their public configuration. Do not embed privileged credentials.

One supported physical Android ARM device was detected (not an emulator); ADB transport reports device, not unauthorized/offline. Device IDs were not retained in this report.

**Configured APK built, but not installed/launched by this phase.** Splash, login screen, authenticated login, role navigation and tenant context are BLOCKED / UNVERIFIED. No runtime-error capture is claimed. Startup restores cached tenant/auth state, may refresh an expired session or sign out, and invokes branding/tenant-context functions. Project identity, deployed read safety and the existing-session/test-account boundary are unresolved. No data clear/uninstall or token inspection was performed.

After independent identity verification, deployed startup-function review and an approved test-account/session boundary, the prepared command is:

```powershell
flutter run --debug --no-pub -d <ACTUAL_ANDROID_DEVICE_ID> --dart-define-from-file=config/supabase.existing.local.json
```

Do not run it yet. No credentials belong in command arguments or chat.

## 8. Exact fresh QA

| Check | Exit | Result |
|---|---:|---|
| flutter analyze --no-pub | 0 | No issues; analyzer reported 87.6 seconds |
| flutter test --no-pub -j 3 --reporter expanded | 0 | **506 passed, 2 skipped, 0 failed**; 3:00 |
| flutter build apk --debug --no-pub --dart-define-from-file=config/supabase.existing.local.json | 0 | APK built; assembleDebug 123.9 seconds |
| node --test tools/phase20_preflight.test.mjs tools/phase21b_finance_runner.test.mjs tools/phase22a_local_readiness.test.mjs | 0 | **55 passed**, 0 failed/skipped |
| node tools/phase22b_local_audit.mjs | **1** | 33 migrations; 12/13 signatures match; income signature drift; zero hosted requests |
| node --check tools/phase22b_local_audit.mjs | 0 | Syntax valid |
| Flutter git diff --check | 0 | No whitespace findings |
| Web git diff --check | **2** | Six existing trailing-whitespace findings in src/features/actions.ts lines 2,20,21,24,25,26; preserved |
| flutter devices --machine | 0 | One supported physical Android; Windows and two web targets also detected |
| adb devices | 0 | Authorized Android transport; identifiers omitted |

The two skipped Flutter suites are existing opt-in hosted tests containing writes; they stayed disabled. No tests were weakened. Flutter initially waited for an SDK startup lock while an earlier run process existed. Commands subsequently proceeded normally without killing processes, deleting lock files or bypassing locking. The temporary contention is resolved.

APK: `build/app/outputs/flutter-apk/app-debug.apk`.
SHA-256: `b8d3bd998959d467582cf8ac70ce1b606644ade97e7eb14dc234e942ef3b9d02`.
Ignored logs: phase22b-analyze.log, phase22b-tests.log, phase22b-build.log, phase22b-runner-tests.log, phase22b-web-diff.log. Gradle's wrapper echoes base64 compile defines; the build log was sanitized to remove define values after capture. Base64 is not secret protection; do not share raw build logs. No password, service-role key or access token was used.

## 9. Secure connection steps (owner action)

The installed Codex CLI supports MCP add/login; local help was checked. Supabase CLI is not installed. Preferred path: project-scoped read-only OAuth MCP, avoiding a manually pasted token.

1. In your own browser, open Supabase Dashboard, select Apace DEV and My ISP project. Check reference fcwiqwrwftgssifrkibk and Tokyo. Save only non-secret project/organization/region evidence locally for the audit; do not copy API-key panels. Project-scoped MCP disables account-management tools, so this metadata evidence is still needed.
2. In your own PowerShell terminal run the following. If the name already exists, inspect its non-secret settings instead of overwriting it:

```powershell
codex mcp add myisp_readonly --url "https://mcp.supabase.com/mcp?project_ref=fcwiqwrwftgssifrkibk&read_only=true&features=database,docs"
codex mcp login myisp_readonly
```

3. Complete the browser authorization yourself with the account owning Apace DEV. If adding already completes OAuth, the separate login may be unnecessary. Do not send callback URLs, passwords or tokens to chat.
4. Run `codex mcp list`, then restart/reopen the relevant Codex session if needed. Confirm only the connection name/status and the metadata evidence file location here. A locally configured CLI connection may not automatically appear in this hosted conversation; tool availability must be checked, not assumed.
5. Keep the connection project-scoped/read-only. For the available Supabase integration, use its setup flow only if the same scope/read-only controls can be established; otherwise use the explicit MCP route. Do not enable account management, branching or deployment groups to solve an audit-access problem.
6. Once available, first verify identity evidence and connection scope. Then use reviewed catalog/aggregate reads, compare migration definitions, and stop at any privilege limitation. No function execution or record changes merely to prove access.

OAuth/CLI behavior: [official Codex MCP documentation](https://learn.chatgpt.com/docs/extend/mcp?surface=cli). Project scoping, read-only mode, feature groups and browser authorization: [official Supabase MCP documentation](https://supabase.com/docs/guides/ai-tools/mcp). These commands are guidance only and were not executed here.

Alternative Supabase CLI route: follow its official Windows installation instructions, then run `supabase login` in your own terminal and `supabase projects list` / `supabase orgs list` for metadata. Supply credentials only through the local login flow, never `--token` in a shared command or chat. CLI login is management authentication, not a read-only database role, and does not itself enable SQL audit access. No `link`, `db push`, reset, migration repair or deployment is needed for metadata discovery. The CLI uses native credential storage when available and otherwise may fall back to a plaintext token file; review that on your machine. [Official CLI authentication documentation](https://supabase.com/docs/reference/cli/supabase-login).

## 10. Changes, blockers and separate gates

This phase changed only `.gitignore`, `config/README.md`, the ignored prepared config, and added this report, `docs/phase22b_local_inventory.json`, `tools/phase22b_local_audit.mjs`, and `tools/phase22b_catalog_audit.sql`. No Flutter application source, dependencies, approved UX or Web file was changed.

Remaining blockers: authorized management/read-only access; independent project metadata; actual users/business-data inventory; backup/recovery evidence; hosted 33-migration and 13-RPC/body/ACL comparison; income/expense request-key integration decision against the deployed contract; deployed RLS/two-tenant evidence; approved test account and safe existing phone-session handling. Web whitespace findings remain outside this task's edits.

Separate explicit approval is still required for each of: applying a reviewed hosted migration set; creating test accounts; creating tenant/membership records; inserting synthetic financial fixtures; modifying backend authorization policies; executing financial writes. A concrete target-specific change set and recovery assessment must precede those requests. No such operation is proposed for execution yet. Production data deletion/reset, publication and Git push are not authorized.

Next action is connection setup, not migration approval. After access is available, finish identity/data/backup/catalog verification, then prepare any necessary compatible local client changes and separately scoped backend proposals. **No hosted acceptance, real login success or release readiness is claimed.**
