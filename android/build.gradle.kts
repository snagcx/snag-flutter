group = "cx.snag.flutter"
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

// The native SDK (cx.snag:snag-android) ships inside this plugin until it's on Maven Central. The app resolves the
// plugin's dependencies, so the repository is added to every project. Refresh it from ../../android-sdk with
// `./gradlew :snag:publishReleasePublicationToFlutterPluginRepository`.
val snagRepo = projectDir.resolve("maven")
rootProject.allprojects {
    repositories {
        google()
        mavenCentral()
        // The cx.snag group can come only from that directory, whatever other repositories the app declares.
        exclusiveContent {
            forRepository { maven { url = uri(snagRepo) } }
            filter { includeGroup("cx.snag") }
        }
    }
}

plugins {
    id("com.android.library")
}

android {
    namespace = "cx.snag.flutter"

    compileSdk = 36

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }

    sourceSets {
        getByName("main") {
            java.srcDirs("src/main/kotlin")
        }
        getByName("test") {
            java.srcDirs("src/test/kotlin")
        }
    }

    defaultConfig {
        minSdk = 26 // the native Snag SDK's minimum
    }

    testOptions {
        unitTests {
            isIncludeAndroidResources = true
            all {
                it.useJUnitPlatform()

                it.outputs.upToDateWhen { false }

                it.testLogging {
                    events("passed", "skipped", "failed", "standardOut", "standardError")
                    showStandardStreams = true
                }
            }
        }
    }
}

kotlin {
    compilerOptions {
        jvmTarget = org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17
    }
}

dependencies {
    implementation("cx.snag:snag-android:0.2.12")
}
