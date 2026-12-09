# Upcycle core (Kotlin Multiplatform)

The bike logic without Bluetooth, ported 1:1 from the iOS app: bike protocols (bytes in → reading,
command → bytes), FTMS/CPS/CSC parsing, watt/speed/distance estimation, ERG, training programs + .zwo
import, FTMS bridge packets, ride statistics, TCX/FIT export, heart-rate zones.
Targets: JVM (tests), iosArm64, iosSimulatorArm64, and Android (only when the Android SDK is present:
`ANDROID_HOME` or `sdk.dir` in `local.properties`).

```bash
export JAVA_HOME=/opt/homebrew/opt/openjdk/libexec/openjdk.jdk/Contents/Home
./gradlew jvmTest                  # shared vectors + logic tests
./gradlew iosSimulatorArm64Test    # same common tests natively
./gradlew :android:assembleDebug   # the Android app (../android), needs the Android SDK
```

Android SDK (once; the licence is Louis' to accept):
```bash
S=/opt/homebrew/share/android-commandlinetools/cmdline-tools/latest/bin/sdkmanager; $S --licenses && $S "platform-tools" "platforms;android-36" "build-tools;36.0.0" "emulator" "system-images;android-36;google_apis;arm64-v8a"
export ANDROID_HOME=/opt/homebrew/share/android-commandlinetools
```
Play closed test: `docs/release/ANDROID-PLAY.md`.

## One truth for both apps: `testdata/`
`testdata/*.json` holds 716 cases `{"fn", "args", "out"}`. The **iOS app is the reference**: inputs come
from `tools/vectors.py`, outputs are recorded by the Swift test `PitPatBridgeTests/VectorTests.swift`
(`tools/record.sh`). Both the Swift test and `src/jvmTest/kotlin/VectorTest.kt` check every case.
Cases marked `"swift": false` cover logic that is private in the iOS app (bridge packets, control point,
program levels); their outputs are written in `vectors.py` and only Kotlin runs them.

Changing a protocol: change Swift, run `tools/record.sh`, port to Kotlin until `jvmTest` is green.

Driver connection logic (init, poll, tick, level, ERG) is in `Sessions.kt` behind `SessionLink`; the
platform does GATT and pacing (Android: `android/.../BleLink.kt`).

## Not here (on purpose)
- Localised texts: program and step names are the German source strings (String Catalog keys).
