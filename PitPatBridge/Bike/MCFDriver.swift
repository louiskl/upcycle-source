// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import CoreBluetooth
import Foundation

/// MCF bikes: Nordic UART, 20-byte frames, real power, read-only.
/// Spec: docs/protocols/mcf.md.
final class MCFDriver: SerialBikeDriver, BikeDriver {
    static let displayName = "MCF"
    static let isBeta = true
    override class var gatt: GATT { nordicUART }
    override class var pollInterval: TimeInterval { 0.3 }
    static let maxLevel = 14

    static func matches(name: String, advertisedServices: [CBUUID]) -> Bool { name.hasAnyPrefix(["MCF-"]) }

    let capabilities = BikeCapabilities(measuresPower: true, canSetResistance: false, canSetTargetPower: false)

    static let i1 = frame(0xD0, [])
    static let i2 = frame(0xD1, [0x01, 0, 0, 0, 0])
    static let i3 = frame(0xD3, [0x01, 0x00, 0x00, 0x34, 0x01, 0x00, 0x63, 0x00, 0xB7, 0x00, 0x00, 0x00, 0x00])
    static let i4 = frame(0xD4, [UInt8](repeating: 0, count: 13) + [0x1F, 0x0F])
    static let i5 = frame(0xD5, [UInt8](repeating: 0, count: 13))
    static let i6 = frame(0xD5, [0x01] + [UInt8](repeating: 0, count: 12))

    override var initSequence: [[UInt8]] { [Self.i1, Self.i2, Self.i3, Self.i1, Self.i1, Self.i4, Self.i5, Self.i6, Self.i5] }
    override func poll() -> [UInt8]? { Self.i6 }

    override func received(_ data: Data) {
        if let r = Self.parse(data) { events.reading(r) }
    }

    /// `F9 <cmd> <len> <data> <sum>`, padded with 00 to 20 bytes.
    static func frame(_ cmd: UInt8, _ data: [UInt8]) -> [UInt8] {
        let body = ([0xF9, cmd, UInt8(data.count)] + data).withSum8
        return body + [UInt8](repeating: 0, count: max(20 - body.count, 0))
    }

    /// 20 bytes, type E5: power BE (9-10), speed BE ÷10 (11-12), level (13), cadence (15).
    static func parse(_ data: Data) -> BikeReading? {
        guard data.count == 20, data.byte(1) == 0xE5 else { return nil }
        let cadence = data.byte(15)
        return BikeReading(cadence: cadence, watts: cadence == 0 ? 0 : data.u16be(9),
                           speedKmh: Double(data.u16be(11)) / 10,
                           level: BikeLevels.app(max(data.byte(13), 1), lo: 1, hi: maxLevel), distanceKm: nil)
    }
}
