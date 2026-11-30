// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import SwiftUI

/// Settings → Heart rate zones: max heart rate (from age or by hand) and, optionally, own zone
/// limits. The iPhone sends the result to the watch, so both always show the same zone.
struct HeartZonesView: View {
    @AppStorage(HeartZones.maxKey, store: HeartZones.defaults) private var manualMax = 0
    @AppStorage(HeartZones.ageMaxKey, store: HeartZones.defaults) private var ageMax = 0
    @State private var custom = HeartZones.customLimits != nil
    @State private var limits = HeartZones.limits

    private var maxHR: Int { manualMax > 0 ? manualMax : (ageMax > 0 ? ageMax : HeartZones.fallbackMax) }

    var body: some View {
        Form {
            Section {
                Toggle("Automatisch", isOn: Binding(get: { manualMax == 0 },
                                                    set: { manualMax = $0 ? 0 : maxHR }))
                if manualMax > 0 {
                    Stepper(value: $manualMax, in: 120...230) {
                        LabeledContent("Maximalpuls") { Text(verbatim: "\(manualMax) bpm").monospacedDigit() }
                    }
                } else {
                    LabeledContent("Maximalpuls") { Text(verbatim: "\(maxHR) bpm").monospacedDigit() }
                }
            } header: {
                Text("Maximalpuls")
            } footer: {
                Text(ageMax > 0 ? "Automatisch: 220 minus dein Alter aus Apple Health."
                                : "Ohne Geburtsdatum in Apple Health gilt 190 bpm. Kennst du deinen Maximalpuls, trag ihn ein.")
            }

            Section {
                Toggle("Zonen selbst festlegen", isOn: $custom)
                ForEach(1...5, id: \.self) { zoneRow($0) }
            } header: {
                Text("Zonen")
            } footer: {
                Text("Standard: 60, 70, 80 und 90 % des Maximalpulses. Gilt auf iPhone und Apple Watch.")
            }
        }
        .navigationTitle("Puls-Zonen")
        .onChange(of: manualMax) { if !custom { limits = HeartZones.limits(maxHR: maxHR) } }
        .onChange(of: custom) { if !custom { limits = HeartZones.limits(maxHR: maxHR) }; save() }
        .onChange(of: limits) { save() }
    }

    @ViewBuilder private func zoneRow(_ z: Int) -> some View {
        let label = HStack(spacing: 10) {
            Circle().fill(Theme.zones[z]).frame(width: 12, height: 12)
            Text("Zone \(z)")
            Spacer()
            Text(verbatim: range(z)).monospacedDigit().foregroundStyle(Theme.dim)
        }
        if custom, z >= 2 {
            let i = z - 2
            Stepper(value: $limits[i], in: (i == 0 ? 60 : limits[i - 1] + 1)...(i == 3 ? 230 : limits[i + 1] - 1)) { label }
        } else {
            label
        }
    }

    private func range(_ z: Int) -> String {
        switch z {
        case 1: "< \(limits[0])"
        case 5: "≥ \(limits[3])"
        default: "\(limits[z - 2])–\(limits[z - 1] - 1)"
        }
    }

    private func save() {
        if custom, let valid = HeartZones.valid(limits) {
            HeartZones.defaults.set(valid, forKey: HeartZones.limitsKey)
        } else {
            HeartZones.defaults.removeObject(forKey: HeartZones.limitsKey)
        }
    }
}
