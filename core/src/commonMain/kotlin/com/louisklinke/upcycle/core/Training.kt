// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.
package com.louisklinke.upcycle.core

import kotlin.random.Random
import kotlin.uuid.Uuid
import kotlinx.serialization.Serializable

// Trainings (iOS: TrainingProgram.swift, CustomWorkouts.swift). Names and details are the German
// source strings of the app's String Catalog, i.e. localisation keys.

@Serializable
data class TrainingProgram(val id: String, val name: String, val detail: String, val steps: List<Step>) {
    /** Resistance relative to the flat-ground level; none = free riding. ERG steps hold a share of FTP. */
    @Serializable
    data class Step(
        val name: String,
        val seconds: Int,
        val resistanceDelta: Int?,
        val ftpPercent: Double? = null,
        /** The FTP test's all-out block: its average power sets the new FTP. */
        val measuresFTP: Boolean = false,
        /** Treadmill: hill in % the app sets for this step. */
        val incline: Double? = null,
        /** Treadmill: suggested speed in km/h, only shown – the belt speed changes on the runner's tap alone. */
        val speedHint: Double? = null,
    ) {
        /** One "how hard" number for the workout graph, across all step kinds. */
        /** Treadmill: hill plus how far the suggested speed is above an easy 5 km/h walk. */
        val intensity: Double? get() = resistanceDelta?.toDouble() ?: ftpPercent?.let { (it - 0.75) * 30 } ?: incline?.let { it + ((speedHint ?: 5.0) - 5.0) * 2 }
    }

    val totalSeconds: Int get() = steps.sumOf { it.seconds }

