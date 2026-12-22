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
                BikeReading(cadence: 80, watts: nil, speedKmh: 23, level: 17, distanceKm: nil))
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
        // Michael G's report 21.12.: same bike, shortened name, with and without the advertised service.
        #expect(DomyosDriver.matches(name: "Domyos-Bik", advertisedServices: []))
        #expect(DomyosDriver.matches(name: "Domyos-Bik", advertisedServices: [CBUUID(string: "49530001-FE7D-4AE5-8FA9-9FAFD205E455")]))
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
        #expect(r?.distanceKm == nil)   // QZ integrates speed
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
    /// Workout packet: cranks in 1/256 rev, bike clock in 1/1024 s, level.
    private func workout(revs256: Int, ticks: Int, level: UInt8) -> Data {
        Data([0x11, 0x20, 0x00, UInt8(revs256 & 0xFF), UInt8(revs256 >> 8 & 0xFF), UInt8(revs256 >> 16 & 0xFF), 0x00,
              0xA0, UInt8(ticks & 0xFF), UInt8(ticks >> 8 & 0xFF), 0xB0, 0x3E, 0x81, 0x05, 0x00, 0x00, level])
    }

    /// Schwinn tester (Build 9): console at level 11, app showed 12 and a stale level from a 20 B packet.
    @Test func testerPacketsGiveLevelFromWorkoutPacket() {
        var s = Schwinn170Driver.State()
        let hex = ["11 20 00 20 8a 01 00 a0 54 76 b0 3e 81 05 00 00 0b",
                   "11 20 00 40 8a 01 00 78 bf 76 c8 b4 81 05 00 00 0b"]
        for (i, h) in hex.enumerated() {
            let d = Data(h.split(separator: " ").map { UInt8($0, radix: 16)! })
            #expect(Schwinn170Driver.apply(d, to: &s, now: Date(timeIntervalSince1970: Double(i) / 10))?.level == 11)
        }
        // 20 B packets no longer set the level.
        var hr = [UInt8](repeating: 0, count: 20); hr[18] = 12
        #expect(Schwinn170Driver.apply(Data(hr), to: &s, now: Date(timeIntervalSince1970: 1)) == nil)
        #expect(s.level == 11)
    }

    /// 1/8 rev every 0.125 s bike time = 60 rpm, even if the phone gets the packets in bursts.
    @Test func cadenceFromBikeClock() {
        var s = Schwinn170Driver.State()
        var r: BikeReading?
        for i in 0...12 {
            let burst = Date(timeIntervalSince1970: Double(i / 4))   // 4 packets arrive at once
            r = Schwinn170Driver.apply(workout(revs256: 0xFFE0 + i * 32, ticks: (0xFFC0 + i * 128) % 65536, level: 7),
                                       to: &s, now: burst)
        }
        #expect(r?.cadence == 60)
        #expect(r?.speedKmh == BikeLevels.speed(cadence: 60))
        #expect(r?.watts == nil)
    }

    @Test func motionPacketGivesSpeedPowerDistance() {
        var s = Schwinn170Driver.State()
        let t0 = Date(timeIntervalSince1970: 0)
        for i in 0...8 { _ = Schwinn170Driver.apply(workout(revs256: i * 32, ticks: i * 128, level: 11), to: &s, now: t0) }
        // 16.50 mph, 136.00 W, energy 7, 1.25 mi
        let motion = Data([0x01, 0x00, 0x61, 0x72, 0x06, 0x60, 0x20, 0x35, 0x3D, 0x07, 0x00, 0x3E, 0x7D, 0x00])
        let r = Schwinn170Driver.apply(motion, to: &s, now: t0)
        #expect(r?.watts == 136)
        #expect(abs((r?.speedKmh ?? 0) - 26.554) < 0.01)
        #expect(abs((r?.distanceKm ?? 0) - 2.0117) < 0.001)
        #expect(r?.level == 11)
    }

    @Test func stopsWhenWorkoutPacketsStop() {
        var s = Schwinn170Driver.State()
        let t0 = Date(timeIntervalSince1970: 0)
        for i in 0...8 { _ = Schwinn170Driver.apply(workout(revs256: i * 32, ticks: i * 128, level: 5), to: &s, now: t0) }
        #expect(s.cadence == 60)
        #expect(Schwinn170Driver.idle(&s, now: t0.addingTimeInterval(1)) == nil)
        let stopped = Schwinn170Driver.idle(&s, now: t0.addingTimeInterval(3))
        #expect(stopped?.cadence == 0)
        #expect(stopped?.speedKmh == 0)
        #expect(Schwinn170Driver.idle(&s, now: t0.addingTimeInterval(4)) == nil)
    }

    @Test func matching() {
        #expect(Schwinn170Driver.matches(name: "SCHWINN 170/270", advertisedServices: []))
        #expect(!Schwinn170Driver.matches(name: "IC Bike", advertisedServices: []))
    }
}

