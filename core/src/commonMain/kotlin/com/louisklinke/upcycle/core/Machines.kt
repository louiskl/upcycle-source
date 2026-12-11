// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.
package com.louisklinke.upcycle.core

// Treadmills, walking pads and rowers with their own protocol (FTMS machines go through FtmsSession).
// Protocols from QZ (qdomyos-zwift, GPL-3): deeruntreadmill.cpp (PitPat variant), kingsmithr1protreadmill.cpp,
// echelonrower.cpp, eslinkertreadmill.cpp (ESANGLINKER). Docs: docs/protocols/treadmills.md, rowers.md, eslinker.md.
// Safety: a belt only ever starts or changes speed on the rider's tap.

/** PitPat / DeerRun treadmills ("PITPAT-T…"): service FBA0, write FBA1, notify FBA2, unlock 2B2A or 2B11. */
object PitPatTreadmill {
    val init1 = bytesOf(0x6a, 0x05, 0xfd, 0xf8, 0x43)
    val unlock = bytesOf(0x6b, 0x05, 0x9d, 0x98, 0x43)
    val init2 = bytesOf(0x6a, 0x05, 0xd7, 0xd2, 0x43)
    /** QZ's "pitpat start": takes the treadmill into app mode (the belt stays still). */
    val appMode = bytesOf(0x6a, 0x17, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x05, 0x00, 0x81, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x93, 0x43)
    val poll = bytesOf(0x6a, 0x05, 0xfd, 0xf8, 0x43)
    val stop = bytesOf(0x6a, 0x17, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x05, 0x00, 0x8a, 0x00, 0x02, 0x00, 0x00, 0x00, 0x00, 0x00, 0x12, 0x2e, 0x0c, 0xaa, 0x43)

    /** XOR of bytes 5…n-3 (2…n-3 for short frames), then XOR byte 1. */
    fun checksum(b: ByteArray): Int {
        val n = b.size
        if (n < 5) return 0
        var x = 0
        for (i in (if (n < 7) 2 else 5)..(n - 3)) x = x xor b.u(i)
        return x xor b.u(1)
    }

    /** Speed (km/h, ×1000 big-endian) and incline (whole steps) in one command. */
    fun speedCommand(kmh: Double, incline: Int): ByteArray {
        val b = bytesOf(0x6a, 0x17, 0x00, 0x00, 0x00, 0x00, 0x03, 0xe8, 0x01, 0x08, 0x64, 0x00, 0x0c, 0x00, 0x00, 0x00, 0x00, 0x00, 0x16, 0x7a, 0x67, 0x96, 0x43)
        val s = (kmh * 1000).roundedInt().coerceIn(0, 65535)
        b[6] = (s shr 8).toByte(); b[7] = s.toByte()
        b[9] = incline.coerceIn(0, 15).toByte()
        b[21] = checksum(b).toByte()
        return b
    }

    /** Status frame (≥ 50 bytes): speed u16 BE at 3 (×0.001 km/h), incline at 11. */
    fun parse(b: ByteArray): BikeReading? {
        if (b.size < 50) return null
        val speed = ((b.u(3) shl 8) or b.u(4)) / 1000.0
        return BikeReading(TreadmillModel.cadence(speed), null, speed, null, null, Equipment.treadmill, b.u(11).toDouble())
    }
}

/** Kingsmith WalkingPad (R1 Pro, A1, C2, …): service FE00, write FE02, notify FE01, frames f7 … sum fd. */
object Kingsmith {
    val init = listOf(
        bytesOf(0xf7, 0xa5, 0x61, 0x01, 0x6a, 0x23, 0x1d, 0xbe, 0x6f, 0xfd),
        bytesOf(0xf7, 0xa2, 0x00, 0x00, 0xa2, 0xfd),
        bytesOf(0xf7, 0xa6, 0x00, 0x00, 0x00, 0x00, 0x00, 0xa6, 0xfd),
        bytesOf(0xf7, 0xb1, 0x05, 0x07, 0x15, 0x16, 0x08, 0x18, 0x08, 0xfd),
        bytesOf(0xf7, 0xb3, 0x02, 0x1d, 0x00, 0xd2, 0xfd),
    )
    val poll = bytesOf(0xf7, 0xa2, 0x00, 0x00, 0xa2, 0xfd)
    val unlock = bytesOf(0xf7, 0xa2, 0x02, 0x01, 0xa5, 0xfd)
    /** Start and pause are the same toggle. */
    val startPause = bytesOf(0xf7, 0xa2, 0x04, 0x01, 0xa7, 0xfd)

