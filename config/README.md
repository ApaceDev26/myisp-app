# Configuration files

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

## `android-release-signing.md`

See [`android-release-signing.md`](./android-release-signing.md) for how the
project owner supplies the release keystore. Signing credentials are never
committed (`key.properties`, `*.jks`, `*.keystore` are all git-ignored).
