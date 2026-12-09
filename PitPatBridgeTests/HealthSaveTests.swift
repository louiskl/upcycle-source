// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import Foundation
import HealthKit
import Testing
@testable import PitPatBridge

// Louis, 3.12.: opening the app, picking a program for 5 minutes, then START, a 1 h ride with a
// pause, END. Health must hold exactly START → END, the pause marked, nothing from before START.
struct HealthSaveTests {
    private func louisRide() -> Ride {
        // START pressed here; the 5 minutes in the app before are not part of the ride at all.
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        var samples: [Ride.Sample] = []
        for t in 1...1800 { samples.append(.init(t: t, watts: 150, cadence: 80, speed: 28, heartRate: 130, resistance: 6)) }
        // 2 min pause: the ride records no seconds while paused.
        for t in 1921...3720 { samples.append(.init(t: t, watts: 160, cadence: 82, speed: 29, heartRate: 0, resistance: 6)) }
        return Ride(date: start, name: "Fahrt", distanceKm: 28.4, samples: samples)
    }

    @Test func workoutCoversStartToEndOnly() {
        let ride = louisRide()
        let plan = WatchLink.healthPlan(for: ride)
        #expect(plan.start == ride.date)
        #expect(plan.end == ride.date.addingTimeInterval(3720))
        #expect(plan.samples.allSatisfy { $0.startDate >= plan.start && $0.endDate <= plan.end })
    }

    @Test func pauseIsMarked() {
        let plan = WatchLink.healthPlan(for: louisRide())
        #expect(plan.events.map(\.type) == [.pause, .resume])
        #expect(plan.events[0].dateInterval.start == louisRide().date.addingTimeInterval(1800))
        #expect(plan.events[1].dateInterval.start == louisRide().date.addingTimeInterval(1920))
    }

    @Test func samplesEveryFiveSeconds() {
        let ride = louisRide()
        let plan = WatchLink.healthPlan(for: ride)
        func count(_ id: HKQuantityTypeIdentifier) -> Int { plan.samples.filter { $0.quantityType == HKQuantityType(id) }.count }
        #expect(count(.cyclingPower) == 360 + 360)
        // No heart rate after the pause (0 = none measured) → no samples there.
        #expect(count(.heartRate) == 360)
        // Calories and distance only over riding time, adding up to the ride's totals exactly.
        func sum(_ id: HKQuantityTypeIdentifier, _ unit: HKUnit) -> Double {
            plan.samples.filter { $0.quantityType == HKQuantityType(id) }.reduce(0) { $0 + $1.quantity.doubleValue(for: unit) }
        }
        #expect(abs(sum(.distanceCycling, .meterUnit(with: .kilo)) - 28.4) < 0.001)
        #expect(abs(sum(.activeEnergyBurned, .kilocalorie()) - ride.kcal) < 0.001)
        let pauseStart = ride.date.addingTimeInterval(1800), pauseEnd = ride.date.addingTimeInterval(1920)
        #expect(!plan.samples.contains { $0.startDate < pauseEnd && $0.endDate > pauseStart })
    }

    @Test func treadmillUsesRunningTypes() {
        var ride = louisRide()
        ride.equipment = Equipment.treadmill.rawValue
        let types = Set(WatchLink.healthPlan(for: ride).samples.map(\.quantityType))
        #expect(types.contains(HKQuantityType(.distanceWalkingRunning)))
        #expect(types.contains(HKQuantityType(.runningSpeed)))
        #expect(!types.contains(HKQuantityType(.cyclingCadence)))
        #expect(!types.contains(HKQuantityType(.distanceCycling)))
    }

    @Test func distanceDecimalsShrinkAsTheNumberGrows() {
        Units.defaults.set(Units.Choice.metric.rawValue, forKey: Units.key)
        defer { Units.defaults.removeObject(forKey: Units.key) }
        let sep = Locale.current.decimalSeparator ?? ","
        #expect(Units.distanceText(1.87) == "1\(sep)87")
        #expect(Units.distanceText(9.99) == "9\(sep)99")
        #expect(Units.distanceText(9.996) == "10\(sep)0")
        #expect(Units.distanceText(20.24) == "20\(sep)2")
        #expect(Units.distanceText(134.6) == "135")
        #expect(Units.distanceText(20.24, digits: 2) == "20\(sep)24")
    }
}
