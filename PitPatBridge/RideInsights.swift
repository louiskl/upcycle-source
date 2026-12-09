// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import Foundation

/// Personal analysis of one ride, like a coach's two lines after the workout – built from plain rules on the
/// ride and the rider's earlier rides (no AI, nothing leaves the phone). Pro feature.
enum Insight: Equatable {
    enum Record { case avgWatts, distance, duration }
    case record(Record)
    case zoneFocus(zone: Int, percent: Int)          // most of the ride in one heart-rate zone
    case vsSimilar(percent: Int, rides: Int)         // average power vs. similar earlier rides
    case efficiency(percent: Int)                    // more watts per heartbeat than on similar rides
    case strongFinish(percent: Int)                  // second half stronger than the first
    case faded(percent: Int)                         // second half clearly weaker
    case heartDrift(bpm: Int)                        // same power, heart rate crept up
}

enum RideInsights {
    /// Earlier rides that compare fairly: the same workout, or a free ride of similar length (±30 %). Newest five.
    static func similar(to ride: Ride, in rides: [Ride]) -> [Ride] {
        // Only the same kind of machine compares fairly (a rower's watts aren't a bike's).
        let earlier = rides.filter { $0.id != ride.id && $0.date < ride.date && $0.duration >= 300 && $0.kind == ride.kind }
        let match = earlier.filter { r in
            if let p = ride.programId { return r.programId == p }
            return r.programId == nil && abs(Double(r.duration - ride.duration)) <= Double(ride.duration) * 0.3
        }
        return Array(match.sorted { $0.date > $1.date }.prefix(5))
    }

    /// Most telling first; the first one becomes the headline.
    static func make(_ ride: Ride, earlier rides: [Ride], zoneLimits: [Int] = HeartZones.limits) -> [Insight] {
        var out: [Insight] = []
        let before = rides.filter { $0.id != ride.id && $0.date < ride.date && $0.kind == ride.kind }

        // Records need some history – on the second ride everything would be one.
        if before.count >= 2 {
            if ride.duration >= 600, ride.avgWatts > before.map(\.avgWatts).max()! { out.append(.record(.avgWatts)) }
            if ride.distanceKm > before.map(\.distanceKm).max()! { out.append(.record(.distance)) }
            if ride.duration > before.map(\.duration).max()! { out.append(.record(.duration)) }
        }

        let similar = similar(to: ride, in: rides)
        if similar.count >= 2 {
            let mean = Double(similar.map(\.avgWatts).reduce(0, +)) / Double(similar.count)
            let pct = mean > 0 ? Int(((Double(ride.avgWatts) - mean) / mean * 100).rounded()) : 0
            if abs(pct) >= 3 { out.append(.vsSimilar(percent: pct, rides: similar.count)) }
            let hr = similar.filter { $0.avgHeartRate > 0 }
            if ride.avgHeartRate > 0, hr.count >= 2 {
                let before = hr.map { Double($0.avgWatts) / Double($0.avgHeartRate) }.reduce(0, +) / Double(hr.count)
                let now = Double(ride.avgWatts) / Double(ride.avgHeartRate)
                let gain = Int(((now - before) / before * 100).rounded())
                if gain >= 3 { out.append(.efficiency(percent: gain)) }   // only the encouraging direction
            }
        }

        let zones = Ride.zoneSeconds(ride.samples, limits: zoneLimits)
        let total = zones.reduce(0, +)
        if total >= 600, let top = zones.indices.max(by: { zones[$0] < zones[$1] }) {
            let pct = zones[top] * 100 / total
            if pct >= 40 { out.append(.zoneFocus(zone: top + 1, percent: pct)) }
        }

        // Pacing only says something on free rides – workouts change the effort on purpose.
        let moving = ride.samples.filter { $0.cadence > 0 }
        if ride.programId == nil, moving.count >= 600 {
            let first = Array(moving.prefix(moving.count / 2)), second = Array(moving.suffix(moving.count / 2))
            let w1 = avg(first.map(\.watts)), w2 = avg(second.map(\.watts))
            if w1 > 0 {
                let change = Int(((w2 - w1) / w1 * 100).rounded())
                if change >= 5 { out.append(.strongFinish(percent: change)) } else if change <= -10 { out.append(.faded(percent: -change)) }
                let h1 = avg(first.map(\.heartRate).filter { $0 > 0 }), h2 = avg(second.map(\.heartRate).filter { $0 > 0 })
                if h1 > 0, h2 > 0, abs(change) < 5, h2 - h1 >= 8 { out.append(.heartDrift(bpm: Int((h2 - h1).rounded()))) }
            }
        }
        return out
    }

    private static func avg(_ v: [Int]) -> Double { v.isEmpty ? 0 : Double(v.reduce(0, +)) / Double(v.count) }
}
