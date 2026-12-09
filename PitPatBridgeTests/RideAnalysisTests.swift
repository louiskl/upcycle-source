// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import Foundation
import Testing
@testable import PitPatBridge

struct RideAnalysisTests {
    private func samples(_ seconds: Int, kmh: Double, hr: Int = 140, from start: Int = 0) -> [Ride.Sample] {
        (start + 1...start + seconds).map { Ride.Sample(t: $0, watts: 150, cadence: 80, speed: kmh, heartRate: hr, resistance: 8) }
    }

    @Test func splitsPerKmWithTheirOwnPace() {
        // 2 km at 30 km/h (120 s each), then 1 km at 20 km/h (180 s), then half a km that isn't a split.
        let s = samples(240, kmh: 30) + samples(180, kmh: 20, from: 240) + samples(90, kmh: 20, from: 420)
        let splits = Ride.splits(s, unitKm: 1)
        #expect(splits.map(\.seconds) == [120, 120, 180])
        #expect(splits.allSatisfy { $0.avgWatts == 150 && $0.avgHeartRate == 140 })
        #expect(Ride.splits(s, unitKm: Units.kmPerMile).count == 2)          // 3.5 km = 2 full miles
    }

    @Test func zoneSecondsSkipMissingReadings() {
        let limits = [120, 140, 160, 180]   // Z2 from 120, Z3 from 140 …
        let s = samples(10, kmh: 30, hr: 100) + samples(20, kmh: 30, hr: 145, from: 10) + samples(5, kmh: 30, hr: 0, from: 30)
        #expect(Ride.zoneSeconds(s, limits: limits) == [10, 0, 20, 0, 0])
    }

    @Test func minutesAddUpPerDay() {
        var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "Europe/Berlin")!
        let day = cal.date(from: DateComponents(year: 2026, month: 12, day: 3, hour: 8))!
        let a = Ride(date: day, name: "A", distanceKm: 5, samples: samples(1800, kmh: 30))
        let b = Ride(date: day.addingTimeInterval(3600 * 10), name: "B", distanceKm: 5, samples: samples(600, kmh: 30))
        #expect(Ride.minutesPerDay([a, b], calendar: cal)[cal.startOfDay(for: day)] == 40)
    }
}
