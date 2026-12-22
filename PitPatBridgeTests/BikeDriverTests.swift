// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import CoreBluetooth
import Foundation
import Testing
@testable import PitPatBridge

// Packet parsers and command builders for every bike driver - checkable without a bike.

struct PitPatTests {
    /// A real 30-byte telemetry packet layout: level 12, odometer 1.23 km, speed 23.4 km/h,
    /// cadence 85.
    private func packet(level: UInt8 = 12, odo: UInt16 = 123, speed: UInt16 = 234, cadence: UInt8 = 85) -> Data {
        var b = [UInt8](repeating: 0, count: 30)
        b[5] = level
        b[7] = UInt8(odo >> 8); b[8] = UInt8(odo & 0xff)
        b[23] = UInt8(speed >> 8); b[24] = UInt8(speed & 0xff)
        b[25] = cadence
        return Data(b)
    }

    @Test func parsesTelemetry() {
        let r = PitPatDriver.parse(packet())
        #expect(r == BikeReading(cadence: 85, watts: nil, speedKmh: 23.4, level: 12, distanceKm: nil))
    }

    @Test func ignoresAcksAndShortPackets() {
        #expect(PitPatDriver.parse(Data([0x6a, 0x06, 0x51, 0x82, 0x01, 0x0c, 0xd8, 0x43])) == nil)
        #expect(PitPatDriver.parse(Data()) == nil)
    }

    @Test func resistanceCommandHasChecksumAndClamps() {
        #expect(PitPatDriver.resistanceCommand(12) == [0x6a, 0x06, 0x51, 0x82, 0x01, 12, 0xD4 ^ 12, 0x43])
        #expect(PitPatDriver.resistanceCommand(0)[5] == 1)
        #expect(PitPatDriver.resistanceCommand(99)[5] == 32)
    }

    @Test func matchesByNameOrService() {
        #expect(PitPatDriver.matches(name: "PitPat-S01", advertisedServices: []))
        #expect(PitPatDriver.matches(name: "", advertisedServices: [CBUUID(string: "FBA0")]))
        #expect(!PitPatDriver.matches(name: "Schwinn IC4", advertisedServices: [CBUUID(string: "1826")]))
    }
}

struct FTMSTests {
    @Test func parsesSpeedCadencePowerResistanceDistance() {
        // Flags: cadence (2), distance (4), resistance (5), power (6); bit 0 = 0 → speed present.
        let flags: UInt16 = 1 << 2 | 1 << 4 | 1 << 5 | 1 << 6
        let bytes: [UInt8] = [
            UInt8(flags & 0xff), UInt8(flags >> 8),
            0x10, 0x0B,          // speed 2832 → 28.32 km/h
            0xAA, 0x00,          // cadence 170 / 2 = 85
            0xE8, 0x03, 0x00,    // distance 1000 m
            0x0C, 0x00,          // resistance 12
            0xC8, 0x00,          // power 200 W
        ]
        let d = FTMSParser.indoorBikeData(Data(bytes))
        #expect(d == FTMSIndoorBikeData(speedKmh: 28.32, cadence: 85, distanceMeters: 1000, resistance: 12, power: 200))
    }

    @Test func moreDataFlagMeansNoSpeed() {
        let bytes: [UInt8] = [0x05, 0x00, 0xAA, 0x00]   // bits 0 + 2: no speed, cadence 85
        #expect(FTMSParser.indoorBikeData(Data(bytes)) == FTMSIndoorBikeData(cadence: 85))
    }

    @Test func truncatedPacketIsRejected() {
        #expect(FTMSParser.indoorBikeData(Data([0x44, 0x00, 0x10])) == nil)
    }

