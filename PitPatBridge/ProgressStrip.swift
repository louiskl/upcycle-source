// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import SwiftUI

/// Start tab, under the greeting: weekly goal and (in season) the Winter-Challenge as two small tiles
/// in one row – the screen keeps room for connections, training and START without scrolling.
/// Weekly goal tap → set the goal. Challenge tap → its reward (Pro at half price) when earned.
struct ProgressStrip: View {
    @ObservedObject var store: ProStore
    @AppStorage("weeklyGoal") private var goal = 3
    @State private var week = (rides: 0, streak: 0)
    @State private var winterRides = 0
    @State private var phase = Achievements.winterPhase()
    @State private var showGoal = false
    @State private var showChallenge = false

    private var showsChallenge: Bool { phase != .hidden || store.winterOfferActive }

    var body: some View {
        HStack(spacing: 10) {
            Button { showGoal = true } label: {
                Tile(progress: Double(week.rides) / Double(goal), ring: "\(week.rides)/\(goal)", title: "Wochenziel",
                     detail: week.rides >= goal ? "Geschafft" : "\(week.rides) von \(goal) Fahrten",
                     extra: week.streak > 0 ? "Serie: \(week.streak)" : nil)
            }
            .accessibilityHint("Wochenziel ändern")
            if showsChallenge { challenge }
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $showGoal) { GoalSheet(goal: $goal).presentationDetents([.height(260)]) }
        .sheet(isPresented: $showChallenge) { ChallengeSheet(store: store) }
        .task(id: goal) { await reload() }
    }

    private var challenge: some View {
        let target = Achievements.winterRides
        let done = winterRides >= target
        let start = Achievements.winterWindow().start.formatted(.dateTime.day().month(.abbreviated))
        let detail: LocalizedStringKey = done ? "Geschafft" : phase == .upcoming ? "Ab \(start)" : "\(winterRides) von \(target) Fahrten"
        return Button { showChallenge = true } label: {
            Tile(progress: Double(winterRides) / Double(target), ring: "\(winterRides)", title: "Challenge", detail: detail)
        }
        .accessibilityHint("Regeln und Belohnung")
    }

    private func reload() async {
        let g = goal
        let (w, winter) = await Task.detached(priority: .userInitiated) {
            let rides = RideStore.all()
            return (Achievements.week(rides, goal: g), Achievements.evaluate(rides).stats.winterRides)
        }.value
        week = w
        winterRides = winter
        phase = Achievements.winterPhase()
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-winterOffer") { winterRides = Achievements.winterRides }
        #endif
        await store.refreshWinterOffer()
    }
}

/// One tile: small ring, title, one line of progress, optional extra line (streak, offer).
private struct Tile: View {
    let progress: Double
    let ring: String
    let title: LocalizedStringKey
    let detail: LocalizedStringKey
    var extra: LocalizedStringKey?

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                Circle().stroke(.white.opacity(0.1), lineWidth: 5)
                Circle().trim(from: 0, to: max(0.001, min(progress, 1)))
                    .stroke(Theme.accent, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text(ring).font(UC.display(15, .bold)).monospacedDigit().foregroundStyle(.white)
                    .lineLimit(1).minimumScaleFactor(0.6).padding(.horizontal, 6)
            }
            .frame(width: 44, height: 44)
            .animation(.smooth(duration: 0.6), value: progress)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                    .minimumScaleFactor(0.7).allowsTightening(true)
                Text(detail).font(.caption).foregroundStyle(Theme.dim)
                if let extra {
                    Text(extra).font(.caption).foregroundStyle(Theme.dim)
                }
            }
            .lineLimit(1).minimumScaleFactor(0.75)
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 76)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: UC.Radius.md, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: UC.Radius.md, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

struct GoalSheet: View {
    @Binding var goal: Int

    var body: some View {
        VStack(alignment: .leading, spacing: UC.Space.s4) {
            Text("Wochenziel").font(UC.title).foregroundStyle(UC.ink)
            Stepper(value: $goal, in: 1...7) {
                Text("Fahrten pro Woche: \(goal)").font(UC.headline).monospacedDigit().foregroundStyle(UC.ink)
            }
            Text("Zählt für deine Serie und die Serien-Medaillen.").font(UC.caption).foregroundStyle(UC.inkMuted)
        }
        .padding(UC.Space.s6)
        .frame(maxHeight: .infinity, alignment: .top)
        .presentationBackground(UC.ground)
        .preferredColorScheme(.dark)
        .sensoryFeedback(.selection, trigger: goal)
    }
}
