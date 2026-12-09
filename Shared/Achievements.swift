// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import Foundation

/// One medal. Ids match `Tools/badges/badges.json` and the assets `Badges/badge-<id>`.
struct Achievement: Identifiable, Hashable, Sendable {
    enum Kind: Sendable { case rides, km, hours, nonstop, earlyBird, nightOwl, firstProgram, allPrograms, ftp, bridge, watch, streak, winter, runs, runKm, rows, rowKm }
    enum Tier: Sendable { case bronze, silver, gold, lime }
    let id: String
    let kind: Kind
    /// Rides, km, hours, minutes non-stop, weeks in a row… (1 for one-offs).
    let target: Double
    let tier: Tier
}

/// Medals, computed from the saved rides alone: walking them oldest first tells, for every medal, the
/// ride that earned it. Nothing extra is stored, so old rides count automatically (retroactive) and the
/// result can never drift from the history. No estimated watts anywhere – most bikes don't measure power.
enum Achievements {
    static let all: [Achievement] = [
        .init(id: "first-ride", kind: .rides, target: 1, tier: .bronze),
        .init(id: "rides-5", kind: .rides, target: 5, tier: .bronze),
        .init(id: "rides-10", kind: .rides, target: 10, tier: .silver),
        .init(id: "rides-25", kind: .rides, target: 25, tier: .gold),
        .init(id: "rides-50", kind: .rides, target: 50, tier: .gold),
        .init(id: "rides-100", kind: .rides, target: 100, tier: .lime),
        .init(id: "km-10", kind: .km, target: 10, tier: .bronze),
        .init(id: "km-50", kind: .km, target: 50, tier: .silver),
        .init(id: "km-100", kind: .km, target: 100, tier: .gold),
        .init(id: "km-500", kind: .km, target: 500, tier: .gold),
        .init(id: "km-1000", kind: .km, target: 1000, tier: .lime),
        .init(id: "hours-1", kind: .hours, target: 1, tier: .bronze),
        .init(id: "hours-10", kind: .hours, target: 10, tier: .silver),
        .init(id: "hours-24", kind: .hours, target: 24, tier: .gold),
        .init(id: "hours-100", kind: .hours, target: 100, tier: .lime),
        .init(id: "nonstop-30", kind: .nonstop, target: 30, tier: .bronze),
        .init(id: "nonstop-60", kind: .nonstop, target: 60, tier: .silver),
        .init(id: "nonstop-90", kind: .nonstop, target: 90, tier: .gold),
        .init(id: "early-bird", kind: .earlyBird, target: 1, tier: .silver),
        .init(id: "night-owl", kind: .nightOwl, target: 1, tier: .silver),
        .init(id: "first-program", kind: .firstProgram, target: 1, tier: .bronze),
        .init(id: "all-programs", kind: .allPrograms, target: Double(presetIds.count), tier: .gold),
        .init(id: "ftp-test", kind: .ftp, target: 1, tier: .gold),
        .init(id: "first-bridge", kind: .bridge, target: 1, tier: .silver),
        .init(id: "first-watch", kind: .watch, target: 1, tier: .silver),
        .init(id: "streak-2", kind: .streak, target: 2, tier: .bronze),
        .init(id: "streak-4", kind: .streak, target: 4, tier: .silver),
        .init(id: "streak-8", kind: .streak, target: 8, tier: .gold),
        .init(id: "winter-2026", kind: .winter, target: Double(winterRides), tier: .lime),
        .init(id: "first-run", kind: .runs, target: 1, tier: .bronze),
        .init(id: "run-km-10", kind: .runKm, target: 10, tier: .silver),
        .init(id: "run-km-100", kind: .runKm, target: 100, tier: .gold),
        .init(id: "first-row", kind: .rows, target: 1, tier: .bronze),
        .init(id: "row-km-10", kind: .rowKm, target: 10, tier: .silver),
        .init(id: "row-km-100", kind: .rowKm, target: 100, tier: .gold),
    ]

    /// Treadmill and rower medals: shown only once that machine was used.
    static func visible(_ a: Achievement, _ s: Stats) -> Bool {
        switch a.kind {
        case .runs, .runKm: s.runs > 0
        case .rows, .rowKm: s.rows > 0
        default: true
        }
    }

    /// `TrainingProgram.presets` ids (kept here so widgets can use this file; a test keeps them in sync).
    static let presetIds: Set<String> = ["first-ride", "intervals", "pyramid", "tabata", "hills", "sweetspot", "sprints",
                                          "endurance", "ftp-test", "erg-sweetspot", "erg-vo2", "recovery"]

    /// Winter-Challenge (In-App Event): 20 rides of at least 5 min, 14 Dec 2026 – 6 Jan 2027 (local time).
    static let winterRides = 20
    static func winterWindow(_ cal: Calendar = .current) -> DateInterval {
        let start = cal.date(from: DateComponents(year: 2026, month: 12, day: 14))!
        let end = cal.date(from: DateComponents(year: 2027, month: 1, day: 7))!
        return DateInterval(start: start, end: end)
    }

    enum WinterPhase: Equatable { case hidden, upcoming, running }
    /// Start tab card: teaser from 14 days before (like the App Store event), counting inside the window, gone after.
    static func winterPhase(now: Date = .now, calendar cal: Calendar = .current) -> WinterPhase {
        let w = winterWindow(cal)
        if now >= w.end || now < cal.date(byAdding: .day, value: -14, to: w.start)! { return .hidden }
        return now < w.start ? .upcoming : .running
    }

