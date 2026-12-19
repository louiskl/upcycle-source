// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import Foundation
import HealthKit
import WatchConnectivity
import WatchKit

/// Heart rate source and second screen for the iPhone bridge.
///
/// Two phases of one HKWorkoutSession, which only keeps the optical sensor live:
/// - **warm-up**: starts as soon as the app opens, so heart rate is there right away
///   (iPhone start screen, MyWhoosh);
/// - **ride**: from "Training starten" to the end.
/// The watch never saves the workout: the iPhone writes the ride to Health from START to the
/// end (Louis, 3.12.: time spent in the app before START must not count as training).
///
/// Sync with the iPhone: its wish (idle / running / paused) arrives by message and, as a
/// fallback, by application context; this side reports its own state the same way.
final class WorkoutManager: NSObject, ObservableObject {

    enum Phase { case idle, warmup, ride }

    struct Summary {
        let duration: TimeInterval
        let kcal: Double
        let distanceKm: Double
        let avgHeartRate: Int
        let maxHeartRate: Int
        let avgWatts: Int
        let maxWatts: Int
    }

    @Published private(set) var phase = Phase.idle
    @Published var state: HKWorkoutSessionState = .notStarted
    @Published var heartRate = 0
    @Published var avgHeartRate = 0
    @Published var maxHeartRate = 0
    @Published var activeKcal = 0.0
    /// Demo only: fake start for the elapsed time (there is no workout builder).
    static var demoStart: Date?
    @Published var summary: Summary?

    @Published var watts = 0
    @Published var cadence = 0
    @Published var speedKmh = 0.0
    @Published var distanceKm = 0.0
    /// The phone's machine: the workout's sport, cadence label and Health samples.
    @Published var equipment: Equipment = .bike
    @Published var resistance = 0
    /// Treadmill hill in % (from the iPhone).
    @Published var incline = 0.0
    @Published var avgWatts = 0
    @Published var maxWatts = 0
    @Published var programStep: String?
    /// Milestone / split from the iPhone, shown for a few seconds over the workout pages.
    @Published var banner: [String: String]?

    @Published var phoneAlive = false
    @Published var bikeConnected = false
    /// Heart rate write access missing → the workout delivers no heart rate at all.
    @Published var healthDenied = false


    var isActive: Bool { phase == .ride && (state == .running || state == .paused) }
    var isPrepared: Bool { phase == .warmup }

    private let healthStore = HKHealthStore()
    private var session: HKWorkoutSession?
    private(set) var builder: HKLiveWorkoutBuilder?

    private var pendingRide = false
    private var wattsSum = 0
    private var wattsCount = 0
    private var lastZone = 0
    private var lastStepName: String?
    private var lastPhoneMessage = Date.distantPast
    /// Last sign that the iPhone is still in a ride. An iPhone app that was closed mid-ride and
    /// reopened talks again but isn't riding - that must not keep this workout alive forever.
    private var lastRideContact = Date.distantPast
    /// When this ride (not the warm-up) began: decides which "ride over" wishes count.
    private var rideStart: Date?
    /// end() was asked for and is on its way (the pause event is written first).
    private var ending = false
    private var warnedBikeLost = false
    private var hrCount = 0
    private var warmupStart = Date()
    /// The iPhone's latest warm-up wish (true while its app is open on the start screen).
    private var phoneWantsWarmup: Bool?
    private var summaryShownAt: Date?
    /// The iPhone closed its summary before ours appeared: don't show ours at all.
    private var phoneClosedSummary = false
    /// beginCollection failed (no Health access yet) - restart once access is there.
    private var collectFailed = false
    private var restartWarmup = false
    private var hrSum = 0
    private var hrN = 0
    private var kcalTotal = 0.0
    private var kcalBaseline = 0.0
    private var lastError = ""
    private var timer: Timer?

