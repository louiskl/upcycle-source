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
    }

    var name: String
}
