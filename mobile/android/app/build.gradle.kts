plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// Enable embedded CPython + yt-dlp (Chaquopy) for standalone on-device builds
// when SONGNEST_BUILD_PYTHON is configured or `-PsongnestEmbeddedPython=true`
// is passed (mirrors CI in `.github/workflows/publish-alpha.yml`).
val enableEmbeddedPython =
    (project.findProperty("songnestEmbeddedPython")?.toString()?.toBoolean() == true) ||
        !System.getenv("SONGNEST_BUILD_PYTHON").isNullOrBlank()

android {
    namespace = "com.songnest.app"
    compileSdk = 36
    ndkVersion = "28.2.13676358"

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.songnest.app"
        minSdk = 26
        targetSdk = 36
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    val keystorePath = System.getenv("ANDROID_KEYSTORE_PATH")
    val keystoreFile = if (!keystorePath.isNullOrBlank()) file(keystorePath) else null
    val hasReleaseSigning = keystoreFile != null && keystoreFile.exists()

    signingConfigs {
        getByName("debug") {
            enableV1Signing = true
            enableV2Signing = true
            enableV3Signing = true
        }
        if (hasReleaseSigning) {
            create("release") {
                storeFile = keystoreFile
                storePassword = System.getenv("ANDROID_KEYSTORE_PASSWORD")
                    ?: System.getenv("ANDROID_KEY_PASSWORD")
                    ?: ""
                keyAlias = System.getenv("ANDROID_KEY_ALIAS") ?: ""
                keyPassword = System.getenv("ANDROID_KEY_PASSWORD") ?: ""
                enableV1Signing = true
                enableV2Signing = true
                enableV3Signing = true
            }
        }
    }

    buildTypes {
        release {
            signingConfig = if (hasReleaseSigning) {
                signingConfigs.getByName("release")
            } else {
                signingConfigs.getByName("debug")
            }
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

if (enableEmbeddedPython) {
    apply(from = file("chaquopy.gradle"))
}

flutter {
    source = "../.."
}
