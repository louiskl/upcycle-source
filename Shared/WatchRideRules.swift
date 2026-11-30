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
