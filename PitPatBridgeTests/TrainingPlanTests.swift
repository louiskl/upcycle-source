// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import Foundation
import Testing
@testable import PitPatBridge

struct TrainingPlanTests {
    private var cal: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Berlin")!
        c.firstWeekday = 2
        return c
    }
    private func day(_ d: Int, _ h: Int = 18) -> Date { cal.date(from: DateComponents(year: 2026, month: 12, day: d, hour: h))! }

    private func ride(_ date: Date, _ program: String, minutes: Int, completed: Bool = false) -> Ride {
        let samples = (1...(minutes * 60)).map { Ride.Sample(t: $0, watts: 150, cadence: 80, speed: 30, heartRate: 0, resistance: 10) }
        var r = Ride(date: date, name: program, distanceKm: 10, samples: samples)
        r.programId = program
        r.completedProgram = completed
        return r.summary
    }

    @Test func everyTemplateUsesRealPresetsForFourWeeks() {
        for aim in ["lose", "fit", "race", "fun"] {
            let t = TrainingPlan.template(aim)
            #expect(t.count == TrainingPlan.weeks)
            #expect(t.allSatisfy { $0.count == 4 && $0.allSatisfy { TrainingPlan.program($0) != nil } })
        }
        let p = TrainingPlan(aim: "lose", perWeek: 2, start: day(7))
        #expect(p.sessions(week: 1) == ["first-ride", "endurance"])
    }

    @Test func ridesFillSessionsOfTheirWeek() {
        // Plan starts Mon 7 Dec, 2 a week. Week 1: the first ride done, endurance too short, then done properly.
        let plan = TrainingPlan(aim: "lose", perWeek: 2, start: day(7, 0))
        let rides = [ride(day(8), "first-ride", minutes: 20, completed: true),
                     ride(day(9), "endurance", minutes: 10),                    // too short
                     ride(day(11), "endurance", minutes: 45, completed: true)]
        let p = plan.progress(rides, now: day(11, 20), calendar: cal)
        #expect(p.week == 1)
        #expect(p.done[0] == [true, true])
        #expect(p.next! == (2, 0))
        #expect(p.doneCount == 2 && p.total == 8)
    }

    @Test func missedSessionsStayMissedAndTheNextOneMovesOn() {
        let plan = TrainingPlan(aim: "lose", perWeek: 2, start: day(7, 0))
        // Nothing ridden in week 1; we're in week 2 now: next is week 2's first session.
        let p = plan.progress([], now: day(15), calendar: cal)
        #expect(p.week == 2)
        #expect(p.done[0] == [false, false])
        #expect(p.next! == (2, 0))
        // A week-1 workout ridden in week 2 doesn't fill week 1.
        let late = plan.progress([ride(day(15), "first-ride", minutes: 20, completed: true)], now: day(15, 20), calendar: cal)
        #expect(late.done[0] == [false, false])
    }

    @Test func planEndsAfterFourWeeks() {
        let plan = TrainingPlan(aim: "fit", perWeek: 3, start: day(7, 0))
        let p = plan.progress([], now: cal.date(byAdding: .day, value: 29, to: day(7))!, calendar: cal)
        #expect(p.finished)
        #expect(p.next == nil)
    }
}
