# Android release signing (My ISP Flutter app)

**Status after Phase 0:** the signing *machinery* is complete and verified.
The *release build itself is BLOCKED* until the project owner supplies a
keystore. That block is deliberate — see "Why not the debug keystore" below.

Related audit findings: **F-02** (release built with the debug signer),
**SEC-07** (high severity), **SEC-08** (no release gate).

---

## What changed in `android/app/build.gradle.kts`

Removed:

```kotlin
buildTypes {
    release {
        // TODO: Add your own signing config for the release build.
        // Signing with the debug keys for now, so `flutter run --release` works.
        signingConfig = signingConfigs.getByName("debug")
    }
}
```

Replaced with: load release credentials from **outside the repository**, build
a `release` signing config from them, and if they are absent **fail the release
build with actionable instructions** instead of silently producing a
debug-signed artefact.

No keystore, password or alias was generated or embedded by Phase 0, and none
is committed (`key.properties`, `*.jks`, `*.keystore`, `*.p12`, `*.pem`,
`*.p8`, `*.mobileprovision` are all git-ignored).

---

## Why the debug keystore is not acceptable

An APK signed with the well-known debug key provides **no supply-chain
integrity**: Android will accept it as a legitimate upgrade over any other
debug-signed install of the same application id, and anyone can produce one.
Google Play rejects debug-signed uploads. Signing release with debug also
means a leaked "release" build carries no accountability back to a signing
identity.

---

## One-time setup by the project owner

### 1. Generate an upload keystore (once, on a secure machine)

```bash
keytool -genkeypair -v \
  -keystore ~/keystores/myisp-upload.jks \
  -keyalg RSA -keysize 4096 -validity 10000 \
  -alias myisp-upload
```

`keytool` ships with the JDK already installed on this machine. Use a strong,
unique password for both the keystore and the key, and store them in a
password manager — **never** in this repository.

### 2. Enrol in Google Play App Signing (strongly recommended)

Upload the *upload* key to Play; Google holds the *app signing* key. If the
upload key is ever lost or leaked, Play can re-issue it without stranding
existing installs. If you distribute the APK outside Play, skip this and
custody the keystore yourself — losing it means users cannot upgrade.

### 3. Supply the credentials (never committed)

**Option A — `android/key.properties`** (git-ignored, standard Gradle path):

```properties
storeFile=/absolute/path/to/myisp-upload.jks
storePassword=YOUR_KEYSTORE_PASSWORD
keyAlias=myisp-upload
keyPassword=YOUR_KEY_PASSWORD
```

**Option B — environment variables** (preferred on CI):

```
ANDROID_KEYSTORE_PATH=/absolute/path/to/myisp-upload.jks
ANDROID_KEYSTORE_PASSWORD=...
ANDROID_KEY_ALIAS=myisp-upload
ANDROID_KEY_PASSWORD=...
```

Environment variables take precedence over `key.properties` when all four are
set. The build file looks for `key.properties` at the project root, at
`android/key.properties`, and at `../key.properties`.

---

## Building a release

```bash
flutter build apk --release
flutter build appbundle --release     # for Play upload
```

With no keystore configured these exit non-zero with a
`RELEASE BUILD BLOCKED` message. That is the intended behaviour — it is a
failing gate, not a successful build.

Verify the signature before distributing:

```bash
# Windows: $env:ANDROID_HOME\build-tools\<version>\apksigner verify --print-certs app-release.apk
apksigner verify --print-certs build/app/outputs/flutter-apk/app-release.apk
```

The certificate subject must be **your** organisation, not `Android Debug`.

---

## Rules

* Never commit the keystore, `key.properties`, or any signing password.
* Never hardcode a password in `build.gradle.kts`.
* Keep a backup of the keystore **and** its passwords in two separate secure
  locations. Losing both makes future updates impossible for sideloaded users.
* Rotate the *upload* password through your secret manager, not through Git.
* CI must inject credentials from its secret store at build time; do not write
  them into a checked-out workspace file on a shared runner.

---

## What Phase 0 did NOT do

* Did not generate a keystore or any credential.
* Did not weaken the gate to fall back to debug signing.
* Did not claim a successful release build — the release build is
  **BLOCKED** pending the owner's keystore.
