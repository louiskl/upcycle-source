// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import CoreBluetooth
import Foundation
import Testing
@testable import PitPatBridge

// Second batch of beta drivers: example packets from docs/protocols/ (round 2 specs).

private func bytes(_ count: Int, _ set: [Int: UInt8]) -> Data {
    var b = [UInt8](repeating: 0, count: count)
    for (i, v) in set { b[i] = v }
    return Data(b)
}

private func sumOK(_ cmd: [UInt8]) -> Bool { Array(cmd.dropLast()).sum8 == cmd.last }

struct CyclingSensorTests {
    @Test func parsesCPSWithCrankData() {
        // flags: crank (bit 5); power 250 W; crank revs 0x0102, time 0x0400
        let d = Data([0x20, 0x00, 0xFA, 0x00, 0x02, 0x01, 0x00, 0x04])
        #expect(CyclingParser.power(d) == CPSMeasurement(power: 250, wheel: nil,
                                                         crank: RevolutionData(revolutions: 0x0102, eventTime: 0x0400)))
    }

    @Test func parsesCPSSkippingOptionalFields() {
        // flags: balance (0) + torque (2) + wheel (4); power -5 W
        let d = Data([0x15, 0x00, 0xFB, 0xFF, 0x32, 0x10, 0x00, 0x0A, 0x00, 0x00, 0x00, 0x00, 0x08])
        #expect(CyclingParser.power(d) == CPSMeasurement(power: -5, wheel: RevolutionData(revolutions: 10, eventTime: 0x0800), crank: nil))
        #expect(CyclingParser.power(Data([0x20, 0x00, 0xFA, 0x00, 0x02])) == nil)   // truncated
    }

    @Test func parsesCSC() {
        let both = Data([0x03, 1, 0, 0, 0, 0x00, 0x04, 0x05, 0x00, 0x00, 0x08])
        #expect(CyclingParser.speedCadence(both) == CSCMeasurement(wheel: RevolutionData(revolutions: 1, eventTime: 0x0400),
                                                                   crank: RevolutionData(revolutions: 5, eventTime: 0x0800)))
        #expect(CyclingParser.speedCadence(Data([0x00])) == nil)
        #expect(CyclingParser.speedCadence(Data([0x02, 0x05, 0x00])) == nil)
    }

    @Test func cadenceWrapsAndExpires() {
        var t = CadenceTracker()
        let now = Date(timeIntervalSince1970: 0)
        t.update(RevolutionData(revolutions: 0xFFFF, eventTime: 0xFC00), ticksPerSecond: 1024, now: now)
        // +2 revolutions in 1.5 s (time wraps) → 80 rpm
        t.update(RevolutionData(revolutions: 0x0001, eventTime: 0x0200), ticksPerSecond: 1024, now: now.addingTimeInterval(1.5))
        #expect(t.rpm == 80)
        t.expire(now: now.addingTimeInterval(4))
        #expect(t.rpm == 0)
    }

    @Test func matching() {
        #expect(CyclingPowerDriver.matches(name: "Assioma", advertisedServices: [CBUUID(string: "1818")]))
        #expect(CadenceSensorDriver.matches(name: "", advertisedServices: [CBUUID(string: "1816")]))
        #expect(NPECableDriver.matches(name: ">CABLE 1", advertisedServices: []))
        #expect(NPECableDriver.matches(name: "MD12345", advertisedServices: []))
    }
}

struct SmartTrainerTests {
    @Test func technogymCommands() {
        #expect(TechnogymDriver.powerCommand(200) == [0xF8, 0x01, 0xC8, 0x00, 0xE4, 0x02, 0x18, 0x01, 0x03, 0x19, 0x00])
        #expect(TechnogymDriver.resistanceCommand(30)[0...3] == [0xF9, 0x01, 10, 0])
    }

