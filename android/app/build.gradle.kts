import java.util.Properties

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// ---------------------------------------------------------------------------
// Release signing (Phase 0 — audit finding F-02 / SEC-07).
//
// The release build type previously signed with the DEBUG keystore, which
// means any "release" APK had no supply-chain integrity: anyone can produce a
// debug-signed upgrade that Android will happily install over it.
//
// Release signing credentials now come from an EXTERNAL file that is
// git-ignored (see .gitignore: key.properties, *.jks, *.keystore) and from
// environment variables, so no secret ever enters this repository.
//
// Resolution order:
//   1. ANDROID_KEYSTORE_PATH / _PASSWORD / _KEY_ALIAS / _KEY_PASSWORD env vars
//   2. android/key.properties (or ../key.properties), the usual Gradle path
//
// If neither is present the release build FAILS with an explicit message
// instead of silently producing a debug-signed artefact. See
// config/android-release-signing.md for how to generate and supply a keystore.
// ---------------------------------------------------------------------------
val keystoreProperties = Properties()

fun loadKeystoreProperties(): Boolean {
    val envPath = System.getenv("ANDROID_KEYSTORE_PATH")
    if (!envPath.isNullOrBlank() &&
        !System.getenv("ANDROID_KEYSTORE_PASSWORD").isNullOrBlank() &&
        !System.getenv("ANDROID_KEY_ALIAS").isNullOrBlank() &&
        !System.getenv("ANDROID_KEY_PASSWORD").isNullOrBlank()
    ) {
        keystoreProperties["storeFile"] = envPath
        keystoreProperties["storePassword"] = System.getenv("ANDROID_KEYSTORE_PASSWORD")
        keystoreProperties["keyAlias"] = System.getenv("ANDROID_KEY_ALIAS")
        keystoreProperties["keyPassword"] = System.getenv("ANDROID_KEY_PASSWORD")
        return true
    }
    val candidates = listOf(
        rootProject.file("key.properties"),
        rootProject.file("../android/key.properties"),
        file("../key.properties"),
    )
    val propsFile = candidates.firstOrNull { it.exists() } ?: return false
    propsFile.inputStream().use { keystoreProperties.load(it) }
    val path = keystoreProperties.getProperty("storeFile")
    return !path.isNullOrBlank()
}

val hasReleaseSigning = loadKeystoreProperties()

android {
    namespace = "com.apace.apace_isp"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.apace.apace_isp"
        // You can update the following values to match your application needs.
        // For more information, see: https://flutter.dev/to/review-gradle-config.
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (hasReleaseSigning) {
            create("release") {
                storeFile = file(keystoreProperties.getProperty("storeFile"))
                storePassword = keystoreProperties.getProperty("storePassword")
                keyAlias = keystoreProperties.getProperty("keyAlias")
                keyPassword = keystoreProperties.getProperty("keyPassword")
            }
        }
    }

    buildTypes {
        release {
            // Fail closed: a release artefact must NEVER be signed with the
            // debug key. When no external keystore is configured this build
            // type is left unsigned AND the failure is raised below at
            // execution time, so `flutter build apk --release` errors out with
            // actionable instructions instead of producing an unverifiable
            // build. Debug/profile builds never reach that check.
            signingConfig = if (hasReleaseSigning) {
                signingConfigs.getByName("release")
            } else {
                null
            }
        }
    }
}

// Deferred fail-closed gate: throwing at configuration time would also break
// `assembleDebug`, so the check runs only once the task graph is known and
// only when a RELEASE artifact is actually being built.
if (!hasReleaseSigning) {
    gradle.taskGraph.whenReady {
        val releaseRequested = allTasks.any {
            val n = it.name.lowercase()
            n.contains("release") &&
                (n.startsWith("assemble") ||
                    n.startsWith("bundle") ||
                    n.startsWith("package") ||
                    n.startsWith("minif") ||
                    n.startsWith("validate"))
        }
        if (releaseRequested) {
            throw GradleException(
                """
                |
                |=====================================================================
                | RELEASE BUILD BLOCKED — no release signing credentials found.
                |
                | Signing a release with the debug keystore is not allowed by this
                | project (audit finding F-02). Provide a release keystore:
                |
                |   Option A — android/key.properties (git-ignored):
                |     storeFile=/absolute/path/to/upload-keystore.jks
                |     storePassword=<keystore password>
                |     keyAlias=<key alias>
                |     keyPassword=<key password>
                |
                |   Option B — environment variables:
                |     ANDROID_KEYSTORE_PATH, ANDROID_KEYSTORE_PASSWORD,
                |     ANDROID_KEY_ALIAS, ANDROID_KEY_PASSWORD
                |
                | See config/android-release-signing.md for keystore generation,
                | Play App Signing enrolment and safe credential handling.
                |
                | Debug builds are unaffected: flutter build apk --debug
                |=====================================================================
                |""".trimMargin(),
            )
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

flutter {
    source = "../.."
}
