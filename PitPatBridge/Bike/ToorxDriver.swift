// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import CoreBluetooth
import Foundation

/// Toorx / iConsole+ / TRX AppGate consoles (Tunturi, VirtuFit, Adidas, Bikzu, Pasyou, …):
/// one frame format, a vendor ID per brand. Only names QZ recognises without a user setting
/// are matched (`TOORX…`, `ICONSOLE+`, `REEBOK…`, `DKN` can also be treadmills).
/// Spec: docs/protocols/toorx.md.
final class ToorxDriver: SerialBikeDriver, BikeDriver {
    static let displayName = "Toorx / iConsole"
    static let isBeta = false
    override class var gatt: GATT {
        // Microchip UART preferred, else FFF0; both notify channels if present. Plus FTMS bike data: an iConsole+
        // with FTMS took our commands on FFF2 but never answered on FFF1 (cardiostrong BX70i, 11.12.2026).
        GATT(service: nil,
             write: [CBUUID(string: "49535343-8841-43F4-A8D4-ECBE34729BB3"), CBUUID(string: "FFF2")],
             notify: [CBUUID(string: "49535343-1E4D-4BD9-BA61-23C647249616"), CBUUID(string: "FFF1"),
                      CBUUID(string: "49535343-4C8A-39B3-2F49-511CFF073B7E"), FTMSDriver.indoorBikeData])
    }
    override class var pollInterval: TimeInterval { 0.2 }

    struct Variant: Equatable {
        var name: String
        var id: [UInt8]
        /// First ID byte of the resistance command.
        var resistanceID: UInt8 = 0x01
        var lengths: Set<Int> = [21]
        /// Speed from cadence instead of the packet (Tunturi).
        var speedFromCadence = false
        /// iConsole+ treadmill (QZ `trxappgateusbtreadmill`, I-RUNNING type): 19-byte answers with speed and hill.
        var treadmill = false
        var initSequence: [[UInt8]]
    }

    /// iConsole+ treadmill console, from QZ `trxappgateusbtreadmill` (default, not "Toorx 3.0"). Read-only: QZ
    /// doesn't set speed on these either, and we never start the belt.
    static let iConsoleTreadmill = Variant(name: "iConsole Laufband", id: [0x01, 0xD3], lengths: [19], treadmill: true,
        initSequence: [
            [0xF0, 0xA0, 0x01, 0x01, 0x92], [0xF0, 0xA5, 0x01, 0xD3, 0x04, 0x6D], [0xF0, 0xA0, 0x01, 0xD3, 0x64],
            [0xF0, 0xA1, 0x01, 0xD3, 0x65], [0xF0, 0xA0, 0x01, 0xD3, 0x64], [0xF0, 0xA1, 0x01, 0xD3, 0x65],
            [0xF0, 0xA0, 0x01, 0xD3, 0x64], [0xF0, 0xA0, 0x01, 0xD3, 0x64],
            [0xF0, 0xA3, 0x01, 0xD3, 0x01, 0x15, 0x01, 0x02, 0x51, 0x01, 0x51, 0x23],
            [0xF0, 0xA4, 0x01, 0xD3] + ones(11) + [0x73], [0xF0, 0xAF, 0x01, 0xD3, 0x02, 0x75]])

    /// The rider said this iConsole+ is a treadmill (per device).
    static func treadmillKey(_ id: UUID) -> String { "iConsoleIsTreadmill.\(id)" }

