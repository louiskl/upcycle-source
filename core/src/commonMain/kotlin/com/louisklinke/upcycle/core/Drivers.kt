// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.
package com.louisklinke.upcycle.core

import kotlin.math.max
import kotlin.math.min

// The bike protocols, pure: packets in → readings, commands → bytes. Ported 1:1 from the iOS
// drivers (PitPatBridge/Bike/*Driver.swift, most from QZ, see docs/protocols). What to send
// when (init, poll, tick) belongs to the Bluetooth layer; the constants live here.

/** Mutable byte buffer for protocols whose frames span notifications. */
class Buffer(var bytes: ByteArray = ByteArray(0))

private fun ff(n: Int) = ByteArray(n) { 0xFF.toByte() }
private fun zeros(n: Int) = ByteArray(n)
private fun ones(n: Int) = ByteArray(n) { 1 }
private fun ascii(s: String) = s.encodeToByteArray()

/** DeerRun S500 / PitPat (service FBB0, write FBB1, notify FBB2). Verified on a real bike. */
object PitPat {
    /** First command after connecting: the poll; afterwards every tick re-sends the level. */
    val poll = bytesOf(0x6a, 0x05, 0xfd, 0xf8, 0x43)

    fun resistanceCommand(level: Int): ByteArray {
        val safe = level.coerceIn(1, 32)
        return bytesOf(0x6a, 0x06, 0x51, 0x82, 0x01, safe, 0xD4 xor safe, 0x43)
    }

    /** 30 bytes: level (5), speed BE ÷10 (23-24), cadence (25). Shorter packets are acks. */
    fun parse(d: ByteArray): BikeReading? {
        if (d.size != 30) return null
        return BikeReading(cadence = d.u(25), speedKmh = d.u16be(23) / 10.0, level = d.u(5))
    }
}

/** Older Domyos ("F0" protocol on the ISSC UART service). docs/protocols/domyos.md A. */
object Domyos {
    const val MAX_LEVEL = 15
    val poll = bytesOf(0xF0, 0xAC, 0x9C)

    fun initCommands(startPressed: Boolean): List<ByteArray> {
        val c = mutableListOf(
            bytesOf(0xF0, 0xC8, 0x01, 0xB9), bytesOf(0xF0, 0xC9, 0xB9), bytesOf(0xF0, 0xA3, 0x93), bytesOf(0xF0, 0xA4, 0x94),
            bytesOf(0xF0, 0xA5, 0x95), bytesOf(0xF0, 0xAB, 0x9B), bytesOf(0xF0, 0xC4, 0x03, 0xB7),
            bytesOf(0xF0, 0xAD) + ff(16) + bytesOf(0x01, 0xFF, 0xFF, 0xFF, 0x8B),
            bytesOf(0xF0, 0xCB, 0x02, 0x00, 0x08) + ff(13) + bytesOf(0x01, 0x00, 0x00, 0x01, 0xFF, 0xFF, 0xFF, 0xFF, 0xB6),
            bytesOf(0xF0, 0xAD, 0xFF, 0xFF, 0x00, 0x05) + ff(7) + bytesOf(0x00, 0x00, 0xFF, 0xFF, 0xFF, 0x01, 0xFF, 0xFF, 0xFF, 0x94),
        )
        if (startPressed) c += bytesOf(0xF0, 0xCB) + ff(12) + bytesOf(0x01, 0x00, 0x14, 0x01) + ff(8) + bytesOf(0xBD)
        return c
    }

    /** 23 bytes, level (1...15) in byte 10, sum checksum last. */
    fun resistanceCommand(level: Int): ByteArray {
        val b = bytesOf(0xF0, 0xAD) + ff(15) + bytesOf(0x00, 0x01, 0xFF, 0xFF, 0xFF)
        b[10] = level.coerceIn(1, MAX_LEVEL).toByte()
        return b.withSum8()
    }

    /** Joins split packets: 20 bytes F0 BC (+6) or F0 DB/DD (+7). null while waiting for the rest. */
    fun reassemble(pending: Buffer, data: ByteArray): ByteArray? {
        if (pending.bytes.isNotEmpty()) {
            val restLength = if (pending.bytes.u(1) == 0xBC) 6 else 7
            val first = pending.bytes
            pending.bytes = ByteArray(0)
            if (data.size == restLength) return first + data
        }
        if (data.size == 20 && data.u(0) == 0xF0 && data.u(1) in listOf(0xBC, 0xDB, 0xDD)) {
            pending.bytes = data
            return null
        }
        return data
    }

    /** The console's start key: QZ re-sends the whole init, with step 11. */
    fun isStartPressed(packet: ByteArray) = packet.size > 22 && packet.u(22) == 0x06

    /** 26 bytes: speed BE ÷10 (6-7), cadence (9), level (14). */
    fun parse(d: ByteArray): BikeReading? {
        if (d.size != 26) return null
        return BikeReading(cadence = d.u(9), speedKmh = d.u16be(6) / 10.0, level = BikeLevels.app(max(d.u(14), 1), 1, MAX_LEVEL))
    }
}

/** Echelon Connect Sport / EX. docs/protocols/echelon.md. */
object Echelon {
    sealed class Packet {
        data class Level(val level: Int) : Packet()
        /** Answer to A3 `F0 A3 <len> <max> <min> <sum>` (Echelon's own library: byte 3 max, byte 4 min). */
        data class Range(val min: Int, val max: Int) : Packet()
        data class Metrics(val cadence: Int, val distanceKm: Double) : Packet()
        data object Locked : Packet()
        data object Unlocked : Packet()
    }

    val initSequence: List<ByteArray> = List(4) { bytesOf(0xF0, 0xA1, 0x00, 0x91) } +
        listOf(bytesOf(0xF0, 0xA3, 0x00, 0x93), bytesOf(0xF0, 0xA1, 0x00, 0x91), bytesOf(0xF0, 0xB0, 0x01, 0x01, 0xA2))

    fun pollCommand(counter: Int): ByteArray = bytesOf(0xF0, 0xA0, 0x01, max(counter, 1)).withSum8()
    fun resistanceCommand(level: Int): ByteArray = bytesOf(0xF0, 0xB1, 0x01, level.coerceIn(1, 32)).withSum8()
    /** A level already on the bike's own scale. */
    fun resistanceCommandDevice(device: Int): ByteArray = bytesOf(0xF0, 0xB1, 0x01, device.coerceIn(0, 255)).withSum8()

    fun parse(d: ByteArray): Packet? {
        if (d.contentEquals(bytesOf(0xF0, 0xA5, 0x01, 0x0E, 0xA4))) return Packet.Unlocked
        if (d.size < 2 || d.u(0) != 0xF0) return null
        return when {
            d.u(1) == 0xD2 && d.size == 5 -> Packet.Level(d.u(3))
            d.u(1) == 0xA3 && d.size == 6 && d.u(3) >= 1 && d.u(4) <= d.u(3) && (0 until 5).sumOf { d.u(it) } and 0xFF == d.u(5) ->
                Packet.Range(max(d.u(4), 1), d.u(3))
            d.u(1) == 0xD1 && d.size == 13 -> Packet.Metrics(d.u(10), d.u16be(7) / 100.0)
            d.u(1) == 0xE0 && d.size == 8 -> Packet.Locked
            else -> null
        }
    }

