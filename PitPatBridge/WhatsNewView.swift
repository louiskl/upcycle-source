// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import SwiftUI

/// Shown once after an update that brings news. Bump `version` and `items` per release with news;
/// new users never see it (onboarding marks it seen).
struct WhatsNewView: View {
    static let version = "1.1"
    static let key = "whatsNewSeen"

    /// Already onboarded, hasn't seen this version's news, no screenshot/preview run (`-shot whatsnew` forces it).
    static var isDue: Bool {
        let d = UserDefaults.standard
        if d.string(forKey: "shot") == "whatsnew" { return true }
        if d.string(forKey: "shot") != nil
            || ["-storeShots", "-appPreview"].contains(where: ProcessInfo.processInfo.arguments.contains) { return false }
        return d.bool(forKey: "didOnboard") && d.string(forKey: key) != version
    }

    private struct Item: Identifiable {
        let icon: String, title: LocalizedStringKey, text: LocalizedStringKey
        var id: String { icon }
    }

    private let items: [Item] = [
        .init(icon: "sparkle", title: "Sprach-Coach",
              text: "Sagt dir Abschnitte, Halbzeit und Meilensteine an. Mit Pro in den Einstellungen einschalten."),
        .init(icon: "share", title: "Training als Bild teilen", text: "Dein Training als fertiges Bild, direkt aus der Zusammenfassung oder dem Verlauf."),
        .init(icon: "history", title: "Sicherung in iCloud", text: "Neues iPhone? Deine Trainings und Medaillen kommen von selbst zurück."),
        .init(icon: "target", title: "Start mit Siri", text: "Sag „Starte mein Training mit Upcycle“ und steig auf."),
        .init(icon: "resistance", title: "Passt zu deinem Bike",
              text: "Höchste Stufe und Watt lassen sich an die Anzeige deines Geräts angleichen."),
    ]

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: UC.Space.s6) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Neu in Upcycle \(Self.version)").ucLabel(UC.lime)
                Text("Was ist neu").font(UC.display(40)).foregroundStyle(UC.ink)
            }
            .padding(.top, UC.Space.s8)
            ForEach(items) { item in
                HStack(alignment: .top, spacing: UC.Space.s4) {
                    UCIcon(name: item.icon, size: 26).foregroundStyle(UC.lime)
                        .frame(width: 48, height: 48).background(UC.limeSoft, in: RoundedRectangle(cornerRadius: UC.Radius.sm))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title).font(UC.headline).foregroundStyle(UC.ink)
                        Text(item.text).font(UC.caption).foregroundStyle(UC.inkMuted).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            Spacer(minLength: 0)
            Button { dismiss() } label: { Text("Weiter").frame(maxWidth: .infinity) }.buttonStyle(UCPrimaryButtonStyle())
        }
        .padding(UC.Space.s6)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(UC.ground)
        .preferredColorScheme(.dark)
        .onDisappear { UserDefaults.standard.set(Self.version, forKey: Self.key) }
    }
}
