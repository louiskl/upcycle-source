// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import Foundation
import Testing
@testable import PitPatBridge

struct GhostRaceTests {
    /// A ride at a steady `kmh` for `minutes`.
    private func ride(kmh: Double, minutes: Int = 20, daysAgo: Int = 1, program: String? = nil) -> Ride {
        var r = Ride(date: Date().addingTimeInterval(Double(-daysAgo * 86_400)), name: "x", distanceKm: kmh * Double(minutes) / 60,
                     samples: (1...(minutes * 60)).map { .init(t: $0, watts: 150, cadence: 80, speed: kmh, heartRate: 0, resistance: 10) })
        r.programId = program
        return r
    }

    @Test func picksTheFastestFreeRideOrTheSameWorkout() {
        let rides = [ride(kmh: 28), ride(kmh: 33, daysAgo: 3), ride(kmh: 40, program: "pyramid"), ride(kmh: 30, minutes: 5)]
        #expect(GhostRace.pick(programId: nil, from: rides)?.avgSpeed == 33)
        #expect(GhostRace.pick(programId: "pyramid", from: rides)?.programId == "pyramid")
        #expect(GhostRace.pick(programId: "tabata", from: rides) == nil)
    }

    @Test func gapEveryFiveMinutesAndOvertakesRightAway() {
        var race = GhostRace(ghost: ride(kmh: 30))!          // ghost: 0.5 km per minute
        var banners: [String] = []
        // Behind for 4 minutes (27 km/h), then much faster (36 km/h).
        var km = 0.0
        for t in 1...600 {
            km += (t <= 240 ? 27 : 36) / 3600
            if let b = race.update(elapsed: t, distanceKm: km) { banners.append(b.trailing.first == "+" ? "ahead" : "behind") }
        }
        // 5 min: 100 m behind; ~6 min: overtaken right away (not only at the next 5-minute mark).
        #expect(banners == ["behind", "ahead"])
        #expect(race.update(elapsed: 1300, distanceKm: 100)?.title.isEmpty == false)   // ghost finished: one last banner
        #expect(race.update(elapsed: 1301, distanceKm: 100) == nil)
    }
}
