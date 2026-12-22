// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import com.louisklinke.upcycle.core.*
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull
import kotlin.test.assertTrue

/** Driver sessions against a fake link: what they send and emit. */
class SessionTest {
    private class FakeLink : SessionLink {
        val sent = mutableListOf<String>()
        val readings = mutableListOf<BikeReading>()
        var t = 0.0
        override fun send(bytes: ByteArray, retries: Int, characteristic: String?, withResponse: Boolean) { sent += bytes.toHex() }
        override fun reading(r: BikeReading) { readings += r }
        override fun log(message: String) {}
        override fun now() = t
    }

    @Test fun everyMatchedDriverHasASession() {
        for (d in BikeDrivers.all) DriverSession.create(d.id, "x", FakeLink())
    }

    @Test fun pitPatPollsFirstThenSendsTheLevel() {
        val link = FakeLink()
        val s = DriverSession.create("PitPatDriver", "PitPat-S01", link)
        s.tick(12); s.tick(13)
        assertEquals(listOf("6a05fdf843", PitPat.resistanceCommand(13).toHex()), link.sent)
        s.received(ByteArray(30).also { it[25] = 80 }, "FBB2")
        assertEquals(80, link.readings.single().cadence)
    }

    @Test fun ftmsAsksForControlThenStartsAndSetsLevels() {
        val link = FakeLink()
        val s = DriverSession.create("FTMSDriver", "IC Bike x", link).also { it.writeCharacteristic = "2AD9" }
        s.start()
        assertTrue(link.sent.isEmpty())                    // Schwinn IC4: read-only
        val f = DriverSession.create("FTMSDriver", "Generic", link).also { it.writeCharacteristic = "2AD9" }
        f.received(bytesOf(0, 0, 0, 0, 0x04, 0, 0, 0), FtmsUuid.FEATURE)   // resistance target
        f.start()
        assertEquals(listOf("00"), link.sent)
        f.received(bytesOf(0x80, 0x00, 0x01), FtmsUuid.CONTROL_POINT)
        assertEquals("00", link.sent.last())               // start waits until the data says "not a treadmill"
        f.received(bytesOf(0x44, 0x00, 0, 0, 0, 0, 0, 0), FtmsUuid.INDOOR_BIKE_DATA)
        assertEquals("07", link.sent.last())
        f.tick(32)
        assertEquals("0420", link.sent.last())             // level 32 on the default 1...32 range
        assertTrue(f.capabilities.canSetResistance)
    }

    /** Hero, iConsole+0406, Build 38 (20.12.2026): data fine, level stays 1 whatever `04 <level>` says. */
    private val heroLevel1 = "740bde087a00a7000001003c000100000000002e00"   // resistance = bytes 9-10
    private fun heroAt(level: Int) = heroLevel1.substring(0, 18) + level.toString(16).padStart(2, '0') + heroLevel1.substring(20)

    private fun iConsole(link: FakeLink): DriverSession =
        DriverSession.create("FTMSDriver", "iConsole+0406", link).also {
            it.writeCharacteristic = "2AD9"
            it.received(bytesOf(0x86, 0x50, 0, 0, 0x0c, 0x20, 0, 0), FtmsUuid.FEATURE)
            it.start()
            it.received(bytesOf(0x80, 0x00, 0x01), FtmsUuid.CONTROL_POINT)
            it.received(heroLevel1.hexToBytes(), FtmsUuid.INDOOR_BIKE_DATA)
            it.tick(1)
            assertEquals("0401", link.sent.last())          // level 1 = what it reports: nothing to probe
        }

