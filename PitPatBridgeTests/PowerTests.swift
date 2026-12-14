// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import Foundation
import Testing
@testable import PitPatBridge

struct PowerTests {
    @Test func ergLevelInvertsTheEstimate() {
        // 0.16 × 12 × 85 ≈ 163 W → back to level 12
        #expect(ErgController.level(forWatts: 163, cadence: 85, factor: 0.16, minLevel: 2) == 12)
        // Way too much for the bike → capped at 32; nearly nothing → minimum level
        #expect(ErgController.level(forWatts: 2000, cadence: 60, factor: 0.16, minLevel: 2) == 32)
        #expect(ErgController.level(forWatts: 10, cadence: 100, factor: 0.16, minLevel: 2) == 2)
        #expect(ErgController.level(forWatts: 200, cadence: 0, factor: 0.16, minLevel: 3) == 3)
    }

    @Test func calibrationFactor() {
        #expect(PowerSetupView.factor(watts: 200, level: 12, cadence: 100) == 200.0 / 1200)
        #expect(PowerSetupView.factor(watts: 5000, level: 1, cadence: 60) == 0.40)
        #expect(PowerSetupView.factor(watts: 0, level: 12, cadence: 80) == nil)
    }

    @Test func ftpIs95PercentOfTwentyMinutes() {
        #expect(ProgramRunner.ftp(fromAverageWatts: 220) == 209)
    }

    @Test func ergStepsHaveIntensityForTheGraph() {
        let erg = TrainingProgram.Step(name: "SS", seconds: 60, resistanceDelta: nil, ftpPercent: 0.9)
        let free = TrainingProgram.Step(name: "Frei", seconds: 60, resistanceDelta: nil)
        #expect(erg.intensity != nil)
        #expect(free.intensity == nil)
        #expect(TrainingProgram.presets.contains { $0.steps.contains(where: \.measuresFTP) })
    }

    @MainActor @Test func programKeepsTheRidersOwnAutoWatt() {
        let runner = ProgramRunner()
        var calls: [Int?] = []
        runner.onErgTarget = { calls.append($0) }
        let res = TrainingProgram.Step(name: "R", seconds: 60, resistanceDelta: 2)
        let erg = TrainingProgram.Step(name: "E", seconds: 60, resistanceDelta: nil, ftpPercent: 0.5)
        runner.start(TrainingProgram(id: "t", name: "t", detail: "", steps: [res, res, erg, res]))
        runner.skipStep()                        // resistance step: rider's Auto-Watt untouched
        #expect(calls.isEmpty)
        runner.skipStep()                        // program's own ERG step
        runner.skipStep()                        // back to resistance: the program releases its ERG
        #expect(calls.count == 2 && calls[0] != nil && calls[1] == nil)
        runner.stop()
        #expect(calls.count == 2)
    }

    @MainActor @Test func autoWattSwitchedOffStaysOffThroughTheProgram() {
        let runner = ProgramRunner()
        var calls: [Int?] = []
        runner.onErgTarget = { calls.append($0) }
        let erg = TrainingProgram.Step(name: "E", seconds: 60, resistanceDelta: nil, ftpPercent: 0.5)
        runner.start(TrainingProgram(id: "t", name: "t", detail: "", steps: [erg, erg, erg]))
        #expect(calls.count == 1)
        runner.riderSetErg(on: false)            // Albert: switched off …
        runner.skipStep()                        // … and the next watt step must not switch it back on
        #expect(calls.count == 1)
        runner.riderSetErg(on: true)
        runner.skipStep()
        #expect(calls.count == 2 && calls[1] != nil)
    }

    @Test func startPowerFollowsLevelAndRetestAfterSixWeeks() {
        #expect(Power.startValue(level: "new") < Power.startValue(level: "regular"))
        #expect(Power.startValue(level: "regular") < Power.startValue(level: "sporty"))
        #expect(Power.startValue(level: "") == 150)
        let now = Date()
        #expect(!Power.retestDue(testedAt: nil, now: now))
        #expect(!Power.retestDue(testedAt: now.addingTimeInterval(-41 * 86_400), now: now))
        #expect(Power.retestDue(testedAt: now.addingTimeInterval(-42 * 86_400), now: now))
    }
}

