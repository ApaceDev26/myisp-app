# My ISP — Next Phase Plan (Phase 0 + Phase 1A/1B)

**What this document is:** the single recommended next development increment, scoped so it can be started immediately and finished within ~2 weeks. It is the actionable tip of `FLUTTER_REMAINING_WORK_ROADMAP.md`.

**Why this and not something else:** the audit found the app is *already excellent* at the ISP-operations slice and *already excellent* at security, but it ships **live screens whose every submit fails**, and it has **no version control and no release signing**. Fixing those two things converts the project from "impressive prototype" to "dependable tool" without touching anything that already works.

---

## Recommended increment: **"Make it trustworthy"**

Two tracks, sequenced. Track A is a half-day enabler; Track B is the real work.

### Track A — Phase 0: Foundation (≈ 0.5 day)

| # | Task | Done when |
|---|---|---|
| A1 | `git init` + `.gitignore` covering `build/`, `.dart_tool/`, `android/.gradle/`, `artifacts/audit/` | `git log` shows an initial commit of the current tree |
| A2 | One review-only `dart format lib test` commit | `dart format --output=none --set-exit-if-changed lib test` exits **0** |
| A3 | Add `avoid_print` / `avoid_debug_print` lints | `flutter analyze` still exits **0** |
| A4 | `flutter pub upgrade` within constraints (13 packages, incl. `supabase_flutter 2.18.3`) | `flutter test` still exits **0** at ≥ 416 passed |
| A5 | Document that release signing is a Phase 8 blocker | noted in `README.md` |

> Deliberately **not** in this increment: keystore creation and CI. Those need a decision about where the signing secret lives, and they belong in a release-focused change, not mixed with feature work.

### Track B — Phase 1A/1B: "No more dead buttons" (≈ 1.5–2 weeks)

Ordered by user-visible value.

| # | Item | Scope | Depends on |
|---|---|---|---|
| B1 | **`changePassword`** via `client.auth.updateUser` | 1 service method + wire the existing form + 3 tests | none — pure Supabase Auth |
| B2 | **`updateProfile`** | decide self-editable column set, implement against `update_tenant_customer` (or a narrow RPC), wire `ProfileSettingsScreen` + 6 tests | backend column/RLS confirmation |
| B3 | **`requestConnection`** | wire `NewConnectionScreen` → `new_connection_requests` insert (RLS policy exists) + 4 tests | none |
| B4 | **Honest capability states** | replace guaranteed-fail affordances (Usage, Referral, Equipment, Notification prefs, Account deletion, Attachment, Connection history) with informative disabled states; refresh `endpoints.dart::unavailable` | none |
| B5 | **Tenant Profile & Settings screens** (replace 2 placeholders) | 2 screens, `save_isp_profile` + `branding_read`/`branding_save`, ~15 tests | confirm those RPCs are **deployed** on the hosted project |
| B6 | **Tenant Packages screen** (replace 1 placeholder) | package list/form/archive, `loadIspPackages` extension, ~15 tests | decide CRUD-vs-RPC for package writes |
| B7 | **Remove or redesign `requestPayment`** | product decision: drop the CTA, or design the gateway integration | product owner |

**Explicitly deferred:** `documentUrl` (needs a new backend function), `claimOffer` (backend has no claim action), the Super Admin workspace (Phase 3), invoice generation (Phase 4), finance books (Phase 5).

---

## Reuse map for this increment

| Building block | Reuse for |
|---|---|
| `CustomerMutationResult` + its failure mapper in `supabase_portal_service.dart` | B2 — same envelope shape for profile edits |
| `_adminGuard` / customer-context verification | B2, B3, B5, B6 |
| `RemoteActionButton` + `Form` validators | B1–B3 form submits |
| `staff_list_screen.dart` / `staff_form_screen.dart` CRUD pattern | B5, B6 list+form screens |
| `AppState` cache + `customerRevision` invalidation | B2 (profile edits can change customer rows) |
| `ModuleScaffold` + `ShellScope` single header | B5, B6 |
| `phase15_test.dart` as the test template | all of B1–B6 |

