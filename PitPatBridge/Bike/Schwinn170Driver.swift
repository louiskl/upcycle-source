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

    // Not `measuresPower`: a tester's 170 never sent the 14 B power packet, so watts are often
    // estimated. Showing "≈" and allowing calibration is the honest default.
    let capabilities = BikeCapabilities(measuresPower: false, canSetResistance: false, canSetTargetPower: false)

    private var state = State()

    override var initSequence: [[UInt8]] { [[0x07, 0x01, 0xD3, 0x00, 0x1F, 0x05, 0x01]] }

    override func received(_ data: Data) {
        if let r = Self.apply(data, to: &state, now: Date()) { events.reading(r) }
    }

    // MARK: - Protocol (pure)

    struct State {
        var level: UInt8?
        var cadence = 0
        /// Crank samples (revolutions, phone time) of the last few seconds.
        var cranks: [(revs: Double, time: Date)] = []
        /// From the 14 B packet; nil until the bike sent one.
        var watts: Int?
        var speed: Double?
    }

    /// Cadence is averaged over this window: one packet per second carries ~1 revolution,
    /// so a single delta jumps between 60 and 120 rpm.
    static let cadenceWindow: TimeInterval = 3

    /// 20 B: level (18). 17 B (`11 20 …`): crank revolutions LE24 ÷256 (3-5) → cadence.
    /// 14 B: speed LE ÷100 (3-4), power LE ÷100 (6-7).
    /// Every 17 B and 14 B packet yields a reading: a tester's 170 sent only 17 B packets
    /// (Build 7 showed all zeros), so cadence alone must already move the numbers. Without a
    /// power packet the manager estimates watts, speed comes from cadence.
    static func apply(_ data: Data, to s: inout State, now: Date) -> BikeReading? {
        switch data.count {
        case 20:
            s.level = UInt8(min(max(data.byte(18), 1), Int(BikeManager.maxResistance)))
            return nil
        case 17:
            let revs = Double(data.u16le(3) | data.byte(5) << 16) / 256
            s.cranks.append((revs, now))
            s.cranks.removeAll { now.timeIntervalSince($0.time) > cadenceWindow }
            if let first = s.cranks.first, now.timeIntervalSince(first.time) >= 0.9 {
                let delta = (revs - first.revs + 65536).truncatingRemainder(dividingBy: 65536)
                let rpm = Int((delta / now.timeIntervalSince(first.time) * 60).rounded())
                if rpm < 255 { s.cadence = rpm }
            }
        case 14:
            s.speed = Double(data.u16le(3)) / 100
            s.watts = Int((Double(data.u16le(6)) / 100).rounded())
        default:
            return nil
        }
        return BikeReading(cadence: s.cadence,
                           watts: s.watts.map { s.cadence == 0 ? 0 : $0 },
                           speedKmh: s.speed ?? BikeLevels.speed(cadence: s.cadence),
                           level: s.level,
                           distanceKm: nil)
    }
}
