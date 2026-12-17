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
        if watch.watchLacksApp { return "Upcycle fehlt auf der Watch" }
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
                if watch.watchLacksApp {
                    Text("Öffne auf dem iPhone die App „Watch“, tippe bei Upcycle auf „Installieren“ und öffne Upcycle danach einmal auf der Watch.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            } header: {
                Text("Apple Watch")
            } footer: {
                Text("Watch tragen und entsperren. Zum Start öffnet sich die Watch-App von selbst und das Training landet mit Kalorien und Puls in Apple Health.")
            }

            Section {
                SourceRow(icon: "heart.fill",
                          title: heart.deviceName.isEmpty ? "Brustgurt" : LocalizedStringKey(heart.deviceName),
                          status: LocalizedStringKey(heart.statusText), bpm: heart.bpm, active: heart.isConnected)
                Picker("Gurt", selection: $heart.choice) {
                    Text("Automatisch").tag(String?.none)
                    Text("Keiner").tag(String?.some(HeartRateManager.noStrap))
                    ForEach(heart.nearby) { Text(verbatim: $0.name).tag(String?.some($0.id.uuidString)) }
                }
                .tint(Theme.accent)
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
        .onAppear { heart.browse(true) }
        .onDisappear { heart.browse(false) }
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
            Glyph(icon, size: 24)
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

extension Equipment {
    /// The kind of app the bridge talks to.
    var appTitle: LocalizedStringKey { self == .treadmill ? "Lauf-App" : self == .rower ? "Ruder-App" : "Rad-App" }
    var bridgeTitle: LocalizedStringKey { self == .treadmill ? "Lauf-App-Brücke" : self == .rower ? "Ruder-App-Brücke" : "Rad-App-Brücke" }
    var appNoLimit: LocalizedStringKey {
        self == .treadmill ? "Deine Lauf-App.\nOhne Zeitlimit." : self == .rower ? "Deine Ruder-App.\nOhne Zeitlimit." : "Deine Rad-App.\nOhne Zeitlimit."
    }
    var appPaused: LocalizedStringKey { self == .treadmill ? "Lauf-App pausiert" : self == .rower ? "Ruder-App pausiert" : "Rad-App pausiert" }
    var appUnlock: LocalizedStringKey { self == .treadmill ? "Lauf-App freischalten" : self == .rower ? "Ruder-App freischalten" : "Rad-App freischalten" }
    func appFreeLeft(_ time: String) -> LocalizedStringKey {
        self == .treadmill ? "Lauf-App: noch \(time) gratis" : self == .rower ? "Ruder-App: noch \(time) gratis" : "Rad-App: noch \(time) gratis"
    }
    func appRan(_ minutes: Int, of total: Int) -> LocalizedStringKey {
        self == .treadmill ? "Deine Lauf-App lief \(minutes) von \(total) Minuten."
            : self == .rower ? "Deine Ruder-App lief \(minutes) von \(total) Minuten." : "Deine Rad-App lief \(minutes) von \(total) Minuten."
    }
}

/// "Rad-App" / "Lauf-App" / "Ruder-App": what the bridge does for this machine, that it's optional, and how to pair it.
struct BridgeInfoView: View {
    @ObservedObject var ftms: FTMSPeripheralManager
    @ObservedObject var store: ProStore
    var kind = Equipment.bike
    @AppStorage("bridgeGarminMode") private var garminMode = false

    private var title: LocalizedStringKey { kind.appTitle }

    private var steps: [LocalizedStringKey] {
        switch kind {
        case .treadmill: [
            "Upcycle offen lassen, Laufband verbunden.",
            "Lauf-App öffnen, z. B. MyWhoosh oder Zwift (Laufen), auf iPad, Mac oder Apple TV.",
            "In der App nach einem Laufband oder Laufsensor suchen und Upcycle oder dein Handy wählen.",
            "Loslaufen. Die App stellt die Steigung passend zur Strecke, das Tempo bestimmst du.",
        ]
        case .rower: [
            "Upcycle offen lassen, Rudergerät verbunden.",
            "Ruder-App öffnen, z. B. MyWhoosh (Rudern), auf iPad, Mac oder Apple TV.",
            "In der App nach einem Rudergerät suchen und Upcycle oder dein Handy wählen.",
            "Losrudern. Die App bekommt Schlagzahl, Pace, Strecke und Watt.",
        ]
        default: [
            "Upcycle offen lassen, Bike verbunden.",
            "Rad-App öffnen, z. B. auf iPad, Mac oder Apple TV.",
            "In der App nach einem Smart-Trainer suchen und Upcycle wählen – je nach App als „Upcycle Bike“ oder unter dem Namen deines iPhones. Für Leistung, Trittfrequenz, Steuerung und Puls.",
            "Losfahren. Die App regelt jetzt den Widerstand, z. B. am Berg.",
        ]
        }
    }

    private var how: LocalizedStringKey {
        switch kind {
        case .treadmill: "Upcycle meldet dein Laufband bei Lauf-Apps an. Die App bekommt Tempo, Strecke, Steigung und Puls und kann am Berg die Steigung stellen. Das Tempo stellt nie die App – nur du."
        case .rower: "Upcycle meldet dein Rudergerät bei Ruder-Apps als Standard-Rudergerät an. Die App bekommt Schlagzahl, Pace, Watt und Puls."
        default: "Upcycle meldet dein Bike bei Trainings-Apps als Smart-Trainer an. Die App bekommt Watt, Trittfrequenz und Puls und kann den Widerstand steuern – wie bei einem teuren Smart-Bike."
        }
    }

    private var works: LocalizedStringKey {
        switch kind {
        case .treadmill: "Für Apps mit Bluetooth-Laufband, z. B. MyWhoosh und Zwift. Beta: noch nicht mit jeder App getestet."
        case .rower: "Für Apps mit Bluetooth-Rudergerät, z. B. MyWhoosh. Beta: noch nicht mit jeder App getestet."
        default: "Funktioniert z. B. mit MyWhoosh (kostenlos), Zwift, Rouvy und anderen Apps, die Smart-Trainer per Bluetooth unterstützen."
        }
    }

    private var status: LocalizedStringKey {
        let on = ftms.subscriberCount > 0
        switch kind {
        case .treadmill: return on ? "Lauf-App verbunden" : "Wartet auf eine Lauf-App"
        case .rower: return on ? "Ruder-App verbunden" : "Wartet auf eine Ruder-App"
        default: return on ? "Rad-App verbunden" : "Wartet auf eine Rad-App"
        }
    }

    var body: some View {
        List {
            Section {
                HStack(spacing: 14) {
                    Glyph("antenna.radiowaves.left.and.right", size: 24)
                        .foregroundStyle(ftms.subscriberCount > 0 ? .black : Theme.accent)
                        .frame(width: 42, height: 42)
                        .background(ftms.subscriberCount > 0 ? Theme.accent : Theme.accent.opacity(0.15), in: Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text(status)
                            .font(.system(size: 17, weight: .semibold))
                        Text(kind == .treadmill ? "Sichtbar als „Upcycle Run“ oder unter dem Namen deines iPhones"
                             : kind == .rower ? "Sichtbar als „Upcycle Row“ oder unter dem Namen deines iPhones"
                             : "Sichtbar als „Upcycle Bike“ oder unter dem Namen deines iPhones").font(.caption).foregroundStyle(Theme.dim)
                    }
                }
            } footer: {
                Text("Optional. Upcycle funktioniert auch allein – mit Programmen, Puls und Verlauf.")
            }

            Section("So funktioniert’s") {
                Text(how).font(.subheadline)
                Text(works).font(.subheadline).foregroundStyle(Theme.dim)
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

            if kind == .bike {
                Section {
                    Toggle("Garmin-Modus", isOn: $garminMode).tint(Theme.accent)
                        .onChange(of: garminMode) { ftms.restart() }
                } footer: {
                    Text("Für Garmin-Uhren: Upcycle sendet dann nur Watt und Trittfrequenz, wie ein Leistungsmesser. Auf der Uhr als Leistungssensor hinzufügen. Für Zwift & Co. wieder ausschalten. Findet die Uhr Upcycle nicht: auf der Uhr Sensoren löschen, die früher von diesem iPhone kamen (z. B. aus einer anderen Trainings-App).")
                }
            }

            if !store.isPro {
                Section {
                    Label("Kostenlos \(ProStore.FreeLimit.bridgeMinutes) Minuten pro Tag, mit Pro ohne Limit.", systemImage: "clock")
                        .font(.subheadline).foregroundStyle(Theme.dim)
                }
            }
        }
        .navigationTitle(title)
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
