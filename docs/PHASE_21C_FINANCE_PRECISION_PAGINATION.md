# Phase 21C: Finance precision and income pagination

Date: 2026-10-16. Local monetary guards corrected. Income pagination requires the backend correction to be applied and verified under separate authorization. **All hosted compatibility and deployment evidence is BLOCKED / UNVERIFIED. No hosted request was made.**

## 1. Baseline and preserved work

Flutter branch main, HEAD `0b56a1943823af0ad5a8d7ff9d3d116f68baa90d`. Recent commits remain 0b56a19/c2576e1/aff68aa. The working tree already contained Phase 18–21B changes: expense/report models, services/cache, expense/report screens, Phase 17 tests/readiness documentation, .gitignore, collection screen, contract fixture, reports, staging examples and utilities. These were preserved; no reset, stash, clean, revert, commit or push occurred. Read the Phase 18–21B reports and setup runbook; earlier QA was treated as historical.

Web HEAD remains `0d0337c2c4bf8e8baaf97aacc8791f310b6375f5`. This agent used only read commands there. A later status inspection discovered modified `src/features/finance-actions.ts`, `tests/tenant-finance.test.mjs`, and new `src/lib/finance-money.ts`, `tests/finance-money.test.mjs`, `supabase/migrations/202610160001_finance_precision_pagination.sql`. Their author/timing is not established by this audit; they were not written, reset or reverted here. Do not describe the Web working tree as clean or attribute these changes to this task.

## 2. Root causes and pre-fix reproduction

[Pre-fix defect matrix](PHASE_21C_PREFIX_DEFECTS.md) records reproductions. Finance drafts multiplied num values by 100 and called round(), contrary to their exact-conversion comments. Forms parsed raw text to num, accepting scientific notation and losing fractional lexical precision; account parsing could fall back to zero. Income/expense/account validators accepted 99,999,999,999,999 cents even though numeric(12,2) only stores 999,999,999,999 cents.

Payment already had the correct maximum but also multiplied/rounded doubles. Rejecting inexact inputs there required retaining raw text and doing remaining-due subtraction in integer cents, not rejecting binary residue from `0.3 - 0.1`.

Historical tenant_income_list orders by received_at DESC, created_at DESC in both its inner page query and JSON aggregation. Equal timestamp pairs are not a total ordering, so offset page membership can change. The API has no p_sort/p_dir parameter. Client sorting of individual pages cannot repair which rows the server selected.

## 3. Precision compatibility matrix

| Input/path | Previous behavior | Corrected Flutter representation | Authoritative storage/RPC |
|---|---|---|---|
| Income/expense amount | num parse, round to cents, oversized max | Raw decimal text → exact integer cents; positive only | bigint p_amount_cents → numeric(12,2) |
| Account opening | num parse/default, round, oversized signed max | Exact signed cents; empty optional field = existing zero default | bigint p_opening_cents; numeric(12,2) balance/ledger |
| Account overdraft | num parse/default, round, oversized max | Exact nonnegative cents; empty optional field = existing zero default | bigint p_overdraft_cents; numeric(12,2) overdraft_limit |
| Record payment | num parse/round, correct max | Raw decimal text → exact positive cents; invoice due subtraction in cents | bigint p_amount_cents; numeric(12,2) payment/bill |
| Legacy numeric draft callers | Binary multiplication/round | Parse finite number's decimal toString; reject unrepresentable scale/range | Same integer JSON parameter names |
| Read models/report displays | num fields and some tolerant parsers | Existing response shape/display APIs preserved | Backend aggregates remain authoritative |

`MoneyInput` parses ASCII digits, optional leading minus only on signed paths, and at most two fractional digits. Outer whitespace is trimmed; no currency symbols, commas, plus signs, exponent, NaN, Infinity, dangling decimal point or missing whole-number digit. Excess fractional digits are rejected even when zero. `0.1` becomes exactly 10 cents by digit padding, not rounding. Text-to-cents uses BigInt before range checking, avoiding parse/multiplication overflow; bounded output is an ordinary Dart int and JSON integer safely below 2^53.

## 4. Effective enforced limits and source evidence

- Positive income/expense/payment: **0.01 through 9,999,999,999.99**, or **1 through 999,999,999,999 cents**.
- Overdraft: **0 through 9,999,999,999.99**.
- Opening: **-9,999,999,999.99 through +9,999,999,999.99**, with negative opening additionally constrained by the authorized overdraft. Existing accounts still ignore opening input.

