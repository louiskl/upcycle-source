// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.
package com.louisklinke.upcycle.core

import kotlin.math.abs
import kotlin.math.max
import kotlin.math.min
import kotlin.time.Instant
import kotlinx.datetime.DateTimeUnit
import kotlinx.datetime.DayOfWeek
import kotlinx.datetime.LocalDate
import kotlinx.datetime.TimeZone
import kotlinx.datetime.atStartOfDayIn
import kotlinx.datetime.isoDayNumber
import kotlinx.datetime.minus
import kotlinx.datetime.plus
import kotlinx.datetime.toLocalDateTime

// The 1.0.1 + Pro logic (iOS: Shared/Achievements.swift, PitPatBridge/TrainingPlan.swift, RideAnalysis.swift,
// RideInsights.swift, RideMilestones.swift, GhostRace.swift). Dates are Unix seconds; calendar questions take
// a `Cal` (time zone + first weekday), like Swift's `Calendar`.

/** Time zone + first day of the week (iOS `Calendar.current`). */
data class Cal(val zone: TimeZone = TimeZone.currentSystemDefault(), val firstDay: DayOfWeek = DayOfWeek.MONDAY) {
    fun date(t: Double): LocalDate = Instant.fromEpochMilliseconds((t * 1000).toLong()).toLocalDateTime(zone).date
    fun hour(t: Double): Int = Instant.fromEpochMilliseconds((t * 1000).toLong()).toLocalDateTime(zone).hour
    fun startOf(d: LocalDate): Double = d.atStartOfDayIn(zone).toEpochMilliseconds() / 1000.0
    fun startOfDay(t: Double): Double = startOf(date(t))
    /** Start of the week containing `t`. */
    fun weekStart(t: Double): Double {
        val d = date(t)
        val back = (d.dayOfWeek.isoDayNumber - firstDay.isoDayNumber + 7) % 7
        return startOf(d.minus(back, DateTimeUnit.DAY))
    }
    fun addDays(t: Double, days: Int): Double = startOf(date(t).plus(days, DateTimeUnit.DAY)) + (t - startOfDay(t))
    fun addWeeks(t: Double, weeks: Int) = addDays(t, 7 * weeks)
    fun at(year: Int, month: Int, day: Int) = startOf(LocalDate(year, month, day))
}

// ---------------------------------------------------------------- ride analysis

object RideAnalysis {
    /** Longest run of seconds with cadence > 0; gaps of up to 3 s in `t` don't break it. */
    fun longestNonstop(samples: List<Ride.Sample>): Int {
        var best = 0
        var start: Int? = null
        var last = 0
        for (s in samples) {
            if (s.cadence > 0) {
                val st = start
                if (st != null && s.t - last <= 3) best = max(best, s.t - st + 1) else { start = s.t; best = max(best, 1) }
                last = s.t
            } else start = null
        }
        return best
    }

    /** Seconds per heart-rate zone 1…5. */
    fun zoneSeconds(samples: List<Ride.Sample>, limits: List<Int>): List<Int> {
        val z = IntArray(5)
        for (s in samples) if (s.heartRate > 0) z[max(1, HeartZones.zone(s.heartRate, limits)) - 1] += 1
        return z.toList()
    }

    data class Split(val id: Int, val seconds: Int, val avgWatts: Int, val avgHeartRate: Int)

    /** Full km (or miles: `unitKm` 1.609) of the ride, timed from each second's speed. */
    fun splits(samples: List<Ride.Sample>, unitKm: Double): List<Split> {
        val out = mutableListOf<Split>()
        var km = 0.0
        var startT = samples.firstOrNull()?.let { it.t - 1 } ?: 0
        var prevT = startT
        val part = mutableListOf<Ride.Sample>()
        for (s in samples) {
            km += s.speed * (s.t - prevT).toDouble() / 3600
            prevT = s.t
            part += s
            if (km >= (out.size + 1) * unitKm - 1e-9) {
                val hr = part.filter { it.heartRate > 0 }
                out += Split(out.size + 1, s.t - startT, part.sumOf { it.watts } / part.size,
                    if (hr.isEmpty()) 0 else hr.sumOf { it.heartRate } / hr.size)
                startT = s.t
                part.clear()
            }
        }
        return out
    }

