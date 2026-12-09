// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import Foundation
#if canImport(HealthKit)
import HealthKit
#endif

/// What kind of machine it is (same names as the Kotlin core's `Equipment`, stored in rides and sent to the watch).
enum Equipment: String, Codable, CaseIterable, Sendable {
    case bike, treadmill, rower, elliptical

    /// What the rider picked as their machine at home (onboarding); a connected one wins.
    static var home: Equipment { Equipment(rawValue: UserDefaults.standard.string(forKey: "homeEquipment") ?? "") ?? .bike }

    /// Own icon in the asset catalog (Icons/).
    var icon: String {
        switch self {
        case .bike: "spinbike"
        case .treadmill: "treadmill"
        case .rower: "rower"
        case .elliptical: "elliptical"
        }
    }

    /// SF Symbol (watch, where the own icons aren't bundled).
    var symbol: String {
        switch self {
        case .bike: "figure.indoor.cycle"
        case .treadmill: "figure.run.treadmill"
        case .rower: "figure.rower"
        case .elliptical: "figure.elliptical"
        }
    }

    var title: String {
        switch self {
        case .bike: String(localized: "Bike")
        case .treadmill: String(localized: "Laufband")
        case .rower: String(localized: "Rudergerät")
        case .elliptical: String(localized: "Crosstrainer")
        }
    }

    /// Why the search sees nothing yet: most machines only advertise once they're moving or switched on.
    var wakeHint: String {
        switch self {
        case .bike: String(localized: "Suche … kurz in die Pedale treten, dann wacht das Bike auf.")
        case .treadmill: String(localized: "Suche … Laufband einschalten, dann taucht es hier auf.")
        case .rower: String(localized: "Suche … ein paar Züge rudern, dann wacht das Gerät auf.")
        case .elliptical: String(localized: "Suche … kurz loslaufen, dann wacht das Gerät auf.")
        }
    }

    /// Cadence means rpm on a bike, steps or strokes per minute on the rest.
    var cadenceUnit: String { self == .bike ? "rpm" : "spm" }

    var cadenceTitle: String {
        switch self {
        case .bike: String(localized: "Trittfrequenz")
        case .rower: String(localized: "Schlagzahl")
        default: String(localized: "Schrittfrequenz")
        }
    }

    /// Program steps say "Einfahren"/"Ausfahren" (cycling words); other machines show neutral ones.
    func stepName(_ name: String) -> String {
        guard self != .bike else { return name }
        if name == String(localized: "Einfahren") { return String(localized: "Aufwärmen") }
        if name == String(localized: "Ausfahren") { return String(localized: "Abkühlen") }
        return name
    }

    #if canImport(HealthKit)
    var activityType: HKWorkoutActivityType {
        switch self {
        case .bike: .cycling
        case .treadmill: .running
        case .rower: .rowing
        case .elliptical: .elliptical
        }
    }

    /// Where the distance goes in Health (a cross trainer's "distance" isn't one Health has).
    var distanceType: HKQuantityType? {
        switch self {
        case .bike: HKQuantityType(.distanceCycling)
        case .treadmill: HKQuantityType(.distanceWalkingRunning)
        case .rower: if #available(iOS 18, watchOS 11, macCatalyst 18, *) { HKQuantityType(.distanceRowing) } else { nil }
        case .elliptical: nil
        }
    }

    /// Live power and speed samples for the workout (Health has them for cycling and running only).
    var powerType: HKQuantityType? {
        switch self {
        case .bike: HKQuantityType(.cyclingPower)
        case .treadmill: HKQuantityType(.runningPower)
        default: nil
        }
    }

    var speedType: HKQuantityType? {
        switch self {
        case .bike: HKQuantityType(.cyclingSpeed)
        case .treadmill: HKQuantityType(.runningSpeed)
        default: nil
        }
    }
    #endif
}

/// Treadmill and rower numbers (same formulas as the Kotlin core's `TreadmillModel`/`RowerModel`).
enum MachineMath {
    /// Walking/running power from speed, hill and body weight (ACSM, as QZ).
    static func treadmillWatts(speedKmh: Double, inclinePercent: Double, weightKg: Double) -> Int {
        guard speedKmh > 0.3 else { return 0 }
        let horizontal = 75.0 * 3.5 * speedKmh * weightKg / 1000
        let vertical = 9.81 * weightKg * (speedKmh / 3.6) * (max(inclinePercent, 0) / 100)
        return Int((horizontal + vertical).rounded())
    }

    /// Steps per minute estimated from speed (walking below 7 km/h).
    static func treadmillCadence(speedKmh: Double) -> Int {
        if speedKmh <= 0.3 { return 0 }
        return Int((speedKmh < 7 ? 90 + 5 * speedKmh : 150 + 1.5 * speedKmh).rounded())
    }

    /// "5:30" per km (per mile when imperial); "--" when standing.
    static func paceText(speedKmh: Double, imperial: Bool) -> String {
        guard speedKmh >= 0.5 else { return "--" }
        let s = Int((3600 * (imperial ? 1.609344 : 1) / speedKmh).rounded())
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    /// Rower split per 500 m, "2:05".
    static func splitText(speedKmh: Double) -> String {
        guard speedKmh >= 0.5 else { return "--" }
        let s = Int((1800 / speedKmh).rounded())
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    static func rowerWatts(split: Double) -> Int { split <= 0 ? 0 : Int((2.80 / pow(split / 500, 3)).rounded()) }
    static func rowerSpeed(split: Double) -> Double { split <= 0 || split >= 65535 ? 0 : 1800 / split }
}
