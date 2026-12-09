// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import SwiftUI

/// Watch settings: vibrations, crown, first page during a ride. Gear on the start screen and the
/// last page of the ride pager. Synced with the iPhone (`WatchSettings`).
struct WatchSettingsView: View {
    @AppStorage(WatchSettings.milestones) private var milestones = true
    @AppStorage(WatchSettings.zones) private var zones = true
    @AppStorage(WatchSettings.steps) private var steps = true
    @AppStorage(WatchSettings.crown) private var crown = true
    @AppStorage(WatchSettings.startPage) private var startPage = "overview"

    var body: some View {
        List {
            Section("Vibration") {
                Toggle("Meilensteine", isOn: $milestones)
                Toggle("Puls-Zonen", isOn: $zones)
                Toggle("Programm-Schritte", isOn: $steps)
            }
            Section {
                Toggle("Krone = Widerstand", isOn: $crown)
                Picker("Startseite", selection: $startPage) {
                    Text("Übersicht").tag("overview")
                    Text("Puls").tag("heart")
                    Text("Bike").tag("bike")
                }
            } header: { Text("Im Training") } footer: { Text("Auch am iPhone unter Einstellungen → Apple Watch.") }
        }
        .tint(WTheme.accent)
        .navigationTitle("Einstellungen")
        .onChange(of: [milestones, zones, steps, crown]) { WatchSettings.push() }
        .onChange(of: startPage) { WatchSettings.push() }
    }
}
