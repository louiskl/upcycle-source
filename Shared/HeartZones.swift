// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import Foundation

/// Heart rate zones 1…5, identical on iPhone and Apple Watch. The iPhone owns the setting and
/// sends the zone limits with its messages; the watch stores and uses exactly those.
/// Default: 60/70/80/90 % of the max heart rate (manual, else 220 − age from Health, else 190).
enum HeartZones {
    static let defaults = Units.defaults
    static let maxKey = "hrMax"            // manual max heart rate, 0 = automatic
    static let ageMaxKey = "hrMaxFromAge"  // 220 − age, written whenever Health gives a birth date
    static let limitsKey = "hrLimits"      // own lower limits of zones 2…5 in bpm, absent = from max
    static let fallbackMax = 190
    static let percents = [0.6, 0.7, 0.8, 0.9]

    static var manualMax: Int { defaults.integer(forKey: maxKey) }
    static var ageMax: Int { defaults.integer(forKey: ageMaxKey) }
    static var maxHR: Int { manualMax > 0 ? manualMax : (ageMax > 0 ? ageMax : fallbackMax) }
    static var customLimits: [Int]? { (defaults.array(forKey: limitsKey) as? [Int]).flatMap(valid) }
    /// Lower limits of zones 2, 3, 4 and 5.
    static var limits: [Int] { customLimits ?? limits(maxHR: maxHR) }

    static func limits(maxHR: Int) -> [Int] { percents.map { Int((Double(maxHR) * $0).rounded()) } }

    static func valid(_ l: [Int]) -> [Int]? {
        l.count == 4 && l[0] > 40 && zip(l, l.dropFirst()).allSatisfy { $0 < $1 } ? l : nil
    }

    /// 0 = no reading, else 1…5.
    static func zone(_ bpm: Int, limits l: [Int]? = nil) -> Int {
        guard bpm > 0 else { return 0 }
        return 1 + (l ?? limits).filter { bpm >= $0 }.count
    }

    /// iPhone → watch: the limits in use right now.
    static var message: [String: Any] { ["zones": limits] }

    /// Watch side: adopt the iPhone's limits.
    static func adopt(_ message: [String: Any]) {
        guard let l = message["zones"] as? [Int], let v = valid(l), v != customLimits else { return }
        defaults.set(v, forKey: limitsKey)
    }
}