    override init() {
        super.init()
        if WCSession.isSupported() {
            WCSession.default.delegate = self
            WCSession.default.activate()
        }
        checkAuthorization()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.tick() }
    }

    // MARK: - Authorization

    private func checkAuthorization() {
        healthDenied = healthStore.authorizationStatus(for: HKQuantityType(.heartRate)) != .sharingAuthorized
            || healthStore.authorizationStatus(for: HKQuantityType.workoutType()) != .sharingAuthorized
        // A session started before access was granted stays "not authorized" forever.
        guard !healthDenied, collectFailed, session != nil else { return }
        collectFailed = false
        lastError = ""
        if phase == .warmup {
            restartWarmup = true
            session?.end()
        } else if phase == .ride {
            // Rare: ride started without access. Discard and start it again with access.
            pendingRide = true
            phase = .warmup
            session?.end()
        }
    }

    func requestAuthorization() {
        healthStore.requestAuthorization(toShare: HealthAccess.share, read: HealthAccess.read) { [weak self] _, error in
            guard let self else { return }
            DispatchQueue.main.async {
                if let error { self.lastError = "auth: \(error.localizedDescription)" }
                self.checkAuthorization()
                // Access just granted while the app is open: start measuring now.
                if !self.healthDenied, self.phase == .idle { self.startSession(ride: false) }
            }
            if let max = HealthAccess.ageMaxHeartRate(self.healthStore) {
                HeartZones.defaults.set(max, forKey: HeartZones.ageMaxKey)
            }
        }
    }

    // MARK: - Controls

    /// The iPhone opened the app (its start screen wants live heart rate): start the warm-up.
    func prepare(with config: HKWorkoutConfiguration? = nil) {
        if phase == .idle, !healthDenied { startSession(ride: false) } else { reportState() }
    }

    /// Opened by hand or wrist raised: warm up only if the iPhone is on its start screen.
    /// After a ride the watch rests until the iPhone app comes to the front again.
    func appBecameActive() {
        guard summary == nil else { return }
        if WatchRideRules.startsWarmupOnOpen(phoneWants: phoneWantsWarmup, lastContact: lastPhoneMessage, now: Date()) {
            prepare()
        } else {
            reportState()
        }
    }

    /// The iPhone closed its ride summary: close ours too.
    func closeSummary() {
        if summary != nil {
            summary = nil
            summaryShownAt = nil
        } else if phase == .idle {
            phoneClosedSummary = true
        }
    }

    /// "Training starten": the running warm-up session *becomes* the ride. Starting a new
    /// session isn't allowed while the app is in the background (wrist down), so no swap.
    /// The warm-up is marked as a pause, so duration and elapsed time count from here.
    /// `start`: when the iPhone started the ride. The wish can arrive seconds late, and the watch clock
    /// then ran behind the iPhone's (Peter, 14.12.2026: 20 s), so the ride counts from then, never before the warm-up.
    func begin(at start: Date = Date()) {
        switch phase {
        case .ride: return
        case .warmup:
            guard let builder else { return startSession(ride: true) }
            let now = min(max(start, warmupStart), Date())
            phase = .ride
            rideStart = now
            phoneClosedSummary = false
            resetStats()
            kcalBaseline = kcalTotal
            builder.addWorkoutEvents([
                HKWorkoutEvent(type: .pause, dateInterval: DateInterval(start: warmupStart, duration: 0), metadata: nil),
                HKWorkoutEvent(type: .resume, dateInterval: DateInterval(start: now, duration: 0), metadata: nil),
            ]) { _, _ in }
            builder.addMetadata([HKMetadataKeyIndoorWorkout: true]) { _, _ in }
            reportState()
        case .idle:
            startSession(ride: true)
        }
    }

    /// The watch app was quit mid-workout (crash, low memory) and watchOS relaunched it:
    /// pick the running session back up. A recovered warm-up is ended and discarded.
    func recoverActiveWorkout() {
        healthStore.recoverActiveWorkoutSession { [weak self] recovered, error in
            DispatchQueue.main.async {
                guard let self, let recovered, self.session == nil else {
                    if let error { self?.lastError = "recover: \(error.localizedDescription)" }
                    return
                }
                let builder = recovered.associatedWorkoutBuilder()
                builder.dataSource = HKLiveWorkoutDataSource(healthStore: self.healthStore,
                                                             workoutConfiguration: recovered.workoutConfiguration)
                recovered.delegate = self
                builder.delegate = self
                self.session = recovered
                self.builder = builder
                self.state = recovered.state
                // Only rides carry the indoor flag (added at "Training starten").
                let isRide = builder.metadata[HKMetadataKeyIndoorWorkout] != nil
                self.phase = isRide ? .ride : .warmup
                self.rideStart = isRide ? (builder.startDate ?? Date()) : nil
                self.lastPhoneMessage = Date()   // give the iPhone a fresh 10 minutes
                self.lastRideContact = Date()
                if isRide { self.reportState() } else { recovered.end() }
            }
        }
    }

    func togglePause() {
        guard phase == .ride, let session else { return }
        session.state == .running ? session.pause() : session.resume()
    }

    /// `idleSince`: the ride really stopped earlier (iPhone ended it while out of reach, or
    /// went silent). That stretch is marked as a pause, so Health's duration stays right.
    func end(idleSince: Date? = nil) {
        guard phase == .ride, !ending, let session, session.state != .ended, session.state != .stopped else { return }
        ending = true
        guard let idleSince, let builder else { return session.end() }
        builder.addWorkoutEvents([
            HKWorkoutEvent(type: .pause, dateInterval: DateInterval(start: idleSince, duration: 0), metadata: nil),
        ]) { _, _ in DispatchQueue.main.async { session.end() } }
    }

    func changeResistance(by delta: Int) {
        send(["resistanceDelta": delta])
    }

    private func startSession(ride: Bool) {
        guard session == nil else { return }
        lastError = ""   // a new measurement: old errors no longer apply
        ending = false
        let config = HKWorkoutConfiguration()
        config.activityType = equipment.activityType
        config.locationType = .indoor
        do {
            let session = try HKWorkoutSession(healthStore: healthStore, configuration: config)
            let builder = session.associatedWorkoutBuilder()
            builder.dataSource = HKLiveWorkoutDataSource(healthStore: healthStore, workoutConfiguration: config)
            session.delegate = self
            builder.delegate = self
            self.session = session
            self.builder = builder
            phase = ride ? .ride : .warmup
            rideStart = ride ? Date() : nil
            if !ride { warmupStart = Date() } else { phoneClosedSummary = false }
            if ride { resetStats() }
            kcalTotal = 0; kcalBaseline = 0
            let now = Date()
            session.startActivity(with: now)
            builder.beginCollection(withStart: now) { [weak self] ok, error in
                if let error {
                    DispatchQueue.main.async {
                        self?.lastError = "collect: \(error.localizedDescription)"
                        self?.collectFailed = true
                    }
                }
            }
            if ride { builder.addMetadata([HKMetadataKeyIndoorWorkout: true]) { _, _ in } }
        } catch {
            lastError = "session: \(error.localizedDescription)"
        }
    }

    private func resetStats() {
        summary = nil
        avgHeartRate = 0; maxHeartRate = 0; activeKcal = 0
        avgWatts = 0; maxWatts = 0; wattsSum = 0; wattsCount = 0
        lastZone = 0; lastStepName = nil; warnedBikeLost = false
        hrSum = 0; hrN = 0
    }

    /// Same limits as the iPhone (it sends them with every message).
    var heartRateZone: Int { HeartZones.zone(heartRate) }

    // MARK: - Link health

    private func tick() {
        phoneAlive = Date().timeIntervalSince(lastPhoneMessage) < 6
        // Access can be granted outside the app (Health settings) - pick it up here.
        if collectFailed || healthDenied { checkAuthorization() }
        // Diagnostics for the iPhone's Diagnose sheet.
        send(["diag": "phase=\(phase) state=\(state.rawValue) hr=\(heartRate) n=\(hrCount) w=\(watts) bike=\(bikeConnected) denied=\(healthDenied) \(lastError)"])
        // Warm-up is only for live heart rate on the iPhone's start screen: when the iPhone no
        // longer wants it (ride over, app in the background or closed) or after 15 min, stop -
        // so the watch doesn't show a workout (and keep the app in front) that isn't one.
        if phase == .warmup, !ending,
           WatchRideRules.endsWarmup(started: warmupStart, phoneWants: phoneWantsWarmup,
                                     lastContact: lastPhoneMessage, now: Date()) {
            ending = true
            session?.end()
        }
        if let shown = summaryShownAt, Date().timeIntervalSince(shown) > WatchRideRules.summaryMax {
            summary = nil
            summaryShownAt = nil
        }
        if phase == .ride, WatchRideRules.isAbandoned(lastContact: lastRideContact, rideStart: rideStart, now: Date()) {
            lastError = "ended: iPhone silent"
            end(idleSince: lastRideContact)
            return
        }
        guard isActive, state == .running else { return }
        if phoneAlive, !bikeConnected, !warnedBikeLost {
            warnedBikeLost = true
            WKInterfaceDevice.current().play(.failure)
        } else if bikeConnected, warnedBikeLost {
            warnedBikeLost = false
            WKInterfaceDevice.current().play(.success)
        }
    }

    // MARK: - iPhone wishes

    /// Only timestamped, fresh wishes count - a context left over from an earlier ride must
    /// not end a workout started here.
    private func applyDesired(_ payload: [String: Any]) {
        if let kind = (payload["equipment"] as? String).flatMap(Equipment.init(rawValue:)) { equipment = kind }
        guard let raw = payload["desired"] as? String, let at = payload["at"] as? TimeInterval else { return }
        let sent = Date(timeIntervalSince1970: at)
        // "Ride over" counts even when it arrives late, as long as it's about this ride.
        if raw == "idle" {
            guard WatchRideRules.acceptsEnd(sentAt: sent, rideStart: rideStart) else { return }
            return end(idleSince: WatchRideRules.idleSince(sent, rideStart: rideStart, now: Date()))
        }
        guard Date().timeIntervalSince(sent) < WatchRideRules.wishFreshness else { return }
        switch raw {
        case "running":
            // The session's own state, not the published copy: the wish arrives several times (message, context,
            // heartbeat) before the delegate updates `state` ("Unable to perform 'pause' from 'Paused'", 11.12.2026).
            if phase == .ride, session?.state == .paused { session?.resume() } else if phase != .ride { begin(at: sent) }
        case "paused":
            if phase == .ride, session?.state == .running { session?.pause() }
        default: break
        }
    }

    // MARK: - Bike data → live values

    private func recordBikeData(_ m: [String: Any]) {
        guard let watts = m["watts"] as? Int else { return }
        let cadence = m["cadence"] as? Int ?? 0
        let speedKmh = m["speed"] as? Double ?? 0
        let distanceKm = m["distance"] as? Double ?? 0
        self.watts = watts; self.cadence = cadence; self.speedKmh = speedKmh; self.distanceKm = distanceKm
        resistance = m["resistance"] as? Int ?? resistance
        incline = m["incline"] as? Double ?? incline
        updateProgramStep(m["step"] as? String, name: m["stepName"] as? String)
        guard phase == .ride, state == .running else { return }

        if watts > 0 {
            wattsSum += watts; wattsCount += 1
            avgWatts = wattsSum / wattsCount
            maxWatts = max(maxWatts, watts)
        }
    }

    private func updateProgramStep(_ step: String?, name: String?) {
        programStep = step
        if isActive, let name, name != lastStepName, lastStepName != nil, WatchSettings.on(WatchSettings.steps) {
            WKInterfaceDevice.current().play(.start)
        }
        lastStepName = name
    }

    private func updateZoneHaptic() {
        guard isActive else { return }
        let zone = heartRateZone
        if lastZone > 0, zone != lastZone, WatchSettings.on(WatchSettings.zones) {
            WKInterfaceDevice.current().play(zone > lastZone ? .directionUp : .directionDown)
        }
        lastZone = zone
    }

    // MARK: - Sending

    private func send(_ message: [String: Any]) {
        guard WCSession.default.activationState == .activated else { return }
        // Heart rate must not get lost while the iPhone is briefly unreachable (it then came only ~1×/min, Albert
        // 19.12.2026): fall back to the application context, latest value wins, delivered as soon as possible.
        guard WCSession.default.isReachable else { return contextFallback(message) }
        WCSession.default.sendMessage(message, replyHandler: nil) { [weak self] _ in
            DispatchQueue.main.async { self?.contextFallback(message) }
        }
    }

    /// The context is replaced as a whole: keep the last state report in it next to the heart rate.
    private var lastContext: [String: Any] = [:]
    private func contextFallback(_ message: [String: Any]) {
        guard let hr = message["hr"] as? Int, WCSession.default.activationState == .activated else { return }
        lastContext["hr"] = hr
        lastContext["hrAt"] = Date().timeIntervalSince1970
        try? WCSession.default.updateApplicationContext(lastContext)
    }

    /// warm-up → "ready", ride → "running"/"paused", ride over → "ended". By message (fast)
    /// and context (arrives even if the iPhone app wasn't reachable right now).
    private func reportState() {
        let name: String
        switch (phase, state) {
        case (.warmup, _): name = "ready"
        case (.ride, .running): name = "running"
        case (.ride, .paused): name = "paused"
        case (.idle, .ended): name = "ended"
        default: return
        }
        let payload: [String: Any] = ["state": name, "at": Date().timeIntervalSince1970]
        lastContext.merge(payload) { $1 }
        if WCSession.default.activationState == .activated {
            try? WCSession.default.updateApplicationContext(lastContext)
        }
        send(payload)
    }
}

