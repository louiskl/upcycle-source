// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import CoreBluetooth
import Foundation

/// Ultrasport X-Bike: real power, read-only. Cadence byte 10 is unconfirmed (QZ leaves it
/// commented out). Spec: docs/protocols/ultrasport.md.
final class UltrasportDriver: SerialBikeDriver, BikeDriver {
    static let displayName = "Ultrasport X-Bike"
    static let isBeta = true
    override class var gatt: GATT {
        GATT(service: CBUUID(string: "FFF0"), write: [CBUUID(string: "FFF6")], notify: [CBUUID(string: "FFF6")])
    }
    static func matches(name: String, advertisedServices: [CBUUID]) -> Bool { name.hasAnyPrefix(["X-BIKE"]) }

    let capabilities = BikeCapabilities(measuresPower: true, canSetResistance: false, canSetTargetPower: false)
    static let a: [UInt8] = [0xFF, 0xFD, 0x03, 0x00, 0xEC]
    static let b: [UInt8] = [0xFF, 0xAA, 0xEC]

    override var initSequence: [[UInt8]] { [Self.a, Self.b] + Array(repeating: Self.a, count: 7) + [Self.b] }
    override func poll() -> [UInt8]? { Self.a }

    override func received(_ data: Data) {
        if let r = Self.parse(data) { events.reading(r) }
    }

    /// 18 bytes: power BE (5-6), cadence (10, unconfirmed).
    static func parse(_ data: Data) -> BikeReading? {
        guard data.count == 18 else { return nil }
        let cadence = data.byte(10)
        return BikeReading(cadence: cadence, watts: cadence == 0 ? 0 : data.u16be(5), speedKmh: nil, level: nil, distanceKm: nil)
    }
}
