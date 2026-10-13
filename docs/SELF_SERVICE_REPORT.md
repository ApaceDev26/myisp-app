# My ISP — self-service implementation report

## Outcome

Extended the existing project rather than replacing it. The original branding, feature folders, theme, cards, charts, navigation helper, models and ChangeNotifier/AppScope remain. Original demo behavior is opt-in via DEMO_MODE=true. The default flow does not load hardcoded sample customers or simulate successful payments/requests.

A backup of the original lib, test, pubspec, lockfile and README is in backups/self_service_before. analysis_options.yaml was updated to exclude backups. A separately created lib/main.dart.before_supabase file was left untouched.

## Features

| Area | Implemented | Backend dependency |
|---|---|---|
| Home | Customer/connection status, ID, package, price, due, expiry, quick actions, prominent active outage, latest offer/notice, payment and ticket summaries, skeletons | Dashboard aggregation and supporting feeds |
| Navigation | Home, Bills, Packages, Support, Profile; IndexedStack preserves tab state | None |
| Billing | Due/paid/partial/overdue status, billing month, current/history views, payment history and receipts, transaction ID fields | Bill/payment data and authoritative payment status |
| Payment | Card, bKash, Nagad, Rocket, Bank Payment; API session request then external checkout; no local payment success | Gateway adapter, verified HTTPS checkout URL, reconciliation |
| Documents | Invoice/receipt link request, open in browser for download, copy link for sharing | Authorized short-lived document URLs |
| Packages | Current package, popular flag, description/period, upgrade/downgrade/change comparison and request | Package IDs, catalogue and change request endpoint |
| Usage | Existing chart plus today/session/IP/PPPoE/last connected/expiry/uptime fields when available | Usage and connection telemetry |
| Tickets | Categories, validated form, six-status filter, replies, technician and timeline | Ticket endpoints; attachment interface exists, upload UI disabled until storage/picker integration |
| Contact | Call, WhatsApp, email and live chat from configuration; launch or copy fallback | ISP support configuration |
| Maintenance | Scheduled/ongoing/resolved; affected area, time, restoration and emergency flag | Outage feed |
| Notifications | Types, read/unread, mark one/all; changes only after server acknowledgement | Notification persistence; no push system was present |
| New connection | Required contact/address/area/package, optional email/note and request-status history | Public catalogue and request endpoints; no map library existed |
| Referrals | Code, copy-to-share, successful/pending counts and server-provided reward only | Referral data |
| Offers | Details, discount, validity, package, promo code and claim request | Offer/claim endpoints |
| Router/ONU | Equipment status, signal, optical power, device count and SSID fields | Telemetry; restart/password buttons intentionally disabled pending authorized API capability |
| Service requests | Request types, validated form, history and status | Service-request endpoints |
| Profile | Optional photo, customer/connection address, package, settings, edit form, password form, deletion-request form, policies, about and logout | Profile/settings/delete endpoints |
| Language | Central English/Bangla catalog, selectable navigation/headings and common state messages | Full legacy-copy translation and persisted locale remain TODO |

## Data and architecture

New typed models: DashboardData, ConnectionDetails, MaintenanceNotice, NotificationItem, Offer, ServiceRequest, ReferralInfo, EquipmentInfo, SupportConfiguration, TicketDetail, TicketEvent, TicketDraft, NewConnectionDraft, ConnectionRequest, PaymentRequest, PaymentSession and ProfileUpdate. Existing Customer, Plan, Bill, Payment and Usage were extended without breaking their existing constructors. Enums represent connection, billing, ticket, maintenance, notification and new-connection states.

PortalService is the typed asynchronous integration boundary. UnconnectedPortalService throws ServiceUnavailable with no fake success. SnapshotRepository bridges loaded dashboard data to the existing widgets. AppState retains the original state architecture, adds injectable service access and rejects late dashboard results after logout. AsyncPanel, DashboardGate, ServiceState, LoadingCards and RemoteActionButton implement loading/success/empty/error/retry and submission lifecycle behavior.

EndpointDefinitions centralizes the pending operations without invented URLs. A real adapter must supply data mappings, access controls, authentication failure handling, pagination, idempotency and refreshed server-authoritative state. DashboardData represents a complete dashboard response or adapter aggregation; independent pages use their dedicated service methods. Package IDs and bill/receipt IDs must be supplied by the backend.

