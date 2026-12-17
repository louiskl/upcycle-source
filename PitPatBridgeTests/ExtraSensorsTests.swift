// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import Testing
@testable import PitPatBridge

struct ExtraSensorsTests {
    let bike = BikeReading(cadence: 70, watts: nil, speedKmh: 25, level: 8, distanceKm: 1.2)

    @Test func noSensorValuesKeepTheBike() {
        #expect(ExtraSensors.merge(bike, cadence: nil, watts: nil) == bike)
    }

    @Test func sensorValuesReplaceOnlyTheirOwnFields() {
        let r = ExtraSensors.merge(bike, cadence: 82, watts: 190)
        #expect(r.cadence == 82)
        #expect(r.watts == 190)
        #expect(r.speedKmh == 25 && r.level == 8 && r.distanceKm == 1.2)
    }

    @Test func nothingPickedChangesNothing() {
        // No sensor chosen in UserDefaults on a fresh test run: the bike's reading passes through untouched.
        guard !ExtraSensors.shared.isActive else { return }
        #expect(ExtraSensors.shared.merged(bike) == bike)
    }
}
