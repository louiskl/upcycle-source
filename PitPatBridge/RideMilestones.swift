// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import Foundation

/// Banners during a ride, like Apple Fitness: a split after every km (mile), a cheer every 10 min and
/// every 5 km, and the km medals (2 km before, and when earned). Fed once per second by `RideSession`;
/// returns at most one banner per call – the others fire on the next calls.
struct RideMilestones {
    struct Banner: Equatable, Identifiable {
        let id = UUID()
        var icon: String? = nil
        var badge: String? = nil
        let title: String
        var subtitle = ""
        var trailing = ""
    }

    static let enabledKey = "rideBanners"
    static var enabled: Bool { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }

    /// km per split (1 or one mile) and the km of all rides before this one (for the medal banners).
    let splitKm: Double
    let priorKm: Double
    var imperial = false

    private var nextSplit = 1
    private var nextMinutes = 10
    private var splitStart = (elapsed: 0, sample: 0)
    private var lastSplitSeconds: Int?
    private var medalsDone: Set<Int> = []
    private var nudgesDone: Set<Int> = []

    init(imperial: Bool = Units.imperial, priorKm: Double) {
        self.imperial = imperial
        splitKm = imperial ? Units.kmPerMile : 1
        self.priorKm = priorKm
    }

    private static let kmMedals = [10, 50, 100, 500, 1000]
    private static let cheers: [String.LocalizationValue] = ["Stark!", "Weiter so!", "Bleib dran!", "Läuft bei dir!"]

    mutating func update(elapsed: Int, distanceKm km: Double, samples: [Ride.Sample]) -> Banner? {
        // km medals: earned now, or 2 km to go.
        let total = priorKm + km
        for t in Self.kmMedals where priorKm < Double(t) {
            let name = NSLocalizedString("medal.km-\(t).name", comment: "")
            if total >= Double(t), medalsDone.insert(t).inserted {
                nudgesDone.insert(t)
                return Banner(icon: "trophy", title: String(localized: "Neue Medaille: \(name)"),
                              subtitle: String(localized: "Insgesamt \(t) km geschafft."))
            }
            let left = Double(t) - total
            if km > 0, left <= 2, left > 0, nudgesDone.insert(t).inserted {
                let rest = left.formatted(.number.precision(.fractionLength(1)))
                return Banner(icon: "trophy", title: String(localized: "Noch \(rest) km bis „\(name)“"),
                              subtitle: String(localized: "Die nächste Medaille ist ganz nah."))
            }
        }
        // Split: the last km (mile), its time, average speed, ≈watts, heart rate, faster/slower than the one before.
        if km >= Double(nextSplit) * splitKm {
            defer {
                nextSplit += 1
                splitStart = (elapsed, samples.count)
            }
            let seconds = max(1, elapsed - splitStart.elapsed)
            let part = samples[min(splitStart.sample, samples.count)...].filter { $0.cadence > 0 }
            let watts = part.isEmpty ? 0 : part.map(\.watts).reduce(0, +) / part.count
            let hr = part.filter { $0.heartRate > 0 }
            let speed = 3600 / Double(seconds)   // one km (mile) per split
            var line = "Ø \(speed.formatted(.number.precision(.fractionLength(1)))) \(imperial ? "mph" : "km/h")"
            if watts > 0 { line += " · ≈\(watts) W" }
            if !hr.isEmpty { line += " · ♥ \(hr.map(\.heartRate).reduce(0, +) / hr.count)" }
            var time = Duration.seconds(seconds).formatted(.time(pattern: .minuteSecond))
            if let last = lastSplitSeconds, last != seconds { time += seconds < last ? " ▲" : " ▼" }
            lastSplitSeconds = seconds
            let n = nextSplit
            let title = !imperial && n % 5 == 0 ? String(localized: "\(n) km geschafft!")
                : imperial ? String(localized: "Meile \(n)") : String(localized: "Kilometer \(n)")
            return Banner(badge: "\(n)", title: title, subtitle: line, trailing: time)
        }
        // Every 10 minutes of pedalling.
        if elapsed >= nextMinutes * 60 {
            defer { nextMinutes += 10 }
            let cheer = String(localized: Self.cheers[(nextMinutes / 10 - 1) % Self.cheers.count])
            return Banner(icon: "time", title: String(localized: "\(nextMinutes) Minuten"), subtitle: cheer)
        }
        return nil
    }
}
