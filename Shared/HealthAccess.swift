// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import HealthKit

/// One set of Health permissions for iPhone and Apple Watch. The iPhone asks for all of them in
/// onboarding, so the watch app normally finds them decided and doesn't ask a second time.
enum HealthAccess {
    static let share: Set<HKSampleType> = {
        var types: Set<HKSampleType> = [
        HKQuantityType.workoutType(), HKQuantityType(.activeEnergyBurned), HKQuantityType(.heartRate),
        HKQuantityType(.distanceCycling), HKQuantityType(.cyclingPower), HKQuantityType(.cyclingCadence),
        HKQuantityType(.cyclingSpeed),
        // Treadmills and rowers.
        HKQuantityType(.distanceWalkingRunning), HKQuantityType(.runningPower), HKQuantityType(.runningSpeed),
        ]
        if #available(iOS 18, watchOS 11, macCatalyst 18, *) { types.insert(HKQuantityType(.distanceRowing)) }
        return types
    }()
    static let read: Set<HKObjectType> = [
        HKQuantityType(.heartRate), HKQuantityType(.activeEnergyBurned), HKCharacteristicType(.dateOfBirth),
    ]

    /// The ones a ride really needs: the workout itself, calories and heart rate.
    static let essential: [HKSampleType] = [
        HKQuantityType.workoutType(), HKQuantityType(.activeEnergyBurned), HKQuantityType(.heartRate),
    ]

    enum State { case notAsked, complete, partial }

    /// Apple's sheet starts with every switch off, so "partial" is common (workouts on, calories off).
    static func state(_ store: HKHealthStore) -> State {
        let statuses = essential.map { store.authorizationStatus(for: $0) }
        if statuses.allSatisfy({ $0 == .sharingAuthorized }) { return .complete }
        if statuses.allSatisfy({ $0 == .notDetermined }) { return .notAsked }
        return statuses.contains(.notDetermined) ? .notAsked : .partial
    }

    /// 220 − age from Health's birth date (nil without permission or birth date).
    static func ageMaxHeartRate(_ store: HKHealthStore, now: Date = Date()) -> Int? {
        guard let birth = try? store.dateOfBirthComponents().date,
              let age = Calendar.current.dateComponents([.year], from: birth, to: now).year, age > 10 else { return nil }
        return 220 - age
    }
}
