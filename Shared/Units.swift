// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import Foundation

/// Distance and speed in the rider's units: km and km/h, or miles and mph. "Automatic" follows
/// the iPhone's measurement system (US, UK → miles); Settings can override it. Everything is
/// stored in km; only display converts.
enum Units {
    static let kmPerMile = 1.609344

    enum Choice: String, CaseIterable { case auto, metric, imperial }
    /// Shared with the widgets (app group); on the watch it's set from the iPhone's messages.
    static let defaults = UserDefaults(suiteName: "group.com.louisklinke.upcycle") ?? .standard
    static let key = "units"

    static var choice: Choice { Choice(rawValue: defaults.string(forKey: key) ?? "") ?? .auto }
    static var imperial: Bool { isImperial(choice, locale: .current) }

    static func isImperial(_ choice: Choice, locale: Locale) -> Bool {
        switch choice {
        case .auto: locale.measurementSystem != .metric
        case .metric: false
        case .imperial: true
        }
    }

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
