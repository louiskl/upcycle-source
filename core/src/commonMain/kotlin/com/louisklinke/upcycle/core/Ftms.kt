// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.
package com.louisklinke.upcycle.core

import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow

/** The app's resistance scale; drivers map it onto their bike's own range. */
const val MAX_RESISTANCE = 32

/** What kind of machine it is. Values are the stored/serialised names (rides, watch, widgets). */
enum class Equipment {
    bike, treadmill, rower, elliptical;

    /** The UI says "ride" for bikes and "workout" for the rest; cadence means rpm, steps/min or strokes/min. */
    val cadenceUnit get() = when (this) { bike -> "rpm"; rower -> "spm"; else -> "spm" }

    /** Program steps say "Einfahren"/"Ausfahren" (cycling words, string keys); other machines show neutral ones. */
    fun stepName(name: String) = if (this == bike) name else when (name) { "Einfahren" -> "Aufwärmen"; "Ausfahren" -> "Abkühlen"; else -> name }

    companion object {
        fun of(name: String?): Equipment = entries.firstOrNull { it.name == name } ?: bike
    }
}

/**
 * One telemetry update. `null` means the machine doesn't report that value. Level in app levels 1...32.
 * `cadence`: bike rpm, rower strokes/min, elliptical and treadmill steps/min (treadmill: estimated from speed).
 */
data class BikeReading(
    val cadence: Int,
    val watts: Int? = null,
    val speedKmh: Double? = null,
    val level: Int? = null,
    val distanceKm: Double? = null,
    val equipment: Equipment = Equipment.bike,
    /** Treadmill/elliptical incline in percent. */
    val inclinePercent: Double? = null,
    /** Rower: strokes since start. */
    val strokes: Int? = null,
)

/** Cadence sensor / power meter next to the bike (iOS `ExtraSensors.merge`): their values replace only their own fields. */
fun BikeReading.withSensors(cadence: Int?, watts: Int?): BikeReading =
    copy(cadence = cadence ?: this.cadence, watts = watts ?: this.watts)

data class BikeCapabilities(
    val measuresPower: Boolean = false,
    val canSetResistance: Boolean = true,
    val canSetTargetPower: Boolean = false,
    /** Treadmill: belt speed (only ever on the rider's tap, never by a program – safety). */
    val canSetSpeed: Boolean = false,
    val canSetIncline: Boolean = false,
    val speedRange: ClosedFloatingPointRange<Double> = 1.0..16.0,
    val inclineRange: ClosedFloatingPointRange<Double> = 0.0..15.0,
)

/**
 * Treadmill numbers the machine doesn't send: steps/min and watts from speed and incline.
 * Watts: horizontal work from the ACSM running/walking oxygen cost (QZ `treadmill::wattsCalc`, alancouzens.com) plus the
 * vertical work of climbing the incline (m·g·v·grade). Cadence: typical step rates, so "moving" means cadence > 0 as on a bike.
 */
object TreadmillModel {
    fun watts(speedKmh: Double, inclinePercent: Double, weightKg: Double): Int {
        if (speedKmh <= 0.3) return 0
        val vo2 = 3.5 * speedKmh                          // ml/kg/min (210 / pace min/km)
        val horizontal = 75.0 * vo2 * weightKg / 1000.0
        val vertical = 9.81 * weightKg * (speedKmh / 3.6) * (inclinePercent.coerceAtLeast(0.0) / 100.0)
        return (horizontal + vertical).roundedInt()
    }

    fun cadence(speedKmh: Double): Int = when {
        speedKmh <= 0.3 -> 0
        speedKmh < 7.0 -> (90 + 5 * speedKmh).roundedInt()     // walking: ~100–125 steps/min
        else -> (150 + 1.5 * speedKmh).roundedInt()            // running: ~160–175 steps/min
    }

    /** Pace in seconds per km (or per mile with `perKm` = 1.609344); null when standing. */
    fun pace(speedKmh: Double, perKm: Double = 1.0): Int? = if (speedKmh < 0.5) null else (3600.0 * perKm / speedKmh).roundedInt()
}