    @Test fun iConsoleTriesTheNextLevelFormatWhenTheConsoleDoesNotFollow() {
        val link = FakeLink()
        val f = iConsole(link)
        link.t = 10.0; f.tick(32)
        assertEquals("0418", link.sent.last())              // raw first: level 24 of 1...24
        link.t = 11.0; f.received(heroLevel1.hexToBytes(), FtmsUuid.INDOOR_BIKE_DATA)
        assertNull(link.readings.last().level)              // old level 1 isn't "rider turned the knob" while waiting
        link.t = 14.6; f.received(heroLevel1.hexToBytes(), FtmsUuid.INDOOR_BIKE_DATA)
        assertNull(link.readings.last().level)              // switching: still hidden until the resend lands
        f.tick(32)
        assertEquals("04f0", link.sent.last())              // spec 0.1 units: 24.0 = 240
        link.t = 15.5; f.received(heroAt(24).hexToBytes(), FtmsUuid.INDOOR_BIKE_DATA)
        assertEquals(32, link.readings.last().level)        // followed: format stays
        link.t = 20.0; f.tick(1)
        assertEquals("040a", link.sent.last())
        link.t = 21.0; f.received(heroLevel1.hexToBytes(), FtmsUuid.INDOOR_BIKE_DATA)
        assertEquals(1, link.readings.last().level)
    }

    @Test fun iConsoleThatTakesTheRawLevelStaysRaw() {
        val link = FakeLink()
        val f = iConsole(link)
        link.t = 10.0; f.tick(32)
        link.t = 10.8; f.received(heroAt(24).hexToBytes(), FtmsUuid.INDOOR_BIKE_DATA)
        assertEquals(32, link.readings.last().level)
        link.t = 20.0; f.tick(1)
        link.t = 30.0; f.received(heroLevel1.hexToBytes(), FtmsUuid.INDOOR_BIKE_DATA); f.tick(32)
        assertEquals(listOf("0418", "0401", "0418"), link.sent.takeLast(3))
    }

    /** Runs until the probe reaches the simulation grade; returns the time. */
    private fun toSimulation(link: FakeLink, f: DriverSession, level: Int): Double {
        var t = 10.0
        for (expected in listOf("0418", "04f0", "04f000")) {
            link.t = t; f.tick(level); assertEquals(expected, link.sent.last())
            link.t = t + 5; f.received(heroLevel1.hexToBytes(), FtmsUuid.INDOOR_BIKE_DATA)
            t += 6
        }
        link.t = t; f.tick(level)
        return t
    }
    private fun grade(command: String): Double {
        assertEquals("110000", command.substring(0, 6))
        val b = command.hexToBytes()
        return ((b[3].toInt() and 0xff) or (b[4].toInt() shl 8)) / 100.0
    }

    @Test fun iConsoleGradeIsSteeredToTheLevel() {
        // Wilfried, iConsole+0169, Build 39: 10 % = level 1, a negative grade = level 32. Two made-up scales that fit.
        for (perLevel in listOf(10.0, 0.4)) {
            val link = FakeLink()
            val f = iConsole(link)
            var t = toSimulation(link, f, 32)
            fun console() = grade(link.sent.last()).let { if (it < 0) 32 else (it / perLevel).toInt().coerceIn(1, 32) }
            fun ride(seconds: Int) = repeat(seconds) {
                t += 1; link.t = t
                f.received(heroAt(console()).hexToBytes(), FtmsUuid.INDOOR_BIKE_DATA)
                assertNull(link.readings.last().level)       // never taken as "rider turned the knob"
            }
            ride(60)
            assertTrue(console() in 23..25, "level ${console()} at scale $perLevel")
            val writes = link.sent.size
            ride(60)
            assertEquals(writes, link.sent.size)             // landed: left alone
            f.tick(12); ride(60)
            assertTrue(console() in 8..10, "level ${console()} at scale $perLevel")   // app 12 = 9 of 24
            f.tick(1)
            assertEquals(0.0, grade(link.sent.last()))
            assertTrue(link.sent.filter { it.startsWith("11") }.all { grade(it) >= 0 })
        }
    }

    @Test fun iConsoleGradeWaitsForPedallingAndErg() {
        val link = FakeLink()
        val f = iConsole(link)
        val t = toSimulation(link, f, 32)
        val writes = link.sent.size
        val still = (heroLevel1.substring(0, 8) + "0000" + heroLevel1.substring(12)).hexToBytes()   // 0 rpm
        repeat(30) { link.t = t + it; f.received(still, FtmsUuid.INDOOR_BIKE_DATA) }
        assertEquals(writes, link.sent.size)                 // not pedalling
        assertTrue(f.setTargetPower(150))
        repeat(30) { link.t = t + 30 + it; f.received(heroLevel1.hexToBytes(), FtmsUuid.INDOOR_BIKE_DATA) }
        assertEquals(writes + 1, link.sent.size)             // the console holds the watts itself
    }

