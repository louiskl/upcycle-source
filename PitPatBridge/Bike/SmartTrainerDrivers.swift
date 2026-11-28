// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import CoreBluetooth
import Foundation

// Bikes and trainers that report via Cycling Power / CSC and take commands on a vendor
// characteristic: Technogym, CycleOps/Saris, BKOOL, Kettler C12.

private func le16(_ v: Int) -> [UInt8] { [UInt8(truncatingIfNeeded: v), UInt8(truncatingIfNeeded: v >> 8)] }

/// Technogym MyCycling: CPS data, ERG and resistance on a vendor characteristic.
/// (`BIKE n` names need a user choice in QZ.) Spec: docs/protocols/technogym.md.
final class TechnogymDriver: SensorBikeDriver, BikeDriver {
    static let displayName = "Technogym"
    static let isBeta = true
    override class var gatt: GATT {
        GATT(service: nil, write: [CBUUID(string: "58094966-498C-470D-8051-37E617A13895")], notify: [])
    }
    static func matches(name: String, advertisedServices: [CBUUID]) -> Bool { name.hasAnyPrefix(["MYCYCLING"]) }

    let capabilities = BikeCapabilities(measuresPower: true, canSetResistance: true, canSetTargetPower: true)
    private var sentLevel: UInt8?

    override func tick(targetLevel: UInt8) {
        super.tick(targetLevel: targetLevel)
        if sentLevel != targetLevel { setLevel(targetLevel) }
    }

    /// Also takes the bike out of ERG (QZ does the same).
    override func setLevel(_ level: UInt8) {
        sentLevel = level
        send(Self.resistanceCommand(BikeLevels.device(level, lo: 1, hi: 100)))
    }

    override func setTargetPower(_ watts: Int) -> Bool {
        send(Self.powerCommand(watts))
        return true
    }

    private static let tail: [UInt8] = [0xE4, 0x02, 0x18, 0x01, 0x03, 0x19, 0x00]
    /// Level on QZ's 1...100 scale, sent as level / 3.
    static func resistanceCommand(_ level100: Int) -> [UInt8] { [0xF9, 0x01] + le16(level100 / 3) + tail }
    static func powerCommand(_ watts: Int) -> [UInt8] { [0xF8, 0x01] + le16(max(watts, 0)) + tail }
}

/// CycleOps / Saris Phantom (INDOORCYCLE, Magnus without FTMS): CPS/CSC data, ERG on a vendor
/// control point. The brake needs ~3 s between targets. Spec: docs/protocols/cycleops.md.
final class CycleOpsDriver: SensorBikeDriver, BikeDriver {
    static let displayName = "CycleOps / Saris"
    static let isBeta = true
    override class var gatt: GATT {
        GATT(service: nil, write: [CBUUID(string: "CA31A533-A858-4DC7-A650-FDEB6DAD4C14")], notify: [])
    }
    static func matches(name: String, advertisedServices: [CBUUID]) -> Bool {
        let n = name.uppercased()
        return n.hasPrefix("INDOORCYCLE") || (n.hasPrefix("MAGNUS ") && !advertisedServices.contains(FTMSDriver.service))
    }

    let capabilities = BikeCapabilities(measuresPower: true, canSetResistance: true, canSetTargetPower: true)
    private var pendingWatts: Int?
    private var lastSent = Date.distantPast
    private var sentLevel: UInt8?

    override func tick(targetLevel: UInt8) {
        super.tick(targetLevel: targetLevel)
        if sentLevel != targetLevel { setLevel(targetLevel) }
        if let w = pendingWatts, Date().timeIntervalSince(lastSent) >= 3 {
            send(Self.ergCommand(w))
            pendingWatts = nil
            lastSent = Date()
        }
    }

    /// The grade mode doesn't work on these trainers; QZ turns level 0...100 into
    /// grade = level / 10 and grade into watts = 100 + grade × 10.
    override func setLevel(_ level: UInt8) {
        sentLevel = level
        pendingWatts = Self.watts(forLevel100: BikeLevels.device(level, lo: 0, hi: 100))
    }

    override func setTargetPower(_ watts: Int) -> Bool {
        pendingWatts = watts
        return true
    }

    static func watts(forLevel100 level: Int) -> Int { 100 + level }
    /// `00 10 01 <W LE16> 00 00 00 00 00` (mode 01 = manual power).
    static func ergCommand(_ watts: Int) -> [UInt8] { [0x00, 0x10, 0x01] + le16(max(watts, 0)) + [0, 0, 0, 0, 0] }
}

/// BKOOL Smart Pro / Fitness Bike: CPS data, ANT+ FE-C pages over BLE for ERG and grade.
/// Spec: docs/protocols/bkool.md.
final class BkoolDriver: SensorBikeDriver, BikeDriver {
    static let displayName = "BKOOL"
    static let isBeta = true
    static let cadenceChar = CBUUID(string: "F03EE006-4910-473C-BE46-960948C2F59C")
    override class var gatt: GATT {
        GATT(service: nil, write: [CBUUID(string: "F03EE002-4910-473C-BE46-960948C2F59C")], notify: [])
    }
    static func matches(name: String, advertisedServices: [CBUUID]) -> Bool {
        name.hasAnyPrefix(["BKOOLSMARTPRO", "BKOOLFBIKE", "BKOOLFITNESSBIKE"])
    }

    let capabilities = BikeCapabilities(measuresPower: true, canSetResistance: true, canSetTargetPower: true)
    private var sentLevel: UInt8?
    private lazy var fitnessBike = (peripheral.name ?? "").hasAnyPrefix(["BKOOLFITNESSBIKE"])