    companion object {
        private fun repeated(count: Int, block: List<Step>) = List(count) { block }.flatten()
        private val warmUp = Step("Einfahren", 300, 0)
        private val coolDown = Step("Ausfahren", 300, -3)

        fun freeRide(minutes: Int) = TrainingProgram("free-$minutes", "Freies Fahren $minutes min", "Widerstand selbst wählen",
            listOf(Step("Freies Fahren", minutes * 60, null)))

        /** Random intervals between a fixed warm-up and cool-down; intensity 1...3. */
        fun random(minutes: Int, intensity: Int, rng: Random = Random.Default): TrainingProgram {
            val steps = mutableListOf(warmUp)
            var left = max(minutes * 60 - 600, 120)
            while (left > 0) {
                val work = minOf(listOf(20, 30, 45, 60, 90).random(rng), left)
                steps += Step("Hart", work, rng.nextInt(3, 5 + 3 * intensity + 1))
                left -= work
                if (left <= 0) break
                val rest = minOf(listOf(30, 60, 90, 120).random(rng), left)
                steps += Step("Locker", rest, rng.nextInt(-3, 1))
                left -= rest
            }
            steps += coolDown
            val label = listOf("", "Leicht", "Mittel", "Hart")[intensity]
            return TrainingProgram("random-${Uuid.random()}", "Zufall $minutes min · $label", "${steps.size - 2} zufällige Abschnitte", steps)
        }

        private fun max(a: Int, b: Int) = if (a > b) a else b

        private fun walk(name: String, seconds: Int, incline: Double, speed: Double) = Step(name, seconds, null, incline = incline, speedHint = speed)
        private val walkWarmUp = walk("Einfahren", 300, 1.0, 4.0)
        private val walkCoolDown = walk("Ausfahren", 300, 0.0, 3.5)

        /** Treadmill programs: they set the hill, the speed is a hint (safety). Walking pads go to ~6 km/h. */
        val treadmillPresets: List<TrainingProgram> = listOf(
            TrainingProgram("tm-walk-intervals", "Geh-Intervalle", "5 × 3 min zügig gehen, 2 min locker",
                listOf(walkWarmUp) + repeated(5, listOf(walk("Zügig", 180, 1.0, 6.0), walk("Locker", 120, 1.0, 4.5))) + walkCoolDown),
            TrainingProgram("tm-hill-walk", "Hügel-Walk", "Steigung in 3-min-Stufen hoch bis 10 % und wieder runter",
                listOf(walkWarmUp) + listOf(2.0, 4.0, 6.0, 8.0).map { walk("Anstieg", 180, it, 5.0) } + walk("Gipfel", 180, 10.0, 4.5) +
                    listOf(8.0, 6.0, 4.0, 2.0).map { walk("Bergab", 180, it, 5.0) } + walkCoolDown),
            TrainingProgram("tm-endurance-walk", "Ausdauer-Walk 40", "30 min zügig bei 5 % Steigung",
                listOf(walkWarmUp, walk("Bergauf", 1800, 5.0, 5.5), walkCoolDown)),
            TrainingProgram("tm-run-intervals", "Lauf-Intervalle", "8 × 1 min laufen, 2 min gehen",
                listOf(walkWarmUp) + repeated(8, listOf(walk("Laufen", 60, 1.0, 9.0), walk("Gehen", 120, 1.0, 5.0))) + walkCoolDown),
        )

        /** The program list for a machine: treadmills get their own. */
        fun presets(kind: Equipment) = if (kind == Equipment.treadmill) treadmillPresets else presets

        val presets: List<TrainingProgram> = listOf(
            TrainingProgram("first-ride", "Erstes Training", "20 min locker mit sanften Wellen – zum Reinkommen",
                listOf(warmUp) + repeated(2, listOf(Step("Locker", 180, 0), Step("Etwas zügiger", 120, 2))) + coolDown),
            TrainingProgram("intervals", "Intervalle 6×1", "6 × 1 min hart, 2 min locker",
                listOf(warmUp) + repeated(6, listOf(Step("Hart", 60, 8), Step("Locker", 120, -2))) + coolDown),
            TrainingProgram("pyramid", "Pyramide", "In 2-min-Stufen hoch und wieder runter",
                listOf(warmUp) + listOf(2, 4, 6, 8, 6, 4, 2).map { Step("Stufe +$it", 120, it) } + coolDown),
            TrainingProgram("tabata", "Tabata", "8 × 20 s Vollgas, 10 s Pause",
                listOf(warmUp) + repeated(8, listOf(Step("Vollgas", 20, 12), Step("Pause", 10, -4))) + coolDown),
            TrainingProgram("hills", "Bergtour", "3 lange Anstiege mit Abfahrten",
                listOf(warmUp) + repeated(3, listOf(Step("Anstieg", 180, 4), Step("Steil", 120, 8), Step("Gipfel", 60, 11),
                    Step("Abfahrt", 180, -3))) + coolDown),
            TrainingProgram("sweetspot", "Sweet Spot", "3 × 8 min zügig, 3 min locker",
                listOf(warmUp) + repeated(3, listOf(Step("Sweet Spot", 480, 5), Step("Locker", 180, -2))) + coolDown),
            TrainingProgram("sprints", "Sprints", "10 × 15 s Sprint, 45 s rollen",
                listOf(warmUp) + repeated(10, listOf(Step("Sprint", 15, 10), Step("Rollen", 45, -3))) + coolDown),
            TrainingProgram("endurance", "Ausdauer 45", "35 min gleichmäßig, leicht über flach",
                listOf(warmUp, Step("Ausdauer", 2100, 2), coolDown)),
            TrainingProgram("ftp-test", "Leistungstest", "20 min so hart wie möglich – misst deine Leistung",
                listOf(Step("Einfahren", 600, 0)) + repeated(3, listOf(Step("Antritt", 60, 6), Step("Locker", 60, -2))) +
                    listOf(Step("Erholen", 300, -2), Step("20 min Vollgas", 1200, null, measuresFTP = true), coolDown)),
            TrainingProgram("erg-sweetspot", "Auto-Watt Sweet Spot", "3 × 8 min bei 90 % deiner Leistung – Watt werden gehalten",
                listOf(Step("Einfahren", 300, null, 0.55)) +
                    repeated(3, listOf(Step("Sweet Spot", 480, null, 0.9), Step("Locker", 180, null, 0.55))) +
                    Step("Ausfahren", 300, null, 0.5)),
            TrainingProgram("erg-vo2", "Auto-Watt VO2max", "5 × 3 min bei 110 % deiner Leistung",
                listOf(Step("Einfahren", 600, null, 0.55)) +
                    repeated(5, listOf(Step("Hart", 180, null, 1.1), Step("Locker", 180, null, 0.5))) +
                    Step("Ausfahren", 300, null, 0.5)),
            TrainingProgram("recovery", "Regeneration", "20 min ganz locker", listOf(Step("Locker", 1200, -3))),
        )
    }
}

