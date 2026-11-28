// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import Foundation
import HealthKit
import WatchConnectivity

/// Apple Watch as a heart rate source and second screen. An Apple Watch can't act as a BLE
/// heart rate strap, so the companion watch app runs a cycling workout (which keeps the HR
/// sensor live, ~1 reading/s) and sends each reading over WatchConnectivity.
///
/// Reliability: `sendMessage` only works while the other side is reachable, which flickers
/// (wrist down, app just launching). So the *state* - what the iPhone wants (idle / running /
/// paused) and what the watch is doing - is also kept in the application context, which
/// watchOS delivers as soon as the link is back. Live values (HR, bike data) stay on
/// `sendMessage`: a lost one is replaced a second later anyway.
final class WatchLink: NSObject, ObservableObject {

    enum WatchState: String { case ready, running, paused, ended }
    enum Desired: String { case idle, running, paused }

    @Published var bpm: Int = 0
    @Published var isReceiving = false
    /// What the watch last reported; nil until the watch app has answered at all.
    @Published var watchState: WatchState?
    @Published var isPaired = false
    @Published var isReachable = false
    /// Status line the watch sends every 2 s (phase, HR count, auth, last error).
    @Published var diagnostics = "–"

    var onHeartRateUpdate: ((Int) -> Void)?
    /// The ride was started, paused or ended on the watch, so the iPhone should follow.
    var onWatchStateChange: ((WatchState) -> Void)?
    /// Digital Crown turned on the watch: change resistance by this many levels.
    var onResistanceDelta: ((Int) -> Void)?
    /// Sent along with every heartbeat so the watch can tell "bike gone" from "link hiccup".
    var isBikeConnected: () -> Bool = { false }

    private let healthStore = HKHealthStore()
    private var desired = Desired.idle
    private var lastReading = Date.distantPast
    private var lastStartAttempt = Date.distantPast
    private var timer: Timer?

    override init() {
        super.init()
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.tick() }
    }

    private func tick() {
        // No reading for 5 s → watch taken off / workout ended, so stop showing a stale value.
        if isReceiving, Date().timeIntervalSince(lastReading) > 5 {
            isReceiving = false
            bpm = 0
        }
        // A ride is wanted but the watch isn't in it yet: keep nudging, startWatchApp is ignored
        // while the watch is off the wrist or locked. Outside a ride, leave the watch alone.
        if desired == .running, watchState != .running, Date().timeIntervalSince(lastStartAttempt) > 20 {
            openWatchApp()
        }
        // Heartbeat: lets the watch know the iPhone (and bike) are alive even when idle.
        send(["bikeConnected": isBikeConnected(), "desired": desired.rawValue])
    }

    /// Opens the watch app in a prepared workout. Only works while the watch is worn and
    /// unlocked - otherwise watchOS ignores it silently (hence the retry above).
    func openWatchApp() {
        guard HKHealthStore.isHealthDataAvailable(),
              WCSession.default.activationState == .activated,
              WCSession.default.isPaired, WCSession.default.isWatchAppInstalled else { return }
        lastStartAttempt = Date()
        let config = HKWorkoutConfiguration()
        config.activityType = .cycling
        config.locationType = .indoor
        healthStore.startWatchApp(with: config) { _, error in
            if let error { print("[Watch] startWatchApp failed: \(error)") }
        }
    }

    func startWorkout() {
        setDesired(.running)
        // If the watch app isn't open (yet), open it - it picks up "running" from the context.
        if watchState != .ready && watchState != .running { openWatchApp() }
    }
    func endWorkout() { setDesired(.idle) }
    func setPaused(_ paused: Bool) { setDesired(paused ? .paused : .running) }

    private func setDesired(_ value: Desired) {
        desired = value
        let payload: [String: Any] = ["desired": value.rawValue, "at": Date().timeIntervalSince1970]
        try? WCSession.default.updateApplicationContext(payload)
        send(payload)
    }

    /// Needed once for startWatchApp (the watch app asks for its own HR/workout access).
    func requestHealthAccess(then done: @escaping () -> Void = {}) {
        guard HKHealthStore.isHealthDataAvailable() else { return done() }
        healthStore.requestAuthorization(toShare: [HKQuantityType.workoutType()], read: []) { [weak self] _, _ in
            DispatchQueue.main.async {
                self?.openWatchApp()
                done()
            }
        }
    }

    /// Forwards bike telemetry (and the current program step) to the watch.
    func sendBikeData(cadence: Int, watts: Int, speedKmh: Double, distanceKm: Double, resistance: Int,
                      step: String?, stepName: String?) {
        var message: [String: Any] = ["cadence": cadence, "watts": watts, "speed": speedKmh,
                                      "distance": distanceKm, "resistance": resistance, "bikeConnected": true]
        if let step { message["step"] = step }
        if let stepName { message["stepName"] = stepName }
        send(message)
    }

    private func send(_ message: [String: Any]) {
        guard WCSession.default.activationState == .activated, WCSession.default.isReachable else { return }
        WCSession.default.sendMessage(message, replyHandler: nil, errorHandler: nil)
    }

    /// Watch state from a message or context. Only fresh reports (< 30 s) may start or end the
    /// iPhone ride - an old context from yesterday must not start a ride at launch.
    private func handleWatchState(_ payload: [String: Any], canAct: Bool) {
        guard let raw = payload["state"] as? String, let state = WatchState(rawValue: raw) else { return }
        let at = payload["at"] as? TimeInterval ?? Date().timeIntervalSince1970
        let fresh = Date().timeIntervalSince1970 - at < 30
        let changed = state != watchState
        watchState = state
        if changed, canAct, fresh { onWatchStateChange?(state) }
    }
}

extension WatchLink: WCSessionDelegate {
    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        DispatchQueue.main.async {
            self.isPaired = session.isPaired && session.isWatchAppInstalled
            self.isReachable = session.isReachable
            self.handleWatchState(session.receivedApplicationContext, canAct: false)
            if state == .activated { self.openWatchApp() }
        }
    }

    func sessionWatchStateDidChange(_ session: WCSession) {
        DispatchQueue.main.async { self.isPaired = session.isPaired && session.isWatchAppInstalled }
    }

    func sessionReachabilityDidChange(_ session: WCSession) {
        DispatchQueue.main.async {
            self.isReachable = session.isReachable
            // Link is back: re-send what we want right away instead of waiting for the context.
            if session.isReachable {
                self.send(["desired": self.desired.rawValue, "at": Date().timeIntervalSince1970,
                           "bikeConnected": self.isBikeConnected()])
            }
        }
    }

    func sessionDidBecomeInactive(_ session: WCSession) {}
    func sessionDidDeactivate(_ session: WCSession) { session.activate() }

    func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) {
        DispatchQueue.main.async { self.handleWatchState(context, canAct: true) }
    }

    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        DispatchQueue.main.async {
            self.handleWatchState(message, canAct: true)
            if let delta = message["resistanceDelta"] as? Int {
                self.onResistanceDelta?(delta)
            }
            if let value = message["hr"] as? Int, value > 0 {
                self.lastReading = Date()
                self.isReceiving = true
                self.bpm = value
                self.onHeartRateUpdate?(value)
                // HR flowing means the watch app is up, even if its state report got lost.
                if self.watchState == nil || self.watchState == .ended { self.watchState = .ready }
            }
            if let diag = message["diag"] as? String {
                if diag != self.diagnostics { print("[Watch] \(diag)") }
                self.diagnostics = diag
            }
        }
    }
}