    override var initSequence: [[UInt8]] { Self.initPages(fitnessBike: fitnessBike) }

    override func tick(targetLevel: UInt8) {
        super.tick(targetLevel: targetLevel)
        if sentLevel != targetLevel { setLevel(targetLevel) }
    }

    /// No resistance in the trainer: QZ sends level 0...100 as grade = level / 10 %.
    override func setLevel(_ level: UInt8) {
        sentLevel = level
        send(Self.gradePage(Double(BikeLevels.device(level, lo: 0, hi: 100)) / 10))
    }

    override func setTargetPower(_ watts: Int) -> Bool {
        send(Self.powerPage(watts))
        return true
    }

    override func received(vendor data: Data, from characteristic: CBUUID) {
        guard characteristic == Self.cadenceChar, let rpm = Self.vendorCadence(data) else { return }
        vendorCadence = rpm
        emit()
    }

    static func initPages(fitnessBike: Bool) -> [[UInt8]] {
        var p: [[UInt8]] = [[0x30, 0x25, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x00],
                            [0x32, 0x25, 0xFF, 0xFF, 0xFF, 0x1E, 0x7F, 0x00],
                            [0x33, 0x25, 0xFF, 0xFF, 0xFF, 0x20, 0x4E, 0x00],
                            [0x37, 0x4C, 0x1D, 0xFF, 0x80, 0x0C, 0x46, 0x21]]
        if fitnessBike {
            p += [[0x37, 0xC8, 0x19, 0xFF, 0xE0, 0x0A, 0x46, 0x21], [0x37, 0xC8, 0x19, 0xFF, 0xE0, 0x0A, 0x46, 0x21],
                  [0x32, 0x25, 0xFF, 0xFF, 0xFF, 0x25, 0x7F, 0x00]]
        } else {
            p.append([0x37, 0xEE, 0x16, 0xFF, 0x80, 0x0C, 0x46, 0x21])
        }
        return p
    }

    /// Page 31: target power in ¼ W.
    static func powerPage(_ watts: Int) -> [UInt8] { [0x31, 0x25, 0xFF, 0xFF, 0xFF, 0xFF] + le16(max(watts, 0) * 4) }
    /// Page 33: grade as (grade % + 200) × 100, rolling resistance A0.
    static func gradePage(_ gradePercent: Double) -> [UInt8] {
        [0x33, 0x25, 0xFF, 0xFF, 0xFF] + le16(Int(((gradePercent + 200) * 100).rounded())) + [0xA0]
    }
    /// 5 bytes, raw LE16 at 2-3, cadence = raw / 36; ≥ 255 is noise.
    static func vendorCadence(_ data: Data) -> Int? {
        guard data.count == 5 else { return nil }
        let rpm = data.u16le(2) / 36
        return rpm < 255 ? rpm : nil
    }
}

/// Kettler Ergo C12 (ergometer): vendor characteristics plus optional CPS/CSC, ERG only.
/// Spec: docs/protocols/kettler-c12.md.
final class KettlerC12Driver: SensorBikeDriver, BikeDriver {
    static let displayName = "Kettler Ergo C12"
    static let isBeta = true
    private static func char(_ xx: String) -> CBUUID { CBUUID(string: "638A\(xx)-7BDE-3E25-FFC5-9DE9B2A0197A") }
    override class var gatt: GATT { GATT(service: nil, write: [char("100E")], notify: []) }
    static func matches(name: String, advertisedServices: [CBUUID]) -> Bool {
        name.hasAnyPrefix(["ERGO C12", "KETTLER C12"])
    }

    // An ergometer: it holds watts, it has no levels to set.
    let capabilities = BikeCapabilities(measuresPower: true, canSetResistance: false, canSetTargetPower: true)
    private var seq: UInt8 = 4

    override var initSequence: [[UInt8]] {
        [[0x00, 0x05, 0x01, 0, 0, 0, 0, 0, 0, 0, 0, 0],
         [0x00, 0x00, 0x01, 0, 0, 0, 0, 0, 0, 0, 0x04, 0, 0],
         [0x25, 0x00], [0x25, 0x01], [0x25, 0x02], [0x25, 0x03], [0x25, 0x04], [0x25, 0x05, 0x02, 0x00],
         [0x00, 0x00, 0x01, 0, 0, 0, 0, 0, 0, 0, 0x01, 0, 0x02],
         [0x00, 0x00, 0x01, 0, 0, 0, 0, 0, 0, 0, 0x16, 0, 0]]
    }

    override func setTargetPower(_ watts: Int) -> Bool {
        send(Self.powerCommand(watts, seq: seq))
        seq &+= 1
        return true
    }

    override func received(vendor data: Data, from characteristic: CBUUID) {
        guard data.count >= 2 else { return }
        switch characteristic {
        case Self.char("1001"): level = BikeLevels.app(data.u16le(0), lo: 1, hi: 32)
        case Self.char("1005"), Self.char("100A"):
            if data.u16le(0) <= 250 { level = BikeLevels.app(data.u16le(0), lo: 1, hi: 32) }
        case Self.char("1003"): vendorPower = data.u16le(0)
        case Self.char("1004"): vendorSpeedKmh = Double(data.u16le(0)) / 10
        case Self.char("1008"): if data.count >= 4 { vendorDistanceKm = Double(data.u32le(0)) / 1000 }
        default: return
        }
        emit()
    }

    /// `81 <seq> 00 06 84 12 01 0C <W LE16>`, W 0...250.
    static func powerCommand(_ watts: Int, seq: UInt8) -> [UInt8] {
        [0x81, seq, 0x00, 0x06, 0x84, 0x12, 0x01, 0x0C] + le16(min(max(watts, 0), 250))
    }
}