    @Test fun iConsoleProbeGivesUpAfterTheLastFormat() {
        val link = FakeLink()
        val f = iConsole(link)
        var t = toSimulation(link, f, 32)
        repeat(60) { t += 1; link.t = t; f.received(heroLevel1.hexToBytes(), FtmsUuid.INDOOR_BIKE_DATA) }
        link.t = t; f.tick(32)
        assertEquals("0418", link.sent.last())              // back to raw, no more probing
        f.received(heroLevel1.hexToBytes(), FtmsUuid.INDOOR_BIKE_DATA)
        assertEquals(1, link.readings.last().level)         // console level adopted again as before
        assertNull(FtmsLevelProbe.forName("IC3.5_21_B650"))
        // Spec console reading raw 20 as 2.0 moved only part of the way: not "followed".
        val partial = FtmsLevelProbe().also { it.sent(20.0, 1.0, 0.0) }
        assertEquals(FtmsLevelProbe.Outcome.NONE, partial.reported(2.0, true, 1.0))
        assertEquals(FtmsLevelProbe.Outcome.SWITCHED, partial.reported(2.0, true, 4.6))
        // Up and back before the console answered: nothing to judge, no switch.
        val back = FtmsLevelProbe().also { it.sent(5.0, 1.0, 0.0); it.sent(1.0, 1.0, 0.5) }
        assertEquals(false, back.waiting)
        assertEquals(FtmsLevelProbe.Outcome.NONE, back.reported(1.0, true, 9.0))
        assertNull(FtmsLevelProbe.forName("Generic"))
    }

    /** Ivan's MRK-S15-D066 (22.12.2026): level field always 0 while riding. */
    @Test fun ftmsZeroLevelIsNoLevel() {
        val link = FakeLink()
        val f = DriverSession.create("FTMSDriver", "MRK-S15-D066", link)
        f.received("75006a00a401000000d400".hexToBytes(), FtmsUuid.INDOOR_BIKE_DATA)
        assertEquals(212, link.readings.last().watts)
        assertNull(link.readings.last().level)
    }

    @Test fun ftmsWritesAfterTwoUnansweredControlRequests() {
        // Finnlo TC174 (Michael, 17.12.2026): never answers "request control", takes resistance anyway.
        val link = FakeLink()
        val f = DriverSession.create("FTMSDriver", "Generic", link).also { it.writeCharacteristic = "2AD9" }
        f.received(bytesOf(0, 0, 0, 0, 0x04, 0, 0, 0), FtmsUuid.FEATURE)
        f.start()
        link.t = 3.0; f.tick(32)
        assertEquals(listOf("00", "00"), link.sent)        // asked twice, no answer, nothing else yet
        link.t = 6.0; f.tick(32)
        assertEquals("0420", link.sent.last())             // third time: writes the level without an answer
    }

    @Test fun iConsoleOriginalFlowUsesTheConsoleIds() {
        // iConsole+ whose FTMS stayed silent: hello, IDs from the answer, setup without level, 0.5 s polling.
        val link = FakeLink()
        val s = DriverSession.create("ToorxOriginalDriver", "iConsole+0169", link)
        assertEquals(listOf("f0a0000090"), s.initSequence.map { it.toHex() })   // hello with raw IDs 0
        assertEquals(null, s.poll())                                  // nothing before the console answered
        s.received("f0b023d396".hexToBytes(), "FFF1")                 // whatever the answer says: IDs 0 → 01 01
        assertEquals(listOf("f0a1010193", "f0a301010196", "f0a501010299"), link.sent)
        link.t = 1.0; assertEquals("f0a2010194", s.poll()?.toHex())
        link.t = 1.2; assertEquals(null, s.poll())                    // not again within 0.5 s
        s.setLevel(5); assertEquals("f0a60101069e", link.sent.last())
        assertEquals(true, s.setTargetPower(150)); assertEquals("f0a8010110" + "01ab", link.sent.last())
        // The usual path keeps its fixed sequence.
        assertEquals("f0a0010192", DriverSession.create("ToorxDriver", "iConsole+0198", FakeLink()).initSequence.first().toHex())
    }

