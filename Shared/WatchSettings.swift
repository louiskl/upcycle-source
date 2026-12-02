// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import Foundation
import WatchConnectivity

/// Apple Watch preferences, editable on the watch and on the iPhone (Settings → Apple Watch).
/// Each side keeps its own copy in UserDefaults; a change travels as queued user info (arrives even
/// when the other app isn't running) and the newer one wins. Defaults: everything on, like 1.0.
enum WatchSettings {
    static let milestones = "hapticMilestones"
    static let zones = "hapticZones"
    static let steps = "hapticSteps"
    static let crown = "crownResistance"
    static let startPage = "watchStartPage"     // "overview" | "heart" | "bike"
    private static let bools = [milestones, zones, steps, crown]
    private static let changedAt = "watchSettingsAt"
    private static var d: UserDefaults { .standard }

    static func on(_ key: String) -> Bool { d.object(forKey: key) as? Bool ?? true }
    static var start: String { d.string(forKey: startPage) ?? "overview" }

    /// Call after a change on this side.
    static func push() {
        let now = Date().timeIntervalSince1970
        d.set(now, forKey: changedAt)
        var values: [String: Any] = [startPage: start]
        for k in bools { values[k] = on(k) }
        guard WCSession.isSupported(), WCSession.default.activationState == .activated else { return }
        WCSession.default.transferUserInfo(["watchSettings": values, "at": now])
    }

    /// Settings from the other side, if newer than ours. True when something was applied.
    @discardableResult
    static func adopt(_ info: [String: Any]) -> Bool {
        guard let values = info["watchSettings"] as? [String: Any], let at = info["at"] as? Double,
              at > d.double(forKey: changedAt) else { return false }
        for k in bools { if let v = values[k] as? Bool { d.set(v, forKey: k) } }
        if let s = values[startPage] as? String { d.set(s, forKey: startPage) }
        d.set(at, forKey: changedAt)
        return true
    }
}
