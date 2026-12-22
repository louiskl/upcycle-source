// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import com.louisklinke.upcycle.core.*
import java.io.File
import kotlin.math.abs
import kotlin.math.max
import kotlin.test.Test
import kotlin.test.assertTrue
import kotlinx.serialization.json.*

/** Runs the JSON files in core/testdata, the vectors the iOS app wrote (see PitPatBridgeTests/VectorTests.swift). */
class VectorTest {
    private val folder = File("testdata")

    @Test fun allVectors() {
        val failures = mutableListOf<String>()
        var count = 0
        for (file in folder.listFiles { f -> f.extension == "json" && f.name != "fixtures.json" }!!.sorted()) {
            for (c in Json.parseToJsonElement(file.readText()).jsonArray) {
                val case = c.jsonObject
                val fn = case["fn"]!!.jsonPrimitive.content
                val args = case["args"]?.jsonObject ?: JsonObject(emptyMap())
                val expected = case["out"] ?: JsonPrimitive("<missing>")
                count++
                val actual = try { toJson(Eval.run(fn, args)) } catch (e: Throwable) { JsonPrimitive("error: $e") }
                if (!same(expected, actual)) failures += "${file.name} $fn $args\n  expected $expected\n  got      $actual"
            }
        }
        println("$count vectors, ${failures.size} failures")
        assertTrue(failures.isEmpty(), failures.joinToString("\n"))
    }

    private fun same(a: JsonElement, b: JsonElement): Boolean = when {
        a is JsonNull || b is JsonNull -> a is JsonNull && b is JsonNull
        a is JsonArray && b is JsonArray -> a.size == b.size && a.zip(b).all { (x, y) -> same(x, y) }
        a is JsonObject && b is JsonObject -> a.keys == b.keys && a.all { (k, v) -> same(v, b[k]!!) }
        a is JsonPrimitive && b is JsonPrimitive -> when {
            a.isString || b.isString -> a.isString && b.isString && a.content == b.content
            a.booleanOrNull != null || b.booleanOrNull != null -> a.booleanOrNull == b.booleanOrNull
                // NSNumber booleans recorded as 0/1 never happen with JSONSerialization, but be lenient.
                || a.doubleOrNull == b.booleanOrNull?.let { if (it) 1.0 else 0.0 }
            else -> abs(a.double - b.double) <= 1e-9 * max(1.0, abs(a.double))
        }
        else -> false
    }
}

private fun toJson(v: Any?): JsonElement = when (v) {
    null -> JsonNull
    is JsonElement -> v
    is Boolean -> JsonPrimitive(v)
    is Number -> JsonPrimitive(v)
    is String -> JsonPrimitive(v)
    is ByteArray -> JsonPrimitive(v.toHex())
    is BikeReading -> toJson(mapOf("cadence" to v.cadence, "watts" to v.watts, "speedKmh" to v.speedKmh, "level" to v.level, "distanceKm" to v.distanceKm))
    is RevolutionData -> toJson(mapOf("revolutions" to v.revolutions, "eventTime" to v.eventTime))
    is ResistanceRange -> toJson(mapOf("min" to v.min, "max" to v.max, "step" to v.step))
    is Map<*, *> -> JsonObject(v.entries.associate { it.key.toString() to toJson(it.value) })
    is List<*> -> JsonArray(v.map(::toJson))
    else -> error("no JSON for $v")
}

private fun JsonObject.int(k: String) = this[k]!!.jsonPrimitive.double.toInt()
private fun JsonObject.long(k: String) = this[k]!!.jsonPrimitive.long
private fun JsonObject.dbl(k: String) = this[k]!!.jsonPrimitive.double
private fun JsonObject.bool(k: String) = this[k]!!.jsonPrimitive.boolean
private fun JsonObject.str(k: String) = this[k]!!.jsonPrimitive.content
private fun JsonObject.hex(k: String) = str(k).hexToBytes()
private fun JsonObject.strings(k: String) = this[k]!!.jsonArray.map { it.jsonPrimitive.content }
private fun JsonObject.ints(k: String) = this[k]!!.jsonArray.map { it.jsonPrimitive.int }
private fun JsonObject.objs(k: String) = this[k]!!.jsonArray.map { it.jsonObject }

