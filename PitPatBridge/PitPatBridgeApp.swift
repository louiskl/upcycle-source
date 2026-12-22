// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import SwiftUI
import WidgetKit

@main
struct PitPatBridgeApp: App {
    @StateObject private var bike: BikeManager
    @StateObject private var erg: ErgController
    @StateObject private var store = ProStore()
    @StateObject private var custom = CustomWorkouts()
    @StateObject private var ftms = FTMSPeripheralManager()
    @StateObject private var heart = HeartRateManager()
    @StateObject private var watch = WatchLink()
    @StateObject private var runner = ProgramRunner()
    @StateObject private var session = RideSession()
    @State private var coach = VoiceCoach()
    @ObservedObject private var siri = SiriStart.shared
    @Environment(\.scenePhase) private var scenePhase

    /// Everything connects right away, but the ride (recording, watch workout, program) only
    /// starts with "Training starten" - on the iPhone or on the watch.
    @State private var program: TrainingProgram?
    @State private var lastRide: Ride?
    /// A ride iOS closed a moment ago: offered to continue.
    @State private var unfinished: Ride?
    @AppStorage("didOnboard") private var didOnboard = false
    @AppStorage("homeEquipment") private var homeKind: Equipment = .bike
    /// The first tab follows the machine: a bike rides, everything else trains.
    private var tabKind: Equipment { bike.isConnected ? bike.equipment : homeKind }
    @State private var showWhatsNew = false
    @State private var showChallenge = false
    /// Offer Pro once, right after onboarding - only if a real bike connected, so the rider
    /// has just seen that it works with their bike.
    /// Paywall the app opens by itself: welcome after onboarding, or once when the trial ends.
    @State private var appPaywall: PaywallView.Reason? = UserDefaults.standard.string(forKey: "shot") == "paywall" ? .welcome : nil
    /// Store screenshots: `-shot history|detail` opens the history tab.
    @State private var tab = ["history", "detail"].contains(UserDefaults.standard.string(forKey: "shot")) ? 1
        : UserDefaults.standard.string(forKey: "shot") == "settings" ? 2
        : UserDefaults.standard.string(forKey: "shot") == "awards" ? 3 : 0

    private var heartRate: Int { heart.isConnected ? heart.bpm : watch.bpm }

