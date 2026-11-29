// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import CoreBluetooth
import Foundation
import Testing
@testable import PitPatBridge

// Beta drivers: example packets built from the byte tables in docs/protocols/.

private func bytes(_ count: Int, _ set: [Int: UInt8]) -> Data {
    var b = [UInt8](repeating: 0, count: count)
    for (i, v) in set { b[i] = v }
    return Data(b)
}

struct SharedHelperTests {
    @Test func checksums() {
        #expect([0xF0, 0xB1, 0x01, 0x0A].withSum8 == [0xF0, 0xB1, 0x01, 0x0A, 0xAC])
        #expect([UInt8]([0x44, 0x05, 0x01, 0xF9]).xor8 == 0xB9)
    }

    @Test func levelMapping() {
        #expect(BikeLevels.device(1, lo: 1, hi: 15) == 1)
        #expect(BikeLevels.device(32, lo: 1, hi: 15) == 15)
        #expect(BikeLevels.device(32, lo: 0, hi: 23) == 23)
        #expect(BikeLevels.app(15, lo: 1, hi: 15) == 32)
        #expect(BikeLevels.app(1, lo: 1, hi: 15) == 1)
        #expect(BikeLevels.app(200, lo: 1, hi: 15) == 32)   // clamped, not read as ×10
    }
}

struct DomyosTests {
    @Test func resistanceCommandMatchesSpecExample() {
        #expect(DomyosDriver.resistanceCommand(5) ==
                [0xF0, 0xAD, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x05, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF,
                 0xFF, 0x00, 0x01, 0xFF, 0xFF, 0xFF, 0x92])
        #expect(DomyosDriver.resistanceCommand(99)[10] == 15)
    }

    @Test func initSequenceChecksums() {
        // Every init command ends in the sum of the bytes before it.
        for cmd in DomyosDriver.initCommands(startPressed: true) {
            #expect(Array(cmd.dropLast()).sum8 == cmd.last)
        }
        #expect(DomyosDriver.initCommands(startPressed: false).count == 10)
        #expect(DomyosDriver.initCommands(startPressed: true).count == 11)
    }

    private let packet = bytes(26, [0: 0xF0, 1: 0xBC, 6: 0x00, 7: 0xE6, 9: 80, 12: 0x00, 13: 0x0C, 14: 8])

    @Test func parsesTelemetry() {
        // 23.0 km/h, 80 rpm, 1.2 km, level 8 of 15 → app 17
        #expect(DomyosDriver.parse(packet) ==
                BikeReading(cadence: 80, watts: nil, speedKmh: 23, level: 17, distanceKm: 1.2))
        #expect(DomyosDriver.parse(Data([0xF0, 0xAC, 0x9C])) == nil)
    }

    @Test func reassemblesSplitPacket() {
        var pending = Data()
        #expect(DomyosDriver.reassemble(pending: &pending, packet.prefix(20)) == nil)
        #expect(DomyosDriver.reassemble(pending: &pending, packet.suffix(6)) == packet)
        #expect(pending.isEmpty)
        // F0 DB + 7 → 27 bytes: joined, but parse() drops it (not telemetry).
        let db = bytes(20, [0: 0xF0, 1: 0xDB])
        #expect(DomyosDriver.reassemble(pending: &pending, db) == nil)
        let joined = DomyosDriver.reassemble(pending: &pending, bytes(7, [:]))
        #expect(joined?.count == 27 && DomyosDriver.parse(joined!) == nil)
        // Wrong rest length: not joined, the new packet stands alone.
        _ = DomyosDriver.reassemble(pending: &pending, packet.prefix(20))
        #expect(DomyosDriver.reassemble(pending: &pending, Data([1, 2, 3])) == Data([1, 2, 3]))
    }

    @Test func matching() {
        #expect(DomyosDriver.matches(name: "Domyos-Bike-1234", advertisedServices: []))
        #expect(!DomyosDriver.matches(name: "Domyos-Bike-1234", advertisedServices: [FTMSDriver.service]))
        #expect(!DomyosDriver.matches(name: "DomyosBridge", advertisedServices: []))
        #expect(!DomyosDriver.matches(name: "Domyos-TC", advertisedServices: []))
    }
}