    @Test func cycleOpsCommands() {
        #expect(CycleOpsDriver.ergCommand(250) == [0x00, 0x10, 0x01, 0xFA, 0x00, 0, 0, 0, 0, 0])
        #expect(CycleOpsDriver.watts(forLevel100: 50) == 150)   // grade 5 % → 100 + 50
        #expect(CycleOpsDriver.matches(name: "MAGNUS 1", advertisedServices: []))
        #expect(!CycleOpsDriver.matches(name: "MAGNUS 1", advertisedServices: [FTMSDriver.service]))
    }

    @Test func bkoolPages() {
        #expect(BkoolDriver.powerPage(200) == [0x31, 0x25, 0xFF, 0xFF, 0xFF, 0xFF, 0x20, 0x03])   // 800 quarter-watts
        #expect(BkoolDriver.gradePage(0) == [0x33, 0x25, 0xFF, 0xFF, 0xFF, 0x20, 0x4E, 0xA0])     // 20000
        #expect(BkoolDriver.vendorCadence(Data([0, 0, 0x34, 0x0C, 0])) == 86)                     // 3124 / 36, integer
        #expect(BkoolDriver.vendorCadence(Data([0, 0, 0xFF, 0xFF, 0])) == nil)
        #expect(BkoolDriver.initPages(fitnessBike: true).count == 7)
    }

    @Test func kettlerPowerCommand() {
        #expect(KettlerC12Driver.powerCommand(300, seq: 4) == [0x81, 0x04, 0x00, 0x06, 0x84, 0x12, 0x01, 0x0C, 0xFA, 0x00])
    }
}

struct SoleTests {
    @Test func parsesTelemetryInMiles() {
        // 1000 → 10.00 mi, 80 rpm, 1500 → 15.00 mph, 210 W
        let p = bytes(20, [1: 0x13, 7: 0x03, 8: 0xE8, 10: 80, 11: 0x05, 12: 0xDC, 13: 0x00, 14: 0xD2])
        let r = SoleDriver.parse(p)
        #expect(r?.cadence == 80 && r?.watts == 210)
        #expect(abs((r?.speedKmh ?? 0) - 24.14) < 0.01)
        #expect(r?.distanceKm == nil)   // QZ integrates speed
        #expect(SoleDriver.parseLevel(Data([0x5B, 0x02, 0x13, 0x07, 0x5D])) == 7)
        #expect(SoleDriver.parseLevel(Data([0x5B, 0x02, 0x13, 0x00, 0x5D])) == nil)
    }

    @Test func stepsTowardsTarget() {
        #expect(SoleDriver.step(from: 5, to: 9) == [0x5B, 0x02, 0xF1, 0x02, 0x5D])
        #expect(SoleDriver.step(from: 9, to: 5) == [0x5B, 0x02, 0xF1, 0x03, 0x5D])
        #expect(SoleDriver.step(from: 5, to: 5) == nil)
    }

    @Test func framesAreLengthPrefixed() {
        // 5B <len = data bytes> … 5D
        for f in SoleDriver.initLCB + SoleDriver.initR92 {
            #expect(f.first == 0x5B && f.last == 0x5D && Int(f[1]) == f.count - 3)
        }
    }
}

