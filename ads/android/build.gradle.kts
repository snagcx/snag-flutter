group = "cx.snag.flutter.ads"
version = "0.2.18"

buildscript {
    val kotlinVersion = "2.4.20"
    repositories {
        google()
        mavenCentral()
    }

    dependencies {
        classpath("com.android.tools.build:gradle:9.3.1")
        classpath("org.jetbrains.kotlin:kotlin-gradle-plugin:$kotlinVersion")
    }
}

// cx.snag:snag-ads ships inside the snag_flutter plugin's repository (../../android/maven in this git checkout),
// next to cx.snag:snag-android, until it's on Maven Central.
val snagRepo = projectDir.resolve("../../android/maven")
rootProject.allprojects {
    repositories {
        google()
        mavenCentral()
        maven { url = uri(snagRepo); content { includeGroup("cx.snag") } }
    }
}

plugins {
    id("com.android.library")
}

android {
    namespace = "cx.snag.flutter.ads"

    compileSdk = 36

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    sourceSets {
        getByName("main") {
            java.srcDirs("src/main/kotlin")
        }
    }

    defaultConfig {
        minSdk = 26 // the native Snag SDK's minimum
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    // Brings the com.google.android.gms.permission.AD_ID permission.
    implementation("cx.snag:snag-ads:0.2.12")
}
