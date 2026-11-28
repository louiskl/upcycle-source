# Testing and compatibility

## Hardware status at publication (28 November 2026)

| Setup | Evidence | Limits |
|---|---|---|
| Developer's PitPat bike | Developer reports working values, controls, Watch heart rate and cycling-app connection | Exact model, firmware, app build, duration and receiver app not yet recorded publicly |
| Developer's standard-FTMS bike | Same developer report | One tested device does not confirm every FTMS implementation |
| Other proprietary drivers | Implemented from protocol research; marked beta in code | Not broadly hardware-verified |
| FTMS simulator | `Tools/FTMSSimulator.swift` available | Exercises packet/control handling, not real-device interoperability |

The report above is a developer report, not an independent certification.

## Unit and build checks

See BUILDING.md. Pure packet parsers and command builders are covered by the
existing test target. Passing those tests does not validate a real device,
physiological accuracy, Bluetooth background behaviour or a receiver app.
The publication validation results are recorded in `docs/VALIDATION.md`.

## Report a device result

Record exact manufacturer/model, firmware if known, app version/build, iOS and
watchOS versions if relevant, receiver app/device, test duration and connection
failures. State separately whether cadence, measured/estimated power, manual
resistance control, target-power control, heart rate and reconnection work.
Only test control features your equipment supports; changes must be intentional.

Use the in-app report function or a GitHub issue. Review diagnostics before
publishing them: remove personal identifiers and private health information.
Never submit API keys or signing files. Unknown-device reports are useful but
are not a promise that a new driver can be added from one report alone.
