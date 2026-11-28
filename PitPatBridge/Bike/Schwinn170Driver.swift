// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import CoreBluetooth
import Foundation

/// Schwinn 170 / 270: read-only (manual knob), real power. Subscribes to everything, writes one
/// start command, then tells packets apart by their length. (Schwinn IC4/IC8 speak FTMS.)
/// Spec: docs/protocols/schwinn.md.
final class Schwinn170Driver: SerialBikeDriver, BikeDriver {
    static let displayName = "Schwinn 170/270"
    static let isBeta = true

    override class var gatt: GATT {
        GATT(service: nil,
             write: [CBUUID(string: "5EC4E520-9804-11E3-B4B9-0002A5D5C51B"),
                     CBUUID(string: "1717B3C0-9803-11E3-90E1-0002A5D5C51B")],
             notify: [])
    }

    static func matches(name: String, advertisedServices: [CBUUID]) -> Bool {
        name.uppercased().hasPrefix("SCHWINN 170/270")
    }

    let capabilities = BikeCapabilities(measuresPower: true, canSetResistance: false, canSetTargetPower: false)

    private var state = State()

    override var initSequence: [[UInt8]] { [[0x07, 0x01, 0xD3, 0x00, 0x1F, 0x05, 0x01]] }

    override func received(_ data: Data) {
        if let r = Self.apply(data, to: &state, now: Date()) { events.reading(r) }
    }

    // MARK: - Protocol (pure)

    struct State {
        var level: UInt8?
        var cadence = 0
        var crank: (count: Int, time: Date)?
    }

    /// 20 B: level (18). 17 B: crank revolutions LE (4-5) → cadence. 14 B: speed LE ÷100 (3-4),
    /// power LE ÷100 (6-7) → one reading per power packet.
    static func apply(_ data: Data, to s: inout State, now: Date) -> BikeReading? {
        switch data.count {
        case 20:
            s.level = UInt8(min(max(data.byte(18), 1), Int(BikeManager.maxResistance)))
        case 17:
            let count = data.u16le(4)
            if let last = s.crank {
                let ms = now.timeIntervalSince(last.time) * 1000
                let revs = (count - last.count + 0x10000) % 0x10000
                if ms > 0 {
                    let rpm = Int((Double(revs) / ms * 60000).rounded())
                    if rpm < 255 { s.cadence = rpm }
                }
            }
            s.crank = (count, now)
        case 14:
            return BikeReading(cadence: s.cadence,
                               watts: s.cadence == 0 ? 0 : Int((Double(data.u16le(6)) / 100).rounded()),
                               speedKmh: Double(data.u16le(3)) / 100,
                               level: s.level,
                               distanceKm: nil)
        default:
            break
        }
        return nil
    }
}
