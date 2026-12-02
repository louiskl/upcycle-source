// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import SwiftUI
import Charts
import StoreKit

/// Shown right after a ride: confetti, the numbers rolling up, a power curve, then details.
/// The proudest moment of a session - so it also carries a new record and, for free riders,
/// a quiet look at Pro (never a blocking sheet).
struct RideSummaryView: View {
    let ride: Ride
    @ObservedObject var store: ProStore
    let onClose: () -> Void

    @State private var revealed = false
    @State private var showPaywall = false
    /// Best max power of all *earlier* rides; nil when there's nothing to compare with.
    @State private var previousBest: Int?
    @Environment(\.requestReview) private var requestReview

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                RadialGradient(colors: [Theme.accent.opacity(0.25), .clear], center: .top, startRadius: 0, endRadius: 480)
                    .ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 22) {
                        if let badges = ride.badges, !badges.isEmpty {
                            MedalRevealView(ids: badges)
                        } else {
                            Glyph("trophy.fill", size: 72)
                                .foregroundStyle(Theme.accent)
                                .shadow(color: Theme.accent.opacity(0.5), radius: 20)
                                .symbolEffect(.bounce, value: revealed)
                                .padding(.top, 24)
                        }
                        VStack(spacing: 4) {
                            Text("Stark gefahren!").font(UC.display(44))
                            Text(ride.name).font(.subheadline).foregroundStyle(Theme.dim)
                        }
                        if let best = previousBest, ride.maxWatts > best, revealed {
                            Label("Neuer Rekord: \(ride.maxWatts) W", glyph: "bolt.fill")
                                .font(Theme.label(15)).foregroundStyle(.black)
                                .padding(.horizontal, 16).frame(height: 36)
                                .background(Theme.accent, in: Capsule())
                                .transition(.scale.combined(with: .opacity))
                        }
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 18) {
                            stat(revealed ? ProgramRunner.format(ride.duration) : "0:00", "Fahrzeit", UC.inkMuted)
                            stat(Units.distanceText(revealed ? ride.distanceKm : 0), LocalizedStringKey(Units.distanceUnit), UC.inkMuted)
                            stat("\(revealed ? Int(ride.kcal) : 0)", "kcal", UC.inkMuted)
                            stat("\(revealed ? ride.avgWatts : 0)", "Ø Watt", UC.inkMuted)
                            if ride.avgHeartRate > 0 {
                                stat("\(revealed ? ride.avgHeartRate : 0)", "Ø Puls", UC.inkMuted)
                            }
                            stat("\(revealed ? ride.maxWatts : 0)", "Max Watt", UC.inkMuted)
                        }
                        .padding(18)
                        .background(Theme.card, in: RoundedRectangle(cornerRadius: UC.Radius.lg, style: .continuous))

                        if !ride.samples.isEmpty {
                            Chart(Array(RideDetailView.downsample(ride.samples).enumerated()), id: \.offset) { item in
                                AreaMark(x: .value("t", item.offset), y: .value("W", revealed ? item.element.watts : 0))
                                    .foregroundStyle(LinearGradient(colors: [Theme.accent.opacity(0.5), .clear],
                                                                    startPoint: .top, endPoint: .bottom))
                                    .interpolationMethod(.monotone)
                                LineMark(x: .value("t", item.offset), y: .value("W", revealed ? item.element.watts : 0))
                                    .foregroundStyle(Theme.accent)
                                    .interpolationMethod(.monotone)
                            }
                            .chartXAxis(.hidden)
                            .chartYAxis(.hidden)
                            .frame(height: 110)
                        }

                        if !store.isPro, ride.duration >= 300 { proCard }
                        StravaButton(ride: ride)
                        NavigationLink {
                            RideDetailView(summary: ride)
                        } label: {
                            Label("Alle Details", glyph: "chart.xyaxis.line", size: 18)
                                .font(Theme.label(16)).foregroundStyle(.white)
                                .frame(maxWidth: .infinity).padding(.vertical, 16)
                                .background(Theme.card, in: Capsule())
                        }
                        Button {
                            onClose()
                            // Happy moments after a real ride: a new personal record, or the 3rd saved ride
                            // (iOS shows it at most 3x a year; demo rides are never saved).
                            let isRecord = previousBest.map { ride.maxWatts > $0 } ?? false
                            if (isRecord && ride.duration >= 300) || (ride.duration >= 600 && RideStore.all().count >= 3) {
                                requestReview()
                            }
                        } label: {
                            Text("Fertig").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(UCPrimaryButtonStyle())
                    }
                    .padding(.horizontal, 22)
                    .padding(.bottom, 24)
                }
                ConfettiView()
            }
            .preferredColorScheme(.dark)
            .toolbar { ExportMenu(ride: ride) }
        }
        .sensoryFeedback(.success, trigger: revealed)
        .fullScreenCover(isPresented: $showPaywall) { PaywallView(store: store) }
        .task {
            let others = RideStore.all().filter { $0.id != ride.id }
            if !others.isEmpty { previousBest = others.map(\.maxWatts).max() }
            try? await Task.sleep(for: .seconds(0.35))
            withAnimation(.spring(duration: 1.2)) { revealed = true }
        }
    }

    /// Free riders, after a real ride: what Pro adds, in the moment they feel good about riding.
    private var proCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text("UPCYCLE PRO").font(Theme.label(12)).tracking(2).foregroundStyle(Theme.accent)
                Spacer()
                Text("Einmalkauf").font(Theme.label(12)).foregroundStyle(Theme.dim)
            }
            Text("Das war stark. Mit Pro geht noch mehr.").font(.system(size: 20, weight: .bold))
            VStack(alignment: .leading, spacing: 8) {
                Label("Alle Trainings & eigene Workouts", glyph: "list.bullet.rectangle.fill")
                Label("Rad-Apps ohne Zeitlimit", glyph: "antenna.radiowaves.left.and.right")
                Label("Jede Fahrt im Verlauf", glyph: "chart.xyaxis.line")
            }
            .font(.system(size: 15, weight: .medium))
            .foregroundStyle(.white.opacity(0.9))
            Button { showPaywall = true } label: {
                Text("Pro ansehen").font(Theme.label(16)).foregroundStyle(.black)
                    .frame(maxWidth: .infinity).frame(height: 48)
                    .background(Theme.accent, in: Capsule())
            }
            .buttonStyle(PressScaleStyle())
        }
        .padding(18)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: UC.Radius.lg, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: UC.Radius.lg, style: .continuous).strokeBorder(Theme.accent.opacity(0.35), lineWidth: 1))
    }

    private func stat(_ value: String, _ label: LocalizedStringKey, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(Theme.number(32))
                .monospacedDigit()
                .contentTransition(.numericText())
            Text(label).textCase(.uppercase).font(Theme.label(11)).tracking(1).foregroundStyle(color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