// MARK: - HKWorkoutSessionDelegate

extension WorkoutManager: HKWorkoutSessionDelegate {
    func workoutSession(_ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState,
                        from fromState: HKWorkoutSessionState, date: Date) {
        DispatchQueue.main.async { self.sessionChanged(to: toState, date: date) }
    }

    private func sessionChanged(to toState: HKWorkoutSessionState, date: Date) {
        state = toState
        guard toState == .ended else { return reportState() }

        let endedBuilder = builder
        ending = false
        session = nil
        builder = nil
        if phase == .warmup {
            // Warm-up only existed for live heart rate - never saved.
            endedBuilder?.discardWorkout()
            phase = .idle
            if pendingRide {
                pendingRide = false
                startSession(ride: true)
            } else if restartWarmup {
                restartWarmup = false
                startSession(ride: false)
            }
            return
        }
        phase = .idle
        rideStart = nil
        heartRate = 0
        reportState()
        // Ride time without the warm-up (marked as a pause at "Training starten").
        let duration = endedBuilder?.elapsedTime(at: date) ?? 0
        endedBuilder?.discardWorkout()
        finish(duration: duration)
    }

    func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        DispatchQueue.main.async { self.lastError = "fail: \(error.localizedDescription)" }
    }

    private func finish(duration: TimeInterval) {
        if phoneClosedSummary {
            phoneClosedSummary = false
            return
        }
        summaryShownAt = Date()
        summary = Summary(
            duration: duration,
            kcal: activeKcal,
            distanceKm: distanceKm,
            avgHeartRate: avgHeartRate, maxHeartRate: maxHeartRate,
            avgWatts: avgWatts, maxWatts: maxWatts)
        // Ride over = workout over. No new warm-up: the next "Training starten" opens one.
    }
}

