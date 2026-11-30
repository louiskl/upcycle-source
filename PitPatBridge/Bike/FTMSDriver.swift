// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import CoreBluetooth
import Foundation

/// Any bike speaking the Bluetooth SIG Fitness Machine Service (FTMS, 0x1826): Schwinn IC4,
/// newer Domyos and Yesoul models, many budget bikes (~100 names, see docs/protocols).
/// Capabilities come from the bike's own Feature characteristic, not from name lists.
/// Spec: docs/protocols/ftms.md.
final class FTMSDriver: NSObject, BikeDriver {
    static let displayName = String(localized: "FTMS (Standard)")
    static let isBeta = false

    static let service = CBUUID(string: "1826")
    static let feature = CBUUID(string: "2ACC")
    static let indoorBikeData = CBUUID(string: "2AD2")
    static let resistanceRange = CBUUID(string: "2AD6")
    static let controlPoint = CBUUID(string: "2AD9")

    static func matches(name: String, advertisedServices: [CBUUID]) -> Bool {
        advertisedServices.contains(service)
    }

    private(set) var capabilities = BikeCapabilities(measuresPower: false, canSetResistance: false, canSetTargetPower: false)

    private let peripheral: CBPeripheral
    private let events: BikeDriverEvents
    private let quirks: FTMSQuirks
    private var controlPointChar: CBCharacteristic?
    private var features = FTMSFeatures()
    /// The bike's resistance range in its own units; default until 0x2AD6 is read.
    private var range: FTMSResistanceRange
    private var hasControl = false
    private var lastSentLevel: UInt8?
    private var lastResistanceWrite = Date.distantPast
    private var controlBackoffUntil = Date.distantPast

    init(peripheral: CBPeripheral, events: BikeDriverEvents) {
        self.peripheral = peripheral
        self.events = events
        quirks = FTMSQuirks(name: peripheral.name ?? "")
        range = quirks.deviceRange ?? FTMSResistanceRange(min: 1, max: 32, step: 1)
        super.init()
        peripheral.delegate = self
        updateCapabilities()
    }

    func start() {
        // Only the FTMS service: some bikes misbehave when other services get subscribed.
        peripheral.discoverServices([Self.service])
    }

    func tick(targetLevel: UInt8) {
        guard !quirks.readOnly else { return }
        // Lost control (other app took it, bike rebooted the session) → ask again.
        if !hasControl, controlPointChar != nil, Date() >= controlBackoffUntil { requestControl() }
        if lastSentLevel != targetLevel || quirks.resendEveryTick { setLevel(targetLevel) }
    }

    func setLevel(_ level: UInt8) {
        guard hasControl, !quirks.readOnly else { return }
        // Rate-limited bikes: skip; the next tick sends it (lastSentLevel stays behind).
        guard Date().timeIntervalSince(lastResistanceWrite) >= quirks.minResistanceInterval else { return }
        if features.resistanceTarget || quirks.forceResistanceLevel {
            let device = range.deviceValue(forAppLevel: level, appMax: BikeManager.maxResistance)
            write(quirks.twoByteResistance
                  ? FTMSCommand.setResistance16(device)
                  : FTMSCommand.setResistance(device * (quirks.sendLevelTimes10 ? 10 : quirks.levelScale)))
            lastResistanceWrite = Date()
        } else if features.simulation {
            // Same meaning as our bridge: level above the flat-ground level = uphill.
            let grade = (Double(level) - Double(UserDefaults.standard.flatResistance)) / UserDefaults.standard.gradeSlope
            write(FTMSCommand.simulation(gradePercent: grade))
        } else {
            return
        }
        lastSentLevel = level
    }

    func setTargetPower(_ watts: Int) -> Bool {
        guard hasControl, !quirks.readOnly, features.powerTarget || quirks.forcePowerTarget else { return false }
        write(FTMSCommand.setTargetPower(watts))
        return true
    }

