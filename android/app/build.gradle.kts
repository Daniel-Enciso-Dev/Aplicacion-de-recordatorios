import java.util.Base64

plugins {
    id("com.android.application")
    // The Flutter Gradle Plugin must be applied after the Android and Kotlin Gradle plugins.
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.danielenciso.recordatorios"
    // flutter_local_notifications y androidx.core 1.19 piden compilar contra Android 37
    compileSdk = 37
    ndkVersion = flutter.ndkVersion

    compileOptions {
        // Requerido por flutter_local_notifications para notificaciones programadas
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        // TODO: Specify your own unique Application ID (https://developer.android.com/studio/build/application-id.html).
        applicationId = "com.danielenciso.recordatorios"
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
        multiDexEnabled = true
    }

    // Firma fija: Google Sign-In reconoce la app por su huella SHA-1, así que
    // todas las compilaciones deben firmarse con la misma llave. En GitHub
    // Actions la llave llega en los secretos ANDROID_KEYSTORE_BASE64 y
    // ANDROID_KEYSTORE_PASSWORD; sin ellos se usa la llave de depuración.
    val keystoreBase64 = System.getenv("ANDROID_KEYSTORE_BASE64")
    val keystorePassword = System.getenv("ANDROID_KEYSTORE_PASSWORD")
    val hasReleaseKey = !keystoreBase64.isNullOrBlank() && !keystorePassword.isNullOrBlank()
    signingConfigs {
        if (hasReleaseKey) {
            create("release") {
                val file = layout.buildDirectory.file("recordatorios.jks").get().asFile
                file.parentFile.mkdirs()
                file.writeBytes(Base64.getMimeDecoder().decode(keystoreBase64))
                storeFile = file
                storePassword = keystorePassword
                keyAlias = System.getenv("ANDROID_KEY_ALIAS") ?: "recordatorios"
                keyPassword = keystorePassword
            }
        }
    }

    buildTypes {
        release {
            signingConfig = signingConfigs.getByName(if (hasReleaseKey) "release" else "debug")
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
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}
