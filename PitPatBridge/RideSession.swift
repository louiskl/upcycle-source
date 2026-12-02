// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import ActivityKit
import Foundation

/// One ride from "Training starten" to "Beenden": records a sample every second, keeps the
/// moving-time clock (runs only while pedalling and not paused) and drives the Live Activity.
final class RideSession: ObservableObject {

    struct Snapshot {
        var watts = 0, cadence = 0, speedKmh = 0.0, heartRate = 0, resistance = 0, distanceKm = 0.0
        var stepName: String?
        var stepRemaining = 0
    }

    @Published private(set) var isActive = false
    @Published private(set) var isPaused = false
    @Published private(set) var elapsed = 0
    /// Burned so far, counted exactly like `Ride.kcal`, so the summary shows the same number.
    @Published private(set) var kcal = 0.0
    /// Milestone / split banner to show now (iPhone overlay; also sent to the watch via `onBanner`).
    @Published private(set) var banner: RideMilestones.Banner?
    var onBanner: (RideMilestones.Banner) -> Void = { _ in }

    /// Polled every second for the current values.
    var snapshot: () -> Snapshot = { Snapshot() }
    /// A cycling app is connected to the bridge right now.
    var bridgeActive: () -> Bool = { false }
    /// The heart rate comes from the Apple Watch right now.
    var heartFromWatch: () -> Bool = { false }

    private var programId: String?
    private var bridgeSeconds = 0
    private var watchHeartRate = false

    private var name = ""
    private var startDate = Date()
    private var samples: [Ride.Sample] = []
    private var tick = 0
    private var timer: Timer?
    private var activity: Activity<RideActivityAttributes>?
    private var milestones = RideMilestones(priorKm: 0)

    /// Demo rides aren't saved, so they aren't backed up either.
    private var backup = true

    func start(name: String, programId: String? = nil, backup: Bool = true) {
        self.name = name
        self.programId = programId
        self.backup = backup
        bridgeSeconds = 0
        watchHeartRate = false
        startDate = Date()
        samples = []
        tick = 0
        elapsed = 0
        kcal = 0
        banner = nil
        milestones = RideMilestones(priorKm: RideStore.all().reduce(0) { $0 + $1.distanceKm })
        isPaused = false
        isActive = true
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.step() }
        startActivity()
    }

    /// Picks up a ride iOS closed mid-way. The gap (call, app closed) is not recorded.
    func resume(_ ride: Ride) {
        start(name: ride.name, programId: ride.programId)
        startDate = ride.date
        samples = ride.samples
        tick = Int(Date().timeIntervalSince(startDate))
        elapsed = ride.duration
        kcal = ride.kcal
        bridgeSeconds = ride.bridgeSeconds ?? 0
        watchHeartRate = ride.watchHeartRate ?? false
        // Milestones already passed before iOS closed the app: skip them instead of replaying them.
        while milestones.update(elapsed: elapsed, distanceKm: ride.distanceKm, samples: samples) != nil {}
        updateActivity()
    }

    func togglePause() {
        isPaused.toggle()
        updateActivity()
    }

    /// Saves the ride (if it lasted at least a minute of pedalling) and returns it.
    @discardableResult
    func end(save: Bool = true, completedProgram: Bool = false) -> Ride? {
        timer?.invalidate()
        isActive = false
        RideStore.clearUnfinished()
        let snap = snapshot()
        var ride = Ride(date: startDate, name: name, distanceKm: snap.distanceKm, samples: samples)
        ride.programId = programId
        ride.completedProgram = programId == nil ? nil : completedProgram
        ride.bridgeSeconds = bridgeSeconds
        ride.watchHeartRate = watchHeartRate
        endActivity()
        guard ride.duration >= 60 else { return nil }
        // Medals this ride earns (computed over the whole history, see Achievements).
        let goal = UserDefaults.standard.object(forKey: "weeklyGoal") as? Int ?? 3
        let earned = Achievements.evaluate(RideStore.all() + [ride.summary], weeklyGoal: goal).byRide[ride.id] ?? []
        ride.badges = earned.isEmpty ? nil : earned
        // Demo rides are for trying the app: summary yes, but not saved or uploaded.
        guard save else { return ride }
        RideStore.save(ride)
        if UserDefaults.standard.bool(forKey: Strava.autoUploadKey) { Task { await Strava.shared.upload(ride) } }
        return ride
    }

    /// Catches up on wall-clock seconds: in the background (other app open, screen locked)
    /// iOS may hold the timer between Bluetooth wake-ups, and those seconds still count.
    private func step() {
        let now = Int(Date().timeIntervalSince(startDate))
        guard now > tick else { return }
        let s = snapshot()
        while tick < now {
            tick += 1
            guard !isPaused else { continue }
            if s.cadence > 0 {
                elapsed += 1
                if bridgeActive() { bridgeSeconds += 1 }
            }
            if s.heartRate > 0, heartFromWatch() { watchHeartRate = true }
            kcal += Double(s.watts) / 1000
            samples.append(Ride.Sample(t: tick, watts: s.watts, cadence: s.cadence, speed: s.speedKmh,
                                       heartRate: s.heartRate, resistance: s.resistance))
        }
        if !isPaused, RideMilestones.enabled,
           let b = milestones.update(elapsed: elapsed, distanceKm: s.distanceKm, samples: samples) {
            banner = b
            onBanner(b)
        }
        // Every 3 s is plenty for the lock screen; the clocks in it tick on their own.
        if tick % 3 == 0 { updateActivity() }
        if backup, tick % 30 == 0 {
            var backupRide = Ride(date: startDate, name: name, distanceKm: s.distanceKm, samples: samples)
            backupRide.programId = programId
            backupRide.bridgeSeconds = bridgeSeconds
            backupRide.watchHeartRate = watchHeartRate
            RideStore.saveUnfinished(backupRide)
        }
    }

    // MARK: - Live Activity

    private func state() -> RideActivityAttributes.ContentState {
        let s = snapshot()
        return .init(watts: s.watts, cadence: s.cadence, speedKmh: s.speedKmh, heartRate: s.heartRate,
                     resistance: s.resistance, distanceKm: s.distanceKm,
                     clockStart: Date().addingTimeInterval(-Double(elapsed)), isPaused: isPaused,
                     stepName: s.stepName,
                     stepEnds: s.stepName == nil ? nil : Date().addingTimeInterval(Double(s.stepRemaining)))
    }

    private func startActivity() {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        activity = try? Activity.request(attributes: RideActivityAttributes(name: name),
                                         content: .init(state: state(), staleDate: nil))
    }

    func updateActivity() {
        guard let activity else { return }
        let content = ActivityContent(state: state(), staleDate: Date().addingTimeInterval(60))
        Task { await activity.update(content) }
    }

    private func endActivity() {
        guard let activity else { return }
        let content = ActivityContent(state: state(), staleDate: nil)
        // Ride over → gone from the lock screen right away; the summary is in the app.
        Task { await activity.end(content, dismissalPolicy: .immediate) }
        self.activity = nil
    }

    /// Leftovers from a ride the app didn't get to end (killed, crashed) - called at launch.
    static func endStaleActivities() {
        Task {
            for activity in Activity<RideActivityAttributes>.activities {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
    }
}
