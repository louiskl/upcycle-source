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
    /// A watch is paired but Upcycle is not installed on it (no automatic app install).
    @Published var watchLacksApp = false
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
    /// The watch measured heart rate during this ride (its samples are already in Health).
    private var watchRecordedRide = false
    private var desired = Desired.idle
    /// When `desired` was last set. Never at launch: a ride started on the watch alone must
    /// not be ended just because the iPhone app opens.
    private var desiredAt = Date.distantPast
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
        sendHeartbeat()
    }

    private func sendHeartbeat() {
        send(WatchRideRules.heartbeat(desired: desired.rawValue, desiredAt: desiredAt,
                                      bikeConnected: isBikeConnected(), warmup: wantsWarmup))
    }

    /// True while the app is in front on its start screen: only then does the watch warm up
    /// (live heart rate before the ride). False after a ride and in the background, so the
    /// watch rests instead of showing a workout that isn't one.
    var wantsWarmup = false {
        didSet { if wantsWarmup != oldValue { sendHeartbeat() } }
    }

    /// The rider closed the ride summary: the watch closes its summary too.
    func closeSummary() {
        send(["closeSummary": true])
    }

    /// Opens the watch app in a prepared workout. Only works while the watch is worn and
    /// unlocked - otherwise watchOS ignores it silently (hence the retry above).
    func openWatchApp() {
        guard HKHealthStore.isHealthDataAvailable(),
              WCSession.default.activationState == .activated,
              WCSession.default.isPaired, WCSession.default.isWatchAppInstalled else { return }
        lastStartAttempt = Date()
        let config = HKWorkoutConfiguration()
        config.activityType = equipment().activityType
        config.locationType = .indoor
        healthStore.startWatchApp(with: config) { _, error in
            if let error { print("[Watch] startWatchApp failed: \(error)") }
        }
    }

    /// The machine in use: the watch workout's sport, its labels, and where the ride lands in Health.
    var equipment: () -> Equipment = { .bike }

    func startWorkout() {
        watchRecordedRide = false
        setDesired(.running)
        // If the watch app isn't open (yet), open it - it picks up "running" from the context.
        if watchState != .ready && watchState != .running { openWatchApp() }
    }
    func endWorkout() { setDesired(.idle) }
    func setPaused(_ paused: Bool) { setDesired(paused ? .paused : .running) }

    private func setDesired(_ value: Desired) {
        desired = value
        desiredAt = Date()
        let payload: [String: Any] = ["desired": value.rawValue, "at": desiredAt.timeIntervalSince1970,
                                      "equipment": equipment().rawValue]
            .merging(HeartZones.message) { a, _ in a }
        try? WCSession.default.updateApplicationContext(payload)
        send(payload)
        // "Ride over" also goes into the queued transfer: watchOS delivers it even when the
        // watch app is in the background and the context update is held back.
        if value == .idle, WCSession.default.activationState == .activated, WCSession.default.isPaired {
            WCSession.default.transferUserInfo(payload)
        }
    }

    /// Needed once for startWatchApp (the watch app asks for its own HR/workout access).
    func requestHealthAccess(then done: @escaping () -> Void = {}) {
        guard HKHealthStore.isHealthDataAvailable() else { return done() }
        // Everything the watch needs too: one sheet on the iPhone instead of a second one on the watch.
        healthStore.requestAuthorization(toShare: HealthAccess.share, read: HealthAccess.read) { [weak self] _, _ in
            DispatchQueue.main.async {
                self?.refreshAgeMaxHeartRate()
                done()
            }
        }
    }

    var healthState: HealthAccess.State { HealthAccess.state(healthStore) }

    /// Stores 220 − age for the heart rate zones (needs the birth date permission).
    func refreshAgeMaxHeartRate() {
        if let max = HealthAccess.ageMaxHeartRate(healthStore) { HeartZones.defaults.set(max, forKey: HeartZones.ageMaxKey) }
    }

    /// The iPhone saves every ride to Apple Health: exactly from START to the end, pauses marked,
    /// with calories, distance, power, cadence, speed and heart rate. The watch only measures
    /// (its own workout is discarded), so time spent in the app before START never counts.
    func saveToHealth(_ ride: Ride) {
        guard HKHealthStore.isHealthDataAvailable(),
              healthStore.authorizationStatus(for: HKQuantityType.workoutType()) == .sharingAuthorized else { return }
        let plan = Self.healthPlan(for: ride)
        let config = HKWorkoutConfiguration()
        config.activityType = ride.kind.activityType
        config.locationType = .indoor
        let builder = HKWorkoutBuilder(healthStore: healthStore, configuration: config, device: .local())
        // Heart rate measured by the watch is already in Health (the watch's own samples).
        let skip: Set<HKQuantityType> = watchRecordedRide ? [HKQuantityType(.heartRate)] : []
        let samples = plan.samples.filter {
            let type = $0.quantityType
            return !skip.contains(type) && healthStore.authorizationStatus(for: type) == .sharingAuthorized
        }
        Task {
            do {
                try await builder.beginCollection(at: plan.start)
                if !samples.isEmpty { try await builder.addSamples(samples) }
                if !plan.events.isEmpty { try await builder.addWorkoutEvents(plan.events) }
                try await builder.addMetadata([HKMetadataKeyIndoorWorkout: true])
                try await builder.endCollection(at: plan.end)
                _ = try await builder.finishWorkout()
            } catch {
                print("[Health] save failed: \(error)")
            }
        }
    }

    struct HealthPlan {
        let start: Date
        let end: Date
        let samples: [HKQuantitySample]
        let events: [HKWorkoutEvent]
    }

    /// What goes into Health for a ride. Samples every 5 s (heart rate, and power, cadence, speed
    /// where Health has them for the machine); a gap of more than 5 s in the ride's seconds is a pause.
    static func healthPlan(for ride: Ride) -> HealthPlan {
        let kind = ride.kind
        let start = ride.date
        let end = start.addingTimeInterval(Double(ride.samples.last?.t ?? ride.duration))
        var samples: [HKQuantitySample] = []
        func add(_ type: HKQuantityType?, _ unit: HKUnit, _ value: Double, _ from: Date, _ to: Date) {
            guard let type else { return }
            samples.append(HKQuantitySample(type: type, quantity: HKQuantity(unit: unit, doubleValue: value), start: from, end: to))
        }
        // Calories and distance in 5 s pieces of riding time: one sample over the whole ride
        // would be cut by Health in proportion to the pauses (3.59 km showed as 3.04).
        let speedSum = ride.samples.reduce(0) { $0 + $1.speed }
        var piece: [Ride.Sample] = []
        func flush() {
            guard let first = piece.first, let lastS = piece.last else { return }
            let from = start.addingTimeInterval(Double(first.t - 1)), to = start.addingTimeInterval(Double(lastS.t))
            let kcal = Double(piece.reduce(0) { $0 + $1.watts }) / 1000
            let share = speedSum > 0 ? piece.reduce(0) { $0 + $1.speed } / speedSum : Double(piece.count) / Double(ride.samples.count)
            if kcal > 0 { add(HKQuantityType(.activeEnergyBurned), .kilocalorie(), kcal, from, to) }
            if ride.distanceKm * share > 0 { add(kind.distanceType, .meterUnit(with: .kilo), ride.distanceKm * share, from, to) }
            piece = []
        }
        for s in ride.samples {
            if let lastS = piece.last, s.t - lastS.t > 1 || piece.count == 5 { flush() }
            piece.append(s)
        }
        flush()
        let perMinute = HKUnit.count().unitDivided(by: .minute())
        var events: [HKWorkoutEvent] = []
        var last: Int?
        for s in ride.samples {
            let at = start.addingTimeInterval(Double(s.t))
            if let last, s.t - last > 5 {
                events.append(HKWorkoutEvent(type: .pause, dateInterval: DateInterval(start: start.addingTimeInterval(Double(last)), duration: 0), metadata: nil))
                // Sample t covers the second (t-1, t]: riding starts again one second before it.
                events.append(HKWorkoutEvent(type: .resume, dateInterval: DateInterval(start: at.addingTimeInterval(-1), duration: 0), metadata: nil))
            }
            last = s.t
            guard s.t % 5 == 0 else { continue }
            if s.heartRate > 0 { add(HKQuantityType(.heartRate), perMinute, Double(s.heartRate), at, at) }
            add(kind.powerType, .watt(), Double(s.watts), at, at)
            if kind == .bike { add(HKQuantityType(.cyclingCadence), perMinute, Double(s.cadence), at, at) }
            add(kind.speedType, .meter().unitDivided(by: .second()), s.speed / 3.6, at, at)
        }
        return HealthPlan(start: start, end: end, samples: samples, events: events)
    }

    /// Forwards bike telemetry (and the current program step) to the watch.
    func sendBikeData(cadence: Int, watts: Int, speedKmh: Double, distanceKm: Double, resistance: Int, incline: Double = 0,
                      step: String?, stepName: String?) {
        var message: [String: Any] = ["cadence": cadence, "watts": watts, "speed": speedKmh, "equipment": equipment().rawValue,
                                      "distance": distanceKm, "resistance": resistance, "incline": incline, "bikeConnected": true,
                                      "units": Units.imperial ? Units.Choice.imperial.rawValue : Units.Choice.metric.rawValue,
                                      "zones": HeartZones.limits]
        if let step { message["step"] = step }
        if let stepName { message["stepName"] = stepName }
        send(message)
    }

    /// A milestone / split banner for the watch (it shows it and taps the wrist).
    func sendBanner(_ b: RideMilestones.Banner) {
        send(["banner": ["title": b.title, "subtitle": b.subtitle, "trailing": b.trailing, "badge": b.badge ?? ""]])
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
        // An "ended" older than the iPhone's latest wish belongs to an earlier ride (e.g. the
        // watch gave up on a ride that was then picked up again on the iPhone).
        let fresh = Date().timeIntervalSince1970 - at < 30
            && !(state == .ended && desired != .idle && at < desiredAt.timeIntervalSince1970)
        let previous = watchState
        let changed = state != previous
        if changed { EventLog.add("Watch: \(raw)") }
        watchState = state
        if state == .running, desired == .running { watchRecordedRide = true }
        let follows = state != .ended || WatchRideRules.phoneFollowsEnd(previousWatchState: previous?.rawValue)
        if changed, canAct, fresh, follows { onWatchStateChange?(state) }
    }
}