    fun speedCommand(kmh: Double): ByteArray {
        val v = (kmh * 10).roundedInt().coerceIn(0, 255)
        return bytesOf(0xf7, 0xa2, 0x01, v, (0xa2 + 0x01 + v) and 0xFF, 0xfd)
    }

    private val prefixes = listOf("R1 PRO", "KINGSMITH", "DYNAMAX", "WALKINGPAD", "KS-ST-A1P", "KS-SC-BLR2C", "KS-H", "KS-F0", "KS-BLC")
    fun matches(name: String): Boolean = name.uppercase().let { n -> prefixes.any { n.startsWith(it) } && !n.startsWith("KS-HD-Z1D") }

    class Status(val speedKmh: Double, val steps: Int, val locked: Boolean)

    /** 20-byte status: speed byte 3 (×0.1), steps u16 BE at 12, byte 2 = 5 → the pad asks to be unlocked. */
    fun parse(b: ByteArray): Status? {
        if (b.size != 20) return null
        return Status(b.u(3) / 10.0, (b.u(12) shl 8) or b.u(13), b.u(2) == 0x05)
    }
}

internal class PitPatTreadmillSession(name: String, link: SessionLink) : DriverSession(name, link) {
    // Every service: the unlock characteristic lives outside FBA0.
    override val gatt = GattSpec(null, listOf("FBA1"), listOf("FBA2"))
    override val capabilities = BikeCapabilities(false, false, canSetSpeed = true, canSetIncline = true, speedRange = 1.0..6.0, inclineRange = 0.0..15.0)
    override val equipment = Equipment.treadmill
    private var speed = 0.0
    private var incline = 0

    override fun start() {
        link.send(PitPatTreadmill.init1)
        // Only one of the two exists; the link drops a command for a missing characteristic.
        link.send(PitPatTreadmill.unlock, characteristic = "2B2A")
        link.send(PitPatTreadmill.unlock, characteristic = "2B11")
        link.send(PitPatTreadmill.init2)
        link.send(PitPatTreadmill.appMode)
    }
    override fun poll() = PitPatTreadmill.poll
    override fun setSpeed(kmh: Double): Boolean { link.send(PitPatTreadmill.speedCommand(kmh, incline)); return true }
    override fun setIncline(percent: Double): Boolean {
        incline = swiftRound(percent).toInt().coerceIn(0, 15)
        link.send(PitPatTreadmill.speedCommand(speed, incline)); return true
    }
    override fun startStop(start: Boolean) { link.send(if (start) PitPatTreadmill.speedCommand(1.0, incline) else PitPatTreadmill.stop) }
    override fun received(data: ByteArray, from: String) {
        PitPatTreadmill.parse(data)?.let { speed = it.speedKmh ?: 0.0; incline = it.inclinePercent?.toInt() ?: incline; link.reading(it) }
    }
}

internal class KingsmithSession(name: String, link: SessionLink) : DriverSession(name, link) {
    override val gatt = GattSpec("FE00", listOf("FE02"), listOf("FE01"))
    override val capabilities = BikeCapabilities(false, false, canSetSpeed = true, speedRange = 0.5..6.0)
    override val equipment = Equipment.treadmill
    override val initSequence get() = Kingsmith.init
    private var skipFirst = true
    private var running = false
    private var lastSteps: Int? = null
    private var lastStepsAt = 0.0
    private var cadence = 0

    override fun poll() = Kingsmith.poll
    override fun setSpeed(kmh: Double): Boolean { link.send(Kingsmith.speedCommand(kmh)); return true }
    override fun startStop(start: Boolean) { if (start != running) link.send(Kingsmith.startPause) }
    override fun received(data: ByteArray, from: String) {
        // The first packet after connecting is stale.
        if (skipFirst) { skipFirst = data.size != 20; return }
        val s = Kingsmith.parse(data) ?: return
        if (s.locked) link.send(Kingsmith.unlock)
        running = s.speedKmh > 0
        // Real steps per minute from the pad's step counter; estimate until two counts are in.
        val now = link.now()
        val prev = lastSteps
        if (prev != null && s.steps > prev && now > lastStepsAt) {
            cadence = ((s.steps - prev) / ((now - lastStepsAt) / 60.0)).roundedInt().coerceAtMost(254)
            lastStepsAt = now
        } else if (prev == null || s.steps != prev) lastStepsAt = now
        lastSteps = s.steps
        if (!running) cadence = 0
        link.reading(BikeReading(if (cadence > 0) cadence else TreadmillModel.cadence(s.speedKmh), null, s.speedKmh, null, null, Equipment.treadmill))
    }
}

