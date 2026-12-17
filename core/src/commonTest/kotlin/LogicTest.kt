// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import com.louisklinke.upcycle.core.*
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

// Stateful logic that is private in the iOS app (no shared vectors): BikeManager.handle, ErgController, ProgramRunner.
class LogicTest {
    @Test fun telemetryFillsInWhatTheBikeLacks() {
        val t = Telemetry(targetResistance = 12)
        t.handle(BikeReading(cadence = 85), now = 0.0, powerFactor = 0.16)
        assertEquals(163, t.watts)                          // 0.16 × 12 × 85
        assertEquals(BikeLevels.speed(85), t.speedKmh)
        t.handle(BikeReading(cadence = 85), now = 1.0, powerFactor = 0.16)
        assertEquals(BikeLevels.speed(85) / 3600, t.distanceKm, 1e-12)
        t.handle(BikeReading(cadence = 85), now = 11.0, powerFactor = 0.16)   // gap capped at 2 s
        assertEquals(BikeLevels.speed(85) * 3 / 3600, t.distanceKm, 1e-12)
        // Console level adopted only when we didn't change the target in the last 3 s.
        t.requestResistance(14, now = 10.0)
        t.handle(BikeReading(cadence = 85, level = 9), now = 12.0, powerFactor = 0.16)
        assertEquals(14, t.targetResistance)
        t.handle(BikeReading(cadence = 85, level = 9), now = 14.0, powerFactor = 0.16)
        assertEquals(9, t.targetResistance)
    }

    @Test fun telemetryOdometerStartsAtZeroAndSurvivesReset() {
        val t = Telemetry()
        t.handle(BikeReading(cadence = 80, distanceKm = 5.0), 0.0, 0.16)
        t.startSession()
        t.handle(BikeReading(cadence = 80, distanceKm = 5.5), 1.0, 0.16)
        assertEquals(0.5, t.distanceKm, 1e-12)
        t.handle(BikeReading(cadence = 80, distanceKm = 0.2), 2.0, 0.16)   // bike reset its odometer
        assertEquals(0.2, t.distanceKm, 1e-12)
    }

    @Test fun ergEstimatedBikeGetsLevelMeasuredBikeSteps() {
        val s = RideSettings()
        val erg = ErgController()
        erg.set(163) { false }
        assertEquals(ErgController.Action.SetLevel(12), erg.tick(85, 0, measuresPower = false, now = 0.0, settings = s))
        assertNull(erg.tick(10, 0, false, 1.0, s))          // not pedalling: keep the level
        val measured = ErgController()
        measured.set(200) { false }
        assertEquals(ErgController.Action.Step(1), measured.tick(90, 150, true, 0.0, s))
        assertNull(measured.tick(90, 150, true, 1.0, s))    // one step every 2 s
        assertEquals(ErgController.Action.Step(-1), measured.tick(90, 260, true, 2.0, s))
        assertNull(measured.tick(90, 195, true, 5.0, s))    // close enough
        val bike = ErgController()
        bike.set(200) { true }
        assertNull(bike.tick(90, 0, false, 0.0, s))         // the bike regulates itself
    }

    @Test fun programRunnerWalksStepsAndMeasuresFtp() {
        val levels = mutableListOf<Int>()
        var ftp: Int? = null
        val r = ProgramRunner(RideSettings(flatResistance = 12, minResistance = 2), onResistance = { levels += it }, onFtpResult = { ftp = it })
        val test = TrainingProgram("t", "T", "", listOf(
            TrainingProgram.Step("A", 2, 5), TrainingProgram.Step("FTP", 600, null, measuresFTP = true), TrainingProgram.Step("B", 1, -20)))
        r.start(test)
        assertEquals(listOf(17), levels)
        r.tick(isPedaling = false, currentWatts = 0)       // clock stops without pedalling
        assertEquals(2, r.stepRemaining)
        repeat(2) { r.tick(true, 0) }
        assertEquals(1, r.stepIndex)
        repeat(600) { r.tick(true, 220) }
        assertEquals(209, ftp)
        r.tick(true, 0)
        assertEquals(listOf(17, 2, 12), levels)            // B clamped to the minimum, back to flat at the end
        assertEquals(true, r.isFinished)
    }

    @Test fun bridgePacketsAndCrank() {
        assertEquals("54000000aa00e80300c800", FtmsBridge.indoorBikeData(85, 200, 0.0, 1.0, 0).toHex())
        val c = CrankCounter()
        c.advance(120)
        assertEquals(1, c.revolutions)
        assertEquals(512, c.lastEventTime)
    }

    @Test fun bridgeTreadmillAndRower() {
        assertEquals("0c00e803dc050032001d00", FtmsBridge.treadmillData(10.0, 1.5, 5.0, 0).toHex())
        assertEquals("0c01e803dc050032001d008c", FtmsBridge.treadmillData(10.0, 1.5, 5.0, 140).toHex())
        assertEquals("ecff", FtmsBridge.treadmillData(5.0, 0.0, -2.0, 0).toHex().substring(14, 18))   // downhill stays signed
        assertEquals("2c00346400d007007d009600", FtmsBridge.rowerData(26, 100, 2.0, 14.4, 150, 0).toHex())
        assertEquals("8f4400000e200000", FtmsBridge.features(Equipment.treadmill).toHex())
        // Hill from the app (simulation grade 3 %, target incline 5 %); speed is never taken (belt safety).
        val grade = FtmsBridge.treadmillControlPoint(bytesOf(0x11, 0, 0, 0x2c, 0x01, 0x28, 0x33))!!
        assertEquals(3.0, grade.incline); assertEquals("801101", grade.response.toHex())
        assertEquals(5.0, FtmsBridge.treadmillControlPoint(bytesOf(0x03, 0x32, 0x00))!!.incline)
        val speed = FtmsBridge.treadmillControlPoint(bytesOf(0x02, 0xe8, 0x03))!!
        assertNull(speed.incline); assertEquals("800202", speed.response.toHex())
    }

