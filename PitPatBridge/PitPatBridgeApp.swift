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
    @Environment(\.scenePhase) private var scenePhase

    /// Everything connects right away, but the ride (recording, watch workout, program) only
    /// starts with "Training starten" - on the iPhone or on the watch.
    @State private var program: TrainingProgram?
    @State private var lastRide: Ride?
    @AppStorage("didOnboard") private var didOnboard = false
    /// Offer Pro once, right after onboarding - only if a real bike connected, so the rider
    /// has just seen that it works with their bike.
    /// Paywall the app opens by itself: welcome after onboarding, or once when the trial ends.
    @State private var appPaywall: PaywallView.Reason? = UserDefaults.standard.string(forKey: "shot") == "paywall" ? .welcome : nil
    /// Store screenshots: `-shot history|detail` opens the history tab.
    @State private var tab = ["history", "detail"].contains(UserDefaults.standard.string(forKey: "shot")) ? 1
        : (UserDefaults.standard.string(forKey: "shot") == "settings" ? 2 : 0)

    private var heartRate: Int { heart.isConnected ? heart.bpm : watch.bpm }

    var body: some Scene {
        WindowGroup {
            Group {
                if !didOnboard {
                    OnboardingView(bike: bike, requestHealth: { done in watch.requestHealthAccess(then: done) },
                                   onFinish: {
                                       if bike.isConnected && !bike.isDemo && !store.isPro { appPaywall = .welcome }
                                       withAnimation(.smooth(duration: 0.6)) { didOnboard = true }
                                   })
                        .transition(.opacity.combined(with: .scale(scale: 1.05)))
                } else if session.isActive {
                    ContentView(bike: bike, ftms: ftms, heart: heart, watch: watch, runner: runner,
                                session: session, erg: erg, store: store, onEnd: endTraining)
                } else {
                    TabView(selection: $tab) {
                        ConnectView(bike: bike, ftms: ftms, heart: heart, watch: watch, store: store, custom: custom,
                                    program: $program, onStart: startTraining)
                            .tabItem { Label("Fahren", systemImage: "figure.indoor.cycle") }
                            .tag(0)
                        HistoryView(store: store)
                            .tabItem { Label("Verlauf", systemImage: "chart.xyaxis.line") }
                            .tag(1)
                        SettingsView(bike: bike, ftms: ftms, heart: heart, watch: watch, store: store)
                            .tabItem { Label("Einstellungen", systemImage: "gearshape") }
                            .tag(2)
                    }
                    .tint(Theme.accent)
                    .transition(.opacity)
                    .fullScreenCover(item: $appPaywall) { PaywallView(store: store, reason: $0) }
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
            .fullScreenCover(item: $lastRide) { ride in
                RideSummaryView(ride: ride, store: store) {
                    lastRide = nil
                    watch.closeSummary()
                }
            }
            .onAppear(perform: wire)
            // The watch warms up (live heart rate) only while the app is in front and no ride
            // or summary is showing; coming back to the front opens the watch app again.
            .onChange(of: scenePhase, initial: true) { _, phase in
                switch phase {
                case .active where !session.isActive && lastRide == nil && didOnboard:
                    watch.wantsWarmup = true
                    watch.openWatchApp()
                case .background:
                    watch.wantsWarmup = false
                default: break
                }
            }
            // Store screenshots: no half-finished number transitions in the shot.
            .transaction { if CommandLine.arguments.contains("-storeShots") { $0.disablesAnimations = true } }
        }
    }

    private func startTraining() {
        guard !session.isActive else { return }
        bike.startSession()
        runner.start(program)
        session.start(name: program?.name ?? String(localized: "Freies Fahren"))
        // Demo rides don't start a watch workout (it would land in Health).
        if !bike.isDemo { watch.startWorkout() }
    }

    init() {
        let bike = BikeManager()
        _bike = StateObject(wrappedValue: bike)
        _erg = StateObject(wrappedValue: ErgController(bike: bike))
    }

    private func endTraining() {
        erg.set(nil)
        guard session.isActive else { return }
        runner.stop()
        watch.endWorkout()
        watch.wantsWarmup = false
        lastRide = session.end(save: !bike.isDemo)
        if !bike.isDemo, let lastRide { watch.saveToHealth(lastRide) }
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func setPaused(_ paused: Bool) {
        guard session.isActive, session.isPaused != paused else { return }
        session.togglePause()
        runner.isPaused = paused
    }

    private func wire() {
        // A ride lasts far longer than the auto-lock timeout, and letting the screen lock
        // would suspend the app and tear down both Bluetooth links mid-workout.
        UIApplication.shared.isIdleTimerDisabled = true
        RideSession.endStaleActivities()

        if didOnboard, !["-storeShots", "-appPreview"].contains(where: ProcessInfo.processInfo.arguments.contains) { watch.requestHealthAccess() }

        bike.onTelemetryUpdate = { cadence, watts, speedKmh, _, distanceKm in
            // Free version: the bridge runs 10 min per app session, then MyWhoosh gets no data.
            if ftms.subscriberCount > 0, cadence > 0 { store.countBridgeSecond() }
            if !store.bridgeLocked {
                ftms.updateIndoorBikeData(cadence: cadence, watts: watts, speedKmh: speedKmh, distanceKm: distanceKm)
            }
            watch.sendBikeData(cadence: cadence, watts: watts, speedKmh: speedKmh, distanceKm: distanceKm,
                               resistance: Int(bike.targetResistance),
                               step: runner.stepLabel,
                               stepName: runner.isRunning ? "\(runner.stepIndex)" : nil)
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
            case .running: session.isActive ? setPaused(false) : startTraining()
            case .paused: setPaused(true)
            case .ended: endTraining()
            case .ready: break
            }
        }
        // Digital Crown on the watch.
        watch.onResistanceDelta = { delta in bike.adjustResistance(by: delta) }
        watch.isBikeConnected = { bike.isConnected }

        runner.onResistance = { level in bike.requestResistance(level) }
        runner.onErgTarget = { watts in erg.set(watts) }
        runner.currentWatts = { bike.watts }
        // Zwift/MyWhoosh ERG workouts: hold the power continuously.
        ftms.onTargetPowerRequested = { watts in
            if !runner.controlsResistance { erg.set(watts) }
        }
        runner.isPedaling = { bike.cadence > 0 }
        runner.onStepChange = { session.updateActivity() }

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
        if args.contains("-demo") || args.contains("-demoRide") {
            didOnboard = true
            // The simulator has no Bluetooth: sample entries for the diagnostics section.
            bike.unknownFitnessDevices = ["NAUTILUS B618 [FFF0]", "Spin Bike X3 [1826, 180A]"]
            bike.startDemo()
            if args.contains("-demoRide") {
                program = TrainingProgram.presets.first { $0.id == "pyramid" }!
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
                                 stepName: runner.isRunning ? runner.currentStep?.name : nil,
                                 stepRemaining: runner.stepRemaining)
        }
    }
}
