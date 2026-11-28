// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import CoreBluetooth
import Foundation

/// Keep Bike C1 / CC, two protocol generations. Both inits go out back to back; we poll in the
/// old format until the first valid new-style frame (`A5 A5`, length + CRC ok) arrives.
/// Real power in both; resistance only in the new generation.
/// Spec: docs/protocols/keep.md.
final class KeepDriver: SerialBikeDriver, BikeDriver {
    static let displayName = "Keep"
    static let isBeta = true

    override class var gatt: GATT {
        GATT(service: CBUUID(string: "00FF"), write: [CBUUID(string: "FF02")], notify: [CBUUID(string: "FF01")])
    }

    static let maxLevel = 36

    static func matches(name: String, advertisedServices: [CBUUID]) -> Bool {
        let n = name.uppercased()
        return n.hasPrefix("KEEP_BIKE_") || n.hasPrefix("KEEP_CC_")
    }

    /// The old generation only knows "one step up/down" buttons, so no resistance control.
    private(set) var capabilities = BikeCapabilities(measuresPower: true, canSetResistance: false, canSetTargetPower: false)

    private var newProtocol = false
    private var buffer = Data()
    private var seq: UInt16 = 0x00A0
    private let session = UInt32(truncatingIfNeeded: Int64(Date().timeIntervalSince1970 * 1000))
    private var sentLevel: UInt8?
    private var reportedLevel: UInt8?

    override var initSequence: [[UInt8]] {
        Self.oldInit + [Self.deviceIDPayload, Self.authPayload, Self.modePayload, Self.statusPayload].map(nextFrame)
    }

    override func poll() -> [UInt8]? {
        newProtocol ? nextFrame(Self.metricsQuery) : [0x01, 0x53, 0x23, 0x00, 0x00]
    }

    override func tick(targetLevel: UInt8) {
        if newProtocol, sentLevel != targetLevel { setLevel(targetLevel) }
    }

    override func setLevel(_ level: UInt8) {
        guard newProtocol else { return }
        sentLevel = level
        send(nextFrame(Self.resistancePayload(BikeLevels.device(level, lo: 1, hi: Self.maxLevel))))
    }

    override func received(_ data: Data) {
        if !newProtocol, buffer.isEmpty, !data.starts(with: [0xA5, 0xA5]) {
            if let r = Self.parseOld(data) { events.reading(r) }
            return
        }
        buffer.append(data)
        let bodies = Self.extractFrames(&buffer)
        if !newProtocol, !bodies.isEmpty {
            newProtocol = true
            capabilities.canSetResistance = true
            events.log("Keep: neue Protokollgeneration")
        }
        for body in bodies {
            switch Self.parseNew(body: body) {
            case .metrics(let r):
                var r = r
                r.level = r.level ?? reportedLevel
                events.reading(r)
            case .level(let l): reportedLevel = l
            case nil: break
            }
        }
    }

    private func nextFrame(_ payload: [UInt8]) -> [UInt8] {
        defer { seq &+= 0x0100 }
        return Self.frame(payload: payload, seq: seq, session: session)
    }

    // MARK: - Old generation (pure)

    static let oldInit: [[UInt8]] = [
        [0x01, 0x4B, 0xF6, 0x00, 0x2E, 0x35, 0x36, 0x64, 0x61, 0x34, 0x32, 0x61, 0x64, 0x64, 0x30, 0x36, 0x63, 0x39, 0x39, 0x38],
        [0x01, 0x45, 0x01, 0x35, 0x31, 0x30, 0x39, 0x35, 0x31, 0x39, 0x34, 0x64, 0x00, 0x36, 0x62, 0x33, 0x21, 0xC8],
        [0x01, 0x45, 0x02, 0x63, 0x38, 0x66, 0x65, 0x63, 0x65, 0x35, 0x37, 0x36, 0x38, 0x63, 0x66, 0x33, 0x33, 0x30],
        [0x01, 0x50, 0x03, 0x34],
        [0x01, 0x53, 0x21, 0x00, 0x00],
        [0x04, 0x53, 0x22, 0x00, 0x00, 0x80], [0x04, 0x53, 0x22, 0x00, 0x00, 0x80], [0x04, 0x53, 0x22, 0x00, 0x00, 0x80],
        [0x01, 0x53, 0x2A, 0x00, 0x00],
    ]

    /// 20 bytes: level (14), cadence (16), power BE (17-18).
    static func parseOld(_ data: Data) -> BikeReading? {
        guard data.count == 20 else { return nil }
        let cadence = data.byte(16)
        return BikeReading(cadence: cadence,
                           watts: cadence == 0 ? 0 : data.u16be(17),
                           speedKmh: nil,
                           level: BikeLevels.app(data.byte(14), lo: 1, hi: maxLevel),
                           distanceKm: nil)
    }

    // MARK: - New generation (pure)

    static let metricsQuery: [UInt8] = [0x01, 0xB5, 0x31, 0x30, 0x36, 0x2F, 0x37]
    /// "1/1" + fixed device id "a4c6d24855fb907c" + 00 (from a capture, same for every bike).
    static let deviceIDPayload: [UInt8] = [0x01, 0xB3, 0x31, 0x2F, 0x31, 0xFF] + Array("a4c6d24855fb907c".utf8) + [0x00]
    /// "106/3" + protobuf field 1 (24 chars) + field 2 (16 chars), fixed values from a capture.
    static let authPayload: [UInt8] = [0x04, 0x61, 0x00, 0x55, 0x31, 0x30, 0x36, 0x2F, 0x33, 0xFF, 0x0A, 0x18]
        + Array("59f952c21cf3d1090d6a87c3".utf8) + [0x12, 0x10] + Array("fd2e501e6e5dd620".utf8)
    static let modePayload: [UInt8] = [0x04, 0x61, 0x00, 0x55, 0x31, 0x30, 0x36, 0x2F, 0x36]
    static let statusPayload: [UInt8] = [0x04, 0x61, 0x00, 0x55, 0x31, 0x30, 0x36, 0x2F, 0x34]