## Backend dependencies to confirm **before** starting B5/B6

These exist in `web/supabase/migrations/` but their **hosted** deployment state was not verifiable during a read-only audit:

* `save_isp_profile(jsonb)` — `202610030009`
* `branding_read(uuid)`, `branding_save(uuid,jsonb,boolean)` — `202610020006`
* `packages` write path (`admin_insert`/`admin_update` + `can_manage('packages')`) or a dedicated RPC

Ask the backend owner to confirm, or run `select proname from pg_proc where pronamespace = 'public'::regnamespace` against the project's SQL editor.

---

## Security risks introduced by this increment

| Risk | Mitigation |
|---|---|
| Customer self-editing fields they should not (e.g. `status`, `tenant_id`, `user_id`) | Constrain in RLS / the RPC, never in the form. Verify with an integration test |
| Password change on a stolen session | Reuse the existing session; Phase 2 adds step-up auth. Not made worse by this increment |
| Package price edits silently rewriting history | Backend `protect_invoice_history` exists — confirm coverage before B6 |
| New connection requests leaking other customers' requests | RLS `customer_create_request` + `customer_requests` policies already scope reads to `own_customer` |

Nothing in this increment weakens `_adminGuard`, `RouteGuard` or the fail-closed `UnconnectedPortalService`.

---

## Acceptance criteria for the increment

1. `git log` exists with a readable history; the tree is clean after each commit.
2. `dart format --set-exit-if-changed lib test` = **0**.
3. `flutter analyze` = **0**.
4. `flutter test` = **0** with **≥ 460 passed** (416 today + ≥ 44 new) and the same 2 environment skips.
5. `flutter build apk --debug` = **0**.
6. `tenant.settings`, `tenant.profile`, `tenant.packages` no longer render `ModulePlaceholderScreen` — placeholder count drops from **11 → 8**.
7. No customer-facing screen offers an action that returns `ServiceUnavailable` for a capability the backend actually hosts.
8. `endpoints.dart::unavailable` matches reality.

## Required tests for the increment

| New file | Tests | Covers |
|---|---:|---|
| `test/profile_settings_test.dart` | ~8 | profile edit success / 42501 / malformed envelope / cache invalidation |
| `test/password_change_test.dart` | ~5 | weak password, auth error, success |
| `test/new_connection_test.dart` | ~6 | validation, submit, duplicate, error state |
| `test/tenant_settings_test.dart` | ~10 | profile save, branding read/save, permission denial |
| `test/packages_module_test.dart` | ~15 | list, create, edit, archive, picker refresh, permission denial |
| `test/capability_states_test.dart` | ~5 | every retired affordance renders its honest state |

Existing suites must stay green untouched — **no test is to be deleted, skipped or weakened**.

---

## Suggested commit sequence (each green on its own)

1. `chore: init version control for the Flutter app`
2. `style: apply dart format to lib and test`
3. `chore: add avoid_print/avoid_debug_print lints`
4. `chore: refresh dependencies within constraints`
5. `feat(account): implement changePassword via Supabase Auth`
6. `feat(account): implement profile update`
7. `feat(requests): wire new-connection intake`
8. `fix(portal): replace guaranteed-fail affordances with honest capability states`
9. `feat(settings): tenant profile and settings screens`
10. `feat(packages): tenant package catalogue`
11. `docs: refresh EndpointDefinitions unavailable map`

---

## What "done" looks like to a user

> An ISP owner opens the app, lands on a live dashboard, creates a customer, generates nothing they cannot explain, records a payment, edits their own profile and password, manages packages and settings — and **nothing they tap fails with "your ISP has not connected this service yet"** unless the backend genuinely does not support it, in which case the app says so up front instead of after the tap.