    /** Minutes ridden per day (start of day, Unix seconds), for the activity calendar. */
    fun minutesPerDay(rides: List<Ride>, cal: Cal): Map<Double, Int> =
        rides.groupBy { cal.startOfDay(it.date) }.mapValues { (_, r) -> r.sumOf { it.duration / 60 } }
}

// ---------------------------------------------------------------- medals

data class Achievement(val id: String, val kind: Kind, val target: Double, val tier: Tier) {
    enum class Kind { rides, km, hours, nonstop, earlyBird, nightOwl, firstProgram, allPrograms, ftp, bridge, watch, streak, winter, runs, runKm, rows, rowKm }
    enum class Tier { bronze, silver, gold, lime }
}

/** Medals, computed from the saved rides alone (oldest first): retroactive, never drifts from the history. */
object Achievements {
    val presetIds = setOf("first-ride", "intervals", "pyramid", "tabata", "hills", "sweetspot", "sprints",
        "endurance", "ftp-test", "erg-sweetspot", "erg-vo2", "recovery")
    const val WINTER_RIDES = 20
    const val WINTER_OFFER_DAYS = 7

    private fun a(id: String, k: Achievement.Kind, target: Number, tier: Achievement.Tier) = Achievement(id, k, target.toDouble(), tier)
    val all: List<Achievement> = listOf(
                a("first-ride", Achievement.Kind.rides, 1, Achievement.Tier.bronze), a("rides-5", Achievement.Kind.rides, 5, Achievement.Tier.bronze), a("rides-10", Achievement.Kind.rides, 10, Achievement.Tier.silver),
                a("rides-25", Achievement.Kind.rides, 25, Achievement.Tier.gold), a("rides-50", Achievement.Kind.rides, 50, Achievement.Tier.gold), a("rides-100", Achievement.Kind.rides, 100, Achievement.Tier.lime),
                a("km-10", Achievement.Kind.km, 10, Achievement.Tier.bronze), a("km-50", Achievement.Kind.km, 50, Achievement.Tier.silver), a("km-100", Achievement.Kind.km, 100, Achievement.Tier.gold), a("km-500", Achievement.Kind.km, 500, Achievement.Tier.gold),
                a("km-1000", Achievement.Kind.km, 1000, Achievement.Tier.lime),
                a("hours-1", Achievement.Kind.hours, 1, Achievement.Tier.bronze), a("hours-10", Achievement.Kind.hours, 10, Achievement.Tier.silver), a("hours-24", Achievement.Kind.hours, 24, Achievement.Tier.gold), a("hours-100", Achievement.Kind.hours, 100, Achievement.Tier.lime),
                a("nonstop-30", Achievement.Kind.nonstop, 30, Achievement.Tier.bronze), a("nonstop-60", Achievement.Kind.nonstop, 60, Achievement.Tier.silver), a("nonstop-90", Achievement.Kind.nonstop, 90, Achievement.Tier.gold),
                a("early-bird", Achievement.Kind.earlyBird, 1, Achievement.Tier.silver), a("night-owl", Achievement.Kind.nightOwl, 1, Achievement.Tier.silver),
                a("first-program", Achievement.Kind.firstProgram, 1, Achievement.Tier.bronze), a("all-programs", Achievement.Kind.allPrograms, presetIds.size, Achievement.Tier.gold),
                a("ftp-test", Achievement.Kind.ftp, 1, Achievement.Tier.gold), a("first-bridge", Achievement.Kind.bridge, 1, Achievement.Tier.silver), a("first-watch", Achievement.Kind.watch, 1, Achievement.Tier.silver),
                a("streak-2", Achievement.Kind.streak, 2, Achievement.Tier.bronze), a("streak-4", Achievement.Kind.streak, 4, Achievement.Tier.silver), a("streak-8", Achievement.Kind.streak, 8, Achievement.Tier.gold),
                a("winter-2026", Achievement.Kind.winter, WINTER_RIDES, Achievement.Tier.lime),
                a("first-run", Achievement.Kind.runs, 1, Achievement.Tier.bronze), a("run-km-10", Achievement.Kind.runKm, 10, Achievement.Tier.silver), a("run-km-100", Achievement.Kind.runKm, 100, Achievement.Tier.gold),
                a("first-row", Achievement.Kind.rows, 1, Achievement.Tier.bronze), a("row-km-10", Achievement.Kind.rowKm, 10, Achievement.Tier.silver), a("row-km-100", Achievement.Kind.rowKm, 100, Achievement.Tier.gold),
            )

