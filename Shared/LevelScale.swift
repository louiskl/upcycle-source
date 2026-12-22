// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import Foundation

/// How resistance is SHOWN. Inside, every level stays 1...32 (bridge, programs, saved rides); a rider whose
/// bike has 16 levels can see 1...16 instead (Ivan, MRK-S15, 22.12.2026). 32 = no conversion at all.
enum LevelScale {
    static let key = "shownMaxLevel"
    static let internalMax = 32
    static let range = 8...32

    static var shownMax: Int {
        let v = UserDefaults.standard.integer(forKey: key)
        return range.contains(v) ? v : internalMax
    }

    static func shown(_ level: Double, max: Int = shownMax) -> Double {
        max == internalMax ? level : 1 + (level - 1) * Double(max - 1) / Double(internalMax - 1)
    }

    static func shown(_ level: Int, max: Int = shownMax) -> Int { Int(shown(Double(level), max: max).rounded()) }

    /// A difference in levels ("2 levels per % of grade") on the rider's scale.
    static func perGrade(_ delta: Double) -> Double { shown(1 + delta) - 1 }

    /// One tap = one level on the rider's scale.
    static func stepped(_ level: Int, by delta: Int, max: Int = shownMax) -> Int {
        let target = min(Swift.max(shown(level, max: max) + delta, 1), max)
        return Int((1 + Double(target - 1) * Double(internalMax - 1) / Double(max - 1)).rounded())
    }
}

extension Ride.Sample {
    var shownResistance: Int { LevelScale.shown(resistance) }
}
