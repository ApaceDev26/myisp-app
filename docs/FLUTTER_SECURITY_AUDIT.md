# My ISP — Flutter Security Audit

**Scope:** `D:\My Isp Project\APP ANdriod` (read + run only) and the Supabase backend defined by `D:\My Isp Project\web\supabase\migrations` (**read-only, never modified**).
**Method:** static inspection of all 79 `lib/` files and all 26 migrations (8,808 lines of SQL), plus verification runs.
**Date:** 2026-10-13

**No secrets, passwords, tokens or keys are reproduced in this document.**

---

## 1. Verdict

The security architecture is **genuinely strong for a mobile client** — materially better than typical Flutter/Supabase apps. The design principle is *fail-closed at three independent layers*:

```
UI/Route layer     RouteGuard.decide()  → hides + denies navigation
Service layer      _adminGuard()        → refuses the call before it is issued
Backend layer      RLS + SECURITY DEFINER RPCs + column grants → final authority
```

Any one layer can be removed and the system still denies. The Flutter app is a **thin, untrusted client**: it never receives a privileged credential, never computes a financial figure locally, and never invents a success.

**No critical or high-severity vulnerability was found in the client.** The findings below are production-readiness and defence-in-depth items, with the exception of one release-engineering issue (debug-signed release builds) which is high severity for shipping.

---

## 2. Credential & key handling

| Check | Result | Evidence |
|---|---|---|
| Service-role key in the Flutter app | **NOT PRESENT** | pattern scan `service_role\|sb_secret\|eyJhbGciOi\|api_key=` over `lib/`, `config/`, `android/`, `ios/` → 0 hits |
| Key type used | **Publishable** (`sb_publishable_…`) in `config/supabase.public.json` | `main.dart` |
| Hard-coded secrets in source | **NONE** | same scan |
| Secrets in Android/iOS native projects | **NONE** | only a stale `android/.gradle` execution-history binary contains the string, which is a local Gradle cache, not shipped source |
| Fail-closed configuration gate | **YES** | `main.dart`: refuses to start unless `SUPABASE_URL` starts with `https://` **and** the key starts with `sb_publishable_`; renders "App configuration is missing. Contact your ISP." |
| `service_role` referenced in any migration | **NO** | `grep -rn service_role supabase/migrations/*.sql` → 0 hits |
| Anonymous-role exposure | Controlled | `lookup_public_tenant`, `public_platform_branding`, `public_registration_context`, `submit_isp_registration` are granted to `anon` by design (pre-auth discovery) |

**Assessment:** a publishable key in a mobile binary is the correct and expected model for Supabase — it is *designed* to be public and is constrained entirely by RLS. It is **not** a finding. It is documented here because it is the single most common misreading of a mobile Supabase app.

**Finding SEC-01 (Info) — publishable key is committed to a plaintext config file.**
Acceptable, but when the Flutter repo is placed under version control, `config/supabase.public.json` should be an *example* file (`supabase.public.json.example`) with the real file git-ignored and injected by CI, so key rotation never rewrites history.

---

## 3. Tenant isolation

### 3.1 Backend (authoritative)

`202610020003_tenant_isolation.sql` installs a **RESTRICTIVE** policy on 17 core tables:

```sql
create policy tenant_isolation on public.%I as restrictive for all to authenticated
  using (tenant_id = (select public.current_tenant_id()))
  with check (tenant_id = (select public.current_tenant_id()))
```

Tables covered: `admin_users, customers, packages, bills, payments, support_tickets, service_requests, new_connection_requests, maintenance_notices, offers, notifications, notification_recipients, ticket_messages, customer_connections, staff_notes, app_settings, audit_logs`.

Because it is RESTRICTIVE, it is **ANDed with every permissive policy**, including the customer self-read policies. So a customer can only ever see `user_id = auth.uid()`, and an admin only `tenant_id = current_tenant_id()`.

Supporting controls, all verified in source:

* `current_tenant_id()` is `SECURITY DEFINER`, `set search_path=''`, derived from `tenant_users` where `status='active'` and tenant `status in ('active','trial')`. Revoked from `public,anon`; granted to `authenticated` only.
* `tenant_id` column **default** is set to `current_tenant_id()` on all 17 tables, so a client cannot forget — or forge — the tenant value on insert.
* `prevent_tenant_move()` trigger on 18 tables: `if new.tenant_id is distinct from old.tenant_id then raise exception 'Tenant ownership is immutable'`.
* FK constraints `admin_membership_fk` / `customer_membership_fk` / `message_author_membership_fk` pin `(tenant_id, user_id)` pairs to real memberships.
* `revoke insert,update on public.admin_users from authenticated` — memberships can never be created through CRUD.
* `SECURITY DEFINER` functions explicitly re-scope: e.g. `verify_payment()` declares `tenant uuid := current_tenant_id()` and adds `and tenant_id = tenant` to every `SELECT … FOR UPDATE` and `UPDATE`.
* `audit_logs` is **select-only** for `authenticated` (column-level grant), with an `audit_change()` trigger writing rows.

