// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import CoreBluetooth
import Foundation

/// Nordic UART, used by Flywheel/ICG and MCF.
let nordicUART = SerialBikeDriver.GATT(service: CBUUID(string: "6E400001-B5A3-F393-E0A9-E50E24DCCA9E"),
                                        write: [CBUUID(string: "6E400002-B5A3-F393-E0A9-E50E24DCCA9E")],
                                        notify: [CBUUID(string: "6E400003-B5A3-F393-E0A9-E50E24DCCA9E")])

/// Flywheel Home Bike (ICG protocol, like Life Fitness IC8): streams by itself, read-only,
/// real power. `BIKE n` (IC5/IC8) is read by `NPECableDriver`, which also wakes an IC5.
/// Spec: docs/protocols/flywheel.md.
final class FlywheelDriver: SerialBikeDriver, BikeDriver {
    static let displayName = "Flywheel / ICG"
    static let isBeta = true
    override class var gatt: GATT { nordicUART }
    static let maxLevel = 15

    static func matches(name: String, advertisedServices: [CBUUID]) -> Bool { name.hasAnyPrefix(["FLYWHEEL"]) }

    let capabilities = BikeCapabilities(measuresPower: true, canSetResistance: false, canSetTargetPower: false)
    private var buffer: [UInt8] = []

    override var initSequence: [[UInt8]] { [[0xF5, 0x20, 0x20, 0x40, 0xF6]] }

    override func received(_ data: Data) {
        buffer += data
        for frame in Self.extractFrames(&buffer) where frame.id == 0x0C {
            if let r = Self.parseLive(frame.data) { events.reading(r) }
        }
    }

    // MARK: - Protocol (pure)

    struct Frame: Equatable {
        var id: UInt8
        var data: [UInt8]
    }

    /// `FF <L> <id> <data…> <cs> 55`, L = bytes from id to cs. Frames may span notifications.
    static func extractFrames(_ buffer: inout [UInt8]) -> [Frame] {
        var frames: [Frame] = []
        while true {
            guard let start = buffer.firstIndex(of: 0xFF) else { buffer.removeAll(); return frames }
            buffer.removeFirst(start)
            guard buffer.count >= 2 else { return frames }
            let l = Int(buffer[1])
            // L counts id … cs, so at least 2; anything else isn't a frame start.
            guard l >= 2 else { buffer.removeFirst(); continue }
            guard buffer.count >= l + 3 else { return frames }
            if buffer[l + 2] == 0x55 {
                frames.append(Frame(id: buffer[2], data: Array(buffer[3..<(l + 1)])))
                buffer.removeFirst(l + 3)
            } else {
                buffer.removeFirst()
            }
        }
    }

    /// `FF <L> <id> <data> <xor of L, id, data> 55`.
    static func frame(id: UInt8, data: [UInt8]) -> [UInt8] {
        let l = UInt8(data.count + 2)
        return [0xFF, l, id] + data + [([l, id] + data).xor8, 0x55]
    }

    /// Live stream (id 0C): power BE (0-1), cadence (9), speed BE ÷10 (10-11), brake level (12).
    static func parseLive(_ d: [UInt8]) -> BikeReading? {
        guard d.count >= 13 else { return nil }
        let data = Data(d)
        let cadence = data.byte(9)
        return BikeReading(cadence: cadence, watts: cadence == 0 ? 0 : data.u16be(0),
                           speedKmh: Double(data.u16be(10)) / 10,
                           level: BikeLevels.app(max(data.byte(12), 1), lo: 1, hi: maxLevel), distanceKm: nil)
    }
}