    var body: some Scene {
        WindowGroup {
            Group {
                if !didOnboard {
                    OnboardingView(bike: bike, requestHealth: { done in watch.requestHealthAccess(then: done) },
                                   onFinish: {
                                       if bike.isConnected && !bike.isDemo && !store.isPro { appPaywall = .welcome }
                                       UserDefaults.standard.set(WhatsNewView.version, forKey: WhatsNewView.key)   // new users skip it
                                       withAnimation(.smooth(duration: 0.6)) { didOnboard = true }
                                   })
                        .transition(.opacity.combined(with: .scale(scale: 1.05)))
                } else if session.isActive {
                    ContentView(bike: bike, ftms: ftms, heart: heart, watch: watch, runner: runner,
                                session: session, erg: erg, store: store, onEnd: { endTraining() },
                                onDiscard: { endTraining(discard: true) })
                } else {
                    TabView(selection: $tab) {
                        ConnectView(bike: bike, ftms: ftms, heart: heart, watch: watch, store: store, custom: custom,
                                    program: $program,
                                    mayAutoStart: lastRide == nil && unfinished == nil && appPaywall == nil && !showWhatsNew && !showChallenge,
                                    onStart: startTraining)
                            .tabItem { Label { Text(tabKind == .bike ? "Fahren" : "Training") } icon: { Image("Tabs/\(tabKind.icon)") } }
                            .tag(0)
                        HistoryView(store: store)
                            .tabItem { Label { Text("Verlauf") } icon: { Image("Tabs/history") } }
                            .tag(1)
                        TrophyCaseView()
                            .tabItem { Label { Text("Erfolge") } icon: { Image("Tabs/trophy") } }
                            .tag(3)
                        SettingsView(bike: bike, ftms: ftms, heart: heart, watch: watch, store: store)
                            .tabItem { Label { Text("Einstellungen") } icon: { Image("Tabs/settings") } }
                            .tag(2)
                    }
                    .tint(Theme.accent)
                    .transition(.opacity)
                    .fullScreenCover(item: $appPaywall) { PaywallView(store: store, reason: $0) }
                    .sheet(isPresented: $showWhatsNew) { WhatsNewView() }
                    .sheet(isPresented: $showChallenge) { ChallengeSheet(store: store) }
                    .task {
                        // One sheet per launch: the paywall wins, then the update news, then the challenge start.
                        guard WhatsNewView.isDue || ChallengeSheet.introDue else { return }
                        try? await Task.sleep(for: .seconds(0.6))
                        guard appPaywall == nil else { return }
                        if WhatsNewView.isDue { showWhatsNew = true } else { showChallenge = true }
                    }
                    // Trial just ran out (or had run out since the last launch): say so once.
                    .onChange(of: store.trialUsed && !store.isPro, initial: true) { _, over in
                        guard over, !UserDefaults.standard.bool(forKey: "trialEndShown") else { return }
                        UserDefaults.standard.set(true, forKey: "trialEndShown")
                        appPaywall = .trialEnded
                    }
                }
            }
            .preferredColorScheme(.dark)
            .animation(.snappy, value: session.isActive)
            // App Store events: "Winter-Challenge" opens upcycle://challenge → the start tab with its card,
            // "4 Wochen dranbleiben" (Jan 2027) opens upcycle://medals → the medals tab.
            .onOpenURL { url in
                guard !session.isActive, didOnboard else { return }
                if url.host == "medals" { tab = 3 }
                guard url.host == "challenge" else { return }
                tab = 0
                showChallenge = true
            }
            .alert("Training fortsetzen?", isPresented: Binding(get: { unfinished != nil }, set: { if !$0 { unfinished = nil } }),
                   presenting: unfinished) { ride in
                Button("Fortsetzen") { resumeTraining(ride) }
                Button("Beenden", role: .cancel) {
                    EventLog.add("Fahrt nicht fortgesetzt")
                    let ride = RideStore.recoverUnfinished()
                    // A cover opened while the alert is still closing is dropped by SwiftUI.
                    Task { try? await Task.sleep(for: .milliseconds(400)); lastRide = ride }
                }
            } message: { _ in
                Text("Upcycle wurde während deines Trainings geschlossen. Dein Training ist gesichert.")
            }
            .fullScreenCover(item: $lastRide) { ride in
                RideSummaryView(ride: ride, store: store) {
                    lastRide = nil
                    watch.closeSummary()
                }
            }
            .onAppear(perform: wire)
            // The watch warms up (live heart rate) only while the app is in front and no ride
            // or summary is showing - and only if the watch app is open. Opening it from here would
            // start our workout session, which ends any other workout on the watch (a walk).
            .onChange(of: scenePhase, initial: true) { _, phase in
                EventLog.add("App: \(phase)")
                switch phase {
                case .active where !session.isActive && lastRide == nil && didOnboard:
                    watch.wantsWarmup = true
                case .background:
                    watch.wantsWarmup = false
                default: break
                }
                if phase == .active { bike.idle(false); if session.elapsed == 0 { RideCloud.shared.start() } }
            }
            // No ride and no ride app for 3 min in the background: free the bike, let the iPhone sleep.
            .task(id: scenePhase) {
                guard scenePhase == .background else { return }
                try? await Task.sleep(for: .seconds(180))
                guard !Task.isCancelled, !session.isActive, ftms.subscriberCount == 0 else { return }
                bike.idle(true)
            }
            // Siri: to the start tab, ConnectView starts once the machine is there. Mid-ride there's nothing to start.
            .onChange(of: siri.requestedAt, initial: true) { _, at in
                guard at != nil else { return }
                if session.isActive || !didOnboard { siri.requestedAt = nil } else { tab = 0 }
            }
            .onChange(of: session.isActive) { siri.requestedAt = nil }
            .onChange(of: ftms.subscriberCount) { _, n in if n > 0 { bike.idle(false) } }
            // Store screenshots: no half-finished number transitions in the shot.
            .transaction { if CommandLine.arguments.contains("-storeShots") { $0.disablesAnimations = true } }
        }
    }

    private var coachOn: Bool { store.isPro && VoiceCoach.enabled }

