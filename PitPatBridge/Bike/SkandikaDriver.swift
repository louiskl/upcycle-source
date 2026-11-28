// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import CoreBluetooth
import Foundation

/// Skandika Wiri / Morpheus (BFCP…, HT + 9 or 10 characters): BCD values, the poll carries the
/// wanted level 1...32. The X-2000 variant needs a user setting in QZ and is left out.
/// Spec: docs/protocols/skandika.md.
final class SkandikaDriver: SerialBikeDriver, BikeDriver {
    static let displayName = "Skandika"
    static let isBeta = true
    override class var gatt: GATT {
        GATT(service: CBUUID(string: "FFF0"), write: [CBUUID(string: "FFF2")], notify: [CBUUID(string: "FFF1")])
    }
    override class var pollInterval: TimeInterval { 0.3 }

    static func matches(name: String, advertisedServices: [CBUUID]) -> Bool {
        let n = name.uppercased()
        guard !advertisedServices.contains(FTMSDriver.service) else { return false }
        return n.hasPrefix("BFCP") || (n.hasPrefix("HT") && (n.count == 11 || n.count == 12))
    }

    let capabilities = BikeCapabilities(measuresPower: true, canSetResistance: true, canSetTargetPower: false)
    private var target: UInt8 = 1
    private var pollTick = 0
    private var state = State()

    override var initSequence: [[UInt8]] { [[0x40, 0x00, 0x9A, 0x24, 0xFE]] }

    override func poll() -> [UInt8]? {
        defer { pollTick += 1 }
        return pollTick % 3 == 2 ? nil : Self.pollCommand(Int(target))
    }

    override func tick(targetLevel: UInt8) { target = targetLevel }
    override func setLevel(_ level: UInt8) { target = level }

    override func received(_ data: Data) {
        guard Self.apply(data, to: &state) else { return }
        // The bike takes the level over slowly; like QZ, show the requested one.
        events.reading(BikeReading(cadence: state.cadence, watts: state.cadence == 0 ? 0 : state.watts,
                                   speedKmh: state.speedKmh, level: target, distanceKm: nil))
    }

    // MARK: - Protocol (pure)

    struct State: Equatable {
        var cadence = 0
        var speedKmh = 0.0
        var watts = 0
        var level: Int?
    }

    /// `20 01 <level 1...32> 00 <sum>`.
    static func pollCommand(_ level: Int) -> [UInt8] { [0x20, 0x01, UInt8(min(max(level, 1), 32)), 0x00].withSum8 }

    /// 5 bytes: level (2). 12 bytes: type 00 speed, type 10 cadence, power in all (BCD).
    static func apply(_ data: Data, to s: inout State) -> Bool {
        switch data.count {
        case 5:
            if data.byte(2) < 33 { s.level = max(data.byte(2), 1) }
            return false
        case 12:
            let v = data.bcd(2) * 100 + data.bcd(3)
            if data.byte(1) == 0x00 { s.speedKmh = Double(v) / 10 }
            if data.byte(1) == 0x10 { s.cadence = v }
            s.watts = data.bcd(9) * 100 + data.bcd(10)
            return true
        default:
            return false
        }
    }
}