    /** Treadmill and rower medals: shown only once that machine was used. */
    val machineKinds = setOf(Achievement.Kind.runs, Achievement.Kind.runKm, Achievement.Kind.rows, Achievement.Kind.rowKm)
    fun visible(a: Achievement, s: Stats) = when (a.kind) {
        Achievement.Kind.runs, Achievement.Kind.runKm -> s.runs > 0
        Achievement.Kind.rows, Achievement.Kind.rowKm -> s.rows > 0
        else -> true
    }

    /** Winter-Challenge: 20 rides of at least 5 min, 14 Dec 2026 – 6 Jan 2027 (local time). */
    fun winterWindow(cal: Cal) = cal.at(2026, 12, 14) to cal.at(2027, 1, 7)

    enum class WinterPhase { hidden, upcoming, running }
    fun winterPhase(now: Double, cal: Cal): WinterPhase {
        val (start, end) = winterWindow(cal)
        if (now >= end || now < cal.addDays(start, -14)) return WinterPhase.hidden
        return if (now < start) WinterPhase.upcoming else WinterPhase.running
    }

    data class Stats(
        val rides: Int = 0, val km: Double = 0.0, val seconds: Int = 0, val bestNonstop: Int = 0,
        val earlyBird: Boolean = false, val nightOwl: Boolean = false, val completedPrograms: Set<String> = emptySet(),
        val ftp: Boolean = false, val bridge: Boolean = false, val watch: Boolean = false,
        val bestStreak: Int = 0, val currentStreak: Int = 0, val winterRides: Int = 0,
        val runs: Int = 0, val runKm: Double = 0.0, val rows: Int = 0, val rowKm: Double = 0.0,
    )

    data class Result(val unlocked: Map<String, Double> = emptyMap(), val byRide: Map<String, List<String>> = emptyMap(), val stats: Stats = Stats())

    /** Reward: Pro at the launch price for 7 days after the 20th ride. */
    fun winterOfferEnd(r: Result): Double? = r.unlocked["winter-2026"]?.let { it + WINTER_OFFER_DAYS * 86_400.0 }

    /** (value, target); unlocked when value ≥ target. */
    fun progress(a: Achievement, s: Stats): Pair<Double, Double> {
        val v = when (a.kind) {
            Achievement.Kind.rides -> s.rides.toDouble()
            Achievement.Kind.km -> s.km
            Achievement.Kind.hours -> s.seconds / 3600.0
            Achievement.Kind.nonstop -> s.bestNonstop / 60.0
            Achievement.Kind.earlyBird -> if (s.earlyBird) 1.0 else 0.0
            Achievement.Kind.nightOwl -> if (s.nightOwl) 1.0 else 0.0
            Achievement.Kind.firstProgram -> if (s.completedPrograms.isEmpty()) 0.0 else 1.0
            Achievement.Kind.allPrograms -> s.completedPrograms.intersect(presetIds).size.toDouble()
            Achievement.Kind.ftp -> if (s.ftp) 1.0 else 0.0
            Achievement.Kind.bridge -> if (s.bridge) 1.0 else 0.0
            Achievement.Kind.watch -> if (s.watch) 1.0 else 0.0
            Achievement.Kind.streak -> s.bestStreak.toDouble()
            Achievement.Kind.winter -> s.winterRides.toDouble()
            Achievement.Kind.runs -> s.runs.toDouble()
            Achievement.Kind.runKm -> s.runKm
            Achievement.Kind.rows -> s.rows.toDouble()
            Achievement.Kind.rowKm -> s.rowKm
        }
        return v to a.target
    }

    /** Rides this week and the streak still alive (weeks in a row at the goal; the current week counts once reached). */
    fun week(rides: List<Ride>, goal: Int, now: Double, cal: Cal): Pair<Int, Int> {
        val counts = rides.groupingBy { cal.weekStart(it.date) }.eachCount()
        val g = max(1, goal)
        val thisWeek = cal.weekStart(now)
        var streak = if ((counts[thisWeek] ?: 0) >= g) 1 else 0
        var w = cal.addWeeks(thisWeek, -1)
        while ((counts[w] ?: 0) >= g) { streak += 1; w = cal.addWeeks(w, -1) }
        return (counts[thisWeek] ?: 0) to streak
    }