    static func variant(name: String) -> Variant? {
        let n = name.uppercased()
        let digits = n.filter(\.isNumber)
        if (n.count == 5 && n.hasPrefix("TC") && n.dropFirst(2).allSatisfy(\.isNumber)) || n.contains("RI009R") {
            return Variant(name: "Standard", id: [0x23, 0xD3], initSequence: [
                [0xF0, 0xA0, 0x01, 0x01, 0x92], [0xF0, 0xA5, 0x23, 0xD3, 0x04, 0x8F], [0xF0, 0xA0, 0x23, 0xD3, 0x86],
                [0xF0, 0xA1, 0x23, 0xD3, 0x87], [0xF0, 0xA3, 0x23, 0xD3, 0x01, 0x15, 0x01, 0x02, 0x51, 0x01, 0x51, 0x45],
                [0xF0, 0xA4, 0x23, 0xD3] + ones(11) + [0x95], [0xF0, 0xAF, 0x23, 0xD3, 0x02, 0x97]])
        }
        if n.hasPrefix("TUN ") {
            return Variant(name: "Tunturi", id: [0x03, 0x01], lengths: [20, 21], speedFromCadence: true, initSequence: [
                [0xF0, 0xA0, 0x01, 0x01, 0x92], [0xF0, 0xA0, 0x03, 0x01, 0x94], [0xF0, 0xA1, 0x03, 0x01, 0x95],
                [0xF0, 0xA3, 0x03, 0x01, 0x01, 0x98], [0xF0, 0xA5, 0x03, 0x01, 0x02, 0x9B],
                [0xF0, 0xA2, 0x03, 0x01, 0x96], [0xF0, 0xA2, 0x03, 0x01, 0x96], [0xF0, 0xA2, 0x03, 0x01, 0x96],
                [0xF0, 0xA6, 0x03, 0x01, 0x06, 0xA0], [0xF0, 0xA2, 0x03, 0x01, 0x96], [0xF0, 0xA6, 0x03, 0x01, 0x09, 0xA3]])
        }
        if n.hasPrefix("FITHIWAY") || n.hasPrefix("FIT HI WAY") {
            return Variant(name: "Fithiway", id: [0x01, 0x01], initSequence: [
                [0xF0, 0xA0, 0x01, 0x01, 0x92], [0xF0, 0xA0, 0x01, 0x01, 0x92],
                [0xF0, 0xA0, 0x02, 0x01, 0x93], [0xF0, 0xA0, 0x01, 0x01, 0x92], [0xF0, 0xA0, 0x02, 0x01, 0x93],
                [0xF0, 0xA0, 0x01, 0x01, 0x92], [0xF0, 0xA0, 0x02, 0x01, 0x93], [0xF0, 0xA0, 0x01, 0x01, 0x92],
                [0xF0, 0xA3, 0x01, 0x01, 0x01, 0x96], [0xF0, 0xA4, 0x01, 0x01] + ones(10) + [0xA0],
                [0xF0, 0xA4, 0x01, 0x01] + ones(10) + [0xA0], [0xF0, 0xA5, 0x01, 0x01, 0x02, 0x99]])
        }
        if n.hasPrefix("BIKZU_") {
            return Variant(name: "Bikzu", id: [0x54, 0x31], initSequence: [
                [0xF0, 0xA0, 0x54, 0x31, 0x15], [0xF0, 0xA0, 0x54, 0x31, 0x15], [0xF0, 0xA0, 0x54, 0x31, 0x15],
                [0xF0, 0xA3, 0x54, 0x31, 0x01, 0x19], [0xF0, 0xA4, 0x54, 0x31] + ones(10) + [0x23],
                [0xF0, 0xA5, 0x54, 0x31, 0x02, 0x1C]])
        }
        // I-CONSOLE+ / ICONSOLE+ (Taurus Z9 Pro, 11.12.2026 reports): QZ needs a user option; iConsole ID 01 01 is its default.
        if n.hasPrefix("PASYOU-") || n.hasPrefix("IBIKING+") || n.hasPrefix("I-CONSOLE+") || n.hasPrefix("ICONSOLE+") {
            return Variant(name: "iConsole", id: [0x01, 0x01], lengths: n.hasPrefix("PASYOU-") ? [19] : [21], initSequence: [
                [0xF0, 0xA0, 0x01, 0x01, 0x92], [0xF0, 0xA1, 0x01, 0x01, 0x93], [0xF0, 0xA3, 0x01, 0x01, 0x01, 0x96],
                [0xF0, 0xA5, 0x01, 0x01, 0x02, 0x99], [0xF0, 0xA6, 0x01, 0x01, 0x06, 0x9E]])
        }
        if n.hasPrefix("VIRTUFIT") || (n.hasPrefix("VIFHTR") && !n.hasPrefix("VIFHTR2.1")) {
            return Variant(name: "VirtuFit", id: [0x1E, 0x01], resistanceID: 0x1E, initSequence: [
                [0xF0, 0xA0, 0x01, 0x01, 0x92], [0xF0, 0xA0, 0x1E, 0x01, 0xAF], [0xF0, 0xA1, 0x1E, 0x01, 0xB0],
                [0xF0, 0xA0, 0x1E, 0x01, 0xAF], [0xF0, 0xA1, 0x1E, 0x01, 0xB0], [0xF0, 0xA0, 0x1E, 0x01, 0xAF],
                [0xF0, 0xA3, 0x1E, 0x01, 0x01, 0xB3], [0xF0, 0xA4, 0x1E, 0x01] + ones(10) + [0xBD],
                [0xF0, 0xA5, 0x1E, 0x01, 0x02, 0xB6]])
        }
        if n.hasPrefix("ADIDAS"), digits.count >= 4 {
            return Variant(name: "Adidas", id: [0x5B, 0x01], resistanceID: 0x5B, initSequence: [
                [0xF0, 0xA0, 0x01, 0x01, 0x92], [0xF0, 0xA0, 0x5B, 0x01, 0xEC], [0xF0, 0xA1, 0x5B, 0x01, 0xED],
                [0xF0, 0xA3, 0x5B, 0x01, 0x01, 0xF0], [0xF0, 0xA5, 0x5B, 0x01, 0x02, 0xF3]])
        }
        return nil
    }