struct ToorxTests {
    @Test func everyFrameHasSumChecksum() {
        for name in ["TC123", "TUN 123", "FITHIWAY1", "BIKZU_1", "PASYOU-1", "VIRTUFIT1", "ADIDAS1234", "IBIKING+1"] {
            guard let v = ToorxDriver.variant(name: name) else { Issue.record("no variant for \(name)"); continue }
            for f in v.initSequence { #expect(sumOK(f), "\(name) \(f.map { String(format: "%02X", $0) })") }
        }
    }

    @Test func iConsoleNamesFromUserReports() {
        // 11.12.2026: Taurus Z9 Pro "i-CONSOLE+ 0198" and "iConsole+0165", no services advertised.
        for name in ["i-CONSOLE+ 0198", "iConsole+0165"] {
            #expect(BikeDrivers.driver(name: name, advertisedServices: []) == ToorxDriver.self, "\(name)")
            #expect(ToorxDriver.variant(name: name)?.id == [0x01, 0x01])
        }
        // With FTMS: the standard driver first (Hammer Ergo Motion works there); BikeManager falls back if silent.
        #expect(!ToorxDriver.matches(name: "iConsole+0474", advertisedServices: [FTMSDriver.service]))
        #expect(ToorxDriver.isIConsolePlus("i-Console+0054") && ToorxDriver.isIConsolePlus("iConsole+0169"))
        #expect(!ToorxDriver.matches(name: "TC174", advertisedServices: [FTMSDriver.service]))
        // A Xiaomi plant sensor is not a Carefitness bike; CARE + 7 digits still is.
        #expect(SportsplusDriver.variant(name: "Flower care") == nil)
        #expect(SportsplusDriver.variant(name: "CARE9040177") == .care)
    }

    @Test func commandsMatchSpecExamples() {
        #expect(ToorxDriver.pollCommand(ToorxDriver.variant(name: "TC123")!) == [0xF0, 0xA2, 0x23, 0xD3, 0x88])
        #expect(ToorxDriver.pollCommand(ToorxDriver.variant(name: "BIKZU_1")!) == [0xF0, 0xA2, 0x54, 0x31, 0x17])
        #expect(ToorxDriver.resistanceCommand(5, variant: ToorxDriver.variant(name: "TC123")!) == [0xF0, 0xA6, 0x01, 0x01, 0x06, 0x9E])
        #expect(ToorxDriver.resistanceCommand(5, variant: ToorxDriver.variant(name: "VIRTUFIT1")!)[2] == 0x1E)
    }

    @Test func decodesPlusOneValues() {
        // speed (1·100 + 5)/10 = 10.5, cadence 0·100+85, power (2·100+0)/10 = 20, level 7
        let p = bytes(21, [6: 2, 7: 6, 8: 1, 9: 86, 16: 3, 17: 1, 18: 8])
        #expect(ToorxDriver.parse(p, variant: ToorxDriver.variant(name: "TC123")!) ==
                BikeReading(cadence: 85, watts: 20, speedKmh: 10.5, level: 7, distanceKm: nil))
        #expect(ToorxDriver.parse(bytes(19, [:]), variant: ToorxDriver.variant(name: "TC123")!) == nil)
        #expect(ToorxDriver.parse(bytes(19, [9: 61]), variant: ToorxDriver.variant(name: "PASYOU-1")!)?.cadence == 60)
    }

    @Test func iConsoleTreadmillFrames() {
        // QZ trxappgateusbtreadmill: speed (0·100+85)/10 = 8.5 km/h, hill 3 %, distance (1·100+20)/100 = 1.2 km
        let p = bytes(19, [6: 2, 7: 21, 12: 1, 13: 86, 14: 4])
        let r = ToorxDriver.parse(p, variant: ToorxDriver.iConsoleTreadmill)
        #expect(r?.equipment == .treadmill && r?.speedKmh == 8.5 && r?.inclinePercent == 3 && r?.distanceKm == 1.2)
        // An iConsole+ taken for a bike still reads a treadmill answer; Pasyou bikes keep their 19-byte frames.
        #expect(ToorxDriver.parse(p, variant: ToorxDriver.variant(name: "ICONSOLE+ 1")!)?.equipment == .treadmill)
        #expect(ToorxDriver.parse(p, variant: ToorxDriver.variant(name: "PASYOU-1")!)?.equipment == .bike)
        #expect(ToorxDriver.pollCommand(ToorxDriver.iConsoleTreadmill) == [0xF0, 0xA2, 0x01, 0xD3, 0x66])
    }

    @Test func treadmillNamesNeedAUserChoice() {
        #expect(!ToorxDriver.matches(name: "TOORX 1", advertisedServices: []))
        #expect(!ToorxDriver.matches(name: "VIFHTR2.1", advertisedServices: []))
    }
}

