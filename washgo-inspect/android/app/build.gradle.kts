plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.android")
    id("dev.flutter.flutter-gradle-plugin")
}

android {
    namespace = "com.example.helloworld"
    compileSdk = flutter.compileSdkVersion
    ndkVersion = flutter.ndkVersion

    compileOptions {
        isCoreLibraryDesugaringEnabled = true
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        applicationId = "com.washmaster360.app"
        minSdk = flutter.minSdkVersion
        targetSdk = flutter.targetSdkVersion
        versionCode = flutter.versionCode
        versionName = flutter.versionName
        multiDexEnabled = true
    }

    val releaseSigningValues = listOf(
        providers.environmentVariable("WASHGO_RELEASE_KEYSTORE").orNull,
        providers.environmentVariable("WASHGO_RELEASE_KEY_ALIAS").orNull,
        providers.environmentVariable("WASHGO_RELEASE_STORE_PASSWORD").orNull,
        providers.environmentVariable("WASHGO_RELEASE_KEY_PASSWORD").orNull,
    )
    val hasReleaseSigningValues = releaseSigningValues.all { !it.isNullOrBlank() }
    if (releaseSigningValues.any { !it.isNullOrBlank() } && !hasReleaseSigningValues) {
        throw GradleException("Set all WASHGO_RELEASE_* signing variables or leave all unset.")
    }
    if (hasReleaseSigningValues) {
        signingConfigs.create("release") {
            storeFile = file(releaseSigningValues[0]!!)
            keyAlias = releaseSigningValues[1]!!
            storePassword = releaseSigningValues[2]!!
            keyPassword = releaseSigningValues[3]!!
        }
    }

    buildTypes {
        release {
            if (hasReleaseSigningValues) {
                signingConfig = signingConfigs.getByName("release")
            } else {
                logger.lifecycle("Release build will be unsigned; configure WASHGO_RELEASE_* to sign it.")
            }
        }
    }
}

flutter {
    source = "../.."
}

dependencies {
    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")
}
