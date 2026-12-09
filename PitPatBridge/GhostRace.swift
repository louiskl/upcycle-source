// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import Foundation

/// Race against yourself (Pro): an earlier ride rides along as a "ghost". Compared by distance after the
/// same pedalling time; a banner every 5 minutes with the gap, and right away when you overtake or get
/// overtaken. Fed once per second by `RideSession`, like `RideMilestones`.
struct GhostRace {
    static let enabledKey = "ghostRace"
    static var enabled: Bool { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }
    static let every = 300           // seconds between gap banners
    static let margin = 20           // metres before a lead counts (no flip-flopping at the same spot)

    let date: Date
    /// km after 1, 2, 3 … seconds of pedalling.
    let cumulative: [Double]
    private var ahead: Bool?
    private var lastBanner = 0
    private var finishedSaid = false

    init?(ghost: Ride) {
        var km = 0.0
        cumulative = ghost.samples.filter { $0.cadence > 0 }.map { km += $0.speed / 3600; return km }
        guard cumulative.count >= 300 else { return nil }
        date = ghost.date
    }

    /// The ride to race: the same workout (most distance), or for free rides the fastest recent free ride
    /// of at least 10 minutes. Only the last ten candidates – a ghost from last year isn't fair.
    static func pick(programId: String?, from rides: [Ride]) -> Ride? {
        let candidates = rides.filter { $0.programId == programId && $0.duration >= 600 }
            .sorted { $0.date > $1.date }.prefix(10)
        return programId == nil ? candidates.max { $0.avgSpeed < $1.avgSpeed } : candidates.max { $0.distanceKm < $1.distanceKm }
    }

    mutating func update(elapsed: Int, distanceKm: Double) -> RideMilestones.Banner? {
        guard elapsed >= 60 else { return nil }
        guard elapsed <= cumulative.count else {
            // The ghost's ride ends here – say so once, with the final gap.
            guard !finishedSaid else { return nil }
            finishedSaid = true
            let gap = Int(((distanceKm - cumulative.last!) * 1000).rounded())
            return banner(title: gap >= 0 ? String(localized: "Ghost geschlagen!") : String(localized: "Dein Ghost ist im Ziel"),
                          gap: gap)
        }
        let gap = Int(((distanceKm - cumulative[elapsed - 1]) * 1000).rounded())
        if abs(gap) >= Self.margin {
            let now = gap > 0
            defer { ahead = now }
            if let was = ahead, was != now, elapsed - lastBanner >= 60 {
                lastBanner = elapsed
                return banner(title: now ? String(localized: "Ghost überholt!") : String(localized: "Dein Ghost zieht vorbei"), gap: gap)
            }
        }
        guard elapsed - lastBanner >= Self.every else { return nil }
        lastBanner = elapsed
        return banner(title: gap >= 0 ? String(localized: "Ghost: \(Self.distance(gap)) Vorsprung")
                                      : String(localized: "Ghost: \(Self.distance(-gap)) zurück"), gap: gap)
    }

    private func banner(title: String, gap: Int) -> RideMilestones.Banner {
        let day = date.formatted(.dateTime.day().month(.abbreviated))
        return RideMilestones.Banner(icon: "ghost", title: title,
                                     subtitle: String(localized: "Gegen dein Training vom \(day)"),
                                     trailing: (gap >= 0 ? "+" : "−") + Self.distance(abs(gap)))
    }

    /// "120 m" / "130 yd".
    static func distance(_ metres: Int) -> String {
        Units.imperial ? "\(Int((Double(metres) * 1.0936).rounded())) yd" : "\(metres) m"
    }
}
