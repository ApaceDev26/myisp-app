# My ISP

The existing Flutter billing UI has been extended with customer self-service screens. See [implementation report](docs/SELF_SERVICE_REPORT.md) for files, API status, verification and remaining work.

## Run

~~~powershell
flutter pub get
flutter run --dart-define-from-file=config/supabase.public.json
~~~

The entry point preserves the configured Supabase project and uses its client for password authentication, email reset requests and local sign-out. Use an existing authorized Supabase customer account. No customer account was created or tested against the live server during implementation. Customer database schemas, policies and service endpoints have not been supplied, so business-data features show an unavailable state rather than sample records.

To run the sample experience without Supabase or an internet connection:

~~~powershell
flutter run --dart-define=DEMO_MODE=true
~~~

Demo login accepts any valid phone/email and a password of at least six characters (for example, `demo@example.com` / `demo123`). Demo data remains isolated in lib/core/mock; it is not used in the default customer flow. New service features do not invent successful requests in demo mode.

## Architecture

Existing feature folders, theme, reusable components, repository pattern and ChangeNotifier/AppScope are retained. PortalService is the asynchronous API boundary; SupabasePortalService reuses the existing client for authentication. SnapshotRepository adapts dashboard data for the established UI. No second state-management package is introduced.

Main tabs: Home, Bills, Packages, Support, Profile. Detail routes use push/back navigation and scrollable content. New service features are in lib/features/self_service.

## Checks

~~~powershell
dart format lib test
flutter analyze
flutter test
~~~

Backups before this change are in backups/self_service_before (excluded from analysis). Visual test captures are in artifacts/screenshots. Windows-only screenshot tests load local fonts; portable widget tests validate phone layouts independently.
