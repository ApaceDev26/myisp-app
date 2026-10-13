# Phase 0 — Test Results

**Project:** `D:\My Isp Project\APP ANdriod`
**Date:** 2026-10-14
**Host:** Windows 11 26H2 · ~16 GB RAM · 8 cores · Flutter 3.47.1 stable · Dart 3.13.1

Every number below came from a command executed during Phase 0, with its real exit code. Nothing is inferred from a previous run.

---

## 1. Final validation — 6/6 gates GREEN

| # | Command | Exit | Result |
|---:|---|---:|---|
| 1 | `flutter doctor -v` | **0** | 7 sections; 2 issue categories (see §3) |
| 2 | `flutter pub get` | **0** | `Got dependencies!` |
| 3 | `dart format --output=none --set-exit-if-changed lib test` | **0** | `Formatted 100 files (0 changed) in 1.06 seconds` |
| 4 | `flutter analyze` | **0** | `No issues found! (ran in 5.9s)` |
| 5 | `flutter test -j 3` | **0** | `00:53 +416 ~2: All tests passed!` |
| 6 | `flutter build apk --debug` | **0** | `✓ Built build\app\outputs\flutter-apk\app-debug.apk` |

### Headline result

```
416 passed, 2 skipped, 0 failed        (flutter test -j 3, exit 0)
```

**No test was disabled, deleted, skipped-over or weakened to reach this result.**

Logs: `artifacts/phase0/final/1_doctor_v.log` … `6_build_debug.log`.

---

## 2. The two skips — both pre-existing and environment-gated

| File | Skip condition | Why it skips here |
|---|---|---|
| `test/phase6_hosted_test.dart` | `skip: fixturePath.isEmpty` | no local fixture file present |
| `test/phase10_hosted_test.dart` | `skip: !hosted \|\| password.isEmpty` | no hosted credentials present |

These are the same two skips recorded in the pre-Phase-0 audit baseline. They self-skip without credentials by design; running them would have required live credentials, which this phase is not authorised to use.

---

## 3. The interrupted runs — root cause, not a test failure

Two `flutter test` runs aborted before reporting an exit code. They were **not** reported as successful.

**Diagnosis:** Dart VM out-of-memory, not assertion failures.

```
../../../flutter/third_party/dart/runtime/vm/zone.cc: 95: error: Out of memory.
../../../flutter/third_party/dart/runtime/platform/allocation.cc: 22: error: Out of memory.
```

* Log: `+352 ~2` then 68 tests "did not complete" (run 1); `+223 ~1` then OOM dumps (run 2).
* **Zero** assertion errors, zero exceptions, zero `TimeoutException` in either log.
* Host state at the time: **15.83 GB total, 3.56 GB free, 8 cores.**
* `flutter test` defaults to **one isolate per core = 8 concurrent isolates**.
* `android/gradle.properties` simultaneously reserved `-Xmx8G -XX:MaxMetaspaceSize=4G` — up to 12 GB.

**Two independent fixes applied (both real, neither a test workaround):**

1. `android/gradle.properties` reduced to `-Xmx4G -XX:MaxMetaspaceSize=1G` (commit `07776a6`), freeing several GB. Debug build re-verified green afterwards.
2. The suite is run with `-j 3` to bound concurrent isolates on this 16 GB host.

Neither change touches test code. The suite passes at the **same count as the pre-Phase-0 baseline (416)**, which is the evidence that nothing was lost.

**CI guidance:** on a 16 GB runner, run `flutter test -j 3`. On a 32 GB+ runner the default is fine.

---

## 4. Test suite composition (unchanged by Phase 0)

21 test files, ~16k lines, **418 declared** tests → 416 executed + 2 skipped.

Phase 0 changed **no test file's behaviour**. 26 test files received formatter output only, and that was proved token-identical after normalizing whitespace and trailing commas (`REAL_SEMANTIC_DIFFER=0` across all 59 formatted files).

---

## 5. Gate history across Phase 0

| Gate | Pre-Phase-0 | After formatter (`d16de31`) | After lint (`aff68aa`) | Final |
|---|---:|---:|---:|---:|
| `dart format --set-exit-if-changed` | **1** ❌ | **0** ✅ | **0** ✅ | **0** ✅ |
| `flutter analyze` | 0 ✅ | 0 ✅ | 0 ✅ | 0 ✅ |
| `flutter test` | 0 ✅ (416) | 0 ✅ (416) | — | **0 ✅ (416)** |
| `flutter build apk --debug` | 0 ✅ | — | 0 ✅ | **0 ✅** |
| `flutter build apk --release` | debug-signed ⚠️ | — | — | **1 (BLOCKED, by design)** |

The single red gate at the start of Phase 0 (format) is now green. The release gate is intentionally red until the owner supplies a keystore — that is a working security control, not a failure.

---

## 6. Build verification beyond `--debug`

| Scenario | Exit | Evidence |
|---|---:|---|
| `build apk --debug` | 0 | APK built |
| `build apk --release`, no keystore | **1** | `RELEASE BUILD BLOCKED`, no APK produced |
| `build apk --release`, throwaway keystore | 0 | `apksigner verify --print-certs` → `CN=Phase0 Test, O=MyISP` (not the debug cert) |

The throwaway keystore lived in `%TEMP%`, never in the repository, and was deleted with the test-signed APK. No mock signing artifact survives.

---

## 7. Not run, and why

| Command | Reason |
|---|---|
| `flutter test --coverage` | not requested; no coverage tooling configured |
| iOS build | Windows host — impossible |
| `build apk --release` with a real keystore | **BLOCKED** — requires the owner's keystore |
| Hosted integration tests | **BLOCKED** — need credentials; would require live access outside safe read-only scope |
| `flutter doctor --android-licenses` | deliberately not run — licenses are already accepted; accepting them is a system-wide change requiring approval |

Nothing in this table is reported as a pass.

---

## 8. Summary

* **6/6** final validation gates exit 0.
* **416 passed / 2 skipped / 0 failed.**
* The one genuinely failing gate at Phase 0 start (format, exit 1) is fixed and proved behaviour-preserving.
* The interrupted runs were diagnosed to a real root cause (host memory vs. 8 concurrent isolates), fixed at the source, and **never reported as successful**.
* No test was weakened; the skip count is unchanged at 2, both pre-existing and environment-gated.
