// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import CoreBluetooth
import Foundation

/// Sportsplus / Carefitness (CARDIOFIT…, HT + 8 digits, CARE + 7): the 200 ms poll carries
/// the wanted level (0...24). Real power except Carefitness. The 9600IE variant needs a user
/// setting in QZ and is left out. Spec: docs/protocols/sportsplus.md.
final class SportsplusDriver: SerialBikeDriver, BikeDriver {
    static let displayName = "Sportsplus / Carefitness"
    static let isBeta = true
    override class var gatt: GATT { gatt(write: "FFF1") }
    override var activeGATT: GATT { Self.gatt(write: variant == .care ? "FFF2" : "FFF1") }
    private static func gatt(write: String) -> GATT {
        GATT(service: CBUUID(string: "FFF0"), write: [CBUUID(string: write)],
             notify: ["FFF1", "FFF2", "FFF3"].map { CBUUID(string: $0) })
    }
    override class var pollInterval: TimeInterval { 0.2 }
    static let maxLevel = 24

    enum Variant: Equatable { case cardiofit, ht, care }

    static func variant(name: String) -> Variant? {
        let n = name.uppercased()
        if n.hasPrefix("CARDIOFIT") { return .cardiofit }
        if n.count == 10, n.hasPrefix("HT"), n.dropFirst(2).allSatisfy(\.isNumber) { return .ht }
        if n.count == 11, n.hasPrefix("CARE"), n.dropFirst(4).allSatisfy(\.isNumber) { return .care } // not "Flower care" (plant sensor)
        return nil
    }

    static func matches(name: String, advertisedServices: [CBUUID]) -> Bool {
        // Some HT… consoles speak FTMS.
        !advertisedServices.contains(FTMSDriver.service) && variant(name: name) != nil
    }

    let capabilities: BikeCapabilities
    private let variant: Variant
    private var target: UInt8 = 1
    private var state = State()

    required init(peripheral: CBPeripheral, events: BikeDriverEvents) {
        variant = Self.variant(name: peripheral.name ?? "") ?? .cardiofit
        capabilities = BikeCapabilities(measuresPower: variant != .care, canSetResistance: true, canSetTargetPower: false)
        super.init(peripheral: peripheral, events: events)
    }

    override var initSequence: [[UInt8]] {
        variant == .care ? Array(repeating: [0x40, 0x00, 0x9A, 0x56, 0x30], count: 6) : [[0x40, 0x00, 0x16, 0x0A, 0x60]]
    }
    override func poll() -> [UInt8]? { Self.pollCommand(BikeLevels.device(target, lo: 0, hi: Self.maxLevel)) }
    override func tick(targetLevel: UInt8) { target = targetLevel }
    override func setLevel(_ level: UInt8) { target = level }

    override func received(_ data: Data) {
        guard Self.apply(data, variant: variant, to: &state) else { return }
        events.reading(BikeReading(cadence: state.cadence,
                                   watts: variant == .care ? nil : (state.cadence == 0 ? 0 : state.watts),
                                   speedKmh: state.speedKmh, level: target, distanceKm: nil))
    }

    // MARK: - Protocol (pure)

    struct State: Equatable {
        var cadence = 0
        var speedKmh = 0.0
        var watts = 0
        // For a console that says speed 0 while riding, see `stuckSpeed`.
        var movingCadence = 60
        var movingSpeed: Double?
        var counters: Int?
        var counted = 0
        var quiet = 0
    }

    /// "Cardiofit" (Sascha, 22.12.2026): speed stays 0 while watts and the counters (bytes 4-7) go on, so the app showed
    /// no ride. Two counter changes at speed 0 with watts = riding: last known cadence, else 60. 40 packets (~15 s)
    /// without a change = stopped. A normal stop (speed 0, counters still) stays 0 at once.
    private static func stuckSpeed(_ data: Data, _ s: inout State) {
        let now = data.u16be(4) * 65536 + data.u16be(6)
        if s.speedKmh > 0 {
            s.movingCadence = s.cadence
            s.movingSpeed = s.speedKmh
            s.counted = 0
            s.quiet = 0
        } else {
            if let before = s.counters, before != now { s.counted += 1; s.quiet = 0 } else { s.quiet += 1 }
            if s.quiet >= 40 { s.counted = 0 }
            if s.counted >= 2, s.watts > 0 {
                s.cadence = s.movingCadence
                s.speedKmh = s.movingSpeed ?? BikeLevels.speed(cadence: s.cadence)
            }
        }
        s.counters = now
    }

    /// `20 01 <level> 00 <0x21 + level>`.
    static func pollCommand(_ level: Int) -> [UInt8] { [0x20, 0x01, UInt8(min(max(level, 0), maxLevel)), 0x00].withSum8 }

    /// 12-byte packets, byte 1 = type. Returns whether anything changed.
    static func apply(_ data: Data, variant: Variant, to s: inout State) -> Bool {
        guard data.count == 12 else { return false }
        switch (variant, data.byte(1)) {
        case (.cardiofit, 0x20):
            s.speedKmh = Double(data.u16be(2)) / 100
            // QZ derives cadence from speed on these consoles.
            s.cadence = s.speedKmh == 0 ? 0 : Int((s.speedKmh * 10 + 12).rounded())
            stuckSpeed(data, &s)
        case (.cardiofit, 0x30):
            s.watts = data.u16be(2)
        // "Cardiofit BLE" sending the HT layout (00/10), not QZ's 20/30 (Stefan, 17.12.2026): read it as HT.
        case (.ht, 0x00), (.cardiofit, 0x00):
            s.speedKmh = Double(data.bcd(2) * 100 + data.bcd(3)) / 10
            s.cadence = data.u16be(2) == 0 ? 0 : data.u16be(2) / 10 + 12
        case (.ht, 0x10), (.cardiofit, 0x10):
            s.watts = data.bcd(9) * 100 + data.bcd(10)
        case (.care, 0x30):
            s.cadence = data.bcd(3)
            s.speedKmh = BikeLevels.speed(cadence: s.cadence)
        default:
            return false
        }
        return true
    }
}
