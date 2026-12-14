// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import CoreBluetooth
import Foundation

/// SmartRow (NOHRD WaterRower and others): ASCII frames on 1236, single bytes written to 1235, "$" polls every 2 s.
/// V3 firmware hides the distance digits and asks for a KEYLOCK answer. From QZ `smartrowrower.cpp`
/// (Oscar Merlo's NOHRD, 13.12.2026). Beta, docs/protocols/rowers.md.
final class SmartRowDriver: SerialBikeDriver, BikeDriver {
    static let displayName = "SmartRow"
    static let isBeta = true
    override class var gatt: GATT {
        GATT(service: CBUUID(string: "1234"), write: [CBUUID(string: "1235")], notify: [CBUUID(string: "1236")])
    }
    override class var pollInterval: TimeInterval { 2 }

    static func matches(name: String, advertisedServices: [CBUUID]) -> Bool {
        let n = name.uppercased()
        return n.hasPrefix("SMARTROW") && !n.hasPrefix("SMARTROWER")
    }

    let capabilities = BikeCapabilities(measuresPower: true, canSetResistance: false)
    var equipment: Equipment { .rower }
    private var parser = SmartRow()
    private var askedChallenge = false

    // The console takes one byte per write.
    override var initSequence: [[UInt8]] { [0x24, 0x0D, 0x56, 0x40, 0x0D].map { [$0] } }
    override func poll() -> [UInt8]? { [0x24] }

    override func received(_ data: Data) {
        let text = String(decoding: data, as: UTF8.self)
        if text.contains("V3.") {
            parser.v3 = true
            if !askedChallenge { askedChallenge = true; send([0x23]) }
        } else if text.contains("KEYLOCK") {
            parser.v3 = true
            SmartRow.keylockAnswer(text).forEach { send([$0]) }
        }
        if let r = parser.read([UInt8](data)) { events.reading(r) }
    }
}

/// SmartRow frames (pure, unit-tested). 17 ASCII bytes: type letter, distance in m (5 digits), then the value.
struct SmartRow {
    var v3 = false
    private var watts = 0, strokeRate = 0.0, strokes: Int?, speedKmh = 0.0

    mutating func read(_ raw: [UInt8]) -> BikeReading? {
        guard raw.count == 17, "abcdefxyz".utf8.contains(raw[0]) else { return nil }
        var p = raw
        let type = Character(UnicodeScalar(raw[0]))
        if v3 { for i in 1...5 { p[i] = (p[i] & 0x0F) | 0x30 } }
        switch type {
        case "c": watts = Self.number(p, 6, 3)
        case "d": strokeRate = Double(Self.number(p, 6, 3)) / 10; strokes = Self.number(p, 9, 4)
        case "e":
            let pace = Self.number(p, 6, 1) * 60 + Self.number(p, 7, 2)   // seconds per 500 m
            speedKmh = pace > 0 ? 1800 / Double(pace) : 0
        default: break
        }
        let rate = Int(strokeRate.rounded())
        return BikeReading(cadence: rate, watts: rate == 0 ? 0 : watts, speedKmh: speedKmh, level: nil,
                           distanceKm: Double(Self.number(p, 1, 5)) / 1000, equipment: .rower, strokes: strokes)
    }

    /// C `atoi` on a slice: leading spaces, then digits.
    static func number(_ b: [UInt8], _ from: Int, _ count: Int) -> Int {
        let s = String(decoding: b[from..<min(from + count, b.count)], as: UTF8.self).drop { $0 == " " }
        return Int(s.prefix { $0.isASCII && $0.isNumber }) ?? 0
    }

    /// Answer to "KEYLOCK=xxxxSSSSCC" (seed SSSS, checksum CC): CR, 4 hex digits of seed × 17923 / 256, CR.
    /// A wrong checksum gets "#" (ask again), like QZ.
    static func keylockAnswer(_ text: String) -> [UInt8] {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let r = t.range(of: "KEYLOCK=") else { return [0x23] }
        let c = Array(t[r.lowerBound...].utf8)
        guard c.count >= 16 else { return [0x23] }
        let sum = c[0..<14].reduce(0) { $0 + Int($1) }
        let check = String(format: "%04X", sum).suffix(2)
        guard check == String(decoding: c[14..<16], as: UTF8.self).uppercased(),
              let seed = Int(String(decoding: c[10..<14], as: UTF8.self), radix: 16) else { return [0x23] }
        let answer = String(format: "%06x", seed * 17923 / 256).suffix(4)
        return [0x0D] + Array(answer.utf8) + [0x0D]
    }
}
