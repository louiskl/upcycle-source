// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import ActivityKit
import Foundation

/// Live Activity (lock screen + Dynamic Island) for a running ride. Shared by the app, which
/// starts and updates it, and the widget extension, which draws it.
struct RideActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var watts: Int
        var cadence: Int
        var speedKmh: Double
        var heartRate: Int
        var resistance: Int
        var distanceKm: Double
        /// Ride start, shifted forward by pauses, so `Text(timerInterval:)` shows moving time.
        var clockStart: Date
        var isPaused: Bool
        var stepName: String?
        /// End of the current step, for a live countdown without per-second updates.
        var stepEnds: Date?
        /// Machine kind (nil = bike, older states) and the treadmill hill in %.
        var equipment: String? = nil
        var incline: Double? = nil
    }

    var name: String
}

extension RideActivityAttributes.ContentState {
    var kind: Equipment { equipment.flatMap(Equipment.init(rawValue:)) ?? .bike }
    /// The main number: watts, on a treadmill the speed.
    var mainValue: String { kind == .treadmill ? Units.speedText(speedKmh) : "\(watts)" }
    var mainUnit: String { kind == .treadmill ? Units.speedUnit : "W" }
    /// The level slot: the hill on a treadmill, the resistance level elsewhere.
    var levelText: String {
        kind == .treadmill ? "\((incline ?? 0).formatted(.number.precision(.fractionLength(1)))) %" : String(localized: "Stufe \(resistance)")
    }
}
