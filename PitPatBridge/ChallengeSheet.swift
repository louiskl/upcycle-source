// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import SwiftUI

/// The Winter-Challenge explained: rules, progress, medal and reward. Opens from the start tab tile,
/// from the App Store event (`upcycle://challenge`) and once by itself when the challenge starts.
struct ChallengeSheet: View {
    @ObservedObject var store: ProStore
    @State private var rides = 0
    @State private var showPaywall = false
    @Environment(\.dismiss) private var dismiss

    static let introKey = "winterIntroSeen"
    /// Once, when the challenge is running (`-shot challenge` forces it for screenshots).
    static var introDue: Bool {
        let d = UserDefaults.standard
        if d.string(forKey: "shot") == "challenge" { return true }
        if d.string(forKey: "shot") != nil
            || ["-storeShots", "-appPreview"].contains(where: ProcessInfo.processInfo.arguments.contains) { return false }
        return d.bool(forKey: "didOnboard") && !d.bool(forKey: introKey) && Achievements.winterPhase() == .running
    }

    var body: some View {
        let goal = Achievements.winterRides
        let done = rides >= goal
        let w = Achievements.winterWindow()
        let start = w.start.formatted(.dateTime.day().month(.wide))
        let end = w.end.addingTimeInterval(-1).formatted(.dateTime.day().month(.wide))
        VStack(spacing: UC.Space.s6) {
            Spacer(minLength: 0)
            VStack(spacing: 6) {
                Text("Winter-Challenge").font(UC.display(40)).foregroundStyle(UC.ink)
                Text("\(goal) Trainings vom \(start) bis \(end). Jedes Training ab 5 Minuten zählt.")
                    .font(UC.body).foregroundStyle(UC.inkMuted).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: UC.Space.s6) {
                UCProgressRing(progress: Double(rides) / Double(goal), value: "\(rides)/\(goal)", label: "TRAININGS", size: 130)
                Image("Badges/badge-winter-2026").resizable().frame(width: 130, height: 130)
                    .saturation(done ? 1 : 0).brightness(done ? 0 : -0.2).opacity(done ? 1 : 0.8)
                    .shadow(color: done ? UC.lime.opacity(0.4) : .clear, radius: 24)
            }

            HStack(alignment: .top, spacing: UC.Space.s3) {
                UCIcon(name: "trophy", size: 22).foregroundStyle(UC.lime)
                    .frame(width: 44, height: 44).background(UC.limeSoft, in: RoundedRectangle(cornerRadius: UC.Radius.sm))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Deine Belohnung").font(UC.headline).foregroundStyle(UC.ink)
                    Text(store.ownsPro ? "Die Winter-Medaille für deine Sammlung."
                                       : "Die Winter-Medaille – und 7 Tage lang Pro zum halben Preis.")
                        .font(UC.caption).foregroundStyle(UC.inkMuted).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .ucCard(UC.Radius.md)

            Spacer(minLength: 0)
            if done && store.winterOfferActive {
                Button { showPaywall = true } label: {
                    Group {
                        if let price = store.winterProduct?.displayPrice { Text("Pro für \(price)") } else { Text("Pro freischalten") }
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(UCPrimaryButtonStyle())
            } else {
                Button { dismiss() } label: { Text(Achievements.winterPhase() == .running && !done ? "Los geht's" : "Weiter").frame(maxWidth: .infinity) }
                    .buttonStyle(UCPrimaryButtonStyle())
            }
        }
        .padding(UC.Space.s6)
        .frame(maxWidth: 560)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(UC.ground)
        .preferredColorScheme(.dark)
        .fullScreenCover(isPresented: $showPaywall) { PaywallView(store: store, reason: .winter) }
        .task {
            UserDefaults.standard.set(true, forKey: Self.introKey)
            rides = await Task.detached(priority: .userInitiated) { Achievements.evaluate(RideStore.all()).stats.winterRides }.value
            #if DEBUG
            if ProcessInfo.processInfo.arguments.contains("-winterOffer") { rides = Achievements.winterRides }
            #endif
            await store.refreshWinterOffer()
        }
    }
}
