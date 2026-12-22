// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import AuthenticationServices
import SwiftUI
import WidgetKit

/// Settings, as its own tab (and as a sheet during a ride): you, connections, Health & apps,
/// bike tuning, app. The bike tuning knobs live one level down so beginners aren't flooded.
struct SettingsView: View {
    @ObservedObject var bike: BikeManager
    @ObservedObject var ftms: FTMSPeripheralManager
    @ObservedObject var heart: HeartRateManager
    @ObservedObject var watch: WatchLink
    @ObservedObject var store: ProStore
    @AppStorage(SettingsKey.ftp) private var ftp = 150
    @AppStorage(Units.key, store: Units.defaults) private var units = Units.Choice.auto
    @AppStorage(SettingsKey.weightKg) private var weightKg = 75.0

    @AppStorage(Strava.autoUploadKey) private var stravaAutoUpload = false
    @AppStorage(GhostRace.enabledKey) private var ghostRace = true
    @AppStorage(RideMilestones.enabledKey) private var rideBanners = true
    @AppStorage(VoiceCoach.key) private var voiceCoach = false
    @State private var coach = VoiceCoach()
    @AppStorage(RideCloud.key) private var rideCloud = true
    @Environment(\.dismiss) private var dismiss
    @Environment(\.isPresented) private var isPresented
    @Environment(\.webAuthenticationSession) private var webAuth
    @State private var stravaError: String?
    @State private var showPicker = false
    @State private var showPower = false
    @State private var showPaywall = false
    @State private var healthState = HealthAccess.State.complete
    @AppStorage(HeartZones.maxKey, store: HeartZones.defaults) private var manualMax = 0

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if store.isOnTrial {
                        Button { showPaywall = true } label: {
                            Label("Pro-Test: noch \(store.trialDaysLeft) Tage", systemImage: "hourglass")
                        }
                    } else if store.isPro {
                        Label("Upcycle Pro aktiv", systemImage: "checkmark.seal.fill").foregroundStyle(Theme.accent)
                    } else {
                        Button { showPaywall = true } label: {
                            Label("Upcycle Pro holen", systemImage: "sparkles")
                        }
                    }
                    Button { showPower = true } label: {
                        LabeledContent { Text("\(ftp) W") } label: {
                            Label("Deine Leistung", systemImage: "bolt.fill")
                        }
                    }
                    Picker(selection: $units) {
                        Text("Automatisch").tag(Units.Choice.auto)
                        Text("Kilometer · km/h").tag(Units.Choice.metric)
                        Text("Meilen · mph").tag(Units.Choice.imperial)
                    } label: {
                        Label("Einheiten", systemImage: "ruler")
                    }
                    .onChange(of: units) { WidgetCenter.shared.reloadAllTimelines() }
                    // Treadmill watts and calories come from body weight.
                    Picker(selection: $weightKg) {
                        ForEach(Array(stride(from: 40, through: 160, by: 5)), id: \.self) { kg in
                            Text(verbatim: Units.imperial ? "\(Int((Double(kg) * 2.20462).rounded())) lb" : "\(kg) kg").tag(Double(kg))
                        }
                    } label: {
                        Label("Körpergewicht", systemImage: "scalemass")
                    }
                    NavigationLink { HeartZonesView() } label: {
                        LabeledContent {
                            Text(verbatim: "max \(HeartZones.maxHR)").monospacedDigit()
                        } label: {
                            Label("Puls-Zonen", systemImage: "heart.circle")
                        }
                    }
                    .id(manualMax)
                    NavigationLink { AppIconPicker(store: store) } label: {
                        LabeledContent { Text(AppIconChoice.current.title) } label: {
                            Label("App-Icon", systemImage: "app.badge")
                        }
                    }
                    NavigationLink { RideScreenSettingsView(store: store, kind: bike.equipment) } label: {
                        Label("Trainings-Bildschirm", systemImage: "square.grid.2x2")
                    }
                    Toggle(isOn: Binding(get: { store.isPro && ghostRace }, set: { if store.isPro { ghostRace = $0 } else { showPaywall = true } })) {
                        HStack {
                            Label { Text("Gegen deinen Ghost antreten") } icon: { UCIcon(name: "ghost", size: 22).foregroundStyle(Theme.accent) }
                            if !store.isPro { Text(verbatim: "PRO").font(.caption2.weight(.heavy)).foregroundStyle(UC.lime) }
                        }
                    }
                    Toggle(isOn: $rideBanners) { Label("Meilensteine und Zwischenzeiten", systemImage: "flag.checkered") }
                    Toggle(isOn: Binding(get: { store.isPro && voiceCoach }, set: { on in
                        guard store.isPro else { showPaywall = true; return }
                        voiceCoach = on
                        if on { coach.say(String(localized: "Hallo! Ich begleite dich durch dein Training.")) } else { coach.stop() }
                    })) {
                        HStack {
                            Label { Text("Sprach-Coach") } icon: { Image(systemName: "speaker.wave.2.fill").foregroundStyle(Theme.accent) }
                            if !store.isPro { Text(verbatim: "PRO").font(.caption2.weight(.heavy)).foregroundStyle(UC.lime) }
                        }
                    }
                } header: {
                    Text("Du")
                } footer: {
                    Text("Der Sprach-Coach sagt Abschnitte, Halbzeit und Meilensteine an, auch bei gesperrtem iPhone. Deine Musik wird dabei kurz leiser.")
                }

                Section("Verbindungen") {
                    Button { showPicker = true } label: {
                        LabeledContent {
                            Text(bike.isConnected ? bike.driverName : String(localized: "Nicht verbunden"))
                        } label: {
                            Label { Text(bike.equipment == .bike ? String(localized: "Bike") : bike.equipment.title) } icon: {
                                UCIcon(name: bike.equipment.icon, size: 22)
                            }
                        }
                    }
                    NavigationLink { PulseView(heart: heart, watch: watch) } label: {
                        LabeledContent {
                            Text(heart.isConnected ? String(localized: "Gurt")
                                 : (watch.isPaired || watch.bpm > 0 ? String(localized: "Apple Watch") : String(localized: "Keiner")))
                        } label: {
                            Label("Puls", systemImage: "heart.fill")
                        }
                    }
                    NavigationLink { BridgeInfoView(ftms: ftms, store: store, kind: bike.equipment) } label: {
                        LabeledContent {
                            Text(ftms.subscriberCount > 0 ? String(localized: "Verbunden") : String(localized: "Optional"))
                        } label: {
                            Label(bike.equipment.appTitle, systemImage: "antenna.radiowaves.left.and.right")
                        }
                    }
                }

                Section {
                    switch healthState {
                    case .complete:
                        Label("Apple Health erlaubt", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.accent)
                    case .partial:
                        VStack(alignment: .leading, spacing: 6) {
                            Label("Kalorien oder Puls sind aus", systemImage: "exclamationmark.circle.fill").foregroundStyle(.orange)
                            Text("Health-App → Profilbild → Apps → Upcycle → alle Schalter einschalten. Gilt auch für die Apple Watch.")
                                .font(.footnote).foregroundStyle(Theme.dim)
                        }
                        Button { if let url = URL(string: "x-apple-health://") { UIApplication.shared.open(url) } } label: {
                            Label("Health öffnen", systemImage: "heart.text.square")
                        }
                    case .notAsked:
                        Button { watch.requestHealthAccess { healthState = watch.healthState } } label: {
                            Label("Apple Health erlauben", systemImage: "heart.text.square")
                        }
                    }
                    if Strava.isConfigured { stravaRows }
                } header: {
                    Text("Health & Apps")
                } footer: {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Jedes Training landet in Apple Health, mit Apple Watch inklusive Puls. Von dort holen Strava & Co. sie automatisch.")
                        if let stravaError { Text(stravaError) }
                        if Strava.isConfigured {
                            Text("Powered by Strava").font(.caption).accessibilityLabel("Powered by Strava")
                        }
                    }
                }

                Section {
                    Toggle(isOn: $rideCloud) { Label("Trainings in iCloud sichern", systemImage: "icloud") }
                        .onChange(of: rideCloud) { _, on in if on { RideCloud.shared.start() } else { RideCloud.shared.stop() } }
                } footer: {
                    if rideCloud, !RideCloud.isAvailable {
                        Text("iCloud ist auf diesem Gerät aus. Einstellungen → dein Name → iCloud.")
                    } else {
                        Text("Neues iPhone oder Upcycle neu installiert? Verlauf und Medaillen kommen von selbst zurück. Der Puls bleibt auf diesem Gerät.")
                    }
                }

                Section(bike.equipment.title) {
                    // Resistance curve and power estimate: only machines with a brake you pedal against.
                    if bike.equipment == .bike || bike.equipment == .elliptical {
                        NavigationLink { BikeTuningView() } label: {
                            Label("Fahrgefühl & Widerstand", systemImage: "dial.medium")
                        }
                    }
                    NavigationLink { DiagnosticsView(bike: bike, ftms: ftms, heart: heart, watch: watch) } label: {
                        Label("Diagnose", systemImage: "stethoscope")
                    }
                }

                if watch.isPaired {
                    Section("Apple Watch") {
                        NavigationLink { PhoneWatchSettingsView() } label: {
                            Label("Vibration, Krone, Startseite", systemImage: "applewatch")
                        }
                    }
                }

                Section("App") {
                    NavigationLink { HelpView(bike: bike, ftms: ftms, watch: watch) } label: {
                        Label("Hilfe & Problem melden", systemImage: "questionmark.circle")
                    }
                    if !store.isPro || store.isOnTrial {
                        Button { Task { await store.restore() } } label: {
                            Label("Käufe wiederherstellen", systemImage: "arrow.clockwise")
                        }
                    }
                    LabeledContent("Version", value: AppLinks.version)
                }
            }
            .tint(Theme.accent)
            .onAppear { healthState = watch.healthState }
            // Back from the Health app: show the new state.
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
                healthState = watch.healthState
            }
            .navigationTitle("Einstellungen")
            .navigationBarTitleDisplayMode(isPresented ? .inline : .large)
            .toolbar {
                if isPresented {
                    ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } }
                }
            }
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showPicker) { BikePickerView(bike: bike, ftms: ftms, heart: heart, watch: watch) }
        .sheet(isPresented: $showPower) { PowerSetupView(bike: bike) }
        .fullScreenCover(isPresented: $showPaywall) { PaywallView(store: store) }
    }

    @ViewBuilder private var stravaRows: some View {
        let strava = Strava.shared
        if strava.isConnected {
            Toggle("Automatisch hochladen", isOn: $stravaAutoUpload)
            Button("Strava trennen", role: .destructive) { Task { await strava.disconnect() } }
        } else {
            Button { Task { await connectStrava() } } label: {
                Text("Connect with Strava").frame(minHeight: 48)
            }
            .accessibilityLabel("Connect with Strava")
        }
    }

    private func connectStrava() async {
        do {
            let url: URL
            if #available(iOS 17.4, *) {
                url = try await webAuth.authenticate(using: Strava.shared.authorizeURL,
                                                     callback: .customScheme(Strava.callbackScheme),
                                                     additionalHeaderFields: [:])
            } else {
                url = try await webAuth.authenticate(using: Strava.shared.authorizeURL,
                                                     callbackURLScheme: Strava.callbackScheme)
            }
            try await Strava.shared.connect(callback: url)
            stravaError = nil
        } catch ASWebAuthenticationSessionError.canceledLogin {
        } catch {
            stravaError = error.localizedDescription
        }
    }
}