// MARK: - HKLiveWorkoutBuilderDelegate

extension WorkoutManager: HKLiveWorkoutBuilderDelegate {
    func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}

    func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>) {
        let bpmUnit = HKUnit.count().unitDivided(by: .minute())
        let hrType = HKQuantityType(.heartRate)
        if collectedTypes.contains(hrType), let stats = workoutBuilder.statistics(for: hrType),
           let recent = stats.mostRecentQuantity() {
            let bpm = Int(recent.doubleValue(for: bpmUnit).rounded())
            send(["hr": bpm])
            DispatchQueue.main.async {
                self.hrCount += 1
                self.heartRate = bpm
                // Own average/max: the session's statistics include the warm-up.
                if self.isActive, self.state == .running, bpm > 0 {
                    self.hrSum += bpm; self.hrN += 1
                    self.avgHeartRate = self.hrSum / self.hrN
                    self.maxHeartRate = max(self.maxHeartRate, bpm)
                }
                self.updateZoneHaptic()
            }
        }
        let kcalType = HKQuantityType(.activeEnergyBurned)
        if collectedTypes.contains(kcalType),
           let q = workoutBuilder.statistics(for: kcalType)?.sumQuantity() {
            let kcal = q.doubleValue(for: .kilocalorie())
            DispatchQueue.main.async {
                self.kcalTotal = kcal
                if self.phase == .ride { self.activeKcal = max(0, kcal - self.kcalBaseline) }
            }
        }
    }
}

