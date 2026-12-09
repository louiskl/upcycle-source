// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import Foundation
import UserNotifications

/// A 4-week plan built from the rider's goal (onboarding "aim"): each week a few of the preset workouts, easier at
/// the start, harder towards the end. Only the plan's settings are stored – what's done is read from the saved rides
/// (a ride of the planned program in that week), so it can never drift from the history. Pro feature.
struct TrainingPlan: Codable, Equatable {
    var aim: String                 // OnboardingView.Aim raw value
    var perWeek: Int                // 1...4 sessions a week
    var start: Date                 // start of week 1
    var days: [Int] = []            // planned weekdays (Calendar: 1 = Sunday … 7 = Saturday)
    var hour = 18, minute = 0
    var reminders = false

    static let weeks = 4
    static let key = "trainingPlan"

    /// Workouts per week, most important first; a plan with `perWeek` n takes the first n of each week.
    /// Built only from presets, so every session is a workout the app already knows how to run.
    static func template(_ aim: String) -> [[String]] {
        switch aim {
        case "lose":    // long easy rides burn the most – plus one shorter, harder one
            [["first-ride", "endurance", "recovery", "intervals"], ["endurance", "intervals", "recovery", "hills"],
             ["endurance", "pyramid", "endurance", "recovery"], ["endurance", "hills", "sweetspot", "endurance"]]
        case "race":    // measure, build, sharpen, measure again
            [["ftp-test", "endurance", "sweetspot", "recovery"], ["sweetspot", "intervals", "endurance", "recovery"],
             ["erg-sweetspot", "erg-vo2", "endurance", "sprints"], ["recovery", "sweetspot", "endurance", "ftp-test"]]
        case "fun":     // variety first
            [["first-ride", "hills", "pyramid", "tabata"], ["sprints", "endurance", "hills", "intervals"],
             ["pyramid", "tabata", "sweetspot", "recovery"], ["hills", "sprints", "endurance", "pyramid"]]
        default:        // "fit": a bit of everything, getting harder
            [["first-ride", "intervals", "endurance", "recovery"], ["intervals", "endurance", "pyramid", "recovery"],
             ["pyramid", "sweetspot", "endurance", "tabata"], ["hills", "intervals", "sweetspot", "endurance"]]
        }
    }

    /// Program ids of week `w` (1-based).
    func sessions(week w: Int) -> [String] {
        Array(Self.template(aim)[max(0, min(Self.weeks, w) - 1)].prefix(max(1, min(4, perWeek))))
    }

    static func program(_ id: String) -> TrainingProgram? { TrainingProgram.presets.first { $0.id == id } }

    struct Progress: Equatable {
        /// Week we're in (1...weeks), or weeks + 1 once the plan is over.
        var week: Int
        /// Per week, per session: done?
        var done: [[Bool]]
        /// Next session to ride: week + index, nil when the plan is complete or over.
        var next: (week: Int, index: Int)?
        var doneCount: Int { done.joined().filter { $0 }.count }
        var total: Int { done.joined().count }
        var finished: Bool { week > TrainingPlan.weeks }

        static func == (a: Progress, b: Progress) -> Bool {
            a.week == b.week && a.done == b.done && a.next?.week == b.next?.week && a.next?.index == b.next?.index
        }
    }

    /// A ride counts for a planned session when it's that program, in that plan week, and long enough
    /// (finished, or at least 2/3 of the workout). Each ride fills one session.
    func progress(_ rides: [Ride], now: Date = .now, calendar cal: Calendar = .current) -> Progress {
        let weekStarts = (0...Self.weeks).map { cal.date(byAdding: .day, value: 7 * $0, to: start)! }
        let elapsedWeeks = now < start ? 1 : (cal.dateComponents([.day], from: start, to: now).day! / 7 + 1)
        var used = Set<UUID>()
        var done: [[Bool]] = []
        for w in 1...Self.weeks {
            let range = weekStarts[w - 1]..<weekStarts[w]
            done.append(sessions(week: w).map { id in
                let need = (Self.program(id)?.totalSeconds ?? 0) * 2 / 3
                guard let ride = rides.first(where: { !used.contains($0.id) && $0.programId == id && range.contains($0.date)
                    && ($0.completedProgram == true || $0.duration >= need) }) else { return false }
                used.insert(ride.id)
                return true
            })
        }
        let week = min(elapsedWeeks, Self.weeks + 1)
        var next: (week: Int, index: Int)?
        if week <= Self.weeks {
            // Missed sessions of earlier weeks stay missed; the next one is the first open one from this week on.
            outer: for w in week...Self.weeks {
                for (i, d) in done[w - 1].enumerated() where !d { next = (w, i); break outer }
            }
        }
        return Progress(week: week, done: done, next: next)
    }

    // MARK: - Storage

    static func load() -> TrainingPlan? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(TrainingPlan.self, from: $0) }
    }

    func save() {
        UserDefaults.standard.set(try? JSONEncoder().encode(self), forKey: Self.key)
        scheduleReminders()
    }

    static func end() {
        UserDefaults.standard.removeObject(forKey: key)
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: (1...7).map { "plan-\($0)" })
    }

    /// Start of the week containing `date` – plans start on the current week, so riding today already counts.
    static func weekStart(_ date: Date = .now, _ cal: Calendar = .current) -> Date {
        cal.dateInterval(of: .weekOfYear, for: date)!.start
    }

    // MARK: - Reminders

    /// One weekly local notification per planned day, at the chosen time; removed when the plan ends.
    func scheduleReminders() {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: (1...7).map { "plan-\($0)" })
        guard reminders else { return }
        for day in days {
            let content = UNMutableNotificationContent()
            content.title = String(localized: "Trainingstag")
            content.body = String(localized: "Dein Plan wartet: die nächste Einheit ist bereit. Los geht's!")
            content.sound = .default
            var c = DateComponents()
            c.weekday = day; c.hour = hour; c.minute = minute
            center.add(UNNotificationRequest(identifier: "plan-\(day)", content: content,
                                             trigger: UNCalendarNotificationTrigger(dateMatching: c, repeats: true)))
        }
    }
}
