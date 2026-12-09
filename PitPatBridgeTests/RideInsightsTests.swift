// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import Foundation
import Testing
@testable import PitPatBridge

struct RideInsightsTests {
    private let limits = [100, 120, 140, 160]   // zone 2 from 100 bpm, zone 3 from 120 …

    /// A ride of `minutes`, `watts` in the first half and `watts2` in the second, at `hr` bpm.
    private func ride(_ daysAgo: Int, minutes: Int = 40, watts: Int, watts2: Int? = nil, hr: Int = 110, hr2: Int? = nil,
                      program: String? = nil) -> Ride {
        let n = minutes * 60
        let samples = (1...n).map { t in
            Ride.Sample(t: t, watts: t <= n / 2 ? watts : (watts2 ?? watts), cadence: 85, speed: 30,
                        heartRate: t <= n / 2 ? hr : (hr2 ?? hr), resistance: 10)
        }
        var r = Ride(date: Date().addingTimeInterval(Double(-daysAgo * 86_400)), name: "x", distanceKm: Double(minutes) / 2, samples: samples)
        r.programId = program
        return r
    }

    @Test func recordsAndComparisonWithSimilarRides() {
        let earlier = [ride(9, watts: 140), ride(6, watts: 150), ride(3, watts: 145)].map(\.summary)
        let today = ride(0, watts: 170)
        let i = RideInsights.make(today, earlier: earlier, zoneLimits: limits)
        #expect(i.first == .record(.avgWatts))
        #expect(i.contains(.vsSimilar(percent: 17, rides: 3)))
        #expect(i.contains { if case .efficiency = $0 { true } else { false } })
        #expect(i.contains(.zoneFocus(zone: 2, percent: 100)))
    }

    @Test func noRecordsWithoutHistoryAndWorkoutsOnlyCompareToTheSameWorkout() {
        let first = ride(0, watts: 200)
        #expect(!RideInsights.make(first, earlier: [], zoneLimits: limits).contains { if case .record = $0 { true } else { false } })
        let workout = ride(0, watts: 150, program: "pyramid")
        let others = [ride(5, watts: 100), ride(4, watts: 100), ride(3, watts: 140, program: "pyramid")].map(\.summary)
        #expect(RideInsights.similar(to: workout, in: others).count == 1)
    }

    @Test func pacingAndHeartDriftOnFreeRides() {
        #expect(RideInsights.make(ride(0, watts: 150, watts2: 170), earlier: [], zoneLimits: limits).contains(.strongFinish(percent: 13)))
        #expect(RideInsights.make(ride(0, watts: 180, watts2: 150), earlier: [], zoneLimits: limits).contains(.faded(percent: 17)))
        #expect(RideInsights.make(ride(0, watts: 150, hr: 120, hr2: 132), earlier: [], zoneLimits: limits).contains(.heartDrift(bpm: 12)))
        // Workouts change the effort on purpose: no pacing verdict.
        #expect(!RideInsights.make(ride(0, watts: 180, watts2: 150, program: "pyramid"), earlier: [], zoneLimits: limits)
            .contains(.faded(percent: 17)))
    }
}
