// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import Foundation
import Testing
@testable import PitPatBridge

struct AchievementTests {
    private var cal: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Berlin")!
        c.firstWeekday = 2
        return c
    }

    /// A ride of `minutes` pedalling non-stop, starting at `date`.
    private func ride(_ date: Date, minutes: Int = 30, km: Double = 10, program: String? = nil, completed: Bool = false,
                      bridge: Int = 0, watch: Bool = false) -> Ride {
        let samples = (1...(minutes * 60)).map { Ride.Sample(t: $0, watts: 150, cadence: 80, speed: 30, heartRate: 0, resistance: 10) }
        var r = Ride(date: date, name: "Test", distanceKm: km, samples: samples)
        r.programId = program
        r.completedProgram = program == nil ? nil : completed
        r.bridgeSeconds = bridge
        r.watchHeartRate = watch
        return r.summary
    }

    private func day(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 18) -> Date {
        cal.date(from: DateComponents(year: y, month: m, day: d, hour: h))!
    }

    @Test func idsMatchTheMedalArtAndThePresets() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Tools/badges/badges.json")
        struct File: Decodable { struct B: Decodable { let id: String }; let badges: [B] }
        let art = try JSONDecoder().decode(File.self, from: Data(contentsOf: url)).badges.map(\.id)
        #expect(Set(art) == Set(Achievements.all.map(\.id)))
        #expect(Achievements.presetIds == Set(TrainingProgram.presets.map(\.id)))
    }

    @Test func firstRideAndCountsUnlockOnTheRightRide() {
        let rides = (0..<5).map { ride(day(2026, 11, 2 + $0)) }
        let r = Achievements.evaluate(rides, calendar: cal)
        #expect(r.byRide[rides[0].id]?.contains("first-ride") == true)
        #expect(r.byRide[rides[4].id]?.contains("rides-5") == true)
        #expect(r.unlocked["rides-5"] == rides[4].date)
        #expect(r.unlocked["rides-10"] == nil)
        #expect(r.stats.rides == 5)
    }

    @Test func kmAndHoursAddUp() {
        let rides = (0..<10).map { ride(day(2026, 10, 1 + $0), minutes: 60, km: 11) }
        let r = Achievements.evaluate(rides, calendar: cal)
        #expect(r.unlocked["km-100"] == rides[9].date)          // 110 km after ride 10
        #expect(r.unlocked["hours-10"] == rides[9].date)        // 10 h after ride 10
        #expect(r.unlocked["km-500"] == nil)
    }

    @Test func nonstopUsesTheLongestStretch() {
        // 20 min, a 1-min stop, 35 min: longest stretch is 35 min.
        let a = (1...1200).map { Ride.Sample(t: $0, watts: 1, cadence: 80, speed: 30, heartRate: 0, resistance: 1) }
        let stop = (1201...1260).map { Ride.Sample(t: $0, watts: 0, cadence: 0, speed: 0, heartRate: 0, resistance: 1) }
        let b = (1261...3360).map { Ride.Sample(t: $0, watts: 1, cadence: 80, speed: 30, heartRate: 0, resistance: 1) }
        #expect(Ride.longestNonstop(a + stop + b) == 2100)
        // Background catch-up gaps of ≤ 3 s don't break a stretch.
        let gappy = [1, 2, 5, 6, 9].map { Ride.Sample(t: $0, watts: 1, cadence: 80, speed: 30, heartRate: 0, resistance: 1) }
        #expect(Ride.longestNonstop(gappy) == 9)
        let r = Achievements.evaluate([ride(day(2026, 11, 3), minutes: 31)], calendar: cal)
        #expect(r.unlocked["nonstop-30"] != nil)
        #expect(r.unlocked["nonstop-60"] == nil)
    }

    @Test func earlyBirdAndNightOwlNeedARealRide() {
        let r = Achievements.evaluate([ride(day(2026, 11, 3, 6), minutes: 5), ride(day(2026, 11, 4, 6)), ride(day(2026, 11, 5, 22))], calendar: cal)
        #expect(r.unlocked["early-bird"] == day(2026, 11, 4, 6))   // the 5-min ride doesn't count
        #expect(r.unlocked["night-owl"] == day(2026, 11, 5, 22))
    }

    @Test func programsFtpBridgeAndWatch() {
        let rides = [ride(day(2026, 11, 2), program: "pyramid", completed: false),
                     ride(day(2026, 11, 3), program: "pyramid", completed: true),
                     ride(day(2026, 11, 4), program: "ftp-test", completed: true, bridge: 30),
                     ride(day(2026, 11, 5), bridge: 120, watch: true)]
        let r = Achievements.evaluate(rides, calendar: cal)
        #expect(r.unlocked["first-program"] == rides[1].date)
        #expect(r.unlocked["ftp-test"] == rides[2].date)
        #expect(r.unlocked["first-bridge"] == rides[3].date)        // 30 s isn't enough
        #expect(r.unlocked["first-watch"] == rides[3].date)
        #expect(r.unlocked["all-programs"] == nil)
        #expect(r.stats.completedPrograms == ["pyramid", "ftp-test"])
    }

    @Test func weeklyStreakCountsConsecutiveWeeksAtGoal() {
        // Goal 2 rides/week. Weeks 1+2 reach it, week 3 has 1 ride, weeks 4+5 reach it again.
        let mondays = [day(2026, 11, 2), day(2026, 11, 9), day(2026, 11, 16), day(2026, 11, 23), day(2026, 11, 30)]
        var rides: [Ride] = []
        for (i, m) in mondays.enumerated() {
            rides.append(ride(m))
            if i != 2 { rides.append(ride(cal.date(byAdding: .day, value: 2, to: m)!)) }
        }
        let r = Achievements.evaluate(rides, weeklyGoal: 2, calendar: cal)
        #expect(r.stats.bestStreak == 2)
        #expect(r.unlocked["streak-2"] == rides[3].date)            // 2nd ride of week 2
        #expect(r.unlocked["streak-4"] == nil)
    }

    @Test func startTabWeek() {
        // Goal 2. Last two weeks reached it, this week (Wed 2 Dec) has 1 ride so far: streak 2, still alive.
        let rides = [day(2026, 11, 16), day(2026, 11, 18), day(2026, 11, 23), day(2026, 11, 25), day(2026, 11, 30)].map { ride($0) }
        let now = day(2026, 12, 2)
        #expect(Achievements.week(rides, goal: 2, now: now, calendar: cal) == (1, 2))
        #expect(Achievements.week(rides + [ride(day(2026, 12, 1))], goal: 2, now: now, calendar: cal) == (2, 3))
        #expect(Achievements.week(rides, goal: 2, now: day(2026, 12, 14), calendar: cal) == (0, 0))   // a week was missed
    }

    @Test func winterCardPhases() {
        #expect(Achievements.winterPhase(now: day(2026, 11, 29), calendar: cal) == .hidden)
        #expect(Achievements.winterPhase(now: day(2026, 12, 1), calendar: cal) == .upcoming)
        #expect(Achievements.winterPhase(now: day(2026, 12, 14, 0), calendar: cal) == .running)
        #expect(Achievements.winterPhase(now: day(2027, 1, 6, 23), calendar: cal) == .running)
        #expect(Achievements.winterPhase(now: day(2027, 1, 7, 0), calendar: cal) == .hidden)
    }

    @Test func winterChallengeCountsOnlyInsideTheWindow() {
        var rides = [ride(day(2026, 12, 13))]                          // one day too early
        rides += (0..<20).map { ride(day(2026, 12, 14).addingTimeInterval(Double($0) * 86_400)) }
        let r = Achievements.evaluate(rides, calendar: cal)
        #expect(r.stats.winterRides == 20)
        #expect(r.unlocked["winter-2026"] == rides.last!.date)
        #expect(Achievements.winterOfferEnd(r) == rides.last!.date.addingTimeInterval(7 * 86_400))   // Pro reward: 7 days
        #expect(Achievements.winterOfferEnd(Achievements.evaluate([rides[0]], calendar: cal)) == nil)
        let short = Achievements.evaluate((0..<20).map { ride(day(2026, 12, 15).addingTimeInterval(Double($0) * 3600), minutes: 4) }, calendar: cal)
        #expect(short.unlocked["winter-2026"] == nil)                  // under 5 min doesn't count
    }

    @Test func ridesFrom10WithoutNewFieldsStillDecode() throws {
        let json = """
        {"id":"\(UUID().uuidString)","date":0,"name":"Alt","duration":600,"distanceKm":5,"kcal":40,"avgWatts":120,
         "maxWatts":180,"avgHeartRate":0,"maxHeartRate":0,"avgCadence":80,"avgSpeed":30,"avgResistance":8,"samples":[]}
        """
        let r = try JSONDecoder().decode(Ride.self, from: Data(json.utf8))
        #expect(r.programId == nil && r.badges == nil && r.longestNonstop == nil)
        #expect(Achievements.evaluate([r], calendar: cal).unlocked["first-ride"] != nil)
    }

    @Test func machineMedalsCountOnlyTheirMachineAndStayHiddenUntilUsed() {
        var run = ride(day(2026, 11, 2), km: 12); run.equipment = "treadmill"
        var row = ride(day(2026, 11, 3), km: 4); row.equipment = "rower"
        let bikeOnly = Achievements.evaluate([ride(day(2026, 11, 1), km: 50)], calendar: cal)
        #expect(bikeOnly.unlocked["first-run"] == nil && bikeOnly.unlocked["first-row"] == nil)
        #expect(!Achievements.visible(Achievements.all.first { $0.id == "run-km-10" }!, bikeOnly.stats))

        let r = Achievements.evaluate([ride(day(2026, 11, 1), km: 50), run, row], calendar: cal)
        #expect(r.unlocked["first-run"] != nil && r.unlocked["run-km-10"] != nil && r.unlocked["run-km-100"] == nil)
        #expect(r.unlocked["first-row"] != nil && r.unlocked["row-km-10"] == nil)
        #expect(r.stats.runKm == 12 && r.stats.rowKm == 4 && r.stats.km == 66)
        #expect(Achievements.visible(Achievements.all.first { $0.id == "row-km-100" }!, r.stats))
    }
}
