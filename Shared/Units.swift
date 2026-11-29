// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import Foundation

/// Distance and speed in the rider's units: km and km/h, or miles and mph where the iPhone's
/// measurement system says so (US, UK). Everything is stored in km; only display converts.
enum Units {
    static let kmPerMile = 1.609344

    static var imperial: Bool { Locale.current.measurementSystem != .metric }

    static var distanceUnit: String { imperial ? "mi" : "km" }
    static var speedUnit: String { imperial ? "mph" : "km/h" }

    static func distance(_ km: Double) -> Double { imperial ? km / kmPerMile : km }
    static func speed(_ kmh: Double) -> Double { imperial ? kmh / kmPerMile : kmh }

    /// "12,34" in km or mi.
    static func distanceText(_ km: Double, digits: Int = 2) -> String {
        distance(km).formatted(.number.precision(.fractionLength(digits)))
    }

    /// "31,4" in km/h or mph.
    static func speedText(_ kmh: Double) -> String {
        speed(kmh).formatted(.number.precision(.fractionLength(1)))
    }
}
