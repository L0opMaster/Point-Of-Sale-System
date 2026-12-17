import java.util.Properties
import java.io.FileInputStream

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Release signing — loaded from android/key.properties (gitignored, never
// committed). Falls back to null/debug signing if the file is absent, so a
// checkout without it (e.g. CI without secrets configured) still builds.
val keystorePropertiesFile = rootProject.file("key.properties")
val keystoreProperties = Properties()
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(FileInputStream(keystorePropertiesFile))
}

android {
    namespace = "com.example.frontend_flutter_customer_screen"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
    }

    defaultConfig {
        applicationId = "com.kaknnea.meanleap.customerscreen"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        if (keystorePropertiesFile.exists()) {
            create("release") {
                keyAlias = keystoreProperties["keyAlias"] as String
                keyPassword = keystoreProperties["keyPassword"] as String
                storeFile = file(keystoreProperties["storeFile"] as String)
                storePassword = keystoreProperties["storePassword"] as String
            }
        }
    }

    buildTypes {
        release {
            // Uses the real release key when android/key.properties exists.
            // Otherwise it falls back to the debug key — but only so that
            // `flutter run --release` works on a fresh checkout. Shipping such an
            // APK is prevented by failOnDebugSignedRelease below, which aborts
            // any real release assembly unless the key is present or the
            // developer explicitly opts in with -PallowDebugSigning=true.
            signingConfig = if (keystorePropertiesFile.exists()) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
        }
    }

    // Hard gate: a RELEASE artifact must never be signed with the debug key.
    // Debug-signed APKs cannot be published to Play and cannot be installed over
    // a correctly-signed build (INSTALL_FAILED_UPDATE_INCOMPATIBLE).
    //
    // This runs as a task hook rather than at configuration time so that
    // `gradlew tasks`, debug builds, and IDE sync still work without a keystore.
    //
    // Local development opt-in:  flutter build apk --release -PallowDebugSigning=true
    // (Flutter forwards -P flags to Gradle.)
    if (keystorePropertiesFile.exists() || project.hasProperty("allowDebugSigning")) {
        if (!keystorePropertiesFile.exists()) {
            logger.warn(
                "WARNING: android/key.properties not found — the RELEASE build will be " +
                    "signed with the DEBUG key because -PallowDebugSigning was passed. " +
                    "This APK must not be published or distributed."
            )
        }
    } else {
        tasks.matching { it.name.startsWith("assembleRelease") || it.name.startsWith("bundleRelease") }
            .configureEach {
                doFirst {
                    throw GradleException(
                        "Release signing requires android/key.properties (keyAlias, keyPassword, " +
                            "storeFile, storePassword). Refusing to build a release artifact signed " +
                            "with the debug key. For local development only, re-run with " +
                            "-PallowDebugSigning=true."
                    )
                }
            }
    }
}

flutter {
    source = "../.."
}