    private static func ones(_ n: Int) -> [UInt8] { [UInt8](repeating: 0x01, count: n) }

    /// Consoles with FTMS go to the standard driver first. An iConsole+ that stays silent there is switched over to
    /// this driver by BikeManager, and a silent one here back to FTMS (`BikeManager.switchDriverIfSilent`).
    static func matches(name: String, advertisedServices: [CBUUID]) -> Bool {
        !advertisedServices.contains(FTMSDriver.service) && variant(name: name) != nil
    }
    static func isIConsolePlus(_ name: String) -> Bool { name.hasAnyPrefix(["I-CONSOLE+", "ICONSOLE+"]) }

    var capabilities: BikeCapabilities {
        BikeCapabilities(measuresPower: !variant.treadmill, canSetResistance: !variant.treadmill,
                         canSetTargetPower: useOriginalFlow && !variant.treadmill)
    }
    private let variant: Variant
    private var sentLevel: UInt8?
    private var loggedSends = 0

    /// iConsole+ consoles whose FTMS stayed silent (BikeManager) get the official app's own-protocol flow
    /// (iC+Training): hello, wait for the console's answer, then setup one at a time. See `originalSetup`.
    static var originalFlow: Set<UUID> = []
    private let useOriginalFlow: Bool
    /// Command IDs once the console answered the hello (original flow only). The official app keeps its client and
    /// meter ID at 0 for bikes and sends every byte after the command as value + 1 (`CYCommand payload:`), so `01 01`;
    /// only the hello goes out raw.
    private var consoleIDs: [UInt8]?
    private var lastPollAt = Date.distantPast

    required init(peripheral: CBPeripheral, events: BikeDriverEvents) {
        let name = peripheral.name ?? ""
        variant = Self.isIConsolePlus(name) && UserDefaults.standard.bool(forKey: Self.treadmillKey(peripheral.identifier))
            ? Self.iConsoleTreadmill
            : Self.variant(name: name) ?? Self.variant(name: "TC123")!
        useOriginalFlow = Self.originalFlow.contains(peripheral.identifier) && !variant.treadmill
        super.init(peripheral: peripheral, events: events)
    }

    /// iConsole+ with FTMS never gets our usual iConsole commands: they turn its display off and it hangs until
    /// unplugged. It lands here when it didn't advertise FTMS this time; BikeManager moves it to FTMS on the next tick.
    var isIConsoleWithFTMS: Bool {
        Self.isIConsolePlus(peripheral.name ?? "") && peripheral.services?.contains { $0.uuid == FTMSDriver.service } == true
    }
    private var blocked: Bool { isIConsoleWithFTMS && !useOriginalFlow }
    override var initSequence: [[UInt8]] {
        if useOriginalFlow { return [Self.helloCommand([0x00, 0x00])] }
        return blocked ? [] : variant.initSequence
    }
    override func poll() -> [UInt8]? {
        guard useOriginalFlow else { return blocked ? nil : Self.pollCommand(variant) }
        // The official app asks every 0.5 s, only when no other answer is pending (the base class guarantees that).
        guard let ids = consoleIDs, Date().timeIntervalSince(lastPollAt) >= 0.5 else { return nil }
        lastPollAt = Date()
        return ([0xF0, 0xA2] + ids).withSum8
    }

