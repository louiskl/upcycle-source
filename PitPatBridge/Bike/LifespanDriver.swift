// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import CoreBluetooth
import Foundation

/// Lifespan bike: question/answer polling, one value per answer, read-only.
/// "LIFESPAN" is also used by Lifespan walking pads; QZ asks the user. We assume a bike,
/// since this is a bike app.
/// Spec: docs/protocols/lifespan.md.
final class LifespanDriver: SerialBikeDriver, BikeDriver {
    static let displayName = "Lifespan"
    static let isBeta = true

    override class var gatt: GATT {
        GATT(service: CBUUID(string: "FFF0"), write: [CBUUID(string: "FFF2")], notify: [CBUUID(string: "FFF1")])
    }
    override class var pollInterval: TimeInterval { 0.5 }

    static func matches(name: String, advertisedServices: [CBUUID]) -> Bool {
        name.uppercased().hasPrefix("LIFESPAN")
    }

    // The power value is the bike's own (formula unconfirmed, see spec).
    let capabilities = BikeCapabilities(measuresPower: true, canSetResistance: false, canSetTargetPower: false)

    /// Asked in this order, one every 500 ms.
    static let queries: [UInt8] = [0x91, 0x81, 0x8A, 0x86, 0x87, 0x85, 0x89, 0x82, 0x84]

    private var next = 0
    /// One answer per question: a second notification without a new question is ignored.
    private var awaitingAnswer = false
    private var state = State()

    override var initSequence: [[UInt8]] { [[0x02, 0x00, 0x00, 0x00, 0x00]] }

    override func poll() -> [UInt8]? {
        defer { next = (next + 1) % Self.queries.count }
        awaitingAnswer = true
        return [0xA1, Self.queries[next], 0x00, 0x00, 0x00]
    }

    override func received(_ data: Data) {
        // Answers carry no type: they belong to the last question asked.
        guard awaitingAnswer, let q = lastCommand, q.count == 5, q[0] == 0xA1 else { return }
        awaitingAnswer = false
        if let r = Self.apply(data, query: q[1], to: &state) { events.reading(r) }
    }

    // MARK: - Protocol (pure)

    struct State: Equatable {
        var level = 0
        var cadence = 0
        var speedKmh = 0.0
        var distanceKm: Double?
        var rawPower = 0
    }

    /// Updates the state from one answer; returns a reading after cadence and power answers.
    static func apply(_ data: Data, query: UInt8, to s: inout State) -> BikeReading? {
        // Status needs ≥ 3 bytes, everything else ≥ 4.
        guard data.count >= (query == 0x91 ? 3 : 4) else { return nil }
        // If the answer mirrors a question, it must be this one.
        if data[data.startIndex] == 0xA1, data[data.startIndex + 1] != query { return nil }
        switch query {
        case 0x91: s.level = data.byte(2)
        case 0x8A: s.cadence = data.byte(3)
        case 0x85: s.distanceKm = Double(data.u16be(2)) / 10
        case 0x82: s.speedKmh = Double(data.byte(2)) + Double(data.byte(3)) / 100
        case 0x84: s.rawPower = data.u16be(2)
        default: return nil
        }
        guard query == 0x8A || query == 0x84 else { return nil }
        return BikeReading(cadence: s.cadence,
                           watts: watts(raw: s.rawPower, level: s.level, cadence: s.cadence),
                           speedKmh: s.speedKmh,
                           level: s.level > 0 ? BikeLevels.app(s.level, lo: 1, hi: Int(BikeManager.maxResistance)) : nil,
                           distanceKm: s.distanceKm)
    }

    /// QZ's bike-mode formula: raw × level × rpm / 60 when all are > 0, else raw.
    static func watts(raw: Int, level: Int, cadence: Int) -> Int {
        guard cadence > 0 else { return 0 }
        guard raw > 0, level > 0 else { return raw }
        return Int((Double(raw * level) * Double(cadence) / 60).rounded())
    }
}
