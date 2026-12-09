# Building Upcycle

## Requirements

- macOS with Xcode 27.1 (the version used for release validation)
- XcodeGen (`brew install xcodegen`)
- Installed iOS and watchOS simulator runtimes for simulator builds
- No app API account is required for the default configuration

## Build the Kotlin core first

The app links the shared Kotlin core as an XCFramework. Build it once before the first Xcode build
(needs a JDK 17+, e.g. `brew install openjdk`):

```sh
cd core && ./gradlew assembleUpcycleCoreReleaseXCFramework && cd ..
```

The Xcode pre-build script rebuilds it afterwards. The core has no x86_64 slice: build the Watch
target for the simulator with `ARCHS=arm64`.

## Generate the project

```sh
xcodegen generate
open PitPatBridge.xcodeproj
```

`project.yml` is the source of truth; the generated Xcode project is ignored.
Targets: PitPatBridge, PitPatBridgeWatch, PitPatBridgeWidgets,
PitPatBridgeWatchWidget and PitPatBridgeTests.

## Build and test in Simulator

Choose an installed iPhone simulator from `xcrun simctl list devices available`.
For example, if an iPhone 17 Pro simulator is installed:

```sh
xcodebuild -project PitPatBridge.xcodeproj -scheme PitPatBridge \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
  -derivedDataPath build/DerivedData CODE_SIGNING_ALLOWED=NO build

xcodebuild -project PitPatBridge.xcodeproj -scheme PitPatBridge \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
  -derivedDataPath build/DerivedData CODE_SIGNING_ALLOWED=YES \
  CODE_SIGN_IDENTITY=- CODE_SIGNING_REQUIRED=NO DEVELOPMENT_TEAM= test
```

Do not force `-sdk iphonesimulator` globally: the embedded watchOS targets need
their own SDK. Destination selection lets Xcode choose SDKs for each target.
Tests use local ad-hoc simulator signing so the test host receives its entitlements.
No original signing identity is required. The iPhone scheme builds embedded targets; actual Watch behaviour still requires
device tests. A simulator cannot prove physical Bluetooth or Watch heart-rate operation.

Debug arguments: `-demo`, `-demoRide`, `-sampleHistory`, `-pro`.
The Pro override is DEBUG-only and is useful for UI checks.

## Signing your own device build

Change DEVELOPMENT_TEAM in `project.yml` to your Apple development team. Replace
bundle identifiers and the application group consistently across `project.yml`,
the entitlements, app group storage and embedded targets. Search for
`com.louisklinke.upcycle` to find the existing identifiers. Then regenerate.
HealthKit, background Bluetooth, Watch pairing and app groups require suitable
capabilities and provisioning. The original developer's signing keys are not included.

## Purchases

`Config/Products.storekit` is a local StoreKit testing configuration. For your
own distributed build you need your own App Store Connect products and identifiers.
This source license does not grant access to the original developer's Apple account.

## Optional Strava integration

`Config/App.xcconfig` supplies empty defaults. If you are developing this optional
integration, copy `Config/Strava.example.xcconfig` to `Config/Strava.xcconfig` and
use your own credentials. The real file is ignored. Client secrets bundled in
mobile apps are not a secure server-side secret store; review the authorization
design before enabling public distribution. Direct upload is off by default.

## Icon source (optional)

The checked-in PNGs are enough to build the app. `Tools/icon/render.mjs` contains
the editable SVG drawing used to produce icon variants. To run that optional tool,
install the Node `playwright` package locally and Google Chrome, then run
`node Tools/icon/render.mjs`. The generator writes to `build/icon/`; neither Node
nor Playwright is a runtime dependency of the app.