struct SportsplusSkandikaTests {
    @Test func pollCarriesLevel() {
        #expect(SportsplusDriver.pollCommand(5) == [0x20, 0x01, 0x05, 0x00, 0x26])
        #expect(SkandikaDriver.pollCommand(0) == [0x20, 0x01, 0x01, 0x00, 0x22])
    }

    @Test func sportsplusVariants() {
        #expect(SportsplusDriver.variant(name: "CARDIOFIT X") == .cardiofit)
        #expect(SportsplusDriver.variant(name: "HT12345678") == .ht)
        #expect(SportsplusDriver.variant(name: "CARE9040177") == .care)
        #expect(!SportsplusDriver.matches(name: "HT12345678", advertisedServices: [FTMSDriver.service]))
    }

    @Test func sportsplusPackets() {
        var s = SportsplusDriver.State()
        #expect(SportsplusDriver.apply(bytes(12, [1: 0x10, 9: 0x01, 10: 0x85]), variant: .ht, to: &s))
        #expect(s.watts == 185)   // BCD 01 85
        #expect(SportsplusDriver.apply(bytes(12, [1: 0x30, 2: 0x00, 3: 0xC8]), variant: .cardiofit, to: &s))
        #expect(s.watts == 200)
        #expect(SportsplusDriver.apply(bytes(12, [1: 0x30, 3: 0x72]), variant: .care, to: &s))
        #expect(s.cadence == 72)
        #expect(!SportsplusDriver.apply(bytes(11, [:]), variant: .care, to: &s))
        // "Cardiofit BLE" with the HT layout (Stefan, 17.12.2026)
        var c = SportsplusDriver.State()
        #expect(SportsplusDriver.apply(bytes(12, [0: 0x20, 1: 0x00, 2: 0x02, 3: 0x50]), variant: .cardiofit, to: &c))
        #expect(c.speedKmh == 25 && c.cadence == 71)
        #expect(SportsplusDriver.apply(bytes(12, [0: 0x20, 1: 0x10, 9: 0x01, 10: 0x20]), variant: .cardiofit, to: &c))
        #expect(c.watts == 120)
    }

    @Test func skandikaBCD() {
        var s = SkandikaDriver.State()
        #expect(SkandikaDriver.apply(bytes(12, [1: 0x10, 2: 0x00, 3: 0x85, 9: 0x02, 10: 0x10]), to: &s))
        #expect(s.cadence == 85 && s.watts == 210)
        #expect(SkandikaDriver.apply(bytes(12, [1: 0x00, 2: 0x02, 3: 0x75]), to: &s))
        #expect(s.speedKmh == 27.5)
        #expect(!SkandikaDriver.apply(Data([0, 0, 9, 0, 0]), to: &s))
        #expect(s.level == 9)
        #expect(SkandikaDriver.matches(name: "HT211212095", advertisedServices: []))
        #expect(!SkandikaDriver.matches(name: "HT12345678", advertisedServices: []))   // Sportsplus
    }
}

