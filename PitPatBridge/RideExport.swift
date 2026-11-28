// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import CoreTransferable
import Foundation
import UniformTypeIdentifiers

/// Ride files for Strava, Garmin Connect, TrainingPeaks & co: TCX (XML) and FIT (binary).
/// Indoor rides, so no GPS - time, heart rate, cadence, power, speed and distance only.
enum RideExport {
    enum Format: String { case tcx, fit }

    static func data(_ ride: Ride, _ format: Format) -> Data {
        format == .tcx ? Data(tcx(ride).utf8) : fit(ride)
    }

    /// Distance in metres after each sample. Integrates the speed (one sample per second) and
    /// scales it to the bike's odometer, which is the number the rider saw.
    static func distances(_ ride: Ride) -> [Double] {
        var sum = 0.0
        let raw = ride.samples.map { sum += $0.speed / 3.6; return sum }
        let scale = sum > 0 && ride.distanceKm > 0 ? ride.distanceKm * 1000 / sum : 1
        return raw.map { $0 * scale }
    }

    // MARK: - TCX

    static func tcx(_ ride: Ride) -> String {
        let iso = ISO8601DateFormatter()
        func time(_ t: Int) -> String { iso.string(from: ride.date.addingTimeInterval(Double(t))) }
        let dist = distances(ride)
        var x = """
        <?xml version="1.0" encoding="UTF-8"?>
        <TrainingCenterDatabase xmlns="http://www.garmin.com/xmlschemas/TrainingCenterDatabase/v2" \
        xmlns:ns3="http://www.garmin.com/xmlschemas/ActivityExtension/v2">
        <Activities><Activity Sport="Biking">
        <Id>\(time(0))</Id>
        <Lap StartTime="\(time(0))">
        <TotalTimeSeconds>\(ride.samples.count)</TotalTimeSeconds>
        <DistanceMeters>\(String(format: "%.1f", dist.last ?? 0))</DistanceMeters>
        <Calories>\(Int(ride.kcal))</Calories>

        """
        if ride.avgHeartRate > 0 {
            x += "<AverageHeartRateBpm><Value>\(ride.avgHeartRate)</Value></AverageHeartRateBpm>"
                + "<MaximumHeartRateBpm><Value>\(ride.maxHeartRate)</Value></MaximumHeartRateBpm>\n"
        }
        x += "<Intensity>Active</Intensity><Cadence>\(min(ride.avgCadence, 254))</Cadence>"
            + "<TriggerMethod>Manual</TriggerMethod>\n<Track>\n"
        for (s, d) in zip(ride.samples, dist) {
            let meters = String(format: "%.1f", d)
            let speed = String(format: "%.2f", s.speed / 3.6)
            x += "<Trackpoint><Time>\(time(s.t))</Time><DistanceMeters>\(meters)</DistanceMeters>"
            if s.heartRate > 0 { x += "<HeartRateBpm><Value>\(s.heartRate)</Value></HeartRateBpm>" }
            x += "<Cadence>\(min(s.cadence, 254))</Cadence><Extensions><ns3:TPX>"
            x += "<ns3:Speed>\(speed)</ns3:Speed><ns3:Watts>\(s.watts)</ns3:Watts></ns3:TPX></Extensions></Trackpoint>\n"
        }
        return x + "</Track></Lap></Activity></Activities></TrainingCenterDatabase>\n"
    }

    // MARK: - FIT

    /// FIT timestamps count from 1989-12-31 00:00 UTC.
    static let fitEpoch = Date(timeIntervalSince1970: 631_065_600)