    private func requestControl() {
        write(FTMSCommand.requestControl)
        // Give the bike time to answer before the next tick asks again.
        controlBackoffUntil = Date().addingTimeInterval(3)
    }

    private func write(_ bytes: [UInt8]) {
        guard let controlPointChar else { return }
        peripheral.writeValue(Data(bytes), for: controlPointChar, type: .withResponse)
    }

    // MARK: - CBPeripheralDelegate

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard let service = peripheral.services?.first(where: { $0.uuid == Self.service }) else {
            return events.log("FTMS service missing")
        }
        peripheral.discoverCharacteristics(nil, for: service)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        for c in service.characteristics ?? [] {
            switch c.uuid {
            case Self.feature, Self.resistanceRange:
                peripheral.readValue(for: c)
            case Self.indoorBikeData:
                peripheral.setNotifyValue(true, for: c)
            case Self.controlPoint:
                controlPointChar = c
                peripheral.setNotifyValue(true, for: c)   // indications
            default:
                break
            }
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic,
                    error: Error?) {
        guard characteristic.isNotifying else { return }
        switch characteristic.uuid {
        case Self.controlPoint: if !quirks.readOnly { requestControl() }
        case Self.indoorBikeData: events.ready()
        default: break
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard let data = characteristic.value else { return }
        switch characteristic.uuid {
        case Self.indoorBikeData:
            events.raw(data)
            guard let d = FTMSParser.indoorBikeData(data) else { return }
            events.reading(BikeReading(
                cadence: Int((d.cadence ?? 0).rounded()),
                // Some budget bikes send the power field but always 0: estimate those instead.
                watts: features.powerMeasurement || (d.power ?? 0) > 0 ? d.power : nil,
                speedKmh: d.speedKmh,
                level: d.resistance.map { range.appLevel(forDeviceValue: $0 / quirks.levelScale, appMax: BikeManager.maxResistance) },
                distanceKm: d.distanceMeters.map { Double($0) / 1000 }))
        case Self.feature:
            features = FTMSParser.features(data) ?? features
            updateCapabilities()
        case Self.resistanceRange:
            if quirks.deviceRange == nil { range = FTMSParser.resistanceRange(data) ?? range }
        case Self.controlPoint:
            guard let response = FTMSParser.controlPointResponse(data) else { return }
            handle(response)
        default:
            break
        }
    }

    private func updateCapabilities() {
        let writable = !quirks.readOnly
        capabilities = BikeCapabilities(
            measuresPower: features.powerMeasurement,
            canSetResistance: writable && (features.resistanceTarget || features.simulation || quirks.forceResistanceLevel),
            canSetTargetPower: writable && (features.powerTarget || quirks.forcePowerTarget))
    }

    private func handle(_ r: FTMSControlPointResponse) {
        switch (r.opcode, r.result) {
        case (FTMSCommand.requestControl[0], .success):
            guard !hasControl else { return }   // duplicate answer: don't start twice
            hasControl = true
            if quirks.stopBeforeStart { write(FTMSCommand.stop) }
            write(FTMSCommand.startOrResume)
            // Renpho only wakes up after a simulation command (2.43 %).
            if quirks.wakeWithSimulation { write(FTMSCommand.simulation(gradePercent: 2.43)) }
            lastSentLevel = nil   // send the current level on the next tick
        case (_, .controlNotPermitted):
            hasControl = false
            controlBackoffUntil = Date().addingTimeInterval(quirks.controlRetryDelay)
        case (_, .success):
            break
        default:
            events.log("FTMS op \(String(format: "%02x", r.opcode)) → \(r.result)")
        }
    }
}

// MARK: - Commands and parsing (pure, unit-tested)

enum FTMSCommand {
    static let requestControl: [UInt8] = [0x00]
    static let startOrResume: [UInt8] = [0x07]
    static let stop: [UInt8] = [0x08, 0x01]

    /// Op 04, one byte. The spec says unit 0.1, but most bikes expect the level itself
    /// (docs/protocols/ftms.md) - so the raw device value is sent.
    static func setResistance(_ deviceValue: Double) -> [UInt8] {
        [0x04, UInt8(clamping: Int(deviceValue.rounded()))]
    }

