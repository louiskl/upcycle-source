// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import CoreBluetooth
import Foundation

/// Skandika Wiri / Morpheus (BFCP…, HT + 9 or 10 characters): BCD values, the poll carries the
/// wanted level 1...32. X-2000 (types 20/30) is guessed from the name and corrected by the first data packet.
/// Spec: docs/protocols/skandika.md.
final class SkandikaDriver: SerialBikeDriver, BikeDriver {
    static let displayName = "Skandika"
    static let isBeta = false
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
    /// Skandika X-2000 protocol: QZ uses it by default for 11-character `HT…` names
    /// (X-2000 Foldaway, HT211212095): other init, 6-byte level packets, types 20/30.
    private(set) var x2000: Bool
    private var target: UInt8 = 1

    required init(peripheral: CBPeripheral, events: BikeDriverEvents) {
        x2000 = Self.isX2000(name: peripheral.name ?? "")
        super.init(peripheral: peripheral, events: events)
    }

    static func isX2000(name: String) -> Bool { name.uppercased().hasPrefix("HT") && name.count == 11 }

    /// The 12-byte type byte tells the variant (00/10 standard, 20/30 X-2000): some 11-character Morpheus send standard.
    static func variantIsX2000(_ data: Data) -> Bool? {
        guard data.count == 12 else { return nil }
        switch data.byte(1) {
        case 0x00, 0x10: return false
        case 0x20, 0x30: return true
        default: return nil
        }
    }
    private var pollTick = 0
    private var state = State()

    override var initSequence: [[UInt8]] {
        x2000 ? [[0x40, 0x00, 0x9A, 0x38, 0x12], [0x40, 0x00, 0x9A, 0x38, 0x12]] : [[0x40, 0x00, 0x9A, 0x24, 0xFE]]
    }

    override func poll() -> [UInt8]? {
        defer { pollTick += 1 }
        return pollTick % 3 == 2 ? nil : Self.pollCommand(Int(target))
    }

    override func tick(targetLevel: UInt8) { target = targetLevel }
    override func setLevel(_ level: UInt8) { target = level }

    override func received(_ data: Data) {
        if let v = Self.variantIsX2000(data) { x2000 = v }
        guard Self.apply(data, to: &state, x2000: x2000) else { return }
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

    /// 5 bytes (X-2000: 6): level (2). 12 bytes: type 00 (X-2000: 20) speed, type 10 (X-2000: 30)
    /// cadence, power in all (BCD).
    static func apply(_ data: Data, to s: inout State, x2000: Bool = false) -> Bool {
        switch data.count {
        case x2000 ? 6 : 5:
            if data.byte(2) < 33 { s.level = max(data.byte(2), 1) }
            return false
        case 12:
            let v = data.bcd(2) * 100 + data.bcd(3)
            if data.byte(1) == (x2000 ? 0x20 : 0x00) { s.speedKmh = Double(v) / 10 }
            if data.byte(1) == (x2000 ? 0x30 : 0x10) { s.cadence = v }
            s.watts = data.bcd(9) * 100 + data.bcd(10)
            return true
        default:
            return false
        }
    }
}
