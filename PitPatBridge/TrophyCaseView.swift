// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import SwiftUI

extension Achievement {
    /// Localized via fixed keys (`medal.<id>.name/.how` in Localizable.xcstrings) so plurals stay right per language.
    var name: String { NSLocalizedString("medal.\(id).name", comment: "Medal name") }
    var how: String { NSLocalizedString("medal.\(id).how", comment: "How to earn the medal") }
    var tierColor: Color {
        switch tier { case .bronze: UC.Medal.bronze; case .silver: UC.Medal.silver; case .gold: UC.Medal.gold; case .lime: UC.lime }
    }
    var section: LocalizedStringKey {
        switch kind {
        case .rides, .km, .hours, .nonstop, .runs, .runKm, .rows, .rowKm: "Meilensteine"
        case .streak: "Serien"
        case .winter: "Challenges"
        default: "Besonderes"
        }
    }
}

/// The "Erfolge" tab: every medal, earned ones with their date, the rest grey with progress.
struct TrophyCaseView: View {
    @State private var result = Achievements.Result()
    @State private var selected: Achievement?
    @AppStorage("weeklyGoal") private var weeklyGoal = 3

    private let sections: [LocalizedStringKey] = ["Meilensteine", "Serien", "Besonderes", "Challenges"]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: UC.Space.s8) {
                    header
                    ForEach(sections.indices, id: \.self) { i in
                        let items = Achievements.all.filter { $0.section == sections[i] && Achievements.visible($0, result.stats) }
                        VStack(alignment: .leading, spacing: UC.Space.s4) {
                            Text(sections[i]).ucLabel()
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: UC.Space.s3, alignment: .top)],
                                      spacing: UC.Space.s6) {
                                ForEach(items) { a in
                                    Button { selected = a } label: { cell(a) }.buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, UC.Space.s4)
                .padding(.bottom, UC.Space.s12)
            }
            .background(UC.ground)
            .navigationTitle("Erfolge")
            .sheet(item: $selected) { MedalDetailView(achievement: $0, result: result).presentationDetents([.medium]) }
            .task { await reload() }
        }
    }

    private var header: some View {
        let earned = result.unlocked.count
        let total = Achievements.all.filter { Achievements.visible($0, result.stats) }.count
        return HStack(spacing: UC.Space.s4) {
            UCProgressRing(progress: Double(earned) / Double(total), value: "\(earned)",
                           label: "MEDAILLEN", size: 96)
            VStack(alignment: .leading, spacing: 4) {
                Text("\(earned) von \(total) Medaillen").font(UC.headline).foregroundStyle(UC.ink)
                Text("\(result.stats.rides) Trainings · \(Units.distanceText(result.stats.km)) \(Units.distanceUnit)")
                    .font(UC.caption).foregroundStyle(UC.inkMuted)
            }
            Spacer(minLength: 0)
        }
        .ucCard(UC.Radius.lg)
        .padding(.top, UC.Space.s2)
    }

    private func cell(_ a: Achievement) -> some View {
        let p = Achievements.progress(a, result.stats)
        let date = result.unlocked[a.id]
        return UCMedalView(id: a.id, name: LocalizedStringKey(a.name),
                           detail: date.map { $0.formatted(.dateTime.day().month(.abbreviated)) } ?? progressText(a, p),
                           progress: date == nil ? min(1, p.value / p.target) : nil, tier: a.tierColor, size: 96)
    }

    private func reload() async {
        let goal = weeklyGoal
        result = await Task.detached(priority: .userInitiated) { Achievements.evaluate(RideStore.all(), weeklyGoal: goal) }.value
    }
}

func progressText(_ a: Achievement, _ p: (value: Double, target: Double)) -> String {
    switch a.kind {
    case .km, .runKm, .rowKm: "\(Int(p.value)) / \(Int(p.target)) km"
    case .hours: "\(Int(p.value)) / \(Int(p.target)) h"
    case .nonstop: "\(Int(p.value)) / \(Int(p.target)) min"
    case .rides, .streak, .winter, .allPrograms, .runs, .rows: "\(Int(p.value)) / \(Int(p.target))"
    default: ""
    }
}

/// Tap on a medal: big art, what it's for, when it was earned or how far along.
struct MedalDetailView: View {
    let achievement: Achievement
    let result: Achievements.Result

    var body: some View {
        let p = Achievements.progress(achievement, result.stats)
        let date = result.unlocked[achievement.id]
        VStack(spacing: UC.Space.s3) {
            Image("Badges/badge-\(achievement.id)").resizable().frame(width: 190, height: 190)
                .saturation(date == nil ? 0 : 1).brightness(date == nil ? -0.35 : 0).opacity(date == nil ? 0.55 : 1)
                .shadow(color: date == nil ? .clear : achievement.tierColor.opacity(0.45), radius: 30)
            Text(achievement.name).font(UC.display(34)).foregroundStyle(UC.ink)
            Text(achievement.how).font(UC.body).foregroundStyle(UC.inkMuted).multilineTextAlignment(.center)
            if let date {
                Text(String(format: NSLocalizedString("Erreicht am %@", comment: ""), date.formatted(date: .long, time: .omitted)))
                    .font(UC.caption).foregroundStyle(achievement.tierColor)
            } else {
                ProgressView(value: min(1, p.value / p.target)).tint(achievement.tierColor).frame(width: 200)
                Text(progressText(achievement, p).isEmpty ? NSLocalizedString("Noch nicht erreicht", comment: "") : progressText(achievement, p))
                    .font(UC.caption).monospacedDigit().foregroundStyle(UC.inkMuted)
            }
        }
        .padding(UC.Space.s6)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(UC.ground)
        .presentationBackground(UC.ground)
    }
}

/// Top of the ride summary when the ride earned medals: the first one spins in, the rest follow as chips.
struct MedalRevealView: View {
    let ids: [String]
    @State private var shown = false

    var body: some View {
        let medals = ids.compactMap { id in Achievements.all.first { $0.id == id } }
        if let first = medals.first {
            VStack(spacing: UC.Space.s2) {
                Text(medals.count > 1 ? "Neue Medaillen" : "Neue Medaille").ucLabel(UC.lime)
                Image("Badges/badge-\(first.id)").resizable().frame(width: 200, height: 200)
                    .shadow(color: first.tierColor.opacity(0.5), radius: shown ? 36 : 0)
                    .rotation3DEffect(.degrees(shown ? 0 : 200), axis: (x: 0, y: 1, z: 0), perspective: 0.6)
                    .scaleEffect(shown ? 1 : 0.4)
                    .opacity(shown ? 1 : 0)
                Text(first.name).font(UC.display(34)).foregroundStyle(UC.ink)
                Text(first.how).font(UC.caption).foregroundStyle(UC.inkMuted).multilineTextAlignment(.center)
                if medals.count > 1 {
                    HStack(spacing: -8) {
                        ForEach(medals.dropFirst()) { Image("Badges/badge-\($0.id)").resizable().frame(width: 44, height: 44) }
                    }
                    .padding(.top, 4)
                    .opacity(shown ? 1 : 0)
                }
            }
            .padding(.top, UC.Space.s6)
            .accessibilityElement(children: .combine)
            .sensoryFeedback(.success, trigger: shown)
            .task {
                try? await Task.sleep(for: .seconds(0.25))
                withAnimation(.spring(duration: 1.1, bounce: 0.35)) { shown = true }
            }
        }
    }
}
