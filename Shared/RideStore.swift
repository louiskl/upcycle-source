// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import Foundation

/// One recorded ride. The app records every second itself (Health has no resistance levels),
/// so the history works with or without a watch, strap or MyWhoosh.
struct Ride: Codable, Identifiable, Hashable {
    struct Sample: Codable, Hashable {
        /// Seconds since the start of the ride.
        let t: Int
        let watts: Int
        let cadence: Int
        let speed: Double
        let heartRate: Int
        let resistance: Int
    }

    let id: UUID
    let date: Date
    let name: String
    /// Moving time (seconds with cadence > 0).
    let duration: Int
    let distanceKm: Double
    let kcal: Double
    let avgWatts: Int
    let maxWatts: Int
    let avgHeartRate: Int
    let maxHeartRate: Int
    let avgCadence: Int
    let avgSpeed: Double
    let avgResistance: Double
    /// Empty in the index; loaded per ride for the detail view.
    var samples: [Sample]

    // 1.0.1 – optional, so rides saved by 1.0 still decode (missing keys = nil = unknown).
    /// `TrainingProgram.id` of the program ridden (nil = free ride or unknown).
    var programId: String? = nil
    /// The program ran to its end.
    var completedProgram: Bool? = nil
    /// Moving seconds while a cycling app was connected to the bridge.
    var bridgeSeconds: Int? = nil
    /// Heart rate came from the Apple Watch.
    var watchHeartRate: Bool? = nil
    /// Longest stretch of pedalling without a break, in seconds.
    var longestNonstop: Int? = nil
    /// Medal ids first earned with this ride (see `Achievements`).
    var badges: [String]? = nil
    /// `Equipment` raw value; nil = bike (rides from before treadmills and rowers).
    var equipment: String? = nil

    var kind: Equipment { equipment.flatMap(Equipment.init(rawValue:)) ?? .bike }

    init(id: UUID = UUID(), date: Date, name: String, distanceKm: Double, samples: [Sample]) {
        self.id = id
        self.date = date
        self.name = name
        self.distanceKm = distanceKm
        self.samples = samples
        let moving = samples.filter { $0.cadence > 0 }
        let hr = samples.map(\.heartRate).filter { $0 > 0 }
        func avg(_ v: [Int]) -> Int { v.isEmpty ? 0 : v.reduce(0, +) / v.count }
        duration = moving.count
        // Mechanical work in kJ ≈ burned kcal (≈ 24 % efficiency cancels the kJ→kcal factor).
        kcal = Double(samples.reduce(0) { $0 + $1.watts }) / 1000
        avgWatts = avg(moving.map(\.watts))
        maxWatts = samples.map(\.watts).max() ?? 0
        avgHeartRate = avg(hr)
        maxHeartRate = hr.max() ?? 0
        avgCadence = avg(moving.map(\.cadence))
        avgSpeed = moving.isEmpty ? 0 : moving.reduce(0) { $0 + $1.speed } / Double(moving.count)
        avgResistance = moving.isEmpty ? 0 : Double(moving.reduce(0) { $0 + $1.resistance }) / Double(moving.count)
        if !samples.isEmpty { longestNonstop = Ride.longestNonstop(samples) }
    }

    /// Longest run of seconds with cadence > 0. Gaps of up to 3 s in `t` (background catch-up) don't break it.
    static func longestNonstop(_ samples: [Sample]) -> Int {
        var best = 0, start: Int?, last = 0
        for s in samples {
            if s.cadence > 0 {
                if let st = start, s.t - last <= 3 { best = max(best, s.t - st + 1) } else { start = s.t; best = max(best, 1) }
                last = s.t
            } else {
                start = nil
            }
        }
        return best
    }

    var summary: Ride { var r = self; r.samples = []; return r }
}

/// Rides on disk, in the App Group container so the widgets can read them too: one file per
/// ride with all samples, plus a small index of summaries for lists and widgets.
enum RideStore {
    static let appGroup = "group.com.louisklinke.upcycle"

    private static var folder: URL {
        let base = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)
            ?? FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let url = base.appendingPathComponent("Rides", isDirectory: true)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
    private static var indexURL: URL { folder.appendingPathComponent("index.json") }

    /// Newest first, without samples.
    static func all() -> [Ride] {
        guard let data = try? Data(contentsOf: indexURL) else { return [] }
        return (try? JSONDecoder().decode([Ride].self, from: data)) ?? []
    }

