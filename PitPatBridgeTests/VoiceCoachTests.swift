// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import Foundation
import Testing
@testable import PitPatBridge

struct VoiceCoachTests {
    private let program = TrainingProgram(id: "t", name: "T", detail: "", steps: [
        .init(name: "Warm", seconds: 300, resistanceDelta: 0),
        .init(name: "Work", seconds: 240, resistanceDelta: nil, ftpPercent: 1),
        .init(name: "Cool", seconds: 180, resistanceDelta: -3)])

    private func line(_ step: Int, _ remaining: Int, entered: Bool = false) -> String? {
        VoiceCoach.line(program, step: step, remaining: remaining, entered: entered, ftp: 200)
    }

    @Test func stepsAreAnnouncedWithLengthAndWatts() {
        let work = line(1, 240, entered: true)!
        #expect(work.contains("Work") && work.contains("200") && work.contains(VoiceCoach.spoken(240)))
        #expect(line(1, 5)!.contains("Cool"))
        #expect(!line(2, 5)!.contains("Cool"))
    }

    @Test func quietMostOfTheTime() {
        // A whole ride, second by second: 3 starts, 3 previews, half and last 30 s of the hard step, half of the ride.
        var spoken = 0
        for (i, step) in program.steps.enumerated() {
            for r in stride(from: step.seconds, to: 0, by: -1) where line(i, r, entered: r == step.seconds) != nil { spoken += 1 }
        }
        #expect(spoken == 9)
        #expect(line(1, 180) != nil)   // 720 s in all, 360 left
        #expect(line(0, 150) == nil)      // easy step: no half
    }

    @Test @MainActor func siriWishExpires() {
        let s = SiriStart()
        s.requestedAt = .now
        #expect(s.take())
        #expect(!s.take())
        s.requestedAt = .now.addingTimeInterval(-SiriStart.window - 1)
        #expect(!s.take())
    }
}