    /** Watts per level (0...32) at 0, 10, ... 100 rpm, from QZ (`echelonconnectsport.cpp`, issue #62). */
    val wattTable: List<DoubleArray> = listOf(
        doubleArrayOf(0.0, 1.0, 2.2, 4.8, 9.5, 13.6, 16.7, 22.6, 26.3, 29.2, 47.0),
        doubleArrayOf(0.0, 1.0, 2.2, 4.8, 9.5, 13.6, 16.7, 22.6, 26.3, 29.2, 47.0),
        doubleArrayOf(0.0, 1.3, 3.0, 5.4, 10.4, 14.5, 18.5, 24.6, 27.6, 33.5, 49.5),
        doubleArrayOf(0.0, 1.5, 3.7, 6.7, 11.7, 15.9, 19.6, 26.1, 30.8, 35.2, 51.2),
        doubleArrayOf(0.0, 1.6, 4.7, 7.5, 13.7, 17.6, 22.6, 29.0, 36.9, 42.6, 57.2),
        doubleArrayOf(0.0, 1.8, 5.2, 8.0, 14.8, 19.1, 23.5, 32.5, 37.5, 50.8, 61.8),
        doubleArrayOf(0.0, 1.9, 5.7, 8.7, 15.6, 20.2, 25.5, 33.5, 39.6, 52.1, 65.3),
        doubleArrayOf(0.0, 2.0, 6.2, 9.5, 16.8, 21.8, 28.1, 37.0, 42.8, 57.8, 68.4),
        doubleArrayOf(0.0, 2.1, 6.8, 10.8, 18.2, 23.6, 29.5, 40.0, 47.6, 60.5, 72.1),
        doubleArrayOf(0.0, 2.2, 7.3, 11.5, 19.3, 26.3, 33.5, 45.3, 51.8, 66.7, 76.8),
        doubleArrayOf(0.0, 2.4, 7.9, 12.7, 20.8, 29.8, 37.6, 52.2, 56.2, 73.5, 83.6),
        doubleArrayOf(0.0, 2.6, 8.5, 13.5, 23.5, 33.6, 41.9, 55.1, 59.0, 78.6, 89.7),
        doubleArrayOf(0.0, 2.7, 9.1, 14.2, 25.6, 35.4, 45.3, 57.3, 62.8, 81.3, 95.0),
        doubleArrayOf(0.0, 2.9, 9.6, 16.8, 29.1, 37.5, 49.6, 62.5, 69.0, 84.7, 99.3),
        doubleArrayOf(0.0, 3.0, 10.0, 22.3, 31.2, 40.3, 51.8, 65.0, 70.0, 92.6, 108.2),
        doubleArrayOf(0.0, 3.2, 10.4, 24.0, 36.6, 42.5, 56.3, 74.0, 85.0, 98.2, 123.5),
        doubleArrayOf(0.0, 3.5, 10.9, 25.1, 38.5, 47.6, 65.4, 83.0, 93.0, 114.8, 136.8),
        doubleArrayOf(0.0, 3.7, 11.5, 26.0, 41.0, 53.2, 71.6, 90.0, 100.0, 121.7, 149.2),
        doubleArrayOf(0.0, 4.0, 12.1, 27.5, 43.6, 56.0, 82.3, 101.0, 113.6, 143.0, 162.8),
        doubleArrayOf(0.0, 4.2, 12.7, 29.7, 46.7, 64.2, 87.9, 109.2, 128.9, 154.0, 172.3),
        doubleArrayOf(0.0, 4.5, 13.7, 32.0, 50.0, 71.8, 95.6, 113.8, 135.6, 165.0, 185.0),
        doubleArrayOf(0.0, 4.7, 14.9, 34.5, 54.2, 77.0, 100.7, 127.0, 147.6, 180.0, 200.0),
        doubleArrayOf(0.0, 5.0, 15.8, 36.5, 58.3, 83.4, 110.1, 136.0, 168.1, 196.0, 213.5),
        doubleArrayOf(0.0, 5.6, 17.0, 39.5, 64.3, 88.8, 123.4, 154.0, 182.0, 210.0, 235.0),
        doubleArrayOf(0.0, 6.1, 18.2, 44.0, 70.7, 99.9, 133.3, 166.0, 198.0, 230.0, 253.5),
        doubleArrayOf(0.0, 6.8, 19.4, 49.0, 79.0, 108.8, 147.2, 185.0, 217.0, 255.2, 278.0),
        doubleArrayOf(0.0, 7.6, 22.0, 54.8, 88.0, 127.0, 167.0, 212.0, 244.0, 287.0, 305.0),
        doubleArrayOf(0.0, 8.7, 26.0, 62.0, 100.0, 145.0, 190.0, 242.0, 281.0, 315.1, 350.0),
        doubleArrayOf(0.0, 9.2, 30.0, 71.0, 114.4, 161.6, 215.1, 275.1, 317.0, 358.5, 390.0),
        doubleArrayOf(0.0, 9.8, 36.0, 82.5, 134.5, 195.3, 252.5, 313.7, 360.0, 420.3, 460.0),
        doubleArrayOf(0.0, 10.5, 43.0, 95.0, 157.1, 228.4, 300.1, 374.1, 403.8, 487.8, 540.0),
        doubleArrayOf(0.0, 12.5, 48.0, 99.3, 162.2, 232.9, 310.4, 400.3, 435.5, 530.5, 589.0),
        doubleArrayOf(0.0, 13.0, 53.0, 102.0, 170.3, 242.0, 320.0, 427.9, 475.2, 570.0, 625.0),
    )

    /** QZ's interpolation: linear between the 10-rpm columns, proportional above 100 rpm. */
    fun watts(level: Int, cadence: Int): Int {
        if (cadence <= 0) return 0
        val row = wattTable[level.coerceIn(0, wattTable.size - 1)]
        val step = cadence / 10
        if (step >= 10) return (cadence.toDouble() / 100 * row[10]).roundedInt()
        val base = row[step]
        return ((row[step + 1] - base) / 10 * (cadence % 10).toDouble() + base).roundedInt()
    }
}

/** Sportstech EW-BK… / AF7019 ("F2" protocol). docs/protocols/sportstech.md. */
object Sportstech {
    const val MAX_LEVEL = 23
    val initSequence = listOf(
        bytesOf(0xF2, 0xC0, 0x00, 0xB2), bytesOf(0xF2, 0xC1, 0x05, 0x01, 0xFF, 0xFF, 0xFF, 0xFF, 0xB5),
        bytesOf(0xF2, 0xC4, 0x0D) + zeros(10) + bytesOf(0xFF, 0xFF, 0xFF, 0xC0),
        bytesOf(0xF2, 0xC3, 0x07, 0x01, 0x00, 0x00, 0x00, 0x00, 0xFF, 0xFF, 0xBB),
    )

    /** Also the 200 ms poll. */
    fun resistanceCommand(level: Int): ByteArray =
        bytesOf(0xF2, 0xC3, 0x07, 0x04, level.coerceIn(0, MAX_LEVEL), 0x00, 0x00, 0x00, 0xFF, 0xFF).withSum8()

    /** 20 bytes: power BE (9-10), speed BE ÷10 (12-13), cadence (17). */
    fun parse(d: ByteArray): BikeReading? {
        if (d.size != 20) return null
        val cadence = d.u(17)
        return BikeReading(cadence, if (cadence == 0) 0 else d.u16be(9), d.u16be(12) / 10.0)
    }
}

/** Older Yesoul (read-only, real power). docs/protocols/yesoul.md. */
object Yesoul {
    const val MAX_LEVEL = 15
    val initSequence = listOf(bytesOf(0xF5, 0x20, 0x20, 0x40, 0xF6))

    /** 12 bytes: level (4), cadence (6), power BE (7-8). */
    fun parse(d: ByteArray): BikeReading? {
        if (d.size != 12) return null
        val cadence = d.u(6)
        return BikeReading(cadence, if (cadence == 0) 0 else d.u16be(7), BikeLevels.speed(cadence), BikeLevels.app(d.u(4), 1, MAX_LEVEL))
    }
}

/** FitShow modules: Merach MRK, VirtuFit X100, Toorx H9110, generic FS-. docs/protocols/fitplus.md. */
object FitShow {
    enum class Variant { merach, virtufit, h9110, generic }

    private val notFitShow = listOf("MRK-S26S-", "MRK-S26C-", "MRK-S28-", "MRK-S38-", "MRK-S36C", "MRK-R")
    val statusProbe = bytesOf(0x02, 0x42, 0x42, 0x03)
    /** Alternating poll (status, then data). */
    val polls = listOf(bytesOf(0x02, 0x42, 0x42, 0x03), bytesOf(0x02, 0x43, 0x01, 0x42, 0x03))

    fun variant(name: String): Variant? {
        val n = name.uppercase()
        return when {
            n.startsWith("MRK-") && notFitShow.none { n.startsWith(it) } -> Variant.merach
            n.startsWith("X100-") -> Variant.virtufit
            n.startsWith("H9110 OSAKA") -> Variant.h9110
            n.startsWith("FS-") -> Variant.generic
            else -> null
        }
    }

    fun maxLevel(v: Variant) = if (v == Variant.h9110) 32 else 24
    fun capabilities(v: Variant) = if (v == Variant.generic) BikeCapabilities(false, false, false) else BikeCapabilities(true, true, false)

    fun initCommands(v: Variant): List<ByteArray> = when (v) {
        Variant.merach -> listOf(bytesOf(0xAA, 0x01, 0x00, 0x01, 0x55))
        Variant.h9110 -> listOf(
            bytesOf(0x02, 0xAB, 0x3B, 0x30, 0x2A, 0x0D, 0x60, 0x01, 0x14, 0x11, 0xE3, 0x03),
            bytesOf(0x02, 0x43, 0x01, 0x42, 0x03), bytesOf(0x02, 0x42, 0x42, 0x03), bytesOf(0x02, 0x44, 0x01, 0x45, 0x03),
            bytesOf(0x02, 0x44, 0x02, 0x46, 0x03), bytesOf(0x02, 0x44, 0x02, 0x46, 0x03), bytesOf(0x02, 0x41, 0x02, 0x43, 0x03))
        Variant.generic -> listOf(
            bytesOf(0x02, 0x44, 0x01, 0x45, 0x03),
            bytesOf(0x02, 0x44, 0x0B, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x4F, 0x03),
            bytesOf(0x02, 0x44, 0x0A, 0x00, 0x00, 0x00, 0x00, 0x46, 0xAA, 0x19, 0x00, 0xBB, 0x03),
            bytesOf(0x02, 0x44, 0x02, 0x46, 0x03), bytesOf(0x02, 0x41, 0x02, 0x43, 0x03))
        Variant.virtufit -> listOf(
            bytesOf(0x02, 0x42, 0x42, 0x03), bytesOf(0x02, 0x42, 0x42, 0x03), bytesOf(0x02, 0x41, 0x02, 0x43, 0x03),
            bytesOf(0x02, 0x41, 0x03, 0x42, 0x03), bytesOf(0x02, 0x44, 0x01, 0x45, 0x03),
            bytesOf(0x02, 0x44, 0x0A, 0x00, 0x00, 0x00, 0x00, 0x3C, 0xAA, 0x18, 0x00, 0xC0, 0x03),
            bytesOf(0x02, 0x42, 0x42, 0x03),
            bytesOf(0x02, 0x44, 0x0B, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x4E, 0x03),
            bytesOf(0x02, 0x44, 0x02, 0x46, 0x03))
    }