    @Test fun echelonUsesTheReportedRangeOnlyWhenItIsNot1To32() {
        val link = FakeLink()
        val s = DriverSession.create("EchelonDriver", "ECH-SPORT-1", link)
        s.received("f0a3022001b6".hexToBytes(), "0BF669F4-45F2-11E7-9598-0800200C9A66")   // 1...32: nothing changes
        s.setLevel(12); assertEquals(Echelon.resistanceCommand(12).toHex(), link.sent.last())
        s.received("f0a3026401fa".hexToBytes(), "0BF669F4-45F2-11E7-9598-0800200C9A66")   // 1...100
        s.setLevel(32); assertEquals(Echelon.resistanceCommandDevice(100).toHex(), link.sent.last())
    }

    @Test fun iConsoleAlsoReadsFtmsBikeData() {
        // cardiostrong BX70i "iConsole+0169" (11.12.2026): commands on FFF2 work, FFF1 stays silent.
        val link = FakeLink()
        val s = DriverSession.create("ToorxDriver", "iConsole+0169", link)
        assertTrue(FtmsUuid.INDOOR_BIKE_DATA in s.gatt.notify)
        s.received("fd0858005d00aa080002000c000c00e101".hexToBytes(), FtmsUuid.INDOOR_BIKE_DATA)
        val r = link.readings.single()
        assertEquals(44, r.cadence); assertEquals(12, r.watts); assertEquals(null, r.level)
    }

    @Test fun lifespanMatchesAnswersToQuestions() {
        val link = FakeLink()
        val s = DriverSession.create("LifespanDriver", "LIFESPAN", link)
        repeat(3) { s.lastCommand = s.poll() }             // 91, 81, 8A
        s.received(bytesOf(0, 0, 0, 77), "FFF1")
        assertEquals(77, link.readings.single().cadence)
    }

    @Test fun ftmsNeverStartsATreadmillBelt() {
        val link = FakeLink()
        val f = DriverSession.create("FTMSDriver", "Generic", link).also { it.writeCharacteristic = "2AD9" }
        f.received(bytesOf(0, 0, 0, 0, 0x03, 0, 0, 0), FtmsUuid.FEATURE)   // speed + incline targets
        f.start()
        f.received(bytesOf(0x80, 0x00, 0x01), FtmsUuid.CONTROL_POINT)
        f.received(bytesOf(0x08, 0x00, 0x2c, 0x01, 0x14, 0x00, 0, 0), FtmsUuid.TREADMILL_DATA)  // 3.00 km/h, 2.0 %
        val r = link.readings.single()
        assertEquals(Equipment.treadmill, r.equipment)
        assertEquals(3.0, r.speedKmh)
        assertEquals(2.0, r.inclinePercent)
        repeat(10) { f.tick(10) }
        assertTrue(link.sent.none { it == "07" })
        assertEquals(Equipment.treadmill, f.equipment)
        assertTrue(f.setSpeed(4.5))
        assertEquals("02c201", link.sent.last())           // 450 = 0x01c2
    }

    @Test fun ftmsRowerMergesStrokeRateAndSplit() {
        val link = FakeLink()
        val f = DriverSession.create("FTMSDriver", "Generic", link)
        f.received(bytesOf(0x00, 0x00, 48, 0x0a, 0x00), FtmsUuid.ROWER_DATA)            // 24 spm, 10 strokes
        f.received(bytesOf(0x09, 0x00, 120, 0, 0), FtmsUuid.ROWER_DATA)                 // more data + split 2:00
        val r = link.readings.last()
        assertEquals(Equipment.rower, r.equipment)
        assertEquals(24, r.cadence)
        assertEquals(RowerModel.watts(120.0), r.watts)
        assertEquals(15.0, r.speedKmh)
    }

    @Test fun runningSensorPacket() {
        // 10.8 km/h = 3 m/s = 768/256, 160 spm, 1.5 km = 15000 dm, running
        assertEquals("060003a0983a0000", FtmsBridge.runningSpeedCadence(10.8, 160, 1.5).toHex())
    }