/**
 * ESANGLINKER treadmills (SuperFit, app "Gymax"): service FFF0, write FFF2, notify FFF1, frames `a9 <cmd> <len> … <xor>`.
 * The treadmill asks for a handshake and a pair code after the opening frames; this answers both and then sends the
 * closing frames on a timer (`tick`, once a second). Never starts the belt by itself. Docs: docs/protocols/eslinker.md.
 */
class Eslinker(seed: Int) {
    private val random = kotlin.random.Random(seed)
    private var startedAt: Double? = null
    /** When the closing frames' clock started (pair answered, or the fallback after 8 s). */
    private var closeFrom: Double? = null
    private var closed = 0

    /** Opening frames, sent when notifications are on. */
    fun start(now: Double): List<ByteArray> { startedAt = now; return hello }

    /** Answers to the treadmill's handshake and pair requests (plus due closing frames). */
    fun received(data: ByteArray, now: Double): List<ByteArray> = when {
        isHandshake(data) -> listOf(handshakeReply(random.nextInt(256)))
        isPairRequest(data) -> {
            if (closeFrom == null) closeFrom = now
            listOf(pairReply(data.u(3), random.nextInt(1, 16), random.nextInt(1, 16))) + tick(now)
        }
        else -> emptyList()
    }

    /** Once a second: the closing frames when due. No pair request within 8 s → go on anyway (as QZ does). */
    fun tick(now: Double): List<ByteArray> {
        val begun = startedAt ?: return emptyList()
        if (closeFrom == null && now - begun >= 8) closeFrom = now
        val from = closeFrom ?: return emptyList()
        val out = mutableListOf<ByteArray>()
        while (closed < closing.size && now - from >= closing[closed].first) out += closing[closed++].second
        return out
    }

    companion object {
        fun matches(name: String) = name.uppercase().startsWith("ESANGLINKER")

        /** `a9 …` with the XOR of all bytes appended. */
        fun frame(vararg b: Int): ByteArray = bytesOf(*b, b.fold(0) { x, v -> x xor v })

        val hello = listOf(frame(0xa9, 0xf2, 0x01, 0x2f), frame(0xa9, 0x0a, 0x01, 0xc6), frame(0xa9, 0xae, 0x01, 0xfe),
            frame(0xa9, 0xa0, 0x03, 0x00, 0x00, 0x00))
        /** Seconds after pairing → frames. QZ also sends the belt start `a9 a3 01 01` here; we don't (safety). */
        val closing = listOf(
            0.0 to listOf(frame(0xa9, 0x1e, 0x01, 0xfe), frame(0xa9, 0xae, 0x01, 0xfe)),
            2.0 to listOf(frame(0xa9, 0x8e, 0x01, 0x09), frame(0xa9, 0xb2, 0x01, 0xfe)),
            5.0 to listOf(frame(0xa9, 0x8e, 0x01, 0x09), frame(0xa9, 0xae, 0x01, 0xfe)),
        )
        val beltStart = frame(0xa9, 0xa3, 0x01, 0x01)
        val beltStop = frame(0xa9, 0xa3, 0x01, 0x00)

        fun isHandshake(b: ByteArray) = b.size >= 5 && b.u(0) == 0xa9 && b.u(1) == 0x08 && b.u(2) == 0x01 && b.u(3) == 0xff && b.u(4) == 0x5f
        fun isPairRequest(b: ByteArray) = b.size >= 4 && b.u(0) == 0xa9 && b.u(1) == 0x08 && b.u(2) == 0x04

        /** CRC-8, polynomial 0x07, start 0, not reflected. */
        fun crc8(b: List<Int>): Int = b.fold(0) { c0, v ->
            var c = c0 xor v
            repeat(8) { c = if (c and 0x80 != 0) ((c shl 1) xor 0x07) and 0xFF else (c shl 1) and 0xFF }
            c
        }

        fun handshakeReply(r: Int) = bytesOf(0xa9, 0x08, 0x01, r, crc8(listOf(r)))

        /** Pair code: two numbers 1…15, their sum and product, in an order chosen by `challenge` mod 6, then CRC-8. */
        fun pairReply(challenge: Int, x: Int, y: Int): ByteArray {
            val s = (x + y) and 0xFF
            val p = (x * y) and 0xFF
            val code = when (challenge % 6) {
                0 -> listOf(x, y, s, p)
                1 -> listOf(x, y, p, s)
                2 -> listOf(s, x, y, p)
                3 -> listOf(p, x, y, s)
                4 -> listOf(s, p, x, y)
                else -> listOf(p, s, x, y)
            }
            return bytesOf(0xa9, 0x08, 0x04, *code.toIntArray(), crc8(code))
        }

        /** Belt speed: mph × 10 in byte 3. */
        fun speedCommand(kmh: Double) = frame(0xa9, 0x01, 0x01, (kmh / MILE_KM * 10).roundedInt().coerceIn(0, 255))

        /** Status: 5 bytes, byte 1 = e0, byte 3 = mph × 10. The machine has no incline. */
        fun parse(b: ByteArray): BikeReading? {
            if (b.size != 5 || b.u(1) != 0xe0) return null
            val kmh = b.u(3) / 10.0 * MILE_KM
            return BikeReading(TreadmillModel.cadence(kmh), null, kmh, null, null, Equipment.treadmill)
        }

        private const val MILE_KM = 1.60934
    }
}