    /** Extra byte per level, from captures (not derivable). */
    private val extraByte = bytesOf(0xF9, 0xF9, 0xFA, 0xFB, 0xFC, 0xFD, 0xFE, 0xFF, 0x00, 0x00, 0x01, 0x03,
        0x03, 0x05, 0x05, 0x06, 0x07, 0x08, 0x09, 0x0A, 0x0B, 0x0C, 0x0D, 0x0E)

    /** `02 <payload> <xor of payload> 03`. */
    fun frame(payload: ByteArray): ByteArray = byteArrayOf(0x02) + payload + bytesOf(payload.xor8, 0x03)

    fun resistanceCommand(level: Int): ByteArray {
        val lv = level.coerceIn(1, 32)
        return frame(bytesOf(0x44, 0x05, lv, if (lv <= extraByte.size) extraByte.u(lv - 1) else 0))
    }

    /** Bikes answer the status probe with 13-15 bytes; treadmills echo 0x5x at offset 1. */
    fun looksLikeBikeAnswer(d: ByteArray) = d.size in 13..15 && d.u(1) !in 0x50..0x54

    /** 15 bytes: level (5), cadence (6), power LE ÷10 (9-10). Generic: 14 bytes, speed LE ÷10 (6-7), cadence (8). */
    fun parse(d: ByteArray, variant: Variant): BikeReading? {
        if (variant == Variant.generic) {
            if (d.size != 14) return null
            return BikeReading(cadence = d.u(8), speedKmh = d.u16le(6) / 10.0)
        }
        if (d.size != 15) return null
        val cadence = d.u(6)
        return BikeReading(cadence, if (cadence == 0) 0 else (d.u16le(9) / 10.0).roundedInt(), null,
            BikeLevels.app(d.u(5), 1, maxLevel(variant)))
    }
}

/** Schwinn 170 / 270 (Nautilus, read-only). docs/protocols/schwinn.md. Times in seconds. */
object Schwinn170 {
    const val CADENCE_WINDOW = 3.0
    /** Workout packets come every 1/8 revolution; none for this long means the cranks stopped. */
    const val STOP_AFTER = 2.5
    /** Length, sequence, checksum, 00, command 1F. */
    val initSequence = listOf(bytesOf(0x05, 0x03, 0xD9, 0x00, 0x1F))

    class State {
        var level: Int? = null
        var cadence = 0
        val cranks = mutableListOf<Pair<Double, Double>>()   // revolutions, bike seconds
        var bikeTime = 0.0
        var lastTicks: Int? = null
        var lastWorkout: Double? = null
        var watts: Int? = null
        var speed: Double? = null
        var distanceKm: Double? = null
    }

    fun apply(d: ByteArray, s: State, now: Double): BikeReading? {
        if (d.size == 17 && d.u(0) == 0x11 && d.u(1) == 0x20 && d.u(2) == 0x00) {
            val revs = d.u(3) / 256.0 + d.u16le(4)
            val ticks = d.u16le(8)
            s.lastWorkout?.let { if (now - it > STOP_AFTER) s.cranks.clear() }
            s.lastTicks?.let { s.bikeTime += ((ticks - it + 65536) % 65536) / 1024.0 }
            s.lastTicks = ticks
            s.lastWorkout = now
            val level = d.u(16)
            if (level in 1..25) s.level = level
            s.cranks += revs to s.bikeTime
            s.cranks.removeAll { s.bikeTime - it.second > CADENCE_WINDOW }
            val first = s.cranks.firstOrNull()
            if (first != null && s.bikeTime - first.second >= 0.9) {
                val delta = (revs - first.first + 65536) % 65536
                val rpm = (delta / (s.bikeTime - first.second) * 60).roundedInt()
                if (rpm < 255) s.cadence = rpm
            }
        } else if (d.size == 14 && d.u(2) == 0x61 && d.u(5) == 0x60 && d.u(11) == 0x3E) {
            s.speed = d.u16le(3) / 100.0 * 1.609344
            s.watts = (d.u16le(6) / 100.0).roundedInt()
            s.distanceKm = d.u16le(12) / 100.0 * 1.609344
            s.lastWorkout?.let { if (now - it > STOP_AFTER) s.cadence = 0 }
        } else {
            return null
        }
        return reading(s)
    }

    /** A zero-cadence reading once workout packets stopped. */
    fun idle(s: State, now: Double): BikeReading? {
        val last = s.lastWorkout ?: return null
        if (s.cadence <= 0 || now - last <= STOP_AFTER) return null
        s.cadence = 0
        return reading(s)
    }

    private fun reading(s: State) = BikeReading(
        cadence = s.cadence,
        watts = s.watts?.let { if (s.cadence == 0) 0 else it },
        speedKmh = if (s.cadence == 0) 0.0 else (s.speed ?: BikeLevels.speed(s.cadence)),
        level = s.level,
        distanceKm = s.distanceKm,
    )
}

/** Lifespan: question/answer polling, one value per answer. docs/protocols/lifespan.md. */
object Lifespan {
    /** Asked in this order, one every 500 ms, as `A1 <q> 00 00 00`. */
    val queries = listOf(0x91, 0x81, 0x8A, 0x86, 0x87, 0x85, 0x89, 0x82, 0x84)
    val initSequence = listOf(bytesOf(0x02, 0x00, 0x00, 0x00, 0x00))
    fun query(q: Int) = bytesOf(0xA1, q, 0x00, 0x00, 0x00)

    class State {
        var level = 0
        var cadence = 0
        var speedKmh = 0.0
        var distanceKm: Double? = null
        var rawPower = 0
    }

    /** Updates the state from one answer; a reading after cadence and power answers. */
    fun apply(d: ByteArray, query: Int, s: State): BikeReading? {
        if (d.size < (if (query == 0x91) 3 else 4)) return null
        if (d.u(0) == 0xA1 && d.u(1) != query) return null
        when (query) {
            0x91 -> s.level = d.u(2)
            0x8A -> s.cadence = d.u(3)
            0x85 -> s.distanceKm = d.u16be(2) / 10.0
            0x82 -> s.speedKmh = d.u(2) + d.u(3) / 100.0
            0x84 -> s.rawPower = d.u16be(2)
            else -> return null
        }
        if (query != 0x8A && query != 0x84) return null
        return BikeReading(s.cadence, watts(s.rawPower, s.level, s.cadence), s.speedKmh,
            if (s.level > 0) BikeLevels.app(s.level, 1, MAX_RESISTANCE) else null, s.distanceKm)
    }

    /** QZ's bike formula: raw × level × rpm / 60 when all are > 0, else raw. */
    fun watts(raw: Int, level: Int, cadence: Int): Int {
        if (cadence <= 0) return 0
        if (raw <= 0 || level <= 0) return raw
        return ((raw * level).toDouble() * cadence / 60).roundedInt()
    }
}

/** Keep Bike C1 / CC, two generations. docs/protocols/keep.md. */
object Keep {
    const val MAX_LEVEL = 36
    val oldPoll = bytesOf(0x01, 0x53, 0x23, 0x00, 0x00)
    val oldInit = listOf(
        bytesOf(0x01, 0x4B, 0xF6, 0x00, 0x2E, 0x35, 0x36, 0x64, 0x61, 0x34, 0x32, 0x61, 0x64, 0x64, 0x30, 0x36, 0x63, 0x39, 0x39, 0x38),
        bytesOf(0x01, 0x45, 0x01, 0x35, 0x31, 0x30, 0x39, 0x35, 0x31, 0x39, 0x34, 0x64, 0x00, 0x36, 0x62, 0x33, 0x21, 0xC8),
        bytesOf(0x01, 0x45, 0x02, 0x63, 0x38, 0x66, 0x65, 0x63, 0x65, 0x35, 0x37, 0x36, 0x38, 0x63, 0x66, 0x33, 0x33, 0x30),
        bytesOf(0x01, 0x50, 0x03, 0x34),
        bytesOf(0x01, 0x53, 0x21, 0x00, 0x00),
        bytesOf(0x04, 0x53, 0x22, 0x00, 0x00, 0x80), bytesOf(0x04, 0x53, 0x22, 0x00, 0x00, 0x80), bytesOf(0x04, 0x53, 0x22, 0x00, 0x00, 0x80),
        bytesOf(0x01, 0x53, 0x2A, 0x00, 0x00),
    )

