// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.
package com.louisklinke.upcycle.core

import kotlin.math.abs
import kotlin.math.truncate

/** Byte helpers that match the Swift app (`SerialBikeDriver.swift`). Bytes are read unsigned. */
fun bytesOf(vararg v: Int): ByteArray = ByteArray(v.size) { v[it].toByte() }
fun ByteArray.u(i: Int): Int = this[i].toInt() and 0xFF
fun ByteArray.u16be(i: Int): Int = u(i) shl 8 or u(i + 1)
fun ByteArray.u16le(i: Int): Int = u(i) or (u(i + 1) shl 8)
fun ByteArray.s16le(i: Int): Int = u16le(i).toShort().toInt()
fun ByteArray.u32le(i: Int): Long = u16le(i).toLong() or (u16le(i + 2).toLong() shl 16)
/** Packed BCD byte: 0x45 → 45. */
fun ByteArray.bcd(i: Int): Int = (u(i) shr 4) * 10 + (u(i) and 0x0F)
fun ByteArray.startsWith(prefix: ByteArray): Boolean =
    size >= prefix.size && prefix.indices.all { this[it] == prefix[it] }

/** Sum of all bytes mod 256 (Domyos, Echelon, Sportstech). */
val ByteArray.sum8: Int get() = fold(0) { a, b -> (a + (b.toInt() and 0xFF)) and 0xFF }
/** The frame with its sum checksum appended. */
fun ByteArray.withSum8(): ByteArray = this + sum8.toByte()
/** XOR of all bytes (FitShow). */
val ByteArray.xor8: Int get() = fold(0) { a, b -> a xor (b.toInt() and 0xFF) }

fun le16(v: Int): ByteArray = bytesOf(v, v shr 8)
fun le(v: Long, n: Int): ByteArray = ByteArray(n) { (v shr (8 * it)).toByte() }

fun ByteArray.toHex(): String = joinToString("") { (it.toInt() and 0xFF).toString(16).padStart(2, '0') }
fun String.hexToBytes(): ByteArray = ByteArray(length / 2) { substring(2 * it, 2 * it + 2).toInt(16).toByte() }

/** Swift's `.rounded()`: half away from zero (Kotlin's `round` is half-even). */
fun swiftRound(x: Double): Double {
    val t = truncate(x)
    return if (abs(x - t) >= 0.5) t + (if (x < 0) -1 else 1) else t
}
fun Double.roundedInt(): Int = swiftRound(this).toInt()

fun String.hasAnyPrefix(vararg prefixes: String): Boolean = uppercase().let { n -> prefixes.any { n.startsWith(it) } }

/** `String(format: "%.<digits>f")`: exact binary value, ties to even (like C printf). */
expect fun formatFixed(x: Double, digits: Int): String
