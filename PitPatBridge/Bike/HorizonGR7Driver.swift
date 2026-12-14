// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import CoreBluetooth
import Foundation

/// Horizon GR7 (JFIC…), two firmwares: with FTMS (data on 0x2AD2, writes on 0x2AD9, no Request
/// Control) or vendor (data 0xFFF4, writes 0xFFF3). Resistance is always an FTMS simulation
/// command with the level as grade. Spec: docs/protocols/horizon-gr7.md.
final class HorizonGR7Driver: SerialBikeDriver, BikeDriver {
    static let displayName = "Horizon GR7"
    static let isBeta = false
    override class var gatt: GATT {
        GATT(service: nil, write: [FTMSDriver.controlPoint, CBUUID(string: "FFF3")],
             notify: [FTMSDriver.indoorBikeData, CBUUID(string: "FFF4")])
    }
    static let maxLevel = 12

    static func matches(name: String, advertisedServices: [CBUUID]) -> Bool { name.hasAnyPrefix(["JFIC"]) }

    // The GR7 takes no level from software, only from its lever (Dietmar, 11.12.2026): show its level, don't offer one.
    let capabilities = BikeCapabilities(measuresPower: false, canSetResistance: false, canSetTargetPower: false)
    private var vendorInitSent = false
    private var sentLevel: UInt8?
    private var lastData: FTMSIndoorBikeData?

    override func tick(targetLevel: UInt8) {
        // The vendor init only exists without FTMS; decided once the write channel is known.
        if !vendorInitSent, writeCharacteristicUUID == CBUUID(string: "FFF3") {
            vendorInitSent = true
            send([0x55, 0xAA, 0x00, 0x00, 0x02, 0x16, 0x00, 0x00, 0x00, 0x00, 0x0D, 0x0A])
        }
        if writeCharacteristicUUID != nil, sentLevel != targetLevel { setLevel(targetLevel) }
    }

    override func setLevel(_ level: UInt8) {
        sentLevel = level
        send(Self.resistanceCommand(BikeLevels.device(level, lo: 1, hi: Self.maxLevel)))
    }

    override func received(_ data: Data, from characteristic: CBUUID) {
        if characteristic == FTMSDriver.indoorBikeData, let d = FTMSParser.indoorBikeData(data)?.held(from: lastData) {
            // The bike splits its data over two packets ("More Data"): cadence, power and level come from the
            // other one, and a speed of 0 while pedalling means "not measured" (estimate it).
            lastData = d
            let cadence = d.cadence.map { Int($0.rounded()) } ?? 0
            let speed = d.speedKmh.flatMap { $0 > 0 || cadence == 0 ? $0 : nil }
            events.reading(BikeReading(cadence: cadence, watts: (d.power ?? 0) > 0 ? d.power : nil, speedKmh: speed,
                                       level: d.resistance.map { BikeLevels.app(Int($0), lo: 1, hi: Self.maxLevel) },
                                       distanceKm: d.distanceMeters.map { Double($0) / 1000 }))
        } else if characteristic == CBUUID(string: "FFF4"), let r = Self.parseVendor(data) {
            events.reading(r)
        }
    }

    /// `11 00 00 <level × 100 LE16> 00 00`.
    static func resistanceCommand(_ level: Int) -> [UInt8] {
        let v = min(max(level, 1), maxLevel) * 100
        return [0x11, 0x00, 0x00, UInt8(v & 0xFF), UInt8(v >> 8), 0x00, 0x00]
    }

    /// 13 bytes: cadence (11), level (12). No power.
    static func parseVendor(_ data: Data) -> BikeReading? {
        guard data.count == 13 else { return nil }
        return BikeReading(cadence: data.byte(11), watts: nil, speedKmh: nil,
                           level: BikeLevels.app(max(data.byte(12), 1), lo: 1, hi: maxLevel), distanceKm: nil)
    }
}
