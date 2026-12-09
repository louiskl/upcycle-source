// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import Foundation

/// What the history and the ride detail show beyond the saved totals – all computed from the samples.
extension Ride {
    /// Seconds per heart-rate zone 1…5 (seconds without a reading don't count).
    static func zoneSeconds(_ samples: [Sample], limits: [Int] = HeartZones.limits) -> [Int] {
        var z = [0, 0, 0, 0, 0]
        for s in samples where s.heartRate > 0 { z[max(1, HeartZones.zone(s.heartRate, limits: limits)) - 1] += 1 }
        return z
    }

    struct Split: Identifiable, Equatable {
        let id: Int          // 1-based: km 1, km 2…
        let seconds: Int
        let avgWatts: Int
        let avgHeartRate: Int
    }

    /// Full km (or miles: `unitKm` 1.609) of the ride, timed from each second's speed.
    static func splits(_ samples: [Sample], unitKm: Double) -> [Split] {
        var out: [Split] = []
        var km = 0.0, startT = samples.first.map { $0.t - 1 } ?? 0, part: [Sample] = []
        var prevT = startT
        for s in samples {
            km += s.speed * Double(s.t - prevT) / 3600
            prevT = s.t
            part.append(s)
            if km >= Double(out.count + 1) * unitKm - 1e-9 {   // summing seconds drifts below a whole km
                let hr = part.filter { $0.heartRate > 0 }
                out.append(Split(id: out.count + 1, seconds: s.t - startT,
                                 avgWatts: part.map(\.watts).reduce(0, +) / part.count,
                                 avgHeartRate: hr.isEmpty ? 0 : hr.map(\.heartRate).reduce(0, +) / hr.count))
                startT = s.t
                part = []
            }
        }
        return out
    }

    /// Minutes ridden per day (start of day), for the activity calendar.
    static func minutesPerDay(_ rides: [Ride], calendar cal: Calendar = .current) -> [Date: Int] {
        rides.reduce(into: [:]) { $0[cal.startOfDay(for: $1.date), default: 0] += $1.duration / 60 }
    }
}
