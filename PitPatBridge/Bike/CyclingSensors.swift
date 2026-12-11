// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import CoreBluetooth
import Foundation

// Standard Cycling Power (0x1818) and Cycling Speed and Cadence (0x1816), plus the bikes and
// trainers that report through them. Specs: docs/protocols/cps.md, csc.md.

// MARK: - Parsers (pure)

struct RevolutionData: Equatable {
    var revolutions: Int
    /// Last event time in ticks (1/1024 s, CPS wheel 1/2048 s).
    var eventTime: Int
}

struct CPSMeasurement: Equatable {
    var power: Int
    var wheel: RevolutionData?
    var crank: RevolutionData?
}

struct CSCMeasurement: Equatable {
    var wheel: RevolutionData?
    var crank: RevolutionData?
}

enum CyclingParser {
    /// 0x2A63: flags u16, power s16, then optional fields in flag order (LE).
    static func power(_ data: Data) -> CPSMeasurement? {
        guard data.count >= 4 else { return nil }
        let flags = data.u16le(0)
        func has(_ bit: Int) -> Bool { flags & (1 << bit) != 0 }
        var i = 4
        if has(0) { i += 1 }   // pedal power balance
        if has(2) { i += 2 }   // accumulated torque
        var m = CPSMeasurement(power: data.s16le(2))
        if has(4) {
            guard data.count >= i + 6 else { return nil }
            m.wheel = RevolutionData(revolutions: data.u32le(i), eventTime: data.u16le(i + 4))
            i += 6
        }
        if has(5) {
            guard data.count >= i + 4 else { return nil }
            m.crank = RevolutionData(revolutions: data.u16le(i), eventTime: data.u16le(i + 2))
        }
        return m
    }

    /// 0x2A5B: flags u8 (bit 0 wheel, bit 1 crank), then the data (LE). Flags 0 → nil.
    static func speedCadence(_ data: Data) -> CSCMeasurement? {
        guard let flags = data.first, flags & 3 != 0 else { return nil }
        var i = 1
        var m = CSCMeasurement()
        if flags & 1 != 0 {
            guard data.count >= i + 6 else { return nil }
            m.wheel = RevolutionData(revolutions: data.u32le(i), eventTime: data.u16le(i + 4))
            i += 6
        }
        if flags & 2 != 0 {
            guard data.count >= i + 4 else { return nil }
            m.crank = RevolutionData(revolutions: data.u16le(i), eventTime: data.u16le(i + 2))
        }
        return m
    }
}

/// RPM from cumulative revolutions + event time; 16-bit wrap-around handled; 0 after 2 s
/// without a new revolution.
struct CadenceTracker: Equatable {
    private var last: RevolutionData?
    private var lastRevolution: Date?
    private(set) var rpm = 0

    mutating func update(_ r: RevolutionData, ticksPerSecond: Double, now: Date) {
        defer { last = r }
        guard let last else { lastRevolution = now; return }
        let revs = (r.revolutions - last.revolutions) & 0xFFFF
        let ticks = (r.eventTime - last.eventTime) & 0xFFFF
        if revs > 0, ticks > 0 {
            rpm = Int((Double(revs) / (Double(ticks) / ticksPerSecond) * 60).rounded())
            lastRevolution = now
        } else {
            expire(now: now)
        }
    }

    mutating func expire(now: Date) {
        if let t = lastRevolution, now.timeIntervalSince(t) > 2 { rpm = 0 }
    }
}

// MARK: - Shared driver

/// Subscribes to everything and reads CPS, CSC and FTMS Indoor Bike Data, wherever they come
/// from. Power from CPS counts for 3 s; cadence prefers a dedicated CSC crank sensor.
/// Subclasses add a vendor control channel.
class SensorBikeDriver: SerialBikeDriver {
    override class var gatt: GATT { GATT(service: nil, write: [], notify: []) }

    private var powerCadence = CadenceTracker()
    private var cscCadence = CadenceTracker()
    private var cscHasCrank = false
    private var power: (watts: Int, at: Date)?
    private var ftms: FTMSIndoorBikeData?
    /// Set by subclasses that know the level some other way.
    var level: UInt8?
    /// Set by subclasses with their own cadence source (BKOOL).
    var vendorCadence: Int?
    /// Vendor values, used when the standard services don't provide them (Kettler).
    var vendorPower: Int?
    var vendorSpeedKmh: Double?
    var vendorDistanceKm: Double?

    var cadence: Int {
        if let c = ftms?.cadence { return Int(c.rounded()) }
        if cscHasCrank { return cscCadence.rpm }
        return vendorCadence ?? powerCadence.rpm
    }

    override func tick(targetLevel: UInt8) {
        let now = Date()
        powerCadence.expire(now: now)
        cscCadence.expire(now: now)
    }

    override func received(_ data: Data, from characteristic: CBUUID) {
        let now = Date()
        switch characteristic {
        case CBUUID(string: "2A63"):
            guard let m = CyclingParser.power(data) else { return }
            power = (m.power, now)
            // Crank fields all zero next to wheel data (BKOOL) → ignore them; wheel-only
            // (Technogym) → the wheel is the crank, at 1/2048 s.
            if let crank = m.crank, !(m.wheel != nil && crank == RevolutionData(revolutions: 0, eventTime: 0)) {
                powerCadence.update(crank, ticksPerSecond: 1024, now: now)
            } else if let wheel = m.wheel {
                powerCadence.update(wheel, ticksPerSecond: 2048, now: now)
            }
        case CBUUID(string: "2A5B"):
            guard let m = CyclingParser.speedCadence(data) else { return }
            // Wheel-only bike sensors usually sit on the flywheel/crank (QZ reads them as crank).
            if let r = m.crank ?? m.wheel {
                cscHasCrank = true
                cscCadence.update(r, ticksPerSecond: 1024, now: now)
            }
        case FTMSDriver.indoorBikeData:
            guard let d = FTMSParser.indoorBikeData(data) else { return }
            ftms = d
            if let p = d.power { power = (p, now) }
        default:
            return received(vendor: data, from: characteristic)
        }
        emit()
    }

