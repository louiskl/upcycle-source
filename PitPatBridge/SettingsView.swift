// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import AuthenticationServices
import SwiftUI

struct SettingsView: View {
    @ObservedObject var bike: BikeManager
    @ObservedObject var ftms: FTMSPeripheralManager
    @ObservedObject var watch: WatchLink
    @AppStorage(SettingsKey.flatResistance) private var flatResistance = SettingsDefault.flatResistance
    @AppStorage(SettingsKey.gradeSlope) private var gradeSlope = SettingsDefault.gradeSlope
    @AppStorage(SettingsKey.powerFactor) private var powerFactor = SettingsDefault.powerFactor
    @AppStorage(SettingsKey.minResistance) private var minResistance = SettingsDefault.minResistance

    @AppStorage(Strava.autoUploadKey) private var stravaAutoUpload = false
    @Environment(\.dismiss) private var dismiss
    @Environment(\.webAuthenticationSession) private var webAuth
    @State private var stravaError: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    NavigationLink { HelpView(bike: bike, ftms: ftms, watch: watch) } label: {
                        Label("Hilfe & Problem melden", systemImage: "questionmark.circle")
                    }
                }

                Section {
                    Stepper(value: $flatResistance, in: 4...24) {
                        LabeledContent("Widerstand flach", value: "\(flatResistance) / 32")
                    }
                } header: {
                    Text("Fahrgefühl")
                } footer: {
                    Text("Widerstand auf ebener Strecke. Höher = du trittst langsamer und kräftiger. Wenn deine Kadenz dauerhaft über 100 liegt, erhöhe diesen Wert.")
                }

                Section {
                    VStack(alignment: .leading) {
                        LabeledContent("Pro % Steigung", value: String(localized: "\(gradeSlope.formatted(.number.precision(.fractionLength(1)))) Stufen"))
                        Slider(value: $gradeSlope, in: 0.5...4.0, step: 0.1)
                    }
                } footer: {
                    Text(gradePreview)
                }

                Section {
                    Stepper(value: $minResistance, in: 1...10) {
                        LabeledContent("Minimum bergab", value: "\(minResistance) / 32")
                    }
                } footer: {
                    Text("Verhindert, dass die Pedale bei steilen Abfahrten komplett ins Leere treten.")
                }

                Section {
                    VStack(alignment: .leading) {
                        LabeledContent("Leistungsfaktor", value: powerFactor.formatted(.number.precision(.fractionLength(3))))
                        Slider(value: $powerFactor, in: 0.05...0.40, step: 0.005)
                    }
                } header: {
                    Text("Leistung")
                } footer: {
                    Text(powerPreview)
                }

                if Strava.isConfigured { stravaSection }

                Section {
                    Button("Auf Standardwerte zurücksetzen", role: .destructive) {
                        flatResistance = SettingsDefault.flatResistance
                        gradeSlope = SettingsDefault.gradeSlope
                        powerFactor = SettingsDefault.powerFactor
                        minResistance = SettingsDefault.minResistance
                    }
                }
            }
            .navigationTitle("Einstellungen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig") { dismiss() }
                }
            }
        }
    }

    /// Plain-text Strava references; the GPL source release does not bundle proprietary
    /// Strava logo artwork. See developers.strava.com/guidelines for integration terms.
    private var stravaSection: some View {
        let strava = Strava.shared
        return Section {
            if strava.isConnected {
                Toggle("Automatisch hochladen", isOn: $stravaAutoUpload)
                Button("Strava trennen", role: .destructive) { Task { await strava.disconnect() } }
            } else {
                Button { Task { await connectStrava() } } label: {
                    Text("Connect with Strava").frame(minHeight: 48)
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
                .accessibilityLabel("Connect with Strava")
            }
        } header: {
            Text("Export")
        } footer: {
            VStack(alignment: .leading, spacing: 8) {
                if let stravaError { Text(stravaError) }
                Text("Powered by Strava").font(.caption)
                    .accessibilityLabel("Powered by Strava")
            }
        }
    }

    private func connectStrava() async {
        do {
            let url = try await webAuth.authenticate(using: Strava.shared.authorizeURL,
                                                     callback: .customScheme(Strava.callbackScheme),
                                                     additionalHeaderFields: [:])
            try await Strava.shared.connect(callback: url)
            stravaError = nil
        } catch ASWebAuthenticationSessionError.canceledLogin {
        } catch {
            stravaError = error.localizedDescription
        }
    }

    /// Shows what the current curve actually does, so the numbers aren't abstract.
    private var gradePreview: String {
        func level(_ grade: Double) -> Int {
            min(max(Int((Double(flatResistance) + grade * gradeSlope).rounded()), 1),
                Int(BikeManager.maxResistance))
        }
        return String(localized: "Ergibt: −5 % Gefälle → Stufe \(level(-5)), flach → \(level(0)), +5 % → \(level(5)), +10 % → \(level(10)).")
    }

    /// Dein Bike hat keinen Leistungsmesser – die Watt werden aus Widerstand × Kadenz
    /// berechnet. Die Vorschau macht greifbar, was der Faktor konkret bedeutet.
    private var powerPreview: String {
        func watts(_ level: Int, _ cadence: Int) -> Int {
            Int((powerFactor * Double(level) * Double(cadence)).rounded())
        }
        return String(localized: "Dein Bike misst keine Leistung – es meldet nur seine Geschwindigkeit. Die Watt werden deshalb aus Widerstand × Kadenz berechnet.\n\nAktuell: flach bei 85 rpm → \(watts(flatResistance, 85)) W, Anstieg (Stufe 22) bei 70 rpm → \(watts(22, 70)) W, Abfahrt (Stufe \(minResistance)) bei 100 rpm → \(watts(minResistance, 100)) W.\n\nZum Justieren: Fahr 20 Minuten so hart, wie du es eine Stunde durchhalten könntest. Der Schnitt sollte dann etwa deiner Schwellenleistung entsprechen – für trainierte Freizeitfahrer meist 2,5–3,5 W/kg.")
    }
}