struct DistanceIntegrationTests {
    @Test func integratesSpeedAndCapsGaps() {
        let t0 = Date(timeIntervalSince1970: 0)
        #expect(BikeManager.distanceStep(speedKmh: 36, since: nil, now: t0) == 0)
        #expect(abs(BikeManager.distanceStep(speedKmh: 36, since: t0, now: t0.addingTimeInterval(1)) - 0.01) < 1e-9)
        #expect(abs(BikeManager.distanceStep(speedKmh: 36, since: t0, now: t0.addingTimeInterval(30)) - 0.02) < 1e-9)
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
    /// Dennis, Schwinn IC3.5 (20.12.2026, Build 38): every packet says level 100 on a 0–100 range. Adopting it as "rider turned the knob" sent `04 64` (max) 3 s after each change.
    /// Build 39 (22.12.2026): `04 1a` still ended at 100. The range is in 0.1 units, so 26 goes out as sint16 260.
    @Test func schwinnIC35LevelFieldIsIgnored() {
        let packet = Data([0x74, 0x0b, 0x00, 0x00, 0x00, 0x00, 0xc2, 0x01, 0x00, 0x64, 0x00, 0x00, 0x00, 0x07, 0x00,
                           0xa5, 0x00, 0x00, 0x00, 0x4a, 0x00])
        #expect(FTMSParser.indoorBikeData(packet)?.resistance == 100)
        let range = FTMSParser.resistanceRange(Data([0x00, 0x00, 0xe8, 0x03, 0x0a, 0x00]))
        #expect(range?.appLevel(forDeviceValue: 100, appMax: BikeManager.maxResistance) == 32)
        #expect(FTMSQuirks(name: "IC3.5_21_B650").ignoresReportedLevel)
        #expect(FTMSQuirks(name: "IC3.5_21_B650").twoByteResistance)
        #expect(!FTMSQuirks(name: "IC Bike").twoByteResistance)
        #expect(FTMSCommand.setResistance16(26) == [0x04, 0x04, 0x01])
        #expect(!FTMSQuirks(name: "IC Bike").ignoresReportedLevel)
        #expect(!FTMSQuirks(name: "iConsole+0406").ignoresReportedLevel)
        #expect(!FTMSQuirks(name: "").ignoresReportedLevel)
    }

    /// Michael, Finnlo "TC174" (21.12.2026, Build 38): range `0a 00 a0 00 0a 00` = 1–16 in 0.1 units. Raw sends made app
    /// level ≤ 18 (`04 09`, below its minimum 1.0) do nothing and ≥ 19 (`04 0a`… = 1.0–1.6) almost no resistance.
    @Test func finnloTC174SendsLevelTimes10() throws {
        let range = try #require(FTMSParser.resistanceRange(Data([0x0a, 0x00, 0xa0, 0x00, 0x0a, 0x00])))
        #expect(range == FTMSResistanceRange(min: 1, max: 16, step: 1))
        #expect(range.deviceValue(forAppLevel: 18, appMax: BikeManager.maxResistance) == 9)
        #expect(range.deviceValue(forAppLevel: 19, appMax: BikeManager.maxResistance) == 10)
        let q = FTMSQuirks(name: "TC174")
        #expect(q.sendLevelTimes10 && q.forceResistanceLevel && q.deviceRange == nil)
        #expect(FTMSCommand.setResistance(range.deviceValue(forAppLevel: 1, appMax: BikeManager.maxResistance) * 10) == [0x04, 0x0a])
        #expect(FTMSCommand.setResistance(range.deviceValue(forAppLevel: 32, appMax: BikeManager.maxResistance) * 10) == [0x04, 0xa0])
        #expect(!FTMSQuirks(name: "Generic").sendLevelTimes10)
        #expect(!FTMSQuirks(name: "iConsole+0406").sendLevelTimes10)
    }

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
        // QZ resistance_lvl_mode models: level command and their max level.
        let s28 = FTMSQuirks(name: "MRK-S28-1234")
        #expect(s28.forceResistanceLevel && s28.twoByteResistance)
        let sl010 = FTMSQuirks(name: "SL010-ABC")
        #expect(sl010.forceResistanceLevel && sl010.sendLevelTimes10 && sl010.deviceRange?.max == 25)
        #expect(FTMSQuirks(name: "ICONSOLE+ 1").deviceRange?.max == 24)
        #expect(FTMSQuirks(name: "S18").deviceRange?.max == 24)
        #expect(FTMSQuirks(name: "S180").deviceRange == nil)
        #expect(FTMSQuirks(name: "YPBM123456").forceResistanceLevel)
        #expect(!FTMSQuirks(name: "SOME BIKE").forceResistanceLevel)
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
        // Everything except the hardware-verified drivers is beta: PitPat, standard FTMS, Schwinn 170/270 (30.11.2026),
        // iConsole+ (two testers), Skandika and Horizon GR7 (13.12.2026).
        #expect(Set(BikeDrivers.all.filter { !$0.isBeta }.map { $0.displayName }) ==
                [PitPatDriver.displayName, FTMSDriver.displayName, Schwinn170Driver.displayName,
                 ToorxDriver.displayName, SkandikaDriver.displayName, HorizonGR7Driver.displayName])
    }

    @Test func unknownFitnessDevices() {
        #expect(BikeManager.looksLikeFitnessEquipment(name: "", services: [CBUUID(string: "1818")]))
        #expect(BikeManager.looksLikeFitnessEquipment(name: "Nautilus B618", services: []))
        #expect(BikeManager.looksLikeFitnessEquipment(name: "Spin Bike X", services: []))
        #expect(!BikeManager.looksLikeFitnessEquipment(name: "AirPods", services: [CBUUID(string: "180F")]))
    }
}