    static func resistancePayload(_ level: Int) -> [UInt8] {
        metricsQuery + [0xFF, 0x20] + varint(UInt64(min(max(level, 1), maxLevel) * 1000))
    }

    /// `A5 A5 | seq LE16 | len LE16 | body | CRC-16/CCITT (0x1021, init 0) LE16 over all before`.
    static func frame(payload: [UInt8], seq: UInt16, session: UInt32) -> [UInt8] {
        let type: UInt8 = payload.starts(with: [0x02, 0xB5, 0x31, 0x30, 0x36, 0x2F, 0x34]) ? 0x03 : 0x01
        let body: [UInt8] = [0x32, 0x16, 0xEF, 0x23, 0x55, type] + le(UInt64(session), 4) + [0x00, 0x00] + payload
        let head: [UInt8] = [0xA5, 0xA5] + le(UInt64(seq), 2) + le(UInt64(body.count), 2) + body
        return head + le(UInt64(crc16(head)), 2)
    }

    static func crc16(_ bytes: [UInt8]) -> UInt16 {
        var crc: UInt16 = 0
        for b in bytes {
            crc ^= UInt16(b) << 8
            for _ in 0..<8 { crc = crc & 0x8000 != 0 ? crc << 1 ^ 0x1021 : crc << 1 }
        }
        return crc
    }

    /// Cuts complete, CRC-valid frames off the front of `buffer` and returns their bodies.
    static func extractFrames(_ buffer: inout Data) -> [Data] {
        var bodies: [Data] = []
        while true {
            var b = [UInt8](buffer)
            // Drop anything before the next frame start.
            guard let start = (0..<max(b.count - 1, 0)).first(where: { b[$0] == 0xA5 && b[$0 + 1] == 0xA5 }) else {
                if b.count > 1 { buffer = Data(b.suffix(1)) }
                return bodies
            }
            b.removeFirst(start)
            buffer = Data(b)
            guard b.count >= 6 else { return bodies }
            let total = 6 + (Int(b[4]) | Int(b[5]) << 8) + 2
            guard b.count >= total else { return bodies }
            let frame = Array(b[0..<total])
            buffer = Data(b[total...])
            let crc = UInt16(frame[total - 2]) | UInt16(frame[total - 1]) << 8
            if crc == crc16(Array(frame[0..<total - 2])) { bodies.append(Data(frame[6..<total - 2])) }
        }
    }

    enum NewPacket: Equatable {
        case metrics(BikeReading)
        case level(UInt8)
    }

    /// Received body: `EF 23 32 16 55 …`, payload from body offset 12. Metrics bodies start
    /// `EF 23 32 16 55 45` and are ≥ 20 bytes; level bodies are ≥ 19 bytes.
    static func parseNew(body: Data) -> NewPacket? {
        let b = [UInt8](body)
        guard b.count >= 19, b.starts(with: [0xEF, 0x23, 0x32, 0x16, 0x55]) else { return nil }
        let p = Array(b[12...])
        let tail = Array(p.dropFirst())
        if b.count >= 20, b[5] == 0x45, p.starts(with: metricsQuery + [0xFF]) {
            guard let f = fields(Array(p[8...])), let stamp = f[1], stamp != 0 else { return nil }
            let cadence = Int(f[6] ?? 0)
            return .metrics(BikeReading(cadence: cadence,
                                        watts: cadence == 0 ? 0 : Int(f[7] ?? 0),
                                        speedKmh: nil,
                                        // Level 0 in the metrics means "not reported".
                                        level: f[5].flatMap { $0 == 0 ? nil : BikeLevels.app(Int($0), lo: 1, hi: maxLevel) },
                                        distanceKm: nil))
        }
        if [0x01, 0x02, 0x04].contains(p.first), tail.starts(with: [0xB5, 0x31, 0x30, 0x36, 0x2F, 0x34, 0xFF]) {
            return fields(Array(p[8...]))?[1].map { .level(BikeLevels.app(Int($0), lo: 1, hi: maxLevel)) }
        }
        return nil
    }

    /// Protobuf varint fields. Any wire type other than 0 makes the whole packet invalid (nil).
    static func fields(_ bytes: [UInt8]) -> [Int: UInt64]? {
        var out: [Int: UInt64] = [:]
        var i = 0
        func read() -> UInt64? {
            var v: UInt64 = 0, shift: UInt64 = 0
            while i < bytes.count, shift < 64 {
                let byte = bytes[i]; i += 1
                v |= UInt64(byte & 0x7F) << shift
                if byte & 0x80 == 0 { return v }
                shift += 7
            }
            return nil
        }
        while i < bytes.count {
            guard let key = read(), key & 7 == 0, let value = read() else { return nil }
            out[Int(key >> 3)] = value
        }
        return out
    }

    static func varint(_ value: UInt64) -> [UInt8] {
        var v = value, out: [UInt8] = []
        repeat {
            out.append(UInt8(v & 0x7F) | (v > 0x7F ? 0x80 : 0))
            v >>= 7
        } while v > 0
        return out
    }

    private static func le(_ v: UInt64, _ n: Int) -> [UInt8] { (0..<n).map { UInt8(truncatingIfNeeded: v >> (8 * $0)) } }
}
