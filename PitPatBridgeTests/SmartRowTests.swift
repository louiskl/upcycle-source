import Testing
@testable import PitPatBridge

struct SmartRowTests {
    private func frame(_ s: String) -> [UInt8] { Array(s.utf8) }

    @Test func matchesSmartRowButNotSmartRower() {
        #expect(SmartRowDriver.matches(name: "SmartRow 1A2B", advertisedServices: []))
        #expect(!SmartRowDriver.matches(name: "SmartRower", advertisedServices: []))
        #expect(BikeManager.equipment(of: SmartRowDriver.self) == .rower)
    }

    @Test func readsPowerRateStrokesPaceAndDistance() throws {
        var p = SmartRow()
        _ = p.read(frame("d012502450120    "))                    // 24.5 /min, 120 strokes
        _ = p.read(frame("c01250150 0000   "))                    // 150 W
        let e = p.read(frame("e01250200 0000   "))   // 2:00 per 500 m
        let r = try #require(e)
        #expect(r.cadence == 25 && r.watts == 150 && r.strokes == 120)
        #expect(r.speedKmh == 15)
        #expect(r.distanceKm == 1.25)
        #expect(r.equipment == .rower)
        #expect(p.read(frame("short")) == nil)
    }

    @Test func v3HidesDistanceDigits() throws {
        var p = SmartRow()
        p.v3 = true
        let a = p.read([0x61, 0x40, 0x41, 0x42, 0x55, 0x40] + frame("00000000000"))
        let r = try #require(a)
        #expect(r.distanceKm == 1.25)
    }

    @Test func keylockAnswer() {
        #expect(SmartRow.keylockAnswer("KEYLOCK=12ab3c0B\r") == [0x0D] + Array("d469".utf8) + [0x0D])
        #expect(SmartRow.keylockAnswer("KEYLOCK=12ab3c00") == [0x23])   // wrong checksum: ask again
    }
}
