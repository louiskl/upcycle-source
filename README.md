# Upcycle

An iPhone and Apple Watch app for riding with a compatible exercise bike.
Connect over Bluetooth, follow a workout, see your heart rate and ride history,
or bridge supported bike data to a compatible cycling app.

**[Download on the App Store](https://apps.apple.com/app/id6839647573)** · Website: [getupcycle.de](https://getupcycle.de/) ·
[Supported bikes](https://getupcycle.de/bikes.html)

Device support varies. Watts are estimates on bikes
without a power meter; Upcycle does not turn an estimated value into a measurement.

## What is included

- Native SwiftUI iPhone/iPad interface and watchOS companion
- Free riding, preset and custom workouts, ZWO import, ERG and FTP workflows
- Apple Watch heart rate and Digital Crown resistance controls where supported
- Ride history, Apple Health integration, FIT/TCX export, widgets and Live Activities
- Bluetooth FTMS / Cycling Power / Heart Rate bridging for compatible receivers
- German, English, French, Spanish, Italian, Dutch and Polish localizations
- A free tier and a one-time Pro purchase in the app; source available under GPLv3

Features depend on the bike, connected sensors and receiving app. Direct Strava
upload is disabled when no local credentials are supplied. Estimated-power FTP
and progress values should not be treated as calibrated power-meter measurements.

## QZ acknowledgement

Many of the proprietary Bluetooth protocol notes, device behaviours and reference
data used here were researched from **[qdomyos-zwift (QZ)](https://github.com/cagnulein/qdomyos-zwift)**,
by **Roberto Viola and the QZ contributors**. Thank you for the years of work
reverse-engineering and maintaining device support.

This project does not claim that those protocols were independently reverse-engineered.
See [NOTICE](NOTICE), [source provenance](docs/PROVENANCE.md) and the
[protocol notes](docs/protocols/README.md) for attribution and reference files.

## Build

Requires macOS, Xcode 27.1 or later and [XcodeGen](https://github.com/yonaskolb/XcodeGen).
Deployment targets are iOS 18 and watchOS 11. The app has no Swift package,
CocoaPods or Carthage dependency to fetch.

```sh
xcodegen generate
open PitPatBridge.xcodeproj
```

See [BUILDING.md](docs/BUILDING.md) for simulator tests, device signing and optional
configuration. Never commit local credentials or signing keys.

## Compatibility and tests

The developer reports successful use with their own PitPat and standard-FTMS
bikes, including Watch heart rate and a cycling-app connection. Exact model,
firmware and receiver details have not yet been published; this is not a claim
that all FTMS or PitPat models work. Most other proprietary drivers are **beta**.
See [TESTING.md](docs/TESTING.md) for the test matrix and how to report a result.

Support and compatibility: https://louiskl.github.io/upcycle-site/bikes.html

## License

**GNU General Public License, version 3 only (GPL-3.0-only).** See [LICENSE](LICENSE)
for the complete terms, including redistribution, modification and warranty.
Commercial distribution is permitted subject to those terms. Third-party product
names identify compatibility only; no endorsement or affiliation is implied.

This repository publishes source, not an App Store binary. Source publication is
not a certification of Apple-distribution compliance. See [CONTRIBUTING.md](CONTRIBUTING.md)
and [CHANGELOG.md](CHANGELOG.md).
