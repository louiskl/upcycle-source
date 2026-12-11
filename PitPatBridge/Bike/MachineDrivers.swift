// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import CoreBluetooth
import Foundation
import UpcycleCore

// Treadmills, walking pads and rowers with their own protocol. Frames and parsing live in the shared Kotlin core
// (core/.../Machines.kt, from QZ: deeruntreadmill.cpp, kingsmithr1protreadmill.cpp, echelonrower.cpp, eslinkertreadmill.cpp);
// these classes only move bytes. Docs: docs/protocols/treadmills.md, rowers.md, eslinker.md.
// Safety: a belt only ever starts or changes speed on the rider's tap.

/// PitPat / DeerRun treadmills ("PITPAT-T…"). Beta.
final class PitPatTreadmillDriver: SerialBikeDriver, BikeDriver {
    static let displayName = String(localized: "PitPat / DeerRun Laufband")
    static let isBeta = true
    // Every service: the unlock characteristic lives outside FBA0.
    override class var gatt: GATT { GATT(service: nil, write: [CBUUID(string: "FBA1")], notify: [CBUUID(string: "FBA2")]) }

    static func matches(name: String, advertisedServices: [CBUUID]) -> Bool { name.uppercased().hasPrefix("PITPAT-T") }

    let capabilities = BikeCapabilities(canSetResistance: false, canSetSpeed: true, canSetIncline: true,
                                        speedRange: 1...6, inclineRange: 0...15)
    var equipment: Equipment { .treadmill }
    private var speed = 0.0
    private var incline = 0
    private var m: PitPatTreadmill { .shared }

    override var initSequence: [[UInt8]] { [] }

    override func start() {
        super.start()
        send(m.init1.bytes)
        // Only one of the two exists; a command for a missing characteristic is dropped.
        send(m.unlock.bytes, to: CBUUID(string: "2B2A"))
        send(m.unlock.bytes, to: CBUUID(string: "2B11"))
        send(m.init2.bytes)
        send(m.appMode.bytes)
    }

    override func poll() -> [UInt8]? { m.poll.bytes }

    func setSpeed(_ kmh: Double) -> Bool { send(m.speedCommand(kmh: kmh, incline: Int32(incline)).bytes); return true }

    func setIncline(_ percent: Double) -> Bool {
        incline = min(max(Int(percent.rounded()), 0), 15)
        send(m.speedCommand(kmh: speed, incline: Int32(incline)).bytes)
        return true
    }

    func startStop(_ start: Bool) { send(start ? m.speedCommand(kmh: 1, incline: Int32(incline)).bytes : m.stop.bytes) }

    override func received(_ data: Data) {
        guard let r = BikeReading(m.parse(b: data.kotlin)) else { return }
        speed = r.speedKmh ?? 0
        incline = r.inclinePercent.map { Int($0) } ?? incline
        events.reading(r)
    }
}

/// Kingsmith WalkingPad (R1 Pro, A1, C2, …). Beta.
final class KingsmithDriver: SerialBikeDriver, BikeDriver {
    static let displayName = "Kingsmith WalkingPad"
    static let isBeta = true
    override class var gatt: GATT { GATT(service: CBUUID(string: "FE00"), write: [CBUUID(string: "FE02")], notify: [CBUUID(string: "FE01")]) }

    static func matches(name: String, advertisedServices: [CBUUID]) -> Bool {
        Kingsmith.shared.matches(name: name)
            && (!advertisedServices.contains(CBUUID(string: "1826")) || advertisedServices.contains(CBUUID(string: "FE00")))
    }

    let capabilities = BikeCapabilities(canSetResistance: false, canSetSpeed: true, speedRange: 0.5...6)
    var equipment: Equipment { .treadmill }
    private var skipFirst = true
    private var running = false
    private var lastSteps: Int?
    private var lastStepsAt = Date.distantPast
    private var cadence = 0
    private var k: Kingsmith { .shared }

    override var initSequence: [[UInt8]] { k.`init`.map(\.bytes) }
    override func poll() -> [UInt8]? { k.poll.bytes }

    func setSpeed(_ kmh: Double) -> Bool { send(k.speedCommand(kmh: kmh).bytes); return true }
    /// Start and pause are the same toggle.
    func startStop(_ start: Bool) { if start != running { send(k.startPause.bytes) } }