    @Test fun zwoNameEntitiesAndMalformed() {
        val ok = ZwoImporter.parse("<?xml version=\"1.0\"?><!-- x --><workout_file><name>A &amp; B</name><workout>" +
            "<SteadyState Duration='60' Power='0.95'/></workout></workout_file>")
        assertEquals("A & B", ok?.name)
        assertEquals("Schwelle", ok?.steps?.single()?.name)
        assertNull(ZwoImporter.parse("<workout_file><workout><SteadyState Duration=\"60\" Power=\"0.7\"/></workout_file>"))
    }

    @Test fun iConsoleNamesAndPlantSensor() {
        // 11.12.2026 reports: "i-CONSOLE+ 0198" (Taurus Z9 Pro), "iConsole+0165"; and a "Flower care" plant sensor.
        for (name in listOf("i-CONSOLE+ 0198", "iConsole+0165")) assertEquals("ToorxDriver", BikeDrivers.driver(name, emptyList())?.id)
        assertEquals("FTMSDriver", BikeDrivers.driver("iConsole+0474", listOf(FtmsUuid.SERVICE))?.id)  // FTMS first
        assertEquals("FTMSDriver", BikeDrivers.driver("TC174", listOf(FtmsUuid.SERVICE))?.id)
        assertEquals(null, Sportsplus.variant("Flower care"))
        assertEquals(Sportsplus.Variant.care, Sportsplus.variant("CARE9040177"))
    }

    @Test fun horizonKeepsPowerAndLevelAcrossSplitPackets() {
        // Dietmar's GR7 (11.12.2026, build 20): a 17-byte packet with cadence, distance, level, power and
        // a 10-byte one with speed and energy. Power and level must not flip to the estimate on the second.
        val full = FtmsParser.indoorBikeData("fd0858005d00aa080002000c000c00e101".hexToBytes())!!
        val speedOnly = FtmsParser.indoorBikeData("0001e70423002e000000".hexToBytes())!!
        assertEquals(null, speedOnly.power)
        val held = speedOnly.heldFrom(full)
        assertEquals(12, held.power)
        assertEquals(2.0, held.resistance)
        assertEquals(44.0, held.cadence)
        assertEquals(12.55, held.speedKmh!!, 0.01)
    }

    /** Real packets from a Horizon GR7 (10.12.): cadence and power in one packet, speed and energy in the next. */
    @Test fun horizonKeepsCadenceAcrossSplitPackets() {
        val withCadence = FtmsParser.indoorBikeData("fd08 5000 0000 db0500 0600 0000 0000 6b01".replace(" ", "").hexToBytes())!!
        val energyOnly = FtmsParser.indoorBikeData("00010000 1300 1c01 0400".replace(" ", "").hexToBytes())!!
        val a = HorizonGR7.fromFtms(withCadence)
        assertEquals(40, a.cadence)
        val b = HorizonGR7.fromFtms(energyOnly, a.cadence)
        assertEquals(40, b.cadence)
        assertNull(b.speedKmh)                       // 0 while pedalling = not measured
    }

    /** Real packets from a Skandika Morpheus HT221209158 (11 characters, but standard types 00/10). */
    @Test fun skandikaDetectsVariantFromPackets() {
        assertEquals(true, Skandika.isX2000("HT221209158"))
        val cadence = "201000560070001200011 51e".replace(" ", "").hexToBytes()
        val speed = "200002090070001200011 5c3".replace(" ", "").hexToBytes()
        assertEquals(false, Skandika.variantIsX2000(cadence))
        val s = Skandika.State()
        Skandika.apply(cadence, s, false); Skandika.apply(speed, s, false)
        assertEquals(56, s.cadence)
        assertEquals(20.9, s.speedKmh, 1e-9)
        assertEquals(115, s.watts)
    }

    @Test fun extraSensorsReplaceOnlyTheirOwnFields() {
        val bike = BikeReading(cadence = 70, speedKmh = 25.0, level = 8, distanceKm = 1.2)
        assertEquals(bike, bike.withSensors(null, null))
        val r = bike.withSensors(82, 190)
        assertEquals(82, r.cadence); assertEquals(190, r.watts)
        assertEquals(bike.copy(cadence = 82, watts = 190), r)
    }

    @Test fun iConsoleTreadmillAnswer() {
        // 19 bytes, every value + 1: distance 1.23 km (6,7), speed 8.5 km/h (12,13), hill 4 % (14). Same bytes as iOS.
        val d = ByteArray(19) { 1 }
        d[6] = 2; d[7] = 24; d[12] = 1; d[13] = 86; d[14] = 5
        val r = Toorx.parse(d, Toorx.iConsoleTreadmill)!!
        assertEquals(Equipment.treadmill, r.equipment)
        assertEquals(8.5, r.speedKmh); assertEquals(1.23, r.distanceKm); assertEquals(4.0, r.inclinePercent)
        assertEquals(TreadmillModel.cadence(8.5), r.cadence)
        // A console taken for a bike also gives treadmill frames; a 19-byte PASYOU bike frame doesn't.
        assertEquals(Equipment.treadmill, Toorx.parse(d, Toorx.variant("ICONSOLE+1")!!)!!.equipment)
        assertEquals(Equipment.bike, Toorx.parse(d, Toorx.variant("PASYOU-1")!!)!!.equipment)
    }
}