struct MoreReadOnlyTests {
    @Test func ultrasportPafersNautilus() {
        #expect(UltrasportDriver.parse(bytes(18, [5: 0x00, 6: 0xC8, 10: 80]))?.watts == 200)
        #expect(PafersDriver.parse(bytes(10, [3: 25, 5: 6, 7: 70, 8: 0x00, 9: 0x96])) ==
                BikeReading(cadence: 70, watts: 150, speedKmh: 25, level: 8, distanceKm: nil))   // 6 of 24
        #expect(PafersDriver.resistanceCommand(30) == [0x55, 0x11, 0x01, 24])
        let n = bytes(14, [1: 90, 3: 0xC4, 4: 0x09, 6: 0x50, 7: 0x46])   // 25.00 mph, 180 W
        #expect(abs((NautilusDriver.parse(n, milesPerHour: true)?.speedKmh ?? 0) - 40.23) < 0.01)
        #expect(NautilusDriver.parse(n, milesPerHour: false)?.watts == 180)
    }

    @Test func flywheelStream() {
        var live = [UInt8](repeating: 0, count: 29)
        live[0] = 0x00; live[1] = 0xC8; live[9] = 88; live[10] = 0x01; live[11] = 0x2C; live[12] = 8
        let f = FlywheelDriver.frame(id: 0x0C, data: live)
        var buffer: [UInt8] = [0x12] + Array(f.prefix(7))   // garbage + first part
        #expect(FlywheelDriver.extractFrames(&buffer).isEmpty)
        buffer += f.dropFirst(7)
        let frames = FlywheelDriver.extractFrames(&buffer)
        #expect(frames == [FlywheelDriver.Frame(id: 0x0C, data: live)] && buffer.isEmpty)
        #expect(FlywheelDriver.parseLive(live) == BikeReading(cadence: 88, watts: 200, speedKmh: 30, level: 17, distanceKm: nil))
        // The spec's IC5 phone-name frame has a valid XOR.
        let ic5: [UInt8] = [0xFF, 0x10, 0x05, 0x55, 0x6E, 0x6B, 0x6E, 0x6F, 0x77, 0x6E, 0x20, 0x44, 0x65, 0x76, 0x69, 0x63, 0x65, 0x45, 0x55]
        #expect(FlywheelDriver.frame(id: 0x05, data: Array(ic5[3..<17])) == ic5)
    }

    @Test func mcfFrames() {
        #expect(MCFDriver.i1.prefix(4) == [0xF9, 0xD0, 0x00, 0xC9] && MCFDriver.i1.count == 20)
        #expect(MCFDriver.i3[16] == 0x29 && MCFDriver.i4[18] == 0x0A && MCFDriver.i5[16] == 0xDB && MCFDriver.i6[16] == 0xDC)
        #expect(MCFDriver.parse(bytes(20, [1: 0xE5, 9: 0x00, 10: 0xFA, 11: 0x01, 12: 0x0E, 13: 7, 15: 90])) ==
                BikeReading(cadence: 90, watts: 250, speedKmh: 27, level: 15, distanceKm: nil))   // 7 of 14
    }

    @Test func smallStreamers() {
        #expect(InspireDriver.parse(bytes(8, [3: 70, 6: 40]))?.level == 32)
        #expect(InspireDriver.matches(name: "IC12345A", advertisedServices: []))
        #expect(!InspireDriver.matches(name: "IC BIKE1", advertisedServices: []))
        #expect(ChronoDriver.parse(bytes(19, [6: 0x10, 7: 0x0B, 8: 170, 17: 0xC8, 18: 0x00])) ==
                BikeReading(cadence: 85, watts: 200, speedKmh: 28.32, level: nil, distanceKm: nil))
        #expect(VolavaDriver.parse(bytes(16, [0: 0xAA, 3: 0x80, 6: 0x00, 7: 0xB4, 11: 80, 14: 10]))?.watts == 180)
        #expect(VolavaDriver.matches(name: "XQ1234567890", advertisedServices: []))
        #expect(XCXDriver.parse(bytes(23, [0: 0xFA, 1: 0x05, 6: 0xFA, 13: 75, 17: 150, 18: 5])) ==
                BikeReading(cadence: 75, watts: 150, speedKmh: 25, level: 5, distanceKm: nil))
        // XCX also advertises FTMS but must get its own driver.
        #expect(BikeDrivers.driver(name: "XCX-1", advertisedServices: [FTMSDriver.service]) == XCXDriver.self)
    }

    @Test func mePanelAndApex() {
        var s = MePanelDriver.State()
        #expect(MePanelDriver.apply(Data([0x69, 0x07, 0xD0]), to: &s) && s.watts == 200)
        #expect(MePanelDriver.apply(Data([0x2D, 0x00, 0x55]), to: &s) && s.cadence == 85)
        #expect(!MePanelDriver.apply(Data([0xB4, 0x00, 0x00]), to: &s))
        #expect(ApexDriver.parse(bytes(10, [2: 0x31, 4: 40, 5: 1])) ==
                BikeReading(cadence: 80, watts: nil, speedKmh: BikeLevels.speed(cadence: 80), level: 32, distanceKm: nil))
        #expect(ApexDriver.start.dropFirst().dropLast().reduce(0, &+) == ApexDriver.start.last)
        #expect((0...12).compactMap { ApexDriver.command(atSecond: $0) }.count == 6)   // 0, 2, 4, 5, 6, 10
    }

    @Test func horizon() {
        #expect(HorizonGR7Driver.resistanceCommand(5) == [0x11, 0x00, 0x00, 0xF4, 0x01, 0x00, 0x00])
        #expect(HorizonGR7Driver.parseVendor(bytes(13, [11: 77, 12: 12]))?.level == 32)
    }
}