// MARK: - WCSessionDelegate

extension WorkoutManager: WCSessionDelegate {
    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        DispatchQueue.main.async {
            self.reportState()
            HeartZones.adopt(session.receivedApplicationContext)
            self.applyDesired(session.receivedApplicationContext)
        }
    }

    func sessionReachabilityDidChange(_ session: WCSession) {
        if session.isReachable { DispatchQueue.main.async { self.reportState() } }
    }

    func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) {
        DispatchQueue.main.async {
            HeartZones.adopt(context)
            self.applyDesired(context)
        }
    }

    /// Queued "ride over" from the iPhone (arrives even while this app is in the background).
    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        DispatchQueue.main.async {
            WatchSettings.adopt(userInfo)
            self.applyDesired(userInfo)
        }
    }

    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        DispatchQueue.main.async {
            self.lastPhoneMessage = Date()
            if WatchRideRules.isRideContact(message) { self.lastRideContact = Date() }
            self.phoneAlive = true
            if let connected = message["bikeConnected"] as? Bool { self.bikeConnected = connected }
            if let kind = (message["equipment"] as? String).flatMap(Equipment.init(rawValue:)) { self.equipment = kind }
            HeartZones.adopt(message)
            if let wants = message["warmup"] as? Bool { self.phoneWantsWarmup = wants }
            if message["closeSummary"] != nil { self.closeSummary() }
            if let b = message["banner"] as? [String: String], self.phase == .ride {
                self.banner = b
                if WatchSettings.on(WatchSettings.milestones) {
                    WKInterfaceDevice.current().play(.notification)
                }
            }
            // The iPhone decides (its setting or region), so watch and iPhone always agree.
            if let units = message["units"] as? String, units != Units.defaults.string(forKey: Units.key) {
                Units.defaults.set(units, forKey: Units.key)
            }
            self.applyDesired(message)
            self.recordBikeData(message)
        }
    }
}