@MainActor
struct ProGateTests {
    @Test func freeVersionGates() {
        let store = ProStore()
        let presets = TrainingProgram.presets
        #expect(!store.requiresPro(nil))
        #expect(!store.requiresPro(.freeRide(minutes: 30)))
        #expect(!store.requiresPro(presets[0]))
        // The first free program is the gentle 20-minute starter, not intervals.
        #expect(presets[0].id == "first-ride" && presets[0].totalSeconds == 20 * 60)
        #expect(!store.requiresPro(presets[1]))
        #expect(store.requiresPro(presets[2]))
        #expect(store.requiresPro(.random(minutes: 30, intensity: 2)))
        #expect(store.requiresPro(presets.first { $0.id == "ftp-test" }))
        #expect(!store.bridgeLocked)
    }

    @Test func trialRunsSevenDaysThenEnds() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let day: TimeInterval = 86_400
        #expect(ProStore.trialEnd(start: nil, owned: false, now: start) == nil)
        #expect(ProStore.trialEnd(start: start, owned: false, now: start + 6.9 * day) == start + 7 * day)
        #expect(ProStore.trialEnd(start: start, owned: false, now: start + 7 * day) == nil)
        // Bought Pro during the trial: no countdown anymore.
        #expect(ProStore.trialEnd(start: start, owned: true, now: start + day) == nil)
    }

    @Test func offerRunsFortyEightHoursAfterTheTrial() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let day: TimeInterval = 86_400
        #expect(ProStore.trialOfferEnd(start: start, owned: false, now: start + 6 * day) == nil)          // trial still on
        #expect(ProStore.trialOfferEnd(start: start, owned: false, now: start + 7.5 * day) == start + 9 * day)
        #expect(ProStore.trialOfferEnd(start: start, owned: false, now: start + 9 * day) == nil)          // offer over
        #expect(ProStore.trialOfferEnd(start: start, owned: true, now: start + 7.5 * day) == nil)
        #expect(ProStore.trialOfferEnd(start: nil, owned: false, now: start) == nil)
    }

    @Test func freeBridgeMinutesStartOverEachDay() {
        #expect(ProStore.bridgeUsedToday(stored: 420, storedDay: "2026-12-8", today: "2026-12-8") == 420)
        #expect(ProStore.bridgeUsedToday(stored: 600, storedDay: "2026-12-8", today: "2026-12-9") == 0)
        #expect(ProStore.bridgeUsedToday(stored: 600, storedDay: nil, today: "2026-12-9") == 0)
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "Europe/Berlin")!
        let late = cal.date(from: DateComponents(year: 2026, month: 12, day: 8, hour: 23, minute: 59))!
        #expect(ProStore.dayKey(late, cal) != ProStore.dayKey(late.addingTimeInterval(120), cal))
    }
}

struct BikePickerTests {
    private func c(_ beta: Bool, _ rssi: Int) -> BikeCandidate {
        BikeCandidate(id: UUID(), name: "x", driverName: "d", isBeta: beta, rssi: rssi)
    }

    @Test func autoConnectOnlyWhenUnambiguous() {
        let pitpat = c(false, -70)
        #expect(BikeManager.obviousChoice([pitpat]) == pitpat.id)
        #expect(BikeManager.obviousChoice([pitpat, c(true, -40)]) == pitpat.id)   // beta never auto
        #expect(BikeManager.obviousChoice([c(true, -40)]) == nil)
        #expect(BikeManager.obviousChoice([c(false, -50), c(false, -60)]) == nil)  // two verified: ask
        #expect(BikeManager.obviousChoice([]) == nil)
    }

    @Test func orderAndSignal() {
        let list = [c(true, -40), c(false, -80), c(false, -55)].sorted(by: BikeCandidate.order)
        #expect(list.map(\.rssi) == [-55, -80, -40])
        #expect(c(false, -55).signalBars == 3)
        #expect(c(false, -95).signalBars == 0)
    }
}