struct EchelonTests {
    @Test func commandsMatchSpecExamples() {
        #expect(EchelonDriver.pollCommand(1) == [0xF0, 0xA0, 0x01, 0x01, 0x92])
        #expect(EchelonDriver.resistanceCommand(10) == [0xF0, 0xB1, 0x01, 0x0A, 0xAC])
        #expect(EchelonDriver.resistanceCommand(40)[3] == 32)
    }

    @Test func parsesPackets() {
        #expect(EchelonDriver.parse(Data([0xF0, 0xD2, 0x01, 0x0C, 0xCF])) == .level(12))
        let metrics = bytes(13, [0: 0xF0, 1: 0xD1, 7: 0x01, 8: 0xF4, 10: 90])
        #expect(EchelonDriver.parse(metrics) == .metrics(cadence: 90, distanceKm: 5))
        #expect(EchelonDriver.parse(bytes(8, [0: 0xF0, 1: 0xE0])) == .locked)
        #expect(EchelonDriver.parse(Data([0xF0, 0xA5, 0x01, 0x0E, 0xA4])) == .unlocked)
    }

    @Test func matching() {
        #expect(EchelonDriver.matches(name: "ECH-SPORT-1", advertisedServices: []))
        #expect(!EchelonDriver.matches(name: "ECH-ROW-1", advertisedServices: []))
        #expect(!EchelonDriver.matches(name: "ECHO_BIKE_1", advertisedServices: []))
    }
}

struct SportstechTests {
    @Test func resistanceCommandMatchesSpecExample() {
        #expect(SportstechDriver.resistanceCommand(8) == [0xF2, 0xC3, 0x07, 0x04, 0x08, 0x00, 0x00, 0x00, 0xFF, 0xFF, 0xC6])
        #expect(SportstechDriver.resistanceCommand(30)[4] == 23)
    }

    @Test func parsesTelemetry() {
        let p = bytes(20, [9: 0x00, 10: 0xC8, 12: 0x01, 13: 0x0E, 17: 75])
        #expect(SportstechDriver.parse(p) == BikeReading(cadence: 75, watts: 200, speedKmh: 27, level: nil, distanceKm: nil))
        #expect(SportstechDriver.parse(bytes(20, [10: 0xC8]))?.watts == 0)   // no cadence → 0 W
        #expect(SportstechDriver.parse(bytes(19, [:])) == nil)
    }

    @Test func matching() {
        #expect(SportstechDriver.matches(name: "EW-BK-123", advertisedServices: []))
        #expect(SportstechDriver.matches(name: "AF7019E", advertisedServices: []))
        #expect(!SportstechDriver.matches(name: "EW-TM-1", advertisedServices: []))
    }
}

struct YesoulTests {
    @Test func parsesTelemetry() {
        let p = bytes(12, [2: 0x00, 3: 0x7B, 4: 15, 6: 80, 7: 0x00, 8: 0xFA])
        let r = YesoulDriver.parse(p)
        #expect(r?.watts == 250)
        #expect(r?.cadence == 80)
        #expect(r?.level == 32)
        #expect(r?.distanceKm == 1.23)
        #expect(abs((r?.speedKmh ?? 0) - 29.998) < 0.01)
        #expect(YesoulDriver.parse(bytes(11, [:])) == nil)
    }

    @Test func matching() {
        #expect(YesoulDriver.matches(name: "YESOUL", advertisedServices: []))
        #expect(YesoulDriver.matches(name: "YS_G1M_1234", advertisedServices: []))
        #expect(!YesoulDriver.matches(name: "YESOUL", advertisedServices: [FTMSDriver.service]))
        #expect(!YesoulDriver.matches(name: "YS_G1MPLUS1", advertisedServices: []))
    }
}