## Connected APIs

The configured Supabase initialization that appeared in the entry point was preserved. SupabasePortalService reuses that client for email/phone password sign-in, email reset requests and local sign-out. Initialization uses the current publishableKey argument. No live user login, reset message or database mutation was performed during development.

Password sign-in follows the [official Supabase Dart API](https://supabase.com/docs/reference/dart/auth-signinwithpassword). Email recovery request wiring follows the [official reset API](https://supabase.com/docs/reference/dart/auth-resetpasswordforemail). Recovery redirect/new-password completion and session restoration/expiry UX still require production configuration and verification. Phone reset is not faked.

No customer database tables, RPC names, billing gateway, router API, support endpoints or push implementation were found. All those business operations remain explicitly unconnected. No schema was invented and no backend was created.

## Dependencies

Preserved the Supabase dependency/configuration present in the workspace. Added url_launcher as a direct dependency (it was already transitive through Supabase), for configured support, document and checkout links. It is the [Flutter URL launcher plugin](https://pub.dev/packages/url_launcher). No chart or second state-management library was added. No private keys, router passwords or admin credentials were introduced.

## Verification

- dart format lib test: completed.
- flutter analyze: no issues found.
- flutter test: 10 tests passed.
- Existing login/payment navigation and four-screen rendering regressions retained.
- Phone widths 320, 390 and 430 tested for the main tabs; 23 new/detail screens rendered at 320 px with no framework/overflow exception.
- Tests cover unconnected API failures, loading/error/retry/empty/success, server-acknowledged read state, billing statuses, empty usage, default no-fake-login behavior and late results after logout.
- Android debug APK built, installed and launched on the connected Samsung SM E135F running Android 14. Supabase initialization completed. Login screen visually inspected; screenshot: artifacts/screenshots/android-startup.png.
- iOS native build was not run on this Windows machine. External contact applications and a live gateway were not exercised because real support configuration/payment sessions were not supplied.

## Remaining production work

Supply the ISP schema/API documentation and an authorized test customer. Implement the pending PortalService operations using the existing Supabase client or approved API; enforce per-customer authorization/RLS on the backend. Connect recovery redirects/session lifecycle, complete translations/persistence, attachment picker/upload, push notifications and authorized equipment capabilities. Validate payment callbacks, account-change approvals, document access and end-to-end flows on Android and iOS. No claim is made that the unconnected business services are production-live.

## Files modified

- android/app/src/main/AndroidManifest.xml (network permission for release builds)

- lib/core/models/models.dart
- lib/core/services/app_state.dart
- lib/features/account/account_screen.dart
- lib/features/auth/login_screen.dart
- lib/features/billing/billing_screen.dart
- lib/features/home/home_screen.dart
- lib/features/invoices/invoices_screen.dart
- lib/features/packages/packages_screen.dart
- lib/features/support/support_screen.dart
- lib/features/usage/usage_screen.dart
- lib/main.dart
- lib/navigation/app_shell.dart
- test/visual_test.dart
- test/widget_test.dart
- pubspec.yaml
- pubspec.lock
- README.md
- analysis_options.yaml

## Files created

- lib/core/localization/app_strings.dart
- lib/core/models/portal_models.dart
- lib/core/services/endpoints.dart
- lib/core/services/external_links.dart
- lib/core/services/portal_service.dart
- lib/core/services/snapshot_repository.dart
- lib/core/services/supabase_portal_service.dart
- lib/core/widgets/async_panel.dart
- lib/features/self_service/dashboard_extras.dart
- lib/features/self_service/live_packages.dart
- lib/features/self_service/portal_screens.dart
- lib/features/self_service/profile_menu.dart
- lib/features/self_service/receipt_screen.dart
- lib/features/self_service/request_screens.dart
- lib/features/self_service/ticket_screens.dart
- test/self_service_test.dart
- docs/SELF_SERVICE_REPORT.md
- artifacts/screenshots/android-startup.png

## Run

~~~powershell
flutter pub get
flutter run --dart-define-from-file=config/supabase.public.json
~~~

For the preserved sample UI without Supabase or an internet connection:

~~~powershell
flutter run --dart-define=DEMO_MODE=true
~~~