private fun steps(p: TrainingProgram) = p.steps.map {
    mapOf("seconds" to it.seconds, "delta" to it.resistanceDelta, "ftpPercent" to it.ftpPercent, "measuresFTP" to it.measuresFTP)
}

private fun ride(a: JsonObject) = Ride.create("test", a.dbl("date"), a.str("name"), a.dbl("distanceKm"),
    a["samples"]!!.jsonArray.map { s ->
        val v = s.jsonArray.map { it.jsonPrimitive.double }
        Ride.Sample(v[0].toInt(), v[1].toInt(), v[2].toInt(), v[3], v[4].toInt(), v[5].toInt())
    })

private val fixtures by lazy { Json.parseToJsonElement(File("testdata/fixtures.json").readText()).jsonObject }
private val utc = Cal(kotlinx.datetime.TimeZone.UTC, kotlinx.datetime.DayOfWeek.MONDAY)

private fun fixtureRide(o: JsonObject): Ride {
    val p = o["programId"]?.jsonPrimitive?.contentOrNull
    return ride(o).copy(id = o.str("id")).let { r ->
        r.copy(programId = p, completedProgram = o["completedProgram"]?.jsonPrimitive?.booleanOrNull,
            bridgeSeconds = o["bridgeSeconds"]?.jsonPrimitive?.intOrNull, watchHeartRate = o["watchHeartRate"]?.jsonPrimitive?.booleanOrNull)
    }
}
private fun rides(a: JsonObject): List<Ride> {
    val all = fixtures[a.str("rides")]!!.jsonArray.map { fixtureRide(it.jsonObject) }
    return a["count"]?.let { all.take(it.jsonPrimitive.int) } ?: all
}
private fun fixtureRide(id: String) = fixtures["hist"]!!.jsonArray.map { fixtureRide(it.jsonObject) }.first { it.id == id }
private fun samples(a: JsonObject) = a["ride"]?.let { fixtureRide(it.jsonPrimitive.content).samples }
    ?: ride(buildJsonObject { put("date", 0); put("name", ""); put("distanceKm", 0); put("samples", a["samples"]!!) }).samples

private fun insight(i: Insight): Map<String, Any> = when (i) {
    is Insight.RecordOf -> mapOf("type" to "record", "record" to i.record.name)
    is Insight.ZoneFocus -> mapOf("type" to "zoneFocus", "zone" to i.zone, "percent" to i.percent)
    is Insight.VsSimilar -> mapOf("type" to "vsSimilar", "percent" to i.percent, "rides" to i.rides)
    is Insight.Efficiency -> mapOf("type" to "efficiency", "percent" to i.percent)
    is Insight.StrongFinish -> mapOf("type" to "strongFinish", "percent" to i.percent)
    is Insight.Faded -> mapOf("type" to "faded", "percent" to i.percent)
    is Insight.HeartDrift -> mapOf("type" to "heartDrift", "bpm" to i.bpm)
}