/** Rowing: the Concept2 relation between split and watts, and split ↔ speed. */
object RowerModel {
    /** Seconds per 500 m → watts: 2.80 / (s per m)³. */
    fun watts(splitSeconds: Double): Int = if (splitSeconds <= 0) 0 else (2.80 / (splitSeconds / 500.0).let { it * it * it }).roundedInt()
    fun speed(splitSeconds: Double): Double = if (splitSeconds <= 0 || splitSeconds >= 65535) 0.0 else 1800.0 / splitSeconds
    fun split(speedKmh: Double): Int? = if (speedKmh < 0.5) null else (1800.0 / speedKmh).roundedInt()
}

object BikeLevels {
    /** App level 1...32 ↔ a bike's own range lo...hi, linear (same mapping as FTMS). */
    fun device(app: Int, lo: Int, hi: Int): Int =
        ResistanceRange(lo.toDouble(), hi.toDouble(), 1.0).deviceValue(app, MAX_RESISTANCE).toInt()

    /** Clamped first: the FTMS mapper treats values far above the range as ×10. */
    fun app(device: Int, lo: Int, hi: Int): Int =
        ResistanceRange(lo.toDouble(), hi.toDouble(), 1.0).appLevel(device.coerceIn(lo, hi).toDouble(), MAX_RESISTANCE)

    /** Bikes without a speed sensor: km/h from cadence. */
    fun speed(cadence: Int): Double = 0.37497622 * cadence
}

// ---------------------------------------------------------------- FTMS (0x1826), spec docs/protocols/ftms.md

object FtmsUuid {
    const val SERVICE = "1826"
    const val FEATURE = "2ACC"
    const val TREADMILL_DATA = "2ACD"
    const val CROSS_TRAINER_DATA = "2ACE"
    const val ROWER_DATA = "2AD1"
    const val INDOOR_BIKE_DATA = "2AD2"
    const val SPEED_RANGE = "2AD4"
    const val INCLINE_RANGE = "2AD5"
    const val RESISTANCE_RANGE = "2AD6"
    const val CONTROL_POINT = "2AD9"
}

data class ResistanceRange(val min: Double, val max: Double, val step: Double) {
    /** App level 1...appMax → device value, snapped to the device's step. */
    fun deviceValue(level: Int, appMax: Int): Double {
        val t = (level - 1).toDouble() / (appMax - 1).toDouble()
        val raw = min + t * (max - min)
        val snapped = if (step > 0) swiftRound(raw / step) * step else raw
        return min(max(snapped, min), max)
    }

    /** Device value → app level. A value far above the range is read as ×10. */
    fun appLevel(value: Double, appMax: Int): Int {
        val v = if (value > max * 1.5) value / 10 else value
        if (!(max > min)) return 1
        val t = (v - min) / (max - min)
        return (1 + t * (appMax - 1)).roundedInt().coerceIn(1, appMax)
    }
}

data class IndoorBikeData(
    val speedKmh: Double? = null,
    val cadence: Double? = null,
    val distanceMeters: Int? = null,
    val resistance: Double? = null,
    val power: Int? = null,
    val heartRate: Int? = null,
) {
    /** Bikes that split their data over two packets ("More Data") send cadence, power and level in only one:
     *  keep the other packet's values instead of dropping to 0 or an estimate (Horizon GR7, 11.12.2026). */
    fun heldFrom(prev: IndoorBikeData?): IndoorBikeData = if (prev == null) this
        else copy(cadence = cadence ?: prev.cadence, resistance = resistance ?: prev.resistance, power = power ?: prev.power)
}

/** One packet of treadmill, rower or cross trainer data. */
data class MachineData(
    val speedKmh: Double? = null,
    val cadence: Double? = null,
    val distanceMeters: Int? = null,
    val inclinePercent: Double? = null,
    val power: Int? = null,
    val resistance: Double? = null,
    val heartRate: Int? = null,
    val strokes: Int? = null,
    val splitSeconds: Int? = null,
)

