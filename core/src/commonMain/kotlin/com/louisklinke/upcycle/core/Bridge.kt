// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.
package com.louisklinke.upcycle.core

/**
 * The FTMS bridge's packets: the phone acts as a standard smart trainer ("Upcycle Bike") for cycling
 * apps (iOS: `FTMSPeripheralManager.swift`, where these are private). Services: FTMS 1826 (feature 2ACC,
 * indoor bike data 2AD2, status 2AD3, resistance range 2AD6, power range 2AD8, control point 2AD9),
 * Cycling Power 1818 (2A63, 2A65, 2A5D), Heart Rate 180D (2A37). Notifications every 0.5 s.
 * Treadmill: the FTMS service also sends Treadmill Data 2ACD and takes the incline from the app; rower: Rower
 * Data 2AD1 (as QZ's virtual treadmill/rower, so running and rowing modes of apps like MyWhoosh find them).
 */
object FtmsBridge {
    const val NOTIFY_INTERVAL = 0.5

    /** Indoor Bike Data: speed, cadence, total distance, power, heart rate (if > 0). */
    fun indoorBikeData(cadence: Int, watts: Int, speedKmh: Double, distanceKm: Double, heartRate: Int): ByteArray {
        val withHr = heartRate > 0
        val flags = (1 shl 2) or (1 shl 4) or (1 shl 6) or (if (withHr) 1 shl 9 else 0)
        val distance = clampLong(swiftRound(distanceKm * 1000.0), 0, 0xFFFFFFFF)
        var p = le16(flags) +
            le16(clampLong(swiftRound(speedKmh * 100.0), 0, 65535).toInt()) +
            le16((cadence * 2).coerceIn(0, 65535)) +
            le(distance and 0xFFFFFF, 3) +
            le16(watts.coerceIn(-32768, 32767))
        if (withHr) p += heartRate.coerceIn(0, 255).toByte()
        return p
    }

    /**
     * Fitness Machine Feature (2ACC), 4 + 4 bytes. Always: average speed, cadence, total distance, resistance level,
     * power; settable resistance, power, simulation. Treadmill adds inclination + heart rate and a settable incline;
     * rower adds pace + heart rate.
     */
    fun features(kind: Equipment): ByteArray {
        var f = (1L shl 0) or (1L shl 1) or (1L shl 2) or (1L shl 7) or (1L shl 14)
        var t = (1L shl 2) or (1L shl 3) or (1L shl 13)
        when (kind) {
            Equipment.treadmill -> { f = f or (1L shl 3) or (1L shl 10); t = t or (1L shl 1) }
            Equipment.rower -> f = f or (1L shl 5) or (1L shl 10)
            else -> {}
        }
        return le(f, 4) + le(t, 4)
    }

    /** Treadmill Data (2ACD): speed (0.01 km/h), total distance (m), incline (0.1 %) + ramp angle (0.1°), heart rate. */
    fun treadmillData(speedKmh: Double, distanceKm: Double, inclinePercent: Double, heartRate: Int): ByteArray {
        val withHr = heartRate > 0
        val flags = (1 shl 2) or (1 shl 3) or (if (withHr) 1 shl 8 else 0)
        val ramp = kotlin.math.atan(inclinePercent / 100.0) * 180.0 / kotlin.math.PI
        var p = le16(flags) + le16(clampLong(swiftRound(speedKmh * 100.0), 0, 65535).toInt()) +
            le(clampLong(swiftRound(distanceKm * 1000.0), 0, 0xFFFFFF), 3) +
            le16(swiftRound(inclinePercent * 10.0).toInt().coerceIn(-32768, 32767)) +
            le16(swiftRound(ramp * 10.0).toInt().coerceIn(-32768, 32767))
        if (withHr) p += heartRate.coerceIn(0, 255).toByte()
        return p
    }

    /**
     * Rower Data (2AD1): stroke rate (0.5 /min) + stroke count (MyWhoosh moves the avatar's arms by the count),
     * total distance (m), pace (s / 500 m), power, heart rate.
     */
    fun rowerData(strokeRate: Int, strokes: Int, distanceKm: Double, speedKmh: Double, watts: Int, heartRate: Int): ByteArray {
        val withHr = heartRate > 0
        val flags = (1 shl 2) or (1 shl 3) or (1 shl 5) or (if (withHr) 1 shl 9 else 0)
        val pace = if (speedKmh < 0.5) 0 else clampLong(swiftRound(1800.0 / speedKmh), 0, 65535).toInt()
        var p = le16(flags) + bytesOf((strokeRate * 2).coerceIn(0, 255)) + le16(strokes and 0xFFFF) +
            le(clampLong(swiftRound(distanceKm * 1000.0), 0, 0xFFFFFF), 3) + le16(pace) + le16(watts.coerceIn(-32768, 32767))
        if (withHr) p += heartRate.coerceIn(0, 255).toByte()
        return p
    }

    /** Supported Inclination Range (2AD5): min, max (sint16, 0.1 %), step (uint16, 0.1 %). */
    fun inclinationRange(min: Double, max: Double): ByteArray =
        le16(swiftRound(min * 10).toInt()) + le16(swiftRound(max * 10).toInt()) + le16(5)

