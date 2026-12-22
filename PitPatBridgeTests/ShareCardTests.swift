// SPDX-License-Identifier: GPL-3.0-only
import Foundation
import Testing
import UIKit
@testable import PitPatBridge

/// Renders the share picture; the PNGs land in the temp folder to look at.
@MainActor @Test func shareCardRendersForEveryMachine() throws {
    for (kind, badges) in [(Equipment.bike, ["rides-10", "km-100"]), (.bike, []), (.treadmill, []), (.rower, [])] {
        let samples = (0..<1800).map { t in
            Ride.Sample(t: t, watts: 140 + Int(60 * sin(Double(t) / 120)), cadence: 85, speed: 31.4, heartRate: 140, resistance: 12)
        }
        var ride = Ride(date: Date(timeIntervalSince1970: 1_798_000_000), name: "Sweet Spot", distanceKm: 15.7, samples: samples)
        ride.equipment = kind.rawValue
        ride.badges = badges
        let data = try #require(ShareCard.png(ride))
        let image = try #require(UIImage(data: data)?.cgImage)
        #expect(image.width == 1080 && image.height == 1350)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("share-\(kind)-\(badges.count).png")
        try data.write(to: url)
        print("SHARECARD \(url.path)")
    }
}
