// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import CoreBluetooth
import Foundation
import UpcycleCore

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
    static let treadmillData = CBUUID(string: "2ACD")
    static let crossTrainerData = CBUUID(string: "2ACE")
    static let rowerData = CBUUID(string: "2AD1")
    static let speedRange = CBUUID(string: "2AD4")
    static let inclineRange = CBUUID(string: "2AD5")
    private static let machineData: Set<CBUUID> = [indoorBikeData, treadmillData, crossTrainerData, rowerData]

    static func matches(name: String, advertisedServices: [CBUUID]) -> Bool {
        advertisedServices.contains(service)
    }

    private(set) var capabilities = BikeCapabilities(measuresPower: false, canSetResistance: false, canSetTargetPower: false)

    private let peripheral: CBPeripheral
    private let events: BikeDriverEvents
    private let quirks: FTMSQuirks
    private var controlPointChar: CBCharacteristic?
    private var features = FTMSFeatures()
    /// Feature (0x2ACC) answered; the bike offers 0x2AD6 (spec: only with resistance target).
    private var featuresRead = false
    private var hasRangeChar = false
    private var loggedSends = 0
    private var loggedGrades = 0
    private var loggedResponses = Set<String>()
    /// The bike's resistance range in its own units; default until 0x2AD6 is read.
    private var range: FTMSResistanceRange
    private var hasControl = false
    private var lastSentLevel: UInt8?
    /// iConsole+ only: tries the other `04` formats when the console doesn't follow (Hero, Wilfried; Kotlin core).
    private let levelProbe: FtmsLevelProbe?
    private var reportedDevice: Double?
    private var sawLevel = false
    private var lastResistanceWrite = Date.distantPast
    private var controlBackoffUntil = Date.distantPast
    private var lastBikeData: FTMSIndoorBikeData?
    /// Treadmill/rower/cross trainer extras (Kotlin core parses them).
    private var speedTarget = false
    private var inclineTarget = false
    private var speedRange: ClosedRange<Double> = 1...16
    private var inclineRange: ClosedRange<Double> = 0...15
    private var inclineStep = 0.5
    /// What the machine is, learned from its first data packet.
    private var kind: Equipment?
    var equipment: Equipment { kind ?? .bike }
    /// Start (07) waits for the first data packet: never start a treadmill belt by itself.
    private var pendingStart = false
    private var controlAt = Date.distantPast
    private var lastRate = 0.0
    /// Cross trainer data split over several packets ("More Data"): step rate in one, power in another.
    /// Hold the last of each, or cadence reads 0 in two of three packets (JC303 bike, Peter, 13.12.2026).
    private var lastSteps = 0.0
    private var lastCrossPower: Int?
    private var notified = false
    private var notifiedAt = Date.distantFuture
    /// The FTMS service offers bike data only (no treadmill/rower/cross trainer): safe to start before any data.
    private var bikeOnly = false
    private var blindStartSent = false
    private var loggedDenied = false
    /// Control requests the bike never answered (no indication at all).
    private var unansweredControl = 0
    private var controlAnswered = false

    init(peripheral: CBPeripheral, events: BikeDriverEvents) {
        self.peripheral = peripheral
        self.events = events
        quirks = FTMSQuirks(name: peripheral.name ?? "")
        levelProbe = FtmsLevelProbe.companion.forName(name: peripheral.name ?? "")
        range = quirks.deviceRange ?? FTMSResistanceRange(min: 1, max: 32, step: 1)
        super.init()
        peripheral.delegate = self
        updateCapabilities()
    }

    func start() {
        // Only the FTMS service: some bikes misbehave when other services get subscribed.
        peripheral.discoverServices([Self.service])
    }

    /// Rider's "resistance only on the console" switch (Hannes, Bodytone SMB1 + Garmin, 14.12.2026): read only, never set.
    private var appliedReadOnly = false
    private var riderReadOnly: Bool { UserDefaults.standard.bool(forKey: "readOnlyResistance.\(peripheral.identifier)") }

    func tick(targetLevel: UInt8) {
        if riderReadOnly != appliedReadOnly { appliedReadOnly = riderReadOnly; updateCapabilities() }
        guard !quirks.readOnly else { return }
        // Lost control (other app took it, bike rebooted the session) → ask again.
        if !hasControl, controlPointChar != nil, Date() >= controlBackoffUntil {
            // Some consoles take commands but never answer "request control" (Finnlo TC174, Michael 17.12.2026: no
            // answer in the log, resistance never sent). Like QZ, write anyway after two unanswered requests.
            // Bikes that answer (yes or no) are unchanged.
            if unansweredControl >= 2, !controlAnswered, !riderReadOnly {
                EventLog.add("FTMS: keine Antwort auf Steuerung, sende trotzdem")
                gotControl()
            } else {
                requestControl()
            }
        }
        // A bike that only sends data once started: start it after 5 s of silence, unless it takes speed targets.
        if pendingStart, kind == nil, Date().timeIntervalSince(controlAt) > 5, !speedTarget {
            pendingStart = false
            write(FTMSCommand.startOrResume)
        }
        // Some consoles never answer "request control" and send nothing until started (iConsole+0169, cardiostrong
        // BX70i, Wilfried 14.12.2026). QZ sends control + start without waiting: do that once after 5 s of silence,
        // only when the service shows it's a bike (never a treadmill belt).
        if bikeOnly, kind == nil, !blindStartSent, !hasControl, Date().timeIntervalSince(notifiedAt) > 5 {
            blindStartSent = true
            EventLog.add("FTMS: keine Antwort, sende Start")
            write(FTMSCommand.requestControl)
            write(FTMSCommand.startOrResume)
        }
        if lastSentLevel != targetLevel || quirks.resendEveryTick { setLevel(targetLevel) }
    }

    func setLevel(_ level: UInt8) {
        guard hasControl, !quirks.readOnly, !riderReadOnly else { return }
        // Rate-limited bikes: skip; the next tick sends it (lastSentLevel stays behind).
        guard Date().timeIntervalSince(lastResistanceWrite) >= quirks.minResistanceInterval else { return }
        if equipment == .treadmill {
            // A treadmill has no resistance: a program's level becomes a hill (same grade mapping as the bridge).
            guard inclineTarget else { return }
            _ = setIncline((Double(level) - Double(UserDefaults.standard.flatResistance)) / UserDefaults.standard.gradeSlope)
        } else if levelCommand {
            let device = range.deviceValue(forAppLevel: level, appMax: BikeManager.maxResistance)
            levelProbe?.sent(device: device, reported: reportedDevice.map { KotlinDouble(value: $0) },
                             now: Date().timeIntervalSince1970)
            let bytes = if let levelProbe {
                levelProbe.command(device: device).bytes
            } else if quirks.twoByteResistance {
                FTMSCommand.setResistance16(device)
            } else {
                FTMSCommand.setResistance(device * (quirks.sendLevelTimes10 ? 10 : quirks.levelScale))
            }
            write(bytes)
            // Report shows what was sent (Dennis, Schwinn IC3.5: "locker" program went to the bike's maximum).
            if loggedSends < 6 {
                loggedSends += 1
                EventLog.add("FTMS Widerstand senden: Stufe \(level) → \(bytes.map { String(format: "%02x", $0) }.joined(separator: " "))")
            }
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

    private var levelCommand: Bool {
        Self.usesLevelCommand(features: features, featuresRead: featuresRead, hasRangeChar: hasRangeChar,
                              forced: quirks.forceResistanceLevel)
    }

    /// Finnlo "TC174" (Michael, 19.12.2026): its Feature read never answers, so the app never sent resistance.
    /// A bike offering 0x2AD6 supports resistance target (FTMS spec), so use op 04 until the features say otherwise.
    static func usesLevelCommand(features: FTMSFeatures, featuresRead: Bool, hasRangeChar: Bool, forced: Bool) -> Bool {
        features.resistanceTarget || forced || (!featuresRead && hasRangeChar)
    }

    /// MRK-S15 (Ivan, 22.12.2026): sends watts, but its resistance field is always 0, and every level the rider
    /// set fell back to 1. A 0 below the bike's own minimum says nothing until the bike has sent a real level.
    static func reportsNoLevel(_ d: FTMSIndoorBikeData, sawLevel: Bool, rangeMin: Double, sent: UInt8?) -> Bool {
        d.resistance == 0 && !sawLevel && rangeMin > 0 && ((d.power ?? 0) > 0 || (sent ?? 1) > 1)
    }

    func setTargetPower(_ watts: Int) -> Bool {
        guard hasControl, !quirks.readOnly, !riderReadOnly, features.powerTarget || quirks.forcePowerTarget else { return false }
        levelProbe?.pause()
        write(FTMSCommand.setTargetPower(watts))
        return true
    }

    func setSpeed(_ kmh: Double) -> Bool {
        guard hasControl, !quirks.readOnly, speedTarget else { return false }
        write(FtmsCommand.shared.setTargetSpeed(kmh: min(max(kmh, speedRange.lowerBound), speedRange.upperBound)).bytes)
        return true
    }

    func setIncline(_ percent: Double) -> Bool {
        guard hasControl, !quirks.readOnly, inclineTarget else { return false }
        let step = inclineStep > 0 ? inclineStep : 0.5
        let v = min(max((percent / step).rounded() * step, inclineRange.lowerBound), inclineRange.upperBound)
        write(FtmsCommand.shared.setTargetIncline(percent: v).bytes)
        lastResistanceWrite = Date()
        return true
    }

    func startStop(_ start: Bool) { if hasControl { write(start ? FTMSCommand.startOrResume : FTMSCommand.stop) } }

    private func requestControl() {
        if !controlAnswered { unansweredControl += 1 }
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
        let uuids = Set((service.characteristics ?? []).map(\.uuid))
        bikeOnly = uuids.contains(Self.indoorBikeData) && uuids.intersection(Self.machineData).count == 1
        hasRangeChar = uuids.contains(Self.resistanceRange)
        updateCapabilities()
        for c in service.characteristics ?? [] {
            switch c.uuid {
            case Self.feature, Self.resistanceRange, Self.speedRange, Self.inclineRange:
                peripheral.readValue(for: c)
            case _ where Self.machineData.contains(c.uuid):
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
        case _ where Self.machineData.contains(characteristic.uuid):
            if !notified { notified = true; notifiedAt = Date(); events.ready() }
        default: break
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        if let error, [Self.feature, Self.resistanceRange].contains(characteristic.uuid) {
            EventLog.add("FTMS \(characteristic.uuid.uuidString) nicht lesbar: \(error.localizedDescription)")
        }
        guard let data = characteristic.value else { return }
        switch characteristic.uuid {
        case Self.indoorBikeData:
            events.raw(data)
            guard Self.takes(.bike, after: kind) else { return }
            guard let d = FTMSParser.indoorBikeData(data)?.held(from: lastBikeData) else { return }
            lastBikeData = d
            learned(.bike)
            if let levelProbe, let raw = d.resistance.map({ $0 / quirks.levelScale }) {
                let device = raw > range.max * 1.5 ? raw / 10 : raw
                reportedDevice = device
                switch levelProbe.reported(device: device, pedalling: (d.cadence ?? 0) > 0, now: Date().timeIntervalSince1970) {
                case .switched:
                    EventLog.add("FTMS Widerstand: Rad folgt nicht, versuche \(levelProbe.format.name)")
                    lastSentLevel = nil
                case .followed: EventLog.add("FTMS Widerstand: Rad folgt (\(levelProbe.format.name))")
                case .adjust:
                    guard hasControl, !riderReadOnly else { break }
                    write(levelProbe.command(device: device).bytes)
                    if loggedGrades < 30 {
                        loggedGrades += 1
                        EventLog.add("FTMS Widerstand: Konsole Stufe \(Int(device)), Steigung → \(String(format: "%.1f", levelProbe.grade)) %")
                    }
                default: break
                }
            }
            if (d.resistance ?? 0) != 0 { sawLevel = true }
            let noLevel = Self.reportsNoLevel(d, sawLevel: sawLevel, rangeMin: range.min, sent: lastSentLevel)
            events.reading(BikeReading(
                cadence: Int((d.cadence ?? 0).rounded()),
                // Some budget bikes send the power field but always 0: estimate those instead.
                watts: features.powerMeasurement || (d.power ?? 0) > 0 ? d.power : nil,
                speedKmh: d.speedKmh,
                level: noLevel || quirks.ignoresReportedLevel || levelProbe?.waiting == true ? nil
                    : d.resistance.map { range.appLevel(forDeviceValue: $0 / quirks.levelScale, appMax: BikeManager.maxResistance) },
                distanceKm: d.distanceMeters.map { Double($0) / 1000 }))
        case Self.treadmillData:
            events.raw(data)
            guard let d = FtmsParser.shared.treadmillData(data: data.kotlin) else { return }
            learned(.treadmill)
            let speed = d.speedKmh?.doubleValue ?? 0
            events.reading(BikeReading(cadence: MachineMath.treadmillCadence(speedKmh: speed),
                                       watts: d.power.map { Int($0.int32Value) }.flatMap { $0 > 0 ? $0 : nil },
                                       speedKmh: speed, level: nil, distanceKm: d.distanceMeters.map { Double($0.int32Value) / 1000 },
                                       equipment: .treadmill, inclinePercent: d.inclinePercent?.doubleValue))
        case Self.rowerData:
            events.raw(data)
            guard let d = FtmsParser.shared.rowerData(data: data.kotlin) else { return }
            learned(.rower)
            // Stroke rate and count come in one packet, split and power in the next ("More Data"): merge them.
            if let rate = d.cadence?.doubleValue { lastRate = rate }
            let power = d.power.map { Int($0.int32Value) }.flatMap { $0 > 0 ? $0 : nil }
                ?? d.splitSeconds.map { MachineMath.rowerWatts(split: Double($0.int32Value)) }
            events.reading(BikeReading(cadence: Int(lastRate.rounded()), watts: power, speedKmh: d.speedKmh?.doubleValue,
                                       level: d.resistance.map { range.appLevel(forDeviceValue: $0.doubleValue / quirks.levelScale, appMax: BikeManager.maxResistance) },
                                       distanceKm: d.distanceMeters.map { Double($0.int32Value) / 1000 },
                                       equipment: .rower, strokes: d.strokes.map { Int($0.int32Value) }))
        case Self.crossTrainerData:
            events.raw(data)
            guard Self.takes(.elliptical, after: kind),
                  let d = FtmsParser.shared.crossTrainerData(data: data.kotlin) else { return }
            learned(.elliptical)
            if let steps = d.cadence?.doubleValue { lastSteps = steps }
            if let p = d.power { lastCrossPower = Int(p.int32Value) > 0 ? Int(p.int32Value) : nil }
            events.reading(BikeReading(cadence: Int(lastSteps.rounded()),
                                       watts: lastCrossPower,
                                       speedKmh: d.speedKmh?.doubleValue,
                                       level: d.resistance.map { range.appLevel(forDeviceValue: $0.doubleValue / 10 / quirks.levelScale, appMax: BikeManager.maxResistance) },
                                       distanceKm: d.distanceMeters.map { Double($0.int32Value) / 1000 },
                                       equipment: .elliptical, inclinePercent: d.inclinePercent?.doubleValue))
        case Self.speedRange:
            if let r = FtmsParser.shared.range(data: data.kotlin, signed: false, scale: 0.01) { speedRange = r.min...r.max }
            updateCapabilities()
        case Self.inclineRange:
            if let r = FtmsParser.shared.range(data: data.kotlin, signed: true, scale: 0.1) { inclineRange = r.min...r.max; inclineStep = r.step }
            updateCapabilities()
        case Self.feature:
            features = FTMSParser.features(data) ?? features
            featuresRead = true
            // "Report a problem" shows what the bike says it can (Michael, TC174: resistance never changed).
            EventLog.add("FTMS kann: Widerstand \(features.resistanceTarget ? "ja" : "nein"), Watt-Ziel \(features.powerTarget ? "ja" : "nein"), Steigung \(features.simulation ? "ja" : "nein"), misst Watt \(features.powerMeasurement ? "ja" : "nein")")
            if let f = FtmsParser.shared.features(data: data.kotlin) { speedTarget = f.speedTarget; inclineTarget = f.inclineTarget }
            updateCapabilities()
        case Self.resistanceRange:
            if quirks.deviceRange == nil { range = FTMSParser.resistanceRange(data) ?? range }
            // Report shows the bike's own scale (Dennis, Schwinn IC3.5: a "locker" program went to level 32).
            EventLog.add("FTMS Widerstand: \(data.map { String(format: "%02x", $0) }.joined(separator: " ")) → \(range.min)–\(range.max)")
        case Self.controlPoint:
            guard let response = FTMSParser.controlPointResponse(data) else { return }
            handle(response)
        default:
            break
        }
    }

    private func updateCapabilities() {
        let writable = !quirks.readOnly && !riderReadOnly
        capabilities = BikeCapabilities(
            measuresPower: features.powerMeasurement,
            canSetResistance: writable && (levelCommand || features.simulation),
            canSetTargetPower: writable && (features.powerTarget || quirks.forcePowerTarget),
            canSetSpeed: writable && speedTarget, canSetIncline: writable && inclineTarget,
            speedRange: speedRange, inclineRange: inclineRange)
        if equipment == .treadmill { capabilities.canSetResistance = false }
    }

    /// First data packet: now we know the kind and may send the deferred start (never to a treadmill).
    /// Some machines send the same numbers as both cross trainer and bike data (Finnlo "TC174", 12.12.2026):
    /// bike data wins, so they show and bridge as a bike. Machines sending only one kind are unchanged.
    static func takes(_ packet: Equipment, after kind: Equipment?) -> Bool {
        switch packet {
        case .bike: kind == nil || kind == .bike || kind == .elliptical
        case .elliptical: kind != .bike
        default: true
        }
    }

    private func learned(_ k: Equipment) {
        let first = kind == nil
        let changed = kind != k
        kind = k
        if changed { updateCapabilities() }
        if first, pendingStart {
            pendingStart = false
            if k != .treadmill { write(FTMSCommand.startOrResume) }
        }
    }

    private func handle(_ r: FTMSControlPointResponse) {
        controlAnswered = true
        switch (r.opcode, r.result) {
        case (FTMSCommand.requestControl[0], .success):
            guard !hasControl else { return }   // duplicate answer: don't start twice
            EventLog.add("FTMS: Steuerung erlaubt")
            gotControl()
        case (_, .controlNotPermitted):
            if !loggedDenied { loggedDenied = true; EventLog.add("FTMS: Steuerung abgelehnt (op \(String(format: "%02x", r.opcode)))") }
            hasControl = false
            controlBackoffUntil = Date().addingTimeInterval(quirks.controlRetryDelay)
        case (_, .success):
            break
        default:
            events.log("FTMS op \(String(format: "%02x", r.opcode)) → \(r.result)")
            // Rejected commands go into the report once each (Dennis IC3.5, Michael TC174).
            let line = "FTMS op \(String(format: "%02x", r.opcode)) abgelehnt: \(r.result)"
            if loggedResponses.insert(line).inserted { EventLog.add(line) }
        }
    }

    private func gotControl() {
        hasControl = true
        controlAt = Date()
        if quirks.stopBeforeStart { write(FTMSCommand.stop) }
        // A treadmill's belt starts only when the rider asks for it: no start before the first data packet
        // says what the machine is, and never one for a treadmill.
        if kind == nil { pendingStart = true } else if kind != .treadmill { write(FTMSCommand.startOrResume) }
        // Renpho only wakes up after a simulation command (2.43 %).
        if quirks.wakeWithSimulation { write(FTMSCommand.simulation(gradePercent: 2.43)) }
        lastSentLevel = nil   // send the current level on the next tick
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
    /// The level field never follows the console (Schwinn IC3.5, Dennis 20.12.2026: always 100 = level 32). Taking it
    /// as "rider turned the knob" sent the maximum 3 s after every change; drop the field.
    var ignoresReportedLevel = false

    init() {}

    private static let twoByteNames = ["JFBK5.0", "JFBK7.0", "DIRETO XR", "YPBM", "FIT_BK", "RAVE", "SPEEDRACEX",
                                       "MRK-S28", "USDC-D700", "FS-YK",
                                       // States 0–100 in 0.1 units; one byte (26 as `04 1a`) sent it to its maximum (Dennis, 22.12.2026).
                                       "IC3.5"]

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
        // Finnlo "TC174" (Michael, Build 38, 21.12.2026): range 0a 00 a0 00 0a 00 (1–16), raw `04 0b`… felt like level 1,
        // `04 01`…`09` (below its minimum 1.0) changed nothing. Wants the spec's 0.1 units. Not in QZ.
        ("TC174", true, nil, true),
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
            ignoresReportedLevel = n.hasPrefix("IC3.5")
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

    /// Bikes that split their data over two packets ("More Data") send cadence, power and level in only one:
    /// keep the other packet's values instead of dropping to 0 or an estimate (Horizon GR7, 11.12.2026).
    func held(from prev: FTMSIndoorBikeData?) -> FTMSIndoorBikeData {
        guard let prev else { return self }
        var d = self
        d.cadence = cadence ?? prev.cadence
        d.resistance = resistance ?? prev.resistance
        d.power = power ?? prev.power
        return d
    }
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
