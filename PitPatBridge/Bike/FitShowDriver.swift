// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import CoreBluetooth
import Foundation

/// FitShow-module bikes: Merach MRK, VirtuFit Etappe (X100), Toorx H9110 Osaka (resistance
/// and real power), and generic `FS-` bikes (cadence and speed only).
///
/// `FS-` is also used by FitShow treadmills, which QZ only tells apart by a user setting. We
/// probe instead (spec proposal, unconfirmed): ask the bike status `02 42 42 03` first and send
/// the generic init (which contains "start") only after a 13-15 byte bike answer, so a
/// treadmill never starts moving. Snode `FS-` bikes advertise FTMS without FFF0 and go to
/// `FTMSDriver`. The SX600 has no name of its own and stays unsupported.
/// Spec: docs/protocols/fitplus.md.
final class FitShowDriver: SerialBikeDriver, BikeDriver {
    static let displayName = "FitShow (Merach, VirtuFit, Toorx)"
    static let isBeta = true

    static let service = CBUUID(string: "FFF0")
    override class var gatt: GATT {
        GATT(service: service, write: [CBUUID(string: "FFF2")], notify: [CBUUID(string: "FFF1")])
    }
    override class var pollInterval: TimeInterval { 0.2 }

    enum Variant: Equatable { case merach, virtufit, h9110, generic }

    /// MRK models that speak FTMS, and Merach rowers.
    private static let notFitShow = ["MRK-S26S-", "MRK-S26C-", "MRK-S28-", "MRK-S38-", "MRK-S36C", "MRK-R"]

    static func variant(name: String) -> Variant? {
        let n = name.uppercased()
        if n.hasPrefix("MRK-"), !notFitShow.contains(where: n.hasPrefix) { return .merach }
        if n.hasPrefix("X100-") { return .virtufit }
        if n.hasPrefix("H9110 OSAKA") { return .h9110 }
        if n.hasPrefix("FS-") { return .generic }
        return nil
    }

    static func matches(name: String, advertisedServices: [CBUUID]) -> Bool {
        // FTMS without the FitShow service → the FTMS driver handles it.
        if advertisedServices.contains(FTMSDriver.service), !advertisedServices.contains(service) { return false }
        return variant(name: name) != nil
    }

    let capabilities: BikeCapabilities

    private let variant: Variant
    private var pollStatus = true
    private var sentLevel: UInt8?
    /// Generic `FS-`: true once the device answered the status probe like a bike.
    private var confirmedBike = false
    private var loggedNotABike = false

    static let statusProbe: [UInt8] = [0x02, 0x42, 0x42, 0x03]

    required init(peripheral: CBPeripheral, events: BikeDriverEvents) {
        variant = Self.variant(name: peripheral.name ?? "") ?? .merach
        // Generic FS- bikes report neither resistance nor power, and have no resistance command.
        capabilities = variant == .generic
            ? BikeCapabilities(measuresPower: false, canSetResistance: false, canSetTargetPower: false)
            : BikeCapabilities(measuresPower: true, canSetResistance: true, canSetTargetPower: false)
        super.init(peripheral: peripheral, events: events)
    }

    static func maxLevel(_ v: Variant) -> Int { v == .h9110 ? 32 : 24 }

    override var initSequence: [[UInt8]] { variant == .generic ? [Self.statusProbe] : Self.initCommands(variant) }

    override func poll() -> [UInt8]? {
        if variant == .generic, !confirmedBike { return Self.statusProbe }
        pollStatus.toggle()
        return pollStatus ? [0x02, 0x42, 0x42, 0x03] : [0x02, 0x43, 0x01, 0x42, 0x03]
    }

    override func tick(targetLevel: UInt8) {
        if sentLevel != targetLevel { setLevel(targetLevel) }
    }

    override func setLevel(_ level: UInt8) {
        guard variant != .generic else { return }
        sentLevel = level
        send(Self.resistanceCommand(BikeLevels.device(level, lo: 1, hi: Self.maxLevel(variant))))
    }

    override func received(_ data: Data) {
        if variant == .generic, !confirmedBike {
            if Self.looksLikeBikeAnswer(data) {
                confirmedBike = true
                events.log("FitShow: Bike erkannt")
                Self.initCommands(.generic).forEach { send($0) }
            } else if !loggedNotABike {
                loggedNotABike = true
                events.log("FitShow: Antwort passt nicht zu einem Bike (Laufband?) – sende keine Startbefehle")
            }
            return
        }
        if let r = Self.parse(data, variant: variant) { events.reading(r) }
    }