    private func startTraining() {
        guard !session.isActive else { return }
        bike.idle(false)
        bike.startSession()
        runner.start(program)
        let ghost = store.isPro && GhostRace.enabled
            ? GhostRace.pick(programId: program?.id, from: RideStore.all()).flatMap { RideStore.load($0.id) } : nil
        session.start(name: program?.name ?? (bike.equipment == .bike ? String(localized: "Freies Fahren") : bike.equipment.title), programId: program?.id, backup: !bike.isDemo, ghost: ghost)
        // Demo rides don't start a watch workout (it would land in Health).
        if !bike.isDemo { watch.startWorkout() }
        EventLog.add("Fahrt gestartet")
    }

    private func resumeTraining(_ ride: Ride) {
        unfinished = nil
        guard !session.isActive else { return }
        bike.startSession(carryKm: ride.distanceKm)
        session.resume(ride)
        // Still running on the watch (closed < 10 min ago): it just carries on; otherwise a new one.
        watch.startWorkout()
        EventLog.add("Fahrt fortgesetzt")
    }

    init() {
        let bike = BikeManager()
        _bike = StateObject(wrappedValue: bike)
        _erg = StateObject(wrappedValue: ErgController(bike: bike))
    }

    /// Simulator check of the Health workout: `-demoToHealth` saves demo rides to Health too.
    #if DEBUG
    static let demoToHealth = ProcessInfo.processInfo.arguments.contains("-demoToHealth")
    #else
    static let demoToHealth = false
    #endif