struct FitShowTests {
    @Test func resistanceCommandMatchesSpecExample() {
        #expect(FitShowDriver.resistanceCommand(1) == [0x02, 0x44, 0x05, 0x01, 0xF9, 0xB9, 0x03])
        #expect(FitShowDriver.resistanceCommand(24)[4] == 0x0E)
        #expect(FitShowDriver.resistanceCommand(30)[4] == 0x00)
    }

    @Test func initFramesAreConsistent() {
        // Every 02…03 frame carries the XOR of the bytes in between.
        for v in [FitShowDriver.Variant.virtufit, .h9110] {
            for f in FitShowDriver.initCommands(v) where f.first == 0x02 {
                #expect(Array(f.dropFirst().dropLast(2)).xor8 == f[f.count - 2])
            }
        }
    }

    @Test func parsesTelemetry() {
        let p = bytes(15, [5: 12, 6: 70, 9: 0xD0, 10: 0x07])   // 2000 ÷ 10 = 200 W
        #expect(FitShowDriver.parse(p, variant: .merach) ==
                BikeReading(cadence: 70, watts: 200, speedKmh: nil, level: 16, distanceKm: nil))
        #expect(FitShowDriver.parse(bytes(13, [:]), variant: .merach) == nil)
    }

    @Test func genericFSBike() {
        #expect(FitShowDriver.variant(name: "FS-A1B2C3") == .generic)
        // Snode-style FS- with FTMS only → FTMS driver.
        #expect(!FitShowDriver.matches(name: "FS-A1B2C3", advertisedServices: [FTMSDriver.service]))
        #expect(FitShowDriver.parse(bytes(14, [6: 0x0E, 7: 0x01, 8: 72]), variant: .generic) ==
                BikeReading(cadence: 72, watts: nil, speedKmh: 27, level: nil, distanceKm: nil))
        #expect(FitShowDriver.looksLikeBikeAnswer(bytes(15, [0: 0x02, 1: 0x42])))
        #expect(!FitShowDriver.looksLikeBikeAnswer(bytes(15, [0: 0x02, 1: 0x51])))   // treadmill
        #expect(!FitShowDriver.looksLikeBikeAnswer(bytes(8, [:])))
        for f in FitShowDriver.initCommands(.generic) {
            #expect(Array(f.dropFirst().dropLast(2)).xor8 == f[f.count - 2])
        }
    }

    @Test func variants() {
        #expect(FitShowDriver.variant(name: "MRK-S01") == .merach)
        #expect(FitShowDriver.variant(name: "MRK-S26S-1") == nil)
        #expect(FitShowDriver.variant(name: "X100-AB") == .virtufit)
        #expect(FitShowDriver.variant(name: "H9110 OSAKA") == .h9110)
        #expect(!FitShowDriver.matches(name: "MRK-S01", advertisedServices: [FTMSDriver.service]))
        #expect(FitShowDriver.matches(name: "MRK-S01", advertisedServices: [FTMSDriver.service, CBUUID(string: "FFF0")]))
    }
}

