// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import Foundation

/// User-tunable calibration. Stored in UserDefaults so the managers can read the current
/// values without extra plumbing, and bound into the settings UI via @AppStorage.
enum SettingsKey {
    static let flatResistance = "flatResistance"
    static let gradeSlope = "gradeSlope"
    static let powerFactor = "powerFactor"
    static let minResistance = "minResistance"
    static let wattCorrection = "wattCorrection"  // percent, for bikes that send their own watts
    static let ftp = "ftp"
    static let weightKg = "weightKg"            // body weight for treadmill watts
    static let ftpTestedAt = "ftpTestedAt"      // Date of the last power test
    static let ftpPrevious = "ftpPrevious"      // value before that test, for "+12 %"
}

/// "Deine Leistung" (FTP): watts you can hold for about an hour. Until the rider takes the test it's a
/// guess from the onboarding level; a test every 6 weeks keeps workouts and Auto-Watt right.
enum Power {
    static let retestDays = 42

    static func startValue(level: String) -> Int {
        switch level { case "new": 110; case "sporty": 200; default: 150 }
    }

    static func retestDue(testedAt: Date?, now: Date = .now) -> Bool {
        guard let testedAt else { return false }
        return now.timeIntervalSince(testedAt) >= Double(retestDays) * 86_400
    }
}

enum SettingsDefault {
    /// Resistance level used on flat ground (0 % grade).
    ///
    /// The original value of 8 (out of 32) turned out far too easy: analysis of a real
    /// 43-minute ride showed the rider spinning at a median of 100 rpm with 78 % of the ride
    /// above 95 rpm, and the resistance never leaving the 5...12 band. A higher baseline
    /// pushes cadence back towards the efficient 80-95 rpm range.
    static let flatResistance = 12

    /// How many resistance levels one percent of grade is worth.
    ///
    /// At 2.0, a -5 % descent lands near level 2 and a +10 % climb saturates the bike's
    /// maximum, so the full 1...32 range actually gets used.
    static let gradeSlope = 2.0

    /// Watts produced per (resistance level x rpm).
    ///
    /// The bike has no power meter at all - the field qdomyos-zwift reads as watts is really
    /// the bike's speed readout in 0.1 km/h, a fixed 2.58x multiple of cadence that ignores
    /// resistance entirely (verified across 10 samples, cadence 21...96, resistance 1...8).
    /// So power is modelled instead: magnetic brake torque scales with the level, and
    /// power = torque x angular velocity, hence P = factor * level * cadence.
    ///
    /// 0.16 anchors a moderate endurance effort (level 12, 85 rpm) at about 165 W, puts a
    /// 5 % climb (level 22, 70 rpm) near 250 W, and soft-pedalling down a descent
    /// (level 2, 100 rpm) around 32 W.
    static let powerFactor = 0.16

    /// Never drop below this resistance level, even on a steep descent, so the pedals still
    /// have something to push against instead of spinning freely.
    static let minResistance = 2
}

extension UserDefaults {
    /// Functional threshold power in watts; set by the FTP test or by hand.
    var ftp: Int {
        let value = integer(forKey: SettingsKey.ftp)
        return value == 0 ? 150 : value
    }

    /// Body weight for treadmill watts (default 75 kg, like Android).
    var weightKg: Double {
        let value = double(forKey: SettingsKey.weightKg)
        return value == 0 ? 75 : value
    }

    var flatResistance: Int {
        let value = integer(forKey: SettingsKey.flatResistance)
        return value == 0 ? SettingsDefault.flatResistance : value
    }

    var gradeSlope: Double {
        let value = double(forKey: SettingsKey.gradeSlope)
        return value == 0 ? SettingsDefault.gradeSlope : value
    }

    var powerFactor: Double {
        let value = double(forKey: SettingsKey.powerFactor)
        return value == 0 ? SettingsDefault.powerFactor : value
    }

    /// Correction for the bike's own watts, as a factor (1 = leave them alone).
    var wattCorrection: Double {
        let value = integer(forKey: SettingsKey.wattCorrection)
        return value == 0 ? 1 : Double(value) / 100
    }

    var minResistance: Int {
        let value = integer(forKey: SettingsKey.minResistance)
        return value == 0 ? SettingsDefault.minResistance : value
    }
}
