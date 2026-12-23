// Plain Java on purpose: builds the same in apps on Android Gradle Plugin 8
// (separate Kotlin plugin) and 9 (built-in Kotlin). It uses the core's
// ZtSameSigner and ZtIntents (bz.zerotrust.core): Flutter makes a plugin's
// Android project depend on the plugins its pubspec depends on, here
// zero_trust_core.
group = "dev.sagron.zt_keyboard_pick"
version = "1.0"

buildscript {
    repositories {
        google()
        mavenCentral()
    }
    dependencies {
        classpath("com.android.tools.build:gradle:8.7.3")
    }
}

allprojects {
    repositories {
        google()
        mavenCentral()
    }
}

plugins {
    id("com.android.library")
}

android {
    namespace = "dev.sagron.zt_keyboard_pick"
    compileSdk = 36

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    defaultConfig {
        minSdk = 21
    }
}
