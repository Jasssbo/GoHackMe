import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

// ── Release signing ───────────────────────────────────────────────────────
// Read signing credentials from key.properties (never commit that file).
// If key.properties is absent, release builds FAIL (a debug-signed release
// cannot be upgraded in place and is rejected by Play Console). For CI smoke
// builds only, opt in explicitly with: -PallowDebugSigning=true (or env
// ORG_GRADLE_PROJECT_allowDebugSigning=true when invoking via flutter build)
val keystorePropertiesFile = rootProject.file("key.properties")
val keystoreProperties = Properties()
if (keystorePropertiesFile.exists()) {
    keystoreProperties.load(keystorePropertiesFile.inputStream())
}

android {
    namespace = "io.github.jasssbo.gohackme"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    kotlinOptions {
        jvmTarget = JavaVersion.VERSION_17.toString()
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

    defaultConfig {
        applicationId = "io.github.jasssbo.gohackme"
        minSdk = flutter.minSdkVersion // API 21 required: CHANGE_WIFI_MULTICAST_STATE + Play Store 2025 policy
        targetSdk = 35 // Android 15 — required for new submissions from Aug 2025
        val semverVersionCode: Int? = flutter.versionName
            ?.split(".")
            ?.take(3)
            ?.map { it.filter(Char::isDigit).toIntOrNull() }
            ?.let { parts ->
                if (parts.size == 3 && parts.all { it != null }) {
                    parts[0]!! * 10000 + parts[1]!! * 100 + parts[2]!!
                } else {
                    null
                }
            }
        versionCode = if ((flutter.versionCode ?: 1) > 1) flutter.versionCode else (semverVersionCode ?: flutter.versionCode)
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            signingConfig = when {
                keystorePropertiesFile.exists() -> signingConfigs.getByName("release")
                project.hasProperty("allowDebugSigning") -> signingConfigs.getByName("debug")
                else -> null
            }
            // R8 full-mode: shrinks, obfuscates, and optimises the code.
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(
                getDefaultProguardFile("proguard-android-optimize.txt"),
                "proguard-rules.pro",
            )
        }
    }
}

flutter {
    source = "../.."
}

// Fail fast with a clear message instead of silently producing an unsigned or
// debug-signed release artifact.
gradle.taskGraph.whenReady {
    val releaseRequested = allTasks.any {
        it.project == project &&
            (it.name == "assembleRelease" || it.name == "bundleRelease" ||
                it.name == "packageRelease" || it.name == "signReleaseBundle")
    }
    if (releaseRequested &&
        !keystorePropertiesFile.exists() &&
        !project.hasProperty("allowDebugSigning")
    ) {
        throw GradleException(
            "Release signing required: app/android/key.properties not found. " +
                "Create it (see release checklist) or, for CI smoke builds only, " +
                "pass -PallowDebugSigning=true."
        )
    }
}
