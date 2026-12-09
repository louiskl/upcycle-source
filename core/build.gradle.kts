// Upcycle core: the bike logic without Bluetooth, shared by the Android app and (later) iOS.
import java.util.Properties
import org.jetbrains.kotlin.gradle.plugin.mpp.apple.XCFramework

plugins {
    kotlin("multiplatform") version "2.5.0"
    kotlin("plugin.serialization") version "2.5.0"
    id("com.android.kotlin.multiplatform.library") version "9.5.3" apply false
    id("com.android.application") version "9.5.3" apply false
    kotlin("plugin.compose") version "2.5.0" apply false
}

// The Android target needs the Android SDK (sdk.dir in local.properties or ANDROID_HOME).
// Without it the project still builds and tests on JVM and iOS.
val androidSdk = System.getenv("ANDROID_HOME")
    ?: file("local.properties").takeIf { it.exists() }?.let { f -> Properties().also { it.load(f.inputStream()) }.getProperty("sdk.dir") }
if (androidSdk != null) apply(plugin = "com.android.kotlin.multiplatform.library")

kotlin {
    jvm {
        compilerOptions { jvmTarget.set(org.jetbrains.kotlin.gradle.dsl.JvmTarget.JVM_17) }
    }
    // The iOS app links this as a static framework (UpcycleCore.xcframework), see project.yml.
    val xcf = XCFramework("UpcycleCore")
    listOf(iosArm64(), iosSimulatorArm64()).forEach {
        it.binaries.framework { baseName = "UpcycleCore"; isStatic = true; xcf.add(this) }
    }
    if (androidSdk != null) {
        extensions.configure<com.android.build.api.dsl.KotlinMultiplatformAndroidLibraryTarget>("androidLibrary") {
            namespace = "com.louisklinke.upcycle.core"
            compileSdk = 37
            minSdk = 26
        }
    }

    sourceSets {
        commonMain.dependencies {
            implementation("org.jetbrains.kotlinx:kotlinx-serialization-json:1.13.0")
            api("org.jetbrains.kotlinx:kotlinx-datetime:0.8.0")
        }
        commonTest.dependencies { implementation(kotlin("test")) }
    }
    compilerOptions { optIn.add("kotlin.uuid.ExperimentalUuidApi") }
}
