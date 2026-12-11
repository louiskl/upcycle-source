// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import Foundation

/// When the watch ends a ride on its own. Pure rules, so the iPhone tests can check them.
enum WatchRideRules {
    /// iPhone quiet this long during a ride (killed app, out of range) → the watch ends it.
    static let abandonAfter: TimeInterval = 10 * 60
    /// A "start"/"pause" wish older than this is stale.
    static let wishFreshness: TimeInterval = 120

    /// "Ride over" from the iPhone counts whenever it was sent after this ride started, even
    /// if it arrives late (watch was out of reach). Older ones belong to an earlier ride.
    static func acceptsEnd(sentAt: Date, rideStart: Date?) -> Bool {
        guard let rideStart else { return false }
        return sentAt > rideStart
    }

    /// "Ended" from the watch ends the iPhone ride only if the watch was riding (running or paused). Right after
    /// "ready" it is the warm-up session ending on the way to the ride session (or failing to start in the
    /// background), not the rider: that cut rides short seconds after the start (tester report 10.12.2026).
    static func phoneFollowsEnd(previousWatchState: String?) -> Bool {
        previousWatchState == "running" || previousWatchState == "paused"
    }

    /// The iPhone was part of this ride and has gone silent: end it rather than leave a
    /// workout running for hours. A ride started on the watch alone is never cut short.
    static func isAbandoned(lastContact: Date, rideStart: Date?, now: Date) -> Bool {
        guard let rideStart, lastContact > rideStart else { return false }
        return now.timeIntervalSince(lastContact) > abandonAfter
    }

    /// From when the time after the iPhone stopped shouldn't count: only if it's a real gap.
    static func idleSince(_ date: Date, rideStart: Date?, now: Date) -> Date? {
        guard let rideStart, date > rideStart, now.timeIntervalSince(date) > 30 else { return nil }
        return date
    }

    /// The iPhone's heartbeat (every 2 s). It repeats the last "ride over" together with the
    /// time it was said: the one-off end message can be late or lost while the watch app is in
    /// the background, and without a time the watch ignores it - so the watch kept riding while
    /// the heartbeat kept it from ever counting the iPhone as gone (tester report 30.11.2026).
    /// Only "idle" is repeated: an old "running" must not undo a pause made on the watch.
    static func heartbeat(desired: String, desiredAt: Date, bikeConnected: Bool, warmup: Bool) -> [String: Any] {
        var m: [String: Any] = ["bikeConnected": bikeConnected, "warmup": warmup]
        if desired == "idle" {
            m["desired"] = desired
            m["at"] = desiredAt.timeIntervalSince1970
        }
        return m
    }

    /// A heartbeat from an iPhone that is in a ride (running or paused). Only these keep a
    /// ride alive: after the iPhone app was closed and reopened mid-ride, its heartbeat says
    /// "idle" and the watch ends the ride after `abandonAfter` instead of running for hours.
    static func isRideContact(_ message: [String: Any]) -> Bool {
        message["warmup"] != nil && message["desired"] as? String != "idle"
    }

    // MARK: - Warm-up and summary: the watch follows the iPhone

    /// Warm-up = a hidden session only for live heart rate on the iPhone's start screen.
    /// watchOS shows it as a running workout, so it never outlives its purpose.
    static let warmupMax: TimeInterval = 15 * 60
    /// iPhone silent this long (app closed, out of range) → no one needs the warm-up.
    static let warmupPhoneSilence: TimeInterval = 30
    /// The watch's ride summary closes by itself after this long.
    static let summaryMax: TimeInterval = 120

    /// `phoneWants`: the iPhone's latest wish (nil = never said, e.g. watch opened by hand).
    static func endsWarmup(started: Date, phoneWants: Bool?, lastContact: Date, now: Date) -> Bool {
        if now.timeIntervalSince(started) > warmupMax { return true }
        if phoneWants == false { return true }
        return now.timeIntervalSince(max(lastContact, started)) > warmupPhoneSilence
    }

    /// Opening the watch app by hand starts a warm-up only while the iPhone asks for one.
    static func startsWarmupOnOpen(phoneWants: Bool?, lastContact: Date, now: Date) -> Bool {
        phoneWants == true && now.timeIntervalSince(lastContact) < 10
    }
}