struct Schwinn170Tests {
    @Test func cadenceFromCrankCounterAndPowerPacket() {
        var s = Schwinn170Driver.State()
        let t0 = Date(timeIntervalSince1970: 0)
        #expect(Schwinn170Driver.apply(bytes(20, [18: 9]), to: &s, now: t0) == nil)
        _ = Schwinn170Driver.apply(bytes(17, [4: 0xFF, 5: 0xFF]), to: &s, now: t0)
        // 2 revolutions (wrapping 0xFFFF → 0x0001) in 1.5 s → 80 rpm
        _ = Schwinn170Driver.apply(bytes(17, [4: 0x01, 5: 0x00]), to: &s, now: t0.addingTimeInterval(1.5))
        #expect(s.cadence == 80)
        let power = bytes(14, [3: 0x10, 4: 0x0B, 6: 0x50, 7: 0x46])   // 28.32 km/h, 18000 ÷ 100 = 180 W
        #expect(Schwinn170Driver.apply(power, to: &s, now: t0) ==
                BikeReading(cadence: 80, watts: 180, speedKmh: 28.32, level: 9, distanceKm: nil))
    }

    /// Tester's Schwinn 170 (Build 7 feedback): only 17 B packets arrive. They alone must
    /// give cadence and a reading (watts estimated by the manager, speed from cadence).
    @Test func onlyCrankPacketsStillMoveTheNumbers() {
        var s = Schwinn170Driver.State()
        let t0 = Date(timeIntervalSince1970: 0)
        let real: [UInt8] = [0x11, 0x20, 0x00, 0x40, 0x2D, 0x00, 0x00, 0x2B, 0xC0, 0xC3, 0x0A, 0x64, 0x73, 0x00, 0x00, 0x00, 0x04]
        #expect(Schwinn170Driver.apply(Data(real), to: &s, now: t0) ==
                BikeReading(cadence: 0, watts: nil, speedKmh: 0, level: nil, distanceKm: nil))
        // One packet per second, 1.25 revolutions each = 75 rpm, steady despite whole-rev steps.
        var next = real
        for i in 1...4 {
            let revs = 0x2D40 + i * 320   // 1.25 rev = 320/256
            next[3] = UInt8(revs & 0xFF); next[4] = UInt8(revs >> 8 & 0xFF)
            let r = Schwinn170Driver.apply(Data(next), to: &s, now: t0.addingTimeInterval(Double(i)))
            #expect(r?.cadence == 75)
            #expect(r?.watts == nil)
            #expect(r?.speedKmh == BikeLevels.speed(cadence: 75))
        }
    }

    @Test func matching() {
        #expect(Schwinn170Driver.matches(name: "SCHWINN 170/270", advertisedServices: []))
        #expect(!Schwinn170Driver.matches(name: "IC Bike", advertisedServices: []))
    }
}

struct LifespanTests {
    @Test func answersBuildAReading() {
        var s = LifespanDriver.State()
        #expect(LifespanDriver.apply(Data([0xA1, 0x91, 4, 0, 0]), query: 0x91, to: &s) == nil)
        #expect(LifespanDriver.apply(Data([0xA1, 0x82, 25, 50, 0]), query: 0x82, to: &s) == nil)
        #expect(LifespanDriver.apply(Data([0xA1, 0x85, 0x00, 0x0F, 0]), query: 0x85, to: &s) == nil)
        _ = LifespanDriver.apply(Data([0xA1, 0x8A, 0, 60, 0]), query: 0x8A, to: &s)
        let r = LifespanDriver.apply(Data([0xA1, 0x84, 0x00, 0x32, 0]), query: 0x84, to: &s)
        // 50 × 4 × 60/60 = 200 W
        #expect(r == BikeReading(cadence: 60, watts: 200, speedKmh: 25.5, level: 4, distanceKm: 1.5))
    }

    @Test func checksLengthAndMirroredQuestion() {
        var s = LifespanDriver.State()
        #expect(LifespanDriver.apply(Data([0xA1, 0x91, 7]), query: 0x91, to: &s) == nil)
        #expect(s.level == 7)   // 3-byte status is enough
        #expect(LifespanDriver.apply(Data([0xA1, 0x84, 0, 60, 0]), query: 0x8A, to: &s) == nil)
        #expect(s.cadence == 0)   // answer to another question
    }

    @Test func wattsFormula() {
        #expect(LifespanDriver.watts(raw: 50, level: 4, cadence: 0) == 0)
        #expect(LifespanDriver.watts(raw: 120, level: 0, cadence: 60) == 120)
    }
}

