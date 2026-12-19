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
    /// The bike's own level range from its answer to A3 (official Echelon library); nil = 1...32 as before.
    private var range: (min: Int, max: Int)?

    /// Shared with the Echelon rower (same frames).
    static let initCommands: [[UInt8]] = Array(repeating: [0xF0, 0xA1, 0x00, 0x91], count: 4)
        + [[0xF0, 0xA3, 0x00, 0x93], [0xF0, 0xA1, 0x00, 0x91], [0xF0, 0xB0, 0x01, 0x01, 0xA2]]

    override var initSequence: [[UInt8]] { Self.initCommands }

    override func poll() -> [UInt8]? {
        counter = counter == 255 ? 1 : counter + 1
        return Self.pollCommand(counter)
    }

    override func tick(targetLevel: UInt8) {
        if sentLevel != targetLevel { setLevel(targetLevel) }
    }

    /// The bike's scale is 1...32, the same as the app's – unless it reported another range.
    override func setLevel(_ level: UInt8) {
        sentLevel = level
        guard let range else { return send(Self.resistanceCommand(level)) }
        send(Self.resistanceCommand(device: BikeLevels.device(level, lo: range.min, hi: range.max)))
    }

    /// App level of a level the bike reported.
    private func appLevel(_ device: UInt8) -> UInt8 {
        guard let range else { return device }
        return BikeLevels.app(Int(device), lo: range.min, hi: range.max)
    }

    override func received(_ data: Data) {
        switch Self.parse(data) {
        case .level(let l): reportedLevel = appLevel(l)
        case .range(let lo, let hi):
            // Only a range other than 1...32 changes anything (all known Echelon bikes report 32).
            if (lo, hi) != (1, 32), range == nil {
                range = (lo, hi)
                events.log("Echelon: Stufenbereich \(lo)–\(hi)")
                sentLevel = nil
            }
        case .metrics(let cadence, let km):
            _ = km   // QZ integrates speed instead of using this field
            events.reading(BikeReading(cadence: cadence,
                                       watts: Self.watts(level: Int(reportedLevel ?? sentLevel ?? 1), cadence: cadence),
                                       speedKmh: BikeLevels.speed(cadence: cadence),
                                       level: reportedLevel, distanceKm: nil))
        case .locked: events.log("Echelon gesperrt: einmal mit der Echelon-App entsperren")
        case .unlocked: events.log("Echelon entsperrt")
        case nil: break
        }
    }

    // MARK: - Protocol (pure)

    enum Packet: Equatable {
        case level(UInt8)
        /// Answer to A3: `F0 A3 <len> <max> <min> <sum>` (Echelon's own library reads byte 3 = max, 4 = min).
        case range(min: Int, max: Int)
        case metrics(cadence: Int, distanceKm: Double)
        case locked, unlocked
    }

    static func pollCommand(_ counter: UInt8) -> [UInt8] { [0xF0, 0xA0, 0x01, max(counter, 1)].withSum8 }

    static func resistanceCommand(_ level: UInt8) -> [UInt8] {
        [0xF0, 0xB1, 0x01, min(max(level, 1), 32)].withSum8
    }

    /// A level already on the bike's own scale.
    static func resistanceCommand(device: Int) -> [UInt8] { [0xF0, 0xB1, 0x01, UInt8(min(max(device, 0), 255))].withSum8 }

    static func parse(_ data: Data) -> Packet? {
        let b = [UInt8](data)
        if b == [0xF0, 0xA5, 0x01, 0x0E, 0xA4] { return .unlocked }
        guard b.count >= 2, b[0] == 0xF0 else { return nil }
        switch (b[1], b.count) {
        case (0xD2, 5): return .level(b[3])
        case (0xA3, 6) where b[3] >= 1 && b[4] <= b[3] && b.prefix(5).reduce(0, { $0 &+ $1 }) == b[5]:
            return .range(min: Int(max(b[4], 1)), max: Int(b[3]))
        case (0xD1, 13): return .metrics(cadence: Int(b[10]), distanceKm: Double(data.u16be(7)) / 100)
        case (0xE0, 8): return .locked
        default: return nil
        }
    }

    /// Measured watts per level (0...32) at 0, 10, ... 100 rpm, from QZ (`echelonconnectsport.cpp`,
    /// default table, data from QZ issue #62). Much closer to real Echelon bikes than level × cadence.
    static let wattTable: [[Double]] = [
        [0, 1.0, 2.2, 4.8, 9.5, 13.6, 16.7, 22.6, 26.3, 29.2, 47.0],
        [0, 1.0, 2.2, 4.8, 9.5, 13.6, 16.7, 22.6, 26.3, 29.2, 47.0],
        [0, 1.3, 3.0, 5.4, 10.4, 14.5, 18.5, 24.6, 27.6, 33.5, 49.5],
        [0, 1.5, 3.7, 6.7, 11.7, 15.9, 19.6, 26.1, 30.8, 35.2, 51.2],
        [0, 1.6, 4.7, 7.5, 13.7, 17.6, 22.6, 29.0, 36.9, 42.6, 57.2],
        [0, 1.8, 5.2, 8.0, 14.8, 19.1, 23.5, 32.5, 37.5, 50.8, 61.8],
        [0, 1.9, 5.7, 8.7, 15.6, 20.2, 25.5, 33.5, 39.6, 52.1, 65.3],
        [0, 2.0, 6.2, 9.5, 16.8, 21.8, 28.1, 37.0, 42.8, 57.8, 68.4],
        [0, 2.1, 6.8, 10.8, 18.2, 23.6, 29.5, 40.0, 47.6, 60.5, 72.1],
        [0, 2.2, 7.3, 11.5, 19.3, 26.3, 33.5, 45.3, 51.8, 66.7, 76.8],
        [0, 2.4, 7.9, 12.7, 20.8, 29.8, 37.6, 52.2, 56.2, 73.5, 83.6],
        [0, 2.6, 8.5, 13.5, 23.5, 33.6, 41.9, 55.1, 59.0, 78.6, 89.7],
        [0, 2.7, 9.1, 14.2, 25.6, 35.4, 45.3, 57.3, 62.8, 81.3, 95.0],
        [0, 2.9, 9.6, 16.8, 29.1, 37.5, 49.6, 62.5, 69.0, 84.7, 99.3],
        [0, 3.0, 10.0, 22.3, 31.2, 40.3, 51.8, 65.0, 70.0, 92.6, 108.2],
        [0, 3.2, 10.4, 24.0, 36.6, 42.5, 56.3, 74.0, 85.0, 98.2, 123.5],
        [0, 3.5, 10.9, 25.1, 38.5, 47.6, 65.4, 83.0, 93.0, 114.8, 136.8],
        [0, 3.7, 11.5, 26.0, 41.0, 53.2, 71.6, 90.0, 100.0, 121.7, 149.2],
        [0, 4.0, 12.1, 27.5, 43.6, 56.0, 82.3, 101.0, 113.6, 143.0, 162.8],
        [0, 4.2, 12.7, 29.7, 46.7, 64.2, 87.9, 109.2, 128.9, 154.0, 172.3],
        [0, 4.5, 13.7, 32.0, 50.0, 71.8, 95.6, 113.8, 135.6, 165.0, 185.0],
        [0, 4.7, 14.9, 34.5, 54.2, 77.0, 100.7, 127.0, 147.6, 180.0, 200.0],
        [0, 5.0, 15.8, 36.5, 58.3, 83.4, 110.1, 136.0, 168.1, 196.0, 213.5],
        [0, 5.6, 17.0, 39.5, 64.3, 88.8, 123.4, 154.0, 182.0, 210.0, 235.0],
        [0, 6.1, 18.2, 44.0, 70.7, 99.9, 133.3, 166.0, 198.0, 230.0, 253.5],
        [0, 6.8, 19.4, 49.0, 79.0, 108.8, 147.2, 185.0, 217.0, 255.2, 278.0],
        [0, 7.6, 22.0, 54.8, 88.0, 127.0, 167.0, 212.0, 244.0, 287.0, 305.0],
        [0, 8.7, 26.0, 62.0, 100.0, 145.0, 190.0, 242.0, 281.0, 315.1, 350.0],
        [0, 9.2, 30.0, 71.0, 114.4, 161.6, 215.1, 275.1, 317.0, 358.5, 390.0],
        [0, 9.8, 36.0, 82.5, 134.5, 195.3, 252.5, 313.7, 360.0, 420.3, 460.0],
        [0, 10.5, 43.0, 95.0, 157.1, 228.4, 300.1, 374.1, 403.8, 487.8, 540.0],
        [0, 12.5, 48.0, 99.3, 162.2, 232.9, 310.4, 400.3, 435.5, 530.5, 589.0],
        [0, 13.0, 53.0, 102.0, 170.3, 242.0, 320.0, 427.9, 475.2, 570.0, 625.0],
    ]

    /// QZ's interpolation: linear between the 10-rpm columns, proportional above 100 rpm.
    static func watts(level: Int, cadence: Int) -> Int {
        guard cadence > 0 else { return 0 }
        let row = wattTable[min(max(level, 0), wattTable.count - 1)]
        let step = cadence / 10
        if step >= 10 { return Int((Double(cadence) / 100 * row[10]).rounded()) }
        let base = row[step]
        return Int(((row[step + 1] - base) / 10 * Double(cadence % 10) + base).rounded())
    }
}
