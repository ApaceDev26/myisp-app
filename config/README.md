# Configuration files

## Phase 22B: owner-approved existing project

The owner now authorizes development/read-only verification of the existing
project `fcwiqwrwftgssifrkibk`, identified by the owner as My ISP project in
Apace DEV, Tokyo. It is still marked PRODUCTION and all data remains valuable.
This supersedes the earlier requirement to provision separate staging for this
task only. It does not authorize migrations, account/tenant creation or writes.

`config/supabase.existing.local.json` is an ignored, offline-prepared copy of
the existing public configuration containing only `SUPABASE_URL` and
`SUPABASE_PUBLISHABLE_KEY`. Local host/key-format validation does not verify
organization ownership, region or the key's hosted validity. Do not launch
until independent project identity and authorized access are established.
Existing app session restoration also needs review before launch; login requires
a separately approved test account. Never clear app data to bypass that gate.

After those gates pass, the prepared debug command is:

```powershell
flutter run --debug --no-pub -d <ACTUAL_ANDROID_DEVICE_ID> --dart-define-from-file=config/supabase.existing.local.json
```

The older staging-only tools retain their protected-host denial and must not
be repurposed by relabeling this project as staging. See
[Phase 22B](../docs/PHASE_22B_EXISTING_SUPABASE_REAL_LOGIN.md) for current evidence.

## Physical Android startup and approved staging

`SUPABASE_URL` and `SUPABASE_PUBLISHABLE_KEY` are compile-time Dart defines.
A plain `flutter build apk --debug` does not load a JSON config file or shell
environment variables automatically. Such an APK installs successfully but
stops at "App configuration is missing" before initializing Supabase.

For non-production verification, first obtain owner approval for the staging
project identity and populate the ignored `config/supabase.staging.local.json`
from the example with that project's URL and publishable client key. Do not
use `supabase.public.json` as a staging fallback: the currently configured
project is protected. Example placeholders are not usable configuration.

Only after that approval and configuration validation, use:

```powershell
flutter run --debug --no-pub -d <ANDROID_DEVICE_ID> --dart-define-from-file=config/supabase.staging.local.json
```

Rebuild/reinstall to change compile-time configuration; copying JSON to the
phone or hot reload cannot configure an already built APK. No access token,
password, service-role key or secret key belongs in Dart defines. `DEMO_MODE`
is a separate mock experience, not a fix for authenticated startup.

See [the Android startup diagnosis](../docs/ANDROID_STARTUP_CONFIGURATION_DIAGNOSIS.md)
for the verified missing inputs and current device-verification blocker.

## `supabase.public.json` (NOT tracked)

Per-developer/per-machine dart-define file used by:

```powershell
flutter run --dart-define-from-file=config/supabase.public.json
```

**Why it is not in Git (audit finding SEC-01):** it contains a live Supabase
project reference and publishable key. The key is a **publishable** key —
public by design and constrained entirely by Row Level Security, so this is
*not* a secret leak — but keeping the live value out of history means rotating
or re-pointing a project never rewrites commits, and a fork or clone never
inherits someone else's project.

### First-time setup

```powershell
Copy-Item config\supabase.public.example.json config\supabase.public.json
# then edit config\supabase.public.json with your project's real values
```

`config/supabase.public.example.json` **is** tracked and contains placeholders
only. Never put a real project ref or key in the example file.

### Rules

* Never place a `service_role` / secret key in this file, or anywhere in the
  Flutter app. The app only ever uses the publishable key.
* `main.dart` fails closed at startup unless `SUPABASE_URL` starts with
  `https://` **and** `SUPABASE_PUBLISHABLE_KEY` starts with `sb_publishable_`.

## M04 environment, backend and FCM keys

All endpoint choices are compile-time Dart defines, validated by
`lib/core/config/app_config.dart` before Supabase initialises.

| Key | Required | Purpose |
|---|---|---|
| `APP_ENV` | no | `local`, `staging` or `production`. Missing means `production`. A `local` build only accepts loopback URLs, so a debug build cannot silently contact production. |
| `SUPABASE_URL` | yes | Auth/PostgREST origin. Must be https except loopback in local/staging. |
| `SUPABASE_PUBLISHABLE_KEY` | yes | `sb_publishable_…` or a legacy anon JWT. Service-role/secret keys are refused at startup. |
| `API_BASE_URL` | for backend features | VPS backend origin. Without it, payment initiation and FCM token registration report "not configured" instead of guessing an endpoint. |
| `AUTH_BASE_URL` / `STORAGE_BASE_URL` | no | Override the VPS compatibility services; default to the Supabase origin. |
| `DEEP_LINK_SCHEME` | no | Defaults to `myisp`. Changing it also requires updating the intent filter in `android/app/src/main/AndroidManifest.xml` and `CFBundleURLTypes` in `ios/Runner/Info.plist`. |
| `FIREBASE_API_KEY`, `FIREBASE_APP_ID`, `FIREBASE_MESSAGING_SENDER_ID`, `FIREBASE_PROJECT_ID` | for push | Supplied through an ignored dart-define file after provisioning. All four are required; otherwise push is reported unconfigured. |
| `FIREBASE_STORAGE_BUCKET` | no | Only when the Firebase project uses a custom bucket. |

Deep links use `myisp://auth/recovery`, `myisp://auth/invite` and
`myisp://auth/confirm` with either `token_hash`/`type` query parameters or the
implicit-flow access-token fragment. `AuthLinkParser` accepts only that scheme
and host, ignores external `redirect` values, and the app disables the SDK's
own URI detection so every callback is validated once. The same callback URL
must be allowlisted in the auth service's redirect configuration.

No Firebase project was contacted in this batch and no `google-services.json`
is present. FCM code and tests run offline; live enrolment remains BLOCKED on
project provisioning (see `artifacts/MYISP_M04_FCM_INTEGRATION_REPORT.md`).

## `android-release-signing.md`

See [`android-release-signing.md`](./android-release-signing.md) for how the
project owner supplies the release keystore. Signing credentials are never
committed (`key.properties`, `*.jks`, `*.keystore` are all git-ignored).