    /// Op 04 as sint16 LE in 0.1 units (the spec's own unit; some bikes need it).
    static func setResistance16(_ deviceValue: Double) -> [UInt8] {
        let v = Int16(clamping: Int((deviceValue * 10).rounded()))
        return [0x04, UInt8(truncatingIfNeeded: v), UInt8(truncatingIfNeeded: v >> 8)]
    }

    /// Op 05, sint16 LE watts.
    static func setTargetPower(_ watts: Int) -> [UInt8] {
        let w = Int16(clamping: watts)
        return [0x05, UInt8(truncatingIfNeeded: w), UInt8(truncatingIfNeeded: w >> 8)]
    }

    /// Op 11: wind 0, grade in 0.01 %, Crr 0.0040, Cw 0.51 kg/m (FTMS defaults most apps use).
    static func simulation(gradePercent: Double) -> [UInt8] {
        let g = Int16(clamping: Int((gradePercent * 100).rounded()))
        return [0x11, 0x00, 0x00, UInt8(truncatingIfNeeded: g), UInt8(truncatingIfNeeded: g >> 8), 0x28, 0x33]
    }
}

/// Model-specific deviations from standard FTMS, by BLE name (docs/protocols/ftms.md,
/// domyos.md B, renpho.md, snode.md, schwinn.md). Unknown names get the standard behaviour.
struct FTMSQuirks: Equatable {
    /// Only read Indoor Bike Data: no Request Control, no writes (Snode, Schwinn IC4/IC8/C6).
    var readOnly = false
    /// Fixed device range instead of reading 0x2AD6.
    var deviceRange: FTMSResistanceRange?
    /// The bike counts in 1/levelScale levels: reported ÷ scale, sent × scale (Renpho: 2).
    var levelScale = 1.0
    /// `04` as sint16 in 0.1 units instead of one byte with the level.
    var twoByteResistance = false
    /// Use `04` even if the feature bits don't announce it (Domyos).
    var forceResistanceLevel = false
    /// The bike does ERG (`05`) even if the feature bits don't say so (Renpho).
    var forcePowerTarget = false
    var minResistanceInterval: TimeInterval = 0
    /// Wait after "control not permitted" before asking again.
    var controlRetryDelay: TimeInterval = 0
    /// The bike forgets its resistance: re-send every tick (Renpho).
    var resendEveryTick = false
    var wakeWithSimulation = false
    /// Needs `08 01` before Start.
    var stopBeforeStart = false
    /// One-byte `04` with level × 10 (QZ: SL010, Merach S36C). Reads are fine as is. QZ also names
    /// 3G Cardio RB, but compares it after uppercasing against mixed case, so it never applies there.
    var sendLevelTimes10 = false

    init() {}

    private static let twoByteNames = ["JFBK5.0", "JFBK7.0", "DIRETO XR", "YPBM", "FIT_BK", "RAVE", "SPEEDRACEX",
                                       "MRK-S28", "USDC-D700", "FS-YK"]

    /// From QZ `ftmsbike.cpp` (resistance_lvl_mode / max_resistance): these bikes need the level
    /// command even when they announce simulation, which they don't follow (e.g. QZ #4196, Merach S28).
    /// prefix → (level command, max level or nil = read 0x2AD6, × 10 on send). Unverified on our side.
    private static let levelModels: [(prefix: String, level: Bool, max: Double?, times10: Bool)] = [
        ("MAGNUS ", true, nil, false), ("JFBK5.0", true, nil, false), ("JFBK7.0", true, nil, false),
        ("SPAX-BK-", true, nil, false), ("SL010-", true, 25, true), ("REEBOK", true, 32, false),
        ("RAVE", true, 32, false), ("WLT8828", true, 32, false), ("MRK-S28-", true, nil, false),
        ("MRK-S36C-", true, 25, true), ("SPORT01", true, 10, false), ("FS-YK-", true, 24, false),
        ("SPEEDRACEX", true, 32, false), ("USDC-D700-", true, nil, false), ("ICONSOLE+", true, 24, false),
        ("SUITO", false, 16, false), ("DU30-", false, 32, false),
        ("SCH_190U", false, 100, false), ("SCH_290R", false, 100, false), ("MOKFITNESS-", false, 32, false),
    ]

