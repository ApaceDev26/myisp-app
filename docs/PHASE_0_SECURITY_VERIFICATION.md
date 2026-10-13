# Phase 0 — Security Verification

**Project:** `D:\My Isp Project\APP ANdriod`
**Date:** 2026-10-14
**Scope:** verification that Phase 0 changes did not weaken security, plus the two security findings Phase 0 was scoped to close (F-02/SEC-07 and the no-logging invariant).

Companion: `FLUTTER_SECURITY_AUDIT.md` (full pre-Phase-0 audit).

---

## 1. Verdict

| Area | Result |
|---|---|
| Authorization logic modified in Phase 0 | **NONE** |
| Five-role architecture preserved | **YES** |
| Secrets introduced to the repository | **NONE** |
| Release signing integrity | **FIXED** (fails closed; previously debug-signed) |
| Logging/PII invariant | **NOW ENFORCED** by the analyzer |
| Regression introduced | **NONE** (one found and fixed during the phase — see §5) |

---

## 2. Authorization code — verified unchanged

Three security-critical files were compared against the pre-Phase-0 baseline commit `31dad1f`, normalizing whitespace and trailing commas (the only two classes of change the formatter makes):

| File | Result |
|---|---|
| `lib/core/services/admission_policy.dart` | **semantically unchanged** |
| `lib/core/models/user_context.dart` | **semantically unchanged** |
| `lib/navigation/route_guard.dart` | **semantically unchanged** |

The five-role model in `user_context.dart` is intact:

```
superAdmin  superAdminEmployee  ispAdmin  ispEmployee  customer  unknown
```

`unknown` remains fail-closed. No role mapping, permission key, guard predicate or admission state was altered.

**Three-layer fail-closed model — intact and unmodified:**

```
UI layer      RouteGuard.decide()        unchanged
Service layer _adminGuard()              unchanged
Backend layer RLS + SECURITY DEFINER    untouched (no migration run)
```

---

## 3. Credential handling — no secret entered the repository

A credential scan ran **before** `git init` and again over the staged set at each commit, covering `sb_secret`, `service_role`, JWT-shaped strings, `BEGIN … PRIVATE KEY`, `storePassword`/`keyPassword`, and API-key patterns.

**Result: no credential of any kind committed.**

One key-material file exists: `config/supabase.public.json`, holding a Supabase **publishable** key. This is public by design and constrained entirely by RLS, so it is not a leak — but per audit finding SEC-01 it is now **git-ignored**, with a tracked `config/supabase.public.example.json` (placeholders only) and `config/README.md` documenting setup. Consequences: key rotation never rewrites commit history, and a fresh clone never inherits another project's backend.

A service-role/secret key was confirmed **absent** from `lib/`, `config/` and `android/`. The web repository's `.env.local` declares only `NEXT_PUBLIC_SUPABASE_URL`, `NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY` and `DEV_ALLOWED_HOSTS` — names inspected, values never read or printed. No privileged credential was used at any point in Phase 0.

---

## 4. Release signing — SEC-07 (high) closed

**Before:** `android/app/build.gradle.kts` set `signingConfig = signingConfigs.getByName("debug")` for `release`. Any release APK had no supply-chain integrity — anyone could build a debug-signed "upgrade" Android would accept — and Play would reject the upload.

**After:** release credentials load from outside the repository (`android/key.properties` or `ANDROID_KEYSTORE_*` env vars). With none present, **no release artifact can be produced at all**: the build aborts with `RELEASE BUILD BLOCKED` and remediation steps.

**Verified three ways on this machine:**

| Scenario | Exit | Evidence |
|---|---:|---|
| `build apk --debug`, no keystore | 0 | APK built |
| `build apk --release`, no keystore | **1** | `RELEASE BUILD BLOCKED`; **no APK produced** |
| `build apk --release`, throwaway keystore | 0 | `apksigner` reports `CN=Phase0 Test`, not the debug cert |