data class FtmsFeatures(
    val powerMeasurement: Boolean = false,
    val speedTarget: Boolean = false,
    val inclineTarget: Boolean = false,
    val resistanceTarget: Boolean = false,
    val powerTarget: Boolean = false,
    val simulation: Boolean = false,
)

/** Control point indication. result: 1 success, 2 not supported, 3 invalid parameter, 4 failed, 5 control not permitted. */
data class ControlPointResponse(val opcode: Int, val result: Int) {
    companion object {
        const val SUCCESS = 1
        const val CONTROL_NOT_PERMITTED = 5
    }
}

/** Little-endian reader that never crashes on short packets (`overran` tells). */
class ByteReader(private val b: ByteArray) {
    private var i = 0
    var overran = false
        private set

    private fun take(n: Int): Int? {
        if (i + n > b.size) { overran = true; return null }
        return i.also { i += n }
    }
    fun u8(): Int? = take(1)?.let { b.u(it) }
    fun u16(): Int? = take(2)?.let { b.u16le(it) }
    fun s16(): Int? = u16()?.toShort()?.toInt()
    fun u24(): Int? = take(3)?.let { b.u(it) or (b.u(it + 1) shl 8) or (b.u(it + 2) shl 16) }
    fun u32(): Long? = take(4)?.let { b.u32le(it) }
}

object FtmsParser {
    /** Indoor Bike Data (0x2AD2). Bit 0 ("More Data") = 0 means instantaneous speed IS present. */
    fun indoorBikeData(data: ByteArray): IndoorBikeData? {
        val r = ByteReader(data)
        val flags = r.u16() ?: return null
        fun has(bit: Int) = flags and (1 shl bit) != 0
        var speed: Double? = null; var cadence: Double? = null; var distance: Int? = null
        var resistance: Double? = null; var power: Int? = null; var hr: Int? = null
        if (!has(0)) speed = r.u16()?.let { it / 100.0 }
        if (has(1)) r.u16()                                   // average speed
        if (has(2)) cadence = r.u16()?.let { it / 2.0 }
        if (has(3)) r.u16()                                   // average cadence
        if (has(4)) distance = r.u24()
        if (has(5)) resistance = r.s16()?.toDouble()
        if (has(6)) power = r.s16()
        if (has(7)) r.s16()                                   // average power
        if (has(8)) { r.u16(); r.u16(); r.u8() }              // energy
        if (has(9)) hr = r.u8()
        if (r.overran) return null
        return IndoorBikeData(speed, cadence, distance, resistance, power, hr)
    }

    /** Treadmill Data (0x2ACD). */
    fun treadmillData(data: ByteArray): MachineData? {
        val r = ByteReader(data)
        val flags = r.u16() ?: return null
        fun has(bit: Int) = flags and (1 shl bit) != 0
        var speed: Double? = null; var distance: Int? = null; var incline: Double? = null; var hr: Int? = null; var power: Int? = null
        if (!has(0)) speed = r.u16()?.let { it / 100.0 }
        if (has(1)) r.u16()                                   // average speed
        if (has(2)) distance = r.u24()
        if (has(3)) { incline = r.s16()?.let { it / 10.0 }; r.s16() }   // inclination, ramp angle
        if (has(4)) { r.u16(); r.u16() }                      // elevation gain +/−
        if (has(5)) r.u8()                                    // instantaneous pace
        if (has(6)) r.u8()                                    // average pace
        if (has(7)) { r.u16(); r.u16(); r.u8() }              // energy
        if (has(8)) hr = r.u8()
        if (has(9)) r.u8()                                    // metabolic equivalent
        if (has(10)) r.u16()                                  // elapsed time
        if (has(11)) r.u16()                                  // remaining time
        if (has(12)) { r.s16(); power = r.s16() }             // force on belt, power output
        if (r.overran) return null
        return MachineData(speedKmh = speed, distanceMeters = distance, inclinePercent = incline?.takeIf { it > -100 }, power = power, heartRate = hr)
    }