    /// Packets on non-standard characteristics.
    func received(vendor data: Data, from characteristic: CBUUID) {}

    func emit() {
        let watts = power.flatMap { Date().timeIntervalSince($0.at) < 3 ? $0.watts : nil } ?? vendorPower
        events.reading(BikeReading(cadence: cadence,
                                   watts: cadence == 0 ? watts.map { _ in 0 } : watts,
                                   speedKmh: ftms?.speedKmh ?? vendorSpeedKmh,
                                   level: level ?? ftms?.resistance.map { BikeLevels.app(Int($0), lo: 1, hi: 32) },
                                   distanceKm: ftms?.distanceMeters.map { Double($0) / 1000 } ?? vendorDistanceKm))
    }
}

// MARK: - Generic drivers

/// Power meters and trainers that only speak Cycling Power. Read-only.
final class CyclingPowerDriver: SensorBikeDriver, BikeDriver {
    static let displayName = String(localized: "Leistungsmesser (CPS)")
    static let isBeta = true
    static func matches(name: String, advertisedServices: [CBUUID]) -> Bool {
        advertisedServices.contains(CBUUID(string: "1818"))
    }
    let capabilities = BikeCapabilities(measuresPower: true, canSetResistance: false, canSetTargetPower: false)
}

/// Cadence (and speed) sensors: cadence only, power estimated. Read-only.
final class CadenceSensorDriver: SensorBikeDriver, BikeDriver {
    static let displayName = String(localized: "Trittfrequenz-Sensor (CSC)")
    static let isBeta = true
    static func matches(name: String, advertisedServices: [CBUUID]) -> Bool {
        advertisedServices.contains(CBUUID(string: "1816"))
    }
    let capabilities = BikeCapabilities(measuresPower: false, canSetResistance: false, canSetTargetPower: false)
}

/// NPE CABLE bridge for studio bikes: CPS + CSC + FTMS data, nothing to control. `BIKE n` names are an NPE CABLE
/// or a Life Fitness IC5/IC8: those also get the IC5 wake-up and their ICG live frames on the Nordic UART are read.
/// Spec: npe-keiser.md A, flywheel.md.
final class NPECableDriver: SensorBikeDriver, BikeDriver {
    static let displayName = "NPE CABLE"
    static let isBeta = true
    static func matches(name: String, advertisedServices: [CBUUID]) -> Bool {
        let n = name.uppercased()
        return n.hasPrefix(">CABLE") || (n.count == 7 && n.hasPrefix("MD")) || isICGName(n)
    }
    let capabilities = BikeCapabilities(measuresPower: true, canSetResistance: false, canSetTargetPower: false)

    static let uartTX = CBUUID(string: "6E400003-B5A3-F393-E0A9-E50E24DCCA9E")
    static func isICGName(_ name: String) -> Bool { name.count == 6 && name.uppercased().hasPrefix("BIKE") }

    /// IC5 wake-up (QZ, from a capture): phone name "Unknown Device", then user data. The bike streams after it.
    static let ic5Init: [[UInt8]] = [
        [0xFF, 0x10, 0x05, 0x55, 0x6E, 0x6B, 0x6E, 0x6F, 0x77, 0x6E, 0x20, 0x44, 0x65, 0x76, 0x69, 0x63, 0x65, 0x45, 0x55],
        [0xFF, 0x0C, 0x02, 0x00, 0x2A, 0x5B, 0x02, 0x00, 0xE2, 0xB8, 0x01, 0x4A, 0x4A, 0x26, 0x55],
    ]

    private var isICG: Bool { Self.isICGName(peripheral.name ?? "") }
    private var buffer: [UInt8] = []

    override var activeGATT: GATT {
        isICG ? GATT(service: nil, write: nordicUART.write, notify: []) : super.activeGATT
    }
    override var initSequence: [[UInt8]] { isICG ? Self.ic5Init : [] }

    /// "BIKE n" devices report their level on the Nordic UART: 20 bytes `FF 1F …`, level in byte 15 (QZ).
    static func level(fromUART data: Data) -> UInt8? {
        guard data.count == 20, data.byte(0) == 0xFF, data.byte(1) == 0x1F, data.byte(15) > 0 else { return nil }
        return BikeLevels.app(data.byte(15), lo: 1, hi: 32)
    }

    override func received(vendor data: Data, from characteristic: CBUUID) {
        guard characteristic == Self.uartTX else { return }
        if let l = Self.level(fromUART: data) { level = l }
        buffer += data
        for frame in FlywheelDriver.extractFrames(&buffer) where frame.id == 0x0C {
            guard let r = FlywheelDriver.parseLive(frame.data) else { continue }
            vendorCadence = r.cadence; vendorPower = r.watts; vendorSpeedKmh = r.speedKmh; level = r.level
        }
        emit()
    }
}
