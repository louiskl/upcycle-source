// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.
package com.louisklinke.upcycle.core

import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min

/** The rider's calibration (iOS: `BridgeSettings.swift`, stored in UserDefaults). See there for why these defaults. */
data class RideSettings(
    /** Resistance level on flat ground (0 % grade). */
    val flatResistance: Int = 12,
    /** Resistance levels per percent of grade. */
    val gradeSlope: Double = 2.0,
    /** Watts per (level × rpm) for bikes without a power meter. */
    val powerFactor: Double = 0.16,
    /** Never below this level, even downhill. */
    val minResistance: Int = 2,
    /** Functional threshold power. */
    val ftp: Int = 150,
)

object PowerModel {
    /** P ≈ factor × level × cadence (magnetic brake torque scales with the level). */
    fun estimatedWatts(level: Int, cadence: Int, factor: Double): Int =
        if (cadence == 0) 0 else (factor * level.toDouble() * cadence.toDouble()).roundedInt()

    /** Kilometres covered at `speedKmh` since the previous reading `dt` seconds ago; gaps over 2 s count as 2 s. */
    fun distanceStep(speedKmh: Double, dt: Double?): Double = if (dt == null) 0.0 else speedKmh * min(max(dt, 0.0), 2.0) / 3600

    /** Inverse of `estimatedWatts`: the level that gives `watts` at this cadence. */
    fun ergLevel(watts: Int, cadence: Double, factor: Double, minLevel: Int): Int {
        if (cadence <= 0 || factor <= 0) return minLevel
        return (watts.toDouble() / (factor * cadence)).roundedInt().coerceIn(minLevel, MAX_RESISTANCE)
    }
}

/**
 * What `BikeManager.handle` does with every reading: fills in what the bike doesn't report (watts from
 * level × cadence, speed from cadence, distance from speed), keeps the ride distance starting at 0, and
 * adopts a level the rider set on the bike's own console. Times in seconds (any monotonic clock).
 */
class Telemetry(var targetResistance: Int = RideSettings().flatResistance) {
    var cadence = 0; private set
    var watts = 0; private set
    var speedKmh = 0.0; private set
    var distanceKm = 0.0; private set
    /** What the bike reports back, app scale. */
    var resistance = 1; private set
    /** Machine kind of the last reading. */
    var equipment = Equipment.bike; private set
    /** Treadmill incline in percent, if the machine reports it. */
    var inclinePercent: Double? = null; private set
    /** Rower stroke count since power-on, if reported. */
    var strokes: Int? = null; private set
    /** Rider weight for treadmill watts (kg). */
    var weightKg = 75.0

    private var lastTargetChange = Double.NEGATIVE_INFINITY
    private var distanceBase = 0.0
    private var distanceCarry = 0.0
    private var baseOnFirstOdometer = false
    private var lastRawDistance = 0.0
    private var bikeHasOdometer = false
    private var bikeHasSpeed = false
    private var lastReadingAt: Double? = null

    /** "Training starten": distance counts from zero (plus `carryKm` of a resumed ride). */
    fun startSession(carryKm: Double = 0.0, connected: Boolean = true) {
        distanceBase = lastRawDistance
        distanceCarry = carryKm
        distanceKm = carryKm
        baseOnFirstOdometer = !connected
    }

    /** Sets the target; returns the clamped level if it changed (send it to the driver). */
    fun requestResistance(level: Int, now: Double): Int? {
        val clamped = level.coerceIn(1, MAX_RESISTANCE)
        if (clamped == targetResistance) return null
        targetResistance = clamped
        lastTargetChange = now
        return clamped
    }

    /** Disconnected: the next bike may have other fields. */
    fun reset() {
        equipment = Equipment.bike; inclinePercent = null; strokes = null
        bikeHasOdometer = false
        bikeHasSpeed = false
        lastReadingAt = null
    }

    fun handle(r: BikeReading, now: Double, powerFactor: Double) {
        val level = r.level ?: targetResistance
        equipment = r.equipment
        inclinePercent = r.inclinePercent
        if (r.strokes != null) strokes = r.strokes
        // Treadmill: walking/running power from speed, hill and weight; everything else: level × cadence.
        watts = r.watts ?: if (r.equipment == Equipment.treadmill) TreadmillModel.watts(r.speedKmh ?: 0.0, r.inclinePercent ?: 0.0, weightKg)
            else PowerModel.estimatedWatts(level, r.cadence, powerFactor)
        cadence = r.cadence
        if (r.speedKmh != null) {
            bikeHasSpeed = true
            speedKmh = r.speedKmh
        } else if (!bikeHasSpeed) {
            speedKmh = BikeLevels.speed(r.cadence)
        }
        val raw = r.distanceKm
        if (raw != null) {
            bikeHasOdometer = true
            lastRawDistance = raw
            if (baseOnFirstOdometer) { distanceBase = raw; baseOnFirstOdometer = false }
            // Odometers run since power-on; a drop means the bike was reset.
            if (raw < distanceBase) distanceBase = 0.0
            distanceKm = distanceCarry + raw - distanceBase
        } else if (!bikeHasOdometer) {
            lastRawDistance += PowerModel.distanceStep(speedKmh, lastReadingAt?.let { now - it })
            distanceKm = distanceCarry + max(0.0, lastRawDistance - distanceBase)
        }
        lastReadingAt = now
        val reported = r.level ?: return
        resistance = reported
        // The rider used the bike's console: adopt it instead of fighting it.
        if (reported != targetResistance && reported in 1..MAX_RESISTANCE && now - lastTargetChange > 3) targetResistance = reported
    }
}

/**
 * ERG: hold a target power. Bikes that regulate themselves get the target once; estimated-power bikes
 * get the level computed (from a 3 s cadence average); measured-power bikes get ±1 level every 2 s
 * while clearly off target. Call `tick` once a second.
 */
class ErgController {
    sealed class Action {
        data class SetLevel(val level: Int) : Action()
        data class Step(val delta: Int) : Action()
    }

    var targetWatts: Int? = null; private set
    private var bikeRegulates = false
    private val cadenceHistory = ArrayDeque<Int>()
    private var lastStep = Double.NEGATIVE_INFINITY

    val isActive get() = targetWatts != null

    /** null = off. `bikeSetTargetPower` returns whether the bike regulates itself (FTMS 05). */
    fun set(watts: Int?, bikeSetTargetPower: (Int) -> Boolean) {
        val clamped = watts?.coerceIn(30, 1500)
        if (clamped == targetWatts) return
        targetWatts = clamped
        bikeRegulates = if (clamped == null) false else bikeSetTargetPower(clamped)
    }

    fun tick(cadence: Int, watts: Int, measuresPower: Boolean, now: Double, settings: RideSettings): Action? {
        val target = targetWatts ?: return null
        if (bikeRegulates) return null
        cadenceHistory.addLast(cadence)
        if (cadenceHistory.size > 3) cadenceHistory.removeFirst()
        // Not pedalling: keep the level, don't slam it to max.
        if (cadence <= 20) return null
        val avg = cadenceHistory.sum().toDouble() / cadenceHistory.size
        if (!measuresPower) return Action.SetLevel(PowerModel.ergLevel(target, avg, settings.powerFactor, settings.minResistance))
        if (now - lastStep < 2) return null
        val error = target - watts
        if (abs(error) <= max(10, target / 12)) return null
        lastStep = now
        return Action.Step(if (error > 0) 1 else -1)
    }
}
