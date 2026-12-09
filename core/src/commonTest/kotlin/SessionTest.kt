// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import com.louisklinke.upcycle.core.*
import kotlin.test.Test
import kotlin.test.assertEquals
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
}
