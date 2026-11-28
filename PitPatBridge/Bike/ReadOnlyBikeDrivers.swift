// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import CoreBluetooth
import Foundation

// Small read-only bikes that stream fixed packets: Inspire, Chrono, Volava, XCX, MePanel, Apex.

/// Inspire (IC + 6): cadence and level only, power estimated. Spec: docs/protocols/inspire.md.
final class InspireDriver: SerialBikeDriver, BikeDriver {
    static let displayName = "Inspire"
    static let isBeta = true
    override class var gatt: GATT {
        GATT(service: CBUUID(string: "7EE7E1FA-6FD8-4CBD-B648-A2CDCFA4E7F4"), write: [],
             notify: [CBUUID(string: "7EE72AD1-6FD8-4CBD-B648-A2CDCFA4E7F4")])
    }
    static func matches(name: String, advertisedServices: [CBUUID]) -> Bool {
        let n = name.uppercased()
        // "IC BIKE…" is the Schwinn IC4 (FTMS).
        return n.count == 8 && n.hasPrefix("IC") && !n.hasPrefix("IC BIKE") && !advertisedServices.contains(FTMSDriver.service)
    }
    let capabilities = BikeCapabilities(measuresPower: false, canSetResistance: false, canSetTargetPower: false)
    override func received(_ data: Data) { if let r = Self.parse(data) { events.reading(r) } }

    /// 8 bytes: cadence (3), level 1...40 (6).
    static func parse(_ data: Data) -> BikeReading? {
        guard data.count == 8 else { return nil }
        let cadence = data.byte(3)
        return BikeReading(cadence: cadence, watts: nil, speedKmh: BikeLevels.speed(cadence: cadence),
                           level: BikeLevels.app(max(data.byte(6), 1), lo: 1, hi: 40), distanceKm: nil)
    }
}

/// Chrono bikes: real power, no level. Spec: docs/protocols/chrono.md.
final class ChronoDriver: SerialBikeDriver, BikeDriver {
    static let displayName = "Chrono"
    static let isBeta = true
    override class var gatt: GATT {
        GATT(service: CBUUID(string: "A026EE07-0A7D-4AB3-97FA-F1500F9FEB8B"), write: [],
             notify: [CBUUID(string: "A026E01D-0A7D-4AB3-97FA-F1500F9FEB8B")])
    }
    static func matches(name: String, advertisedServices: [CBUUID]) -> Bool { name.hasAnyPrefix(["CHRONO "]) }
    let capabilities = BikeCapabilities(measuresPower: true, canSetResistance: false, canSetTargetPower: false)
    override func received(_ data: Data) { if let r = Self.parse(data) { events.reading(r) } }

    /// 19 bytes: speed LE ÷100 (6-7), cadence ÷2 (8), power LE (17-18).
    static func parse(_ data: Data) -> BikeReading? {
        guard data.count == 19 else { return nil }
        let cadence = data.byte(8) / 2
        return BikeReading(cadence: cadence, watts: cadence == 0 ? 0 : data.u16le(17),
                           speedKmh: Double(data.u16le(6)) / 100, level: nil, distanceKm: nil)
    }
}

/// Volava (XQ + 10): real power. Spec: docs/protocols/volava.md.
final class VolavaDriver: SerialBikeDriver, BikeDriver {
    static let displayName = "Volava"
    static let isBeta = true
    private static func uuid(_ s: String) -> CBUUID { CBUUID(string: "00010203-0405-0607-0809-0A0B0C0D\(s)") }
    override class var gatt: GATT { GATT(service: uuid("1910"), write: [uuid("2B11")], notify: [uuid("2B10")]) }
    static func matches(name: String, advertisedServices: [CBUUID]) -> Bool {
        let n = name.uppercased()
        return n.count == 12 && n.hasPrefix("XQ")
    }
    let capabilities = BikeCapabilities(measuresPower: true, canSetResistance: false, canSetTargetPower: false)
    // Profile (fixed values from a capture), then start. The base waits ≥ 300 ms in between.
    override var initSequence: [[UInt8]] {
        [[0xAA, 0x0F, 0x8A, 0x03, 0x01, 0x05, 0x02, 0x09, 0x06, 0x20, 0x50, 0x30, 0x80, 0x20, 0x9D],
         [0xAA, 0x06, 0x80, 0xE1, 0x00, 0x11]]
    }
    override func received(_ data: Data) { if let r = Self.parse(data) { events.reading(r) } }

    /// ≥ 16 bytes, AA ?? 00 80: power BE (6-7), cadence (11), level (14).
    static func parse(_ data: Data) -> BikeReading? {
        guard data.count >= 16, data.byte(0) == 0xAA, data.byte(2) == 0x00, data.byte(3) == 0x80 else { return nil }
        let cadence = data.byte(11)
        return BikeReading(cadence: cadence, watts: cadence == 0 ? 0 : data.u16be(6), speedKmh: 0.38 * Double(cadence),
                           level: BikeLevels.app(max(data.byte(14), 1), lo: 1, hi: 32), distanceKm: nil)
    }
}

