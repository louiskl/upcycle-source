// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import CoreBluetooth
import Foundation

/// Schwinn 170 / 270 (Nautilus, not FTMS): read-only (manual knob). Subscribes to everything,
/// writes one start command, then tells packets apart by length and header.
/// Spec: docs/protocols/schwinn.md (layout verified against the console by ha-schwinn-bike, MIT).
final class Schwinn170Driver: SerialBikeDriver, BikeDriver {
    static let displayName = "Schwinn 170/270"
    static let isBeta = false   // confirmed by a tester on a Schwinn 170 (30.11.2026)

    // 1717B3C0 is the control characteristic; 5EC4E520 is a running counter, only a fallback.
    override class var gatt: GATT {
        GATT(service: nil,
             write: [CBUUID(string: "1717B3C0-9803-11E3-90E1-0002A5D5C51B"),
                     CBUUID(string: "5EC4E520-9804-11E3-B4B9-0002A5D5C51B")],
             notify: [])
    }

    static func matches(name: String, advertisedServices: [CBUUID]) -> Bool {
        name.uppercased().hasPrefix("SCHWINN 170/270")
    }

    // The bike's own watts come from level and cadence too (no strain gauge): keep "≈" and calibration.
    let capabilities = BikeCapabilities(measuresPower: false, canSetResistance: false, canSetTargetPower: false)

    private var state = State()

    /// Length, sequence, checksum (bytes sum to 0), 00, command 1F.
    override var initSequence: [[UInt8]] { [[0x05, 0x03, 0xD9, 0x00, 0x1F]] }

    override func received(_ data: Data) {
        if let r = Self.apply(data, to: &state, now: Date()) { events.reading(r) }
    }

    /// Workout packets stop when the rider stops pedalling: drop cadence to 0 then.
    override func tick(targetLevel: UInt8) {
        if let r = Self.idle(&state, now: Date()) { events.reading(r) }
    }

    // MARK: - Protocol (pure)

    struct State {
        var level: UInt8?
        var cadence = 0
        /// Crank samples (revolutions, bike seconds) of the last few seconds.
        var cranks: [(revs: Double, time: Double)] = []
        var bikeTime = 0.0
        var lastTicks: Int?
        var lastWorkout: Date?
        /// From the motion packet; nil until the bike sent one.
        var watts: Int?
        var speed: Double?
        var distanceKm: Double?
    }

    static let cadenceWindow = 3.0
    /// Workout packets come every 1/8 revolution; none for this long means the cranks stopped.
    static let stopAfter: TimeInterval = 2.5

    /// 17 B `11 20 00` (workout, notify 5c7d82a0, one per 1/8 rev): cranks b3/256 + LE16(b4,b5),
    /// clock LE16(b8,b9) in 1/1024 s, level b16 (1-25). Cadence uses the bike clock, so BLE
    /// batching doesn't make it jump.
    /// 14 B tagged (motion, a46a4a80, ~10 Hz): b2=61 speed LE16(b3,b4) 0.01 mph, b5=60 power
    /// LE16(b6,b7) 0.01 W, b11=3E distance LE16(b12,b13) 0.01 mi (odometer, offset per workout).
    static func apply(_ data: Data, to s: inout State, now: Date) -> BikeReading? {
        if data.count == 17, data.byte(0) == 0x11, data.byte(1) == 0x20, data.byte(2) == 0x00 {
            let revs = Double(data.byte(3)) / 256 + Double(data.u16le(4))
            let ticks = data.u16le(8)
            if let last = s.lastWorkout, now.timeIntervalSince(last) > stopAfter { s.cranks = [] }
            if let lastTicks = s.lastTicks { s.bikeTime += Double((ticks - lastTicks + 65536) % 65536) / 1024 }
            s.lastTicks = ticks
            s.lastWorkout = now
            let level = data.byte(16)
            if (1...25).contains(level) { s.level = UInt8(level) }
            s.cranks.append((revs, s.bikeTime))
            s.cranks.removeAll { s.bikeTime - $0.time > cadenceWindow }
            if let first = s.cranks.first, s.bikeTime - first.time >= 0.9 {
                let delta = (revs - first.revs + 65536).truncatingRemainder(dividingBy: 65536)
                let rpm = Int((delta / (s.bikeTime - first.time) * 60).rounded())
                if rpm < 255 { s.cadence = rpm }
            }
        } else if data.count == 14, data.byte(2) == 0x61, data.byte(5) == 0x60, data.byte(11) == 0x3E {
            s.speed = Double(data.u16le(3)) / 100 * 1.609344
            s.watts = Int((Double(data.u16le(6)) / 100).rounded())
            s.distanceKm = Double(data.u16le(12)) / 100 * 1.609344
            if let last = s.lastWorkout, now.timeIntervalSince(last) > stopAfter { s.cadence = 0 }
        } else {
            return nil
        }
        return reading(s)
    }

    /// A zero-cadence reading once workout packets stopped (nil while riding or already stopped).
    static func idle(_ s: inout State, now: Date) -> BikeReading? {
        guard s.cadence > 0, let last = s.lastWorkout, now.timeIntervalSince(last) > stopAfter else { return nil }
        s.cadence = 0
        return reading(s)
    }

    private static func reading(_ s: State) -> BikeReading {
        BikeReading(cadence: s.cadence,
                    watts: s.watts.map { s.cadence == 0 ? 0 : $0 },
                    speedKmh: s.cadence == 0 ? 0 : (s.speed ?? BikeLevels.speed(cadence: s.cadence)),
                    level: s.level,
                    distanceKm: s.distanceKm)
    }
}
