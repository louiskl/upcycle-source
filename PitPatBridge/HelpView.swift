// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import MessageUI
import SwiftUI

/// Hilfe & FAQ: the questions riders actually ask, short answers, and "Problem melden" with a
/// diagnostics report (no health data).
struct HelpView: View {
    @ObservedObject var bike: BikeManager
    @ObservedObject var ftms: FTMSPeripheralManager
    @ObservedObject var watch: WatchLink

    private let faq: [(q: LocalizedStringKey, a: LocalizedStringKey)] = [
        ("Mein Gerät wird nicht gefunden",
         "Kurz treten, rudern oder das Laufband einschalten, damit es aufwacht. Die Hersteller-App muss geschlossen sein, denn viele Geräte erlauben nur eine Verbindung. Dann auf den Geräte-Kreis tippen und dein Gerät wählen. Steht es unter „Noch nicht unterstützt“, schick uns einen Bericht."),
        ("Adapter wie NPE CABLE liefert keine Werte",
         "Manche Adapter senden erst, wenn am Gerät ein Training läuft. Beim NPE CABLE z. B. am Gerät „Watt-Training“ oder „HF-Training“ starten (nicht Quick Start), dann in Upcycle verbinden."),
        ("Warum steht „≈ Watt“?",
         "Die meisten Heimtrainer messen keine Leistung. Upcycle schätzt sie aus Widerstand × Trittfrequenz. Unter ⋯ → Deine Leistung kannst du sie mit einem echten Messwert kalibrieren."),
        ("Was macht Auto-Watt?",
         "Du gibst eine Wattzahl vor, z. B. 150 W. Upcycle stellt den Widerstand dann laufend so nach, dass du diese Leistung hältst: langsamer treten wird schwerer, schneller leichter. Die Zielwatt änderst du mit einem Wisch über den Ring. Geht nur bei Geräten, deren Widerstand die App steuern kann – bei Bikes mit reinem Hebel oder Drehknopf fehlt der Knopf."),
        ("Mit Zwift, MyWhoosh oder Rouvy fahren",
         "Upcycle offen lassen. In der Rad-App nach einem Smart-Trainer suchen und das Upcycle-Gerät für Leistung, Trittfrequenz, Steuerung und Puls wählen."),
        ("Puls von der Apple Watch",
         "Watch tragen und entsperren. Die Watch-App öffnet sich von selbst. Erscheint ein durchgestrichenes Herz, fehlt der Health-Zugriff: Health-App → Profil → Apps → Upcycle."),
        ("Was bedeutet „Beta“?",
         "Das Protokoll ist umgesetzt, aber noch nicht an einem echten Gerät bestätigt. Funktioniert etwas nicht, hilft uns dein Bericht."),
        ("Pro auf einem neuen Gerät",
         "Auf dem Startbildschirm auf PRO tippen → Käufe wiederherstellen. Der Kauf gilt für deine Apple-ID, Familienfreigabe inklusive."),
        ("Trainings auf Strava & Co.",
         "Upcycle speichert jedes Training in Apple Health. Strava holt aus Health von selbst nur Trainings der Apple-Trainings-App – für Upcycle-Fahrten lädt eine App wie HealthFit sie automatisch hoch. Oder im Verlauf ein Training lange drücken → FIT oder TCX teilen und bei Strava, Garmin & Co. importieren."),
        ("Wo liegen meine Daten?",
         "Auf deinem iPhone, als Kopie in deiner eigenen iCloud (abschaltbar in den Einstellungen) und, wenn du willst, in Apple Health. Nach Strava geht nur, was du selbst hochlädst. Kein Konto, kein Tracking."),
    ]

    var body: some View {
        List {
            Section {
                ForEach(faq.indices, id: \.self) { i in
                    let item = faq[i]
                    DisclosureGroup(item.q) {
                        Text(item.a).font(.subheadline).foregroundStyle(.secondary).padding(.vertical, 4)
                    }
                }
            }

            Section {
                ReportButton(bike: bike, ftms: ftms, watch: watch)
            } footer: {
                Text("Enthält Gerät, Verbindung und App-Version, keine Gesundheitsdaten.")
            }

            Section {
                Link(destination: URL(string: "https://apps.apple.com/app/id6839647573?action=write-review")!) {
                    Label("Upcycle bewerten", systemImage: "star")
                }
            } footer: {
                Text("Eine Bewertung im App Store hilft anderen, Upcycle zu finden. Danke!")
            }

            if !AppLinks.privacyURL.isEmpty || !AppLinks.imprintURL.isEmpty {
                Section {
                    if let url = URL(string: AppLinks.privacyURL), !AppLinks.privacyURL.isEmpty {
                        Link("Datenschutz", destination: url)
                    }
                    if let url = URL(string: AppLinks.imprintURL), !AppLinks.imprintURL.isEmpty {
                        Link("Impressum", destination: url)
                    }
                }
            }

            // Credit where it's due: most bike protocols build on QZ's open-source reverse engineering.
            Section {
                Link(destination: URL(string: "https://github.com/cagnulein/qdomyos-zwift")!) {
                    Text(verbatim: "qdomyos-zwift (QZ) – Roberto Viola")
                }
            } header: {
                Text("Danksagung")
            } footer: {
                Text("Viele Geräte-Protokolle in Upcycle beruhen auf der Open-Source-Arbeit von qdomyos-zwift. Danke!")
            }

            Section {
                LabeledContent("Version", value: AppLinks.version)
            }
        }
        .navigationTitle("Hilfe")
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// "Problem melden": mail (or share sheet) with the diagnostics report, no health data.
/// Used in Help and right in the bike picker, where a missing or misbehaving bike shows up.
struct ReportButton: View {
    @ObservedObject var bike: BikeManager
    @ObservedObject var ftms: FTMSPeripheralManager
    @ObservedObject var watch: WatchLink
    @State private var showMail = false

    var body: some View {
        let report = DiagnosticsReport.current(bike: bike, ftms: ftms, watch: watch).text
        Group {
            if !AppLinks.supportEmail.isEmpty, MFMailComposeViewController.canSendMail() {
                Button { showMail = true } label: { Label("Problem melden", systemImage: "envelope") }
            } else {
                ShareLink(item: report) { Label("Problem melden", systemImage: "square.and.arrow.up") }
            }
        }
        .foregroundStyle(Theme.accent)
        .sheet(isPresented: $showMail) {
            MailView(to: AppLinks.supportEmail, subject: "Upcycle: \(bike.isConnected ? bike.driverName : "Problem")",
                     body: "\n\n---\n" + report)
                .ignoresSafeArea()
        }
    }
}

/// System mail composer.
private struct MailView: UIViewControllerRepresentable {
    let to: String
    let subject: String
    let body: String
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> MFMailComposeViewController {
        let vc = MFMailComposeViewController()
        vc.setToRecipients([to])
        vc.setSubject(subject)
        vc.setMessageBody(body, isHTML: false)
        vc.mailComposeDelegate = context.coordinator
        return vc
    }

    func updateUIViewController(_ vc: MFMailComposeViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(dismiss: dismiss) }

    final class Coordinator: NSObject, MFMailComposeViewControllerDelegate {
        let dismiss: DismissAction
        init(dismiss: DismissAction) { self.dismiss = dismiss }
        func mailComposeController(_ controller: MFMailComposeViewController,
                                   didFinishWith result: MFMailComposeResult, error: Error?) {
            dismiss()
        }
    }
}