    /** Old generation, 20 bytes: level (14), cadence (16), power BE (17-18). */
    fun parseOld(d: ByteArray): BikeReading? {
        if (d.size != 20) return null
        val cadence = d.u(16)
        return BikeReading(cadence, if (cadence == 0) 0 else d.u16be(17), null, BikeLevels.app(d.u(14), 1, MAX_LEVEL))
    }

    val metricsQuery = bytesOf(0x01, 0xB5, 0x31, 0x30, 0x36, 0x2F, 0x37)
    val deviceIDPayload = bytesOf(0x01, 0xB3, 0x31, 0x2F, 0x31, 0xFF) + ascii("a4c6d24855fb907c") + bytesOf(0x00)
    val authPayload = bytesOf(0x04, 0x61, 0x00, 0x55, 0x31, 0x30, 0x36, 0x2F, 0x33, 0xFF, 0x0A, 0x18) +
        ascii("59f952c21cf3d1090d6a87c3") + bytesOf(0x12, 0x10) + ascii("fd2e501e6e5dd620")
    val modePayload = bytesOf(0x04, 0x61, 0x00, 0x55, 0x31, 0x30, 0x36, 0x2F, 0x36)
    val statusPayload = bytesOf(0x04, 0x61, 0x00, 0x55, 0x31, 0x30, 0x36, 0x2F, 0x34)
    /** New-generation init payloads, framed with increasing seq (start 0x00A0, +0x0100). */
    val newInitPayloads = listOf(deviceIDPayload, authPayload, modePayload, statusPayload)

    fun resistancePayload(level: Int): ByteArray =
        metricsQuery + bytesOf(0xFF, 0x20) + varint((level.coerceIn(1, MAX_LEVEL) * 1000).toLong())

    /** `A5 A5 | seq LE16 | len LE16 | body | CRC-16/CCITT LE16 over all before`. */
    fun frame(payload: ByteArray, seq: Int, session: Long): ByteArray {
        val type = if (payload.startsWith(bytesOf(0x02, 0xB5, 0x31, 0x30, 0x36, 0x2F, 0x34))) 0x03 else 0x01
        val body = bytesOf(0x32, 0x16, 0xEF, 0x23, 0x55, type) + le(session, 4) + bytesOf(0x00, 0x00) + payload
        val head = bytesOf(0xA5, 0xA5) + le(seq.toLong(), 2) + le(body.size.toLong(), 2) + body
        return head + le(crc16(head).toLong(), 2)
    }

    fun crc16(bytes: ByteArray): Int {
        var crc = 0
        for (b in bytes) {
            crc = crc xor ((b.toInt() and 0xFF) shl 8)
            repeat(8) { crc = (if (crc and 0x8000 != 0) (crc shl 1) xor 0x1021 else crc shl 1) and 0xFFFF }
        }
        return crc
    }

    /** Cuts complete, CRC-valid frames off the front of the buffer and returns their bodies. */
    fun extractFrames(buffer: Buffer): List<ByteArray> {
        val bodies = mutableListOf<ByteArray>()
        while (true) {
            var b = buffer.bytes
            val start = (0 until max(b.size - 1, 0)).firstOrNull { b.u(it) == 0xA5 && b.u(it + 1) == 0xA5 }
            if (start == null) {
                if (b.size > 1) buffer.bytes = b.copyOfRange(b.size - 1, b.size)
                return bodies
            }
            b = b.copyOfRange(start, b.size)
            buffer.bytes = b
            if (b.size < 6) return bodies
            val total = 6 + (b.u(4) or (b.u(5) shl 8)) + 2
            if (b.size < total) return bodies
            val frame = b.copyOfRange(0, total)
            buffer.bytes = b.copyOfRange(total, b.size)
            val crc = frame.u(total - 2) or (frame.u(total - 1) shl 8)
            if (crc == crc16(frame.copyOfRange(0, total - 2))) bodies += frame.copyOfRange(6, total - 2)
        }
    }

    sealed class NewPacket {
        data class Metrics(val reading: BikeReading) : NewPacket()
        data class Level(val level: Int) : NewPacket()
    }

    /** Received body `EF 23 32 16 55 …`, payload from offset 12. */
    fun parseNew(body: ByteArray): NewPacket? {
        if (body.size < 19 || !body.startsWith(bytesOf(0xEF, 0x23, 0x32, 0x16, 0x55))) return null
        val p = body.copyOfRange(12, body.size)
        val tail = p.copyOfRange(1, p.size)
        if (body.size >= 20 && body.u(5) == 0x45 && p.startsWith(metricsQuery + bytesOf(0xFF))) {
            val f = fields(p.copyOfRange(8, p.size)) ?: return null
            val stamp = f[1] ?: return null
            if (stamp == 0L) return null
            val cadence = (f[6] ?: 0L).toInt()
            return NewPacket.Metrics(BikeReading(cadence, if (cadence == 0) 0 else (f[7] ?: 0L).toInt(), null,
                // Level 0 in the metrics means "not reported".
                f[5]?.let { if (it == 0L) null else BikeLevels.app(it.toInt(), 1, MAX_LEVEL) }))
        }
        if (p.isNotEmpty() && p.u(0) in listOf(0x01, 0x02, 0x04) && tail.startsWith(bytesOf(0xB5, 0x31, 0x30, 0x36, 0x2F, 0x34, 0xFF))) {
            return fields(p.copyOfRange(8, p.size))?.get(1)?.let { NewPacket.Level(BikeLevels.app(it.toInt(), 1, MAX_LEVEL)) }
        }
        return null
    }

    /** Protobuf varint fields; any wire type other than 0 → null. ponytail: Long, values ≥ 2^63 wrap. */
    fun fields(bytes: ByteArray): Map<Int, Long>? {
        val out = mutableMapOf<Int, Long>()
        var i = 0
        fun read(): Long? {
            var v = 0L
            var shift = 0
            while (i < bytes.size && shift < 64) {
                val byte = bytes.u(i++)
                v = v or ((byte and 0x7F).toLong() shl shift)
                if (byte and 0x80 == 0) return v
                shift += 7
            }
            return null
        }
        while (i < bytes.size) {
            val key = read() ?: return null
            if (key and 7L != 0L) return null
            val value = read() ?: return null
            out[(key ushr 3).toInt()] = value
        }
        return out
    }

    fun varint(value: Long): ByteArray {
        var v = value
        val out = mutableListOf<Byte>()
        do {
            out += ((v and 0x7F) or (if (v ushr 7 != 0L) 0x80 else 0)).toByte()
            v = v ushr 7
        } while (v != 0L)
        return out.toByteArray()
    }
}

/** Sole LCB/LCR/R92: real power, resistance by up/down keys. docs/protocols/sole.md. */
object Sole {
    const val MAX_LEVEL = 40
    val initLCB = listOf(
        bytesOf(0x5B, 0x01, 0xF0, 0x5D), bytesOf(0x5B, 0x02, 0x03, 0x01, 0x5D), bytesOf(0x5B, 0x06, 0x07, 0x01, 0x23, 0x00, 0x9B, 0x43, 0x5D),
        bytesOf(0x5B, 0x03, 0x08, 0x10, 0x01, 0x5D), bytesOf(0x5B, 0x05, 0x04, 0x00, 0x00, 0x00, 0x00, 0x5D),
        bytesOf(0x5B, 0x02, 0x02, 0x02, 0x5D), bytesOf(0x5B, 0x02, 0x02, 0x02, 0x5D), bytesOf(0x5B, 0x02, 0x02, 0x02, 0x5D),
        bytesOf(0x5B, 0x02, 0x03, 0x04, 0x5D),
    )
    val initR92 get() = listOf(
        bytesOf(0x5B, 0x01, 0xF0, 0x5D), bytesOf(0x5B, 0x01, 0xF0, 0x5D), ack(0x13), bytesOf(0x5B, 0x02, 0x03, 0x01, 0x5D), ack(0x14),
        bytesOf(0x5B, 0x02, 0x03, 0x01, 0x5D), ack(0x14), ack(0x14), bytesOf(0x5B, 0x06, 0x07, 0x01, 0x23, 0x00, 0x9B, 0x43, 0x5D),
        bytesOf(0x5B, 0x03, 0x08, 0x10, 0x01, 0x5D), bytesOf(0x5B, 0x05, 0x04, 0x00, 0x00, 0x00, 0x00, 0x5D),
        bytesOf(0x5B, 0x02, 0x02, 0x02, 0x5D), ack(0x09), ack(0x10),
    )

    /** `5B 04 00 <x> 4F 4B 5D` ("OK"). Poll: every third 300 ms tick empty, else ack(10 / 06 / 13|14 for R92) in turn. */
    fun ack(x: Int) = bytesOf(0x5B, 0x04, 0x00, x, 0x4F, 0x4B, 0x5D)

    /** One key press towards the target, null when there. */
    fun step(from: Int, to: Int): ByteArray? = when {
        to > from -> bytesOf(0x5B, 0x02, 0xF1, 0x02, 0x5D)
        to < from -> bytesOf(0x5B, 0x02, 0xF1, 0x03, 0x5D)
        else -> null
    }