struct SecondBatchRegistryTests {
    @Test func everyDriverIsReachable() {
        let cases: [(String, [CBUUID], BikeDriver.Type)] = [
            ("LCB-1", [], SoleDriver.self), ("TUN 123", [], ToorxDriver.self), ("CARDIOFIT", [], SportsplusDriver.self),
            ("BFCP1", [], SkandikaDriver.self), ("X-BIKE", [], UltrasportDriver.self), ("PAFERS_1", [], PafersDriver.self),
            ("NAUTILUS B618", [], NautilusDriver.self), ("Flywheel 1", [], FlywheelDriver.self), ("MCF-1", [], MCFDriver.self),
            ("IC12345A", [], InspireDriver.self), ("CHRONO 1", [], ChronoDriver.self), ("XQ1234567890", [], VolavaDriver.self),
            ("MEPANEL", [], MePanelDriver.self), ("WLT8266BM", [], ApexDriver.self), ("JFIC1", [FTMSDriver.service], HorizonGR7Driver.self),
            ("MYCYCLING", [CBUUID(string: "1818")], TechnogymDriver.self), ("INDOORCYCLE", [], CycleOpsDriver.self),
            ("BKOOLSMARTPRO", [], BkoolDriver.self), ("KETTLER C12", [], KettlerC12Driver.self), (">CABLE", [], NPECableDriver.self),
            // Generic power meter / cadence sensor only after FTMS.
            ("Trainer", [FTMSDriver.service, CBUUID(string: "1818")], FTMSDriver.self),
            ("Assioma", [CBUUID(string: "1818")], CyclingPowerDriver.self),
            ("Cadence", [CBUUID(string: "1816")], CadenceSensorDriver.self),
        ]
        for (name, services, expected) in cases {
            #expect(BikeDrivers.driver(name: name, advertisedServices: services) == expected, "\(name)")
        }
    }
}

/// iConsole+ original flow (official iC+Training app): hello, IDs from the console's answer, then setup and level with them.
@Suite struct IConsoleOriginalFlowTests {
    @Test func helloAndAnswer() {
        #expect(ToorxDriver.helloCommand([0x01, 0x01]) == [0xF0, 0xA0, 0x01, 0x01, 0x92])
        #expect(ToorxDriver.helloCommand([0x00, 0x00]) == [0xF0, 0xA0, 0x00, 0x00, 0x90])
        // B0 answer with the console's own IDs (here 23 D3): sum F0+B0+23+D3 = 0x296 → 96.
        #expect(ToorxDriver.helloAnswerIDs(Data([0xF0, 0xB0, 0x23, 0xD3, 0x96])) == [0x23, 0xD3])
        #expect(ToorxDriver.helloAnswerIDs(Data([0xF0, 0xB0, 0x23, 0xD3, 0x00])) == nil)          // bad sum
        #expect(ToorxDriver.helloAnswerIDs(Data([0xF0, 0xB2, 0x01, 0x01, 0xA4])) == nil)          // a value answer
        // B7: one more byte before the sum.
        #expect(ToorxDriver.helloAnswerIDs(Data([0xF0, 0xB7, 0x01, 0x02, 0x05, 0xAF])) == [0x01, 0x02])
    }