/// XCX: also advertises FTMS/CPS/CSC with useless data, so it must match before FTMS.
/// Power is a single byte (> 255 W unknown). Spec: docs/protocols/xcx.md.
final class XCXDriver: SerialBikeDriver, BikeDriver {
    static let displayName = "XCX"
    static let isBeta = true
    override class var gatt: GATT {
        GATT(service: CBUUID(string: "FFF0"), write: [CBUUID(string: "FFF5")], notify: [CBUUID(string: "FFF6")])
    }
    static func matches(name: String, advertisedServices: [CBUUID]) -> Bool { name.hasAnyPrefix(["XCX-"]) }
    let capabilities = BikeCapabilities(measuresPower: true, canSetResistance: false, canSetTargetPower: false)
    override func received(_ data: Data) { if let r = Self.parse(data) { events.reading(r) } }

    /// 20 or 23 bytes starting FA 05: speed LE ÷10 (6-7), cadence LE (13-14), power (17),
    /// level LE (18-19).
    static func parse(_ data: Data) -> BikeReading? {
        guard data.count == 20 || data.count == 23, data.byte(0) == 0xFA, data.byte(1) == 0x05 else { return nil }
        let cadence = data.u16le(13)
        return BikeReading(cadence: cadence, watts: cadence == 0 ? 0 : data.byte(17),
                           speedKmh: Double(data.u16le(6)) / 10,
                           level: BikeLevels.app(max(data.u16le(18), 1), lo: 1, hi: 32), distanceKm: nil)
    }
}

/// MePanel consoles: one value per typed packet, real power. Spec: docs/protocols/mepanel.md.
final class MePanelDriver: SerialBikeDriver, BikeDriver {
    static let displayName = "MePanel"
    static let isBeta = true
    override class var gatt: GATT {
        GATT(service: CBUUID(string: "FFF0"), write: [CBUUID(string: "FFF1")], notify: [CBUUID(string: "FFF2")])
    }
    static func matches(name: String, advertisedServices: [CBUUID]) -> Bool { name.hasAnyPrefix(["MEPANEL"]) }
    let capabilities = BikeCapabilities(measuresPower: true, canSetResistance: false, canSetTargetPower: false)
    private var state = State()
    override var initSequence: [[UInt8]] { [[0x1E, 0x11, 0x00, 0x11]] }

    override func received(_ data: Data) {
        guard Self.apply(data, to: &state) else { return }
        events.reading(BikeReading(cadence: state.cadence, watts: state.cadence == 0 ? 0 : state.watts,
                                   speedKmh: state.speedKmh, level: nil, distanceKm: nil))
    }

    struct State: Equatable {
        var cadence = 0
        var speedKmh = 0.0
        var watts = 0
    }

    /// Byte 0 = type, 1-2 = value BE: 1E speed ÷100, 2D cadence, 69 power ÷10.
    static func apply(_ data: Data, to s: inout State) -> Bool {
        guard data.count >= 3 else { return false }
        let v = data.u16be(1)
        switch data.byte(0) {
        case 0x1E: s.speedKmh = Double(v) / 100
        case 0x2D: s.cadence = v
        case 0x69: s.watts = Int((Double(v) / 10).rounded())
        default: return false
        }
        return true
    }
}

/// Apex (WLT8266BM module): cadence and level, power estimated. The init needs pauses of
/// seconds, so it runs from the 1 s tick. Spec: docs/protocols/apex.md.
final class ApexDriver: SerialBikeDriver, BikeDriver {
    static let displayName = "Apex"
    static let isBeta = true
    override class var gatt: GATT {
        GATT(service: CBUUID(string: "FFF0"), write: [CBUUID(string: "FFF2")], notify: [CBUUID(string: "FFF1")])
    }
    static func matches(name: String, advertisedServices: [CBUUID]) -> Bool { name.hasAnyPrefix(["WLT8266BM"]) }
    let capabilities = BikeCapabilities(measuresPower: false, canSetResistance: false, canSetTargetPower: false)

    static let keepAlive: [UInt8] = [0xAA, 0x55, 0xE0, 0x00, 0x00, 0x00, 0x00, 0xE0, 0xC3, 0x3C]
    static let start: [UInt8] = [0xEB, 0x50, 0x51, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0xA2]
    private var seconds = 0

    /// Second 0 and 2: keep-alive; 4-6: start (QZ: 3× with 500 ms); then keep-alive every 5 s.
    static func command(atSecond t: Int) -> [UInt8]? {
        switch t {
        case 0, 2: return keepAlive
        case 4...6: return start
        default: return t > 6 && t % 5 == 0 ? keepAlive : nil
        }
    }

    override func tick(targetLevel: UInt8) {
        defer { seconds += 1 }
        if let c = Self.command(atSecond: seconds) { send(c) }
    }

    override func received(_ data: Data) { if let r = Self.parse(data) { events.reading(r) } }

    /// 10 bytes, byte 2 = 31: cadence ×2 (4), level inverted 33 − raw (5).
    static func parse(_ data: Data) -> BikeReading? {
        guard data.count == 10, data.byte(2) == 0x31 else { return nil }
        let cadence = data.byte(4) * 2
        return BikeReading(cadence: cadence, watts: nil, speedKmh: BikeLevels.speed(cadence: cadence),
                           level: BikeLevels.app(min(max(33 - data.byte(5), 1), 32), lo: 1, hi: 32), distanceKm: nil)
    }
}