object ProgramMath {
    /** Standard 20-minute test: FTP ≈ 95 % of the average power. */
    fun ftp(averageWatts: Int): Int = (averageWatts * 0.95).roundedInt()

    /** "m:ss". */
    fun format(seconds: Int): String = "${seconds / 60}:${(seconds % 60).toString().padStart(2, '0')}"

    /** Level for a step's resistance delta: flat level + delta, at least `minLevel`, at most 32. */
    fun level(flat: Int, delta: Int, minLevel: Int): Int = minOf(maxOf(flat + delta, minLevel), MAX_RESISTANCE)

    /** ERG target for a step's share of FTP. */
    fun ergTarget(ftp: Int, percent: Double): Int = (ftp.toDouble() * percent).roundedInt()
}

/**
 * Walks through a training (iOS: `ProgramRunner`). The clock only runs while pedalling and not paused.
 * Call `tick` once a second; effects go to the callbacks.
 */
class ProgramRunner(
    var settings: RideSettings = RideSettings(),
    val onResistance: (Int) -> Unit = {},
    /** ERG target for the current step (null = no ERG). */
    val onErgTarget: (Int?) -> Unit = {},
    /** Treadmill step: set this hill (%). */
    val onIncline: (Double) -> Unit = {},
    val onStepChange: () -> Unit = {},
    /** A finished FTP test (the new FTP; store it). */
    val onFtpResult: (Int) -> Unit = {},
) {
    var program: TrainingProgram? = null; private set
    var stepIndex = 0; private set
    var stepRemaining = 0; private set
    var isFinished = false; private set
    var isPaused = false
    var ftpResult: Int? = null; private set
    private var ftpSum = 0
    private var ftpCount = 0

    val isRunning get() = program != null && !isFinished
    val currentStep get() = program?.steps?.get(stepIndex)
    /** Only then does the training override manual / bridge resistance. */
    val controlsResistance get() = isRunning && (currentStep?.resistanceDelta != null || currentStep?.ftpPercent != null || currentStep?.incline != null)
    /** "Hart · 0:42 (3/14)", null while riding freely or after the training. */
    val stepLabel: String? get() {
        val p = program ?: return null
        val step = currentStep ?: return null
        if (!isRunning) return null
        return "${step.name} · ${ProgramMath.format(stepRemaining)} (${stepIndex + 1}/${p.steps.size})"
    }

    val totalRemaining: Int get() {
        val p = program ?: return 0
        if (!isRunning) return 0
        return stepRemaining + p.steps.drop(stepIndex + 1).sumOf { it.seconds }
    }

    fun start(program: TrainingProgram?) {
        stop()
        this.program = program ?: return
        isFinished = false
        enter(0)
    }

    fun stop() {
        program = null
        isFinished = false
        isPaused = false
        onErgTarget(null)
    }

    fun skipStep() {
        val p = program ?: return
        if (!isRunning) return
        finishFtpMeasurement()
        if (stepIndex + 1 < p.steps.size) enter(stepIndex + 1) else finish()
    }

    fun tick(isPedaling: Boolean, currentWatts: Int) {
        if (!isRunning || isPaused || !isPedaling) return
        if (currentStep?.measuresFTP == true) { ftpSum += currentWatts; ftpCount += 1 }
        stepRemaining -= 1
        if (stepRemaining <= 0) skipStep()
    }

    private fun enter(index: Int) {
        val step = program!!.steps[index]
        stepIndex = index
        stepRemaining = step.seconds
        onErgTarget(step.ftpPercent?.let { ProgramMath.ergTarget(settings.ftp, it) })
        step.resistanceDelta?.let { onResistance(ProgramMath.level(settings.flatResistance, it, settings.minResistance)) }
        step.incline?.let(onIncline)
        if (step.measuresFTP) { ftpSum = 0; ftpCount = 0; ftpResult = null }
        onStepChange()
    }

    private fun finish() {
        isFinished = true
        onErgTarget(null)
        if (program?.steps?.any { it.resistanceDelta != null } == true) {
            onResistance(ProgramMath.level(settings.flatResistance, 0, settings.minResistance))
        }
        onStepChange()
    }

    /** Needs at least 10 minutes of pedalling in the block. */
    private fun finishFtpMeasurement() {
        if (currentStep?.measuresFTP != true || ftpCount < 600) return
        val ftp = ProgramMath.ftp(ftpSum / ftpCount)
        ftpResult = ftp
        onFtpResult(ftp)
    }
}