    fun parseLevel(d: ByteArray): Int? =
        if (d.size == 5 && d.u(0) == 0x5B && d.u(1) == 0x02 && d.u(2) == 0x13 && d.u(3) > 0) d.u(3) else null

    /** ≥ 20 bytes, byte 1 = 13, BE: cadence (10), speed ÷100 mph (11-12), power (13-14). */
    fun parse(d: ByteArray): BikeReading? {
        if (d.size < 20 || d.u(1) != 0x13) return null
        val cadence = d.u(10)
        return BikeReading(cadence, if (cadence == 0) 0 else d.u16be(13), d.u16be(11) / 100.0 * 1.60934)
    }
}

/** Toorx / iConsole+ / TRX AppGate consoles. docs/protocols/toorx.md. */
object Toorx {
    data class Variant(
        val name: String,
        val id: ByteArray,
        val resistanceID: Int = 0x01,
        val lengths: Set<Int> = setOf(21),
        val speedFromCadence: Boolean = false,
        val initSequence: List<ByteArray>,
        /** iConsole+ treadmill (QZ `trxappgateusbtreadmill`, I-RUNNING type): 19-byte answers with speed and hill. */
        val treadmill: Boolean = false,
    )

    /** iConsole+ treadmill console, from QZ `trxappgateusbtreadmill`. Read-only: QZ doesn't set speed on these either,
     *  and we never start the belt (iOS `ToorxDriver.iConsoleTreadmill`). */
    val iConsoleTreadmill = Variant("iConsole Laufband", bytesOf(0x01, 0xD3), lengths = setOf(19), treadmill = true, initSequence = listOf(
        bytesOf(0xF0, 0xA0, 0x01, 0x01, 0x92), bytesOf(0xF0, 0xA5, 0x01, 0xD3, 0x04, 0x6D), bytesOf(0xF0, 0xA0, 0x01, 0xD3, 0x64),
        bytesOf(0xF0, 0xA1, 0x01, 0xD3, 0x65), bytesOf(0xF0, 0xA0, 0x01, 0xD3, 0x64), bytesOf(0xF0, 0xA1, 0x01, 0xD3, 0x65),
        bytesOf(0xF0, 0xA0, 0x01, 0xD3, 0x64), bytesOf(0xF0, 0xA0, 0x01, 0xD3, 0x64),
        bytesOf(0xF0, 0xA3, 0x01, 0xD3, 0x01, 0x15, 0x01, 0x02, 0x51, 0x01, 0x51, 0x23),
        bytesOf(0xF0, 0xA4, 0x01, 0xD3) + ones(11) + bytesOf(0x73), bytesOf(0xF0, 0xAF, 0x01, 0xD3, 0x02, 0x75)))

    fun isIConsolePlus(name: String) = name.uppercase().let { it.startsWith("I-CONSOLE+") || it.startsWith("ICONSOLE+") }

    fun variant(name: String): Variant? {
        val n = name.uppercase()
        val digits = n.count { it.isDigit() }
        if ((n.length == 5 && n.startsWith("TC") && n.drop(2).all { it.isDigit() }) || n.contains("RI009R")) {
            return Variant("Standard", bytesOf(0x23, 0xD3), initSequence = listOf(
                bytesOf(0xF0, 0xA0, 0x01, 0x01, 0x92), bytesOf(0xF0, 0xA5, 0x23, 0xD3, 0x04, 0x8F), bytesOf(0xF0, 0xA0, 0x23, 0xD3, 0x86),
                bytesOf(0xF0, 0xA1, 0x23, 0xD3, 0x87), bytesOf(0xF0, 0xA3, 0x23, 0xD3, 0x01, 0x15, 0x01, 0x02, 0x51, 0x01, 0x51, 0x45),
                bytesOf(0xF0, 0xA4, 0x23, 0xD3) + ones(11) + bytesOf(0x95), bytesOf(0xF0, 0xAF, 0x23, 0xD3, 0x02, 0x97)))
        }
        if (n.startsWith("TUN ")) {
            return Variant("Tunturi", bytesOf(0x03, 0x01), lengths = setOf(20, 21), speedFromCadence = true, initSequence = listOf(
                bytesOf(0xF0, 0xA0, 0x01, 0x01, 0x92), bytesOf(0xF0, 0xA0, 0x03, 0x01, 0x94), bytesOf(0xF0, 0xA1, 0x03, 0x01, 0x95),
                bytesOf(0xF0, 0xA3, 0x03, 0x01, 0x01, 0x98), bytesOf(0xF0, 0xA5, 0x03, 0x01, 0x02, 0x9B),
                bytesOf(0xF0, 0xA2, 0x03, 0x01, 0x96), bytesOf(0xF0, 0xA2, 0x03, 0x01, 0x96), bytesOf(0xF0, 0xA2, 0x03, 0x01, 0x96),
                bytesOf(0xF0, 0xA6, 0x03, 0x01, 0x06, 0xA0), bytesOf(0xF0, 0xA2, 0x03, 0x01, 0x96), bytesOf(0xF0, 0xA6, 0x03, 0x01, 0x09, 0xA3)))
        }
        if (n.startsWith("FITHIWAY") || n.startsWith("FIT HI WAY")) {
            return Variant("Fithiway", bytesOf(0x01, 0x01), initSequence = listOf(
                bytesOf(0xF0, 0xA0, 0x01, 0x01, 0x92), bytesOf(0xF0, 0xA0, 0x01, 0x01, 0x92),
                bytesOf(0xF0, 0xA0, 0x02, 0x01, 0x93), bytesOf(0xF0, 0xA0, 0x01, 0x01, 0x92), bytesOf(0xF0, 0xA0, 0x02, 0x01, 0x93),
                bytesOf(0xF0, 0xA0, 0x01, 0x01, 0x92), bytesOf(0xF0, 0xA0, 0x02, 0x01, 0x93), bytesOf(0xF0, 0xA0, 0x01, 0x01, 0x92),
                bytesOf(0xF0, 0xA3, 0x01, 0x01, 0x01, 0x96), bytesOf(0xF0, 0xA4, 0x01, 0x01) + ones(10) + bytesOf(0xA0),
                bytesOf(0xF0, 0xA4, 0x01, 0x01) + ones(10) + bytesOf(0xA0), bytesOf(0xF0, 0xA5, 0x01, 0x01, 0x02, 0x99)))
        }
        if (n.startsWith("BIKZU_")) {
            return Variant("Bikzu", bytesOf(0x54, 0x31), initSequence = listOf(
                bytesOf(0xF0, 0xA0, 0x54, 0x31, 0x15), bytesOf(0xF0, 0xA0, 0x54, 0x31, 0x15), bytesOf(0xF0, 0xA0, 0x54, 0x31, 0x15),
                bytesOf(0xF0, 0xA3, 0x54, 0x31, 0x01, 0x19), bytesOf(0xF0, 0xA4, 0x54, 0x31) + ones(10) + bytesOf(0x23),
                bytesOf(0xF0, 0xA5, 0x54, 0x31, 0x02, 0x1C)))
        }
        // I-CONSOLE+ / ICONSOLE+ (Taurus Z9 Pro, 11.12.2026 reports): QZ needs a user option; iConsole ID 01 01 is its default.
        if (n.startsWith("PASYOU-") || n.startsWith("IBIKING+") || n.startsWith("I-CONSOLE+") || n.startsWith("ICONSOLE+")) {
            return Variant("iConsole", bytesOf(0x01, 0x01), lengths = if (n.startsWith("PASYOU-")) setOf(19) else setOf(21), initSequence = listOf(
                bytesOf(0xF0, 0xA0, 0x01, 0x01, 0x92), bytesOf(0xF0, 0xA1, 0x01, 0x01, 0x93), bytesOf(0xF0, 0xA3, 0x01, 0x01, 0x01, 0x96),
                bytesOf(0xF0, 0xA5, 0x01, 0x01, 0x02, 0x99), bytesOf(0xF0, 0xA6, 0x01, 0x01, 0x06, 0x9E)))
        }
        if (n.startsWith("VIRTUFIT") || (n.startsWith("VIFHTR") && !n.startsWith("VIFHTR2.1"))) {
            return Variant("VirtuFit", bytesOf(0x1E, 0x01), resistanceID = 0x1E, initSequence = listOf(
                bytesOf(0xF0, 0xA0, 0x01, 0x01, 0x92), bytesOf(0xF0, 0xA0, 0x1E, 0x01, 0xAF), bytesOf(0xF0, 0xA1, 0x1E, 0x01, 0xB0),
                bytesOf(0xF0, 0xA0, 0x1E, 0x01, 0xAF), bytesOf(0xF0, 0xA1, 0x1E, 0x01, 0xB0), bytesOf(0xF0, 0xA0, 0x1E, 0x01, 0xAF),
                bytesOf(0xF0, 0xA3, 0x1E, 0x01, 0x01, 0xB3), bytesOf(0xF0, 0xA4, 0x1E, 0x01) + ones(10) + bytesOf(0xBD),
                bytesOf(0xF0, 0xA5, 0x1E, 0x01, 0x02, 0xB6)))
        }
        if (n.startsWith("ADIDAS") && digits >= 4) {
            return Variant("Adidas", bytesOf(0x5B, 0x01), resistanceID = 0x5B, initSequence = listOf(
                bytesOf(0xF0, 0xA0, 0x01, 0x01, 0x92), bytesOf(0xF0, 0xA0, 0x5B, 0x01, 0xEC), bytesOf(0xF0, 0xA1, 0x5B, 0x01, 0xED),
                bytesOf(0xF0, 0xA3, 0x5B, 0x01, 0x01, 0xF0), bytesOf(0xF0, 0xA5, 0x5B, 0x01, 0x02, 0xF3)))
        }
        return null
    }