    fun evaluate(rides: List<Ride>, weeklyGoal: Int = 3, cal: Cal): Result {
        val unlocked = mutableMapOf<String, Double>()
        val byRide = mutableMapOf<String, MutableList<String>>()
        var s = Stats()
        val weeks = mutableMapOf<Double, Int>()
        val (wStart, wEnd) = winterWindow(cal)
        val goal = max(1, weeklyGoal)
        for (ride in rides.sortedBy { it.date }) {
            val hour = cal.hour(ride.date)
            var programs = s.completedPrograms
            var ftp = s.ftp
            if (ride.completedProgram == true && ride.programId != null) {
                programs = programs + ride.programId
                if (ride.programId == "ftp-test") ftp = true
            }
            val week = cal.weekStart(ride.date)
            weeks[week] = (weeks[week] ?: 0) + 1
            var streak = 0
            var w = week
            while ((weeks[w] ?: 0) >= goal) { streak += 1; w = cal.addWeeks(w, -1) }
            s = s.copy(
                rides = s.rides + 1, km = s.km + ride.distanceKm, seconds = s.seconds + ride.duration,
                bestNonstop = max(s.bestNonstop, ride.longestNonstop ?: 0),
                earlyBird = s.earlyBird || (ride.duration >= 600 && hour < 7),
                nightOwl = s.nightOwl || (ride.duration >= 600 && hour >= 22),
                completedPrograms = programs, ftp = ftp,
                bridge = s.bridge || (ride.bridgeSeconds ?: 0) >= 60,
                watch = s.watch || ride.watchHeartRate == true,
                winterRides = s.winterRides + if (ride.date >= wStart && ride.date < wEnd && ride.duration >= 300) 1 else 0,
                currentStreak = streak, bestStreak = max(s.bestStreak, streak),
                runs = s.runs + if (ride.kind == Equipment.treadmill) 1 else 0,
                runKm = s.runKm + if (ride.kind == Equipment.treadmill) ride.distanceKm else 0.0,
                rows = s.rows + if (ride.kind == Equipment.rower) 1 else 0,
                rowKm = s.rowKm + if (ride.kind == Equipment.rower) ride.distanceKm else 0.0,
            )
            for (a in all) if (a.id !in unlocked) {
                val (v, target) = progress(a, s)
                if (v >= target) {
                    unlocked[a.id] = ride.date
                    byRide.getOrPut(ride.id) { mutableListOf() } += a.id
                }
            }
        }
        return Result(unlocked, byRide, s)
    }
}

// ---------------------------------------------------------------- training plan

