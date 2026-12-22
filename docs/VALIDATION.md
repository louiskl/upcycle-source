# Update validation — 22 December 2026 (source for TestFlight build 40, 1.1)

- `xcodebuild test` on an iOS Simulator in the development repository at this source state: **200 Swift Testing
  tests passed**; Kotlin core `jvmTest` passed; watch target built for the watchOS Simulator (arm64).
  This export was not rebuilt separately. The bike changes were not tested on physical bikes.
- Changed files checked for credentials; none found. Not a full security audit.

# Update validation — 22 December 2026 (source for TestFlight build 39, 1.0.5)

- `xcodebuild test` on an iOS Simulator in the development repository at this source state: **189 Swift Testing
  tests passed**; Kotlin core `jvmTest` passed. This export was not rebuilt separately.
- Changed files checked for credentials; none found. Not a full security audit.

# Update validation — 20 December 2026 (source for TestFlight build 38, 1.0.5)

- `xcodebuild test` on an iOS Simulator in the development repository at this source state: **185 Swift Testing
  tests passed**; Kotlin core `jvmTest` passed; watch target built for the watchOS Simulator (arm64).
  This export was not rebuilt separately.
- Changed files checked for credentials; none found. Not a full security audit.

# Update validation — 19 December 2026 (source for TestFlight build 37, 1.0.5)

- `xcodebuild test` on an iOS Simulator in the development repository at this source state: **183 Swift Testing
  tests passed**. This export was not rebuilt separately.
- Changed files checked for credentials; none found. Not a full security audit.

# Update validation — 18 December 2026 (source for TestFlight build 36, 1.0.5)

- `xcodebuild test` on an iOS Simulator in the development repository at this source state: **180 Swift Testing
  tests passed**; Kotlin core `jvmTest` passed. This export was not rebuilt separately.
- Changed files checked for credentials; none found. Not a full security audit.

# Update validation — 17 December 2026 (source for TestFlight build 35, 1.0.4)

- `xcodebuild test` on an iOS Simulator in the development repository at this source state: **180 Swift Testing
  tests passed**; watch target built for the watchOS Simulator (arm64). This export was not rebuilt separately.
- Changed files checked for credentials; none found. Not a full security audit.

# Update validation — 14 December 2026 (source for TestFlight build 30, 1.0.4)

- `xcodebuild test` on an iOS Simulator in the development repository at this source state: **177 Swift Testing
  tests passed**. This export was not rebuilt separately.
- Changed files checked for credentials; none found. Not a full security audit.

# Update validation — 14 December 2026 (source for TestFlight build 29, 1.0.4)

- `xcodebuild test` on an iOS Simulator in the development repository at this source state: **177 Swift Testing
  tests passed**. This export was not rebuilt separately.
- Changed files checked for credentials; none found. Not a full security audit.

# Update validation — 14 December 2026 (source for TestFlight build 28, 1.0.4)

- `xcodebuild test` on an iOS Simulator in the development repository at this source state: **175 Swift Testing
  tests passed**. This export was not rebuilt separately.
- Changed files checked for credentials; none found. Not a full security audit.

# Update validation — 14 December 2026 (source for App Store version 1.0.3, build 27)

- `xcodebuild test` on an iOS Simulator in the development repository at this source state: **174 Swift Testing
  tests passed**. This export was not rebuilt separately.
- Changed files checked for credentials; none found (only the empty Strava build-setting placeholders). Not a full
  security audit.

# Update validation — 11 December 2026 (source for App Store version 1.0.2, build 20)

- Kotlin core built with Gradle (`assembleUpcycleCoreReleaseXCFramework`): 28 JVM tests passed. Then XcodeGen and Xcode.
- `xcodebuild test` on an iOS Simulator: **167 Swift Testing tests passed**. Watch target built for the
  watchOS Simulator (arm64).
- Changed files checked for credentials; none found. Not a full security audit.

# Update validation — 9 December 2026 (source for App Store version 1.0.1, build 18)

- Kotlin core built with Gradle (`assembleUpcycleCoreReleaseXCFramework`), then XcodeGen and Xcode 27.1.
- `xcodebuild test` on an iOS Simulator: **164 Swift Testing tests passed**. Watch target built for the
  watchOS Simulator (arm64).
- Changed files checked for credentials; none found. Not a full security audit.
- The Android app in the private repository is not distributed yet and is not part of this export.

# Update validation — 2 December 2026 (source for TestFlight build 16)

- Same checks as for build 8 below; `xcodebuild test` on an iOS Simulator: **133 Swift Testing tests passed**.

# Update validation — 1 December 2026 (source for TestFlight build 15)

- Same checks as for build 8 below; `xcodebuild test` on an iOS Simulator: **112 Swift Testing tests passed**.

# Update validation — 30 November 2026 (source for TestFlight build 14)

- Same checks as for build 8 below; `xcodebuild test` on an iOS Simulator: **110 Swift Testing tests passed**.

# Update validation — 30 November 2026 (source for TestFlight build 13)

- Same checks as for build 8 below; `xcodebuild test` on an iOS Simulator: **106 Swift Testing tests passed**.

# Update validation — 30 November 2026 (source for TestFlight build 12)

- Same checks as for build 8 below; `xcodebuild test` on an iOS Simulator: **103 Swift Testing tests passed**.

# Update validation — 30 November 2026 (source for TestFlight build 11)

- Same checks as for build 8 below; `xcodebuild test` on an iOS Simulator: **97 Swift Testing tests passed**.

# Update validation — 29 November 2026 (source for TestFlight build 10)

- Same checks as for build 8 below; `xcodebuild test` on an iOS Simulator: **97 Swift Testing tests passed**.

# Update validation — 29 November 2026 (source for TestFlight build 9)

- Same checks as for build 8 below; `xcodebuild test` on an iOS Simulator: **94 Swift Testing tests passed**.

# Update validation — 29 November 2026 (source for TestFlight build 8)

- XcodeGen generated the project from this export; the iOS Simulator build succeeded
  with Xcode 27.1, including the Watch and widget targets.
- `xcodebuild test` ran on an iOS Simulator: **93 Swift Testing tests passed**.
- Changed files were checked for credentials; none found. Not a full security audit.
- The limits listed below for the first publication still apply.

# Publication validation — 28 November 2026

## Completed

- XcodeGen generated the project from this source export.
- Final arm64 iOS Simulator build succeeded with Xcode 27.1 (27A9275), including
  the embedded Watch and widget targets. This includes the text-only optional
  Strava UI and excludes Strava logo artwork.
- All String Catalogs parsed as JSON; the two Strava labels have seven locale values.
- Relative Markdown links checked, including protocol references.
- Export paths and file types checked; original Git history, credentials, signing
  material, internal project instructions, outreach and App Store Connect records excluded.
- Credential pattern checks and comparison against known local secret values found
  no matches in the selected export. This is not a comprehensive security audit.

## Test execution limitation

The repository includes 92 Swift Testing test definitions. Their execution is
**not reported as passing** for this publication. Test-host execution stalled in
an existing simulator, including an attempt with local ad-hoc signing. An isolated
simulator was then not accepted as an available destination by Xcode. Those runs
were interrupted or unavailable, not successful test runs. Build and test
instructions are in BUILDING.md so the suite can be run in a working environment.

## Not certified by this validation

- Physical-bike compatibility, sensor accuracy or receiving-app interoperability
- Watch behaviour on a physical device
- Compliance of past binaries or App Store distribution conditions
- A complete legal, security or privacy audit

The developer's separate hardware report and its limits are in TESTING.md.
This source release does not include compiled app binaries.
