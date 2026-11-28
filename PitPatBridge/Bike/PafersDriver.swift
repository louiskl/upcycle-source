// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import CoreBluetooth
import Foundation

/// Pafers bikes (`PAFERS_`; Pafers treadmills share the name, QZ assumes a bike): real
/// power, resistance 1...24. Spec: docs/protocols/pafers.md.
final class PafersDriver: SerialBikeDriver, BikeDriver {
    static let displayName = "Pafers"
    static let isBeta = true
    private static func uuid(_ n: String) -> CBUUID { CBUUID(string: "72D7000\(n)-501F-46F7-95F9-23846EE1ABA3") }
    override class var gatt: GATT { GATT(service: uuid("1"), write: [uuid("2")], notify: [uuid("3")]) }
    override class var pollInterval: TimeInterval { 2 }
    static let maxLevel = 24

    static func matches(name: String, advertisedServices: [CBUUID]) -> Bool { name.hasAnyPrefix(["PAFERS_"]) }

    let capabilities = BikeCapabilities(measuresPower: true, canSetResistance: true, canSetTargetPower: false)
    private var reportedLevel: Int?

    override var initSequence: [[UInt8]] {
        [[0x55, 0xBB, 0x01, 0xFF], [0x55, 0x0C, 0x01, 0xFF], [0x55, 0x25, 0x01, 0xFF], [0x55, 0x0A, 0x01, 0x01]]
    }
    override func poll() -> [UInt8]? { [0x55, 0x0D, 0x0A] + [UInt8](repeating: 0xFF, count: 10) }
    override func tick(targetLevel: UInt8) { setLevel(targetLevel) }

    override func setLevel(_ level: UInt8) {
        let device = BikeLevels.device(level, lo: 1, hi: Self.maxLevel)
        guard reportedLevel != nil, device != reportedLevel else { return }
        send(Self.resistanceCommand(device))
    }

    override func received(_ data: Data) {
        guard let r = Self.parse(data) else { return }
        reportedLevel = data.byte(5)
        events.reading(r)
    }

    static func resistanceCommand(_ level: Int) -> [UInt8] { [0x55, 0x11, 0x01, UInt8(min(max(level, 1), maxLevel))] }

    /// 10 bytes: speed km/h (3), level (5), cadence (7), power BE (8-9).
    static func parse(_ data: Data) -> BikeReading? {
        guard data.count == 10 else { return nil }
        let cadence = data.byte(7)
        return BikeReading(cadence: cadence, watts: cadence == 0 ? 0 : data.u16be(8), speedKmh: Double(data.byte(3)),
                           level: BikeLevels.app(max(data.byte(5), 1), lo: 1, hi: maxLevel), distanceKm: nil)
    }
}