    /// Last packet from the console. Silent for 5 s: say hello again (up to 3×). A console that missed the first
    /// hello shows "manual", takes no commands and the app still says connected (Albert, iConsole+0198, 15.12.2026).
    private var lastAnswerAt = Date()
    private var reinits = 0

    override func tick(targetLevel: UInt8) {
        guard !blocked else { return }
        if useOriginalFlow, consoleIDs == nil {
            // No answer to the hello yet: alternate QZ's 01 01 with the app's raw 00 00.
            if Date().timeIntervalSince(lastAnswerAt) > 2, reinits < 6 {
                reinits += 1
                lastAnswerAt = Date()
                send(Self.helloCommand(reinits % 2 == 1 ? [0x01, 0x01] : [0x00, 0x00]))
                if reinits == 6 { EventLog.add("iConsole+ Original-Ablauf: keine Antwort auf Hallo") }
            }
            return
        }
        if Date().timeIntervalSince(lastAnswerAt) > 5, reinits < 3 {
            reinits += 1
            lastAnswerAt = Date()
            EventLog.add("iConsole: keine Antwort, sende Init erneut (\(reinits))")
            initSequence.forEach { send($0) }
            sentLevel = nil
        }
        if !variant.treadmill, sentLevel != targetLevel { setLevel(targetLevel) }
    }

    /// The console's scale is 1...32, like the app's.
    /// ERG on the console itself, original flow only (consoles that work today keep the app's own ERG).
    override func setTargetPower(_ watts: Int) -> Bool {
        guard useOriginalFlow, let ids = consoleIDs else { return false }
        send(Self.originalWattCommand(watts, ids: ids))
        return true
    }

    override func setLevel(_ level: UInt8) {
        guard !blocked else { return }
        if useOriginalFlow {
            guard let ids = consoleIDs else { return }
            sentLevel = level
            return send(Self.originalLevelCommand(Int(level), ids: ids))
        }
        sentLevel = level
        // Report shows what was sent (Albert, iConsole+0198: resistance goes up right after connecting).
        if loggedSends < 6 {
            loggedSends += 1
            EventLog.add("\(variant.name) Widerstand senden: Stufe \(level)")
        }
        send(Self.resistanceCommand(Int(level), variant: variant))
    }

    private var lastFtms: FTMSIndoorBikeData?

    override func received(_ data: Data, from characteristic: CBUUID) {
        lastAnswerAt = Date()
        guard characteristic == FTMSDriver.indoorBikeData else { return received(data) }
        // Level stays the app's own: the console's FTMS resistance scale is unknown.
        guard let d = FTMSParser.indoorBikeData(data)?.held(from: lastFtms) else { return }
        lastFtms = d
        let cadence = Int((d.cadence ?? 0).rounded())
        events.reading(BikeReading(cadence: cadence, watts: (d.power ?? 0) > 0 ? d.power : nil,
                                   speedKmh: d.speedKmh.flatMap { $0 > 0 || cadence == 0 ? $0 : nil }, level: nil,
                                   distanceKm: d.distanceMeters.map { Double($0) / 1000 }))
    }

    override func received(_ data: Data) {
        if useOriginalFlow, consoleIDs == nil, let answer = Self.helloAnswerIDs(data) {
            consoleIDs = Self.commandIDs
            reinits = 0
            EventLog.add(String(format: "iConsole+ Original-Ablauf: Konsole antwortet (%02X %02X)", answer[0], answer[1]))
            Self.originalSetup(Self.commandIDs).forEach { send($0, retries: 2) }
            return
        }
        if let r = Self.parse(data, variant: variant) { events.reading(r) }
    }

    // MARK: - Protocol (pure)

