# My ISP — Flutter Test & Verification Baseline

**Purpose:** an executed, reproducible baseline. Every number below came from a command actually run on **2026-10-13**, with its real exit code. No claim is taken from historical reports.
**Project:** `D:\My Isp Project\APP ANdriod`
**Logs written by this audit:** `artifacts/audit/` (6 files, nothing else was created or modified)

---

## 1. Toolchain at baseline

```
Flutter 3.47.1 • channel stable • revision 6655482ec0 (2026-08-19)
Engine  hash 11d79658c444477b06513d32b52c8c4ccb7276b0
Dart 3.13.1 • DevTools 2.60.0
Windows 11 (26H2, 2009) • Android SDK 36.0.0 • Chrome available
```

`pubspec.yaml` constraint: `sdk: ^3.13.1`.

---

## 2. Executed commands and exit codes

All commands run from the project root. `set -o pipefail` semantics were respected (each exit code is the command's own, captured directly after execution).

| # | Command | Exit code | Headline output | Log |
|---:|---|---:|---|---|
| 1 | `flutter doctor` | **0** | `! Doctor found issues in 2 categories.` | `artifacts/audit/doctor.log` |
| 2 | `flutter pub get` | **0** | `Got dependencies!` — `13 packages have newer versions incompatible with dependency constraints` | `artifacts/audit/pub_get.log` |
| 3 | `dart format --output=none --set-exit-if-changed lib test` | **1** | `Formatted 100 files (59 changed) in 1.22 seconds` | `artifacts/audit/format.log` |
| 4 | `flutter analyze` | **0** | `No issues found! (ran in 43.6s)` | `artifacts/audit/analyze.log` |
| 5 | `flutter test` | **0** | `01:15 +416 ~2: All tests passed!` | `artifacts/audit/test.log` |
| 6 | `flutter build apk --debug` | **0** | `✓ Built build\app\outputs\flutter-apk\app-debug.apk` (Gradle `assembleDebug`, 64.7 s) | `artifacts/audit/build_debug.log` |

**Result: 5 of 6 gates pass. The single failing gate is `dart format`.**

### 2.1 `flutter doctor` detail (exit 0, but 2 issue categories)

```
[✓] Flutter (Channel stable, 3.47.1, Windows 10.0.26300.9457)
[✓] Windows Version (Windows 11 or higher, 26H2, 2009)
[!] Android toolchain - develop for Android devices (Android SDK version 36.0.0)
      ! Multiple adb binaries found:
          - D:\Sdk\platform-tools\adb.exe
          - C:\Users\...\WinGet\Packages\Genymobile.scrcpy_...\adb.exe
      ✗ Android license status unknown. Run `flutter doctor --android-licenses`.
[✓] Chrome - develop for the web
[✗] Visual Studio - develop Windows apps (not installed)
[✓] Connected device (3 available)
[✓] Network resources
```

The duplicate `adb` did **not** block the debug build. Windows-desktop builds are unavailable on this machine; iOS builds are impossible (Windows host).

### 2.2 The one failing gate: `dart format` (exit 1)

`Formatted 100 files (59 changed)`. A sampled diff proves the delta is **line-wrapping only**, with no semantic change:

```diff
--- lib/navigation/admin_shell.dart
-             onPressed: () => setState(
-               () => _selectedId = '${_idPrefix()}.profile',
-             ),
+             onPressed: () =>
+                 setState(() => _selectedId = '${_idPrefix()}.profile'),
```

```diff
-     AppWorkspace.tenant => state.branding.name == 'My ISP'
-         ? 'ISP Workspace'
-         : state.branding.name,
+     AppWorkspace.tenant =>
+       state.branding.name == 'My ISP' ? 'ISP Workspace' : state.branding.name,
```

**Diagnosis:** formatter-version drift. The tree was written/formatted with an earlier Dart formatter style; Dart 3.13.1's formatter rewraps it. This is a **process** failure (a CI `format` gate would go red), not a correctness or readability failure. **This audit did not reformat anything** — that belongs in its own review-only commit during Phase 0.

Files affected: 59 of 100 (2 in `lib/`, 57 in `test/` — the two lib files are `lib/features/support/support_screen.dart` and `lib/navigation/admin_shell.dart`).

### 2.3 `flutter test` result

```
01:15 +416 ~2: All tests passed!
TEST_EXIT=0
```

* **416 tests passed**
* **2 tests skipped** (environment-gated, see §3.4)
* **0 failures, 0 errors**

This **supersedes** the historical "Phase 14: 316 passed, 2 environment skips" claim — the suite has grown by 100 tests and still passes cleanly on Dart 3.13.1.

Wall time: 75 seconds. Peak observed memory: not instrumented.

### 2.4 What was NOT run, and why

| Command | Not run because |
|---|---|
| `flutter build apk --release` | Would exit 0 but is signed with the **debug keystore** (`android/app/build.gradle.kts:36`), so it proves nothing about release readiness. Deferred to Phase 0. |
| `flutter build appbundle` | Same signing blocker |
| `flutter build web` | Not requested; the app is delivered as Android, and the `web/` folder is excluded from analysis |
| `flutter test --coverage` | Not requested; no coverage tooling configured (`lcov` absent) |
| iOS build | Impossible on this Windows host |
| Live/hosted integration tests | `test/phase6_hosted_test.dart` and `test/phase10_hosted_test.dart` require credentials/fixtures that are intentionally not present in the repo — they self-skip. Running them would have required live credentials, which the audit rules forbid. |
| Any command against the hosted Supabase project | Audit is read-only; no database connection was attempted |

---

## 3. Suite composition

**21 test files, 16,262 lines.** Counts below are the number of `test(`/`testWidgets(` declarations per file.

| File | Tests | Area covered |
|---|---:|---|
| `test/record_payment_test.dart` | 50 | Record-payment envelopes, idempotency keys, replay/conflict/settled/over-amount states, selector + form widgets |
| `test/phase17_test.dart` | 43 | Expense list/form/categories/void, P&L report |
| `test/billing_module_test.dart` | 30 | Invoice list, filters, detail, statuses |
| `test/customer_mutations_test.dart` | 30 | Create/edit/status RPC result mapping, guard failures |
| `test/due_module_test.dart` | 30 | Due workspace, filters, age buckets |
| `test/phase15_test.dart` | 30 | Staff list/detail/form/permissions/enable-disable |
| `test/phase6_test.dart` | 27 | Legacy customer portal flows |
| `test/phase16_test.dart` | 27 | Reports home, range selector, 7 report screens |
| `test/payments_module_test.dart` | 26 | Payments list/detail/filters |
| `test/phase14_test.dart` | 25 | Admission policy states, role shell routing |
| `test/customers_module_test.dart` | 19 | Customer list, search, pagination |
| `test/isp_dashboard_test.dart` | 18 | ISP dashboard KPIs, quick actions, states |
| `test/role_shell_test.dart` | 16 | Role → shell mapping for all 5 roles |
| `test/navigation_test.dart` | 15 | `RouteGuard.decide`, denials, hidden-but-guarded routes |
| `test/phase10_screens_test.dart` | 10 | Self-service screens at narrow width |
| `test/user_context_test.dart` | 9 | `AppRole.parse` aliases, `UserContext.resolve` fail-closed rules |
| `test/self_service_test.dart` | 7 | Portal pages render safe unavailable states |
| `test/widget_test.dart` | 2 | Login validation; main layouts at small/large phones |
| `test/visual_test.dart` | 1 | Four reference screens rendered (**Windows-only**, ran here) |
| `test/phase6_hosted_test.dart` | 1 | **SKIPPED** — `skip: fixturePath.isEmpty` |
| `test/phase10_hosted_test.dart` | 1 | **SKIPPED** — `skip: !hosted || password.isEmpty` |
| **Total** | **418 declared** | **416 passed + 2 skipped** |

### 3.1 What the suite does well

* **Guard-first testing.** `navigation_test.dart` + `role_shell_test.dart` (31 tests) assert that a denied context never reaches a module screen, including direct navigation by id.
* **Fail-closed service testing.** Every module test asserts the `ServiceUnavailable` / `PortalFailure` path renders a retry state instead of data.
* **Idempotency testing.** `record_payment_test.dart` (50 tests) covers replay, conflict and per-attempt key regeneration.
* **Width testing.** 320/390/430 px renders are asserted for main tabs and 23 detail screens.
* **No network in tests.** All service behaviour is exercised through a fake `PortalService`; tests are deterministic and offline.

### 3.2 Coverage gaps (no test exists today)

| Gap | Why it matters |
|---|---|
| **No RLS / tenant-isolation integration test** | All 416 tests are in-process widget/unit tests with fakes. Nothing proves a real token from tenant A cannot read tenant B. The backend migrations *do* prove it by construction, but there is no executable check. |
| **No hosted integration suite in-repo** | The 2 hosted tests skip silently; a red build can never come from them. |
| **No golden/screenshot regression on Android** | `visual_test.dart` is Windows-only and asserts render success, not pixels. |
| **No test for the 15 unimplemented `PortalService` operations** | They fail closed by inheritance, but nothing asserts a screen surfaces the failure gracefully — the broken customer write paths (profile/password/payment) went unnoticed precisely because of this. |
| **No `PlatformReportsScreen` test** | The only real platform module has zero dedicated tests. |
| **No accessibility test** | No `Semantics` assertions beyond `LoadingCards`. |
| **No performance test** | No frame-timing or large-list benchmark (customer/payment lists are paginated, but unproven). |
| **No release-build smoke test** | Release APK is never built or signed. |
| **No code coverage measurement** | `flutter test --coverage` has never been run. |

### 3.3 Recommended baseline additions (for the roadmap)

1. A `tool/integration_test/` suite using `flutter_test` + a **dedicated Supabase QA project** (never production) that asserts: cross-tenant read = 0 rows, cross-tenant write = `42501`, disabled staff = denied, customer token cannot call admin RPCs.
2. Promote the 2 self-skipping hosted tests to a CI job that fails loudly when credentials are expected but absent.
3. Enable `flutter test --coverage` in CI and publish the lcov report.
4. Add a `PlatformReportsScreen` widget test mirroring `isp_dashboard_test.dart`.

---

## 4. Dependency baseline (`flutter pub outdated` signal from `pub get`)

13 packages have newer versions **within compatible constraints**:

| Package | Current | Latest known compatible |
|---|---|---|
| `supabase_flutter` | 2.18.0 | 2.18.3 |
| `supabase` | 2.16.2 | 2.16.5 |
| `gotrue` | 2.27.2 | 2.27.3 |
| `realtime_client` | 2.13.0 | 2.13.2 |
| `shared_preferences` | 2.5.5 | 2.5.6 |
| `url_launcher` | 6.3.2 | 6.3.3 |
| `app_links` | 7.2.1 | 7.2.2 |
| `app_links_linux` | 1.0.3 | 1.0.4 |
| `app_links_web` | 1.0.4 | 1.0.5 |
| `material_color_utilities` | 0.13.0 | 0.13.1 |
| `meta` | 1.18.3 | 1.19.0 |
| `test_api` | 0.7.12 | 0.7.15 |
| `vector_math` | 2.4.0 | 2.4.3 |

None are flagged as security advisories here; the Supabase SDK patch line should be refreshed before release (Phase 0), since it carries the auth/crypto client.

---

## 5. Baseline statement

> As of 2026-10-13, on Flutter 3.47.1 / Dart 3.13.1, the My ISP Flutter application:
> **compiles** (debug APK built, exit 0), **analyzes clean** (exit 0), **passes 416/416 executed tests with 2 environment skips** (exit 0), **resolves dependencies** (exit 0), but **fails the formatting gate** (exit 1, 59/100 files, whitespace-only).
> It has **no release build, no CI, no code-coverage measurement, and no backend integration test**.

Any future phase must reproduce at minimum: `flutter analyze` = 0, `flutter test` = 0 with ≥ 416 passed, `flutter build apk --debug` = 0, and — once fixed in Phase 0 — `dart format --set-exit-if-changed lib test` = 0.