**Verdict: cross-tenant read and write are blocked server-side on every business table. RLS coverage is complete — the tables that appear to lack a literal `ALTER TABLE … ENABLE ROW LEVEL SECURITY` statement receive it through `DO … FOREACH … EXECUTE FORMAT(...)` loops in migrations `0001`, `0002`, `0003` and `0005` (verified by reading each loop's array literal).**

### 3.2 Flutter (client)

| Control | Status | Evidence |
|---|---|---|
| Every table read is tenant-filtered | **YES** | all 25 `.from(...)` call sites add `.eq('tenant_id', _tenantId!)` (`supabase_portal_service.dart:342,418,760,794,864,888,904,950,1020,1030,1115,1176,1201,1217,1237,1297,1307,1388,1447,1471,1493,1589,1603,1691,1722`) |
| Detail reads double-verify id **and** tenant | **YES** | `loadIspCustomerDetail`, `loadIspInvoiceDetail`, `loadIspPaymentDetail` (documented in `portal_service.dart` contract) |
| Tenant id never accepted from the UI | **YES** | `_tenantId` is set only from `tenant_context()` / `confirm_tenant_context()` |
| Id-or-tenant mismatch leaks existence | **NO** | `loadIspStaffDetail` returns a not-found `PortalFailure` — "existence never leaks" |
| RPC signatures carry no tenant parameter | **YES** | all 7 report RPCs and all 6 expense RPCs derive tenant from the caller's membership |
| One client-supplied `tenant_id` write | **ACCEPTED** | `ticket_messages` insert sends `tenant_id` (`:3423`) — it is also the column default and is covered by the RESTRICTIVE `with check`; **no risk** |

---

## 4. Permission enforcement

| Layer | Mechanism | Location |
|---|---|---|
| Model | `AppRole.parse()` — single normalisation point; generic `admin` **cannot** become `super_admin` without a verified tenant | `user_context.dart` |
| Context | `UserContext.resolve()` — missing tenant/permission/feature ⇒ unresolved ⇒ denied | `user_context.dart` |
| Navigation | `RouteGuard.decide()` — role ∧ tenant ∧ (staff: permission) ∧ feature; `decideById` denies unknown ids; `GuardedModule` re-checks per module | `route_guard.dart` |
| Shell | renders only `allowedFor(context)`; empty ⇒ `AccessDeniedScreen(noSections)` | `admin_shell.dart` |
| Data | `_adminGuard(permission)` — rejects unresolved/denied/mismatched-user contexts **before any network call**, re-confirms the membership by RPC, and signs the session out if the confirmed role/reference differs | `supabase_portal_service.dart:359` |
| Platform data | `_platformReportGuard()` — super-admin-only, staff need `reports.view` | `supabase_portal_service.dart:~2900` |
| Backend | `can_manage(entity)`, `admin_role()`, `require_platform_permission()`, per-table policies | migrations `0001`, `0004`, `0005` |

Notable detail: for staff, `_adminGuard` performs a live `confirm_tenant_context` round-trip and compares `status`/`reference`/normalised `role` against the sign-in context. A **role change or tenant disable takes effect on the next guarded call**, and any `42501` from that call triggers an immediate `signOut()`. This closes the classic "stale cached permission in the app" hole.

**Finding SEC-02 (Low) — staff permission sets are re-checked client-side on every call, but admin (`isp_admin`) users bypass the permission branch by role.** This is intentional and mirrored by `can_manage()` server-side; noted only so future permission work does not assume client-side grants protect admins.

---

## 5. Authentication lifecycle

| Stage | Implementation | Assessment |
|---|---|---|
| Sign-in | `auth.signInWithPassword`, 20 s timeout, `response.session == null` ⇒ sign out; **any** exception ⇒ `signOut()` then rethrow | Correct — a half-established session is always destroyed |
| Post-sign-in verification | `_verify()` resolves role/tenant/permissions/features from `tenant_context()` | Correct |
| Cold start | `restore()` re-fetches branding and tenant, re-checks `tenant.available`, then checks `currentSession` | Correct — the cached tenant can never outlive a disabled ISP |
| Token refresh | `supabase_flutter` auto-refresh (library default, not disabled anywhere) | Correct |
| Cross-session invalidation | `onAuthStateChange` → `sessionChanges` → `_clear()` → `AppState` drops the customer and every cache | Correct |
| Sign-out | `auth.signOut(scope: SignOutScope.local)` after clearing all in-memory state | **See SEC-03** |
| In-flight results after logout | `_generation` counter on the service + `_generation` on `AppState`; every async result checks it | Correct — no late result can repopulate a signed-out UI |
| Unauthenticated / unresolved landing | `resolveLanding()` → `ContextUnresolvedScreen`; never a customer or admin shell | Correct |
| Invalid account status | `AdmissionPolicy` rejects `suspended|disabled|inactive|banned|blocked` | Correct |
| Password reset | `resetPasswordForEmail`; rejects non-email input; **no** reset for phone | Correct and honest |
| Failed-attempt lockout / MFA | Not configured in the app (Supabase Auth server-side settings, outside repo) | **Recommend enabling in the Supabase dashboard** |

**Finding SEC-03 (Low) — sign-out is local-only.** `SignOutScope.local` clears the device session but does not revoke the refresh token server-side; a stolen token would stay usable until natural expiry. This is the Supabase SDK default. Mitigation options: set a short refresh-token rotation/idle-timeout in the Supabase dashboard (server-side, no code change), or move to global scope where the backend supports it. Not a client bug.

**Finding SEC-04 (Medium) — no password re-entry gate for privileged actions.** Record payment, staff permission edits and customer status changes are authorised purely by the existing session. For a shared-device field tablet, consider step-up authentication before money movement.

---

## 6. Finance operation security

| Control | Status | Evidence |
|---|---|---|
| Payment is a single atomic server transaction | **YES** | one `rpc('record_tenant_payment', …)`; invoice and customer re-verified, amount re-validated **inside** the server transaction |
| Idempotency | **YES** | client-generated `p_idempotency_key` (16 random bytes, `isp_record_payment.dart:79`), **regenerated only on a logical new attempt** (`record_payment_screen.dart:46`); backend distinguishes `applied` / `idempotent_replay` / `idempotency_conflict` |
| Replay after "uncertain" outcome is safe | **YES** | the same key is reused on retry of the same logical attempt, so a double-tap cannot double-charge |
| Overpayment | Blocked | backend `amount_exceeds_due`; mapped to a typed result |
| Client-side money computation | **NONE** | all totals come from server envelopes; the client renders only |
| Raw backend errors on money paths | **NONE** | `_customerUncertainMessage` / `_staffUncertainMessage` safe copies |
| Expenses are never deleted | **YES** | `tenant_expense_void` only; "voided rows are excluded everywhere — they are not money" |
| Expense RPC-only access | **YES** | "the expense tables are revoked from the API roles" — no table fallback exists to drift into |
| Financial cache invalidation | **YES** | `invalidateFinancialState()` after every possibly-mutating result, including a replayed success |
| Ledger protection | **YES (backend)** | `prevent_ledger_mutation`, `protect_invoice_history`, `verify_payment` `FOR UPDATE` locking |

**No finance security defect was found.**

---

## 7. Data privacy

| Check | Result |
|---|---|
| `print` / `debugPrint` / `log` in `lib/` | **0 occurrences** — no accidental PII or token logging |
| Error messages exposed to users | Safe copy only (`PortalFailure.message`, "Please sign in again.", "You do not have permission…") |
| Stack traces / SQL / payloads surfaced | Never in mutation paths; `AsyncPanel` falls back to a generic message for unknown errors |
| Crash reporting / analytics SDK | None — no third-party data exfiltration surface |
| Local storage | `SharedPreferences` holds only `isp.public_tenant.v1` (tenant branding/reference JSON) — no tokens beyond the SDK's own encrypted store, no PII |
| Customer data in demo mode | Isolated in `lib/core/mock`; never used in the live flow |
| Network | TLS only (enforced by the `https://` gate + `sb_publishable_` prefix check) |
| Screenshot/backup exposure | No `FLAG_SECURE`, no `android:allowBackup="false"`, no backup rules — see SEC-05 |

**Finding SEC-05 (Low) — no Android hardening.** Consider: `android:allowBackup="false"` (or a `fullBackupContent`/`dataExtractionRules` config excluding auth storage), `FLAG_SECURE` on finance screens to block screenshots in the payments/record-payment flows, and a network-security config pinning policy if the threat model warrants it.

**Finding SEC-06 (Low) — no app-integrity protections.** No root/hardware-attestation check, no Play Integrity API. Acceptable for an MVP; recommended before large-scale rollout.

---

## 8. Release-engineering security

**Finding SEC-07 (High) — release builds are signed with the debug keystore.**
`android/app/build.gradle.kts:36`:

```kotlin
buildTypes {
    release {
        // TODO: Add your own signing config for the release build.
        signingConfig = signingConfigs.getByName("debug")
    }
}
```

An APK/AAB signed with the publicly-known debug key provides **no supply-chain integrity**: anyone can build a "release" that Android will accept as an upgrade to an existing debug-signed install. This is the single highest-severity security finding in the project and must be resolved before any distribution. Required: an upload keystore held outside the repo, injected via environment variables or an encrypted CI secret, with `key.properties` git-ignored.

**Finding SEC-08 (Medium) — no release build gate exists at all.** Only `flutter build apk --debug` was verified (exit 0). There is no release build, no `.aab`, no obfuscation (`--obfuscate --split-debug-info`), no R8/ProGuard rules, no CI.

---

## 9. Backend posture (read-only summary)

| Control | Status |
|---|---|
| RLS enabled on every business table | **Complete** (direct statements + 4 `DO` loops, each array literal verified) |
| Restrictive cross-cutting tenant policy | **Yes**, 17 tables |
| Tenant immutability triggers | **Yes**, 18 tables |
| Permissive admin policies constrained | `admin_read … using (public.admin_role() is not null)`, `admin_insert/update … can_manage(entity)`; `payments`/`bills`/`admin_users` excluded from generic insert/update and given dedicated column-grant + `payment_create`/`payment_update` policies |
| Customer self-policies | `customer_self`, `customer_bills`, `customer_payments`, `customer_tickets`, `customer_messages`, `customer_requests`, `customer_create_ticket`, `customer_create_request`, `customer_offers`, `customer_maintenance`, `customer_notifications`, `safe_customer_status` |
| Function exposure hygiene | `revoke all … from public,anon` on internals (`audit_change`, `touch_updated_at`, `check_payment_customer`, `prevent_tenant_move`, `current_tenant_id`, `tenant_context`); explicit `grant execute … to authenticated` per RPC |
| `SECURITY DEFINER` hygiene | All inspected definer functions use `set search_path=''` and re-derive tenant scope internally |
| Custom role | `isp_worker nologin nosuperuser nobypassrls` |
| Platform admin gate | `require_platform_admin` / `require_platform_permission` behind `platform_read` / `platform_mutate` |
| Secrets in SQL | `platform_sms_provider_secrets` / `tenant_sms_provider_secrets` tables have RLS enabled and a `sms_provider_secrets_guard` function |

**One structural observation (not a defect):** the newest migration `202610090002_tenant_finance.sql` and the untracked `202610090003_tenant_reports_overview.sql` are modified/untracked in the web working tree during this audit. Deployment state of those two files against the hosted project was **not** verified (no database access was attempted, per the audit rules). Any Flutter work that depends on `tenant_income_*` / `tenant_finance_*` / `tenant_expense_approve` / `tenant_reports_overview` must first confirm those functions exist **in the hosted project**, not only in the repo.

---

## 10. Findings register

| ID | Severity | Finding | Recommended action |
|---|---|---|---|
| SEC-07 | **High** | Release build signs with the debug keystore | Create an upload keystore, inject via env/CI secret, git-ignore `key.properties` |
| SEC-08 | **Medium** | No release build, `.aab`, obfuscation or CI gate | Add a release pipeline with `--obfuscate --split-debug-info` and a signed `.aab` |
| SEC-04 | **Medium** | No step-up authentication for money movement | Re-authenticate before `record_tenant_payment` / staff permission edits |
| SEC-01 | **Info** | Publishable key committed in `config/supabase.public.json` | Convert to an example file + git-ignore once VCS exists |
| SEC-02 | **Low** | Admin roles bypass the client-side permission branch | Document; rely on `can_manage()` (already correct) |
| SEC-03 | **Low** | Local-only sign-out (no server-side token revocation) | Configure refresh-token rotation / idle timeout in Supabase Auth |
| SEC-05 | **Low** | No `allowBackup`/`FLAG_SECURE`/network-security config | Add Android hardening before release |
| SEC-06 | **Low** | No Play Integrity / root detection | Evaluate before large rollout |
| — | **Info** | Two newest finance migrations not confirmed as deployed | Verify hosted state before building Flutter features on them |

## 11. Positive controls worth preserving

1. **Three independent fail-closed layers.** Do not remove `_adminGuard` "for performance" — it is the layer that catches a stale cached context.
2. **`UnconnectedPortalService` never fabricates a success.** Every unimplemented operation throws `ServiceUnavailable`. This is why the broken customer write paths show an honest error rather than lying.
3. **Generation counters** on both `AppState` and the service prevent late results from repopulating a signed-out UI.
4. **Idempotency keys are per logical attempt, not per tap.** Preserve this when touching the record-payment flow.
5. **Server aggregates every report.** The client never downloads production rows to compute a KPI.
6. **Zero logging in `lib/`.** Keep it that way; add a lint rule (`avoid_print`, `avoid_debug_print`) if logging is ever introduced.
