// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import CoreBluetooth
import Foundation

/// Sole bikes (LCB, LCR, R92): real power; resistance only via up/down keys, so we step
/// towards the target once a second until the reported level matches (QZ only ever sends one
/// "up"; stepping is unconfirmed on a real bike). Spec: docs/protocols/sole.md.
final class SoleDriver: SerialBikeDriver, BikeDriver {
    static let displayName = "Sole"
    static let isBeta = true
    override class var gatt: GATT {
        GATT(service: DomyosDriver.service,
             write: [CBUUID(string: "49535343-8841-43F4-A8D4-ECBE34729BB3")],
             notify: [CBUUID(string: "49535343-1E4D-4BD9-BA61-23C647249616")])
    }
    override class var pollInterval: TimeInterval { 0.3 }
    static let maxLevel = 40

    static func matches(name: String, advertisedServices: [CBUUID]) -> Bool { name.hasAnyPrefix(["LCB", "LCR", "R92"]) }

    let capabilities = BikeCapabilities(measuresPower: true, canSetResistance: true, canSetTargetPower: false)
    private lazy var r92 = (peripheral.name ?? "").hasAnyPrefix(["R92"])
    private var pollTick = 0
    private var ackIndex = 0
    private var reportedLevel: Int?

    override var initSequence: [[UInt8]] { r92 ? Self.initR92 : Self.initLCB }

    override func poll() -> [UInt8]? {
        defer { pollTick += 1 }
        guard pollTick % 3 != 2 else { return nil }   // every third tick stays empty
        defer { ackIndex = (ackIndex + 1) % 3 }
        return Self.ack([0x10, 0x06, r92 ? 0x14 : 0x13][ackIndex])
    }

    override func tick(targetLevel: UInt8) {
        guard let reported = reportedLevel,
              let step = Self.step(from: reported, to: BikeLevels.device(targetLevel, lo: 1, hi: Self.maxLevel)) else { return }
        send(step)
    }

    override func received(_ data: Data) {
        if let level = Self.parseLevel(data) { reportedLevel = level; return }
        if var r = Self.parse(data) {
            r.level = reportedLevel.map { BikeLevels.app($0, lo: 1, hi: Self.maxLevel) }
            events.reading(r)
        }
    }

    // MARK: - Protocol (pure)

    static let initLCB: [[UInt8]] = [
        [0x5B, 0x01, 0xF0, 0x5D], [0x5B, 0x02, 0x03, 0x01, 0x5D], [0x5B, 0x06, 0x07, 0x01, 0x23, 0x00, 0x9B, 0x43, 0x5D],
        [0x5B, 0x03, 0x08, 0x10, 0x01, 0x5D], [0x5B, 0x05, 0x04, 0x00, 0x00, 0x00, 0x00, 0x5D],
        [0x5B, 0x02, 0x02, 0x02, 0x5D], [0x5B, 0x02, 0x02, 0x02, 0x5D], [0x5B, 0x02, 0x02, 0x02, 0x5D],
        [0x5B, 0x02, 0x03, 0x04, 0x5D],
    ]
    static let initR92: [[UInt8]] = [
        [0x5B, 0x01, 0xF0, 0x5D], [0x5B, 0x01, 0xF0, 0x5D], ack(0x13), [0x5B, 0x02, 0x03, 0x01, 0x5D], ack(0x14),
        [0x5B, 0x02, 0x03, 0x01, 0x5D], ack(0x14), ack(0x14), [0x5B, 0x06, 0x07, 0x01, 0x23, 0x00, 0x9B, 0x43, 0x5D],
        [0x5B, 0x03, 0x08, 0x10, 0x01, 0x5D], [0x5B, 0x05, 0x04, 0x00, 0x00, 0x00, 0x00, 0x5D],
        [0x5B, 0x02, 0x02, 0x02, 0x5D], ack(0x09), ack(0x10),
    ]

    /// `5B 04 00 <x> 4F 4B 5D` ("OK").
    static func ack(_ x: UInt8) -> [UInt8] { [0x5B, 0x04, 0x00, x, 0x4F, 0x4B, 0x5D] }

    /// One key press towards the target, nil when there.
    static func step(from current: Int, to target: Int) -> [UInt8]? {
        if target > current { return [0x5B, 0x02, 0xF1, 0x02, 0x5D] }
        if target < current { return [0x5B, 0x02, 0xF1, 0x03, 0x5D] }
        return nil
    }

    /// `5B 02 13 <level> 5D`, level > 0.
    static func parseLevel(_ data: Data) -> Int? {
        guard data.count == 5, data.byte(0) == 0x5B, data.byte(1) == 0x02, data.byte(2) == 0x13, data.byte(3) > 0 else { return nil }
        return data.byte(3)
    }

    /// ≥ 20 bytes, byte 1 = 13, BE: distance ÷100 miles (7-8), cadence (10), speed ÷100 mph
    /// (11-12), power (13-14). The console always sends miles.
    static func parse(_ data: Data) -> BikeReading? {
        guard data.count >= 20, data.byte(1) == 0x13 else { return nil }
        let mile = 1.60934
        let cadence = data.byte(10)
        return BikeReading(cadence: cadence,
                           watts: cadence == 0 ? 0 : data.u16be(13),
                           speedKmh: Double(data.u16be(11)) / 100 * mile,
                           level: nil,
                           distanceKm: nil)   // QZ integrates speed instead of bytes 7-8
    }
}
