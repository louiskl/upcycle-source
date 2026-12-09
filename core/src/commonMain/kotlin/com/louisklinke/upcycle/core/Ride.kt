// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.
package com.louisklinke.upcycle.core

import kotlinx.serialization.Serializable

/**
 * One recorded ride, one sample per second (iOS: `Shared/RideStore.swift`). `date` in Unix seconds.
 * Totals are stored (like iOS), so a summary without samples still shows them. Build with `Ride.create`.
 */
@Serializable
data class Ride(
    val id: String, val date: Double, val name: String, val distanceKm: Double,
    /** Moving time (seconds with cadence > 0). */
    val duration: Int, val kcal: Double, val avgWatts: Int, val maxWatts: Int, val avgHeartRate: Int, val maxHeartRate: Int,
    val avgCadence: Int, val avgSpeed: Double, val avgResistance: Double,
    val samples: List<Sample> = emptyList(),
    /** `TrainingProgram.id` of the program ridden (null = free ride). */
    val programId: String? = null,
    val completedProgram: Boolean? = null,
    /** Moving seconds while a cycling app was connected to the bridge. */
    val bridgeSeconds: Int? = null,
    /** Heart rate came from the watch. */
    val watchHeartRate: Boolean? = null,
    /** Longest stretch of pedalling without a break, seconds. */
    val longestNonstop: Int? = null,
    /** Medal ids first earned with this ride. */
    val badges: List<String>? = null,
    /** Machine kind (`Equipment` name); null = bike (rides from before 1.1). */
    val equipment: String? = null,
) {
    val kind get() = Equipment.of(equipment)

    @Serializable
    data class Sample(val t: Int, val watts: Int, val cadence: Int, val speed: Double, val heartRate: Int, val resistance: Int)

    val summary get() = copy(samples = emptyList())

    companion object {
        /** Rides shorter than a minute of pedalling aren't kept. */
        const val MIN_DURATION = 60
        /** A backup this fresh (seconds) is offered to continue; older ones go into the history. */
        const val RESUME_WINDOW = 15 * 60

        fun create(id: String, date: Double, name: String, distanceKm: Double, samples: List<Sample>,
                   equipment: Equipment = Equipment.bike): Ride {
            val moving = samples.filter { it.cadence > 0 }
            val hr = samples.map { it.heartRate }.filter { it > 0 }
            fun avg(v: List<Int>) = if (v.isEmpty()) 0 else (v.fold(0L) { a, b -> a + b } / v.size).toInt()
            return Ride(id, date, name, distanceKm,
                duration = moving.size,
                // Mechanical work in kJ ≈ burned kcal (≈ 24 % efficiency cancels the kJ→kcal factor).
                kcal = samples.fold(0L) { a, s -> a + s.watts }.toDouble() / 1000,
                avgWatts = avg(moving.map { it.watts }),
                maxWatts = samples.maxOfOrNull { it.watts } ?: 0,
                avgHeartRate = avg(hr), maxHeartRate = hr.maxOrNull() ?: 0,
                avgCadence = avg(moving.map { it.cadence }),
                avgSpeed = if (moving.isEmpty()) 0.0 else moving.fold(0.0) { a, s -> a + s.speed } / moving.size,
                avgResistance = if (moving.isEmpty()) 0.0 else moving.fold(0L) { a, s -> a + s.resistance }.toDouble() / moving.size,
                samples = samples,
                longestNonstop = if (samples.isEmpty()) null else RideAnalysis.longestNonstop(samples),
                equipment = equipment.takeIf { it != Equipment.bike }?.name)
        }
    }
}

/** Ride files for Strava, Garmin & co (iOS: `RideExport.swift`): TCX (XML) and FIT (binary), no GPS. */
object RideExport {
    /** Distance in metres after each sample: integrated speed, scaled to the bike's odometer. */
    fun distances(ride: Ride): List<Double> {
        var sum = 0.0
        val raw = ride.samples.map { sum += it.speed / 3.6; sum }
        val scale = if (sum > 0 && ride.distanceKm > 0) ride.distanceKm * 1000 / sum else 1.0
        return raw.map { it * scale }
    }