struct UnitsChoiceTests {
    @Test func settingOverridesRegion() {
        let us = Locale(identifier: "en_US"), de = Locale(identifier: "de_DE")
        #expect(Units.isImperial(.auto, locale: us))
        #expect(!Units.isImperial(.auto, locale: de))
        #expect(!Units.isImperial(.metric, locale: us))
        #expect(Units.isImperial(.imperial, locale: de))
    }
}

struct HeartZonesTests {
    @Test func zonesFromLimits() {
        let l = HeartZones.limits(maxHR: 190)
        #expect(l == [114, 133, 152, 171])
        #expect(HeartZones.zone(0, limits: l) == 0)
        #expect(HeartZones.zone(113, limits: l) == 1)
        #expect(HeartZones.zone(114, limits: l) == 2)
        #expect(HeartZones.zone(152, limits: l) == 4)
        #expect(HeartZones.zone(200, limits: l) == 5)
    }

    /// The watch only adopts sane limits from the iPhone.
    @Test func validation() {
        #expect(HeartZones.valid([110, 130, 150, 170]) != nil)
        #expect(HeartZones.valid([110, 130, 130, 170]) == nil)
        #expect(HeartZones.valid([110, 130, 150]) == nil)
        #expect(HeartZones.valid([20, 130, 150, 170]) == nil)
    }
}

struct EchelonWattTableTests {
    /// Values straight from QZ's measured table, plus its interpolation.
    @Test func matchesQZ() {
        #expect(EchelonDriver.watts(level: 16, cadence: 80) == 93)
        #expect(EchelonDriver.watts(level: 16, cadence: 85) == 104)
        #expect(EchelonDriver.watts(level: 32, cadence: 120) == 750)
        #expect(EchelonDriver.watts(level: 5, cadence: 0) == 0)
        #expect(EchelonDriver.watts(level: 99, cadence: 100) == 625)
    }
}

struct SkandikaX2000Tests {
    @Test func variantByName() {
        #expect(SkandikaDriver.isX2000(name: "HT211212095"))     // 11 characters
        #expect(!SkandikaDriver.isX2000(name: "HT2112120951"))   // 12: delightech, standard packets
        #expect(!SkandikaDriver.isX2000(name: "BFCP1234"))
    }