    /** Rower Data (0x2AD1). Stroke rate in 0.5/min; pace in s/500 m. */
    fun rowerData(data: ByteArray): MachineData? {
        val r = ByteReader(data)
        val flags = r.u16() ?: return null
        fun has(bit: Int) = flags and (1 shl bit) != 0
        var rate: Double? = null; var strokes: Int? = null; var distance: Int? = null; var split: Int? = null
        var power: Int? = null; var resistance: Double? = null; var hr: Int? = null
        if (!has(0)) { rate = r.u8()?.let { it / 2.0 }; strokes = r.u16() }
        if (has(1)) r.u8()                                    // average stroke rate
        if (has(2)) distance = r.u24()
        if (has(3)) split = r.u16()
        if (has(4)) r.u16()                                   // average pace
        if (has(5)) power = r.s16()
        if (has(6)) r.s16()                                   // average power
        if (has(7)) resistance = r.s16()?.toDouble()
        if (has(8)) { r.u16(); r.u16(); r.u8() }
        if (has(9)) hr = r.u8()
        if (r.overran) return null
        return MachineData(speedKmh = split?.let { RowerModel.speed(it.toDouble()) }, cadence = rate, distanceMeters = distance,
            power = power, resistance = resistance, heartRate = hr, strokes = strokes, splitSeconds = split?.takeIf { it in 1..65534 })
    }

    /** Cross Trainer Data (0x2ACE): 24-bit flags. */
    fun crossTrainerData(data: ByteArray): MachineData? {
        val r = ByteReader(data)
        val flags = r.u24() ?: return null
        fun has(bit: Int) = flags and (1 shl bit) != 0
        var speed: Double? = null; var distance: Int? = null; var steps: Int? = null; var incline: Double? = null
        var resistance: Double? = null; var power: Int? = null; var hr: Int? = null
        if (!has(0)) speed = r.u16()?.let { it / 100.0 }
        if (has(1)) r.u16()
        if (has(2)) distance = r.u24()
        if (has(3)) { steps = r.u16(); r.u16() }              // steps per minute, average step rate
        if (has(4)) r.u16()                                   // stride count
        if (has(5)) { r.u16(); r.u16() }                      // elevation gain
        if (has(6)) { incline = r.s16()?.let { it / 10.0 }; r.s16() }
        if (has(7)) resistance = r.s16()?.toDouble()
        if (has(8)) power = r.s16()
        if (has(9)) r.s16()
        if (has(10)) { r.u16(); r.u16(); r.u8() }
        if (has(11)) hr = r.u8()
        if (r.overran) return null
        return MachineData(speedKmh = speed, cadence = steps?.toDouble(), distanceMeters = distance, inclinePercent = incline?.takeIf { it > -100 },
            power = power, resistance = resistance, heartRate = hr)
    }

    /** Supported Speed Range (0x2AD4, uint16 ×0.01 km/h) or Inclination Range (0x2AD5, sint16 ×0.1 %): min, max, step. */
    fun range(data: ByteArray, signed: Boolean, scale: Double): ResistanceRange? {
        val r = ByteReader(data)
        val lo = (if (signed) r.s16() else r.u16()) ?: return null
        val hi = (if (signed) r.s16() else r.u16()) ?: return null
        val step = r.u16() ?: return null
        if (hi <= lo) return null
        return ResistanceRange(lo * scale, hi * scale, step * scale)
    }

    /** Fitness Machine Feature (0x2ACC): uint32 machine features, uint32 target settings. */
    fun features(data: ByteArray): FtmsFeatures? {
        val r = ByteReader(data)
        val machine = r.u32() ?: return null
        val target = r.u32() ?: return null
        return FtmsFeatures(
            powerMeasurement = machine and (1L shl 14) != 0L,
            speedTarget = target and 1L != 0L,
            inclineTarget = target and (1L shl 1) != 0L,
            resistanceTarget = target and (1L shl 2) != 0L,
            powerTarget = target and (1L shl 3) != 0L,
            simulation = target and (1L shl 13) != 0L,
        )
    }

