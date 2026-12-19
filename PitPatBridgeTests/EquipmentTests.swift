// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import CoreBluetooth
import Testing
import UpcycleCore
@testable import PitPatBridge

struct EquipmentTests {
    /// The Swift formulas must give exactly what the shared Kotlin core gives (Android uses that one).
    @Test func machineMathMatchesTheCore() {
        for kmh in stride(from: 0.0, through: 16, by: 0.7) {
            for incline in [0.0, 3, 12] {
                #expect(MachineMath.treadmillWatts(speedKmh: kmh, inclinePercent: incline, weightKg: 80)
                        == Int(TreadmillModel.shared.watts(speedKmh: kmh, inclinePercent: incline, weightKg: 80)))
            }
            #expect(MachineMath.treadmillCadence(speedKmh: kmh) == Int(TreadmillModel.shared.cadence(speedKmh: kmh)))
        }
        for split in [90.0, 120, 150, 210] {
            #expect(MachineMath.rowerWatts(split: split) == Int(RowerModel.shared.watts(splitSeconds: split)))
            #expect(MachineMath.rowerSpeed(split: split) == RowerModel.shared.speed(splitSeconds: split))
        }
        #expect(MachineMath.splitText(speedKmh: 15) == "2:00")
        #expect(MachineMath.paceText(speedKmh: 12, imperial: false) == "5:00")
        #expect(MachineMath.paceText(speedKmh: 0, imperial: false) == "--")
    }

    @Test func eachMachineHasItsOwnTiles() {
        #expect(RideTile.parse("", kind: .treadmill) == [.distance, .kcal, .cadence, .avgSpeed])
        #expect(RideTile.parse("", kind: .rower) == [.split, .cadence, .distance, .kcal])
        #expect(RideTile.parse("", kind: .bike) == RideTile.standard)
        #expect(RideTile.key(.treadmill) != RideTile.key(.bike))
        for kind in PitPatBridge.Equipment.allCases { #expect(RideTile.standard(kind).allSatisfy(RideTile.choices(kind).contains)) }
    }

    @Test func treadmillsAndRowersMatchBeforeBikes() {
        #expect(BikeDrivers.driver(name: "PITPAT-T01", advertisedServices: [CBUUID(string: "FBA0")]) == PitPatTreadmillDriver.self)
        #expect(BikeDrivers.driver(name: "PITPAT-B01", advertisedServices: [CBUUID(string: "FBA0")]) == PitPatDriver.self)
        #expect(BikeDrivers.driver(name: "ECH-ROW-1", advertisedServices: []) == EchelonRowerDriver.self)
        #expect(BikeManager.equipment(of: KingsmithDriver.self) == .treadmill)
        // ESANGLINKER advertises FTMS but only sends zeros there.
        #expect(BikeDrivers.driver(name: "EsangLinker", advertisedServices: [CBUUID(string: "1826"), CBUUID(string: "FFF0")]) == EslinkerDriver.self)
        #expect(BikeManager.equipment(of: EslinkerDriver.self) == .treadmill)
        #expect(EslinkerDriver.isBeta)
        #expect(BikeManager.equipment(of: FTMSDriver.self) == .bike)
    }

    @Test func bikeDataWinsOverCrossTrainerData() {
        // Finnlo "TC174": cross trainer packet first, then the same numbers as bike data.
        #expect(FTMSDriver.takes(.elliptical, after: nil))
        #expect(FTMSDriver.takes(.bike, after: .elliptical))
        #expect(!FTMSDriver.takes(.elliptical, after: .bike))
        // Machines sending only one kind are unchanged.
        #expect(FTMSDriver.takes(.elliptical, after: .elliptical))
        #expect(FTMSDriver.takes(.bike, after: .bike))
        #expect(!FTMSDriver.takes(.bike, after: .treadmill))
        #expect(!FTMSDriver.takes(.bike, after: .rower))
    }

    @Test func levelCommandWhenFeaturesNeverArrive() {
        // Finnlo "TC174" (Michael, 19.12.2026): 1826 offers 2ACE, 2AD9, 2AD6, 2ACC, 2AD2; the 2ACC read never answers.
        #expect(FTMSDriver.usesLevelCommand(features: FTMSFeatures(), featuresRead: false, hasRangeChar: true, forced: false))
        // Features read: they decide, as before (Schwinn IC3.5, Dennis: "Widerstand ja").
        #expect(FTMSDriver.usesLevelCommand(features: FTMSFeatures(resistanceTarget: true), featuresRead: true, hasRangeChar: true, forced: false))
        #expect(!FTMSDriver.usesLevelCommand(features: FTMSFeatures(simulation: true), featuresRead: true, hasRangeChar: true, forced: false))
        #expect(!FTMSDriver.usesLevelCommand(features: FTMSFeatures(), featuresRead: true, hasRangeChar: true, forced: false))
        // No 2AD6 and no features: nothing is sent, as before.
        #expect(!FTMSDriver.usesLevelCommand(features: FTMSFeatures(), featuresRead: false, hasRangeChar: false, forced: false))
        #expect(FTMSDriver.usesLevelCommand(features: FTMSFeatures(), featuresRead: true, hasRangeChar: false, forced: true))
    }

    @Test func oldRidesAreBikeRides() throws {
        var ride = Ride(date: Date(), name: "x", distanceKm: 1, samples: [])
        #expect(ride.kind == .bike)
        ride.equipment = "rower"
        let back = try JSONDecoder().decode(Ride.self, from: JSONEncoder().encode(ride))
        #expect(back.kind == .rower)
    }

    @Test func treadmillProgramsMatchTheCoreAndOnlySetTheHill() {
        let core = UpcycleCore.TrainingProgram.companion.treadmillPresets
        let mine = PitPatBridge.TrainingProgram.treadmillPresets
        #expect(mine.map(\.id) == core.map(\.id))
        for (a, b) in zip(mine, core) {
            #expect(a.totalSeconds == Int(b.totalSeconds))
            #expect(a.steps.map(\.incline) == b.steps.map { $0.incline?.doubleValue })
            #expect(a.steps.map(\.speedHint) == b.steps.map { $0.speedHint?.doubleValue })
            #expect(a.steps.allSatisfy { $0.resistanceDelta == nil && $0.ftpPercent == nil && $0.incline != nil })
        }
        #expect(PitPatBridge.TrainingProgram.presets(for: .treadmill).first?.id == "tm-walk-intervals")
        #expect(PitPatBridge.TrainingProgram.presets(for: .bike).first?.id == "first-ride")
    }
}