    init(name: String) {
        let n = name.uppercased()
        if n.hasPrefix("DOMYOS") {
            // Level 1...32 directly, at most every 1.5 s, 3 s pause after "not permitted".
            deviceRange = FTMSResistanceRange(min: 1, max: 32, step: 1)
            forceResistanceLevel = true
            minResistanceInterval = 1.5
            controlRetryDelay = 3
        } else if (n.count == 5 && n.hasPrefix("RQ")) || (n.count > 6 && n.hasPrefix("R-Q")) {
            // Renpho: half levels up to 80, real ERG, forgets its resistance, needs a wake-up.
            deviceRange = FTMSResistanceRange(min: 1, max: 80, step: 1)
            levelScale = 2
            forceResistanceLevel = true
            forcePowerTarget = true
            resendEveryTick = true
            wakeWithSimulation = true
        } else if n.hasPrefix("TF-") && !n.hasPrefix("TF-T") {
            readOnly = true   // Snode
        } else if n.hasPrefix("IC BIKE") || (n.hasPrefix("C7-") && n.count != 17) || n.hasPrefix("C9") || n.hasPrefix("C10") {
            readOnly = true   // Schwinn IC4/IC8, Bowflex C6
        } else {
            twoByteResistance = Self.twoByteNames.contains(where: n.hasPrefix)
            stopBeforeStart = n.hasPrefix("D500V2") || n.hasPrefix("USDC-D700")
            let exactMax: Double? = n == "S18" ? 24 : ((n.count == 4 && n.hasPrefix("ICSE")) ? 32 : nil)
            let ypbm = n.count == 10 && n.hasPrefix("YPBM")
            if let m = Self.levelModels.first(where: { n.hasPrefix($0.prefix) }) {
                forceResistanceLevel = m.level
                sendLevelTimes10 = m.times10
                if let max = m.max { deviceRange = FTMSResistanceRange(min: 1, max: max, step: 1) }
            } else if ypbm {
                forceResistanceLevel = true
                deviceRange = FTMSResistanceRange(min: 1, max: 32, step: 1)
            } else if let max = exactMax {
                deviceRange = FTMSResistanceRange(min: 1, max: max, step: 1)
            }
        }
    }
}

struct FTMSIndoorBikeData: Equatable {
    var speedKmh: Double?
    var cadence: Double?
    var distanceMeters: Int?
    var resistance: Double?
    var power: Int?
    var heartRate: Int?
}

struct FTMSFeatures: Equatable {
    var powerMeasurement = false
    var resistanceTarget = false
    var powerTarget = false
    var simulation = false
}

struct FTMSResistanceRange: Equatable {
    var min: Double
    var max: Double
    var step: Double

    /// App level 1...appMax → device value, snapped to the device's step.
    func deviceValue(forAppLevel level: UInt8, appMax: UInt8) -> Double {
        let t = Double(Int(level) - 1) / Double(Int(appMax) - 1)
        let raw = min + t * (max - min)
        let snapped = step > 0 ? (raw / step).rounded() * step : raw
        return Swift.min(Swift.max(snapped, min), max)
    }