    /** Supported Resistance Level Range (0x2AD6): sint16 min, sint16 max, uint16 step, ×0.1. */
    fun resistanceRange(data: ByteArray): ResistanceRange? {
        val r = ByteReader(data)
        val lo = r.s16() ?: return null
        val hi = r.s16() ?: return null
        val step = r.u16() ?: return null
        if (hi <= lo) return null
        return ResistanceRange(lo / 10.0, hi / 10.0, step / 10.0)
    }

    fun controlPointResponse(data: ByteArray): ControlPointResponse? {
        if (data.size < 3 || data.u(0) != 0x80 || data.u(2) !in 1..5) return null
        return ControlPointResponse(data.u(1), data.u(2))
    }
}

/**
 * iConsole+ over FTMS (Hero iConsole+0406, Wilfried iConsole+0169, Build 38, 20.12.2026): data and the console's own level
 * come through, but `04 <level>` changes nothing and the app snaps back to the reported level. The console states its range in
 * the spec's 0.1 units (`0a 00 40 01 0a 00`), so it may want the spec's 0.1-unit command; another iConsole+ took the raw level
 * (QZ #4820). So: raw first (unchanged). If the reported level hasn't reached a sent level 4.5 s later, try the next
 * format: level × 10 in one byte, sint16 × 10, simulation grade. The first one the console follows stays for the connection;
 * after the last one it goes back to raw and stops trying. Only for iConsole+ names: other bikes never change.
 *
 * Simulation is steered, not sent once: Wilfried's console (Build 39, 22.12.2026) only moves on a grade, but by its own scale
 * (−3.5 % → level 32, +10 % → level 1), and adopting those levels made it jump between the two. So: never a negative grade,
 * start small, and change the grade step by step until the console reports the wanted level, then leave it alone.
 */
class FtmsLevelProbe {
    enum class Format { RAW, TIMES10, SINT16, SIMULATION }
    /** SWITCHED: send the level again in the new format. ADJUST: write `command` again now, the grade changed. */
    enum class Outcome { NONE, FOLLOWED, SWITCHED, ADJUST }

    var format = Format.RAW
        private set
    /** Simulation: the grade in percent sent for the current level. */
    var grade = 0.0
        private set
    private var done = false
    private var target: Double? = null
    private var before = 0.0
    private var since = 0.0

    // Simulation only.
    private var perLevel = START_PER_LEVEL
    private var steering = false
    private var landed = false
    private var lastLevel = 0.0
    private var lastUp: Boolean? = null
    private var flips = 0

    /** A sent level waits for the console (also across a format switch until the resend): its old level must not
     *  count as "rider turned the knob", or the app snaps back to it. In simulation always: the level is the console's own. */
    val waiting get() = target != null

    /** Call before `command`: this level (device units) goes out now; `reported` = what the console says now. */
    fun sent(device: Double, reported: Double?, now: Double) {
        if (format == Format.SIMULATION) return aim(device, now)
        if (done || reported == null) return
        if (target == null) {
            if (abs(reported - device) < 0.5) return
            before = reported; since = now
        }
        // Rider went up and back before the console answered: nothing to judge.
        target = if (abs(device - before) < 0.5) null else device
    }

    /** ERG by watts took over: no grades until the next level. */
    fun pause() { steering = false }

    /** The console's reported level (device units). */
    fun reported(device: Double, pedalling: Boolean, now: Double): Outcome {
        val t = target ?: return Outcome.NONE
        if (format == Format.SIMULATION) return steer(device, t, pedalling, now)
        // It must land on the target (a partial move, e.g. raw 20 read as 2.0, or a × 10 read as level 50 slamming to max,
        // is not "followed").
        val moved = device - before
        if (abs(moved) >= 0.5 && moved * (t - before) > 0 && abs(device - t) <= 1) { target = null; done = true; return Outcome.FOLLOWED }
        // 4.5 s: a slow console that takes raw still counts as raw (the old level is hidden meanwhile, so waiting is free).
        if (now - since < 4.5) return Outcome.NONE
        format = Format.entries[format.ordinal + 1]; since = now
        return Outcome.SWITCHED
    }

