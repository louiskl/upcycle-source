pluginManagement {
    repositories { gradlePluginPortal(); google(); mavenCentral() }
}
dependencyResolutionManagement {
    repositories { google(); mavenCentral() }
}
rootProject.name = "upcycle-core"

// The Android app (step 3) builds on the core; only with the Android SDK present.
if (System.getenv("ANDROID_HOME") != null || file("local.properties").exists()) {
    include(":android")
    project(":android").projectDir = file("../android")
    include(":wear")
    project(":wear").projectDir = file("../wear")
}
