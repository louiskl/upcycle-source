// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import CoreBluetooth
import Foundation

/// Sportstech EW-BK… and AF7019-type bikes ("F2" protocol, real power from the console).
/// The poll is the resistance command itself, so the target is re-sent every 200 ms.
/// Spec: docs/protocols/sportstech.md.
final class SportstechDriver: SerialBikeDriver, BikeDriver {
    static let displayName = "Sportstech"
    static let isBeta = true

    override class var gatt: GATT {
        GATT(service: CBUUID(string: "FFF0"), write: [CBUUID(string: "FFF2")], notify: [CBUUID(string: "FFF1")])
    }
    override class var pollInterval: TimeInterval { 0.2 }

    static let maxLevel = 23

    static func matches(name: String, advertisedServices: [CBUUID]) -> Bool {
        let n = name.uppercased()
        return n.hasPrefix("EW-BK") || (n.count == 7 && n.hasPrefix("AF"))
    }

    let capabilities = BikeCapabilities(measuresPower: true, canSetResistance: true, canSetTargetPower: false)

    private var target: UInt8 = 1

    override var initSequence: [[UInt8]] {
        [[0xF2, 0xC0, 0x00, 0xB2],
         [0xF2, 0xC1, 0x05, 0x01, 0xFF, 0xFF, 0xFF, 0xFF, 0xB5],
         [0xF2, 0xC4, 0x0D] + [UInt8](repeating: 0, count: 10) + [0xFF, 0xFF, 0xFF, 0xC0],
         [0xF2, 0xC3, 0x07, 0x01, 0x00, 0x00, 0x00, 0x00, 0xFF, 0xFF, 0xBB]]
    }

    override func poll() -> [UInt8]? {
        Self.resistanceCommand(BikeLevels.device(target, lo: 0, hi: Self.maxLevel))
    }

    override func tick(targetLevel: UInt8) { target = targetLevel }
    override func setLevel(_ level: UInt8) { target = level }

    override func received(_ data: Data) {
        // The bike doesn't report its level reliably; QZ shows the last one sent, so do we.
        guard var r = Self.parse(data) else { return }
        r.level = target
        events.reading(r)
    }

    // MARK: - Protocol (pure)

    static func resistanceCommand(_ level: Int) -> [UInt8] {
        [0xF2, 0xC3, 0x07, 0x04, UInt8(min(max(level, 0), maxLevel)), 0x00, 0x00, 0x00, 0xFF, 0xFF].withSum8
    }

    /// 20 bytes: power BE (9-10), speed BE ÷10 (12-13), cadence (17).
    static func parse(_ data: Data) -> BikeReading? {
        guard data.count == 20 else { return nil }
        let cadence = data.byte(17)
        return BikeReading(cadence: cadence,
                           watts: cadence == 0 ? 0 : data.u16be(9),
                           speedKmh: Double(data.u16be(12)) / 10,
                           level: nil,
                           distanceKm: nil)
    }
}
