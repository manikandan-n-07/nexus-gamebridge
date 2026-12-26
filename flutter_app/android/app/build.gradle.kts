import java.util.Properties

plugins {
    id("com.android.application")
    id("kotlin-android")
    id("dev.flutter.flutter-gradle-plugin")
}

val keystorePropsFile = rootProject.file("key.properties")
val keystoreProps = Properties().apply {
    if (keystorePropsFile.exists()) {
        keystorePropsFile.inputStream().use { load(it) }
    }
}

android {
    namespace = "com.nexus.nexus_gamebridge"
    compileSdk = flutter.compileSdkVersion

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.nexus.gamebridge"
        minSdk = 26
        targetSdk = 35
        versionCode = flutter.versionCode
        versionName = flutter.versionName
    }

    signingConfigs {
        val storePath = keystoreProps.getProperty("storeFile") ?: System.getenv("NEXUS_STORE_FILE")
        val storePass = keystoreProps.getProperty("storePassword") ?: System.getenv("NEXUS_STORE_PASSWORD")
        val keyAliasProp = keystoreProps.getProperty("keyAlias") ?: System.getenv("NEXUS_KEY_ALIAS")
        val keyPass = keystoreProps.getProperty("keyPassword") ?: System.getenv("NEXUS_KEY_PASSWORD")
        if (storePath != null && storePass != null && keyAliasProp != null && keyPass != null) {
            val ks = rootProject.file(storePath)
            if (ks.exists()) {
                create("release") {
                    storeFile = ks
                    storePassword = storePass
                    keyAlias = keyAliasProp
                    keyPassword = keyPass
                }
            }
        }
    }

    buildTypes {
        release {
            val releaseSign = signingConfigs.findByName("release")
            signingConfig = releaseSign ?: signingConfigs.getByName("debug")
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
