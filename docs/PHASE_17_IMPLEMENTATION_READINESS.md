# Phase 17 — Implementation Readiness

> Historical pre-implementation assessment. See [Phase 18 verification](PHASE_18_FINANCE_VERIFICATION.md) for the current audit, hosted limitations, the full income-save signature (including `p_description`) and the self-approval policy discrepancy.

**Project:** `D:\My Isp Project\APP ANdriod` (Flutter) + `D:\My Isp Project\web` (read-only backend reference)
**Date:** 2026-10-14
**Scope:** is the Flutter app ready to begin Phase 17 (tenant finance books: income, finance accounts, expense approval, true P&L), and what must be confirmed first?

---

## 1. Decision

**CONDITIONAL GO.**

The Flutter side is ready: toolchain green, tests green, release signing gated, no-logging enforced, clean Git history to build on.

The gate is **backend deployment certainty**, not code. Phase 17's feature set maps to **13 RPCs that exist in the migrations but are not yet called by Flutter**, and their *hosted* deployment state cannot be confirmed from this environment (§4). Two further migrations were actively changing in the web working tree during this phase (§5), so the contract is a moving target.

**Recommended start:** Phase 17 proper begins only after the backend owner confirms hosted deployment of migration `202610090002_tenant_finance.sql`. Safe preparatory work that depends on nothing unconfirmed is listed in §7.

---

## 2. What Phase 17 must build

From `FLUTTER_FEATURE_MATRIX.md` module N (`PARTIAL`) and the roadmap Phase 5:

| Feature | Backend RPC | Flutter status |
|---|---|---|
| Income list / create / edit / void | `tenant_income_list`, `tenant_income_save`, `tenant_income_void` | **not called** |
| Income categories | `tenant_income_categories`, `tenant_income_category_save` | **not called** |
| Finance accounts + settings | `tenant_finance_accounts`, `tenant_finance_account_save`, `tenant_finance_settings`, `tenant_finance_context` | **not called** |
| Expense approval workflow | `tenant_expense_approve` | **not called** |
| True P&L | `tenant_pnl_report` | **not called** (Flutter synthesises P&L from collection + expense reports) |
| Reports roll-up | `tenant_reports_overview` | **not called** |
| Paginated collection page | `tenant_collection_report_page` | **not called** |

Already working and needing no change: the six `tenant_expense_*` RPCs consumed by Phase 17-expenses (`list`, `report`, `categories`, `save`, `void`, `category_save`).

---

## 3. Verified RPC contract

Extracted directly from `web/supabase/migrations/` (read-only). Signatures are exact as defined; all are granted to `authenticated`.

### Finance & income — `202610090002_tenant_finance.sql`

```sql
tenant_finance_context()
tenant_finance_accounts(p_include_archived boolean default false)
tenant_finance_account_save(p_id uuid, p_name text, p_kind text, p_opening_cents bigint,
                            p_overdraft_cents bigint, p_active boolean)
tenant_finance_settings(p_approval_required boolean)

tenant_income_categories(p_include_archived boolean default false)
tenant_income_category_save(p_id uuid, p_name text, p_description text, p_active boolean)
tenant_income_list(p_from timestamptz, p_to timestamptz, p_category_id uuid, p_method text,
                   p_account_id uuid, p_status text default 'all', p_search text,
                   p_limit int default 20, p_offset int default 0)
tenant_income_save(p_id uuid, p_category_id uuid, p_amount_cents bigint, p_method text,
                   p_account_id uuid, p_received_at timestamptz, p_reference text, p_note text)
tenant_income_void(p_id uuid)

tenant_expense_approve(p_id uuid, p_decision text default 'approve', p_note text)
tenant_pnl_report(p_from timestamptz, p_to timestamptz, p_offset_minutes int default 0)
```

### Reports — `202610090003_tenant_reports_overview.sql`

```sql
tenant_reports_overview(p_from timestamptz, p_to timestamptz, p_as_of date,
                        p_offset_minutes int default 0)
tenant_collection_report_page(p_from timestamptz, p_to timestamptz, p_offset_minutes int,
                              p_limit int, p_offset int, p_search text,
                              p_sort text default 'created_at', p_dir text default 'desc')
```

### Permission gates inside these functions

| Gate | Seen on |
|---|---|
| `require_expenses('income.view' / 'income.create' / 'income.edit')` | income read/write |
| `require_expenses('expenses.view' / 'expenses.edit' / 'expenses.create')` | expense write |
| `require_expenses('expenses.approve')` | approval |
| `require_finance_admin(...)` | accounts + settings |
| `require_reports(...)` | report roll-ups |

**Contract notes for the implementer:**
* `tenant_expense_list` gained a `p_approval` parameter in `202610090002` that the **earlier** `202610080006`/`202610090001` signature lacks. Flutter currently calls it **without** `p_approval`, which still works (it defaults), but the Phase 17 approval UI will need it.
* Amounts are `bigint` **cents** — reuse the existing cents-based formatting already used by expenses.
* `p_offset_minutes` is the client's UTC offset for timezone-safe bucketing, matching the seven existing report RPCs.
* Finance tables are RPC-only (revoked from API roles); there is no table fallback to drift into.

