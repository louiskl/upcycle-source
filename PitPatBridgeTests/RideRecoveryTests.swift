// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import Foundation
import Testing
@testable import PitPatBridge

// A ride iOS closed mid-way (phone call, crash) comes back into the history at the next launch.
@Suite(.serialized) struct RideRecoveryTests {
    private func ride(seconds: Int) -> Ride {
        Ride(date: Date(), name: "Test", distanceKm: 1.5, samples: (1...seconds).map {
            .init(t: $0, watts: 120, cadence: 80, speed: 25, heartRate: 0, resistance: 5)
        })
    }

    @Test func unfinishedRideIsSavedOnce() {
        let r = ride(seconds: 90)
        RideStore.saveUnfinished(r)
        #expect(RideStore.recoverUnfinished()?.id == r.id)
        #expect(RideStore.load(r.id)?.samples.count == 90)
        #expect(RideStore.recoverUnfinished() == nil)   // backup is gone after recovery
        RideStore.delete(r.id)
    }

    @Test func shortOrEndedRideIsNotRecovered() {
        RideStore.saveUnfinished(ride(seconds: 30))
        #expect(RideStore.recoverUnfinished() == nil)
        RideStore.saveUnfinished(ride(seconds: 90))
        RideStore.clearUnfinished()                     // what RideSession.end does
        #expect(RideStore.recoverUnfinished() == nil)
    }

    @Test func freshBackupKnowsWhenItWasSaved() throws {
        RideStore.saveUnfinished(ride(seconds: 90))
        let backup = try #require(RideStore.unfinished())
        #expect(Date().timeIntervalSince(backup.savedAt) < RideStore.resumeWindow)
        RideStore.clearUnfinished()
    }

    @Test func resumedRideKeepsWhatWasRidden() {
        let r = ride(seconds: 90)
        let session = RideSession()
        session.resume(r)
        #expect(session.isActive)
        #expect(session.elapsed == 90)
        #expect(abs(session.kcal - r.kcal) < 0.001)
        let ended = session.end(save: false)
        #expect(ended?.samples.prefix(90) == r.samples[...])
        #expect(RideStore.unfinished() == nil)
    }

    @Test func gapWhileClosedCountsOnResume() {
        // Saved 90 s of riding, then the app was closed for 60 s (a call).
        let r = Ride(date: Date().addingTimeInterval(-150), name: "Test", distanceKm: 1.5,
                     samples: ride(seconds: 90).samples)
        let session = RideSession()
        session.snapshot = { .init(watts: 100, cadence: 80, speedKmh: 25) }
        session.resume(r)
        session.step()
        #expect((149...151).contains(session.elapsed))
        #expect(session.samples.count == session.samples.last?.t)
        session.end(save: false)
    }

    @Test func eventLogKeepsTheLatestLines() async throws {
        EventLog.clear()
        for i in 0..<(EventLog.maxLines + 5) { EventLog.add("e\(i)") }
        // add writes on the main queue, one file write per line: wait until the last one landed (slow simulators).
        for _ in 0..<50 where !EventLog.text.hasSuffix("e\(EventLog.maxLines + 4)") {
            try await Task.sleep(for: .milliseconds(100))
        }
        let lines = EventLog.text.components(separatedBy: "\n")
        #expect(lines.count == EventLog.maxLines)
        #expect(lines.last?.hasSuffix("e\(EventLog.maxLines + 4)") == true)
        EventLog.clear()
    }
}