    @Test func setupAndLevelCarryTheConsoleIDs() {
        #expect(ToorxDriver.originalSetup([0x23, 0xD3]) == [
            [0xF0, 0xA1, 0x23, 0xD3, 0x87], [0xF0, 0xA3, 0x23, 0xD3, 0x01, 0x8A], [0xF0, 0xA5, 0x23, 0xD3, 0x02, 0x8D]])
        // No level in the setup burst; level 5 → byte 06, clamped to 1...32.
        #expect(ToorxDriver.originalLevelCommand(5, ids: [0x23, 0xD3]) == [0xF0, 0xA6, 0x23, 0xD3, 0x06, 0x92])
        #expect(ToorxDriver.originalLevelCommand(40, ids: [0x01, 0x01]).dropLast().last == 33)
        // The usual iConsole path (consoles that never advertised FTMS) is unchanged.
        #expect(ToorxDriver.variant(name: "iConsole+0198")?.initSequence.first == [0xF0, 0xA0, 0x01, 0x01, 0x92])
    }
}

/// Echelon level range from the A3 answer (official Echelon library: byte 3 = max, byte 4 = min).
@Suite struct EchelonRangeTests {
    @Test func parsesTheRangeAnswer() {
        // F0 A3 02 20 01 → sum 0xB6: range 1...32 (what the known bikes report).
        #expect(EchelonDriver.parse(Data([0xF0, 0xA3, 0x02, 0x20, 0x01, 0xB6])) == .range(min: 1, max: 32))
        #expect(EchelonDriver.parse(Data([0xF0, 0xA3, 0x02, 0x64, 0x01, 0xFA])) == .range(min: 1, max: 100))
        #expect(EchelonDriver.parse(Data([0xF0, 0xA3, 0x02, 0x64, 0x01, 0x00])) == nil)   // bad sum
        // Unchanged: the 1...32 command, and a device-scale command for other ranges.
        #expect(EchelonDriver.resistanceCommand(UInt8(12)) == [0xF0, 0xB1, 0x01, 0x0C, 0xAE])
        #expect(EchelonDriver.resistanceCommand(device: 50) == [0xF0, 0xB1, 0x01, 0x32, 0xD4])
    }
}

/// iConsole+ console ERG (official app "SetResistanceLevelFromWatt"): watts × 10 as base-100 digits, each + 1.
@Suite struct IConsoleWattCommandTests {
    @Test func wattCommand() {
        #expect(ToorxDriver.commandIDs == [0x01, 0x01])
        // 150 W → 1500 → 15|00 → 10 01; sum F0+A8+01+01+10+01 = 0x1AB.
        #expect(ToorxDriver.originalWattCommand(150, ids: ToorxDriver.commandIDs) == [0xF0, 0xA8, 0x01, 0x01, 0x10, 0x01, 0xAB])
        // 87 W → 870 → 08|70 → 09 47.
        #expect(ToorxDriver.originalWattCommand(87, ids: ToorxDriver.commandIDs) == [0xF0, 0xA8, 0x01, 0x01, 0x09, 0x47, 0xEA])
        // The setup the official app sends after the answer, with IDs 0 → 01 01 (same bytes QZ uses).
        #expect(ToorxDriver.originalSetup(ToorxDriver.commandIDs)
                == [[0xF0, 0xA1, 0x01, 0x01, 0x93], [0xF0, 0xA3, 0x01, 0x01, 0x01, 0x96], [0xF0, 0xA5, 0x01, 0x01, 0x02, 0x99]])
    }
}
