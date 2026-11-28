// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import Foundation
import Testing
@testable import PitPatBridge

struct RideExportTests {
    /// 3 samples, the middle one without heart rate; odometer says 30 m.
    private let ride = Ride(
        date: Date(timeIntervalSince1970: 1_764_000_000), name: "Test & <Fahrt>", distanceKm: 0.03,
        samples: [
            .init(t: 1, watts: 150, cadence: 80, speed: 36, heartRate: 120, resistance: 10),
            .init(t: 2, watts: 160, cadence: 85, speed: 36, heartRate: 0, resistance: 10),
            .init(t: 4, watts: 170, cadence: 90, speed: 36, heartRate: 130, resistance: 11),
        ])

    @Test func distancesFollowSpeedAndOdometer() {
        #expect(RideExport.distances(ride).map { ($0 * 10).rounded() / 10 } == [10, 20, 30])
    }

    @Test func tcxIsValidXMLWithOneTrackpointPerSample() throws {
        let xml = RideExport.tcx(ride)
        let collector = Collector()
        let parser = XMLParser(data: Data(xml.utf8))
        parser.delegate = collector
        #expect(parser.parse(), "\(parser.parserError.map(String.init(describing:)) ?? "")")
        #expect(collector.count("Trackpoint") == 3)
        #expect(collector.values("Time").first == "2025-11-24T16:00:01Z")
        #expect(collector.values("ns3:Watts") == ["150", "160", "170"])
        #expect(collector.values("Cadence") == ["85", "80", "85", "90"]) // lap average first
        #expect(collector.values("ns3:Speed") == ["10.00", "10.00", "10.00"])
        // Lap average + max, then the two samples that have a pulse.
        #expect(collector.values("Value") == ["125", "130", "120", "130"])
        #expect(collector.values("DistanceMeters").last == "30.0")
    }

    @Test func fitHasValidCRCsAndRecords() throws {
        let fit = [UInt8](RideExport.fit(ride))
        #expect(fit[0] == 14 && Array(fit[8..<12]) == Array(".FIT".utf8))
        let dataSize = Int(fit[4]) | Int(fit[5]) << 8 | Int(fit[6]) << 16 | Int(fit[7]) << 24
        #expect(fit.count == 14 + dataSize + 2)
        // A CRC over data plus its own CRC is zero.
        #expect(RideExport.fitCRC(fit[0..<14]) == 0)
        #expect(RideExport.fitCRC(fit) == 0)

        let messages = decodeFIT(fit)
        let records = messages.filter { $0.global == 20 }
        #expect(records.count == 3)
        let start = UInt32(ride.date.timeIntervalSince(RideExport.fitEpoch))
        #expect(records[0].fields[253] == start + 1)
        #expect(records[0].fields[3] == 120 && records[1].fields[3] == 0xFF) // missing pulse = invalid
        #expect(records.map { $0.fields[7] } == [150, 160, 170])
        #expect(records.map { $0.fields[4] } == [80, 85, 90])
        #expect(records[0].fields[6] == 10_000) // 10 m/s in mm/s
        #expect(records[2].fields[5] == 3000) // 30 m in cm
        #expect(Set(messages.map(\.global)) == [0, 20, 19, 18, 34])
    }

    /// Just enough of a FIT reader to check what the writer produced.
    private func decodeFIT(_ b: [UInt8]) -> [(global: Int, fields: [Int: UInt32])] {
        var defs: [UInt8: (global: Int, fields: [(num: Int, size: Int)])] = [:]
        var out: [(Int, [Int: UInt32])] = []
        var i = 14
        while i < b.count - 2 {
            let header = b[i]; i += 1
            let local = header & 0x0F
            if header & 0x40 != 0 {
                let global = Int(b[i + 2]) | Int(b[i + 3]) << 8
                let n = Int(b[i + 4]); i += 5
                defs[local] = (global, (0..<n).map { k in (Int(b[i + 3 * k]), Int(b[i + 3 * k + 1])) })
                i += 3 * n
            } else {
                guard let def = defs[local] else { Issue.record("data before definition"); return out }
                var fields: [Int: UInt32] = [:]
                for f in def.fields {
                    fields[f.num] = (0..<f.size).reduce(0) { $0 | UInt32(b[i + $1]) << (8 * $1) }
                    i += f.size
                }
                out.append((def.global, fields))
            }
        }
        return out
    }
}

private final class Collector: NSObject, XMLParserDelegate {
    private var text = ""
    private(set) var found: [(String, String)] = []

    func count(_ name: String) -> Int { found.filter { $0.0 == name }.count }
    func values(_ name: String) -> [String] { found.filter { $0.0 == name }.map(\.1) }

    func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                qualifiedName: String?, attributes: [String: String] = [:]) { text = "" }
    func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }
    func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
        found.append((name, text.trimmingCharacters(in: .whitespacesAndNewlines)))
        text = ""
    }
}

@MainActor struct StravaTests {
    @Test func readsDuplicateActivityID() {
        #expect(Strava.duplicateID("a.tcx duplicate of <a href='/activities/16123456789' target='_blank'>Ride</a>")
                == 16_123_456_789)
        #expect(Strava.duplicateID("a.tcx duplicate of activity 42") == 42)
        #expect(Strava.duplicateID("Improperly formatted data.") == nil)
    }
}