    static func load(_ id: UUID) -> Ride? {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent("\(id).json")) else { return nil }
        return try? JSONDecoder().decode(Ride.self, from: data)
    }

    static func save(_ ride: Ride) {
        writeFile(ride)
        writeIndex([ride.summary] + all().filter { $0.id != ride.id })
    }

    /// Only the ride's own file, not the index (safe off the main thread).
    static func writeFile(_ ride: Ride) {
        try? JSONEncoder().encode(ride).write(to: folder.appendingPathComponent("\(ride.id).json"), options: .atomic)
    }

    /// Rides back from iCloud, sorted in by date; rides already here stay as they are.
    static func addToIndex(_ rides: [Ride]) {
        let index = all(), known = Set(index.map(\.id))
        let new = rides.filter { !known.contains($0.id) }.map(\.summary)
        if !new.isEmpty { writeIndex((index + new).sorted { $0.date > $1.date }) }
    }

    /// Ids of deleted rides, so the copy in iCloud doesn't bring them back.
    private(set) static var deleted: Set<UUID> {
        get { Set((UserDefaults.standard.stringArray(forKey: "deletedRides") ?? []).compactMap(UUID.init)) }
        set { UserDefaults.standard.set(newValue.map(\.uuidString), forKey: "deletedRides") }
    }

    static func delete(_ id: UUID) {
        deleted.insert(id)
        try? FileManager.default.removeItem(at: folder.appendingPathComponent("\(id).json"))
        writeIndex(all().filter { $0.id != id })
    }

    // MARK: - Ride in progress

    /// The running ride, rewritten every 30 s. If iOS closes the app mid-ride (in the
    /// background, memory pressure, crash), the ride is kept as far as it got.
    private static var unfinishedURL: URL { folder.appendingPathComponent("unfinished.json") }

    static func saveUnfinished(_ ride: Ride) {
        try? JSONEncoder().encode(ride).write(to: unfinishedURL, options: .atomic)
    }

    static func clearUnfinished() {
        try? FileManager.default.removeItem(at: unfinishedURL)
    }

    /// A backup this fresh is offered to continue; older ones go straight into the history.
    static let resumeWindow: TimeInterval = 15 * 60

    /// The backup of a ride the app didn't get to end, and when it was last written.
    static func unfinished() -> (ride: Ride, savedAt: Date)? {
        guard let data = try? Data(contentsOf: unfinishedURL),
              let ride = try? JSONDecoder().decode(Ride.self, from: data) else { return nil }
        let savedAt = (try? FileManager.default.attributesOfItem(atPath: unfinishedURL.path)[.modificationDate]) as? Date
        return (ride, savedAt ?? .distantPast)
    }

    /// The unfinished ride goes into the history (if it lasted a minute); the backup is removed.
    static func recoverUnfinished() -> Ride? {
        let ride = unfinished()?.ride
        clearUnfinished()
        guard let ride, ride.duration >= 60 else { return nil }
        save(ride)
        return ride
    }

    private static func writeIndex(_ rides: [Ride]) {
        try? JSONEncoder().encode(rides).write(to: indexURL, options: .atomic)
    }

    /// Rides saved before 1.0.1 have no `longestNonstop` in the index: compute it once from their samples.
    static func backfillDerivedFields() {
        var index = all()
        var changed = false
        for (i, r) in index.enumerated() where r.longestNonstop == nil {
            guard var full = load(r.id) else { continue }
            full.longestNonstop = Ride.longestNonstop(full.samples)
            try? JSONEncoder().encode(full).write(to: folder.appendingPathComponent("\(full.id).json"), options: .atomic)
            index[i] = full.summary
            changed = true
        }
        if changed { writeIndex(index) }
    }

    /// Totals for the rides since `date` (widgets, history header).
    static func totals(since date: Date) -> (rides: Int, seconds: Int, km: Double, kcal: Double) {
        let rides = all().filter { $0.date >= date }
        return (rides.count, rides.reduce(0) { $0 + $1.duration },
                rides.reduce(0) { $0 + $1.distanceKm }, rides.reduce(0) { $0 + $1.kcal })
    }

    static var startOfWeek: Date {
        Calendar.current.dateInterval(of: .weekOfYear, for: Date())?.start ?? Date()
    }
}
