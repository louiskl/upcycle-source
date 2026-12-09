// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import Testing
@testable import PitPatBridge

struct RideTileTests {
    @Test func savedTilesAlwaysGiveFour() {
        #expect(RideTile.parse("") == RideTile.standard)
        #expect(RideTile.parse("avgWatts,maxWatts") == [.avgWatts, .maxWatts, .distance, .kcal])
        #expect(RideTile.parse("resistance,bogus,avgSpeed,kcal,cadence,speed") == [.resistance, .avgSpeed, .kcal, .cadence])
        let t: [RideTile] = [.maxWatts, .speed, .resistance, .kcal]
        #expect(RideTile.parse(RideTile.store(t)) == t)
    }
}
