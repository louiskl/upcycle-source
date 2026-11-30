// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import CoreBluetooth
import Foundation

/// Older Yesoul bikes (S3 etc.): read-only, real power, resistance only by the knob.
/// Newer Yesoul models speak FTMS and go to `FTMSDriver`.
/// Spec: docs/protocols/yesoul.md.
final class YesoulDriver: SerialBikeDriver, BikeDriver {
    static let displayName = String(localized: "Yesoul (älteres Modell)")
    static let isBeta = true

    override class var gatt: GATT {
        GATT(service: CBUUID(string: "FFF0"), write: [CBUUID(string: "FFF1")], notify: [CBUUID(string: "FFF4")])
    }

    static let maxLevel = 15

    static func matches(name: String, advertisedServices: [CBUUID]) -> Bool {
        let n = name.uppercased()
        // A bike called exactly "YESOUL" that advertises FTMS is a new one.
        if n == "YESOUL", advertisedServices.contains(FTMSDriver.service) { return false }
        return n.hasPrefix("YESOUL") || n.hasPrefix("YS_G1M_")
    }

    let capabilities = BikeCapabilities(measuresPower: true, canSetResistance: false, canSetTargetPower: false)

    // ponytail: the spec writes this before enabling notifications; the base sends it right
    // after. Swap the order if a bike stays silent.
    override var initSequence: [[UInt8]] { [[0xF5, 0x20, 0x20, 0x40, 0xF6]] }

    override func received(_ data: Data) {
        if let r = Self.parse(data) { events.reading(r) }
    }

    /// 12 bytes: distance BE ÷100 km (2-3), level (4), cadence (6), power BE (7-8).
    static func parse(_ data: Data) -> BikeReading? {
        guard data.count == 12 else { return nil }
        let cadence = data.byte(6)
        return BikeReading(cadence: cadence,
                           watts: cadence == 0 ? 0 : data.u16be(7),
                           speedKmh: BikeLevels.speed(cadence: cadence),
                           level: BikeLevels.app(data.byte(4), lo: 1, hi: maxLevel),
                           distanceKm: nil)   // QZ integrates speed and only logs bytes 2-3
    }
}