    fun tcx(ride: Ride): String {
        fun time(t: Int) = isoUtc(ride.date + t)
        val dist = distances(ride)
        val x = StringBuilder()
        x.append("""
            <?xml version="1.0" encoding="UTF-8"?>
            <TrainingCenterDatabase xmlns="http://www.garmin.com/xmlschemas/TrainingCenterDatabase/v2" xmlns:ns3="http://www.garmin.com/xmlschemas/ActivityExtension/v2">
            <Activities><Activity Sport="${if (ride.kind == Equipment.bike) "Biking" else if (ride.kind == Equipment.treadmill) "Running" else "Other"}">
            <Id>${time(0)}</Id>
            <Lap StartTime="${time(0)}">
            <TotalTimeSeconds>${ride.samples.size}</TotalTimeSeconds>
            <DistanceMeters>${formatFixed(dist.lastOrNull() ?: 0.0, 1)}</DistanceMeters>
            <Calories>${ride.kcal.toInt()}</Calories>

        """.trimIndent())
        if (ride.avgHeartRate > 0) {
            x.append("<AverageHeartRateBpm><Value>${ride.avgHeartRate}</Value></AverageHeartRateBpm>")
            x.append("<MaximumHeartRateBpm><Value>${ride.maxHeartRate}</Value></MaximumHeartRateBpm>\n")
        }
        x.append("<Intensity>Active</Intensity><Cadence>${minOf(ride.avgCadence, 254)}</Cadence><TriggerMethod>Manual</TriggerMethod>\n<Track>\n")
        for ((s, d) in ride.samples.zip(dist)) {
            x.append("<Trackpoint><Time>${time(s.t)}</Time><DistanceMeters>${formatFixed(d, 1)}</DistanceMeters>")
            if (s.heartRate > 0) x.append("<HeartRateBpm><Value>${s.heartRate}</Value></HeartRateBpm>")
            x.append("<Cadence>${minOf(s.cadence, 254)}</Cadence><Extensions><ns3:TPX>")
            x.append("<ns3:Speed>${formatFixed(s.speed / 3.6, 2)}</ns3:Speed><ns3:Watts>${s.watts}</ns3:Watts></ns3:TPX></Extensions></Trackpoint>\n")
        }
        return x.append("</Track></Lap></Activity></Activities></TrainingCenterDatabase>\n").toString()
    }

    /** FIT timestamps count from 1989-12-31 00:00 UTC. */
    const val FIT_EPOCH = 631_065_600.0

    /** Minimal FIT activity: file_id, one record per sample, lap, session, activity. */
    fun fit(ride: Ride): ByteArray {
        val start = maxOf(0.0, ride.date - FIT_EPOCH).toLong()
        val elapsed = (ride.samples.lastOrNull()?.t ?: 0).toLong()
        val timer = ride.samples.size.toLong() * 1000
        val dist = distances(ride)
        val total = ((dist.lastOrNull() ?: 0.0) * 100).toLong()
        fun hr(v: Int): Long = if (v > 0) minOf(v, 254).toLong() else 0xFF
        val end = start + elapsed

        val w = FitWriter()
        w.message(0, 0, listOf(F(0, ENUM, 4), F(1, U16, 255), F(2, U16, 1), F(3, U32Z, 1), F(4, U32, start)))
        ride.samples.zip(dist).forEachIndexed { i, (s, d) ->
            w.message(1, 20, listOf(F(253, U32, start + s.t), F(3, U8, hr(s.heartRate)), F(4, U8, minOf(s.cadence, 254).toLong()),
                F(7, U16, minOf(s.watts, 65534).toLong()), F(6, U16, (s.speed / 3.6 * 1000).toLong()), F(5, U32, (d * 100).toLong())),
                define = i == 0)
        }
        val times = listOf(F(253, U32, end), F(2, U32, start), F(7, U32, elapsed * 1000), F(8, U32, timer), F(9, U32, total))
        w.message(2, 19, times + listOf(F(0, ENUM, 9), F(1, ENUM, 1)))   // lap, stop
        // sport / sub sport: cycling indoor, running treadmill, rowing indoor, fitness equipment elliptical
        val (sport, sub) = when (ride.kind) { Equipment.bike -> 2L to 6L; Equipment.treadmill -> 1L to 1L
            Equipment.rower -> 15L to 14L; Equipment.elliptical -> 4L to 15L }
        w.message(3, 18, times + listOf(F(5, ENUM, sport), F(6, ENUM, sub), F(0, ENUM, 8), F(1, ENUM, 1),
            F(25, U16, 0), F(26, U16, 1),
            F(20, U16, ride.avgWatts.toLong()), F(21, U16, ride.maxWatts.toLong()),
            F(16, U8, hr(ride.avgHeartRate)), F(17, U8, hr(ride.maxHeartRate)),
            F(18, U8, minOf(ride.avgCadence, 254).toLong()), F(11, U16, ride.kcal.toLong())))
        w.message(4, 34, listOf(F(253, U32, end), F(0, U32, timer), F(1, U16, 1), F(2, ENUM, 0), F(3, ENUM, 26), F(4, ENUM, 1)))
        return w.file()
    }

