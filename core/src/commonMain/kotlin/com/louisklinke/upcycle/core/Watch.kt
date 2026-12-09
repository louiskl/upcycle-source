// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.
package com.louisklinke.upcycle.core

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json

/**
 * Phone ↔ watch (Wear OS) messages and the watch's own rules, the same as the Apple Watch
 * (`Shared/WatchRideRules.swift`, `WatchLink.swift`). Times are seconds since 1970.
 */
object WatchRules {
    /** Phone quiet this long during a ride (killed app, out of range) → the watch ends it. */
    const val ABANDON_AFTER = 10 * 60.0
    /** Warm-up = live heart rate for the phone's start screen; never longer than this. */
    const val WARMUP_MAX = 15 * 60.0
    /** Phone silent this long → nobody needs the warm-up. */
    const val WARMUP_PHONE_SILENCE = 30.0
    /** The watch's summary closes by itself after this long. */
    const val SUMMARY_MAX = 120.0
    /** A "start"/"pause" wish older than this is stale (arrived late, e.g. watch was out of reach). */
    const val WISH_FRESHNESS = 120.0

    fun isFresh(at: Double?, now: Double): Boolean = at == null || now - at <= WISH_FRESHNESS

    /** "Ride over" counts whenever it was sent after this ride started, even if it arrives late. */
    fun acceptsEnd(sentAt: Double, rideStart: Double?): Boolean = rideStart != null && sentAt > rideStart

    /** The phone was part of this ride and went silent. A ride started on the watch alone is never cut short. */
    fun isAbandoned(lastContact: Double, rideStart: Double?, now: Double): Boolean =
        rideStart != null && lastContact > rideStart && now - lastContact > ABANDON_AFTER

    fun endsWarmup(started: Double, phoneWants: Boolean?, lastContact: Double, now: Double): Boolean =
        now - started > WARMUP_MAX || phoneWants == false || now - maxOf(lastContact, started) > WARMUP_PHONE_SILENCE

    /** Heartbeat every 2 s. Only "idle" is repeated (with its time): an old "running" must not undo a pause on the watch. */
    fun heartbeat(desired: String, desiredAt: Double, bikeConnected: Boolean, warmup: Boolean): WatchState =
        if (desired == "idle") WatchState(desired, desiredAt, bikeConnected, warmup) else WatchState(null, null, bikeConnected, warmup)

    /** Only a heartbeat from a phone that is in a ride keeps a watch ride alive. */
    fun isRideContact(s: WatchState): Boolean = s.warmup != null && s.desired != "idle"
}

/** Phone → watch: what the phone wants (`idle`/`running`/`paused` + when) and whether a bike is there. */
@Serializable
data class WatchState(val desired: String? = null, val at: Double? = null, val bikeConnected: Boolean = false, val warmup: Boolean? = null,
                      val equipment: String = "bike")

/** Phone → watch, every second of a ride. */
@Serializable
data class WatchLive(
    val elapsed: Int, val paused: Boolean, val watts: Int, val cadence: Int, val speedKmh: Double, val distanceKm: Double,
    val resistance: Int, val imperial: Boolean, val zones: List<Int>, val step: String? = null, val stepRemaining: Int = 0,
    /** Device kind (`bike`, `treadmill`, …) so the watch labels values like the phone. */
    val equipment: String = "bike",
    /** Treadmill hill in %. */
    val incline: Double = 0.0,
)

/** Phone → watch at the end of a ride. */
@Serializable
data class WatchSummary(val name: String, val seconds: Int, val distanceKm: Double, val avgWatts: Int, val kcal: Int, val avgHeartRate: Int, val imperial: Boolean)

/** Watch → phone: heart rate, or a button (`pause`, `resume`, `end`). */
@Serializable
data class WatchToPhone(val hr: Int? = null, val command: String? = null)

object WatchPaths {
    const val STATE = "/upcycle/state"
    const val LIVE = "/upcycle/live"
    const val SUMMARY = "/upcycle/summary"
    const val FROM_WATCH = "/upcycle/watch"
    val json = Json { ignoreUnknownKeys = true; encodeDefaults = false }
}