Evidence in Web `202610090002_tenant_finance.sql`: balance/overdraft lines 84/86, ledger amount/balance_after 107/108, income amount 149; historical oversized RPC checks 482/489–490/784/1033. `202610090001_tenant_expenses.sql` declares expense amount numeric(12,2). Payment `202610070016_record_tenant_payment.sql` line 65 already limits bigint cents to 999999999999; division by 100 uses numeric at line 73. PostgreSQL precision 12 includes two fractional digits, leaving ten whole digits. No storage capacity or business authorization was widened.

The newly discovered untracked `202610160001_finance_precision_pagination.sql` limits account/income/expense inputs to 999999999999 cents and adds income/expense ID tie-breakers. Read-only inspection found it compatible with the chosen Flutter limit. It is local source, not evidence of an applied migration. The original 13 argument signatures remain unchanged; original contract fixtures were not rewritten to conceal source drift.

## 5. Validation and serialization decisions

Existing numeric constructors remain source-compatible. Optional amountText/openingText/overdraftText carry original form text through sanitized() and are authoritative for cents when supplied. Invalid supplied text never falls back to a numeric value. A legacy num caller has already lost its original lexical spelling; the validator can reject nonfinite values, excess scale and arithmetic residue in toString, but cannot reconstruct digits lost before construction. All affected forms supply raw text.

Income/expense/account services already serialize normalized integer cents; payment service now uses request.amountCents and request.amountError, preserving raw text through normalization. No amountText field is sent to SQL. All 13 finance RPC names/parameter sets, UTC handling, tenant gates and permission checks are unchanged.

Payment form compares exact total cents minus paid cents to requested cents; malformed invoice money blocks submission instead of becoming a zero balance. Existing idempotency-key handling, remaining-due server lock, positive-only rule and duplicate collection protections remain unchanged. Existing zero/negative error wording was preserved; precision/overflow errors explain the limit and scale.

No submitted value is rounded, truncated or clamped. Response formatting may still format existing DB values for display; it does not determine submitted cents. New input checks do not guarantee that an otherwise valid posting fits an account's *resulting* balance. Cumulative balance overflow, overdraft and concurrent updates must still be checked transactionally by the backend; no stale client balance check substitutes for that.

## 6. Income order and backend proposal

[Non-executed proposal](proposals/phase21c_income_order.sql) copies the historical tenant_income_list body with only CREATE OR REPLACE and these two changes:

```sql
-- Inner page selection, BEFORE LIMIT/OFFSET:
order by i.received_at desc, i.created_at desc, i.id desc
-- Outer JSON aggregation, preserving the same page order:
jsonb_agg(x order by x.received_at desc, x.created_at desc, x.id desc)
```

ID is the existing unique primary key and is not edited by the income API. Signatures, filters, search, tenant predicates, permission helper, response fields and page caps remain intact. No new client sort parameter or per-page sorting was introduced. First/next/previous pages retain the server's row order. The externally discovered Web migration already contains matching clauses; reconcile that existing work before creating any additional migration. Do not apply the Flutter proposal blindly or duplicate it.

The synthetic tests model the proposed order over identical timestamp groups and check disjoint fixed-snapshot pages, previous-page replay, filter/search parameters and changed-search offset zero. They also assert that the proposal differs from the historical function only in the stated edits. These are **proposal/client tests**, not execution of PostgreSQL or proof of current hosted stability.

Even a unique tie-breaker only stabilizes ordering for a fixed dataset. Concurrent inserts, deletes or updates that change sort position can shift offset pages and cause repeated/missed rows. Snapshot/keyset pagination would require an explicit future API design; neither is claimed here.

## 7. Changed files and tests

Phase 21C source changes:

- `lib/core/models/money_input.dart`: exact decimal parser, canonical formatter, shared bounds/errors.
- `isp_expenses.dart`, `isp_finance.dart`: raw input preservation and contract-safe cents/limits.
- `isp_record_payment.dart`: exact payment conversion and raw request cents/validation.
- `lib/core/services/supabase_portal_service.dart`: payment validation/serialization uses exact request cents.
- Expense form, income form, finance accounts form, record payment form: exact raw-text validation; payment balance arithmetic.
- `test/phase17_finance_test.dart`: replaces the incorrect historical upper-bound expectation with storage boundary assertions; preserves remaining tests.
- `test/phase21c_money_test.dart`: decimal bounds/scale, forbidden syntax, negative/zero rules, exact round trips, arithmetic residue/overflow, account overdraft, raw payment/finance serialization and expense/income form rejection.
- `test/phase21c_income_pagination_test.dart`: proposal scope, timestamp ties and client navigation/filter order preservation.
- This report, pre-fix matrix and non-executed SQL proposal.

No migration, deployment, dependency manifest, lockfile, authorization policy or approved finance layout was changed. Existing Phase 18–21B work remains present.

## 8. QA results