    @Test fun treadmillModels() {
        assertEquals(0, TreadmillModel.watts(0.0, 0.0, 75.0))
        assertTrue(TreadmillModel.watts(6.0, 5.0, 75.0) > TreadmillModel.watts(6.0, 0.0, 75.0))
        assertEquals(203, RowerModel.watts(120.0))                                     // Concept2: 2:00/500 m ≈ 203 W
        assertTrue(TreadmillModel.cadence(5.0) in 100..130)
        assertTrue(TreadmillModel.cadence(10.0) in 150..175)
    }

    @Test fun kingsmithPadReadsSpeedAndUnlocks() {
        val link = FakeLink()
        val s = DriverSession.create("KingsmithDriver", "WalkingPad A1", link)
        val frame = ByteArray(20).also { it[0] = 0xf8.toByte(); it[2] = 5; it[3] = 35; it[13] = 10 }
        s.received(frame, "FE01")                                                        // stale first packet
        s.received(frame, "FE01")
        assertEquals(3.5, link.readings.single().speedKmh)
        assertEquals("f7a20201a5fd", link.sent.last())
        assertEquals("f7a20123c6fd", Kingsmith.speedCommand(3.5).toHex())
    }

    @Test fun treadmillsMatchBeforeBikes() {
        assertEquals("PitPatTreadmillDriver", BikeDrivers.driver("PITPAT-T01", emptyList())?.id)
        assertEquals("PitPatDriver", BikeDrivers.driver("PITPAT-S01", emptyList())?.id)
        assertEquals("KingsmithDriver", BikeDrivers.driver("KS-ST-A1P", emptyList())?.id)
    }

    @Test fun eslinkerFramesAndPairing() {
        assertEquals("a9f2012f75 a90a01c664 a9ae01fef8 a9a0030000000a", Eslinker.hello.joinToString(" ") { it.toHex() })
        assertEquals("a9a301010a", Eslinker.beltStart.toHex())
        assertEquals("a9a301000b", Eslinker.beltStop.toHex())
        assertEquals("a901012089", Eslinker.speedCommand(5.15).toHex())                     // 3.2 mph
        assertEquals(0xf4, Eslinker.crc8("123456789".map { it.code }))                      // CRC-8/SMBUS check value
        assertEquals("a908010000", Eslinker.handshakeReply(0).toHex())
        assertEquals("a908017742", Eslinker.handshakeReply(0x77).toHex())
        assertEquals("a908040406180aec", Eslinker.pairReply(13, 4, 6).toHex())   // 13 % 6 = 1: x, y, x·y, x+y
        assertEquals("a908040a18040629", Eslinker.pairReply(4, 4, 6).toHex())    // 4: x+y, x·y, x, y
    }

    @Test fun eslinkerSessionPairsThenWaitsForTheRider() {
        val link = FakeLink()
        val s = DriverSession.create("EslinkerDriver", "EsangLinker", link)
        s.start()
        assertEquals(Eslinker.hello.map { it.toHex() }, link.sent)
        s.received(bytesOf(0xa9, 0x08, 0x01, 0xff, 0x5f), "FFF1")                   // handshake request
        val hs = link.sent.last()
        assertTrue(hs.startsWith("a90801") && hs.length == 10)
        val r = hs.substring(6, 8).toInt(16)
        assertEquals(Eslinker.crc8(listOf(r)), hs.substring(8).toInt(16))
        link.t = 3.0
        s.received(bytesOf(0xa9, 0x08, 0x04, 0x07, 0x00), "FFF1")                   // pair request, 7 % 6 = 1
        val pair = link.sent[link.sent.size - 3]
        val code = (0 until 4).map { pair.substring(6 + 2 * it, 8 + 2 * it).toInt(16) }
        assertEquals(code[0] * code[1], code[2]); assertEquals(code[0] + code[1], code[3])
        assertEquals(Eslinker.crc8(code), pair.substring(14).toInt(16))
        assertEquals(listOf("a91e01fe48", "a9ae01fef8"), link.sent.takeLast(2))
        link.t = 5.0; s.tick(0)
        assertEquals(listOf("a98e01092f", "a9b201fee4"), link.sent.takeLast(2))
        link.t = 8.0; s.tick(0); s.tick(0)
        assertEquals(listOf("a98e01092f", "a9ae01fef8"), link.sent.takeLast(2))
        assertEquals(12, link.sent.size)                                       // 4 hello, handshake, pair, 3 × 2 closing
        assertTrue(link.sent.none { it == "a9a301010a" })                            // never starts the belt itself
        s.received(bytesOf(0xa9, 0xe0, 0x01, 0x20, 0x00), "FFF1")                   // 3.2 mph
        assertEquals(5.15, link.readings.single().speedKmh!!, 0.01)
        assertEquals(Equipment.treadmill, link.readings.single().equipment)
        s.startStop(false)
        assertEquals(listOf("a9a301000b", "a9010100a9"), link.sent.takeLast(2))
    }