    /// Device value → app level. Bikes report the level either in range units or ×10
    /// (docs/protocols/ftms.md); a value far above the range is treated as ×10.
    func appLevel(forDeviceValue value: Double, appMax: UInt8) -> UInt8 {
        let v = value > max * 1.5 ? value / 10 : value
        guard max > min else { return 1 }
        let t = (v - min) / (max - min)
        return UInt8(Swift.min(Swift.max(Int((1 + t * Double(Int(appMax) - 1)).rounded()), 1), Int(appMax)))
    }
}

struct FTMSControlPointResponse: Equatable {
    enum Result: UInt8 { case success = 1, notSupported, invalidParameter, failed, controlNotPermitted }
    var opcode: UInt8
    var result: Result
}

enum FTMSParser {
    /// Indoor Bike Data (0x2AD2), little endian, fields present according to the flags.
    /// Bit 0 ("More Data") = 0 means instantaneous speed IS present.
    static func indoorBikeData(_ data: Data) -> FTMSIndoorBikeData? {
        var r = ByteReader(data)
        guard let flags = r.u16() else { return nil }
        func has(_ bit: Int) -> Bool { flags & (1 << bit) != 0 }
        var d = FTMSIndoorBikeData()
        if !has(0) { d.speedKmh = r.u16().map { Double($0) / 100 } }
        if has(1) { _ = r.u16() }                                   // average speed
        if has(2) { d.cadence = r.u16().map { Double($0) / 2 } }
        if has(3) { _ = r.u16() }                                   // average cadence
        if has(4) { d.distanceMeters = r.u24() }
        if has(5) { d.resistance = r.s16().map(Double.init) }
        if has(6) { d.power = r.s16().map(Int.init) }
        if has(7) { _ = r.s16() }                                   // average power
        if has(8) { _ = r.u16(); _ = r.u16(); _ = r.u8() }          // energy
        if has(9) { d.heartRate = r.u8().map(Int.init) }
        guard !r.overran else { return nil }
        return d
    }

    /// Fitness Machine Feature (0x2ACC): uint32 machine features, uint32 target settings.
    static func features(_ data: Data) -> FTMSFeatures? {
        var r = ByteReader(data)
        guard let machine = r.u32(), let target = r.u32() else { return nil }
        return FTMSFeatures(powerMeasurement: machine & (1 << 14) != 0,
                            resistanceTarget: target & (1 << 2) != 0,
                            powerTarget: target & (1 << 3) != 0,
                            simulation: target & (1 << 13) != 0)
    }

    /// Supported Resistance Level Range (0x2AD6): sint16 min, sint16 max, uint16 step, ×0.1.
    static func resistanceRange(_ data: Data) -> FTMSResistanceRange? {
        var r = ByteReader(data)
        guard let lo = r.s16(), let hi = r.s16(), let step = r.u16(), hi > lo else { return nil }
        return FTMSResistanceRange(min: Double(lo) / 10, max: Double(hi) / 10, step: Double(step) / 10)
    }

    /// Control Point indication: 0x80, request opcode, result.
    static func controlPointResponse(_ data: Data) -> FTMSControlPointResponse? {
        let b = [UInt8](data)
        guard b.count >= 3, b[0] == 0x80, let result = FTMSControlPointResponse.Result(rawValue: b[2]) else { return nil }
        return FTMSControlPointResponse(opcode: b[1], result: result)
    }
}

/// Little-endian reader that never crashes on short packets (`overran` tells).
struct ByteReader {
    private let bytes: [UInt8]
    private var i = 0
    private(set) var overran = false

    init(_ data: Data) { bytes = [UInt8](data) }

    private mutating func take(_ n: Int) -> [UInt8]? {
        guard i + n <= bytes.count else { overran = true; return nil }
        defer { i += n }
        return Array(bytes[i..<i + n])
    }

    mutating func u8() -> UInt8? { take(1)?[0] }
    mutating func u16() -> UInt16? { take(2).map { UInt16($0[0]) | UInt16($0[1]) << 8 } }
    mutating func s16() -> Int16? { u16().map { Int16(bitPattern: $0) } }
    mutating func u24() -> Int? { take(3).map { Int($0[0]) | Int($0[1]) << 8 | Int($0[2]) << 16 } }
    mutating func u32() -> UInt32? { take(4).map { UInt32($0[0]) | UInt32($0[1]) << 8 | UInt32($0[2]) << 16 | UInt32($0[3]) << 24 } }
}