    /// X-2000 uses types 20/30 for speed/cadence and 6-byte level packets (QZ).
    @Test func x2000Packets() {
        var s = SkandikaDriver.State()
        var speed = [UInt8](repeating: 0, count: 12); speed[1] = 0x20; speed[2] = 0x02; speed[3] = 0x45; speed[10] = 0x50
        #expect(SkandikaDriver.apply(Data(speed), to: &s, x2000: true))
        #expect(abs(s.speedKmh - 24.5) < 0.001 && s.watts == 50)
        var cad = speed; cad[1] = 0x30; cad[2] = 0x00; cad[3] = 0x80
        _ = SkandikaDriver.apply(Data(cad), to: &s, x2000: true)
        #expect(s.cadence == 80)
        #expect(!SkandikaDriver.apply(Data([0x00, 0x00, 7, 0, 0, 0]), to: &s, x2000: true))
        #expect(s.level == 7)
        // Standard bikes ignore X-2000 types.
        var std = SkandikaDriver.State()
        _ = SkandikaDriver.apply(Data(cad), to: &std)
        #expect(std.cadence == 0)
    }
}

struct NPECableBikeTests {
    @Test func bikeNamesAndUARTLevel() {
        #expect(NPECableDriver.matches(name: "BIKE 2", advertisedServices: []))
        #expect(!NPECableDriver.matches(name: "BIKE-123", advertisedServices: []))
        var p = [UInt8](repeating: 0, count: 20); p[0] = 0xFF; p[1] = 0x1F; p[15] = 32
        #expect(NPECableDriver.level(fromUART: Data(p)) == 32)
        p[1] = 0x1E
        #expect(NPECableDriver.level(fromUART: Data(p)) == nil)
    }

    /// Real packets from a Skandika Morpheus HT221209158: 11 characters, but standard types 00/10 (10.12.).
    @Test func skandikaMorpheusVariantFromPackets() {
        let cadence = Data([0x20, 0x10, 0x00, 0x56, 0x00, 0x70, 0x00, 0x12, 0x00, 0x01, 0x15, 0x1E])
        let speed = Data([0x20, 0x00, 0x02, 0x09, 0x00, 0x70, 0x00, 0x12, 0x00, 0x01, 0x15, 0xC3])
        #expect(SkandikaDriver.isX2000(name: "HT221209158"))
        #expect(SkandikaDriver.variantIsX2000(cadence) == false)
        var s = SkandikaDriver.State()
        _ = SkandikaDriver.apply(cadence, to: &s)
        _ = SkandikaDriver.apply(speed, to: &s)
        #expect(s.cadence == 56 && abs(s.speedKmh - 20.9) < 0.001 && s.watts == 115)
    }

    /// "BIKE 1" (Life Fitness IC5, 10.12.): the wake-up frames are well-formed ICG frames, and the names route here.
    @Test func splitFtmsPacketsKeepPowerAndLevel() {
        // Dietmar's Horizon GR7 (11.12.2026, build 20): power and level only in the 17-byte packet.
        func d(_ h: String) -> Data { Data(h.split(separator: " ").map { UInt8($0, radix: 16)! }) }
        let full = FTMSParser.indoorBikeData(d("fd 08 58 00 5d 00 aa 08 00 02 00 0c 00 0c 00 e1 01"))!
        let speedOnly = FTMSParser.indoorBikeData(d("00 01 e7 04 23 00 2e 00 00 00"))!
        #expect(speedOnly.power == nil)
        let held = speedOnly.held(from: full)
        #expect(held.power == 12 && held.resistance == 2 && held.cadence == 44)
        #expect(abs((held.speedKmh ?? 0) - 12.55) < 0.01)
    }

    @Test func ic5WakeUpAndNames() {
        #expect(NPECableDriver.ic5Init[0] == FlywheelDriver.frame(id: 0x05, data: Array("Unknown Device".utf8)))
        #expect(NPECableDriver.ic5Init[1] == FlywheelDriver.frame(id: 0x02, data: [0x00, 0x2A, 0x5B, 0x02, 0x00, 0xE2, 0xB8, 0x01, 0x4A, 0x4A]))
        #expect(NPECableDriver.matches(name: "BIKE 1", advertisedServices: []))
        #expect(NPECableDriver.isICGName("BIKE 1") && !NPECableDriver.isICGName(">CABLE1"))
    }
}

