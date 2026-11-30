// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import CoreBluetooth
import Foundation

/// Older Domyos/Decathlon bikes ("F0" protocol on the ISSC transparent-UART service).
/// Newer Domyos bikes advertise FTMS and go to `FTMSDriver` (Domyos quirk).
/// Spec: docs/protocols/domyos.md, section A.
final class DomyosDriver: SerialBikeDriver, BikeDriver {
    static let displayName = String(localized: "Domyos (älteres Modell)")
    static let isBeta = true

    static let service = CBUUID(string: "49535343-FE7D-4AE5-8FA9-9FAFD205E455")
    override class var gatt: GATT {
        GATT(service: service,
             write: [CBUUID(string: "49535343-8841-43F4-A8D4-ECBE34729BB3")],
             notify: [CBUUID(string: "49535343-1E4D-4BD9-BA61-23C647249616")])
    }
    override class var pollInterval: TimeInterval { 0.3 }
    /// QZ repeats each init step until answered, forever; we give up after 10 tries.
    override class var initRetries: Int { 10 }

    static let maxLevel = 15

    static func matches(name: String, advertisedServices: [CBUUID]) -> Bool {
        let n = name.uppercased()
        // With FTMS advertised it's the newer generation; DomyosBridge is Decathlon's own bridge.
        return n.hasPrefix("DOMYOS-BIKE") && !advertisedServices.contains(FTMSDriver.service)
    }

    let capabilities = BikeCapabilities(measuresPower: false, canSetResistance: true, canSetTargetPower: false)

    private var reportedLevel: Int?
    private var pending = Data()

    override var initSequence: [[UInt8]] { Self.initCommands(startPressed: false) }

    /// Status and display answers are longer than 20 bytes (or end in a non-20 rest).
    override func isAnswer(_ data: Data) -> Bool { data.count != 20 }

    /// Nothing is written while half a split packet is pending.
    override func poll() -> [UInt8]? { pending.isEmpty ? [0xF0, 0xAC, 0x9C] : nil }

    override func tick(targetLevel: UInt8) { setLevel(targetLevel) }

    override func setLevel(_ level: UInt8) {
        let device = BikeLevels.device(level, lo: 1, hi: Self.maxLevel)
        guard device != reportedLevel, pending.isEmpty else { return }
        send(Self.resistanceCommand(device))
    }

    override func received(_ data: Data) {
        guard let packet = Self.reassemble(pending: &pending, data) else { return }
        if packet.count > 22, packet[packet.startIndex + 22] == 0x06 {
            // Start key on the console: QZ re-sends the whole init, now with step 11.
            Self.initCommands(startPressed: true).forEach { send($0, retries: Self.initRetries) }
        }
        guard let r = Self.parse(packet) else { return }
        reportedLevel = max(packet.byte(14), 1)
        events.reading(r)
    }

    // MARK: - Protocol (pure)

    static func initCommands(startPressed: Bool) -> [[UInt8]] {
        var c: [[UInt8]] = [
            [0xF0, 0xC8, 0x01, 0xB9], [0xF0, 0xC9, 0xB9], [0xF0, 0xA3, 0x93], [0xF0, 0xA4, 0x94],
            [0xF0, 0xA5, 0x95], [0xF0, 0xAB, 0x9B], [0xF0, 0xC4, 0x03, 0xB7],
            [0xF0, 0xAD] + [UInt8](repeating: 0xFF, count: 16) + [0x01, 0xFF, 0xFF, 0xFF, 0x8B],
            [0xF0, 0xCB, 0x02, 0x00, 0x08] + [UInt8](repeating: 0xFF, count: 13) + [0x01, 0x00, 0x00, 0x01, 0xFF, 0xFF, 0xFF, 0xFF, 0xB6],
            [0xF0, 0xAD, 0xFF, 0xFF, 0x00, 0x05] + [UInt8](repeating: 0xFF, count: 7) + [0x00, 0x00, 0xFF, 0xFF, 0xFF, 0x01, 0xFF, 0xFF, 0xFF, 0x94],
        ]
        if startPressed {
            c.append([0xF0, 0xCB] + [UInt8](repeating: 0xFF, count: 12) + [0x01, 0x00, 0x14, 0x01] + [UInt8](repeating: 0xFF, count: 8) + [0xBD])
        }
        return c
    }

    /// 23 bytes, level (1...15) in byte 10, sum checksum last.
    static func resistanceCommand(_ level: Int) -> [UInt8] {
        let lv = UInt8(min(max(level, 1), maxLevel))
        var b: [UInt8] = [0xF0, 0xAD] + [UInt8](repeating: 0xFF, count: 15) + [0x00, 0x01, 0xFF, 0xFF, 0xFF]
        b[10] = lv
        return b.withSum8
    }

    /// Long packets may come split: 20 bytes starting F0 BC (+6 → 26, telemetry) or
    /// F0 DB / F0 DD (+7 → 27, not telemetry). Returns a complete packet, or nil while
    /// waiting for the rest.
    static func reassemble(pending: inout Data, _ data: Data) -> Data? {
        let b = [UInt8](data)
        if !pending.isEmpty {
            let restLength = pending[pending.startIndex + 1] == 0xBC ? 6 : 7
            let first = pending
            pending = Data()
            if data.count == restLength { return first + data }
        }
        if data.count == 20, b[0] == 0xF0, [0xBC, 0xDB, 0xDD].contains(b[1]) {
            pending = data
            return nil
        }
        return data
    }

    /// Speed BE ÷10 (6-7), cadence (9), level (14). No power. Bytes 12-13 look like a distance
    /// (÷10 km), but QZ never uses them and integrates speed instead – so do we (the PitPat
    /// "odometer" turned out to be something else on real hardware).
    static func parse(_ data: Data) -> BikeReading? {
        guard data.count == 26 else { return nil }
        return BikeReading(
            cadence: data.byte(9),
            watts: nil,
            speedKmh: Double(data.u16be(6)) / 10,
            level: BikeLevels.app(max(data.byte(14), 1), lo: 1, hi: maxLevel),
            distanceKm: nil)
    }
}
