// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import SwiftUI

/// "Bike wählen": every nearby bike a driver can handle, tap to connect. The choice is
/// remembered and reconnects by itself next time. The list stays open until the rider
/// closes it, so they can watch the connection come up.
struct BikePickerView: View {
    @ObservedObject var bike: BikeManager
    @ObservedObject var ftms: FTMSPeripheralManager
    @ObservedObject var heart: HeartRateManager
    @ObservedObject var watch: WatchLink
    @Environment(\.dismiss) private var dismiss
    @AppStorage("homeEquipment") private var homeKind: Equipment = .bike

    var body: some View {
        NavigationStack {
            List {
                if !bike.isDemo || !bike.candidates.isEmpty {
                    Section {
                        if bike.candidates.isEmpty { SearchingRow(kind: homeKind) }
                        ForEach(bike.candidates) { c in
                            Button { bike.connect(to: c.id) } label: { BikeCandidateRow(candidate: c, bike: bike) }
                                .buttonStyle(.plain)
                        }
                    } header: {
                        Text("In der Nähe")
                    } footer: {
                        if bike.candidates.contains(where: \.isBeta) {
                            Text("Beta: Protokoll umgesetzt, aber noch nicht an einem echten Gerät bestätigt.")
                        }
                    }
                }

                if bike.isConnected, bike.reportsAsCrossTrainer {
                    Section {
                        Toggle("Das ist ein Fahrrad", isOn: $bike.crossTrainerIsBike).tint(Theme.accent)
                    } footer: {
                        Text("Dein Gerät meldet sich als Crosstrainer. Ist es ein Fahrrad, schalte das ein – dann zählt das Training in Apple Health als Radfahren.")
                    }
                }

                if bike.isConnected, bike.canBeIConsoleTreadmill {
                    Section {
                        Toggle("Das ist ein Laufband", isOn: $bike.iConsoleIsTreadmill).tint(Theme.accent)
                    } footer: {
                        Text("iConsole-Konsolen gibt es an Rädern und Laufbändern. Ist deins ein Laufband, schalte das ein.")
                    }
                }

                Section("Ausprobieren") {
                    DemoRow(bike: bike)
                }

                if !bike.unknownFitnessDevices.isEmpty {
                    Section("Noch nicht unterstützt") {
                        ForEach(bike.unknownFitnessDevices, id: \.self) { Text($0).font(.footnote).foregroundStyle(Theme.dim) }
                    }
                }

                Section {
                    ReportButton(bike: bike, ftms: ftms, watch: watch)
                    NavigationLink("Diagnose") { DiagnosticsView(bike: bike, ftms: ftms, heart: heart, watch: watch) }
                } header: {
                    Text("Hilfe")
                } footer: {
                    Text("Gerät fehlt oder spinnt? Schick uns einen Bericht, dann bauen wir es ein.")
                }
            }
            .navigationTitle("Gerät wählen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } }
            }
            .animation(.snappy, value: bike.candidates)
        }
        .preferredColorScheme(.dark)
        .onAppear { bike.refreshCandidates() }
        .onDisappear { bike.stopRefreshing() }
        .sensoryFeedback(.success, trigger: bike.isConnected) { _, connected in connected }
    }
}

struct SearchingRow: View {
    var kind = Equipment.bike

    var body: some View {
        HStack(spacing: 12) {
            ProgressView()
            Text(kind.wakeHint)
                .foregroundStyle(Theme.dim)
        }
    }
}

/// "Ohne Gerät ausprobieren" (as the machine picked at home) / "Demo beenden".
struct DemoRow: View {
    @ObservedObject var bike: BikeManager
    @AppStorage("homeEquipment") private var homeKind: Equipment = .bike
    /// Lets the rider demo another machine (off in the onboarding, which has its own machine tiles).
    var showOthers = true
    @State private var kind: Equipment?

    private var demoKind: Equipment { kind ?? (homeKind == .elliptical ? .bike : homeKind) }

    var body: some View {
        if !bike.isDemo, showOthers {
            Picker("Gerät", selection: Binding(get: { demoKind }, set: { kind = $0 })) {
                ForEach([Equipment.bike, .treadmill, .rower], id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .listRowSeparator(.hidden)
        }
        Button {
            bike.isDemo ? bike.stopDemo() : bike.startDemo(showOthers ? demoKind : homeKind)
        } label: {
            HStack(spacing: 14) {
                Glyph(bike.isDemo ? "xmark" : "sparkles", size: 22)
                    .foregroundStyle(Theme.accent)
                    .frame(width: 42, height: 42)
                    .background(UC.limeSoft, in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(bike.isDemo ? "Demo beenden" : "Ohne Gerät ausprobieren")
                        .font(.system(size: 17, weight: .semibold))
                    if !bike.isDemo {
                        Text("Simuliertes Gerät, nichts wird gespeichert").font(.caption).foregroundStyle(Theme.dim)
                    }
                }
                Spacer()
                if bike.isDemo {
                    Label("Aktiv", systemImage: "checkmark.circle.fill").font(.caption.bold()).foregroundStyle(Theme.accent)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct BikeCandidateRow: View {
    let candidate: BikeCandidate
    @ObservedObject var bike: BikeManager

    var body: some View {
        let c = candidate
        let connected = bike.connectedID == c.id
        HStack(spacing: 14) {
            Glyph(c.equipment.icon, size: 24)
                .foregroundStyle(connected ? .black : Theme.accent)
                .frame(width: 42, height: 42)
                .background(connected ? Theme.accent : Theme.accent.opacity(0.15), in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(c.name).font(.system(size: 17, weight: .semibold)).lineLimit(1)
                HStack(spacing: 6) {
                    Text(c.driverName)
                    if c.isBeta {
                        Text("BETA").font(Theme.label(10)).tracking(1)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Theme.resistance.opacity(0.25), in: Capsule())
                            .foregroundStyle(Theme.resistance)
                    }
                }
                .font(.caption).foregroundStyle(Theme.dim)
            }
            Spacer()
            if connected {
                if bike.isConnected {
                    Label("Verbunden", systemImage: "checkmark.circle.fill")
                        .font(.caption.bold()).foregroundStyle(Theme.accent)
                        .transition(.scale.combined(with: .opacity))
                } else {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.small)
                        Text("Verbinde …").font(.caption.bold()).foregroundStyle(Theme.dim)
                    }
                }
            } else {
                SignalBars(bars: c.signalBars)
            }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityHint(connected ? "" : "Verbinden")
    }
}

private struct SignalBars: View {
    let bars: Int

    var body: some View {
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(1...3, id: \.self) { i in
                Capsule()
                    .fill(i <= bars ? Color.white : Color.white.opacity(0.2))
                    .frame(width: 4, height: CGFloat(4 + i * 4))
            }
        }
        .accessibilityLabel("Signal \(bars) von 3")
    }
}