    fun pollCommand(v: Variant): ByteArray = (bytesOf(0xF0, 0xA2) + v.id).withSum8()

    // Official iConsole+ app flow (iOS `ToorxDriver` original flow): hello, then the console's own IDs on every command.
    /** Hello: `F0 A0 <client> <meter> <sum>`. */
    fun helloCommand(ids: ByteArray): ByteArray = (bytesOf(0xF0, 0xA0) + ids).withSum8()
    /** The console's answer `F0 B0 <client> <meter> <sum>` (or `F0 B7 …` with one more byte) → its IDs. */
    fun helloAnswerIds(d: ByteArray): ByteArray? {
        if (d.size < 5 || d.u(0) != 0xF0 || (d.u(1) != 0xB0 && d.u(1) != 0xB7)) return null
        val n = if (d.u(1) == 0xB0) 4 else 5
        if (d.size <= n || (0 until n).sumOf { d.u(it) } and 0xFF != d.u(n)) return null
        return bytesOf(d.u(2), d.u(3))
    }
    /** Max level, mode, start – one at a time, no level. */
    fun originalSetup(ids: ByteArray): List<ByteArray> = listOf((bytesOf(0xF0, 0xA1) + ids).withSum8(),
        (bytesOf(0xF0, 0xA3) + ids + bytesOf(0x01)).withSum8(), (bytesOf(0xF0, 0xA5) + ids + bytesOf(0x02)).withSum8())
    fun originalLevelCommand(level: Int, ids: ByteArray): ByteArray = (bytesOf(0xF0, 0xA6) + ids + bytesOf(level.coerceIn(1, 32) + 1)).withSum8()
    /** The official app keeps client/meter ID 0 for bikes and sends every byte after the command as value + 1. */
    val commandIds: ByteArray get() = bytesOf(0x01, 0x01)
    /** Target watts, the console sets its level itself: watts × 10 as base-100 digits, each + 1. */
    fun originalWattCommand(watts: Int, ids: ByteArray): ByteArray {
        val tenths = watts.coerceIn(0, 999) * 10
        return (bytesOf(0xF0, 0xA8) + ids + bytesOf(tenths / 100 + 1, tenths % 100 + 1)).withSum8()
    }

    /** `F0 A6 <id1> 01 <level+1> <sum>`, level 1...32. */
    fun resistanceCommand(level: Int, v: Variant): ByteArray = bytesOf(0xF0, 0xA6, v.resistanceID, 0x01, level.coerceIn(1, 32) + 1).withSum8()

    /** Answer to A2. Every value byte carries value + 1; two bytes are base-100 digits. */
    fun parse(d: ByteArray, v: Variant): BikeReading? {
        fun x(i: Int) = max(d.u(i) - 1, 0)
        // Treadmill answer: also taken from a console we took for a bike (iConsole+ names are both).
        if (d.size == 19 && (v.treadmill || (v.name == "iConsole" && v.lengths == setOf(21)))) {
            val speed = (x(12) * 100 + x(13)) / 10.0
            return BikeReading(TreadmillModel.cadence(speed), null, speed, null, (x(6) * 100 + x(7)) / 100.0, Equipment.treadmill,
                inclinePercent = x(14).toDouble())
        }
        if (d.size !in v.lengths) return null
        val cadence = x(8) * 100 + x(9)
        return BikeReading(cadence,
            if (cadence == 0) 0 else ((x(16) * 100 + x(17)) / 10.0).roundedInt(),
            if (v.speedFromCadence) 0.374074 * cadence else (x(6) * 100 + x(7)) / 10.0,
            BikeLevels.app(max(x(18), 1), 1, 32))
    }
}

/** Sportsplus / Carefitness. docs/protocols/sportsplus.md. */
object Sportsplus {
    const val MAX_LEVEL = 24
    enum class Variant { cardiofit, ht, care }

    fun variant(name: String): Variant? {
        val n = name.uppercase()
        return when {
            n.startsWith("CARDIOFIT") -> Variant.cardiofit
            n.length == 10 && n.startsWith("HT") && n.drop(2).all { it.isDigit() } -> Variant.ht
            n.length == 11 && n.startsWith("CARE") && n.drop(4).all { it.isDigit() } -> Variant.care // CARE9040177; not "Flower care" (Xiaomi plant sensor)
            else -> null
        }
    }

    /** Care writes on FFF2, the others on FFF1; notify FFF1-3. Care has no power meter. */
    fun initSequence(v: Variant): List<ByteArray> =
        if (v == Variant.care) List(6) { bytesOf(0x40, 0x00, 0x9A, 0x56, 0x30) } else listOf(bytesOf(0x40, 0x00, 0x16, 0x0A, 0x60))

    /** The 200 ms poll carries the wanted level (0...24). */
    fun pollCommand(level: Int): ByteArray = bytesOf(0x20, 0x01, level.coerceIn(0, MAX_LEVEL), 0x00).withSum8()

    class State {
        var cadence = 0
        var speedKmh = 0.0
        var watts = 0
        // For a console that says speed 0 while riding, see `stuckSpeed`.
        internal var movingCadence = 60
        internal var movingSpeed: Double? = null
        internal var counters: Int? = null
        internal var counted = 0
        internal var quiet = 0
    }

    /**
     * "Cardiofit" (Sascha, 22.12.2026): speed stays 0 while watts and the counters (bytes 4-7) go on, so the app showed no
     * ride. Two counter changes at speed 0 with watts = riding: last known cadence, else 60. 40 packets (~15 s) without
     * a change = stopped. A normal stop (speed 0, counters still) stays 0 at once.
     */
    private fun stuckSpeed(d: ByteArray, s: State) {
        val now = d.u16be(4) * 65536 + d.u16be(6)
        if (s.speedKmh > 0) {
            s.movingCadence = s.cadence; s.movingSpeed = s.speedKmh
            s.counted = 0; s.quiet = 0
        } else {
            if (s.counters != null && s.counters != now) { s.counted++; s.quiet = 0 } else s.quiet++
            if (s.quiet >= 40) s.counted = 0
            if (s.counted >= 2 && s.watts > 0) {
                s.cadence = s.movingCadence
                s.speedKmh = s.movingSpeed ?: BikeLevels.speed(s.cadence)
            }
        }
        s.counters = now
    }

    /** 12-byte packets, byte 1 = type. Returns whether anything changed. */
    fun apply(d: ByteArray, v: Variant, s: State): Boolean {
        if (d.size != 12) return false
        when {
            v == Variant.cardiofit && d.u(1) == 0x20 -> {
                s.speedKmh = d.u16be(2) / 100.0
                // QZ derives cadence from speed on these consoles.
                s.cadence = if (s.speedKmh == 0.0) 0 else (s.speedKmh * 10 + 12).roundedInt()
                stuckSpeed(d, s)
            }
            v == Variant.cardiofit && d.u(1) == 0x30 -> s.watts = d.u16be(2)
            // "Cardiofit BLE" sending the HT layout (00/10), not QZ's 20/30 (17.12.2026): read it as HT.
            v != Variant.care && d.u(1) == 0x00 -> {
                s.speedKmh = (d.bcd(2) * 100 + d.bcd(3)) / 10.0
                s.cadence = if (d.u16be(2) == 0) 0 else d.u16be(2) / 10 + 12
            }
            v != Variant.care && d.u(1) == 0x10 -> s.watts = d.bcd(9) * 100 + d.bcd(10)
            v == Variant.care && d.u(1) == 0x30 -> {
                s.cadence = d.bcd(3)
                s.speedKmh = BikeLevels.speed(s.cadence)
            }
            else -> return false
        }
        return true
    }
}

/** Skandika Wiri / Morpheus / X-2000. docs/protocols/skandika.md. */
object Skandika {
    fun isX2000(name: String) = name.uppercase().startsWith("HT") && name.length == 11
    /** The 12-byte type byte tells the variant (00/10 standard, 20/30 X-2000): some 11-character Morpheus send standard. */
    fun variantIsX2000(d: ByteArray): Boolean? = if (d.size != 12) null else when (d.u(1)) {
        0x00, 0x10 -> false
        0x20, 0x30 -> true
        else -> null
    }
    fun initSequence(x2000: Boolean): List<ByteArray> =
        if (x2000) List(2) { bytesOf(0x40, 0x00, 0x9A, 0x38, 0x12) } else listOf(bytesOf(0x40, 0x00, 0x9A, 0x24, 0xFE))