    /** FIT's CRC-16 (from the FIT SDK). */
    fun fitCRC(bytes: ByteArray, start: Int = 0): Int {
        val table = intArrayOf(0x0000, 0xCC01, 0xD801, 0x1400, 0xF001, 0x3C00, 0x2800, 0xE401,
            0xA001, 0x6C00, 0x7800, 0xB401, 0x5000, 0x9C01, 0x8801, 0x4400)
        var crc = start
        for (byte in bytes) {
            val b = byte.toInt() and 0xFF
            for (nibble in intArrayOf(b and 0xF, b shr 4)) {
                val tmp = table[crc and 0xF]
                crc = (crc shr 4) and 0x0FFF
                crc = crc xor tmp xor table[nibble]
            }
        }
        return crc
    }

    private class Type(val code: Int, val size: Int)
    private val ENUM = Type(0x00, 1)
    private val U8 = Type(0x02, 1)
    private val U16 = Type(0x84, 2)
    private val U32 = Type(0x86, 4)
    private val U32Z = Type(0x8C, 4)
    private class F(val num: Int, val type: Type, val value: Long)

    private class FitWriter {
        private val bytes = mutableListOf<Byte>()
        private fun put(v: Long, size: Int) = repeat(size) { bytes += (v shr (8 * it)).toByte() }

        /** Definition (little endian) unless already known, then the data. */
        fun message(local: Int, global: Int, fields: List<F>, define: Boolean = true) {
            if (define) {
                bytes += listOf(0x40 or local, 0, 0).map { it.toByte() }
                put(global.toLong(), 2)
                bytes += fields.size.toByte()
                for (f in fields) bytes += listOf(f.num, f.type.size, f.type.code).map { it.toByte() }
            }
            bytes += local.toByte()
            for (f in fields) put(f.value, f.type.size)
        }

        fun file(): ByteArray {
            var header = bytesOf(14, 0x10, 0x54, 0x08) + le(bytes.size.toLong(), 4) + ".FIT".encodeToByteArray()
            val hcrc = fitCRC(header)
            header += le16(hcrc)
            val body = bytes.toByteArray()
            return header + body + le16(fitCRC(body, fitCRC(header)))
        }
    }

    /** "2026-12-01T10:00:00Z", seconds floored (like ISO8601DateFormatter). */
    fun isoUtc(unixSeconds: Double): String {
        val secs = kotlin.math.floor(unixSeconds).toLong()
        val days = secs.floorDiv(86400L)
        val rem = secs - days * 86400
        // Civil date from days since 1970-01-01 (Howard Hinnant's algorithm).
        val z = days + 719468
        val era = z.floorDiv(146097L)
        val doe = z - era * 146097
        val yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365
        val doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        val mp = (5 * doy + 2) / 153
        val d = doy - (153 * mp + 2) / 5 + 1
        val m = if (mp < 10) mp + 3 else mp - 9
        val y = yoe + era * 400 + (if (m <= 2) 1 else 0)
        fun p(v: Long, n: Int = 2) = v.toString().padStart(n, '0')
        return "${p(y, 4)}-${p(m)}-${p(d)}T${p(rem / 3600)}:${p(rem % 3600 / 60)}:${p(rem % 60)}Z"
    }
}

/** Heart rate zones 1…5, same on phone and watch (iOS: `Shared/HeartZones.swift`). */
object HeartZones {
    const val FALLBACK_MAX = 190
    val percents = listOf(0.6, 0.7, 0.8, 0.9)

    /** Lower limits of zones 2…5 from the max heart rate (manual, else 220 − age, else 190). */
    fun limits(maxHR: Int): List<Int> = percents.map { (maxHR * it).roundedInt() }

    fun valid(l: List<Int>): List<Int>? = if (l.size == 4 && l[0] > 40 && l.zipWithNext().all { (a, b) -> a < b }) l else null

    /** 0 = no reading, else 1…5. */
    fun zone(bpm: Int, limits: List<Int>): Int = if (bpm <= 0) 0 else 1 + limits.count { bpm >= it }
}