    /// `discard`: the rider ended without saving (Dietmar, 11.12.2026) – nothing goes to history, Health or Strava.
    /// The Watch never saves its own workout, so ending it there is enough.
    private func endTraining(discard: Bool = false) {
        erg.set(nil)
        guard session.isActive else { return }
        let finished = runner.isFinished
        bike.stopBelt()
        runner.stop()
        coach.stop()
        watch.endWorkout()
        watch.wantsWarmup = false
        lastRide = session.end(save: !bike.isDemo && !discard, completedProgram: finished)
        EventLog.add(discard ? "Fahrt verworfen" : "Fahrt beendet")
        RideCloud.shared.sync()
        if discard { lastRide = nil }
        if !bike.isDemo || Self.demoToHealth, let lastRide { watch.saveToHealth(lastRide) }
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func setPaused(_ paused: Bool) {
        guard session.isActive, session.isPaused != paused else { return }
        session.togglePause()
        runner.isPaused = paused
        if paused { bike.stopBelt() }
    }

    private func wire() {
        // A ride lasts far longer than the auto-lock timeout, and letting the screen lock
        // would suspend the app and tear down both Bluetooth links mid-workout.
        UIApplication.shared.isIdleTimerDisabled = true
        RideSession.endStaleActivities()
        // Rides from 1.0 lack the non-stop time that medals need: fill it in once, off the main thread.
        // iCloud after it: both write the index.
        Task.detached(priority: .utility) { RideStore.backfillDerivedFields(); await RideCloud.shared.start() }
        session.bridgeActive = { ftms.subscriberCount > 0 }
        session.heartFromWatch = { !heart.isConnected && watch.bpm > 0 }
        session.equipment = { bike.equipment }
        watch.equipment = { bike.equipment }
        session.onBanner = { watch.sendBanner($0); if coachOn { coach.say($0) } }
        EventLog.add("App gestartet \(AppLinks.version)")
        ExitReasons.shared.start()
        // iOS closed the app mid-ride: continue if it was just now,
        // otherwise the ride goes into the history and its summary shows.
        let screenshotRun = ["-storeShots", "-appPreview"].contains(where: ProcessInfo.processInfo.arguments.contains)
        if !session.isActive, !screenshotRun, let (ride, savedAt) = RideStore.unfinished() {
            let ago = Date().timeIntervalSince(savedAt)
            EventLog.add("Fahrt war nicht beendet, zuletzt gesichert vor \(Int(ago)) s")
            if ago < RideStore.resumeWindow { unfinished = ride } else { lastRide = RideStore.recoverUnfinished() }
        }
        for (note, event) in [(UIApplication.didReceiveMemoryWarningNotification, "Speicherwarnung"),
                              (UIApplication.willTerminateNotification, "App wird beendet")] {
            NotificationCenter.default.addObserver(forName: note, object: nil, queue: .main) { _ in EventLog.add(event) }
        }

        if didOnboard, !["-storeShots", "-appPreview"].contains(where: ProcessInfo.processInfo.arguments.contains) { watch.requestHealthAccess() }

        bike.onTelemetryUpdate = { cadence, watts, speedKmh, _, distanceKm in
            // Free version: the bridge runs 10 min per app session, then MyWhoosh gets no data.
            if ftms.subscriberCount > 0, cadence > 0 { store.countBridgeSecond() }
            if ftms.equipment != bike.equipment { ftms.equipment = bike.equipment }
            ftms.incline = bike.inclinePercent ?? bike.targetIncline
            ftms.inclineMax = bike.capabilities.inclineRange.upperBound
            if !store.bridgeLocked {
                ftms.updateIndoorBikeData(cadence: cadence, watts: watts, speedKmh: speedKmh, distanceKm: distanceKm)
            }
            watch.sendBikeData(cadence: cadence, watts: watts, speedKmh: speedKmh, distanceKm: distanceKm,
                               resistance: LevelScale.shown(Int(bike.targetResistance)), incline: bike.inclinePercent ?? bike.targetIncline,
                               step: runner.stepLabel,
                               stepName: runner.isRunning ? "\(runner.stepIndex)" : nil)
        }
        bike.releaseBridgeHeartRate = {
            guard !FTMSPeripheralManager.noHeartRate, ftms.heartRateSubscribed else { return false }
            ftms.dropHeartRate()
            return true
        }
        ftms.onResistanceLevelRequested = { level in
            // A training step with a set resistance owns it; MyWhoosh's grade changes would fight it.
            // A grade/level from MyWhoosh means it left ERG mode.
            if !runner.controlsResistance {
                erg.set(nil)
                bike.requestResistance(level)
            }
        }
        heart.onHeartRateUpdate = { bpm in
            ftms.updateHeartRate(bpm)
        }
        watch.onHeartRateUpdate = { bpm in
            // Strap wins when both are present: it's the more accurate sensor.
            if !heart.isConnected { ftms.updateHeartRate(bpm) }
        }
        // Started, paused or ended on the watch → the iPhone follows.
        watch.onWatchStateChange = { state in
            switch state {
            case .running:
                // Watch still on the ride iOS closed on the iPhone: pick that one up.
                if session.isActive { setPaused(false) } else if let ride = unfinished { resumeTraining(ride) } else { startTraining() }
            case .paused: setPaused(true)
            case .ended: endTraining()
            case .ready: break
            }
        }
        // Digital Crown on the watch.
        runner.equipment = { bike.equipment }
        // Crown on the watch: resistance; on a treadmill the hill (never the belt speed – safety).
        watch.onResistanceDelta = { delta in
            if bike.equipment == .treadmill { bike.changeIncline(by: Double(delta) * 0.5) } else { bike.adjustResistance(by: delta) }
        }
        watch.isBikeConnected = { bike.isConnected }

        runner.onResistance = { level in bike.requestResistance(level) }
        runner.onErgTarget = { watts in erg.set(watts) }
        runner.onIncline = { percent in bike.setIncline(percent) }
        runner.currentWatts = { bike.watts }
        // Zwift/MyWhoosh ERG workouts: hold the power continuously.
        ftms.onTargetPowerRequested = { watts in
            if !runner.controlsResistance { erg.set(watts) }
        }
        // Hills from a running app (MyWhoosh, Zwift); a running program's own hill wins.
        ftms.onInclineRequested = { percent in
            if !runner.controlsResistance { bike.setIncline(percent) }
        }
        runner.isPedaling = { bike.cadence > 0 }
        runner.onStepChange = { session.updateActivity(); if coachOn { coach.tick(runner, entered: true) } }
        runner.onTick = { if coachOn { coach.tick(runner, entered: false) } }

        #if DEBUG
        // Simulator check of the UI without a bike: `-demo` fakes telemetry, `-demoRide`
        // also starts a preset ride.
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-sampleHistory"), RideStore.all().isEmpty {
            // Store screenshots: a believable week of rides, all inside this calendar week so the
            // "this week" card isn't empty on a Monday (rides may lie a few days ahead).
            // Oldest first: `save` puts each ride on top of the index.
            let week = Calendar.current.dateInterval(of: .weekOfYear, for: Date())!.start
            let anchor = week.addingTimeInterval(5 * 86_400 + 19 * 3_600)   // Saturday 19:00
            for (day, name, minutes, base) in [(5, String(localized: "Freies Fahren"), 40, 125),
                                               (3, String(localized: "Bergtour"), 60, 140),
                                               (1, TrainingProgram.presets.first { $0.id == "pyramid" }!.name, 30, 150),
                                               (0, String(localized: "Sweet Spot"), 45, 165)] {
                let samples = (0..<minutes * 60).map { t -> Ride.Sample in
                    let wave = sin(Double(t) / 240) * 35 + sin(Double(t) / 37) * 8
                    let w = max(60, base + Int(wave))
                    return .init(t: t, watts: w, cadence: 78 + Int(wave / 6), speed: 24 + wave / 10,
                                 heartRate: 118 + w / 4 + Int(Double(t) / 120), resistance: 8 + Int(wave / 10))
                }
                RideStore.save(Ride(date: anchor.addingTimeInterval(Double(-day * 86_400)), name: name,
                                    distanceKm: Double(minutes) * 0.42, samples: samples))
            }
        }
        if UserDefaults.standard.string(forKey: "shot") == "powertest" {
            // Result card after a power test: 150 W before, 172 W now.
            let p = TrainingPlan.program("ftp-test")!
            var r = Ride(date: Date().addingTimeInterval(-Double(p.totalSeconds)), name: p.name, distanceKm: 14,
                         samples: (0..<p.totalSeconds).map { .init(t: $0, watts: 120 + ($0 / 30) % 90, cadence: 85, speed: 28, heartRate: 150, resistance: 12) })
            r.programId = p.id
            r.completedProgram = true
            let d = UserDefaults.standard
            d.set(150, forKey: SettingsKey.ftpPrevious); d.set(Date(), forKey: SettingsKey.ftpTestedAt); d.set(172, forKey: SettingsKey.ftp)
            Task { try? await Task.sleep(for: .seconds(1)); lastRide = r }
        }
        if args.contains("-samplePlan"), TrainingPlan.load() == nil {
            // Plan screenshots: a "lose" plan in its second week, week 1 ridden.
            let start = Calendar.current.date(byAdding: .day, value: -7, to: TrainingPlan.weekStart())!
            for (day, id) in [(1, "first-ride"), (3, "endurance")] {
                let p = TrainingPlan.program(id)!
                var r = Ride(date: start.addingTimeInterval(Double(day * 86_400 + 18 * 3_600)), name: p.name, distanceKm: 12,
                             samples: (0..<p.totalSeconds).map { .init(t: $0, watts: 130, cadence: 80, speed: 26, heartRate: 128, resistance: 9) })
                r.programId = id
                r.completedProgram = true
                RideStore.save(r)
            }
            TrainingPlan(aim: "lose", perWeek: 2, start: start, days: [3, 5], hour: 18, minute: 30, reminders: true).save()
        }
        if args.contains("-demo") || args.contains("-demoRide") {
            didOnboard = true
            // The simulator has no Bluetooth: sample entries for the diagnostics section.
            bike.unknownFitnessDevices = ["NAUTILUS B618 [FFF0]", "Spin Bike X3 [1826, 180A]"]
            // `-demoKind treadmill|rower`: try another machine.
            bike.startDemo(Equipment(rawValue: UserDefaults.standard.string(forKey: "demoKind") ?? "") ?? .bike)
            // `-siriStart`: as if Siri had been asked before the bike was there.
            if args.contains("-siriStart") { siri.requestedAt = .now }
            if args.contains("-demoRide") {
                program = bike.equipment == .treadmill ? TrainingProgram.treadmillPresets[1] : TrainingProgram.presets.first { $0.id == "pyramid" }!
                startTraining()
            }
        }
        #endif

        bike.onDemoHeartRate = { bpm in
            watch.bpm = bpm
            if bpm > 0, !heart.isConnected { ftms.updateHeartRate(bpm) }
        }

        session.snapshot = {
            RideSession.Snapshot(watts: bike.watts, cadence: bike.cadence, speedKmh: bike.speedKmh,
                                 heartRate: heartRate, resistance: Int(bike.resistance),
                                 distanceKm: bike.distanceKm,
                                 stepName: runner.isRunning ? runner.stepName : nil,
                                 stepRemaining: runner.stepRemaining,
                                 incline: bike.equipment == .treadmill ? bike.inclinePercent ?? bike.targetIncline : nil)
        }
    }
}