    override func received(_ data: Data) {
        // The first packet after connecting is stale.
        if skipFirst { skipFirst = data.count != 20; return }
        guard let s = k.parse(b: data.kotlin) else { return }
        if s.locked { send(k.unlock.bytes) }
        running = s.speedKmh > 0
        // Real steps per minute from the pad's counter; estimated until two counts are in.
        let steps = Int(s.steps), now = Date()
        if let prev = lastSteps, steps > prev, now > lastStepsAt {
            cadence = min(Int((Double(steps - prev) / (now.timeIntervalSince(lastStepsAt) / 60)).rounded()), 254)
            lastStepsAt = now
        } else if lastSteps == nil || steps != lastSteps { lastStepsAt = now }
        lastSteps = steps
        if !running { cadence = 0 }
        events.reading(BikeReading(cadence: cadence > 0 ? cadence : MachineMath.treadmillCadence(speedKmh: s.speedKmh),
                                   watts: nil, speedKmh: s.speedKmh, level: nil, distanceKm: nil, equipment: .treadmill))
    }
}

/// ESANGLINKER treadmills (SuperFit, app "Gymax"): answers the treadmill's handshake and pair code. They advertise
/// FTMS too, but its data stays all zero. Beta.
final class EslinkerDriver: SerialBikeDriver, BikeDriver {
    static let displayName = "SuperFit (ESANGLINKER)"
    static let isBeta = true
    override class var gatt: GATT { GATT(service: CBUUID(string: "FFF0"), write: [CBUUID(string: "FFF2")], notify: [CBUUID(string: "FFF1")]) }

    static func matches(name: String, advertisedServices: [CBUUID]) -> Bool { Eslinker.companion.matches(name: name) }

    let capabilities = BikeCapabilities(canSetResistance: false, canSetSpeed: true, speedRange: 1...12)
    var equipment: Equipment { .treadmill }
    private let p = Eslinker(seed: Int32.random(in: .min ... .max))
    private var e: Eslinker.Companion { Eslinker.companion }
    private var now: Double { ProcessInfo.processInfo.systemUptime }

    // Opening frames go out with the init sequence; the closing ones on the once-a-second tick.
    override var initSequence: [[UInt8]] { p.start(now: now).map(\.bytes) }
    override func tick(targetLevel: UInt8) { p.tick(now: now).forEach { send($0.bytes) } }

    func setSpeed(_ kmh: Double) -> Bool { send(e.speedCommand(kmh: kmh).bytes); return true }

    func startStop(_ start: Bool) {
        if start { send(e.beltStart.bytes) } else { send(e.beltStop.bytes); send(e.speedCommand(kmh: 0).bytes) }
    }

    override func received(_ data: Data) {
        let b = data.kotlin
        p.received(data: b, now: now).forEach { send($0.bytes) }
        if let r = BikeReading(e.parse(b: b)) { events.reading(r) }
    }
}

/// Echelon rowers (Row, Row-S, Rowsport): the Echelon bike's frames; metrics come as one 21-byte frame in two
/// notifications. Beta.
final class EchelonRowerDriver: SerialBikeDriver, BikeDriver {
    static let displayName = String(localized: "Echelon Rudergerät")
    static let isBeta = true
    override class var gatt: GATT { EchelonDriver.gatt }
    override class var pollInterval: TimeInterval { 2 }

    static func matches(name: String, advertisedServices: [CBUUID]) -> Bool { EchelonRower.shared.matches(name: name) }

    let capabilities = BikeCapabilities(measuresPower: false, canSetResistance: true)
    var equipment: Equipment { .rower }
    private var counter: UInt8 = 0
    private var sentLevel: UInt8?
    private var reportedLevel: UInt8?
    private var pending = Data()

    override var initSequence: [[UInt8]] { EchelonDriver.initCommands }
    override func poll() -> [UInt8]? {
        counter = counter == 255 ? 1 : counter + 1
        return EchelonDriver.pollCommand(counter)
    }
    override func tick(targetLevel: UInt8) { if sentLevel != targetLevel { setLevel(targetLevel) } }
    override func setLevel(_ level: UInt8) { sentLevel = level; send(EchelonDriver.resistanceCommand(level)) }

    override func received(_ data: Data) {
        if case .level(let l) = EchelonDriver.parse(data) { reportedLevel = l; return }
        // Keep the first part (starts with F0) until the rest makes 21 bytes.
        let frame = !pending.isEmpty && pending.count + data.count == 21 ? pending + data : data
        pending = frame.count < 21 && data.first == 0xF0 ? data : Data()
        guard var r = BikeReading(EchelonRower.shared.parse(b: frame.kotlin)) else { return }
        r.level = reportedLevel
        events.reading(r)
    }
}