#if DEBUG
extension WorkoutManager {
    /// Simulator UI check without a bike or a real workout.
    func startDemo() {
        phase = .ride
        state = .running
        phoneAlive = true
        bikeConnected = true
        Self.demoStart = Date().addingTimeInterval(-1_517)
        distanceKm = 12.4
        activeKcal = 286
        programStep = String(localized: "Hart") + " · 0:42 (3/14)"
        // `-demoKind treadmill`: a run at 8 km/h up 2 %.
        if let kind = UserDefaults.standard.string(forKey: "demoKind").flatMap(Equipment.init(rawValue:)) { equipment = kind }
        if equipment == .treadmill {
            incline = 2
            Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                guard let self else { return }
                self.heartRate = Int.random(in: 148...152)
                self.speedKmh = 8 + Double.random(in: -0.05...0.05)
                self.cadence = MachineMath.treadmillCadence(speedKmh: self.speedKmh)
                self.watts = MachineMath.treadmillWatts(speedKmh: self.speedKmh, inclinePercent: self.incline, weightKg: 75)
                self.distanceKm += self.speedKmh / 3600
                self.activeKcal += 0.2
            }
            return
        }
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.heartRate = Int.random(in: 148...152)
            self.cadence = Int.random(in: 86...92)
            self.resistance = 14
            self.watts = Int(0.16 * 14 * Double(self.cadence))
            self.speedKmh = Double(self.cadence) * 0.375
            self.distanceKm += self.speedKmh / 3600
            self.avgWatts = 190; self.maxWatts = 260; self.avgHeartRate = 141; self.maxHeartRate = 158
            self.activeKcal += 0.2
        }
    }
}
#endif
