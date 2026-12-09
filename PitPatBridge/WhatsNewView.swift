// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import SwiftUI

/// Shown once after an update that brings news. Bump `version` and `items` per release with news;
/// new users never see it (onboarding marks it seen).
struct WhatsNewView: View {
    static let version = "1.0.1"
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
        .init(icon: "time", title: "Winter-Challenge",
              text: "20 Trainings vom 14. Dezember bis 6. Januar – mit eigener Medaille. Dein Stand steht auf dem Start-Tab."),
        .init(icon: "trophy", title: "Medaillen", text: "29 Medaillen für Trainings, Kilometer, Serien und mehr – auch für deine bisherigen Trainings."),
        .init(icon: "calendar", title: "Wochenziel und Serie", text: "Leg fest, wie oft du pro Woche trainieren willst, und halte deine Serie."),
        .init(icon: "distance", title: "Meilensteine und Zwischenzeiten",
              text: "Nach jedem Kilometer deine Zwischenzeit, dazu kurze Meldungen alle 10 Minuten – auch auf der Apple Watch."),
        .init(icon: "watch", title: "Einstellungen auf der Apple Watch",
              text: "Vibrationen, Krone und Startseite einstellen – direkt auf der Uhr oder am iPhone."),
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
