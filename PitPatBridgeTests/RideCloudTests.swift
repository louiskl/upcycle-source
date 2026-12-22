import Foundation
import Testing
@testable import PitPatBridge

struct RideCloudTests {
    let a = UUID(), b = UUID(), c = UUID()

    @Test func newPhoneGetsEverythingBack() {
        #expect(RideCloud.plan(local: [], deleted: [], cloud: [a, b], cloudDeleted: [])
                == .init(upload: [], fetch: [a, b], remove: [], mark: []))
    }

    /// A missing cloud file means "upload", never "delete the ride".
    @Test func emptyCloudNeverDeletes() {
        #expect(RideCloud.plan(local: [a, b], deleted: [], cloud: [], cloudDeleted: [])
                == .init(upload: [a, b], fetch: [], remove: [], mark: []))
    }

    @Test func deletedStaysDeletedOnBothSides() {
        #expect(RideCloud.plan(local: [b], deleted: [a], cloud: [a, b], cloudDeleted: [])
                == .init(upload: [], fetch: [], remove: [], mark: [a]))
        #expect(RideCloud.plan(local: [a, c], deleted: [], cloud: [c], cloudDeleted: [a])
                == .init(upload: [], fetch: [], remove: [a], mark: []))
    }

    @Test func copyKeepsTheRideButNoHeartRate() throws {
        var ride = Ride(date: .now, name: "Sweet Spot", distanceKm: 12.3, samples: (0..<600).map {
            .init(t: $0, watts: 150 + $0 % 30, cadence: 85, speed: 28.4, heartRate: 142, resistance: 14)
        })
        ride.programId = "sweetspot"; ride.badges = ["first"]; ride.watchHeartRate = true; ride.equipment = "rower"
        let data = try #require(RideCloud.encode(ride)), back = try #require(RideCloud.decode(data))
        #expect(back.avgHeartRate == 0 && back.maxHeartRate == 0 && back.samples.allSatisfy { $0.heartRate == 0 })
        #expect(back.id == ride.id && back.date == ride.date && back.duration == 600 && back.avgWatts == ride.avgWatts)
        #expect(back.kcal == ride.kcal && back.badges == ["first"] && back.programId == "sweetspot" && back.kind == .rower)
        #expect(back.watchHeartRate == true && data.count < 8000)
        #expect(RideCloud.decode(Data("kaputt".utf8)) == nil)
    }
}
