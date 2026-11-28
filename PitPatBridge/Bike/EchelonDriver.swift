// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import CoreBluetooth
import Foundation

/// Echelon Connect Sport / EX series. Newer firmware is locked (`F0 E0`) until the official
/// Echelon app has unlocked it once; we only log that for now.
/// Spec: docs/protocols/echelon.md.
final class EchelonDriver: SerialBikeDriver, BikeDriver {
    static let displayName = "Echelon"
    static let isBeta = true

    override class var gatt: GATT {
        GATT(service: CBUUID(string: "0BF669F1-45F2-11E7-9598-0800200C9A66"),
             write: [CBUUID(string: "0BF669F2-45F2-11E7-9598-0800200C9A66")],
             notify: [CBUUID(string: "0BF669F3-45F2-11E7-9598-0800200C9A66"),
                      CBUUID(string: "0BF669F4-45F2-11E7-9598-0800200C9A66")])
    }
    override class var pollInterval: TimeInterval { 2 }

    private static let notBikes = ["ECH-ROW", "ROWSPORT", "ROW-7S-", "ROW-S", "ECH-STRIDE", "ECH-UK-",
                                   "ECH-FR-", "STRIDE", "ECH-SD-SPT", "ECH-EC-SPT",
                                   "ECHO"]   // Rogue Echo Bike speaks FTMS

    static func matches(name: String, advertisedServices: [CBUUID]) -> Bool {
        let n = name.uppercased()
        return n.hasPrefix("ECH") && !notBikes.contains { n.hasPrefix($0) }
    }

    let capabilities = BikeCapabilities(measuresPower: false, canSetResistance: true, canSetTargetPower: false)

    private var counter: UInt8 = 0
    private var reportedLevel: UInt8?
    private var sentLevel: UInt8?

    override var initSequence: [[UInt8]] {
        Array(repeating: [0xF0, 0xA1, 0x00, 0x91], count: 4)
            + [[0xF0, 0xA3, 0x00, 0x93], [0xF0, 0xA1, 0x00, 0x91], [0xF0, 0xB0, 0x01, 0x01, 0xA2]]
    }

    override func poll() -> [UInt8]? {
        counter = counter == 255 ? 1 : counter + 1
        return Self.pollCommand(counter)
    }

    override func tick(targetLevel: UInt8) {
        if sentLevel != targetLevel { setLevel(targetLevel) }
    }

    /// The bike's scale is 1...32, the same as the app's.
    override func setLevel(_ level: UInt8) {
        sentLevel = level
        send(Self.resistanceCommand(level))
    }

    override func received(_ data: Data) {
        switch Self.parse(data) {
        case .level(let l): reportedLevel = l
        case .metrics(let cadence, let km):
            events.reading(BikeReading(cadence: cadence, watts: nil, speedKmh: BikeLevels.speed(cadence: cadence),
                                       level: reportedLevel, distanceKm: km))
        case .locked: events.log("Echelon gesperrt: einmal mit der Echelon-App entsperren")
        case .unlocked: events.log("Echelon entsperrt")
        case nil: break
        }
    }

    // MARK: - Protocol (pure)

    enum Packet: Equatable {
        case level(UInt8)
        case metrics(cadence: Int, distanceKm: Double)
        case locked, unlocked
    }

    static func pollCommand(_ counter: UInt8) -> [UInt8] { [0xF0, 0xA0, 0x01, max(counter, 1)].withSum8 }

    static func resistanceCommand(_ level: UInt8) -> [UInt8] {
        [0xF0, 0xB1, 0x01, min(max(level, 1), 32)].withSum8
    }

    static func parse(_ data: Data) -> Packet? {
        let b = [UInt8](data)
        if b == [0xF0, 0xA5, 0x01, 0x0E, 0xA4] { return .unlocked }
        guard b.count >= 2, b[0] == 0xF0 else { return nil }
        switch (b[1], b.count) {
        case (0xD2, 5): return .level(b[3])
        case (0xD1, 13): return .metrics(cadence: Int(b[10]), distanceKm: Double(data.u16be(7)) / 100)
        case (0xE0, 8): return .locked
        default: return nil
        }
    }
}