    @Test fun eslinkerGoesOnWithoutPairRequest() {
        val link = FakeLink()
        val s = DriverSession.create("EslinkerDriver", "ESANGLINKER", link)
        s.start(); link.t = 7.0; s.tick(0)
        assertEquals(4, link.sent.size)
        link.t = 8.0; s.tick(0)
        assertEquals(listOf("a91e01fe48", "a9ae01fef8"), link.sent.takeLast(2))
    }

    @Test fun eslinkerMatchesBeforeFtms() {
        assertEquals("EslinkerDriver", BikeDrivers.driver("EsangLinker", listOf("1826", "FFF0"))?.id)
        assertEquals("FTMSDriver", BikeDrivers.driver("Other", listOf("1826"))?.id)
    }

    @Test fun echelonRowerJoinsTheSplitFrame() {
        val link = FakeLink()
        val s = DriverSession.create("EchelonRowerDriver", "ECH-ROW-1234", link)
        val frame = ByteArray(21).also { it[0] = 0xF0.toByte(); it[1] = 0xD1.toByte(); it[11] = 24; it[13] = 0; it[14] = 120; it[16] = 0x03; it[17] = 0xE8.toByte() }
        s.received(frame.copyOfRange(0, 20), "0BF669F4-45F2-11E7-9598-0800200C9A66")
        s.received(frame.copyOfRange(20, 21), "0BF669F4-45F2-11E7-9598-0800200C9A66")
        val r = link.readings.single()
        assertEquals(Equipment.rower, r.equipment)
        assertEquals(24, r.cadence)
        assertEquals(RowerModel.watts(120.0), r.watts)
        assertEquals(1.0, r.distanceKm)
        assertEquals("EchelonRowerDriver", BikeDrivers.driver("ECH-ROW-1234", emptyList())?.id)
    }

    /** "BIKE 1" (Life Fitness IC5, user report 10.12.): wake-up on the UART, then ICG live frames split over notifications. */
    @Test fun bikeNWakesAnIc5AndReadsIcgFrames() {
        assertEquals(Flywheel.frame(0x05, "Unknown Device".encodeToByteArray()).toHex(), NpeCable.ic5Init[0].toHex())
        assertEquals(Flywheel.frame(0x02, bytesOf(0x00, 0x2A, 0x5B, 0x02, 0x00, 0xE2, 0xB8, 0x01, 0x4A, 0x4A)).toHex(), NpeCable.ic5Init[1].toHex())
        val link = FakeLink()
        val s = DriverSession.create("NPECableDriver", "BIKE 1", link)
        assertEquals(NpeCable.ic5Init.map { it.toHex() }, s.initSequence.map { it.toHex() })
        assertTrue(DriverSession.create("NPECableDriver", ">CABLE x", link).initSequence.isEmpty())
        val live = ByteArray(29).also { it[0] = 0; it[1] = 200.toByte(); it[9] = 85; it[10] = 0x01; it[11] = 0x2C; it[12] = 8 }
        val frame = Flywheel.frame(0x0C, live)
        val uart = "6E400003-B5A3-F393-E0A9-E50E24DCCA9E"
        s.received(frame.copyOfRange(0, 20), uart)
        s.received(frame.copyOfRange(20, frame.size), uart)
        val r = link.readings.last()
        assertEquals(85, r.cadence)
        assertEquals(200, r.watts)
        assertEquals(30.0, r.speedKmh)
    }
}

