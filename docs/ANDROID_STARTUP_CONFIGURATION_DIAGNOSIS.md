# Physical Android: missing app configuration

Date: 2026-10-16. **Diagnosis confirmed for the latest local debug build; normal device startup remains BLOCKED because approved non-production configuration is unavailable.**

## Root cause and initialization trace

The exact message is in `lib/main.dart:30`. The full-source/document/log search also found references in FLUTTER_SECURITY_AUDIT.md and FLUTTER_FULL_AUDIT.md; there is one Dart implementation of this message.

`main()` initializes Flutter bindings, checks the optional compile-time DEMO_MODE, then reads `String.fromEnvironment('SUPABASE_URL')` and `String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY')`. Without Dart defines, both default to empty strings. The gate requires an HTTPS URL and an sb_publishable_ key. If either fails, it renders the configuration error and returns **before** Supabase.initialize and before ApaceApp/AppState/session restoration. Otherwise Supabase initialization is awaited, then ApaceApp starts, restores session/tenant context and chooses StartupScreen, discovery, login or the authenticated landing screen.

This is not an initialization-order race. It is missing compile-time build input. The latest recorded build command was `flutter build apk --debug --no-pub`, without a config-file flag. Sanitized inspection of its Gradle dart-defines argument in `phase21c-build-final.log` confirmed that neither required Supabase define nor DEMO_MODE was present. The built APK therefore takes the error branch. The installed phone APK's provenance/hash was not independently compared; the reported screen is consistent with this exact gate. That message can also indicate malformed values, but the inspected local build definitively omitted them.

## Required inputs and sources

| Name | Required source / supply method | Current finding |
|---|---|---|
| SUPABASE_URL | Owner-approved non-production project URL, passed as a compile-time Dart define | Missing from inspected build; no approved staging value available |
| SUPABASE_PUBLISHABLE_KEY | Public client key from that same approved staging project, passed as a compile-time Dart define | Missing from inspected build; no approved staging value available |

The names in the existing public config match the code; there is no naming mismatch. `SUPABASE_ANON_KEY`, ordinary shell environment variables and MYISP_STAGING_* verification-tool variables are not consumed by main.dart. No runtime .env/JSON loading exists. A file on disk only participates when explicitly supplied with --dart-define-from-file. Android Gradle has no product flavors or automatic config injection, and `.vscode/launch.json` is absent.

`config/supabase.public.json` exists, contains the two correct property names and targets the protected project. No key value was printed or copied. It was not used for a build/run or any request. `config/supabase.staging.local.json` and `config/phase20.staging.local.json` are absent; relevant MYISP/SUPABASE environment-variable names were absent. The staging example contains placeholders only. An owner-approved separate staging identity and its public configuration are required; the existing project is never a fallback.

## Device status and verification limit

Read-only `adb devices` inspection found **one authorized connected device**, zero unauthorized devices; identifiers were omitted from output. No app launch, install, authentication or backend connection was attempted after discovering the missing approved configuration. No raw logcat/session data was collected, avoiding unrelated tokens/customer data in logs.

Normal splash/startup/login on the physical phone is **NOT VERIFIED / BLOCKED**. The user-reported configuration screen is the only runtime symptom available; no additional runtime error is asserted. The configuration gate prevents normal Flutter startup/login from being reached in the inspected build. A native launch splash is separate and was not visually inspected.

## Safe correction and files modified

No configuration-loading code bug was found. Startup validation and authentication remain intact; no key was hardcoded, fake credentials created, demo mode enabled, or production endpoint substituted. The required correction is to rebuild with approved configuration, not remove the gate.

Modified only `config/README.md` to explain compile-time inputs, staged Android invocation and the protected-project restriction; added this report. All prior Phase 18–21C changes remain preserved. No source, dependency, manifest, hosted schema, financial data or Web repository was modified in this task.

## Commands and next run

Executed read-only diagnostics: `git status --short`; `rg` exact-message searches across project source/docs/logs, including hidden/ignored text files; startup/Gradle/document reads; metadata-only JSON checks (property names, existence and protected-target boolean); compile-time define-name inspection; environment-variable **names only**; `D:\Sdk\platform-tools\adb.exe devices` with sanitized counts; `git diff --check`.

No dependency installation or backend request was needed. Flutter QA was not repeated for this documentation-only diagnosis; prior passing tests do not establish device/backend startup.

Once an owner confirms a separate approved staging project and the ignored local file has the two required values, the conditional command is:

```powershell
flutter run --debug --no-pub -d <ANDROID_DEVICE_ID> --dart-define-from-file=config/supabase.staging.local.json
```

**Not executed.** The path contains no secret values; no key/token should be placed inline in command history. Do not pass config/supabase.public.json for this task. Rebuild/reinstall is required; hot reload cannot inject missing compiled defines.

Then verify native splash, Flutter startup and login on the phone, capturing only sanitized error classes/messages. Session restoration may contact the approved backend, so it must remain blocked until environment approval and valid configuration exist. No migrations, financial transactions, deployment, Git push or production access is needed for this diagnosis.
