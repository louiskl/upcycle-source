// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import Foundation

/// A bike found nearby that one of our drivers can handle.
struct BikeCandidate: Identifiable, Equatable {
    let id: UUID
    let name: String
    let driverName: String
    let isBeta: Bool
    var rssi: Int
    var equipment: Equipment = .bike

    /// 0...3 bars from the signal strength (RSSI in dBm).
    var signalBars: Int {
        switch rssi {
        case -60...0: return 3
        case -75 ..< -60: return 2
        case -90 ..< -75: return 1
        default: return 0
        }
    }

    /// Verified drivers first, then the strongest signal (the bike you sit on is usually closest).
    static func order(_ a: BikeCandidate, _ b: BikeCandidate) -> Bool {
        if a.isBeta != b.isBeta { return !a.isBeta }
        return a.rssi > b.rssi
    }
}