/** A 4-week plan from the rider's goal; done sessions are read from the saved rides. Pro. */
@kotlinx.serialization.Serializable
data class TrainingPlan(
    val aim: String, val perWeek: Int, val start: Double, val days: List<Int> = emptyList(),
    val hour: Int = 18, val minute: Int = 0, val reminders: Boolean = false,
) {
    companion object {
        const val WEEKS = 4
        fun template(aim: String): List<List<String>> = when (aim) {
            "lose" -> listOf(listOf("first-ride", "endurance", "recovery", "intervals"), listOf("endurance", "intervals", "recovery", "hills"),
                listOf("endurance", "pyramid", "endurance", "recovery"), listOf("endurance", "hills", "sweetspot", "endurance"))
            "race" -> listOf(listOf("ftp-test", "endurance", "sweetspot", "recovery"), listOf("sweetspot", "intervals", "endurance", "recovery"),
                listOf("erg-sweetspot", "erg-vo2", "endurance", "sprints"), listOf("recovery", "sweetspot", "endurance", "ftp-test"))
            "fun" -> listOf(listOf("first-ride", "hills", "pyramid", "tabata"), listOf("sprints", "endurance", "hills", "intervals"),
                listOf("pyramid", "tabata", "sweetspot", "recovery"), listOf("hills", "sprints", "endurance", "pyramid"))
            else -> listOf(listOf("first-ride", "intervals", "endurance", "recovery"), listOf("intervals", "endurance", "pyramid", "recovery"),
                listOf("pyramid", "sweetspot", "endurance", "tabata"), listOf("hills", "intervals", "sweetspot", "endurance"))
        }
        fun program(id: String) = TrainingProgram.presets.firstOrNull { it.id == id }
    }

    fun sessions(week: Int): List<String> = template(aim)[max(0, min(WEEKS, week) - 1)].take(max(1, min(4, perWeek)))

    data class Progress(val week: Int, val done: List<List<Boolean>>, val next: Pair<Int, Int>?) {
        val doneCount get() = done.flatten().count { it }
        val total get() = done.flatten().size
        val finished get() = week > WEEKS
    }

    /** A ride counts for a session when it's that program, in that plan week, finished or ≥ 2/3 long. */
    fun progress(rides: List<Ride>, now: Double, cal: Cal): Progress {
        val weekStarts = (0..WEEKS).map { cal.addDays(start, 7 * it) }
        val elapsedWeeks = if (now < start) 1 else ((now - start) / 86_400).toInt() / 7 + 1
        val used = mutableSetOf<String>()
        val done = (1..WEEKS).map { w ->
            val lo = weekStarts[w - 1]; val hi = weekStarts[w]
            sessions(w).map { id ->
                val need = (program(id)?.totalSeconds ?: 0) * 2 / 3
                val ride = rides.firstOrNull { it.id !in used && it.programId == id && it.date >= lo && it.date < hi &&
                    (it.completedProgram == true || it.duration >= need) } ?: return@map false
                used += ride.id
                true
            }
        }
        val week = min(elapsedWeeks, WEEKS + 1)
        var next: Pair<Int, Int>? = null
        if (week <= WEEKS) outer@ for (w in week..WEEKS) for ((i, d) in done[w - 1].withIndex()) if (!d) { next = w to i; break@outer }
        return Progress(week, done, next)
    }
}

// ---------------------------------------------------------------- insights

sealed class Insight {
    enum class Record { avgWatts, distance, duration }
    data class RecordOf(val record: Record) : Insight()
    data class ZoneFocus(val zone: Int, val percent: Int) : Insight()
    data class VsSimilar(val percent: Int, val rides: Int) : Insight()
    data class Efficiency(val percent: Int) : Insight()
    data class StrongFinish(val percent: Int) : Insight()
    data class Faded(val percent: Int) : Insight()
    data class HeartDrift(val bpm: Int) : Insight()
}

/** A coach's two lines after the ride, from plain rules on this and earlier rides. Pro. */
object RideInsights {
    fun similar(ride: Ride, rides: List<Ride>): List<Ride> {
        // Only the same kind of machine: a row is no record for the bike.
        val earlier = rides.filter { it.id != ride.id && it.date < ride.date && it.duration >= 300 && it.kind == ride.kind }
        val match = earlier.filter { r ->
            if (ride.programId != null) r.programId == ride.programId
            else r.programId == null && abs((r.duration - ride.duration).toDouble()) <= ride.duration * 0.3
        }
        return match.sortedByDescending { it.date }.take(5)
    }

