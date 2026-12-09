// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import SwiftUI

/// Connection and data diagnostics, plus devices no driver handles yet (issue #7).
/// Opened from the ride menu and from the bike orb on the start screen, so riders whose
/// bike isn't recognised can still reach it.
struct DiagnosticsView: View {
    @ObservedObject var bike: BikeManager
    @ObservedObject var ftms: FTMSPeripheralManager
    @ObservedObject var heart: HeartRateManager
    @ObservedObject var watch: WatchLink

    var body: some View {
        NavigationStack {
            List {
                Section("Verbindungen") {
                    DiagRow(label: "Bike", value: bike.isConnected ? String(localized: "verbunden") : bike.statusText)
                    DiagRow(label: "Treiber", value: bike.driverName + (bike.isBetaDriver ? " (Beta)" : "")
                            + (bike.capabilities.measuresPower ? String(localized: " · echte Watt") : String(localized: " · Watt geschätzt")))
                    DiagRow(label: "Pulsgurt", value: heart.isConnected ? heart.deviceName : heart.statusText)
                    DiagRow(label: "Apple Watch", value: "\(watch.watchState?.rawValue ?? "–") · \(watch.isReachable ? String(localized: "erreichbar") : String(localized: "nicht erreichbar"))")
                    DiagRow(label: "Watch-Status", value: watch.diagnostics)
                    DiagRow(label: "Rad-App", value: ftms.subscriberCount > 0 ? String(localized: "verbunden") : String(localized: "nicht verbunden"))
                }
                Section("Daten") {
                    DiagRow(label: "Bike → App", value: String(localized: "\(bike.packetsReceived) Pakete"))
                    DiagRow(label: "App → Rad-App",
                            value: String(localized: "\(ftms.notificationsSent) gesendet · \(ftms.notificationsDropped) verworfen"))
                    DiagRow(label: "Puls → Rad-App", value: String(localized: "\(ftms.heartRateSent) gesendet"))
                    DiagRow(label: "Abonnierte Kanäle",
                            value: ftms.subscribedChannels.isEmpty ? String(localized: "keine") : ftms.subscribedChannels.joined(separator: ", "))
                    DiagRow(label: "Letzter Steuerbefehl", value: ftms.lastControlPointCommand)
                    DiagRow(label: "Widerstand Ist/Soll", value: "\(bike.resistance) / \(bike.targetResistance)")
                    DiagRow(label: "Letztes Bike-Paket", value: bike.lastRawPacket)
                }
                Section {
                    if bike.unknownFitnessDevices.isEmpty {
                        Text("Keine gefunden").foregroundStyle(.secondary)
                    } else {
                        ForEach(bike.unknownFitnessDevices, id: \.self) { device in
                            Text(device).font(.caption.monospaced()).textSelection(.enabled)
                        }
                        ShareLink("Geräteliste teilen", item: bike.unknownFitnessDevices.joined(separator: "\n"))
                    }
                } header: {
                    Text("Unbekannte Fitnessgeräte")
                } footer: {
                    Text("Geräte, die wie ein Trainingsgerät aussehen, für die Upcycle aber noch keinen Treiber hat. Schick uns die Liste, dann können wir dein Gerät ergänzen.")
                }
            }
            .navigationTitle("Diagnose")
            .navigationBarTitleDisplayMode(.inline)
        }
        .preferredColorScheme(.dark)
        .presentationDetents([.medium, .large])
    }
}