Signing material is git-ignored (`key.properties`, `*.jks`, `*.keystore`, `*.p12`, `*.pem`, `*.p8`, `*.mobileprovision`).

**Hygiene verified after the test:** the throwaway keystore was created in `%TEMP%` (never in the repository), then deleted together with the test-signed APK and its `.sha1`. A repo-wide grep confirmed no test key, alias or password survived anywhere in the tree. **No production keystore or credential was generated, embedded or committed.**

---

## 5. Regression found and fixed (recorded honestly)

The first version of the signing gate threw its `GradleException` at **Gradle configuration time**, which broke `flutter build apk --debug` entirely (reproduced: exit 1). This was a security change that had damaged a working build path.

Fixed by deferring the check to `gradle.taskGraph.whenReady`, so it fires only for tasks that actually produce a release artifact. Debug builds were re-verified green (exit 0) before the commit. The regression, its reproduction and its fix are recorded in commit `b9a3d46` rather than being quietly corrected.

---

## 6. Logging / PII invariant — now analyzer-enforced

The audit recorded "zero logging in `lib/` — keep it that way", which is why no PII, token or customer payload can reach logcat on a shared field device.

**Verified current state:** zero `print()`, zero `debugPrint()`, zero `developer.log()` in `lib/`. Ten apparent `log(` matches were inspected individually and are all `AlertDialog(` — substring false positives, not logging.

**Enforcement added:** `avoid_print: true` in `analysis_options.yaml`. Proven genuinely active, not merely declared: a temporary file containing `print()` was placed in `lib/`, the analyzer was shown to flag it, and the file was deleted.

**A lint mistake was made and corrected.** An earlier draft also enabled `avoid_debug_print`. That name is not a recognized lint under Dart 3.13 and made `flutter analyze` exit 1. Rather than leave a dead rule or suppress the resulting warning, it was removed, and the reason is recorded in the config comment.

---

## 7. Toolchain security observations

* **"Android license status unknown" is a false positive.** Seven license hash files exist under `D:\Sdk\licenses` including `android-sdk-license`; the installed Android CLI reports `--licenses` as no longer needed; and builds requiring that license succeed. Flutter's check predates the new CLI. **No license was accepted and no SDK-wide setting was changed** — that would require explicit owner approval.
* **Duplicate `adb`** (`D:\Sdk\platform-tools` and a WinGet scrcpy copy): resolving it requires editing the machine PATH, outside project scope and requiring approval. Recorded, not remediated. No build has failed because of it.
* **Gradle heap reduced** from `-Xmx8G -XX:MaxMetaspaceSize=4G` to `-Xmx4G -XX:MaxMetaspaceSize=1G`. This is a capacity fix for a 16 GB host and the root cause of the interrupted test runs, not a security change — but it is noted here because `android/gradle.properties` is tracked and the change is deliberate and reversible.

---

## 8. Findings deliberately NOT addressed in Phase 0

These are real, confirmed, and **out of Phase 0 scope** — they are feature/hardening work, not stabilization blockers:

| ID | Finding | Owning phase |
|---|---|---|
| SEC-04 | No step-up authentication before money movement (record payment, staff permission edits) | Phase 2 |
| SEC-05 | No `FLAG_SECURE`, no `allowBackup="false"`, no network-security config | Phase 2 |
| SEC-03 | Sign-out is `SignOutScope.local`; no server-side token revocation | Phase 2 (Supabase dashboard setting) |
| SEC-06 | No Play Integrity / root detection | pre large-scale rollout |
| SEC-08 | No CI release gate, no `.aab`, no obfuscation | Phase 8 |

Marking these "not done" rather than "done" is deliberate: no blocked or deferred item is reported as completed.

---

## 9. Rules compliance

No destructive operations · no deployment · no web-repo modification · no Supabase connection of any kind · no hardcoded credential · no authorization logic change · no remote push · nothing blocked reported as complete.