    /// Challenge reward: Pro at the launch price for 7 days after the 20th ride (nil = not earned).
    static let winterOfferDays = 7
    static func winterOfferEnd(_ r: Result) -> Date? {
        r.unlocked["winter-2026"]?.addingTimeInterval(Double(winterOfferDays) * 86_400)
    }

    /// Running totals after some rides.
    struct Stats: Equatable, Sendable {
        var rides = 0, km = 0.0, seconds = 0, bestNonstop = 0
        var earlyBird = false, nightOwl = false
        var completedPrograms: Set<String> = []
        var ftp = false, bridge = false, watch = false
        var bestStreak = 0, currentStreak = 0
        var winterRides = 0
        var runs = 0, runKm = 0.0, rows = 0, rowKm = 0.0
    }

    struct Result: Sendable {
        /// Medal id → date of the ride that earned it.
        var unlocked: [String: Date] = [:]
        /// Ride id → medals first earned with that ride.
        var byRide: [UUID: [String]] = [:]
        var stats = Stats()
    }

    /// Progress toward a medal: (value, target). Unlocked when value ≥ target.
    static func progress(_ a: Achievement, _ s: Stats) -> (value: Double, target: Double) {
        let v: Double = switch a.kind {
        case .rides: Double(s.rides)
        case .km: s.km
        case .hours: Double(s.seconds) / 3600
        case .nonstop: Double(s.bestNonstop) / 60
        case .earlyBird: s.earlyBird ? 1 : 0
        case .nightOwl: s.nightOwl ? 1 : 0
        case .firstProgram: s.completedPrograms.isEmpty ? 0 : 1
        case .allPrograms: Double(s.completedPrograms.intersection(presetIds).count)
        case .ftp: s.ftp ? 1 : 0
        case .bridge: s.bridge ? 1 : 0
        case .watch: s.watch ? 1 : 0
        case .streak: Double(s.bestStreak)
        case .winter: Double(s.winterRides)
        case .runs: Double(s.runs)
        case .runKm: s.runKm
        case .rows: Double(s.rows)
        case .rowKm: s.rowKm
        }
        return (v, a.target)
    }

    /// Start tab: rides this week and the streak still alive – weeks in a row at the goal up to last week,
    /// plus this week once it's reached (an unfinished current week doesn't break the streak yet).
    static func week(_ rides: [Ride], goal: Int, now: Date = .now, calendar cal: Calendar = .current) -> (rides: Int, streak: Int) {
        var counts: [Date: Int] = [:]
        for r in rides { counts[cal.dateInterval(of: .weekOfYear, for: r.date)!.start, default: 0] += 1 }
        let goal = max(1, goal)
        let this = cal.dateInterval(of: .weekOfYear, for: now)!.start
        var streak = (counts[this] ?? 0) >= goal ? 1 : 0
        var w = cal.date(byAdding: .weekOfYear, value: -1, to: this)!
        while (counts[w] ?? 0) >= goal {
            streak += 1
            w = cal.date(byAdding: .weekOfYear, value: -1, to: w)!
        }
        return (counts[this] ?? 0, streak)
    }

    /// Walks `rides` oldest first. `weeklyGoal`: rides per week that count toward a streak.
    static func evaluate(_ rides: [Ride], weeklyGoal: Int = 3, calendar cal: Calendar = .current) -> Result {
        var r = Result()
        var weeks: [Date: Int] = [:]
        let winter = winterWindow(cal)
        let goal = max(1, weeklyGoal)
        for ride in rides.sorted(by: { $0.date < $1.date }) {
            var s = r.stats
            s.rides += 1
            s.km += ride.distanceKm
            s.seconds += ride.duration
            s.bestNonstop = max(s.bestNonstop, ride.longestNonstop ?? 0)
            let hour = cal.component(.hour, from: ride.date)
            if ride.duration >= 600 {   // a real ride, not a quick test
                if hour < 7 { s.earlyBird = true }
                if hour >= 22 { s.nightOwl = true }
            }
            if ride.completedProgram == true, let id = ride.programId {
                s.completedPrograms.insert(id)
                if id == "ftp-test" { s.ftp = true }
            }
            if (ride.bridgeSeconds ?? 0) >= 60 { s.bridge = true }
            if ride.watchHeartRate == true { s.watch = true }
            if winter.contains(ride.date), ride.duration >= 300 { s.winterRides += 1 }
            switch ride.kind {
            case .treadmill: s.runs += 1; s.runKm += ride.distanceKm
            case .rower: s.rows += 1; s.rowKm += ride.distanceKm
            default: break
            }
            // Streak: consecutive weeks (ending with this ride's week) that reached the goal.
            let week = cal.dateInterval(of: .weekOfYear, for: ride.date)!.start
            weeks[week, default: 0] += 1
            var streak = 0, w = week
            while (weeks[w] ?? 0) >= goal {
                streak += 1
                w = cal.date(byAdding: .weekOfYear, value: -1, to: w)!
            }
            s.currentStreak = streak
            s.bestStreak = max(s.bestStreak, streak)

            r.stats = s
            for a in all where r.unlocked[a.id] == nil {
                let p = progress(a, s)
                if p.value >= p.target {
                    r.unlocked[a.id] = ride.date
                    r.byRide[ride.id, default: []].append(a.id)
                }
            }
        }
        return r
    }
}
