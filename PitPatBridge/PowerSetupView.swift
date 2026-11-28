// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import SwiftUI

/// FTP and power calibration, reachable during a ride (live values make calibrating easy).
struct PowerSetupView: View {
    @ObservedObject var bike: BikeManager

    @AppStorage(SettingsKey.ftp) private var ftp = 150
    @AppStorage(SettingsKey.powerFactor) private var powerFactor = SettingsDefault.powerFactor
    @State private var referenceWatts = ""
    @FocusState private var fieldFocused: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Stepper(value: $ftp, in: 50...500, step: 5) {
                        LabeledContent("FTP", value: "\(ftp) W")
                    }
                } footer: {
                    Text("Deine Dauerleistung für etwa eine Stunde. Am genauesten mit dem Programm „FTP-Test“.")
                }

                if bike.capabilities.measuresPower {
                    Section("Kalibrierung") {
                        Label("Dein Bike misst die Leistung selbst.", systemImage: "checkmark.seal.fill")
                            .foregroundStyle(Theme.accent)
                    }
                } else {
                    calibration
                }
            }
            .navigationTitle("Leistung")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } }
            }
        }
        .preferredColorScheme(.dark)
        .presentationDetents([.medium, .large])
    }

    @ViewBuilder private var calibration: some View {
        Section {
            LabeledContent("Jetzt", value: String(localized: "Stufe \(bike.resistance) · \(bike.cadence) rpm"))
            LabeledContent("Upcycle schätzt", value: "\(bike.watts) W")
            TextField("Echte Watt (z. B. vom Leistungsmesser)", text: $referenceWatts)
                .keyboardType(.numberPad)
                .focused($fieldFocused)
            Button("Übernehmen") { calibrate() }
                .disabled(Int(referenceWatts) == nil || bike.cadence < 30)
        } header: {
            Text("Kalibrieren")
        } footer: {
            Text("Gleichmäßig treten und den echten Wert eintragen. Dein Bike misst keine Leistung, Upcycle schätzt sie aus Widerstand × Trittfrequenz.")
        }
        Section {
            VStack(alignment: .leading) {
                LabeledContent("Faktor", value: powerFactor.formatted(.number.precision(.fractionLength(3))))
                Slider(value: $powerFactor, in: 0.05...0.40, step: 0.005)
            }
            Button("Zurücksetzen") { powerFactor = SettingsDefault.powerFactor }
        }
    }

    private func calibrate() {
        guard let watts = Int(referenceWatts),
              let factor = Self.factor(watts: watts, level: Int(bike.resistance), cadence: bike.cadence) else { return }
        powerFactor = factor
        referenceWatts = ""
        fieldFocused = false
    }

    /// P = factor × level × cadence, solved for factor, kept in a sane range.
    static func factor(watts: Int, level: Int, cadence: Int) -> Double? {
        guard watts > 0, level > 0, cadence > 0 else { return nil }
        return min(max(Double(watts) / Double(level * cadence), 0.05), 0.40)
    }
}