extension WatchLink: WCSessionDelegate {
    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        DispatchQueue.main.async {
            self.isPaired = session.isPaired && session.isWatchAppInstalled
            self.watchLacksApp = session.isPaired && !session.isWatchAppInstalled
            self.isReachable = session.isReachable
            self.handleWatchState(session.receivedApplicationContext, canAct: false)
        }
    }

    func sessionWatchStateDidChange(_ session: WCSession) {
        DispatchQueue.main.async {
            self.isPaired = session.isPaired && session.isWatchAppInstalled
            self.watchLacksApp = session.isPaired && !session.isWatchAppInstalled
        }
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
        DispatchQueue.main.async {
            self.handleWatchState(context, canAct: true)
            // Heart rate the watch couldn't send as a message (iPhone briefly unreachable); only if still fresh.
            if let at = context["hrAt"] as? TimeInterval, Date().timeIntervalSince1970 - at < 10,
               let value = context["hr"] as? Int { self.receivedHeartRate(value) }
        }
    }

    /// Watch settings changed on the watch (see `WatchSettings`).
    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        DispatchQueue.main.async { WatchSettings.adopt(userInfo) }
    }

    private func receivedHeartRate(_ value: Int) {
        guard value > 0 else { return }
        lastReading = Date()
        isReceiving = true
        bpm = value
        onHeartRateUpdate?(value)
        // HR flowing means the watch app is up, even if its state report got lost.
        if watchState == nil || watchState == .ended { watchState = .ready }
    }

    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        DispatchQueue.main.async {
            self.handleWatchState(message, canAct: true)
            if let delta = message["resistanceDelta"] as? Int {
                self.onResistanceDelta?(delta)
            }
            if let value = message["hr"] as? Int { self.receivedHeartRate(value) }
            if let diag = message["diag"] as? String {
                if diag != self.diagnostics { print("[Watch] \(diag)") }
                self.diagnostics = diag
            }
        }
    }
}
