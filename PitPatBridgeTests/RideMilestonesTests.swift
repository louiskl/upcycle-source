// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import Foundation
import Testing
@testable import PitPatBridge

struct RideMilestonesTests {
    /// Rides `seconds` at `kmh`, feeding the milestones once per second like `RideSession`; returns the banners.
    private func ride(_ m: inout RideMilestones, seconds: Int, kmh: Double, from start: Int = 0,
                      samples: inout [Ride.Sample]) -> [(t: Int, b: RideMilestones.Banner)] {
        var out: [(Int, RideMilestones.Banner)] = []
        for t in (start + 1)...(start + seconds) {
            samples.append(Ride.Sample(t: t, watts: 150, cadence: 80, speed: kmh, heartRate: 140, resistance: 8))
            if let b = m.update(elapsed: t, distanceKm: kmh * Double(t) / 3600, samples: samples) { out.append((t, b)) }
        }
        return out
    }

    @Test func splitsEveryKmWithTimeAndTrend() {
        var m = RideMilestones(imperial: false, priorKm: 0)
        var samples: [Ride.Sample] = []
        let a = ride(&m, seconds: 240, kmh: 30, samples: &samples)          // 2 km in 4 min
        let splits = a.filter { $0.b.badge != nil }
        #expect(splits.map(\.t) == [120, 240])
        #expect(splits[0].b.trailing == "2:00")
        #expect(splits[0].b.subtitle.contains("≈150 W") && splits[0].b.subtitle.contains("♥ 140"))
        #expect(splits[1].b.trailing == "2:00")                              // same time: no arrow
    }

    @Test func tenMinutesAndFiveKm() {
        var m = RideMilestones(imperial: false, priorKm: 1000)              // past every km medal
        var samples: [Ride.Sample] = []
        let a = ride(&m, seconds: 1210, kmh: 30, samples: &samples)         // 10 km in 20 min
        // km 5 and 10 land on the same second as the cheers: the split goes first, the cheer one second later.
        #expect(a.filter { $0.b.icon == "time" }.map(\.t) == [601, 1201])
        #expect(a.filter { $0.b.badge == "5" }.count == 1)
        #expect(a.count == 12)                                               // 10 splits + 2 cheers, nothing lost
    }

    @Test func kmMedalNudgeAndUnlock() {
        var m = RideMilestones(imperial: false, priorKm: 97)
        var samples: [Ride.Sample] = []
        let a = ride(&m, seconds: 480, kmh: 30, samples: &samples)          // 4 km → 101 km total
        let medal = a.filter { $0.b.icon == "trophy" }
        #expect(medal.count == 2)                                            // "2 km to go" at 98, earned at 100
        #expect(medal[0].t == 120 && medal[1].t == 360)
    }

    @Test func milesInImperial() {
        var m = RideMilestones(imperial: true, priorKm: 1000)
        var samples: [Ride.Sample] = []
        let a = ride(&m, seconds: 400, kmh: 30, samples: &samples)
        #expect(a.filter { $0.b.badge != nil }.map(\.t) == [194, 387])      // a mile at 30 km/h ≈ 193.1 s
        #expect(a[0].b.subtitle.hasPrefix("Ø 18"))                           // ≈18.6 mph
    }
}