/** The rider's own trainings, as a list (persist it as JSON with kotlinx.serialization). */
object CustomWorkouts {
    fun newID() = "custom-${Uuid.random().toString().uppercase()}"
    fun save(all: List<TrainingProgram>, w: TrainingProgram): List<TrainingProgram> =
        if (all.any { it.id == w.id }) all.map { if (it.id == w.id) w else it } else listOf(w) + all
    fun delete(all: List<TrainingProgram>, id: String) = all.filter { it.id != id }
}

/**
 * Zwift .zwo import. Power in .zwo is a share of FTP → ERG steps. Ramps become up to 10 one-minute-ish
 * steps that climb or fall. Returns null for anything that isn't a workout file.
 */
object ZwoImporter {
    fun parse(xml: String, fallbackName: String = "Import"): TrainingProgram? {
        val steps = mutableListOf<TrainingProgram.Step>()
        val name = StringBuilder()
        var sawWorkout = false
        var inName = false
        val ok = MiniXml.parse(xml,
            start = { element, attrs ->
                val e = element.lowercase()
                fun num(key: String) = attrs.entries.firstOrNull { it.key.lowercase() == key.lowercase() }?.value?.toDoubleOrNull()
                val duration = (num("Duration") ?: 0.0).toInt()
                when (e) {
                    "workout" -> sawWorkout = true
                    "name" -> inName = true
                    "steadystate" -> num("Power")?.let { steps += step(it, duration) }
                    "warmup", "cooldown", "ramp" -> {
                        val low = num("PowerLow") ?: 0.5
                        val high = num("PowerHigh") ?: low
                        steps += ramp(low, high, duration, if (e == "warmup") "Einfahren" else if (e == "cooldown") "Ausfahren" else null)
                    }
                    "intervalst" -> {
                        val repeats = (num("Repeat") ?: 1.0).toInt()
                        val on = step(num("OnPower") ?: 1.0, (num("OnDuration") ?: 0.0).toInt())
                        val off = step(num("OffPower") ?: 0.5, (num("OffDuration") ?: 0.0).toInt())
                        repeat(maxOf(repeats, 1)) { steps += listOf(on, off).filter { it.seconds > 0 } }
                    }
                    "freeride", "maxeffort" -> if (duration > 0) {
                        steps += TrainingProgram.Step(if (e == "maxeffort") "Vollgas" else "Frei", duration, null)
                    }
                }
            },
            end = { if (it.lowercase() == "name") inName = false },
            text = { if (inName) name.append(it) })
        if (!ok || !sawWorkout || steps.isEmpty()) return null
        val n = name.toString().trim()
        return TrainingProgram(CustomWorkouts.newID(), n.ifEmpty { fallbackName }, "Importiert aus Zwift", steps)
    }

    private fun step(power: Double, seconds: Int, name: String? = null) =
        TrainingProgram.Step(name ?: label(power), seconds, null, swiftRound(power * 100) / 100)

    private fun ramp(low: Double, high: Double, seconds: Int, name: String?): List<TrainingProgram.Step> {
        if (seconds <= 0) return emptyList()
        val chunks = maxOf(1, minOf(seconds / 60, 10))
        val base = seconds / chunks
        return (0 until chunks).map { i ->
            val t = if (chunks == 1) 0.5 else i.toDouble() / (chunks - 1).toDouble()
            val len = if (i == chunks - 1) seconds - base * (chunks - 1) else base
            step(low + (high - low) * t, len, name)
        }
    }

    fun label(power: Double): String = when {
        power < 0.6 -> "Locker"
        power < 0.76 -> "Ausdauer"
        power < 0.91 -> "Tempo"
        power < 1.06 -> "Schwelle"
        else -> "Hart"
    }
}