internal class EslinkerSession(name: String, link: SessionLink) : DriverSession(name, link) {
    override val gatt = GattSpec("FFF0", listOf("FFF2"), listOf("FFF1"))
    override val capabilities = BikeCapabilities(false, false, canSetSpeed = true, speedRange = 1.0..12.0)
    override val equipment = Equipment.treadmill
    private val p = Eslinker(kotlin.random.Random.nextInt())

    override fun start() = p.start(link.now()).forEach { link.send(it) }
    override fun tick(targetLevel: Int) = p.tick(link.now()).forEach { link.send(it) }
    override fun setSpeed(kmh: Double): Boolean { link.send(Eslinker.speedCommand(kmh)); return true }
    override fun startStop(start: Boolean) {
        if (start) link.send(Eslinker.beltStart) else { link.send(Eslinker.beltStop); link.send(Eslinker.speedCommand(0.0)) }
    }
    override fun received(data: ByteArray, from: String) {
        p.received(data, link.now()).forEach { link.send(it) }
        Eslinker.parse(data)?.let { link.reading(it) }
    }
}

/** Echelon rowers (Row, Row-S, Rowsport): the Echelon bike's frames; metrics come as one 21-byte frame in two notifications. */
object EchelonRower {
    private val prefixes = listOf("ECH-ROW", "ROWSPORT", "ROW-7S-", "ROW-S")
    fun matches(name: String) = name.uppercase().let { n -> prefixes.any { n.startsWith(it) } }

    /** 21-byte metrics: strokes/min at 11, split s/500 m u16 BE at 13, distance m (24-bit BE) at 15. */
    fun parse(b: ByteArray): BikeReading? {
        if (b.size != 21 || b.u(0) != 0xF0) return null
        val rate = b.u(11)
        val split = (b.u(13) shl 8) or b.u(14)
        val moving = rate > 0 && split > 0
        val km = ((b.u(15) shl 16) or (b.u(16) shl 8) or b.u(17)) / 1000.0
        return BikeReading(rate, if (moving) RowerModel.watts(split.toDouble()) else 0, if (moving) RowerModel.speed(split.toDouble()) else 0.0,
            null, km, Equipment.rower)
    }
}

internal class EchelonRowerSession(name: String, link: SessionLink) : DriverSession(name, link) {
    override val gatt = GattSpec("0BF669F1-45F2-11E7-9598-0800200C9A66", listOf("0BF669F2-45F2-11E7-9598-0800200C9A66"),
        listOf("0BF669F3-45F2-11E7-9598-0800200C9A66", "0BF669F4-45F2-11E7-9598-0800200C9A66"))
    override val capabilities = BikeCapabilities(false, true)
    override val equipment = Equipment.rower
    override val pollInterval = 2.0
    override val initSequence get() = Echelon.initSequence
    private var counter = 0
    private var sentLevel: Int? = null
    private var reportedLevel: Int? = null
    private var pending = ByteArray(0)
    override fun poll(): ByteArray { counter = if (counter == 255) 1 else counter + 1; return Echelon.pollCommand(counter) }
    override fun tick(targetLevel: Int) { if (sentLevel != targetLevel) setLevel(targetLevel) }
    override fun setLevel(level: Int) { sentLevel = level; link.send(Echelon.resistanceCommand(level)) }
    override fun received(data: ByteArray, from: String) {
        (Echelon.parse(data) as? Echelon.Packet.Level)?.let { reportedLevel = it.level; return }
        // The metrics frame arrives split in two: keep the first part (starts with F0) until the rest makes 21 bytes.
        val frame = if (pending.isNotEmpty() && pending.size + data.size == 21) pending + data else data
        pending = if (frame.size < 21 && data.isNotEmpty() && data.u(0) == 0xF0) data else ByteArray(0)
        EchelonRower.parse(frame)?.let { link.reading(it.copy(level = reportedLevel)) }
    }
}