    private fun aim(device: Double, now: Double) {
        val steps = max(device - 1, 0.0)
        // What worked for the last level, but at most double the grade at once: the console's scale may not be linear.
        grade = min(steps * perLevel, max(steps * START_PER_LEVEL, grade * 2)).coerceIn(0.0, MAX_GRADE)
        target = device; since = now; steering = true; lastUp = null; flips = 0
    }

    private fun steer(level: Double, t: Double, pedalling: Boolean, now: Double): Outcome {
        if (level != lastLevel) { lastLevel = level; since = now }   // the motor is still moving
        if (!steering || !pedalling || now - since < 2) return Outcome.NONE
        val steps = t - 1
        val tooHeavy = level > t
        // Close enough, or back and forth often enough: stay on the lighter side.
        if (abs(level - t) <= 1 || (flips >= 6 && !tooHeavy)) {
            steering = false; landed = true
            return Outcome.FOLLOWED
        }
        if (steps <= 0) return Outcome.NONE                          // level 1 = flat, nothing below
        if (lastUp == tooHeavy) flips++
        lastUp = !tooHeavy
        val next = min(grade * (t / max(level, 1.0)).coerceIn(1 / 1.5, 1.5).pow(1.0 / (1 + flips)), MAX_GRADE)
        since = now
        if (next == grade) {
            if (landed || level >= t / 2) return Outcome.NONE
            // Even the steepest grade does nothing: back to raw for good.
            format = Format.RAW; done = true; target = null
            return Outcome.SWITCHED
        }
        grade = next; perLevel = next / steps
        return Outcome.ADJUST
    }

    fun command(device: Double): ByteArray = when (format) {
        Format.RAW -> FtmsCommand.setResistance(device)
        Format.TIMES10 -> FtmsCommand.setResistance(device * 10)
        Format.SINT16 -> FtmsCommand.setResistance16(device)
        Format.SIMULATION -> FtmsCommand.simulation(grade)
    }

    companion object {
        private const val START_PER_LEVEL = 0.5
        private const val MAX_GRADE = 300.0   // sint16 in 0.01 % ends at 327
        fun forName(name: String): FtmsLevelProbe? = if (name.uppercase().startsWith("ICONSOLE+")) FtmsLevelProbe() else null
    }
}

object FtmsCommand {
    val requestControl = bytesOf(0x00)
    val startOrResume = bytesOf(0x07)
    val stop = bytesOf(0x08, 0x01)

    /** Op 04, one byte with the raw device value (most bikes expect the level, not 0.1 units). */
    fun setResistance(deviceValue: Double): ByteArray = bytesOf(0x04, deviceValue.roundedInt().coerceIn(0, 255))

    /** Op 04 as sint16 LE in 0.1 units (the spec's own unit; some bikes need it). */
    fun setResistance16(deviceValue: Double): ByteArray = byteArrayOf(0x04) + le16((deviceValue * 10).roundedInt().coerceIn(-32768, 32767))

    /** Op 02, uint16 LE in 0.01 km/h. */
    fun setTargetSpeed(kmh: Double): ByteArray = byteArrayOf(0x02) + le16((kmh * 100).roundedInt().coerceIn(0, 65535))

    /** Op 03, sint16 LE in 0.1 %. */
    fun setTargetIncline(percent: Double): ByteArray = byteArrayOf(0x03) + le16((percent * 10).roundedInt().coerceIn(-32768, 32767))

    /** Op 05, sint16 LE watts. */
    fun setTargetPower(watts: Int): ByteArray = byteArrayOf(0x05) + le16(watts.coerceIn(-32768, 32767))

    /** Op 11: wind 0, grade in 0.01 %, Crr 0.0040, Cw 0.51 kg/m. */
    fun simulation(gradePercent: Double): ByteArray {
        val g = (gradePercent * 100).roundedInt().coerceIn(-32768, 32767)
        return bytesOf(0x11, 0x00, 0x00) + le16(g) + bytesOf(0x28, 0x33)
    }
}