/**
 * Just enough XML for .zwo files: elements, attributes, text, comments, declarations, entities.
 * Returns false on malformed input (unbalanced tags, no root). ponytail: no DTDs/namespaces; a real
 * parser if .zwo files from the wild need them.
 */
internal object MiniXml {
    fun parse(xml: String, start: (String, Map<String, String>) -> Unit, end: (String) -> Unit, text: (String) -> Unit): Boolean {
        val stack = ArrayDeque<String>()
        var sawRoot = false
        var i = 0
        while (i < xml.length) {
            if (xml[i] != '<') {
                val next = xml.indexOf('<', i).let { if (it < 0) xml.length else it }
                val chunk = xml.substring(i, next)
                if (stack.isEmpty() && chunk.isNotBlank()) return false   // text outside the root
                if (stack.isNotEmpty()) text(decode(chunk) ?: return false)
                i = next
                continue
            }
            when {
                xml.startsWith("<!--", i) -> i = xml.indexOf("-->", i).takeIf { it >= 0 }?.plus(3) ?: return false
                xml.startsWith("<![CDATA[", i) -> {
                    val e = xml.indexOf("]]>", i).takeIf { it >= 0 } ?: return false
                    if (stack.isEmpty()) return false
                    text(xml.substring(i + 9, e)); i = e + 3
                }
                xml.startsWith("<?", i) || xml.startsWith("<!", i) -> i = xml.indexOf('>', i).takeIf { it >= 0 }?.plus(1) ?: return false
                xml.startsWith("</", i) -> {
                    val e = xml.indexOf('>', i).takeIf { it >= 0 } ?: return false
                    val n = xml.substring(i + 2, e).trim()
                    if (stack.removeLastOrNull() != n) return false
                    end(n); i = e + 1
                }
                else -> {
                    val e = tagEnd(xml, i) ?: return false
                    var body = xml.substring(i + 1, e)
                    val selfClosing = body.endsWith("/")
                    if (selfClosing) body = body.dropLast(1)
                    val n = body.takeWhile { !it.isWhitespace() }
                    if (n.isEmpty() || (stack.isEmpty() && sawRoot)) return false
                    val attrs = attributes(body.substring(n.length)) ?: return false
                    sawRoot = true
                    start(n, attrs)
                    if (selfClosing) end(n) else stack.addLast(n)
                    i = e + 1
                }
            }
        }
        return sawRoot && stack.isEmpty()
    }

    /** The `>` closing the tag at `from`, skipping quoted attribute values. */
    private fun tagEnd(xml: String, from: Int): Int? {
        var quote: Char? = null
        for (j in from + 1 until xml.length) {
            val c = xml[j]
            if (quote != null) { if (c == quote) quote = null } else if (c == '"' || c == '\'') quote = c else if (c == '>') return j
        }
        return null
    }

    private val attr = Regex("""\s*([^\s=]+)\s*=\s*("([^"]*)"|'([^']*)')""")

    private fun attributes(s: String): Map<String, String>? {
        val out = mutableMapOf<String, String>()
        var pos = 0
        while (pos < s.length) {
            if (s.substring(pos).isBlank()) break
            val m = attr.matchAt(s, pos) ?: return null
            out[m.groupValues[1]] = decode(m.groups[3]?.value ?: m.groupValues[4]) ?: return null
            pos = m.range.last + 1
        }
        return out
    }

    private fun decode(s: String): String? {
        if ('&' !in s) return s
        val out = StringBuilder()
        var i = 0
        while (i < s.length) {
            if (s[i] != '&') { out.append(s[i++]); continue }
            val e = s.indexOf(';', i).takeIf { it > i } ?: return null
            val ent = s.substring(i + 1, e)
            out.append(when {
                ent == "amp" -> "&"; ent == "lt" -> "<"; ent == "gt" -> ">"; ent == "quot" -> "\""; ent == "apos" -> "'"
                ent.startsWith("#x") -> ent.drop(2).toIntOrNull(16)?.let { Char(it).toString() } ?: return null
                ent.startsWith("#") -> ent.drop(1).toIntOrNull()?.let { Char(it).toString() } ?: return null
                else -> return null
            })
            i = e + 1
        }
        return out.toString()
    }
}
