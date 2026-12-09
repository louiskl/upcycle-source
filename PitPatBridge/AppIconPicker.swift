// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import SwiftUI
import UIKit

/// Pro: own app icon. Icons come from Tools/icon/alternates.mjs (AppIcon-<name> + AppIconPreview/<name>).
enum AppIconChoice: String, CaseIterable, Identifiable {
    case standard = "Default", night = "Night", mono = "Mono", gold = "Gold", ice = "Ice", ember = "Ember"
    var id: Self { self }
    var iconName: String? { self == .standard ? nil : "AppIcon-\(rawValue)" }
    var title: LocalizedStringKey {
        switch self { case .standard: "Lime"; case .night: "Nacht"; case .mono: "Weiß"; case .gold: "Gold"; case .ice: "Eis"; case .ember: "Glut" }
    }

    @MainActor static var current: AppIconChoice {
        allCases.first { $0.iconName == UIApplication.shared.alternateIconName } ?? .standard
    }

    /// Pro ended (trial over, refund): back to the standard icon.
    @MainActor static func resetIfNotPro(_ isPro: Bool) {
        guard !isPro, UIApplication.shared.alternateIconName != nil else { return }
        UIApplication.shared.setAlternateIconName(nil)
    }
}

struct AppIconPicker: View {
    @ObservedObject var store: ProStore
    @State private var current = AppIconChoice.current
    @State private var showPaywall = false

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: UC.Space.s4)], spacing: UC.Space.s4) {
                ForEach(AppIconChoice.allCases) { c in
                    Button { pick(c) } label: {
                        VStack(spacing: 8) {
                            Image("AppIconPreview/\(c.rawValue)").resizable().scaledToFit()
                                .frame(width: 84, height: 84)
                                .clipShape(RoundedRectangle(cornerRadius: 19, style: .continuous))
                                .padding(4)
                                .overlay(RoundedRectangle(cornerRadius: 23, style: .continuous)
                                    .strokeBorder(c == current ? UC.lime : .clear, lineWidth: 3))
                            HStack(spacing: 4) {
                                Text(c.title).font(.subheadline.weight(.semibold)).foregroundStyle(c == current ? UC.lime : UC.ink)
                                if c != .standard && !store.isPro { ProChip() }
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(c == current ? .isSelected : [])
                }
            }
            .padding(UC.Space.s4)
            Text("Eigene App-Icons gehören zu Pro. Endet dein Pro-Test, kommt das Lime-Icon zurück.")
                .font(UC.caption).foregroundStyle(UC.inkMuted).padding(.horizontal, UC.Space.s4)
        }
        .background(UC.ground)
        .navigationTitle("App-Icon")
        .sensoryFeedback(.selection, trigger: current)
        .fullScreenCover(isPresented: $showPaywall) { PaywallView(store: store, reason: .general) }
    }

    private func pick(_ c: AppIconChoice) {
        guard c == .standard || store.isPro else { showPaywall = true; return }
        guard c != current else { return }
        UIApplication.shared.setAlternateIconName(c.iconName) { error in
            if error == nil { Task { @MainActor in current = c } }
        }
    }
}