/** Model-specific deviations from standard FTMS, by BLE name (docs/protocols/ftms.md and others). */
data class FtmsQuirks(
    /** Only read Indoor Bike Data: no Request Control, no writes (Snode, Schwinn IC4/IC8/C6). */
    val readOnly: Boolean = false,
    /** Fixed device range instead of reading 0x2AD6. */
    val deviceRange: ResistanceRange? = null,
    /** The bike counts in 1/levelScale levels (Renpho: 2). */
    val levelScale: Double = 1.0,
    val twoByteResistance: Boolean = false,
    val forceResistanceLevel: Boolean = false,
    val forcePowerTarget: Boolean = false,
    val minResistanceInterval: Double = 0.0,
    val controlRetryDelay: Double = 0.0,
    val resendEveryTick: Boolean = false,
    val wakeWithSimulation: Boolean = false,
    val stopBeforeStart: Boolean = false,
    /** One-byte `04` with level × 10 (QZ: SL010, Merach S36C). */
    val sendLevelTimes10: Boolean = false,
    /** The level field never follows the console (Schwinn IC3.5: always 100): don't adopt it. */
    val ignoresReportedLevel: Boolean = false,
) {
    companion object {
        private val twoByteNames = listOf("JFBK5.0", "JFBK7.0", "DIRETO XR", "YPBM", "FIT_BK", "RAVE", "SPEEDRACEX", "MRK-S28", "USDC-D700", "FS-YK",
            "IC3.5")   // states 0–100 in 0.1 units; one byte (26 as `04 1a`) sent it to its maximum (Dennis, 22.12.2026)

        private class LevelModel(val prefix: String, val level: Boolean, val max: Double?, val times10: Boolean)
        /** From QZ `ftmsbike.cpp`: these need the level command even when they announce simulation. */
        private val levelModels = listOf(
            LevelModel("MAGNUS ", true, null, false), LevelModel("JFBK5.0", true, null, false), LevelModel("JFBK7.0", true, null, false),
            LevelModel("SPAX-BK-", true, null, false), LevelModel("SL010-", true, 25.0, true), LevelModel("REEBOK", true, 32.0, false),
            LevelModel("RAVE", true, 32.0, false), LevelModel("WLT8828", true, 32.0, false), LevelModel("MRK-S28-", true, null, false),
            LevelModel("MRK-S36C-", true, 25.0, true), LevelModel("SPORT01", true, 10.0, false), LevelModel("FS-YK-", true, 24.0, false),
            LevelModel("SPEEDRACEX", true, 32.0, false), LevelModel("USDC-D700-", true, null, false), LevelModel("ICONSOLE+", true, 24.0, false),
            LevelModel("SUITO", false, 16.0, false), LevelModel("DU30-", false, 32.0, false),
            LevelModel("SCH_190U", false, 100.0, false), LevelModel("SCH_290R", false, 100.0, false), LevelModel("MOKFITNESS-", false, 32.0, false),
            // Finnlo TC174 (Michael, 21.12.2026): states 1–16 in 0.1 units, raw `04 <level>` read as 0.1 steps. Not in QZ.
            LevelModel("TC174", true, null, true),
        )

        fun forName(name: String): FtmsQuirks {
            val n = name.uppercase()
            fun range(max: Double) = ResistanceRange(1.0, max, 1.0)
            return when {
                // Level 1...32 directly, at most every 1.5 s, 3 s pause after "not permitted".
                n.startsWith("DOMYOS") -> FtmsQuirks(deviceRange = range(32.0), forceResistanceLevel = true,
                    minResistanceInterval = 1.5, controlRetryDelay = 3.0)
                // Renpho: half levels up to 80, real ERG, forgets its resistance, needs a wake-up.
                (n.length == 5 && n.startsWith("RQ")) || (n.length > 6 && n.startsWith("R-Q")) -> FtmsQuirks(
                    deviceRange = range(80.0), levelScale = 2.0, forceResistanceLevel = true, forcePowerTarget = true,
                    resendEveryTick = true, wakeWithSimulation = true)
                n.startsWith("TF-") && !n.startsWith("TF-T") -> FtmsQuirks(readOnly = true)   // Snode
                n.startsWith("IC BIKE") || (n.startsWith("C7-") && n.length != 17) || n.startsWith("C9") || n.startsWith("C10") ->
                    FtmsQuirks(readOnly = true)   // Schwinn IC4/IC8, Bowflex C6
                else -> {
                    val base = FtmsQuirks(twoByteResistance = twoByteNames.any { n.startsWith(it) },
                        stopBeforeStart = n.startsWith("D500V2") || n.startsWith("USDC-D700"),
                        ignoresReportedLevel = n.startsWith("IC3.5"))
                    val exactMax = if (n == "S18") 24.0 else if (n.length == 4 && n.startsWith("ICSE")) 32.0 else null
                    val m = levelModels.firstOrNull { n.startsWith(it.prefix) }
                    when {
                        m != null -> base.copy(forceResistanceLevel = m.level, sendLevelTimes10 = m.times10, deviceRange = m.max?.let(::range))
                        n.length == 10 && n.startsWith("YPBM") -> base.copy(forceResistanceLevel = true, deviceRange = range(32.0))
                        exactMax != null -> base.copy(deviceRange = range(exactMax))
                        else -> base
                    }
                }
            }
        }
    }
}

