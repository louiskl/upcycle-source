# Source provenance

Upcycle is a Swift/SwiftUI project with its own app architecture and interface.
Many proprietary bike protocols and device-specific behaviours were researched
using QZ source code. Rewriting in another language does not establish independent
origin. This project is published under GPL-3.0-only with QZ attribution; it does
not rely on a blanket clean-room claim.

The reference QZ revision is `9152fd72e638debfa460b44337ae6488d4778f59`.
The machine-readable mapping in [provenance.json](provenance.json) pins referenced
upstream files and hashes. Existing protocol documents provide further details.
The mapping records sources, not a line-by-line authorship or legal determination.

| Upcycle file | Basis | Protocol notes |
|---|---|---|
| `PitPatBridge/Bike/BikeCandidate.swift` | Upcycle architecture/transport; registry depends on QZ-referenced device implementations | [README](protocols/README.md) |
| `PitPatBridge/Bike/BikeDriver.swift` | Upcycle architecture/transport; registry depends on QZ-referenced device implementations | [README](protocols/README.md) |
| `PitPatBridge/Bike/BikeManager.swift` | QZ-referenced device/protocol knowledge, reimplemented in Upcycle | [README](protocols/README.md), [power-and-erg](protocols/power-and-erg.md) |
| `PitPatBridge/Bike/CyclingSensors.swift` | Bluetooth standard parsers plus QZ-referenced vendor behaviours | [cps](protocols/cps.md), [csc](protocols/csc.md), [npe-keiser](protocols/npe-keiser.md) |
| `PitPatBridge/Bike/DomyosDriver.swift` | QZ-referenced device/protocol knowledge, reimplemented in Upcycle | [domyos](protocols/domyos.md) |
| `PitPatBridge/Bike/EchelonDriver.swift` | QZ-referenced device/protocol knowledge, reimplemented in Upcycle | [echelon](protocols/echelon.md) |
| `PitPatBridge/Bike/FTMSDriver.swift` | QZ-referenced device/protocol knowledge, reimplemented in Upcycle | [ftms](protocols/ftms.md), [renpho](protocols/renpho.md), [domyos](protocols/domyos.md), [schwinn](protocols/schwinn.md), [snode](protocols/snode.md), [fitplus](protocols/fitplus.md) |
| `PitPatBridge/Bike/FitShowDriver.swift` | QZ-referenced device/protocol knowledge, reimplemented in Upcycle | [fitplus](protocols/fitplus.md) |
| `PitPatBridge/Bike/FlywheelDriver.swift` | QZ-referenced device/protocol knowledge, reimplemented in Upcycle | [flywheel](protocols/flywheel.md) |
| `PitPatBridge/Bike/HorizonGR7Driver.swift` | QZ-referenced device/protocol knowledge, reimplemented in Upcycle | [horizon-gr7](protocols/horizon-gr7.md) |
| `PitPatBridge/Bike/KeepDriver.swift` | QZ-referenced device/protocol knowledge, reimplemented in Upcycle | [keep](protocols/keep.md) |
| `PitPatBridge/Bike/LifespanDriver.swift` | QZ-referenced device/protocol knowledge, reimplemented in Upcycle | [lifespan](protocols/lifespan.md) |
| `PitPatBridge/Bike/MCFDriver.swift` | QZ-referenced device/protocol knowledge, reimplemented in Upcycle | [mcf](protocols/mcf.md) |
| `PitPatBridge/Bike/NautilusDriver.swift` | QZ-referenced device/protocol knowledge, reimplemented in Upcycle | [nautilus](protocols/nautilus.md) |
| `PitPatBridge/Bike/PafersDriver.swift` | QZ-referenced device/protocol knowledge, reimplemented in Upcycle | [pafers](protocols/pafers.md) |
| `PitPatBridge/Bike/PitPatDriver.swift` | PitPat protocol with own hardware observations; QZ upstream also referenced; no claim of wholly independent origin |  |
| `PitPatBridge/Bike/ReadOnlyBikeDrivers.swift` | QZ-referenced device/protocol knowledge, reimplemented in Upcycle | [inspire](protocols/inspire.md), [chrono](protocols/chrono.md), [volava](protocols/volava.md), [xcx](protocols/xcx.md), [mepanel](protocols/mepanel.md), [apex](protocols/apex.md) |
| `PitPatBridge/Bike/Schwinn170Driver.swift` | QZ-referenced device/protocol knowledge, reimplemented in Upcycle | [schwinn](protocols/schwinn.md) |
| `PitPatBridge/Bike/SerialBikeDriver.swift` | Upcycle architecture/transport; registry depends on QZ-referenced device implementations | [README](protocols/README.md) |
| `PitPatBridge/Bike/SkandikaDriver.swift` | QZ-referenced device/protocol knowledge, reimplemented in Upcycle | [skandika](protocols/skandika.md) |
| `PitPatBridge/Bike/SmartTrainerDrivers.swift` | QZ-referenced device/protocol knowledge, reimplemented in Upcycle | [technogym](protocols/technogym.md), [cycleops](protocols/cycleops.md), [bkool](protocols/bkool.md), [kettler-c12](protocols/kettler-c12.md) |
| `PitPatBridge/Bike/SoleDriver.swift` | QZ-referenced device/protocol knowledge, reimplemented in Upcycle | [sole](protocols/sole.md) |
| `PitPatBridge/Bike/SportsplusDriver.swift` | QZ-referenced device/protocol knowledge, reimplemented in Upcycle | [sportsplus](protocols/sportsplus.md) |
| `PitPatBridge/Bike/SportstechDriver.swift` | QZ-referenced device/protocol knowledge, reimplemented in Upcycle | [sportstech](protocols/sportstech.md) |
| `PitPatBridge/Bike/ToorxDriver.swift` | QZ-referenced device/protocol knowledge, reimplemented in Upcycle | [toorx](protocols/toorx.md) |
| `PitPatBridge/Bike/UltrasportDriver.swift` | QZ-referenced device/protocol knowledge, reimplemented in Upcycle | [ultrasport](protocols/ultrasport.md) |
| `PitPatBridge/Bike/YesoulDriver.swift` | QZ-referenced device/protocol knowledge, reimplemented in Upcycle | [yesoul](protocols/yesoul.md) |
| `PitPatBridge/FTMSPeripheralManager.swift` | QZ-referenced device/protocol knowledge, reimplemented in Upcycle | [virtual-devices](protocols/virtual-devices.md) |
| `PitPatBridge/BridgeSettings.swift` | QZ-referenced device/protocol knowledge, reimplemented in Upcycle | [power-and-erg](protocols/power-and-erg.md) |