private object Eval {
    fun run(fn: String, a: JsonObject): Any? = when (fn) {
        "levels.device" -> BikeLevels.device(a.int("app"), a.int("lo"), a.int("hi"))
        "levels.app" -> BikeLevels.app(a.int("device"), a.int("lo"), a.int("hi"))
        "levels.speed" -> BikeLevels.speed(a.int("cadence"))
        "bytes.sum8" -> a.hex("hex").sum8
        "bytes.xor8" -> a.hex("hex").xor8
        "power.estimate" -> PowerModel.estimatedWatts(a.int("level"), a.int("cadence"), a.dbl("factor"))
        "power.distanceStep" -> PowerModel.distanceStep(a.dbl("speedKmh"), a["dt"]?.jsonPrimitive?.doubleOrNull)
        "erg.level" -> PowerModel.ergLevel(a.int("watts"), a.dbl("cadence"), a.dbl("factor"), a.int("minLevel"))
        "manager.looksLikeFitness" -> BikeDrivers.looksLikeFitnessEquipment(a.str("name"), a.strings("services"))
        "drivers.match" -> BikeDrivers.driver(a.str("name"), a.strings("services"))?.id

        "ftms.indoorBikeData" -> FtmsParser.indoorBikeData(a.hex("hex"))?.let {
            mapOf("speedKmh" to it.speedKmh, "cadence" to it.cadence, "distanceMeters" to it.distanceMeters,
                "resistance" to it.resistance, "power" to it.power, "heartRate" to it.heartRate)
        }
        "ftms.features" -> FtmsParser.features(a.hex("hex"))?.let {
            mapOf("powerMeasurement" to it.powerMeasurement, "resistanceTarget" to it.resistanceTarget,
                "powerTarget" to it.powerTarget, "simulation" to it.simulation)
        }
        "ftms.range" -> FtmsParser.resistanceRange(a.hex("hex"))
        "ftms.deviceValue" -> ResistanceRange(a.dbl("min"), a.dbl("max"), a.dbl("step")).deviceValue(a.int("level"), a.int("appMax"))
        "ftms.appLevel" -> ResistanceRange(a.dbl("min"), a.dbl("max"), a.dbl("step")).appLevel(a.dbl("value"), a.int("appMax"))
        "ftms.controlPoint" -> FtmsParser.controlPointResponse(a.hex("hex"))?.let { mapOf("opcode" to it.opcode, "result" to it.result) }
        "ftms.cmd" -> when (a.str("op")) {
            "setResistance" -> FtmsCommand.setResistance(a.dbl("value"))
            "setResistance16" -> FtmsCommand.setResistance16(a.dbl("value"))
            "setTargetPower" -> FtmsCommand.setTargetPower(a.dbl("value").toInt())
            "simulation" -> FtmsCommand.simulation(a.dbl("value"))
            "requestControl" -> FtmsCommand.requestControl
            "startOrResume" -> FtmsCommand.startOrResume
            else -> FtmsCommand.stop
        }
        "ftms.quirks" -> FtmsQuirks.forName(a.str("name")).let { q ->
            mapOf("readOnly" to q.readOnly, "deviceRange" to q.deviceRange, "levelScale" to q.levelScale,
                "twoByteResistance" to q.twoByteResistance, "forceResistanceLevel" to q.forceResistanceLevel,
                "forcePowerTarget" to q.forcePowerTarget, "minResistanceInterval" to q.minResistanceInterval,
                "controlRetryDelay" to q.controlRetryDelay, "resendEveryTick" to q.resendEveryTick,
                "wakeWithSimulation" to q.wakeWithSimulation, "stopBeforeStart" to q.stopBeforeStart,
                "sendLevelTimes10" to q.sendLevelTimes10, "ignoresReportedLevel" to q.ignoresReportedLevel)
        }
        "cps.power" -> CyclingParser.power(a.hex("hex"))?.let { mapOf("power" to it.power, "wheel" to it.wheel, "crank" to it.crank) }
        "csc.measure" -> CyclingParser.speedCadence(a.hex("hex"))?.let { mapOf("wheel" to it.wheel, "crank" to it.crank) }
        "cadence.track" -> CadenceTracker().let { t ->
            a.objs("steps").map { s ->
                if ("expire" in s) t.expire(s.dbl("t"))
                else t.update(RevolutionData(s.long("revolutions"), s.int("eventTime")), s.dbl("tps"), s.dbl("t"))
                t.rpm
            }
        }

        "pitpat.parse" -> PitPat.parse(a.hex("hex"))
        "pitpat.resistance" -> PitPat.resistanceCommand(a.int("level").coerceIn(0, 255))
        "domyos.parse" -> Domyos.parse(a.hex("hex"))
        "domyos.resistance" -> Domyos.resistanceCommand(a.int("level"))
        "domyos.init" -> Domyos.initCommands(a.bool("startPressed"))
        "domyos.reassemble" -> Buffer().let { p -> a.strings("chunks").map { Domyos.reassemble(p, it.hexToBytes()) } }
        "echelon.parse" -> when (val p = Echelon.parse(a.hex("hex"))) {
            is Echelon.Packet.Level -> mapOf("type" to "level", "level" to p.level)
            is Echelon.Packet.Range -> mapOf("type" to "range", "min" to p.min, "max" to p.max)
            is Echelon.Packet.Metrics -> mapOf("type" to "metrics", "cadence" to p.cadence, "distanceKm" to p.distanceKm)
            Echelon.Packet.Locked -> mapOf("type" to "locked")
            Echelon.Packet.Unlocked -> mapOf("type" to "unlocked")
            null -> null
        }
        "echelon.poll" -> Echelon.pollCommand(a.int("counter"))
        "echelon.resistance" -> Echelon.resistanceCommand(a.int("level"))
        "echelon.watts" -> Echelon.watts(a.int("level"), a.int("cadence"))
        "sportstech.parse" -> Sportstech.parse(a.hex("hex"))
        "sportstech.resistance" -> Sportstech.resistanceCommand(a.int("level"))
        "yesoul.parse" -> Yesoul.parse(a.hex("hex"))
        "fitshow.variant" -> FitShow.variant(a.str("name"))?.name
        "fitshow.parse" -> FitShow.parse(a.hex("hex"), FitShow.Variant.valueOf(a.str("variant")))
        "fitshow.resistance" -> FitShow.resistanceCommand(a.int("level"))
        "fitshow.init" -> FitShow.initCommands(FitShow.Variant.valueOf(a.str("variant")))
        "fitshow.looksLikeBike" -> FitShow.looksLikeBikeAnswer(a.hex("hex"))
        "schwinn170.run" -> Schwinn170.State().let { s ->
            a.objs("steps").map { if ("idle" in it) Schwinn170.idle(s, it.dbl("t")) else Schwinn170.apply(it.hex("hex"), s, it.dbl("t")) }
        }
        "lifespan.run" -> Lifespan.State().let { s -> a.objs("steps").map { Lifespan.apply(it.hex("hex"), it.int("query"), s) } }
        "lifespan.watts" -> Lifespan.watts(a.int("raw"), a.int("level"), a.int("cadence"))
        "keep.parseOld" -> Keep.parseOld(a.hex("hex"))
        "keep.payloads" -> mapOf("oldInit" to Keep.oldInit, "deviceID" to Keep.deviceIDPayload, "auth" to Keep.authPayload,
            "mode" to Keep.modePayload, "status" to Keep.statusPayload, "metricsQuery" to Keep.metricsQuery)
        "keep.frame" -> Keep.frame(a.hex("payload"), a.int("seq"), a.long("session"))
        "keep.crc16" -> Keep.crc16(a.hex("hex"))
        "keep.varint" -> Keep.varint(a.long("value"))
        "keep.resistancePayload" -> Keep.resistancePayload(a.int("level"))
        "keep.fields" -> Keep.fields(a.hex("hex"))
        "keep.parseNew" -> when (val p = Keep.parseNew(a.hex("hex"))) {
            is Keep.NewPacket.Metrics -> mapOf("type" to "metrics", "reading" to p.reading)
            is Keep.NewPacket.Level -> mapOf("type" to "level", "level" to p.level)
            null -> null
        }
        "keep.extract" -> Buffer().let { b ->
            a.strings("chunks").map { b.bytes += it.hexToBytes(); Keep.extractFrames(b) }
        }
        "keep.extractFramed" -> Buffer(a.strings("payloads").mapIndexed { i, p ->
            Keep.frame(p.hexToBytes(), 0xA0 + i * 0x100, a.long("session"))
        }.reduce { x, y -> x + y }).let { Keep.extractFrames(it) }
        "sole.parse" -> Sole.parse(a.hex("hex"))
        "sole.parseLevel" -> Sole.parseLevel(a.hex("hex"))
        "sole.step" -> Sole.step(a.int("from"), a.int("to"))
        "sole.init" -> if (a.bool("r92")) Sole.initR92 else Sole.initLCB
        "toorx.variant" -> Toorx.variant(a.str("name"))?.let {
            mapOf("name" to it.name, "id" to it.id, "resistanceID" to it.resistanceID, "lengths" to it.lengths.sorted(),
                "speedFromCadence" to it.speedFromCadence, "init" to it.initSequence)
        }
        "toorx.parse" -> Toorx.parse(a.hex("hex"), Toorx.variant(a.str("name"))!!)
        "toorx.resistance" -> Toorx.resistanceCommand(a.int("level"), Toorx.variant(a.str("name"))!!)
        "toorx.poll" -> Toorx.pollCommand(Toorx.variant(a.str("name"))!!)
        "sportsplus.variant" -> Sportsplus.variant(a.str("name"))?.name
        "sportsplus.poll" -> Sportsplus.pollCommand(a.int("level"))
        "sportsplus.run" -> Sportsplus.State().let { s ->
            val v = Sportsplus.Variant.valueOf(a.str("variant"))
            a.strings("steps").map {
                val changed = Sportsplus.apply(it.hexToBytes(), v, s)
                mapOf("changed" to changed, "cadence" to s.cadence, "speedKmh" to s.speedKmh, "watts" to s.watts)
            }
        }
        "skandika.poll" -> Skandika.pollCommand(a.int("level"))
        "skandika.isX2000" -> Skandika.isX2000(a.str("name"))
        "skandika.run" -> Skandika.State().let { s ->
            a.strings("steps").map {
                val changed = Skandika.apply(it.hexToBytes(), s, a.bool("x2000"))
                mapOf("changed" to changed, "cadence" to s.cadence, "speedKmh" to s.speedKmh, "watts" to s.watts, "level" to s.level)
            }
        }
        "ultrasport.parse" -> Ultrasport.parse(a.hex("hex"))
        "pafers.parse" -> Pafers.parse(a.hex("hex"))
        "pafers.resistance" -> Pafers.resistanceCommand(a.int("level"))
        "nautilus.parse" -> Nautilus.parse(a.hex("hex"), a.bool("mph"))
        "flywheel.frame" -> Flywheel.frame(a.int("id"), a.hex("hex"))
        "flywheel.extract" -> Buffer().let { b ->
            a.strings("chunks").map { b.bytes += it.hexToBytes(); Flywheel.extractFrames(b).map { f -> mapOf("id" to f.id, "data" to f.data) } }
        }
        "flywheel.parseLive" -> Flywheel.parseLive(a.hex("hex"))
        "mcf.frame" -> Mcf.frame(a.int("cmd"), a.hex("hex"))
        "mcf.parse" -> Mcf.parse(a.hex("hex"))
        "horizon.resistance" -> HorizonGR7.resistanceCommand(a.int("level"))
        "horizon.parseVendor" -> HorizonGR7.parseVendor(a.hex("hex"))
        "inspire.parse" -> Inspire.parse(a.hex("hex"))
        "chrono.parse" -> Chrono.parse(a.hex("hex"))
        "volava.parse" -> Volava.parse(a.hex("hex"))
        "xcx.parse" -> Xcx.parse(a.hex("hex"))
        "mepanel.run" -> MePanel.State().let { s ->
            a.strings("steps").map {
                val changed = MePanel.apply(it.hexToBytes(), s)
                mapOf("changed" to changed, "cadence" to s.cadence, "speedKmh" to s.speedKmh, "watts" to s.watts)
            }
        }
        "apex.parse" -> Apex.parse(a.hex("hex"))
        "apex.command" -> Apex.command(a.int("t"))
        "technogym.resistance" -> Technogym.resistanceCommand(a.int("level100"))
        "technogym.power" -> Technogym.powerCommand(a.int("watts"))
        "cycleops.watts" -> CycleOps.watts(a.int("level100"))
        "cycleops.erg" -> CycleOps.ergCommand(a.int("watts"))
        "bkool.init" -> Bkool.initPages(a.bool("fitnessBike"))
        "bkool.power" -> Bkool.powerPage(a.int("watts"))
        "bkool.grade" -> Bkool.gradePage(a.dbl("grade"))
        "bkool.vendorCadence" -> Bkool.vendorCadence(a.hex("hex"))
        "kettler.power" -> KettlerC12.powerCommand(a.int("watts"), a.int("seq"))
        "npe.level" -> NpeCable.level(a.hex("hex"))

        "program.presets" -> TrainingProgram.presets.map { mapOf("id" to it.id, "totalSeconds" to it.totalSeconds, "steps" to steps(it)) }
        "program.freeRide" -> TrainingProgram.freeRide(a.int("minutes")).let { mapOf("id" to it.id, "totalSeconds" to it.totalSeconds, "steps" to steps(it)) }
        "program.ftp" -> ProgramMath.ftp(a.int("avg"))
        "program.format" -> ProgramMath.format(a.int("seconds"))
        "program.level" -> ProgramMath.level(a.int("flat"), a.int("delta"), a.int("minLevel"))
        "program.ergTarget" -> ProgramMath.ergTarget(a.int("ftp"), a.dbl("percent"))
        "zwo.parse" -> ZwoImporter.parse(a.str("xml"), a.str("fallback"))?.let {
            mapOf("name" to it.name, "totalSeconds" to it.totalSeconds, "steps" to steps(it))
        }

        "bridge.indoorBikeData" -> FtmsBridge.indoorBikeData(a.int("cadence"), a.int("watts"), a.dbl("speedKmh"), a.dbl("distanceKm"), a.int("heartRate"))
        "bridge.cyclingPower" -> FtmsBridge.cyclingPower(a.int("watts"), a.int("revs"), a.int("time"))
        "bridge.heartRate" -> FtmsBridge.heartRate(a.int("bpm"))
        "bridge.crank" -> CrankCounter().let { c -> a.ints("steps").map { c.advance(it); mapOf("revs" to c.revolutions, "time" to c.lastEventTime) } }
        "bridge.controlPoint" -> FtmsBridge.controlPoint(a.hex("hex"),
            RideSettings(flatResistance = a.int("flat"), gradeSlope = a.dbl("slope"), minResistance = a.int("minLevel")),
            a.int("cadence"), a.bool("ergHandler"))?.let { mapOf("response" to it.response, "level" to it.level, "targetWatts" to it.targetWatts) }

        "ride.stats" -> ride(a).let {
            mapOf("duration" to it.duration, "kcal" to it.kcal, "avgWatts" to it.avgWatts, "maxWatts" to it.maxWatts,
                "avgHeartRate" to it.avgHeartRate, "maxHeartRate" to it.maxHeartRate, "avgCadence" to it.avgCadence,
                "avgSpeed" to it.avgSpeed, "avgResistance" to it.avgResistance)
        }
        "ride.distances" -> RideExport.distances(ride(a))
        "export.tcx" -> RideExport.tcx(ride(a))
        "export.fit" -> RideExport.fit(ride(a))
        "export.fitCRC" -> RideExport.fitCRC(a.hex("hex"))
        "zones.limits" -> HeartZones.limits(a.int("maxHR"))
        "zones.zone" -> HeartZones.zone(a.int("bpm"), a.ints("limits"))
        "zones.valid" -> HeartZones.valid(a.ints("limits"))
        "ride.longestNonstop" -> RideAnalysis.longestNonstop(samples(a))
        "ride.zoneSeconds" -> RideAnalysis.zoneSeconds(samples(a), a.ints("limits"))
        "ride.splits" -> RideAnalysis.splits(samples(a), a.dbl("unitKm")).map {
            mapOf("id" to it.id, "seconds" to it.seconds, "avgWatts" to it.avgWatts, "avgHeartRate" to it.avgHeartRate)
        }
        "ride.minutesPerDay" -> RideAnalysis.minutesPerDay(rides(a), utc).mapKeys { it.key.toLong().toString() }
        "ach.evaluate" -> Achievements.evaluate(rides(a), a.int("goal"), utc).let { r ->
            val s = r.stats
            mapOf("unlocked" to r.unlocked, "byRide" to r.byRide,
                "stats" to mapOf("rides" to s.rides, "km" to s.km, "seconds" to s.seconds, "bestNonstop" to s.bestNonstop, "earlyBird" to s.earlyBird,
                    "nightOwl" to s.nightOwl, "completedPrograms" to s.completedPrograms.sorted(), "ftp" to s.ftp, "bridge" to s.bridge,
                    "watch" to s.watch, "bestStreak" to s.bestStreak, "currentStreak" to s.currentStreak, "winterRides" to s.winterRides))
        }
        "ach.week" -> Achievements.week(rides(a), a.int("goal"), a.dbl("now"), utc).let { listOf(it.first, it.second) }
        "ach.winterPhase" -> Achievements.winterPhase(a.dbl("now"), utc).name
        "plan.sessions" -> TrainingPlan(a.str("aim"), a.int("perWeek"), 0.0).sessions(a.int("week"))
        "plan.progress" -> TrainingPlan(a.str("aim"), a.int("perWeek"), a.dbl("start")).progress(rides(a), a.dbl("now"), utc).let {
            mapOf("week" to it.week, "done" to it.done, "next" to it.next?.let { n -> listOf(n.first, n.second) })
        }
        "insights.make" -> RideInsights.make(fixtureRide(a.str("ride")), rides(a), a.ints("limits")).map(::insight)
        "insights.similar" -> RideInsights.similar(fixtureRide(a.str("ride")), rides(a)).map { it.id }
        else -> error("unknown fn $fn")
    }
}
