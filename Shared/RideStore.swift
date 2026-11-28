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
        try? JSONEncoder().encode(ride).write(to: folder.appendingPathComponent("\(ride.id).json"), options: .atomic)
        writeIndex([ride.summary] + all().filter { $0.id != ride.id })
    }

    static func delete(_ id: UUID) {
        try? FileManager.default.removeItem(at: folder.appendingPathComponent("\(id).json"))
        writeIndex(all().filter { $0.id != id })
    }

    private static func writeIndex(_ rides: [Ride]) {
        try? JSONEncoder().encode(rides).write(to: indexURL, options: .atomic)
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