---

## 4. BLOCKED — hosted deployment cannot be verified from here

**Blocker:** confirming these RPCs are actually deployed requires an authenticated Supabase session. None is available within safe read-only scope.

**Evidence gathered (no credential exposed, no connection made):**
* `.env.local` in the web repo declares only `NEXT_PUBLIC_SUPABASE_URL`, `NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY`, `DEV_ALLOWED_HOSTS` — **no service-role key** in either repository.
* The Flutter app holds only a `sb_publishable_` key, and its RPCs require `authenticated`.
* A QA accounts file exists in the web repo (27 lines) — **not read**, and using its credentials was not authorised in this phase.
* The Flutter app contains **no** service-role or secret key (verified by pattern scan).

**What would unblock it (owner decision required):**
1. Backend owner confirms in the Supabase SQL editor that the 13 functions exist (`select proname from pg_proc where pronamespace='public'::regnamespace and proname like 'tenant_income%'`), **or**
2. Authorise a read-only probe using a dedicated QA account, scoped to reads only.

**No migration was applied. No production data was read or written. The web repository was not modified.**

---

## 5. The backend contract is a moving target

The web repository's working tree changed **during this phase** by an unrelated concurrent process. HEAD moved from `c287d3a` to `1281351`, and `202610090003_tenant_reports_overview.sql` was modified at `00:48` on 2026-10-14 — while this audit ran. `202610090002_tenant_finance.sql` (84 KB, the largest migration) was likewise modified late.

**Consequence:** the contract in §3 is a snapshot of files that are still being edited. Re-verify the signatures at the moment Phase 17 development starts, not from this document alone.

---

## 6. Unverified live dependencies — full list

| Dependency | Migration | Hosted state | Risk if missing |
|---|---|---|---|
| `tenant_income_*` (5) | `202610090002` | **UNVERIFIED** | income books dead on arrival |
| `tenant_finance_*` (4) | `202610090002` | **UNVERIFIED** | accounts/settings dead |
| `tenant_expense_approve` | `202610090002` | **UNVERIFIED** | no approval workflow |
| `tenant_pnl_report` | `202610090002` | **UNVERIFIED** | P&L stays synthesised |
| `tenant_reports_overview` | `202610090003` | **UNVERIFIED** (file still changing) | no roll-up |
| `tenant_collection_report_page` | `202610090003` | **UNVERIFIED** (file still changing) | no pagination |
| `tenant_expense_list.p_approval` param | `202610090002` | **UNVERIFIED** | approval filter unusable |
| New permission keys (`income.*`, `expenses.approve`, finance admin) | `202610090002` | **UNVERIFIED** | `UserContext.permissions` won't carry them |

**The last row is easy to miss and important:** Phase 17 needs `income.view/create/edit`, `expenses.approve` and finance-admin permission keys to appear in the `tenant_context` permission payload. If the backend does not emit them, the Flutter route guard will fail closed — correctly, but the modules will be invisible. Confirm the permission catalogue **before** building the screens.

---

## 7. Safe work that can start now (depends on nothing unconfirmed)

1. **Model layer** — `IspIncome`, `IspIncomeCategory`, `IspFinanceAccount`, `IspPnlReport` envelopes mirroring `isp_expenses.dart`, with unit tests. Pure client code.
2. **`PortalService` contract methods** — declared against the signatures in §3, backed by `UnconnectedPortalService` fail-closed stubs, exactly as the expense stack does today.
3. **Income screens** — clone the proven `expenses_screen.dart` / `expense_form_screen.dart` / `expense_categories_screen.dart` pattern, including `IncomeMutationResult` typed outcomes.
4. **`AppState` caches** — `incomeRevision` + `_incomeQuery`/`_incomeFuture` following the existing per-module cache contract.
5. **Approval queue UI** — pending/expired/rejected states against `tenant_expense_approve`'s `{ok:false, code}` envelope convention.

All of this can be written and unit-tested against fakes, then wired once §4 clears.

---

## 8. Preconditions checklist before Phase 17 merges to a release branch

- [ ] Backend owner confirms the 13 RPCs are deployed (§4)
- [ ] Permission catalogue confirmed to emit the new keys (§6, last row)
- [ ] Re-read the finance migration signatures — the file was still changing (§5)
- [ ] `flutter analyze` = 0, `flutter test -j 3` ≥ 416, `dart format --set-exit-if-changed` = 0, `build apk --debug` = 0
- [ ] No `print`/`debugPrint` added (now analyzer-enforced)
- [ ] Approver cannot approve their own expense — verify server-side, do not trust the client
- [ ] Voided rows excluded from every total
- [ ] Release build still correctly BLOCKED without a keystore

---

## 9. Verdict

**GO for safe preparatory work. NO-GO for backend-dependent Phase 17 implementation until §4 clears.**

The Flutter project is a sound place to build: 416 tests green, analyzer clean, formatting deterministic, release signing fails closed, no-logging enforced, five-role authorization untouched, and a clean five-commit Git history. What it cannot do from this environment is prove the backend half of Phase 17 exists — and that must not be assumed.