    /** `20 01 <level 1...32> 00 <sum>`; every third 300 ms tick stays empty. */
    fun pollCommand(level: Int): ByteArray = bytesOf(0x20, 0x01, level.coerceIn(1, 32), 0x00).withSum8()

    class State {
        var cadence = 0
        var speedKmh = 0.0
        var watts = 0
        var level: Int? = null
    }

    fun apply(d: ByteArray, s: State, x2000: Boolean = false): Boolean = when (d.size) {
        if (x2000) 6 else 5 -> {
            if (d.u(2) < 33) s.level = max(d.u(2), 1)
            false
        }
        12 -> {
            val v = d.bcd(2) * 100 + d.bcd(3)
            if (d.u(1) == (if (x2000) 0x20 else 0x00)) s.speedKmh = v / 10.0
            if (d.u(1) == (if (x2000) 0x30 else 0x10)) s.cadence = v
            s.watts = d.bcd(9) * 100 + d.bcd(10)
            true
        }
        else -> false
    }
}

/** Ultrasport X-Bike. docs/protocols/ultrasport.md. */
object Ultrasport {
    val a = bytesOf(0xFF, 0xFD, 0x03, 0x00, 0xEC)
    val b = bytesOf(0xFF, 0xAA, 0xEC)
    val initSequence = listOf(a, b) + List(7) { a } + listOf(b)

    /** 18 bytes: power BE (5-6), cadence (10, unconfirmed). Poll: `a`. */
    fun parse(d: ByteArray): BikeReading? {
        if (d.size != 18) return null
        val cadence = d.u(10)
        return BikeReading(cadence, if (cadence == 0) 0 else d.u16be(5))
    }
}

/** Pafers. docs/protocols/pafers.md. */
object Pafers {
    const val MAX_LEVEL = 24
    val initSequence = listOf(bytesOf(0x55, 0xBB, 0x01, 0xFF), bytesOf(0x55, 0x0C, 0x01, 0xFF), bytesOf(0x55, 0x25, 0x01, 0xFF), bytesOf(0x55, 0x0A, 0x01, 0x01))
    val poll = bytesOf(0x55, 0x0D, 0x0A) + ff(10)
    fun resistanceCommand(level: Int) = bytesOf(0x55, 0x11, 0x01, level.coerceIn(1, MAX_LEVEL))

    /** 10 bytes: speed km/h (3), level (5), cadence (7), power BE (8-9). */
    fun parse(d: ByteArray): BikeReading? {
        if (d.size != 10) return null
        val cadence = d.u(7)
        return BikeReading(cadence, if (cadence == 0) 0 else d.u16be(8), d.u(3).toDouble(), BikeLevels.app(max(d.u(5), 1), 1, MAX_LEVEL))
    }
}

/** Nautilus B616/B628/U626. docs/protocols/nautilus.md. 20-byte packets carry the level in byte 18 (1...25). */
object Nautilus {
    const val MAX_LEVEL = 25
    val initSequence = listOf(bytesOf(0x07, 0x01, 0xD3, 0x00, 0x1F, 0x05, 0x01))
    fun milesPerHour(name: String) = !name.uppercase().contains("B616")

    /** 14 bytes: cadence (1), speed LE ÷100 (3-4), power LE ÷100 (6-7). */
    fun parse(d: ByteArray, milesPerHour: Boolean): BikeReading? {
        if (d.size != 14) return null
        val cadence = d.u(1)
        return BikeReading(cadence, if (cadence == 0) 0 else (d.u16le(6) / 100.0).roundedInt(),
            d.u16le(3) / 100.0 * (if (milesPerHour) 1.60934 else 1.0))
    }
}

/** Flywheel / ICG (Nordic UART). docs/protocols/flywheel.md. */
object Flywheel {
    const val MAX_LEVEL = 15
    val initSequence = listOf(bytesOf(0xF5, 0x20, 0x20, 0x40, 0xF6))

    class Frame(val id: Int, val data: ByteArray)

    /** `FF <L> <id> <data…> <cs> 55`, L = bytes from id to cs. Frames may span notifications. */
    fun extractFrames(buffer: Buffer): List<Frame> {
        val frames = mutableListOf<Frame>()
        while (true) {
            var b = buffer.bytes
            val start = b.indexOfFirst { it == 0xFF.toByte() }
            if (start < 0) { buffer.bytes = ByteArray(0); return frames }
            b = b.copyOfRange(start, b.size)
            buffer.bytes = b
            if (b.size < 2) return frames
            val l = b.u(1)
            if (l < 2) { buffer.bytes = b.copyOfRange(1, b.size); continue }
            if (b.size < l + 3) return frames
            if (b.u(l + 2) == 0x55) {
                frames += Frame(b.u(2), b.copyOfRange(3, l + 1))
                buffer.bytes = b.copyOfRange(l + 3, b.size)
            } else {
                buffer.bytes = b.copyOfRange(1, b.size)
            }
        }
    }

    fun frame(id: Int, data: ByteArray): ByteArray {
        val l = data.size + 2
        return bytesOf(0xFF, l, id) + data + bytesOf((bytesOf(l, id) + data).xor8, 0x55)
    }

    /** Live stream (id 0C): power BE (0-1), cadence (9), speed BE ÷10 (10-11), brake level (12). */
    fun parseLive(d: ByteArray): BikeReading? {
        if (d.size < 13) return null
        val cadence = d.u(9)
        return BikeReading(cadence, if (cadence == 0) 0 else d.u16be(0), d.u16be(10) / 10.0, BikeLevels.app(max(d.u(12), 1), 1, MAX_LEVEL))
    }
}

/** MCF (Nordic UART, 20-byte frames). docs/protocols/mcf.md. */
object Mcf {
    const val MAX_LEVEL = 14

    /** `F9 <cmd> <len> <data> <sum>`, padded with 00 to 20 bytes. */
    fun frame(cmd: Int, data: ByteArray): ByteArray {
        val body = (bytesOf(0xF9, cmd, data.size) + data).withSum8()
        return body + zeros(max(20 - body.size, 0))
    }

    val i1 get() = frame(0xD0, ByteArray(0))
    val i2 get() = frame(0xD1, bytesOf(0x01, 0, 0, 0, 0))
    val i3 get() = frame(0xD3, bytesOf(0x01, 0x00, 0x00, 0x34, 0x01, 0x00, 0x63, 0x00, 0xB7, 0x00, 0x00, 0x00, 0x00))
    val i4 get() = frame(0xD4, zeros(13) + bytesOf(0x1F, 0x0F))
    val i5 get() = frame(0xD5, zeros(13))
    /** Also the 300 ms poll. */
    val i6 get() = frame(0xD5, bytesOf(0x01) + zeros(12))
    val initSequence get() = listOf(i1, i2, i3, i1, i1, i4, i5, i6, i5)

    /** 20 bytes, type E5: power BE (9-10), speed BE ÷10 (11-12), level (13), cadence (15). */
    fun parse(d: ByteArray): BikeReading? {
        if (d.size != 20 || d.u(1) != 0xE5) return null
        val cadence = d.u(15)
        return BikeReading(cadence, if (cadence == 0) 0 else d.u16be(9), d.u16be(11) / 10.0, BikeLevels.app(max(d.u(13), 1), 1, MAX_LEVEL))
    }
}

/** Horizon GR7 (FTMS data or vendor FFF4; resistance as FTMS simulation with level as grade). docs/protocols/horizon-gr7.md. */
object HorizonGR7 {
    const val MAX_LEVEL = 12
    /** Only without FTMS (write channel FFF3), sent once. */
    val vendorInit = bytesOf(0x55, 0xAA, 0x00, 0x00, 0x02, 0x16, 0x00, 0x00, 0x00, 0x00, 0x0D, 0x0A)

    fun resistanceCommand(level: Int): ByteArray {
        val v = level.coerceIn(1, MAX_LEVEL) * 100
        return bytesOf(0x11, 0x00, 0x00, v and 0xFF, v shr 8, 0x00, 0x00)
    }

    /** 13 bytes: cadence (11), level (12). No power. */
    fun parseVendor(d: ByteArray): BikeReading? {
        if (d.size != 13) return null
        return BikeReading(cadence = d.u(11), level = BikeLevels.app(max(d.u(12), 1), 1, MAX_LEVEL))
    }

    /** The bike splits its data over two packets ("More Data"): keep the cadence of the other one, and a speed of 0
     *  while pedalling means "not measured" (estimate it). */
    fun fromFtms(d: IndoorBikeData, previousCadence: Int = 0): BikeReading {
        val cadence = d.cadence?.roundedInt() ?: previousCadence
        return BikeReading(
            cadence = cadence,
            watts = if ((d.power ?: 0) > 0) d.power else null,
            speedKmh = d.speedKmh?.takeIf { it > 0 || cadence == 0 },
            level = d.resistance?.let { BikeLevels.app(it.toInt(), 1, MAX_LEVEL) },
            distanceKm = d.distanceMeters?.let { it / 1000.0 },
        )
    }
}

