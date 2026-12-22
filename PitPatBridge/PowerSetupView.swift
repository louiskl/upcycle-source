// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import SwiftUI

/// FTP and power calibration, reachable during a ride (live values make calibrating easy).
struct PowerSetupView: View {
    @ObservedObject var bike: BikeManager

    @AppStorage(SettingsKey.ftp) private var ftp = 150
    @AppStorage(SettingsKey.powerFactor) private var powerFactor = SettingsDefault.powerFactor
    @AppStorage(SettingsKey.wattCorrection) private var wattCorrection = 100
    @State private var referenceWatts = ""
    @FocusState private var fieldFocused: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(verbatim: "\(ftp) W").font(UC.display(56)).monospacedDigit().foregroundStyle(UC.ink)
                        Text(status).font(.subheadline.weight(.semibold)).foregroundStyle(retestDue || testedAt == nil ? UC.lime : UC.inkMuted)
                    }
                    .padding(.vertical, 4)
                    Stepper(value: $ftp, in: 50...500, step: 5) { Text("Von Hand ändern") }
                } footer: {
                    Text("So viele Watt hältst du etwa eine Stunde lang (Profis sagen FTP). Trainings mit Watt-Zielen und Auto-Watt richten sich danach. Genau wird der Wert mit dem Programm „Leistungstest“ – am besten alle 6 Wochen.")
                }

                if let own = bike.bikeWatts {
                    correction(own)
                } else if bike.capabilities.measuresPower {
                    Section("Kalibrierung") {
                        Label("Dein Gerät misst die Leistung selbst.", systemImage: "checkmark.seal.fill")
                            .foregroundStyle(Theme.accent)
                    }
                } else {
                    calibration
                }
            }
            .navigationTitle("Deine Leistung")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } }
            }
        }
        .preferredColorScheme(.dark)
        .presentationDetents([.medium, .large])
    }

    private var testedAt: Date? { UserDefaults.standard.object(forKey: SettingsKey.ftpTestedAt) as? Date }
    private var retestDue: Bool { Power.retestDue(testedAt: testedAt) }
    private var status: LocalizedStringKey {
        guard let testedAt else { return "Geschätzt – mach den Leistungstest für deinen echten Wert" }
        if retestDue { return "Zeit für einen neuen Test – du bist sicher stärker geworden" }
        return "Gemessen am \(testedAt.formatted(date: .abbreviated, time: .omitted))"
    }

    /// The machine sends its own watts, but some are far off.
    private func correction(_ own: Int) -> some View {
        Section {
            LabeledContent("Dein Gerät meldet", value: "\(own) W")
            LabeledContent("Upcycle zeigt", value: "\(bike.watts) W")
            VStack(alignment: .leading) {
                LabeledContent("Korrektur", value: "\(wattCorrection) %")
                Slider(value: Binding(get: { Double(wattCorrection) }, set: { wattCorrection = Int($0) }), in: 40...160, step: 1)
                    .accessibilityLabel("Korrektur")
            }
            if wattCorrection != 100 { Button("Zurücksetzen") { wattCorrection = 100 } }
        } header: {
            Text("Watt korrigieren")
        } footer: {
            Text("Dein Gerät misst die Leistung selbst. Wirken die Watt zu hoch oder zu niedrig, passe sie hier an. Bei 100 % bleibt alles, wie das Gerät es meldet.")
        }
    }

    @ViewBuilder private var calibration: some View {
        Section {
            LabeledContent("Jetzt", value: String(localized: "Stufe \(LevelScale.shown(Int(bike.resistance))) · \(bike.cadence) rpm"))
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
