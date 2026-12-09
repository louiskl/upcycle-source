// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import Foundation
import UpcycleCore

// Bridge to the shared Kotlin core (core/). Drivers move over one by one; the shared vectors in
// core/testdata (VectorTests) prove each one behaves exactly as before.

extension Data {
    var kotlin: KotlinByteArray {
        let a = KotlinByteArray(size: Int32(count))
        for (i, b) in enumerated() { a.set(index: Int32(i), value: Int8(bitPattern: b)) }
        return a
    }
}

extension BikeReading {
    init?(_ r: UpcycleCore.BikeReading?) {
        guard let r else { return nil }
        self.init(cadence: Int(r.cadence), watts: r.watts.map { Int($0.int32Value) }, speedKmh: r.speedKmh?.doubleValue,
                  level: r.level.map { UInt8(clamping: $0.int32Value) }, distanceKm: r.distanceKm?.doubleValue,
                  equipment: Equipment(rawValue: r.equipment.name) ?? .bike, inclinePercent: r.inclinePercent?.doubleValue,
                  strokes: r.strokes.map { Int($0.int32Value) })
    }
}

extension KotlinByteArray {
    var data: Data { Data((0..<Int(size)).map { UInt8(bitPattern: get(index: Int32($0))) }) }
    var bytes: [UInt8] { [UInt8](data) }
}