    /// Bikes answer the 0x4x command group with 13-15 byte packets; treadmills echo 0x5x at
    /// offset 1.
    static func looksLikeBikeAnswer(_ data: Data) -> Bool {
        (13...15).contains(data.count) && !(0x50...0x54).contains(data[data.startIndex + 1])
    }

    // MARK: - Protocol (pure)

    static func initCommands(_ v: Variant) -> [[UInt8]] {
        switch v {
        case .merach:
            return [[0xAA, 0x01, 0x00, 0x01, 0x55]]
        case .h9110:
            return [[0x02, 0xAB, 0x3B, 0x30, 0x2A, 0x0D, 0x60, 0x01, 0x14, 0x11, 0xE3, 0x03],
                    [0x02, 0x43, 0x01, 0x42, 0x03], [0x02, 0x42, 0x42, 0x03], [0x02, 0x44, 0x01, 0x45, 0x03],
                    [0x02, 0x44, 0x02, 0x46, 0x03], [0x02, 0x44, 0x02, 0x46, 0x03], [0x02, 0x41, 0x02, 0x43, 0x03]]
        case .generic:
            return [[0x02, 0x44, 0x01, 0x45, 0x03],
                    [0x02, 0x44, 0x0B, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x4F, 0x03],
                    [0x02, 0x44, 0x0A, 0x00, 0x00, 0x00, 0x00, 0x46, 0xAA, 0x19, 0x00, 0xBB, 0x03],
                    [0x02, 0x44, 0x02, 0x46, 0x03], [0x02, 0x41, 0x02, 0x43, 0x03]]
        case .virtufit:
            return [[0x02, 0x42, 0x42, 0x03], [0x02, 0x42, 0x42, 0x03], [0x02, 0x41, 0x02, 0x43, 0x03],
                    [0x02, 0x41, 0x03, 0x42, 0x03], [0x02, 0x44, 0x01, 0x45, 0x03],
                    [0x02, 0x44, 0x0A, 0x00, 0x00, 0x00, 0x00, 0x3C, 0xAA, 0x18, 0x00, 0xC0, 0x03],
                    [0x02, 0x42, 0x42, 0x03],
                    [0x02, 0x44, 0x0B, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x4E, 0x03],
                    [0x02, 0x44, 0x02, 0x46, 0x03]]
        }
    }

    /// The extra byte per level comes from captures and isn't derivable (spec: levels 1...24,
    /// 0 above). The checksum is always computed.
    static let extraByte: [UInt8] = [0xF9, 0xF9, 0xFA, 0xFB, 0xFC, 0xFD, 0xFE, 0xFF, 0x00, 0x00, 0x01, 0x03,
                                     0x03, 0x05, 0x05, 0x06, 0x07, 0x08, 0x09, 0x0A, 0x0B, 0x0C, 0x0D, 0x0E]

    /// `02 <payload> <xor of payload> 03`.
    static func frame(_ payload: [UInt8]) -> [UInt8] { [0x02] + payload + [payload.xor8, 0x03] }

    static func resistanceCommand(_ level: Int) -> [UInt8] {
        let lv = min(max(level, 1), 32)
        return frame([0x44, 0x05, UInt8(lv), lv <= extraByte.count ? extraByte[lv - 1] : 0x00])
    }

    /// 15 bytes: level (5), cadence (6), power LE ÷10 (9-10). Generic: 14 bytes, speed LE ÷10
    /// (6-7), cadence (8), nothing else. 13-byte packets are ignored.
    static func parse(_ data: Data, variant: Variant) -> BikeReading? {
        if variant == .generic {
            guard data.count == 14 else { return nil }
            return BikeReading(cadence: data.byte(8), watts: nil, speedKmh: Double(data.u16le(6)) / 10,
                               level: nil, distanceKm: nil)
        }
        guard data.count == 15 else { return nil }
        let cadence = data.byte(6)
        return BikeReading(cadence: cadence,
                           watts: cadence == 0 ? 0 : Int((Double(data.u16le(9)) / 10).rounded()),
                           speedKmh: nil,
                           level: BikeLevels.app(data.byte(5), lo: 1, hi: maxLevel(variant)),
                           distanceKm: nil)
    }
}