struct DiagnosticsReportTests {
    @Test func reportListsBikesButNoHealthData() {
        let r = DiagnosticsReport(appVersion: "1.0 (1)", system: "iOS 27.0", device: "iPhone15,4",
                                  bikeStatus: "verbunden", driver: "PitPat / DeerRun, Watt geschätzt",
                                  candidates: ["Mindtree-HID → PitPat / DeerRun RSSI -48"],
                                  unknownDevices: [], lastPacket: "[30B] 01 02",
                                  bridge: "nicht verbunden", watch: "ready, erreichbar",
                                  events: "01.12. 18:03:28 App: background\n01.12. 18:14:02 App gestartet 1.0 (16)")
        #expect(r.text.contains("Mindtree-HID"))
        #expect(r.text.contains("App: background"))
        #expect(r.text.contains("Upcycle 1.0 (1)"))
        #expect(!r.text.lowercased().contains("bpm"))
        #expect(!r.text.lowercased().contains("puls"))
    }
}

struct WatchRideRulesTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func lateRideOverStillEndsThisRide() {
        // Sent while the watch was out of reach, arrives 20 minutes later: still counts.
        #expect(WatchRideRules.acceptsEnd(sentAt: start + 1_800, rideStart: start))
        // Left over from the ride before: ignored.
        #expect(!WatchRideRules.acceptsEnd(sentAt: start - 60, rideStart: start))
        #expect(!WatchRideRules.acceptsEnd(sentAt: start + 60, rideStart: nil))
    }

    @Test func silentIPhoneEndsTheRideAfterTenMinutes() {
        let contact = start + 600
        #expect(!WatchRideRules.isAbandoned(lastContact: contact, rideStart: start, now: contact + 9 * 60))
        #expect(WatchRideRules.isAbandoned(lastContact: contact, rideStart: start, now: contact + 11 * 60))
        // Started on the watch without the iPhone ever joining: never cut short.
        #expect(!WatchRideRules.isAbandoned(lastContact: .distantPast, rideStart: start, now: start + 7_200))
    }

    @Test func onlyRealGapsArePaused() {
        let now = start + 3_600
        #expect(WatchRideRules.idleSince(start + 1_800, rideStart: start, now: now) == start + 1_800)
        #expect(WatchRideRules.idleSince(now - 5, rideStart: start, now: now) == nil)
    }
}

struct WatchWarmupRulesTests {
    private let t0 = Date(timeIntervalSince1970: 1_000_000)

    /// Tester report 30.11.: ride ended on the iPhone, watch kept riding. The heartbeat now
    /// repeats "ride over" with its time, so the watch ends at the next contact.
    @Test func heartbeatRepeatsTheEndWithItsTime() {
        let end = t0.addingTimeInterval(1_500)
        let beat = WatchRideRules.heartbeat(desired: "idle", desiredAt: end, bikeConnected: true, warmup: false)
        #expect(beat["desired"] as? String == "idle")
        let at = Date(timeIntervalSince1970: beat["at"] as! TimeInterval)
        #expect(WatchRideRules.acceptsEnd(sentAt: at, rideStart: t0))
        // Arriving 90 s late: the stretch since the end is a pause, not riding.
        #expect(WatchRideRules.idleSince(at, rideStart: t0, now: end.addingTimeInterval(90)) == end)
        // Never-said end (app just launched) doesn't end a ride started on the watch.
        let fresh = WatchRideRules.heartbeat(desired: "idle", desiredAt: .distantPast, bikeConnected: false, warmup: false)
        #expect(!WatchRideRules.acceptsEnd(sentAt: Date(timeIntervalSince1970: fresh["at"] as! TimeInterval), rideStart: t0))
        // "running"/"paused" are not repeated: they'd undo a pause made on the watch.
        #expect(WatchRideRules.heartbeat(desired: "running", desiredAt: end, bikeConnected: true, warmup: false)["desired"] == nil)
        #expect(WatchRideRules.heartbeat(desired: "paused", desiredAt: end, bikeConnected: true, warmup: false)["at"] == nil)
    }

    /// iPhone app closed mid-ride and reopened: it talks again but isn't riding, so it must
    /// not keep the watch workout alive. Bike data alone (sent outside rides too) doesn't count.
    @Test func onlyAnIPhoneInARideKeepsTheWatchRiding() {
        let riding = WatchRideRules.heartbeat(desired: "running", desiredAt: t0, bikeConnected: true, warmup: false)
        let paused = WatchRideRules.heartbeat(desired: "paused", desiredAt: t0, bikeConnected: true, warmup: false)
        let reopened = WatchRideRules.heartbeat(desired: "idle", desiredAt: .distantPast, bikeConnected: true, warmup: true)
        #expect(WatchRideRules.isRideContact(riding))
        #expect(WatchRideRules.isRideContact(paused))
        #expect(!WatchRideRules.isRideContact(reopened))
        #expect(!WatchRideRules.isRideContact(["watts": 150, "cadence": 80, "bikeConnected": true]))
    }

