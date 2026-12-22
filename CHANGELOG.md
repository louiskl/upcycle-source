# Changelog

## 1.1-beta-source.40 — 2026-12-22

Source for TestFlight build 40 (1.1).

- Rides can be shared as a picture, are copied to the rider's own iCloud (without heart rate) and come back after a
  reinstall. Spoken coach (Pro). Start a ride by Siri or a shortcut.
- Level display on the bike's own scale (highest level can be set) and a correction for bikes that report wrong watts.
- iConsole+ over FTMS: a console that only follows the simulation grade is steered step by step to the wanted level
  while the rider pedals, instead of getting one fixed grade.
- Schwinn IC3.5 (FTMS): op `04` is sent as a two-byte level in 0.1 units.
- Merach S15 (FTMS): a level field that is always 0 is no longer taken as a level.
- Cardiofit: when the speed field stays 0 while counters and watts go on, the ride continues with an estimated cadence.
- None of the bike changes above has been confirmed on the physical bike yet.

## 1.0.5-beta-source.39 — 2026-12-22

Source for TestFlight build 39 (1.0.5).

- iConsole+ over FTMS: a console that stays silent while it subscribes to the bridge's heart rate gets a bridge without
  heart-rate service and a reconnect. When the console doesn't follow `04 <level>`, the level is tried × 10 in one byte,
  as sint16 × 10, then as simulation grade; the first format it follows stays for the connection.
