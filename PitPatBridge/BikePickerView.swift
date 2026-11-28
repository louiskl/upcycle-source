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

    var body: some View {
        NavigationStack {
            List {
                Section {
                    if bike.candidates.isEmpty, !bike.isDemo { SearchingRow() }
                    ForEach(bike.candidates) { c in
                        Button { bike.connect(to: c.id) } label: { BikeCandidateRow(candidate: c, bike: bike) }
                            .buttonStyle(.plain)
                    }
                } footer: {
                    if bike.candidates.contains(where: \.isBeta) {
                        Text("Beta: Protokoll umgesetzt, aber noch nicht an einem echten Bike bestätigt.")
                    }
                }

                Section {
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
                } footer: {
                    Text("Bike fehlt oder spinnt? Schick uns einen Bericht, dann bauen wir es ein.")
                }
            }
            .navigationTitle("Bike wählen")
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
    var body: some View {
        HStack(spacing: 12) {
            ProgressView()
            Text("Suche … kurz in die Pedale treten, dann wacht das Bike auf.")
                .foregroundStyle(Theme.dim)
        }
    }
}

/// "Ohne Bike ausprobieren" / "Demo beenden".
struct DemoRow: View {
    @ObservedObject var bike: BikeManager

    var body: some View {
        Button {
            bike.isDemo ? bike.stopDemo() : bike.startDemo()
        } label: {
            HStack(spacing: 14) {
                Image(systemName: bike.isDemo ? "xmark" : "sparkles")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(Theme.time)
                    .frame(width: 42, height: 42)
                    .background(Theme.time.opacity(0.15), in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(bike.isDemo ? "Demo beenden" : "Ohne Bike ausprobieren")
                        .font(.system(size: 17, weight: .semibold))
                    if !bike.isDemo {
                        Text("Simuliertes Bike, nichts wird gespeichert").font(.caption).foregroundStyle(Theme.dim)
                    }
                }
                Spacer()
                if bike.isDemo {
                    Label("Aktiv", systemImage: "checkmark.circle.fill").font(.caption.bold()).foregroundStyle(Theme.time)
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
            Image(systemName: "figure.indoor.cycle")
                .font(.system(size: 18, weight: .bold))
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