    @Test func warmupFollowsTheIPhone() {
        // iPhone on its start screen, talking: keep warming up.
        #expect(!WatchRideRules.endsWarmup(started: t0, phoneWants: true, lastContact: t0.addingTimeInterval(58), now: t0.addingTimeInterval(60)))
        // Ride over / app in the background: stop at once.
        #expect(WatchRideRules.endsWarmup(started: t0, phoneWants: false, lastContact: t0.addingTimeInterval(59), now: t0.addingTimeInterval(60)))
        // iPhone app closed: stop after 30 s of silence.
        #expect(WatchRideRules.endsWarmup(started: t0, phoneWants: true, lastContact: t0.addingTimeInterval(10), now: t0.addingTimeInterval(45)))
        // Never longer than 15 minutes, even with the iPhone in front.
        #expect(WatchRideRules.endsWarmup(started: t0, phoneWants: true, lastContact: t0.addingTimeInterval(901), now: t0.addingTimeInterval(902)))
    }

    /// Just launched by the iPhone: no message yet, but that's not "silence".
    @Test func freshWarmupIsNotSilence() {
        #expect(!WatchRideRules.endsWarmup(started: t0, phoneWants: nil, lastContact: .distantPast, now: t0.addingTimeInterval(5)))
    }

    @Test func openingTheWatchAppWarmsUpOnlyOnRequest() {
        #expect(WatchRideRules.startsWarmupOnOpen(phoneWants: true, lastContact: t0, now: t0.addingTimeInterval(3)))
        #expect(!WatchRideRules.startsWarmupOnOpen(phoneWants: false, lastContact: t0, now: t0.addingTimeInterval(3)))
        #expect(!WatchRideRules.startsWarmupOnOpen(phoneWants: nil, lastContact: t0, now: t0.addingTimeInterval(3)))
        #expect(!WatchRideRules.startsWarmupOnOpen(phoneWants: true, lastContact: t0, now: t0.addingTimeInterval(60)))
    }
}

struct ProNudgeTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private func pick(_ ride: Int, bridge: Int = 0, locked: Bool = false, plan: String? = nil, last: Date? = nil) -> ProNudge? {
        ProNudge.pick(rideNumber: ride, rideMinutes: 34, bridgeSeconds: bridge, bridgeLimitReached: locked,
                      planProgram: plan, lastShown: last, now: now)
    }

    @Test func showsOnRidesOneThreeFiveThenWeekly() {
        #expect(pick(1) != nil && pick(3) != nil && pick(5) != nil)
        #expect(pick(2) == nil && pick(4) == nil)
        #expect(pick(6, last: now - 3 * 86_400) == nil)            // shown 3 days ago
        #expect(pick(6, last: now - 8 * 86_400) != nil)            // a week has passed
    }

    @Test func saysWhatThisRiderMissed() {
        #expect(pick(1, bridge: 900, locked: true)?.kind == .bridge(minutes: 10, of: 34))
        #expect(pick(1, bridge: 900, locked: false)?.kind == .programs)       // never hit the limit
        #expect(pick(7, last: nil)?.kind == .history(ride: 7))
        #expect(pick(3, plan: "Ausdauer 45")?.kind == .plan("Ausdauer 45"))
    }

    /// Jim, 10.12.: watch "ready" → "ended" 2 s later (warm-up handing over) ended the iPhone ride.
    @Test func watchEndOnlyCountsAfterRiding() {
        #expect(WatchRideRules.phoneFollowsEnd(previousWatchState: "running"))
        #expect(WatchRideRules.phoneFollowsEnd(previousWatchState: "paused"))
        #expect(!WatchRideRules.phoneFollowsEnd(previousWatchState: "ready"))
        #expect(!WatchRideRules.phoneFollowsEnd(previousWatchState: nil))
    }
}