struct KeepTests {
    @Test func crcIsCCITTZeroInit() {
        // CRC-16/XMODEM check value.
        #expect(KeepDriver.crc16(Array("123456789".utf8)) == 0x31C3)
    }

    @Test func varints() {
        #expect(KeepDriver.varint(300) == [0xAC, 0x02])
        #expect(KeepDriver.fields([0x08, 0x01, 0x30, 0x55, 0x38, 0xAC, 0x02]) == [1: 1, 6: 85, 7: 300])
        #expect(KeepDriver.fields([0x08, 0x01, 0x0A, 0x00]) == nil)   // wire type 2
        #expect(KeepDriver.resistancePayload(5).suffix(4) == [0xFF, 0x20, 0x88, 0x27])   // 5000
    }

    @Test func frameRoundTrip() {
        let f = KeepDriver.frame(payload: KeepDriver.metricsQuery, seq: 0x00A0, session: 0x01020304)
        #expect(Array(f.prefix(6)) == [0xA5, 0xA5, 0xA0, 0x00, 19, 0x00])
        #expect(Array(f[6..<12]) == [0x32, 0x16, 0xEF, 0x23, 0x55, 0x01])
        var buffer = Data([0x00]) + Data(f.prefix(10))   // garbage + first half
        #expect(KeepDriver.extractFrames(&buffer).isEmpty)
        buffer.append(contentsOf: f.dropFirst(10))
        #expect(KeepDriver.extractFrames(&buffer) == [Data(f[6..<f.count - 2])])
        #expect(buffer.isEmpty)
    }

    @Test func parsesNewMetrics() {
        let body: [UInt8] = [0xEF, 0x23, 0x32, 0x16, 0x55, 0x45, 0, 0, 0, 0, 0, 0]
            + KeepDriver.metricsQuery + [0xFF]
            + [0x08, 0x01, 0x28, 0x0A, 0x30, 0x55, 0x38, 0xAC, 0x02]   // stamp 1, level 10, 85 rpm, 300 W
        #expect(KeepDriver.parseNew(body: Data(body)) ==
                .metrics(BikeReading(cadence: 85, watts: 300, speedKmh: nil, level: 9, distanceKm: nil)))
        // Wire type 2 anywhere → whole packet invalid.
        #expect(KeepDriver.parseNew(body: Data(body + [0x12, 0x01, 0x00])) == nil)
        // Level response: field 1 = level directly.
        let level: [UInt8] = [0xEF, 0x23, 0x32, 0x16, 0x55, 0x01, 0, 0, 0, 0, 0, 0,
                              0x02, 0xB5, 0x31, 0x30, 0x36, 0x2F, 0x34, 0xFF, 0x08, 36]
        #expect(KeepDriver.parseNew(body: Data(level)) == .level(32))
    }

    @Test func authAndDeviceIDPayloads() {
        #expect(KeepDriver.authPayload.count == 12 + 24 + 2 + 16)
        #expect(KeepDriver.authPayload.suffix(16) == Array("fd2e501e6e5dd620".utf8)[...])
        #expect(KeepDriver.deviceIDPayload.prefix(7) == [0x01, 0xB3, 0x31, 0x2F, 0x31, 0xFF, 0x61])
        #expect(KeepDriver.deviceIDPayload.last == 0x00)
    }

    @Test func parsesOldTelemetry() {
        let p = bytes(20, [14: 36, 16: 90, 17: 0x01, 18: 0x2C])
        #expect(KeepDriver.parseOld(p) == BikeReading(cadence: 90, watts: 300, speedKmh: nil, level: 32, distanceKm: nil))
    }
}