/// Resistance curve and power estimate, for riders who want to fine-tune.
struct BikeTuningView: View {
    @AppStorage(SettingsKey.flatResistance) private var flatResistance = SettingsDefault.flatResistance
    @AppStorage(SettingsKey.gradeSlope) private var gradeSlope = SettingsDefault.gradeSlope
    @AppStorage(SettingsKey.powerFactor) private var powerFactor = SettingsDefault.powerFactor
    @AppStorage(SettingsKey.minResistance) private var minResistance = SettingsDefault.minResistance
    @AppStorage(LevelScale.key) private var shownMax = LevelScale.internalMax

    var body: some View {
        Form {
            Section {
                Stepper(value: $shownMax, in: LevelScale.range) {
                    LabeledContent("Höchste Stufe", value: "\(shownMax)")
                }
            } header: {
                Text("Anzeige")
            } footer: {
                Text("So viele Stufen hat dein Bike. Hat es zum Beispiel 16, stell hier 16 ein, dann zeigt Upcycle dieselbe Stufe wie dein Bike.")
            }

            Section {
                levelStepper("Widerstand flach", $flatResistance, 4...24)
            } header: {
                Text("Fahrgefühl")
            } footer: {
                Text("Widerstand auf ebener Strecke. Höher = du trittst langsamer und kräftiger. Wenn deine Kadenz dauerhaft über 100 liegt, erhöhe diesen Wert.")
            }

            Section {
                VStack(alignment: .leading) {
                    LabeledContent("Pro % Steigung", value: String(localized: "\(LevelScale.perGrade(gradeSlope).formatted(.number.precision(.fractionLength(1)))) Stufen"))
                    Slider(value: $gradeSlope, in: 0.5...4.0, step: 0.1)
                }
            } footer: {
                Text(gradePreview)
            }

            Section {
                levelStepper("Minimum bergab", $minResistance, 1...10)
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

            Section {
                Button("Auf Standardwerte zurücksetzen", role: .destructive) {
                    flatResistance = SettingsDefault.flatResistance
                    gradeSlope = SettingsDefault.gradeSlope
                    powerFactor = SettingsDefault.powerFactor
                    minResistance = SettingsDefault.minResistance
                    shownMax = LevelScale.internalMax
                }
            }
        }
        .navigationTitle("Fahrgefühl")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func levelStepper(_ title: LocalizedStringKey, _ level: Binding<Int>, _ range: ClosedRange<Int>) -> some View {
        func step(_ delta: Int) {
            level.wrappedValue = min(max(LevelScale.stepped(level.wrappedValue, by: delta), range.lowerBound), range.upperBound)
        }
        return Stepper { LabeledContent(title, value: "\(LevelScale.shown(level.wrappedValue)) / \(shownMax)") }
            onIncrement: { step(1) } onDecrement: { step(-1) }
    }

    /// Shows what the current curve actually does, so the numbers aren't abstract.
    private var gradePreview: String {
        func level(_ grade: Double) -> Int {
            LevelScale.shown(min(max(Int((Double(flatResistance) + grade * gradeSlope).rounded()), 1),
                                 Int(BikeManager.maxResistance)))
        }
        return String(localized: "Ergibt: −5 % Gefälle → Stufe \(level(-5)), flach → \(level(0)), +5 % → \(level(5)), +10 % → \(level(10)).")
    }

    /// Dein Bike hat keinen Leistungsmesser – die Watt werden aus Widerstand × Kadenz
    /// berechnet. Die Vorschau macht greifbar, was der Faktor konkret bedeutet.
    private var powerPreview: String {
        func watts(_ level: Int, _ cadence: Int) -> Int {
            Int((powerFactor * Double(level) * Double(cadence)).rounded())
        }
        return String(localized: "Dein Bike misst keine Leistung – es meldet nur seine Geschwindigkeit. Die Watt werden deshalb aus Widerstand × Kadenz berechnet.\n\nAktuell: flach bei 85 rpm → \(watts(flatResistance, 85)) W, Anstieg (Stufe \(LevelScale.shown(22))) bei 70 rpm → \(watts(22, 70)) W, Abfahrt (Stufe \(LevelScale.shown(minResistance))) bei 100 rpm → \(watts(minResistance, 100)) W.\n\nZum Justieren: Fahr 20 Minuten so hart, wie du es eine Stunde durchhalten könntest. Der Schnitt sollte dann etwa deiner Schwellenleistung entsprechen – für trainierte Freizeitfahrer meist 2,5–3,5 W/kg.")
    }
}

/// The watch's settings, changeable here too (synced, see `WatchSettings`).
struct PhoneWatchSettingsView: View {
    @AppStorage(WatchSettings.milestones) private var milestones = true
    @AppStorage(WatchSettings.zones) private var zones = true
    @AppStorage(WatchSettings.steps) private var steps = true
    @AppStorage(WatchSettings.crown) private var crown = true
    @AppStorage(WatchSettings.startPage) private var startPage = "overview"

    var body: some View {
        Form {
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
            } header: { Text("Im Training") } footer: { Text("Gilt für die Apple Watch und lässt sich dort genauso ändern.") }
        }
        .navigationTitle("Apple Watch")
        .tint(Theme.accent)
        .onChange(of: [milestones, zones, steps, crown]) { WatchSettings.push() }
        .onChange(of: startPage) { WatchSettings.push() }
    }
}