    /// Minimal FIT activity: file_id, one record per sample, lap, session, activity.
    static func fit(_ ride: Ride) -> Data {
        let start = UInt32(max(0, ride.date.timeIntervalSince(fitEpoch)))
        let elapsed = UInt32(ride.samples.last?.t ?? 0)
        let timer = UInt32(ride.samples.count) * 1000
        let dist = distances(ride)
        let total = UInt32((dist.last ?? 0) * 100)
        func hr(_ v: Int) -> UInt32 { v > 0 ? UInt32(min(v, 254)) : 0xFF } // 0xFF = invalid
        let end = start + elapsed

        var w = FITWriter()
        w.message(0, 0, [(0, .enum, 4), (1, .u16, 255), (2, .u16, 1), (3, .u32z, 1), (4, .u32, start)])
        for (i, (s, d)) in zip(ride.samples, dist).enumerated() {
            w.message(1, 20, [(253, .u32, start + UInt32(s.t)), (3, .u8, hr(s.heartRate)),
                              (4, .u8, UInt32(min(s.cadence, 254))), (7, .u16, UInt32(min(s.watts, 65534))),
                              (6, .u16, UInt32(s.speed / 3.6 * 1000)), (5, .u32, UInt32(d * 100))],
                      define: i == 0)
        }
        let times: [FITWriter.Field] = [(253, .u32, end), (2, .u32, start), (7, .u32, elapsed * 1000),
                                        (8, .u32, timer), (9, .u32, total)]
        w.message(2, 19, times + [(0, .enum, 9), (1, .enum, 1)]) // lap, stop
        w.message(3, 18, times + [(5, .enum, 2), (6, .enum, 6), (0, .enum, 8), (1, .enum, 1), // cycling, indoor
                                  (25, .u16, 0), (26, .u16, 1),
                                  (20, .u16, UInt32(ride.avgWatts)), (21, .u16, UInt32(ride.maxWatts)),
                                  (16, .u8, hr(ride.avgHeartRate)), (17, .u8, hr(ride.maxHeartRate)),
                                  (18, .u8, UInt32(min(ride.avgCadence, 254))), (11, .u16, UInt32(ride.kcal))])
        w.message(4, 34, [(253, .u32, end), (0, .u32, timer), (1, .u16, 1), (2, .enum, 0), (3, .enum, 26), (4, .enum, 1)])
        return w.file()
    }

    /// FIT's CRC-16 (from the FIT SDK).
    static func fitCRC(_ bytes: some Sequence<UInt8>, _ start: UInt16 = 0) -> UInt16 {
        let table: [UInt16] = [0x0000, 0xCC01, 0xD801, 0x1400, 0xF001, 0x3C00, 0x2800, 0xE401,
                               0xA001, 0x6C00, 0x7800, 0xB401, 0x5000, 0x9C01, 0x8801, 0x4400]
        var crc = start
        for b in bytes {
            for nibble in [UInt16(b & 0xF), UInt16(b >> 4)] {
                let tmp = table[Int(crc & 0xF)]
                crc = (crc >> 4) & 0x0FFF
                crc = crc ^ tmp ^ table[Int(nibble)]
            }
        }
        return crc
    }
}

private struct FITWriter {
    enum BaseType: UInt8 {
        case `enum` = 0x00, u8 = 0x02, u16 = 0x84, u32 = 0x86, u32z = 0x8C
        var size: Int { switch self { case .enum, .u8: 1; case .u16: 2; case .u32, .u32z: 4 } }
    }
    typealias Field = (num: UInt8, type: BaseType, value: UInt32)

    private var bytes: [UInt8] = []

    private mutating func put(_ v: UInt32, _ size: Int) {
        for i in 0..<size { bytes.append(UInt8(truncatingIfNeeded: v >> (8 * i))) }
    }

    /// Writes the definition (little endian) unless it is already known, then the data.
    mutating func message(_ local: UInt8, _ global: UInt16, _ fields: [Field], define: Bool = true) {
        if define {
            bytes += [0x40 | local, 0, 0]
            put(UInt32(global), 2)
            bytes.append(UInt8(fields.count))
            for f in fields { bytes += [f.num, UInt8(f.type.size), f.type.rawValue] }
        }
        bytes.append(local)
        for f in fields { put(f.value, f.type.size) }
    }

    func file() -> Data {
        var header: [UInt8] = [14, 0x10, 0x54, 0x08] // header size, protocol 1.0, profile 21.32
        for i in 0..<4 { header.append(UInt8(truncatingIfNeeded: bytes.count >> (8 * i))) }
        header += Array(".FIT".utf8)
        let hcrc = RideExport.fitCRC(header)
        header += [UInt8(hcrc & 0xFF), UInt8(hcrc >> 8)]
        let crc = RideExport.fitCRC(bytes, RideExport.fitCRC(header))
        return Data(header + bytes + [UInt8(crc & 0xFF), UInt8(crc >> 8)])
    }
}

/// A ride file for `ShareLink`, written only when the share sheet asks for it - list rows only
/// carry the summary, so the samples are loaded here.
struct RideFile: Transferable {
    let ride: Ride
    let format: RideExport.Format

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .data) { file in
            let ride = file.ride.samples.isEmpty ? RideStore.load(file.ride.id) ?? file.ride : file.ride
            let day = ride.date.formatted(.iso8601.year().month().day())
            let url = FileManager.default.temporaryDirectory
                .appendingPathComponent("\(day) \(ride.name.replacingOccurrences(of: "/", with: "-")).\(file.format.rawValue)")
            try RideExport.data(ride, file.format).write(to: url, options: .atomic)
            return SentTransferredFile(url)
        }
    }
}