    /// Client and meter ID 0 as the official app sends them in every command after the hello (value + 1).
    static let commandIDs: [UInt8] = [0x01, 0x01]

    /// Hello (official app: "ConnectCheck"): `F0 A0 <client> <meter> <sum>`, the only command with raw IDs.
    static func helloCommand(_ ids: [UInt8]) -> [UInt8] { ([0xF0, 0xA0] + ids).withSum8 }

    /// The console's answer to the hello: `F0 B0 <client> <meter> <sum>` (or `F0 B7 …` with one more byte).
    /// Logged; for bikes the official app keeps its IDs at 0 regardless.
    static func helloAnswerIDs(_ data: Data) -> [UInt8]? {
        guard data.count >= 5, data.byte(0) == 0xF0, data.byte(1) == 0xB0 || data.byte(1) == 0xB7 else { return nil }
        let n = data.byte(1) == 0xB0 ? 4 : 5
        guard data.count > n, (0..<n).reduce(0, { $0 + data.byte($1) }) & 0xFF == data.byte(n) else { return nil }
        return [UInt8(data.byte(2)), UInt8(data.byte(3))]
    }

    /// After the hello, one at a time: max level (A1), mode (A3 01) and start (A5 02) with the console's IDs.
    /// No level here: the official app sends it only when the rider changes it.
    static func originalSetup(_ ids: [UInt8]) -> [[UInt8]] {
        [([0xF0, 0xA1] + ids).withSum8, ([0xF0, 0xA3] + ids + [0x01]).withSum8, ([0xF0, 0xA5] + ids + [0x02]).withSum8]
    }

    /// `F0 A6 <client> <meter> <level+1> <sum>`, level 1...32.
    static func originalLevelCommand(_ level: Int, ids: [UInt8]) -> [UInt8] {
        ([0xF0, 0xA6] + ids + [UInt8(min(max(level, 1), 32) + 1)]).withSum8
    }

    /// Target watts, the console sets its level itself (official app "SetResistanceLevelFromWatt"):
    /// `F0 A8 <client> <meter> <hi+1> <lo+1> <sum>` with watts × 10 split into base-100 digits.
    static func originalWattCommand(_ watts: Int, ids: [UInt8]) -> [UInt8] {
        let tenths = min(max(watts, 0), 999) * 10
        return ([0xF0, 0xA8] + ids + [UInt8(tenths / 100 + 1), UInt8(tenths % 100 + 1)]).withSum8
    }

    static func pollCommand(_ v: Variant) -> [UInt8] { ([0xF0, 0xA2] + v.id).withSum8 }

    /// `F0 A6 <id1> 01 <level+1> <sum>`, level 1...32.
    static func resistanceCommand(_ level: Int, variant v: Variant) -> [UInt8] {
        [0xF0, 0xA6, v.resistanceID, 0x01, UInt8(min(max(level, 1), 32) + 1)].withSum8
    }

    /// Answer to A2. Every value byte carries value + 1; two bytes are base-100 digits.
    static func parse(_ data: Data, variant v: Variant) -> BikeReading? {
        func d(_ i: Int) -> Int { max(data.byte(i) - 1, 0) }
        // Treadmill answer: also taken from a console we took for a bike (iConsole+ names are both).
        if data.count == 19, v.treadmill || v == variant(name: "ICONSOLE+") {
            let speed = Double(d(12) * 100 + d(13)) / 10
            return BikeReading(cadence: MachineMath.treadmillCadence(speedKmh: speed), watts: nil, speedKmh: speed,
                               level: nil, distanceKm: Double(d(6) * 100 + d(7)) / 100, equipment: .treadmill,
                               inclinePercent: Double(d(14)))
        }
        guard v.lengths.contains(data.count) else { return nil }
        let cadence = d(8) * 100 + d(9)
        return BikeReading(cadence: cadence,
                           watts: cadence == 0 ? 0 : Int((Double(d(16) * 100 + d(17)) / 10).rounded()),
                           speedKmh: v.speedFromCadence ? 0.374074 * Double(cadence) : Double(d(6) * 100 + d(7)) / 10,
                           level: BikeLevels.app(max(d(18), 1), lo: 1, hi: 32),
                           distanceKm: nil)
    }
}
