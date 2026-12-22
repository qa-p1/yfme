plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "io.github.qap1.yfme"
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
        isCoreLibraryDesugaringEnabled = true
    }

    signingConfigs {
        System.getenv("YFME_KEYSTORE")?.takeIf { it.isNotEmpty() }?.let { path ->
            create("own") {
                storeFile = file(path)
                storePassword = System.getenv("YFME_KEYSTORE_PASSWORD")
                keyAlias = System.getenv("YFME_KEY_ALIAS")
                keyPassword = System.getenv("YFME_KEY_PASSWORD")
            }
        }
    }

    defaultConfig {
        applicationId = "io.github.qap1.yfme"
        minSdk = 24
        targetSdk = flutter.targetSdkVersion
        // Uses the version code from pubspec.yaml. When using split APKs, 1000 * ABI_VERSION
        // is added automatically by Flutter. (https://developer.android.com/studio/build/configure-apk-splits#configure-APK-versions)
        // You can force using the value of versionCode by specifying the `-P force-version-code-ignoring-abi=true`
        // flag during build.
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    buildTypes {
        release {
            // yfme is given out as a file, not through a store. With YFME_KEYSTORE set, the maker's own key
            // signs it, so that updates install over it. Without it, this machine's debug key does.
            signingConfig = signingConfigs.findByName("own") ?: signingConfigs.getByName("debug")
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

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.5")
    // Hands copied files to the app they are pasted into. The packages bring a newer one along.
    implementation("androidx.core:core:1.13.1")
}
