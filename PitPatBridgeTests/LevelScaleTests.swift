import Foundation
import Testing
@testable import PitPatBridge

struct LevelScaleTests {
    @Test func defaultChangesNothing() {
        for l in 1...32 {
            #expect(LevelScale.shown(l, max: 32) == l)
            #expect(LevelScale.stepped(l, by: 1, max: 32) == min(l + 1, 32))
            #expect(LevelScale.stepped(l, by: -1, max: 32) == max(l - 1, 1))
        }
    }

    /// A bike with N levels gets exactly the level the rider sees, and one tap is one level.
    @Test(arguments: 8...31) func shownLevelIsTheBikesLevel(n: Int) {
        let bike = FTMSResistanceRange(min: 1, max: Double(n), step: 1)
        var level = 1
        for k in 1...n {
            #expect(LevelScale.shown(level, max: n) == k)
            #expect(bike.deviceValue(forAppLevel: UInt8(level), appMax: 32) == Double(k))
            level = LevelScale.stepped(level, by: 1, max: n)
        }
        #expect(level == 32)
    }

    /// Ivan's MRK-S15 (22.12.2026): resistance always 0, 212 W at 53 rpm.
    @Test func zeroResistanceIsNoLevel() throws {
        let packet = Data([0x75, 0x00, 0x6a, 0x00, 0xa4, 0x01, 0x00, 0x00, 0x00, 0xd4, 0x00])
        let d = try #require(FTMSParser.indoorBikeData(packet))
        #expect(d.power == 212 && d.cadence == 53 && d.resistance == 0)
        #expect(FTMSDriver.reportsNoLevel(d, sawLevel: false, rangeMin: 1, sent: 8))
        // A bike that has sent real levels, or whose scale starts at 0, keeps its 0.
        #expect(!FTMSDriver.reportsNoLevel(d, sawLevel: true, rangeMin: 1, sent: 8))
        #expect(!FTMSDriver.reportsNoLevel(d, sawLevel: false, rangeMin: 0, sent: 8))
        var real = d
        real.resistance = 5
        #expect(!FTMSDriver.reportsNoLevel(real, sawLevel: false, rangeMin: 1, sent: 8))
    }
}