## Boundaries

- The PitPat driver documents hardware behaviours observed with the developer's
  own bike. That is additional evidence, not a claim of wholly independent origin.
- Bluetooth SIG service/characteristic numbers and packet formats describe
  interoperability. QZ-specific quirks and reference data remain attributed.
- The Kinetic SmartControl SDK and its hash table are not shipped or implemented.
  The corresponding research note records that missing implementation.
- Optional Strava integration uses plain text in accordance with factual brand
  references. The original Strava logo graphics are excluded; see
  https://developers.strava.com/guidelines/.
- No QZ binaries, third-party SDK source tree, vendor logos or vendor product photos
  are bundled. App icon drawing source is in `Tools/icon/render.mjs`.
- Hardware confirmation and protocol implementation are different. See
  [TESTING.md](TESTING.md) before interpreting a device as supported.
- Publication of this source does not certify compliance of past binaries, Apple
  distribution terms or third-party rights. Those require separate assessment.

## Additions on 30 November 2026 (QZ audit)

- `PitPatBridge/Bike/EchelonDriver.swift`: the watt table (33 levels × 11 cadence steps) and its interpolation are
  taken **verbatim** from QZ `src/devices/echelonconnectsport/echelonconnectsport.cpp` (default table, data from
  QZ issue #62). QZ copyright holders retain their rights; distributed here under GPL-3.0-only.
- `PitPatBridge/Bike/FTMSDriver.swift`: model list for resistance-level mode, level ranges and ×10 scaling follows
  QZ `src/devices/ftmsbike/ftmsbike.cpp` (`resistance_lvl_mode`, `max_resistance`).
- `PitPatBridge/Bike/SkandikaDriver.swift`: X-2000 variant per QZ `src/devices/skandikawiribike/skandikawiribike.cpp`.
- `PitPatBridge/Bike/CyclingSensors.swift` (NPE): "BIKE n" names and UART level per QZ
  `src/devices/npecablebike/npecablebike.cpp` and `src/devices/bluetooth.cpp`.
- `PitPatBridge/Bike/BikeManager.swift`, Domyos, Yesoul, Echelon, Sole drivers: distance integrated from speed and
  speed derived from cadence where the bike sends none, as QZ does.
- `PitPatBridge/Bike/Schwinn170Driver.swift`: protocol facts from ha-schwinn-bike
  (https://github.com/witoldwitkowski/ha-schwinn-bike, `docs/PROTOCOL.md`, MIT), which itself credits
  TrackMyIndoorWorkout (Apache-2.0). No code copied; field layout reimplemented.
