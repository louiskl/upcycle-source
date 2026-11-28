// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import CoreBluetooth
import Foundation

/// Nautilus bikes (B616, B628, U626 …): real power, read-only. Speed comes in mph except on
/// the B616. Spec: docs/protocols/nautilus.md.
final class NautilusDriver: SerialBikeDriver, BikeDriver {
    static let displayName = "Nautilus"
    static let isBeta = true
    override class var gatt: GATT {
        GATT(service: nil, write: [CBUUID(string: "1717B3C0-9803-11E3-90E1-0002A5D5C51B")],
             notify: [CBUUID(string: "A46A4A80-9803-11E3-8F3C-0002A5D5C51B"),
                      CBUUID(string: "6BE8F580-9803-11E3-AB03-0002A5D5C51B")])
    }
    static let maxLevel = 25

    static func matches(name: String, advertisedServices: [CBUUID]) -> Bool { name.hasAnyPrefix(["NAUTILUS B"]) }

    let capabilities = BikeCapabilities(measuresPower: true, canSetResistance: false, canSetTargetPower: false)
    private lazy var milesPerHour = !(peripheral.name ?? "").uppercased().contains("B616")
    private var level: UInt8?

    override var initSequence: [[UInt8]] { [[0x07, 0x01, 0xD3, 0x00, 0x1F, 0x05, 0x01]] }

    override func received(_ data: Data) {
        if data.count == 20 { level = BikeLevels.app(max(data.byte(18), 1), lo: 1, hi: Self.maxLevel); return }
        if var r = Self.parse(data, milesPerHour: milesPerHour) {
            r.level = level
            events.reading(r)
        }
    }

    /// 14 bytes: cadence (1), speed LE ÷100 (3-4), power LE ÷100 (6-7).
    static func parse(_ data: Data, milesPerHour: Bool) -> BikeReading? {
        guard data.count == 14 else { return nil }
        let cadence = data.byte(1)
        return BikeReading(cadence: cadence,
                           watts: cadence == 0 ? 0 : Int((Double(data.u16le(6)) / 100).rounded()),
                           speedKmh: Double(data.u16le(3)) / 100 * (milesPerHour ? 1.60934 : 1),
                           level: nil, distanceKm: nil)
    }
}