/** Small read-only bikes that stream fixed packets. */
object Inspire {
    /** 8 bytes: cadence (3), level 1...40 (6). */
    fun parse(d: ByteArray): BikeReading? {
        if (d.size != 8) return null
        val cadence = d.u(3)
        return BikeReading(cadence, null, BikeLevels.speed(cadence), BikeLevels.app(max(d.u(6), 1), 1, 40))
    }
}

object Chrono {
    /** 19 bytes: speed LE ÷100 (6-7), cadence ÷2 (8), power LE (17-18). */
    fun parse(d: ByteArray): BikeReading? {
        if (d.size != 19) return null
        val cadence = d.u(8) / 2
        return BikeReading(cadence, if (cadence == 0) 0 else d.u16le(17), d.u16le(6) / 100.0)
    }
}

object Volava {
    val initSequence = listOf(
        bytesOf(0xAA, 0x0F, 0x8A, 0x03, 0x01, 0x05, 0x02, 0x09, 0x06, 0x20, 0x50, 0x30, 0x80, 0x20, 0x9D),
        bytesOf(0xAA, 0x06, 0x80, 0xE1, 0x00, 0x11),
    )

    /** ≥ 16 bytes, AA ?? 00 80: power BE (6-7), cadence (11), level (14). */
    fun parse(d: ByteArray): BikeReading? {
        if (d.size < 16 || d.u(0) != 0xAA || d.u(2) != 0x00 || d.u(3) != 0x80) return null
        val cadence = d.u(11)
        return BikeReading(cadence, if (cadence == 0) 0 else d.u16be(6), 0.38 * cadence, BikeLevels.app(max(d.u(14), 1), 1, 32))
    }
}

object Xcx {
    /** 20 or 23 bytes starting FA 05: speed LE ÷10 (6-7), cadence LE (13-14), power (17), level LE (18-19). */
    fun parse(d: ByteArray): BikeReading? {
        if ((d.size != 20 && d.size != 23) || d.u(0) != 0xFA || d.u(1) != 0x05) return null
        val cadence = d.u16le(13)
        return BikeReading(cadence, if (cadence == 0) 0 else d.u(17), d.u16le(6) / 10.0, BikeLevels.app(max(d.u16le(18), 1), 1, 32))
    }
}

object MePanel {
    val initSequence = listOf(bytesOf(0x1E, 0x11, 0x00, 0x11))

    class State {
        var cadence = 0
        var speedKmh = 0.0
        var watts = 0
    }

    /** Byte 0 = type, 1-2 = value BE: 1E speed ÷100, 2D cadence, 69 power ÷10. */
    fun apply(d: ByteArray, s: State): Boolean {
        if (d.size < 3) return false
        val v = d.u16be(1)
        when (d.u(0)) {
            0x1E -> s.speedKmh = v / 100.0
            0x2D -> s.cadence = v
            0x69 -> s.watts = (v / 10.0).roundedInt()
            else -> return false
        }
        return true
    }
}

object Apex {
    val keepAlive = bytesOf(0xAA, 0x55, 0xE0, 0x00, 0x00, 0x00, 0x00, 0xE0, 0xC3, 0x3C)
    val start = bytesOf(0xEB, 0x50, 0x51, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0xA2)

    /** Second 0 and 2: keep-alive; 4-6: start; then keep-alive every 5 s. */
    fun command(t: Int): ByteArray? = when (t) {
        0, 2 -> keepAlive
        in 4..6 -> start
        else -> if (t > 6 && t % 5 == 0) keepAlive else null
    }

    /** 10 bytes, byte 2 = 31: cadence ×2 (4), level inverted 33 − raw (5). */
    fun parse(d: ByteArray): BikeReading? {
        if (d.size != 10 || d.u(2) != 0x31) return null
        val cadence = d.u(4) * 2
        return BikeReading(cadence, null, BikeLevels.speed(cadence), BikeLevels.app((33 - d.u(5)).coerceIn(1, 32), 1, 32))
    }
}

// ---------------------------------------------------------------- CPS/CSC bikes with a vendor control channel

object Technogym {
    private val tail = bytesOf(0xE4, 0x02, 0x18, 0x01, 0x03, 0x19, 0x00)
    /** Level on QZ's 1...100 scale, sent as level / 3. */
    fun resistanceCommand(level100: Int) = bytesOf(0xF9, 0x01) + le16(level100 / 3) + tail
    fun powerCommand(watts: Int) = bytesOf(0xF8, 0x01) + le16(max(watts, 0)) + tail
}

object CycleOps {
    /** Level 0...100 → grade = level / 10 → watts = 100 + grade × 10. The brake needs ~3 s between targets. */
    fun watts(level100: Int) = 100 + level100
    fun ergCommand(watts: Int) = bytesOf(0x00, 0x10, 0x01) + le16(max(watts, 0)) + zeros(5)
}

object Bkool {
    fun initPages(fitnessBike: Boolean): List<ByteArray> {
        val p = mutableListOf(
            bytesOf(0x30, 0x25, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x00), bytesOf(0x32, 0x25, 0xFF, 0xFF, 0xFF, 0x1E, 0x7F, 0x00),
            bytesOf(0x33, 0x25, 0xFF, 0xFF, 0xFF, 0x20, 0x4E, 0x00), bytesOf(0x37, 0x4C, 0x1D, 0xFF, 0x80, 0x0C, 0x46, 0x21))
        if (fitnessBike) {
            p += listOf(bytesOf(0x37, 0xC8, 0x19, 0xFF, 0xE0, 0x0A, 0x46, 0x21), bytesOf(0x37, 0xC8, 0x19, 0xFF, 0xE0, 0x0A, 0x46, 0x21),
                bytesOf(0x32, 0x25, 0xFF, 0xFF, 0xFF, 0x25, 0x7F, 0x00))
        } else {
            p += bytesOf(0x37, 0xEE, 0x16, 0xFF, 0x80, 0x0C, 0x46, 0x21)
        }
        return p
    }

    /** Page 31: target power in ¼ W. */
    fun powerPage(watts: Int) = bytesOf(0x31, 0x25, 0xFF, 0xFF, 0xFF, 0xFF) + le16(max(watts, 0) * 4)
    /** Page 33: grade as (grade % + 200) × 100, rolling resistance A0. Level 0...100 is sent as grade level / 10. */
    fun gradePage(gradePercent: Double) = bytesOf(0x33, 0x25, 0xFF, 0xFF, 0xFF) + le16(((gradePercent + 200) * 100).roundedInt()) + bytesOf(0xA0)
    /** 5 bytes on F03EE006, raw LE16 at 2-3, cadence = raw / 36; ≥ 255 is noise. */
    fun vendorCadence(d: ByteArray): Int? {
        if (d.size != 5) return null
        val rpm = d.u16le(2) / 36
        return if (rpm < 255) rpm else null
    }
}

object KettlerC12 {
    val initSequence = listOf(
        bytesOf(0x00, 0x05, 0x01, 0, 0, 0, 0, 0, 0, 0, 0, 0), bytesOf(0x00, 0x00, 0x01, 0, 0, 0, 0, 0, 0, 0, 0x04, 0, 0),
        bytesOf(0x25, 0x00), bytesOf(0x25, 0x01), bytesOf(0x25, 0x02), bytesOf(0x25, 0x03), bytesOf(0x25, 0x04), bytesOf(0x25, 0x05, 0x02, 0x00),
        bytesOf(0x00, 0x00, 0x01, 0, 0, 0, 0, 0, 0, 0, 0x01, 0, 0x02), bytesOf(0x00, 0x00, 0x01, 0, 0, 0, 0, 0, 0, 0, 0x16, 0, 0))

    /** `81 <seq> 00 06 84 12 01 0C <W LE16>`, W 0...250; seq starts at 4 and counts up. */
    fun powerCommand(watts: Int, seq: Int) = bytesOf(0x81, seq, 0x00, 0x06, 0x84, 0x12, 0x01, 0x0C) + le16(min(max(watts, 0), 250))
}

object NpeCable {
    /** "BIKE 1", "BIKE 2" …: an NPE CABLE or a Life Fitness IC5/IC8 (ICG frames on the Nordic UART). */
    fun isIcgName(name: String) = name.length == 6 && name.uppercase().startsWith("BIKE")

    /** IC5 wake-up (QZ, from a capture): phone name "Unknown Device", then user data. The bike streams after it. */
    val ic5Init = listOf(
        bytesOf(0xFF, 0x10, 0x05, 0x55, 0x6E, 0x6B, 0x6E, 0x6F, 0x77, 0x6E, 0x20, 0x44, 0x65, 0x76, 0x69, 0x63, 0x65, 0x45, 0x55),
        bytesOf(0xFF, 0x0C, 0x02, 0x00, 0x2A, 0x5B, 0x02, 0x00, 0xE2, 0xB8, 0x01, 0x4A, 0x4A, 0x26, 0x55),
    )

    /** "BIKE n" devices: 20 bytes `FF 1F …` on the Nordic UART, level in byte 15. */
    fun level(fromUART: ByteArray): Int? {
        val d = fromUART
        if (d.size != 20 || d.u(0) != 0xFF || d.u(1) != 0x1F || d.u(15) <= 0) return null
        return BikeLevels.app(d.u(15), 1, 32)
    }
}