| Command/check | Exit | Final result |
|---|---:|---|
| `dart format --output=none --set-exit-if-changed` on changed/new Dart files | 0 | 21 files, 0 changes |
| `flutter analyze --no-pub` | 0 | No issues; 20.4 seconds |
| `flutter test --no-pub -j 3 --reporter expanded` | 0 | **506 passed, 2 skipped, 0 failed**; 2:05 |
| `flutter test --no-pub test/phase21c_money_test.dart test/phase21c_income_pagination_test.dart test/phase17_finance_test.dart test/phase18_finance_contract_test.dart test/phase19_finance_test.dart test/record_payment_test.dart --reporter expanded` | 0 | **140 passed, 0 skipped/failed**; 25 seconds; subset of full suite |
| `node --test tools/phase20_preflight.test.mjs tools/phase21b_finance_runner.test.mjs` | 0 | **46 passed, 0 skipped/failed**, mocked transport only |
| Latest local SQL signature comparison | 0 | 13 signatures unchanged across 29 observed migration files; no SQL execution |
| `flutter build apk --debug --no-pub` | 0 | APK built; assembleDebug 31.2 seconds |
| `git diff --check` | 0 | No whitespace errors |

The 22 added tests account for the increase from 484 to 506. Logs: `phase21c-analyze-final.log`, `phase21c-tests-final.log`, `phase21c-focused-final.log`, `phase21c-runner-tests.log`, `phase21c-build-final.log`. Initial runs are retained in `phase21c-targeted.log`, `phase21c-tests.log` and `phase21c-analyze.log` for the corrected failures described below.

APK: `build/app/outputs/flutter-apk/app-debug.apk`. SHA-256: `77dc93af7d97fdd25aecffc55947960e91e33b17ae124ac98c76e8873a837f34`.

Used --no-pub for Flutter checks to avoid dependency resolution/installation. No new dependency was installed or requested. Staging runner tests were mocks only; no runner live mode, hosted tests, SQL tools, login or deployment script was executed. The two existing opt-in hosted tests contain writes and remained skipped.

Intermediate failures were corrected transparently: initial focused tests caught changed zero/negative validation wording; existing wording was restored. Analyzer found two missing brace style violations after that edit; fixed. A new paging HTTP mock omitted response.request, causing a PostgREST parsing error; the mock was corrected. No security assertion was removed to make tests pass. A Python editing attempt could not run because Python was unavailable; equivalent local Node editing was used, with no installation.

## 9. Security and financial policy

Existing negative tests for platform/customer roles, missing staff grants, wrong tenant confirmation, disabled features and logout races remain in the passing finance suites. Posted expense locks and concurrent already_posted refusal remain unchanged. Income void locks, account ownership, approval permission and SQL-authorized self-approval rules remain unchanged. Payment idempotency/authorization tests were included in focused QA.

Ledger locking, append-only constraints, reversals and account-overdraft enforcement were reviewed as existing backend behavior, not exercised against a database. No production or staging Supabase request, financial transaction, credential inspection, signing, publish or Git push occurred.

## 10. Remaining backend-dependent work

Client monetary guard: locally corrected. Historical SQL oversized validation and nondeterministic ordering: correction exists as a non-executed proposal and newly discovered external Web migration, but deployment and runtime behavior are **BLOCKED / UNVERIFIED**. Do not claim that hosted pagination or financial overflow behavior is fixed.

Backend owner must review the existing untracked migration, verify all definitions/ACLs/signatures and transactional overflow behavior, then obtain separate migration authorization for an explicitly approved isolated staging project. Preserve the unrelated Web edits. No Web modification or migration execution is authorized by Phase 21C.

## 11. Hosted gates

| Gate | Result |
|---|---|
| Exact local amount input/serialization and regression checks | PASS after final QA |
| Local proposal and mocked fixed-snapshot page ordering | PASS; not hosted proof |
| Deployed SQL precision/order correction | BLOCKED / UNVERIFIED |
| Hosted 13-RPC contracts, tenant RLS, real role behavior | BLOCKED / UNVERIFIED |
| Real financial posting/concurrency/idempotency and signed release | UNVERIFIED; outside scope |

## 12. Phase 22 recommendation

Confirm an isolated approved staging project, read-only catalog access, existing five-role/two-tenant QA sessions and reviewed synthetic fixtures. Reconcile the external Web migration with this proposal and obtain separate approval for any backend edits, migration execution, fixture creation or financial test writes. First verify deployed signatures/grants/read-only bodies and tenant isolation; then verify identical-timestamp page behavior and monetary boundaries using approved methods. Offset-concurrency limits must remain explicit. No production fallback, automatic deployment or release-ready claim is justified by local tests.