- Finnlo TC174 (FTMS): op `04` is sent as level × 10 (the spec's 0.1 units).
- Schwinn IC3.5: the bike's level field (always 100) is ignored instead of being taken as a console change.
- Domyos: the shortened advertising name "Domyos-Bik" is matched.

## 1.0.5-beta-source.38 — 2026-12-20

Source for TestFlight build 38 (1.0.5).

- iConsole+ own-protocol flow corrected: like the console maker's app, every command after the hello carries client and
  meter ID 0 sent as value + 1 (`01 01`); only the hello goes out raw. Target watts on the console itself (A8: watts × 10
  as base-100 digits, each + 1), in that flow only.
- Apple Watch heart rate falls back to the application context while the iPhone is briefly unreachable, instead of being lost.
- Echelon: the bike's level range is read from its A3 answer; levels are mapped only when it is not 1…32.

## 1.0.5-beta-source.37 — 2026-12-19

Source for TestFlight build 37 (1.0.5).

- iConsole+ consoles whose FTMS stays silent are driven with their own protocol the way the console maker's app does it:
  hello, then every command carries the client and meter ID the console answered with; setup one command at a time
  without a resistance level; values every 0.5 s.
- History: "this week", "total", the totals line and "Ø level" are translated in every language.
- FTMS: the resistance range characteristic is logged in the report.

## 1.0.5-beta-source.36 — 2026-12-18

Source for TestFlight build 36 (1.0.5).

- Cardiofit Bluetooth consoles send the HT packet layout; it is now read for them too.
- An iConsole+ console that offers FTMS never gets iConsole commands, even when it was first picked as Toorx; the app
  switches to FTMS right away.
- FTMS: after two unanswered control requests the app writes resistance anyway; the report logs whether the bike allowed
  control and which features it announces.
- Tapping the slide-to-end control nudges the knob to show it has to be slid.

## 1.0.4-beta-source.35 — 2026-12-17

Source for TestFlight builds 31–35 (1.0.4).

- Battery: the font lookup is cached (it ran on every number redraw); after 3 min in the background without a ride or a
  ride app, the bike connection is released and comes back when the app is opened, a ride app subscribes or a ride starts.
- iConsole+ consoles that also speak FTMS never get iConsole commands (they turned the console dark); silent
  iConsole consoles without FTMS get their init again.
- Heart-rate strap choice: automatic, none, or one remembered strap.
- Hold the pause button to end a ride; the ride-app orb stays calm until a ride app was ever connected.
- Extra sensors next to the bike: a cadence sensor and/or power meter replace the bike's cadence/watts while they send.
- "Resistance on the console only" switch per device; − / + next to the ring on iPad and in landscape, VoiceOver adjusts.

## 1.0.4-beta-source.30 — 2026-12-14

Source for TestFlight build 30 (1.0.4).

- Power ring: turn along the arc (clockwise = more) or use the new − / + buttons; swiping still works.
- Cross trainer ridden as a bike: speed and distance from cadence.
- iConsole+ consoles that stay silent on FTMS start with the iConsole protocol on the next connection.
- Apple Watch ride time counts from the iPhone's start; bridge events and Garmin mode in the problem report.

## 1.0.4-beta-source.29 — 2026-12-14

Source for TestFlight build 29 (1.0.4).

- Garmin mode: power measurement readable, as Garmin watches read it while pairing.
- Auto-Watt the rider switched off stays off through a program; workout editor edit mode without flicker.
- FTMS: a silent bike-only console gets control + start once after 5 s (like QZ); iConsole+ treadmills.
- Strava only in TestFlight builds until Strava raises its athlete limit; report lists all Bluetooth names.

## 1.0.4-beta-source.28 — 2026-12-14

Source for TestFlight build 28 (1.0.4).

- FTMS cross trainer data split over several packets: cadence and power are held between packets (JC303 bikes).
- A program no longer switches off Auto-Watt the rider turned on.
- Device sheet: sections, segmented demo choice, "This is a bike" switch for machines reporting as cross trainers.

## 1.0.3-source — 2026-12-14

Source for App Store version 1.0.3 (build 27).

- iConsole+ consoles (Hammer, cardiostrong, Taurus, Toorx): FTMS first, automatic switch to the iConsole protocol in
  both directions; iConsole+, Skandika and Horizon GR7 no longer marked beta.
- New (beta): SmartRow rowers (protocol from QZ `smartrowrower`), with tests.
- Bridge: Garmin mode (Cycling Power only, so Garmin watches pair it as a power meter).
- End a ride without saving; machines sending bike and cross trainer data count as bikes; plant sensor
  "Flower care" no longer matched as a bike; "Rate Upcycle" in Help.

## 1.0.2-source — 2026-12-11

Source for App Store version 1.0.2 (build 20).

- Bikes: Skandika (Morpheus) sends values again; Horizon GR7 keeps cadence across its split data packets; standard
  FTMS bikes no longer drop cadence and watts to 0 between packets.
- Bike matching and driver fixes from user reports (Flywheel, machine drivers, cycling sensors).
- Apple Watch: ride rules and status fixes.
- Tests: driver and equipment cases from real user packets.

## 1.0.1-source — 2026-12-09

Source for App Store version 1.0.1 (build 18).

- New equipment (beta): treadmills and walking pads, rowers and ellipticals – same app and design, with treadmill
  safety (speed only changes on tap, pause/end stops the belt).
- Pro: 4-week training plans with set days and reminders, race against your own best ride (also on Apple Watch),
  arrangeable ride tiles, alternative app icons. New history with personal insights and "Your power".
- Shared Kotlin Multiplatform core (`core/`): bike protocols, FTMS bridge packets, power estimation, programs and
  ride statistics; the iOS app links it as `UpcycleCore.xcframework`. `core/testdata/` holds cross-checked vectors.
- Apple Health: the iPhone saves every workout with pauses; device-specific values (walking/running, rowing).
- Apple Watch: the iPhone no longer opens the Watch app on its own; resuming after a call counts the gap;
  problem reports include the Watch status line.
- Device-neutral wording ("workout" instead of "ride") in 7 languages.

## 1.0.0-beta-source.10 — 2026-12-02

Source for TestFlight build 16 (version 1.0.1 work).

- Medals: 29 achievements computed from the saved rides (also retroactive), an Awards tab, the medal shown in the
  ride summary. Weekly goal and streak on the start tab; Winter Challenge (20 rides, 14 Dec 2026 – 6 Jan 2027) with
  its own page, deep link `upcycle://challenge` and a time-limited Pro price as reward (second non-consumable).
- During a ride: split per km/mile with trend, milestones every 5 km and every 10 min, km-medal hints – on iPhone
  and Apple Watch, can be switched off.
- Apple Watch settings (haptics, crown, first page), synced with the iPhone.
- A ride iOS closed mid-way is backed up every 30 s and can be continued at launch; event log for problem reports.
- New look: brand tokens (Barlow Condensed numbers, OFL), own icon set instead of SF Symbols on the main screens,
  calmer ride screen, gamified onboarding (goal + level questions, weekly goal, setup progress).
- Deployment target iOS 17 / watchOS 10. 133 unit tests.

## 1.0.0-beta-source.9 — 2026-12-01

Source for TestFlight build 15.

- Apple Watch ends with the iPhone: the iPhone's heartbeat (every 2 s) now repeats "ride over" with the time it was
  said, and the end is also queued with `transferUserInfo`. Before, the heartbeat carried no time and the watch
  ignored it, so a lost end message left the watch riding (tester report on a Schwinn 170).
- Only heartbeats from an iPhone that is in a ride keep the watch workout alive: after the iPhone app was closed and
  reopened mid-ride, the watch ends the workout after 10 minutes.
- Schwinn 170/270 no longer marked beta (confirmed by a tester). The cycling-app hint says the bridge may show up as
  "Upcycle Bike" or under the iPhone's name. 112 unit tests.

## 1.0.0-beta-source.8 — 2026-11-30

Source for TestFlight build 14.

- All 33 bike drivers compared line by line with QZ (`docs/protocols/AUDIT-QZ.md`). Fixed: FitShow/Merach speed and
  distance stayed at 0; Merach S28/S36C and other FTMS models now use QZ's resistance-level mode and ranges;
  Echelon power from QZ's measured watt table; Skandika X-2000 variant; NPE "BIKE n" devices; distance integrated
  from speed for Domyos, Yesoul, Echelon and Sole, as QZ does. See `docs/PROVENANCE.md` for what was taken from QZ.
- Health onboarding hint matches the iOS 27 permission sheet. 110 unit tests.

## 1.0.0-beta-source.7 — 2026-11-30

Source for TestFlight build 13.

- Apple Watch follows the iPhone: the warm-up session (live heart rate before a ride) runs
  only while the iPhone app is in front on its start screen; it ends when the app goes to the
  background, after a ride, after 30 s without the iPhone or after 15 minutes. After a ride the
  watch rests, and its summary closes together with the iPhone's (or after 2 minutes).
- PitPat: distance is integrated from the bike's speed; bytes 7-8 are not an odometer.
  106 unit tests.

## 1.0.0-beta-source.6 — 2026-11-30

Source for TestFlight build 12.

- Schwinn 170/270 rewritten after the protocol verified against the console by
  ha-schwinn-bike (MIT): level from the workout packet, cadence from the bike clock, start
  command on the control characteristic, motion packet (speed in mph, power, distance),
  cadence and speed drop to 0 when the cranks stop.
- Distance is integrated from speed for bikes that send no distance of their own.
- Units can be chosen in Settings (automatic, km, miles), shared with widgets and watch.
- Apple Health: the iPhone asks once for everything the watch needs too, explains
  "Turn On All" beforehand and detects when calories or heart rate stayed off.
- Heart rate zones: max heart rate automatic or manual, optional own limits; the iPhone sends
  the limits to the watch so both show the same zone. 103 unit tests.

## 1.0.0-beta-source.5 — 2026-11-30

Source for TestFlight build 11.

- Ride view: metric tiles fill the free space (2×2 large in free rides, one row in programs),
  numbers grow with the tile.
- Home screen in portrait: START becomes a pill above the tab bar when the big button would
  not fit; the bike-app status lights up only once a bike is connected.
- iPhone landscape with a program: timer and pause button no longer clipped.
- History list: full distance and date visible.

## 1.0.0-beta-source.4 — 2026-11-29

Source for TestFlight build 10.

- Live calories in the ride view and on the pause screen.
- Landscape cleanup on iPhone and iPad: equal tile heights, start button clear of the tab
  bar, side-by-side purchase screen, compact program row, shorter start date in ride details.
- Miles and mph where the device's measurement system is not metric (US, UK); data stays in km.
- Apple Watch: a late "ride over" from the iPhone still ends the ride it belongs to (the gap
  counts as a pause), the watch ends a ride after 10 minutes without the iPhone, and an
  active workout is recovered after the watch app quits. 97 unit tests.
- Purchase screen: free bike-app limit is per app launch.

## 1.0.0-beta-source.3 — 2026-11-29

Source for TestFlight build 9.

- Schwinn 170/270: every 17-byte crank packet yields cadence (3 s average), speed from
  cadence and estimated watts until a power packet arrives (a tester's bike showed zeros).
- Ride recording catches up on seconds missed while the app was in the background.
- Without a watch workout, the iPhone saves the ride to Apple Health as an indoor cycling
  workout with active energy and distance.
- Problem reports include the last eight bike packets.

## 1.0.0-beta-source.2 — 2026-11-29

Source for TestFlight build 8.

- Home screen: heart rate and bike-app circles open explanations; section headings;
  free-ride scale explains "∞"; own-workout row below the program cards.
- Settings as a third tab, grouped into you, connections, Health & apps, bike and app.
- Free 7-day Pro trial as a free non-consumable (no subscription), with expiry handling.
- "First Ride" beginner program; 93 unit tests.

## 1.0.0-beta-source.1 — 2026-11-28

- Initial public source snapshot of the pre-release Upcycle app.
- Includes iPhone/iPad, Watch, widgets, localizations, unit tests and XcodeGen configuration.
- Released under GPL-3.0-only with QZ attribution and protocol provenance mapping.
- Includes the editable icon generator and the optional FTMS simulator tool.
- Uses text labels for optional Strava integration; proprietary Strava logo assets
  are excluded from this GPL source release.
- Hardware compatibility remains limited to documented developer reports; other
  proprietary drivers remain beta.

This is a source release, not a claim that the App Store release has shipped or
that this exact tree is the source for every previously distributed beta binary.
