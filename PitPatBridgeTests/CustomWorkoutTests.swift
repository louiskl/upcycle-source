// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import Foundation
import Testing
@testable import PitPatBridge

struct ZwoImportTests {
    private let zwo = """
    <workout_file>
        <author>Test</author>
        <name>Over-Unders</name>
        <sportType>bike</sportType>
        <workout>
            <Warmup Duration="300" PowerLow="0.40" PowerHigh="0.75"/>
            <IntervalsT Repeat="3" OnDuration="60" OffDuration="120" OnPower="1.20" OffPower="0.50"/>
            <SteadyState Duration="600" Power="0.88"/>
            <FreeRide Duration="120"/>
            <Cooldown Duration="180" PowerLow="0.60" PowerHigh="0.40"/>
        </workout>
    </workout_file>
    """

    @Test func importsAllSegmentTypes() throws {
        let w = try ZwoImporter.parse(Data(zwo.utf8))
        #expect(w.name == "Over-Unders")
        #expect(w.id.hasPrefix("custom-"))
        // Every second of the file arrives: 300 + 3×180 + 600 + 120 + 180
        #expect(w.totalSeconds == 1740)
        // Warm-up ramp: 5 one-minute steps climbing from 40 % to 75 %
        let warm = w.steps.prefix(5)
        #expect(warm.allSatisfy { $0.name == String(localized: "Einfahren") && $0.seconds == 60 })
        #expect(warm.first?.ftpPercent == 0.4)
        #expect(warm.last?.ftpPercent == 0.75)
        // Intervals: on/off alternating, 3 times
        let intervals = Array(w.steps[5..<11])
        #expect(intervals.map(\.ftpPercent) == [1.2, 0.5, 1.2, 0.5, 1.2, 0.5])
        #expect(intervals.first?.name == String(localized: "Hart"))
        // Steady state and free ride
        #expect(w.steps[11].ftpPercent == 0.88 && w.steps[11].seconds == 600)
        #expect(w.steps[12].ftpPercent == nil && w.steps[12].resistanceDelta == nil && w.steps[12].name == "Frei")
        // Cool-down falls
        #expect(w.steps.last?.ftpPercent == 0.4)
    }

    @Test func rejectsNonWorkouts() {
        #expect(throws: ZwoImporter.Failure.self) { try ZwoImporter.parse(Data("<html></html>".utf8)) }
        #expect(throws: ZwoImporter.Failure.self) { try ZwoImporter.parse(Data("kein xml".utf8)) }
    }

    @Test func missingNameUsesFallback() throws {
        let w = try ZwoImporter.parse(Data("<workout_file><workout><SteadyState Duration=\"60\" Power=\"0.7\"/></workout></workout_file>".utf8),
                                      fallbackName: "datei")
        #expect(w.name == "datei")
        #expect(w.steps.count == 1)
    }
}

struct CustomWorkoutStoreTests {
    @Test func savesUpdatesAndDeletes() {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("cw-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        let store = CustomWorkouts(url: url)
        let w = TrainingProgram(id: CustomWorkouts.newID(), name: "Mein Training", detail: "",
                                steps: [.init(name: "Hart", seconds: 60, resistanceDelta: 6)])
        store.save(w)
        #expect(CustomWorkouts(url: url).all == [w])          // survives a restart
        let renamed = TrainingProgram(id: w.id, name: "Umbenannt", detail: "", steps: w.steps)
        store.save(renamed)
        #expect(CustomWorkouts(url: url).all.map(\.name) == ["Umbenannt"])
        store.delete(w.id)
        #expect(CustomWorkouts(url: url).all.isEmpty)
    }
}