    fun make(ride: Ride, rides: List<Ride>, zoneLimits: List<Int>): List<Insight> {
        val out = mutableListOf<Insight>()
        val before = rides.filter { it.id != ride.id && it.date < ride.date && it.kind == ride.kind }
        if (before.size >= 2) {
            if (ride.duration >= 600 && ride.avgWatts > before.maxOf { it.avgWatts }) out += Insight.RecordOf(Insight.Record.avgWatts)
            if (ride.distanceKm > before.maxOf { it.distanceKm }) out += Insight.RecordOf(Insight.Record.distance)
            if (ride.duration > before.maxOf { it.duration }) out += Insight.RecordOf(Insight.Record.duration)
        }
        val similar = similar(ride, rides)
        if (similar.size >= 2) {
            val mean = similar.sumOf { it.avgWatts }.toDouble() / similar.size
            val pct = if (mean > 0) ((ride.avgWatts - mean) / mean * 100).roundedInt() else 0
            if (abs(pct) >= 3) out += Insight.VsSimilar(pct, similar.size)
            val hr = similar.filter { it.avgHeartRate > 0 }
            if (ride.avgHeartRate > 0 && hr.size >= 2) {
                val b = hr.sumOf { it.avgWatts.toDouble() / it.avgHeartRate } / hr.size
                val now = ride.avgWatts.toDouble() / ride.avgHeartRate
                val gain = ((now - b) / b * 100).roundedInt()
                if (gain >= 3) out += Insight.Efficiency(gain)
            }
        }
        val zones = RideAnalysis.zoneSeconds(ride.samples, zoneLimits)
        val total = zones.sum()
        if (total >= 600) {
            // Swift max(by:) keeps the last of equal maxima.
            val top = zones.indices.reduce { best, i -> if (zones[i] >= zones[best]) i else best }
            val pct = zones[top] * 100 / total
            if (pct >= 40) out += Insight.ZoneFocus(top + 1, pct)
        }
        val moving = ride.samples.filter { it.cadence > 0 }
        if (ride.programId == null && moving.size >= 600) {
            val first = moving.take(moving.size / 2)
            val second = moving.takeLast(moving.size / 2)
            val w1 = avg(first.map { it.watts }); val w2 = avg(second.map { it.watts })
            if (w1 > 0) {
                val change = ((w2 - w1) / w1 * 100).roundedInt()
                if (change >= 5) out += Insight.StrongFinish(change) else if (change <= -10) out += Insight.Faded(-change)
                val h1 = avg(first.map { it.heartRate }.filter { it > 0 }); val h2 = avg(second.map { it.heartRate }.filter { it > 0 })
                if (h1 > 0 && h2 > 0 && abs(change) < 5 && h2 - h1 >= 8) out += Insight.HeartDrift((h2 - h1).roundedInt())
            }
        }
        return out
    }

    private fun avg(v: List<Int>) = if (v.isEmpty()) 0.0 else v.sum().toDouble() / v.size
}

// ---------------------------------------------------------------- banners during a ride

/** A banner during the ride; `title`/`subtitle` are German catalog keys with `args` (the UI translates). */
data class RideBanner(
    val icon: String? = null, val badge: String? = null,
    val title: String, val titleArgs: List<Any> = emptyList(),
    val subtitle: String = "", val subtitleArgs: List<Any> = emptyList(), val trailing: String = "",
)

/** A split after every km (mile), a cheer every 10 min, km medals (2 km before and when earned). One per call. */
class RideMilestones(private val priorKm: Double, private val imperial: Boolean) {
    private val splitKm = if (imperial) Units.KM_PER_MILE else 1.0
    private var nextSplit = 1
    private var nextMinutes = 10
    private var splitElapsed = 0
    private var splitSample = 0
    private var lastSplitSeconds: Int? = null
    private val medalsDone = mutableSetOf<Int>()
    private val nudgesDone = mutableSetOf<Int>()

    companion object {
        val kmMedals = listOf(10, 50, 100, 500, 1000)
        val cheers = listOf("Stark!", "Weiter so!", "Bleib dran!", "Läuft bei dir!")
    }

    fun update(elapsed: Int, km: Double, samples: List<Ride.Sample>): RideBanner? {
        val total = priorKm + km
        for (t in kmMedals) if (priorKm < t) {
            val name = "medal.km-$t.name"
            if (total >= t && medalsDone.add(t)) {
                nudgesDone += t
                return RideBanner(icon = "trophy", title = "Neue Medaille: %s", titleArgs = listOf(name),
                    subtitle = "Insgesamt %d km gefahren.", subtitleArgs = listOf(t))
            }
            val left = t - total
            if (km > 0 && left <= 2 && left > 0 && nudgesDone.add(t)) {
                return RideBanner(icon = "trophy", title = "Noch %s km bis „%s“", titleArgs = listOf(formatFixed(left, 1), name),
                    subtitle = "Die nächste Medaille ist ganz nah.")
            }
        }
        if (km >= nextSplit * splitKm) {
            val seconds = max(1, elapsed - splitElapsed)
            val part = samples.drop(min(splitSample, samples.size)).filter { it.cadence > 0 }
            val watts = if (part.isEmpty()) 0 else part.sumOf { it.watts } / part.size
            val hr = part.filter { it.heartRate > 0 }
            val speed = 3600.0 / seconds
            var line = "Ø ${formatFixed(speed, 1)} ${if (imperial) "mph" else "km/h"}"
            if (watts > 0) line += " · ≈$watts W"
            if (hr.isNotEmpty()) line += " · ♥ ${hr.sumOf { it.heartRate } / hr.size}"
            var time = ProgramMath.format(seconds)
            lastSplitSeconds?.let { if (it != seconds) time += if (seconds < it) " ▲" else " ▼" }
            lastSplitSeconds = seconds
            val n = nextSplit
            nextSplit += 1
            splitElapsed = elapsed
            splitSample = samples.size
            val title = if (!imperial && n % 5 == 0) "%d km geschafft!" else if (imperial) "Meile %d" else "Kilometer %d"
            return RideBanner(badge = "$n", title = title, titleArgs = listOf(n), subtitle = line, trailing = time)
        }
        if (elapsed >= nextMinutes * 60) {
            val m = nextMinutes
            nextMinutes += 10
            return RideBanner(icon = "time", title = "%d Minuten", titleArgs = listOf(m), subtitle = cheers[(m / 10 - 1) % cheers.size])
        }
        return null
    }
}

