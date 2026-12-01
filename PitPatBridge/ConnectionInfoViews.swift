// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import SwiftUI

/// "Puls": where the heart rate comes from - Apple Watch or a Bluetooth strap.
/// Used as a sheet from the home orb and pushed from Settings → Verbindungen.
struct PulseView: View {
    @ObservedObject var heart: HeartRateManager
    @ObservedObject var watch: WatchLink

    private var watchStatus: LocalizedStringKey {
        if watch.bpm > 0 { return "Misst gerade" }
        if !watch.isPaired { return "Keine Apple Watch gekoppelt" }
        if watch.watchState == .ready || watch.watchState == .running { return "Watch-App ist bereit" }
        return "Watch-App ist zu"
    }

    var body: some View {
        List {
            Section {
                SourceRow(icon: "applewatch", title: "Apple Watch", status: watchStatus,
                          bpm: watch.bpm, active: !heart.isConnected && watch.bpm > 0)
                if watch.isPaired, watch.watchState != .ready, watch.watchState != .running {
                    Button("Watch-App öffnen", systemImage: "arrow.up.forward.app") { watch.openWatchApp() }
                        .foregroundStyle(Theme.accent)
                }
            } header: {
                Text("Apple Watch")
            } footer: {
                Text("Watch tragen und entsperren. Zum Start öffnet sich die Watch-App von selbst und die Fahrt landet mit Kalorien und Puls in Apple Health.")
            }

            Section {
                SourceRow(icon: "heart.fill",
                          title: heart.deviceName.isEmpty ? "Brustgurt" : LocalizedStringKey(heart.deviceName),
                          status: LocalizedStringKey(heart.statusText), bpm: heart.bpm, active: heart.isConnected)
            } header: {
                Text("Bluetooth-Pulsgurt")
            } footer: {
                Text("Jeder Gurt mit Bluetooth geht. Anlegen, Elektroden kurz anfeuchten – Upcycle verbindet ihn von selbst. Er darf nicht gleichzeitig mit einer anderen App verbunden sein.")
            }

            Section {
                Label("Ist ein Gurt verbunden, nimmt Upcycle den Gurt, sonst die Watch. Ohne Puls geht es auch – dann fehlen nur Puls und genauere Kalorien.",
                      systemImage: "info.circle")
                    .font(.subheadline).foregroundStyle(Theme.dim)
            }
        }
        .navigationTitle("Puls")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct SourceRow: View {
    let icon: String
    let title: LocalizedStringKey
    let status: LocalizedStringKey
    let bpm: Int
    let active: Bool

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(active ? .black : Theme.heart)
                .frame(width: 42, height: 42)
                .background(active ? Theme.heart : Theme.heart.opacity(0.15), in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 17, weight: .semibold))
                Text(status).font(.caption).foregroundStyle(Theme.dim)
            }
            Spacer()
            if bpm > 0 {
                Text("\(bpm)").font(Theme.number(26)).monospacedDigit()
                Text("BPM").font(Theme.label(11)).foregroundStyle(Theme.heart)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// "Rad-App": what the bridge does, that it's optional, and how to pair it.
struct BridgeInfoView: View {
    @ObservedObject var ftms: FTMSPeripheralManager
    @ObservedObject var store: ProStore

    private let steps: [LocalizedStringKey] = [
        "Upcycle offen lassen, Bike verbunden.",
        "Rad-App öffnen, z. B. auf iPad, Mac oder Apple TV.",
        "In der App nach einem Smart-Trainer suchen und Upcycle wählen – je nach App als „Upcycle Bike“ oder unter dem Namen deines iPhones. Für Leistung, Trittfrequenz, Steuerung und Puls.",
        "Losfahren. Die App regelt jetzt den Widerstand, z. B. am Berg.",
    ]

    var body: some View {
        List {
            Section {
                HStack(spacing: 14) {
                    Image(systemName: "antenna.radiowaves.left.and.right")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(ftms.subscriberCount > 0 ? .black : Theme.accent)
                        .frame(width: 42, height: 42)
                        .background(ftms.subscriberCount > 0 ? Theme.accent : Theme.accent.opacity(0.15), in: Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ftms.subscriberCount > 0 ? "Rad-App verbunden" : "Wartet auf eine Rad-App")
                            .font(.system(size: 17, weight: .semibold))
                        Text("Sichtbar als „Upcycle Bike“ oder unter dem Namen deines iPhones").font(.caption).foregroundStyle(Theme.dim)
                    }
                }
            } footer: {
                Text("Optional. Upcycle funktioniert auch allein – mit Programmen, Puls und Verlauf.")
            }

            Section("So funktioniert’s") {
                Text("Upcycle meldet dein Bike bei Trainings-Apps als Smart-Trainer an. Die App bekommt Watt, Trittfrequenz und Puls und kann den Widerstand steuern – wie bei einem teuren Smart-Bike.")
                    .font(.subheadline)
                Text("Funktioniert z. B. mit MyWhoosh (kostenlos), Zwift, Rouvy und anderen Apps, die Smart-Trainer per Bluetooth unterstützen.")
                    .font(.subheadline).foregroundStyle(Theme.dim)
            }

            Section("Anleitung") {
                ForEach(steps.indices, id: \.self) { i in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text("\(i + 1)").font(Theme.label(14)).foregroundStyle(.black)
                            .frame(width: 24, height: 24).background(Theme.accent, in: Circle())
                        Text(steps[i]).font(.subheadline)
                    }
                }
            }

            if !store.isPro {
                Section {
                    Label("Kostenlos \(ProStore.FreeLimit.bridgeMinutes) Minuten pro App-Start, mit Pro ohne Limit.", systemImage: "clock")
                        .font(.subheadline).foregroundStyle(Theme.dim)
                }
            }
        }
        .navigationTitle("Rad-App")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Wraps a pushed info view so it also works as a sheet from the home screen.
struct InfoSheet<Content: View>: View {
    @ViewBuilder let content: Content
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            content.toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } }
            }
        }
        .preferredColorScheme(.dark)
        .presentationDetents([.large])
    }
}
