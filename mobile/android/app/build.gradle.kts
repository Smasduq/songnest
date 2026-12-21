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

if (enableEmbeddedPython) {
    apply(plugin = "com.chaquo.python")
}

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

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName("debug")
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

if (enableEmbeddedPython) {
    extensions.configure<com.chaquo.python.PythonExtension>("chaquopy") {
        defaultConfig {
            version = "3.11"
            val songnestBuildPython = System.getenv("SONGNEST_BUILD_PYTHON")
            if (!songnestBuildPython.isNullOrBlank()) {
                buildPython(songnestBuildPython)
            }
            pip {
                install("yt-dlp==2026.08.19")
            }
        }
    }
}

flutter {
    source = "../.."
}