    /**
     * Control point on a treadmill: the app may set the hill (03 target inclination in 0.1 %, or 11 simulation
     * grade in 0.01 %, which MyWhoosh and Zwift send). Belt safety: speed (02) is refused, the belt only changes
     * speed on the runner's own tap; resistance and power make no sense here either.
     */
    fun treadmillControlPoint(data: ByteArray): ControlPointResult? {
        if (data.isEmpty()) return null
        val op = data.u(0)
        var result = 0x01
        var incline: Double? = null
        when (op) {
            0x00, 0x01, 0x07, 0x08 -> {}
            0x03 -> if (data.size >= 3) incline = data.s16le(1) / 10.0 else result = 0x03
            0x11 -> if (data.size >= 5) incline = data.s16le(3) / 100.0 else result = 0x03
            else -> result = 0x02
        }
        return ControlPointResult(bytesOf(0x80, op, result), incline = incline)
    }

    /** Cycling Power Measurement with crank revolution data. */
    fun cyclingPower(watts: Int, crankRevs: Int, lastCrankEventTime: Int): ByteArray =
        le16(1 shl 5) + le16(watts.coerceIn(-32768, 32767)) + le16(crankRevs) + le16(lastCrankEventTime)

    fun heartRate(bpm: Int): ByteArray = bytesOf(0x00, bpm.coerceIn(0, 255))

    /**
     * Running Speed and Cadence Measurement (service 1814, 2A53) for running apps on a treadmill: speed in
     * 1/256 m/s, steps per minute, total distance in 0.1 m; "running" above 7 km/h.
     */
    fun runningSpeedCadence(speedKmh: Double, cadence: Int, distanceKm: Double): ByteArray {
        val flags = (1 shl 1) or (if (speedKmh >= 7.0) 1 shl 2 else 0)
        return bytesOf(flags) + le16(clampLong(swiftRound(speedKmh / 3.6 * 256), 0, 65535).toInt()) + bytesOf(cadence.coerceIn(0, 255)) +
            le(clampLong(swiftRound(distanceKm * 10_000), 0, 0xFFFFFFFF), 4)
    }
    /** RSC Feature (2A54): total distance supported. */
    val rscFeature = le16(1 shl 1)

    private fun clampLong(x: Double, lo: Long, hi: Long): Long = when {
        x <= lo -> lo
        x >= hi -> hi
        else -> x.toLong()
    }

    /** Result of a control point write: the indication to send back and what the app should do. */
    data class ControlPointResult(val response: ByteArray, val level: Int? = null, val targetWatts: Int? = null, val incline: Double? = null)

    /**
     * Control point write from the cycling app. `ergHandler`: the app runs ERG itself (then 05 gives the
     * target watts); otherwise 05 is mapped to a level from `cadence`.
     */
    fun controlPoint(data: ByteArray, settings: RideSettings, cadence: Int, ergHandler: Boolean): ControlPointResult? {
        if (data.isEmpty()) return null
        val op = data.u(0)
        var result = 0x01
        var level: Int? = null
        var target: Int? = null
        when (op) {
            0x00, 0x01, 0x07, 0x08 -> {}   // request control, reset, start/resume, stop/pause
            0x04 -> if (data.size >= 2) level = (data.u(1) / 10).coerceIn(1, MAX_RESISTANCE)   // 0.1 units
            0x05 -> if (data.size >= 3) {
                val w = data.s16le(1)
                if (ergHandler) target = w else level = levelForWatts(w, cadence)
            }
            0x11 -> if (data.size >= 5) level = levelForGrade(data.s16le(3) / 100.0, settings)
            else -> result = 0x02   // op code not supported
        }
        return ControlPointResult(bytesOf(0x80, op, result), level, target)
    }

    /** Simulated grade → level, around the rider's flat level. */
    fun levelForGrade(percentGrade: Double, s: RideSettings): Int =
        (s.flatResistance.toDouble() + percentGrade * s.gradeSlope).roundedInt().coerceAtLeast(s.minResistance).coerceAtMost(MAX_RESISTANCE)

    /** Rough ERG without an ERG handler: level whose power at the current cadence is closest. */
    fun levelForWatts(watts: Int, cadence: Int): Int {
        if (watts <= 0) return 1
        return (watts.toDouble() / (maxOf(cadence, 60).toDouble() * 0.09)).roundedInt().coerceIn(1, MAX_RESISTANCE)
    }
}

/** Cumulative crank revolutions + last event time (1/1024 s) for Cycling Power, advanced every notify. */
class CrankCounter {
    var revolutions = 0; private set
    var lastEventTime = 0; private set
    private var fraction = 0.0

    fun advance(cadence: Int, interval: Double = FtmsBridge.NOTIFY_INTERVAL) {
        if (cadence <= 0) return
        fraction += cadence / 60.0 * interval
        val whole = fraction.toInt()
        if (whole <= 0) return
        fraction -= whole
        revolutions = (revolutions + whole) and 0xFFFF
        val ticks = (60.0 / cadence * whole * 1024.0).roundedInt().coerceIn(0, 65535)
        lastEventTime = (lastEventTime + ticks) and 0xFFFF
    }
}
