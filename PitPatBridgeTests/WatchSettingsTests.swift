// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import Foundation
import Testing
@testable import PitPatBridge

@Suite(.serialized) struct WatchSettingsTests {
    @Test func newerChangeWinsOlderIsIgnored() {
        let d = UserDefaults.standard
        let keys = [WatchSettings.zones, WatchSettings.startPage, "watchSettingsAt"]
        let saved = keys.map { d.object(forKey: $0) }
        defer { for (k, v) in zip(keys, saved) { d.set(v, forKey: k) } }

        #expect(WatchSettings.on(WatchSettings.zones))                       // default on
        WatchSettings.push()                                                  // local change now
        let old = ["watchSettings": [WatchSettings.zones: false], "at": 1.0] as [String: Any]
        #expect(!WatchSettings.adopt(old))
        #expect(WatchSettings.on(WatchSettings.zones))
        let new = ["watchSettings": [WatchSettings.zones: false, WatchSettings.startPage: "heart"],
                   "at": Date().timeIntervalSince1970 + 5] as [String: Any]
        #expect(WatchSettings.adopt(new))
        #expect(!WatchSettings.on(WatchSettings.zones) && WatchSettings.start == "heart")
    }
}