/** Race against an earlier ride ("ghost"), compared by distance after the same pedalling time. Pro. */
class GhostRace private constructor(val date: Double, val cumulative: List<Double>, private val imperial: Boolean) {
    private var ahead: Boolean? = null
    private var lastBanner = 0
    private var finishedSaid = false

    companion object {
        const val EVERY = 300
        const val MARGIN = 20

        fun of(ghost: Ride, imperial: Boolean): GhostRace? {
            var km = 0.0
            val c = ghost.samples.filter { it.cadence > 0 }.map { km += it.speed / 3600; km }
            return if (c.size >= 300) GhostRace(ghost.date, c, imperial) else null
        }

        /** Same workout (most distance), or for free rides the fastest recent one ≥ 10 min; last ten candidates. */
        fun pick(programId: String?, rides: List<Ride>): Ride? {
            val c = rides.filter { it.programId == programId && it.duration >= 600 }.sortedByDescending { it.date }.take(10)
            return if (programId == null) c.maxByOrNull { it.avgSpeed } else c.maxByOrNull { it.distanceKm }
        }
    }

    fun distance(metres: Int) = if (imperial) "${(metres * 1.0936).roundedInt()} yd" else "$metres m"

    /** `dayLabel` = the ghost ride's date as the UI shows it ("5. Dez."). */
    fun update(elapsed: Int, distanceKm: Double, dayLabel: String): RideBanner? {
        if (elapsed < 60) return null
        if (elapsed > cumulative.size) {
            if (finishedSaid) return null
            finishedSaid = true
            val gap = ((distanceKm - cumulative.last()) * 1000).roundedInt()
            return banner(if (gap >= 0) "Ghost geschlagen!" else "Dein Ghost ist im Ziel", emptyList(), gap, dayLabel)
        }
        val gap = ((distanceKm - cumulative[elapsed - 1]) * 1000).roundedInt()
        if (abs(gap) >= MARGIN) {
            val now = gap > 0
            val was = ahead
            ahead = now
            if (was != null && was != now && elapsed - lastBanner >= 60) {
                lastBanner = elapsed
                return banner(if (now) "Ghost überholt!" else "Dein Ghost zieht vorbei", emptyList(), gap, dayLabel)
            }
        }
        if (elapsed - lastBanner < EVERY) return null
        lastBanner = elapsed
        return if (gap >= 0) banner("Ghost: %s Vorsprung", listOf(distance(gap)), gap, dayLabel)
        else banner("Ghost: %s zurück", listOf(distance(-gap)), gap, dayLabel)
    }

    private fun banner(title: String, args: List<Any>, gap: Int, day: String) = RideBanner(icon = "ghost", title = title, titleArgs = args,
        subtitle = "Gegen deine Fahrt vom %s", subtitleArgs = listOf(day), trailing = (if (gap >= 0) "+" else "−") + distance(abs(gap)))
}

object Units {
    const val KM_PER_MILE = 1.609344
}

/** Free version limits (iOS `ProStore.FreeLimit`). */
object FreeLimit {
    /** Minutes per day the bridge runs without Pro. */
    const val BRIDGE_MINUTES = 10
    /** Presets available without Pro (the first ones). */
    const val PRESETS = 2
    /** Rides visible in the history without Pro. */
    const val HISTORY_RIDES = 5
}