struct FTMSQuirkTests {
    @Test func byName() {
        let domyos = FTMSQuirks(name: "DOMYOS-BIKING-1")
        #expect(domyos.forceResistanceLevel && domyos.minResistanceInterval == 1.5 && domyos.controlRetryDelay == 3)
        #expect(domyos.deviceRange == FTMSResistanceRange(min: 1, max: 32, step: 1))
        let renpho = FTMSQuirks(name: "RQ123")
        #expect(renpho.levelScale == 2 && renpho.forcePowerTarget && renpho.resendEveryTick && renpho.wakeWithSimulation)
        #expect(FTMSQuirks(name: "R-Q-BIKE1").levelScale == 2)
        #expect(FTMSQuirks(name: "TF-1234").readOnly)
        #expect(!FTMSQuirks(name: "TF-T100").readOnly)
        #expect(FTMSQuirks(name: "IC Bike").readOnly)
        #expect(FTMSQuirks(name: "C7-12345678901234").readOnly == false)   // 17 characters
        #expect(FTMSQuirks(name: "JFBK5.0-1").twoByteResistance)
        #expect(FTMSQuirks(name: "D500V2").stopBeforeStart)
        #expect(FTMSQuirks(name: "Some FTMS Bike") == FTMSQuirks())
    }

    @Test func renphoHalfLevels() {
        // Reported 40 half levels = level 20 of 80; app 32 → level 80 → sent as 160.
        let q = FTMSQuirks(name: "RQ123")
        let range = q.deviceRange!
        #expect(range.appLevel(forDeviceValue: 160 / q.levelScale, appMax: 32) == 32)
        #expect(FTMSCommand.setResistance(range.deviceValue(forAppLevel: 32, appMax: 32) * q.levelScale) == [0x04, 160])
    }

    @Test func twoByteAndStopCommands() {
        #expect(FTMSCommand.setResistance16(12) == [0x04, 0x78, 0x00])
        #expect(FTMSCommand.stop == [0x08, 0x01])
        #expect(FTMSCommand.simulation(gradePercent: 2.43) == [0x11, 0x00, 0x00, 0xF3, 0x00, 0x28, 0x33])
    }
}

struct DriverRegistryTests {
    @Test func everyBetaDriverIsReachableAndBeforeFTMS() {
        let cases: [(String, [CBUUID], BikeDriver.Type)] = [
            ("Domyos-Bike-1", [], DomyosDriver.self),
            ("Domyos-Bike-1", [FTMSDriver.service], FTMSDriver.self),
            ("ECH-SPORT-1", [FTMSDriver.service], EchelonDriver.self),
            ("EW-BK-1", [], SportstechDriver.self),
            ("YESOUL-S3", [], YesoulDriver.self),
            ("MRK-S01", [CBUUID(string: "FFF0")], FitShowDriver.self),
            ("SCHWINN 170/270", [], Schwinn170Driver.self),
            ("LIFESPAN-BIKE", [], LifespanDriver.self),
            ("KEEP_BIKE_1", [], KeepDriver.self),
            ("RQ123", [FTMSDriver.service], FTMSDriver.self),
        ]
        for (name, services, expected) in cases {
            #expect(BikeDrivers.driver(name: name, advertisedServices: services) == expected, "\(name)")
        }
        // FTMS after every specific protocol; only bare power meters and cadence sensors follow.
        #expect(BikeDrivers.all.suffix(3).map { $0.displayName } ==
                [FTMSDriver.displayName, CyclingPowerDriver.displayName, CadenceSensorDriver.displayName])
        // Everything except the hardware-verified PitPat and standard FTMS drivers is beta.
        #expect(BikeDrivers.all.filter { !$0.isBeta }.map { $0.displayName } == [PitPatDriver.displayName, FTMSDriver.displayName])
    }

    @Test func unknownFitnessDevices() {
        #expect(BikeManager.looksLikeFitnessEquipment(name: "", services: [CBUUID(string: "1818")]))
        #expect(BikeManager.looksLikeFitnessEquipment(name: "Nautilus B618", services: []))
        #expect(BikeManager.looksLikeFitnessEquipment(name: "Spin Bike X", services: []))
        #expect(!BikeManager.looksLikeFitnessEquipment(name: "AirPods", services: [CBUUID(string: "180F")]))
    }
}