// ---------------------------------------------------------------- Cycling Power (0x1818), CSC (0x1816)

data class RevolutionData(val revolutions: Long, val eventTime: Int)
data class CpsMeasurement(val power: Int, val wheel: RevolutionData? = null, val crank: RevolutionData? = null)
data class CscMeasurement(val wheel: RevolutionData? = null, val crank: RevolutionData? = null)

object CyclingParser {
    /** 0x2A63: flags u16, power s16, then optional fields in flag order (LE). */
    fun power(data: ByteArray): CpsMeasurement? {
        if (data.size < 4) return null
        val flags = data.u16le(0)
        fun has(bit: Int) = flags and (1 shl bit) != 0
        var i = 4
        if (has(0)) i += 1   // pedal power balance
        if (has(2)) i += 2   // accumulated torque
        var wheel: RevolutionData? = null
        var crank: RevolutionData? = null
        if (has(4)) {
            if (data.size < i + 6) return null
            wheel = RevolutionData(data.u32le(i), data.u16le(i + 4))
            i += 6
        }
        if (has(5)) {
            if (data.size < i + 4) return null
            crank = RevolutionData(data.u16le(i).toLong(), data.u16le(i + 2))
        }
        return CpsMeasurement(data.s16le(2), wheel, crank)
    }

    /** 0x2A5B: flags u8 (bit 0 wheel, bit 1 crank). Flags 0 → null. */
    fun speedCadence(data: ByteArray): CscMeasurement? {
        if (data.isEmpty() || data.u(0) and 3 == 0) return null
        val flags = data.u(0)
        var i = 1
        var wheel: RevolutionData? = null
        var crank: RevolutionData? = null
        if (flags and 1 != 0) {
            if (data.size < i + 6) return null
            wheel = RevolutionData(data.u32le(i), data.u16le(i + 4))
            i += 6
        }
        if (flags and 2 != 0) {
            if (data.size < i + 4) return null
            crank = RevolutionData(data.u16le(i).toLong(), data.u16le(i + 2))
        }
        return CscMeasurement(wheel, crank)
    }
}

/** RPM from cumulative revolutions + event time; 16-bit wrap handled; 0 after 2 s without a new revolution. Times in seconds. */
class CadenceTracker {
    private var last: RevolutionData? = null
    private var lastRevolution: Double? = null
    var rpm = 0
        private set

    fun update(r: RevolutionData, ticksPerSecond: Double, now: Double) {
        val last = last
        this.last = r
        if (last == null) { lastRevolution = now; return }
        val revs = (r.revolutions - last.revolutions) and 0xFFFF
        val ticks = (r.eventTime - last.eventTime) and 0xFFFF
        if (revs > 0 && ticks > 0) {
            rpm = (revs.toDouble() / (ticks.toDouble() / ticksPerSecond) * 60).roundedInt()
            lastRevolution = now
        } else {
            expire(now)
        }
    }

    fun expire(now: Double) {
        val t = lastRevolution
        if (t != null && now - t > 2) rpm = 0
    }
}