    @Test func parsesFeatures() {
        // machine: power measurement (bit 14); target: resistance (2) + power (3) + simulation (13)
        let machine: UInt32 = 1 << 14
        let target: UInt32 = 1 << 2 | 1 << 3 | 1 << 13
        var bytes: [UInt8] = []
        for v in [machine, target] { bytes += (0..<4).map { UInt8(truncatingIfNeeded: v >> (8 * $0)) } }
        #expect(FTMSParser.features(Data(bytes)) ==
                FTMSFeatures(powerMeasurement: true, resistanceTarget: true, powerTarget: true, simulation: true))
    }

    @Test func resistanceRangeMapsBothWays() {
        // 0x2AD6: min 1.0, max 100.0, step 1.0 (all ×0.1)
        let range = FTMSParser.resistanceRange(Data([0x0A, 0x00, 0xE8, 0x03, 0x0A, 0x00]))
        #expect(range == FTMSResistanceRange(min: 1, max: 100, step: 1))
        guard let range else { return }
        #expect(range.deviceValue(forAppLevel: 1, appMax: 32) == 1)
        #expect(range.deviceValue(forAppLevel: 32, appMax: 32) == 100)
        #expect(range.appLevel(forDeviceValue: 100, appMax: 32) == 32)
        #expect(range.appLevel(forDeviceValue: 1, appMax: 32) == 1)
        // Reported ×10 (some bikes): 500 → 50 → about the middle
        #expect(range.appLevel(forDeviceValue: 500, appMax: 32) == 16)
    }

    @Test func commands() {
        #expect(FTMSCommand.setTargetPower(250) == [0x05, 0xFA, 0x00])
        #expect(FTMSCommand.setResistance(12.4) == [0x04, 12])
        #expect(FTMSCommand.simulation(gradePercent: 2.5) == [0x11, 0x00, 0x00, 0xFA, 0x00, 0x28, 0x33])
        #expect(FTMSCommand.simulation(gradePercent: -1)[3...4] == [0x9C, 0xFF])
    }

    @Test func controlPointResponses() {
        #expect(FTMSParser.controlPointResponse(Data([0x80, 0x00, 0x01])) ==
                FTMSControlPointResponse(opcode: 0, result: .success))
        #expect(FTMSParser.controlPointResponse(Data([0x80, 0x04, 0x05]))?.result == .controlNotPermitted)
        #expect(FTMSParser.controlPointResponse(Data([0x81, 0x00, 0x01])) == nil)
    }

    @Test func driverOrderPrefersSpecificProtocols() {
        // PitPat bikes that also advertised FTMS must still get the PitPat driver.
        let both = [CBUUID(string: "FBA0"), CBUUID(string: "1826")]
        #expect(BikeDrivers.driver(name: "PitPat-S01", advertisedServices: both) == PitPatDriver.self)
        #expect(BikeDrivers.driver(name: "IC Bike", advertisedServices: [CBUUID(string: "1826")]) == FTMSDriver.self)
        #expect(BikeDrivers.driver(name: "Kopfhörer", advertisedServices: []) == nil)
    }
}

struct PowerEstimateTests {
    @Test func estimate() {
        #expect(BikeManager.estimatedWatts(level: 12, cadence: 85, factor: 0.16) == 163)
        #expect(BikeManager.estimatedWatts(level: 32, cadence: 0, factor: 0.16) == 0)
    }
}

/// iConsole+ consoles hang on the bridge's heart rate (Hero iConsole+0406, Wilfried iConsole+0169): once that was
/// seen, the bridge advertises without heart rate. Everyone else keeps exactly the old advertisement.
struct BridgeHeartRateTests {
    @Test func advertisementWithoutHeartRateOnlyWhenFlagged() {
        let ids = { (g: Bool, n: Bool, t: Bool) in
            FTMSPeripheralManager.advertisedServices(garmin: g, noHeartRate: n, treadmill: t).map(\.uuidString) }
        #expect(ids(false, false, false) == ["1826", "1818", "180D"])
        #expect(ids(false, false, true) == ["1826", "1818", "180D", "1814"])
        #expect(ids(false, true, false) == ["1826", "1818"])
        #expect(ids(true, false, false) == ["1818"])
    }
}
