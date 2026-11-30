// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import HealthKit
import SwiftUI

/// First launch: what the app does, how the gestures work, and the Health permission asked
/// with context instead of cold at launch.
struct OnboardingView: View {
    @ObservedObject var bike: BikeManager
    let requestHealth: (@escaping () -> Void) -> Void
    let onFinish: () -> Void

    @State private var page = 0
    @State private var healthAsked = false
    @State private var healthState = HealthAccess.State.notAsked
    private let pages = 4

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            RadialGradient(colors: [Theme.accent.opacity(0.25), .clear], center: .top, startRadius: 0, endRadius: 520)
                .ignoresSafeArea()
                .hueRotation(.degrees(Double(page) * 25))
                .animation(.easeInOut(duration: 0.8), value: page)

            VStack(spacing: 0) {
                TabView(selection: $page) {
                    welcome.tag(0)
                    connect.tag(1)
                    gestures.tag(2)
                    health.tag(3)
                }
                .tabViewStyle(.page(indexDisplayMode: .never))

                pageDots.padding(.bottom, 18)
                nextButton.padding(.horizontal, 24).padding(.bottom, 20)
            }
            .frame(maxWidth: 640)
        }
        .preferredColorScheme(.dark)
        .sensoryFeedback(.selection, trigger: page)
    }

    // MARK: - Pages

    private var welcome: some View {
        OnboardingPage(title: "Dein Bike.\nSmart.", text: "Upcycle macht dein Spinning-Bike zum Smart-Trainer – mit Trainings, Puls, Verlauf und Brücke zu deiner Rad-App.") {
            AnimatedBikeHero()
        }
    }

    /// The real bike search, right in the onboarding: tap your bike, or try the demo.
    private var connect: some View {
        OnboardingPage(title: "Wähle dein\nBike", text: "Upcycle merkt sich dein Bike und verbindet sich künftig von selbst.") {
            VStack(spacing: 10) {
                if bike.candidates.isEmpty, !bike.isDemo {
                    SearchingRow()
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
                ForEach(bike.candidates.prefix(4)) { c in
                    Button { bike.connect(to: c.id) } label: {
                        BikeCandidateRow(candidate: c, bike: bike)
                            .padding(12)
                            .background(Theme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
                DemoRow(bike: bike)
                    .padding(12)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            .animation(.snappy, value: bike.candidates)
            .sensoryFeedback(.success, trigger: bike.isConnected) { _, connected in connected }
        }
    }

    private var gestures: some View {
        OnboardingPage(title: "Fahren ohne\nKnöpfe-Suchen", text: "Große Flächen statt kleiner Buttons – auch mitten im Sprint.") {
            VStack(alignment: .leading, spacing: 14) {
                GestureHint(icon: "hand.draw.fill", title: "Ring ziehen", text: "Widerstand hoch und runter", color: Theme.resistance)
                GestureHint(icon: "hand.tap.fill", title: "Doppeltippen", text: "Pause und weiter", color: Theme.time)
                GestureHint(icon: "hand.point.up.left.fill", title: "Lange drücken", text: "Intervall überspringen", color: Theme.accent)
                GestureHint(icon: "digitalcrown.horizontal.arrow.clockwise.fill", title: "Krone drehen", text: "Widerstand an der Watch", color: Theme.speed)
            }
            .padding(.horizontal, 8)
        }
    }

    private var health: some View {
        OnboardingPage(title: "Puls &\nTrainings", text: "Mit Health-Zugriff misst deine Apple Watch den Puls live und jede Fahrt landet mit Kalorien in Fitness. Einmal hier erlauben – das gilt auch für die Watch.") {
            VStack(spacing: 22) {
                ZStack {
                    Circle().fill(Theme.heart.opacity(0.15)).frame(width: 170)
                    Image(systemName: !healthAsked ? "heart.fill"
                          : healthState == .complete ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                        .font(.system(size: 86))
                        .foregroundStyle(!healthAsked ? Theme.heart : healthState == .complete ? Theme.accent : .orange)
                        .symbolEffect(.pulse, isActive: !healthAsked)
                        .contentTransition(.symbolEffect(.replace))
                        .shadow(color: Theme.heart.opacity(0.6), radius: 24)
                }
                if !healthAsked {
                    // Apple's sheet starts with every switch off; most people miss "Turn On All".
                    HealthSheetHint()
                } else if healthState != .complete {
                    HealthFixHint()
                }
            }
        }
    }

    // MARK: - Navigation

    private var pageDots: some View {
        HStack(spacing: 6) {
            ForEach(0..<pages, id: \.self) { i in
                Capsule().fill(i == page ? Theme.accent : .white.opacity(0.25))
                    .frame(width: i == page ? 24 : 8, height: 8)
            }
        }
        .animation(.spring, value: page)
    }

    private var nextButton: some View {
        Button {
            if page < pages - 1 {
                withAnimation(.spring) { page += 1 }
            } else if !healthAsked {
                requestHealth {
                    withAnimation(.spring) {
                        healthState = HealthAccess.state(HKHealthStore())
                        healthAsked = true
                    }
                }
            } else {
                onFinish()
            }
        } label: {
            Text(page < pages - 1 ? "Weiter" : (healthAsked ? "Los geht's" : "Health erlauben"))
                .font(Theme.label(18))
                .foregroundStyle(.black)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 18)
                .background(Theme.accent, in: Capsule())
                .contentTransition(.interpolate)
        }
        .buttonStyle(PressScaleStyle())
        .overlay(alignment: .bottom) {
            if page == pages - 1 && !healthAsked {
                Button("Später") { onFinish() }
                    .font(.footnote).foregroundStyle(Theme.dim)
                    .offset(y: 28)
            }
        }
    }
}

private struct OnboardingPage<Hero: View>: View {
    let title: LocalizedStringKey
    let text: LocalizedStringKey
    @ViewBuilder let hero: Hero
    @State private var shown = false

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Spacer()
            hero
                .frame(maxWidth: .infinity)
                .scaleEffect(shown ? 1 : 0.8)
                .opacity(shown ? 1 : 0)
            Spacer()
            Text(title)
                .font(.system(size: 42, weight: .bold))
                .offset(y: shown ? 0 : 20)
                .opacity(shown ? 1 : 0)
            Text(text)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(.white.opacity(0.7))
                .offset(y: shown ? 0 : 20)
                .opacity(shown ? 1 : 0)
        }
        .padding(.horizontal, 28)
        .padding(.bottom, 24)
        .onAppear { withAnimation(.spring(duration: 0.7).delay(0.1)) { shown = true } }
        .onDisappear { shown = false }
    }
}

private struct GestureHint: View {
    let icon: String
    let title: LocalizedStringKey
    let text: LocalizedStringKey
    let color: Color
    @State private var wiggle = false

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 24, weight: .bold))
                .foregroundStyle(color)
                .frame(width: 52, height: 52)
                .background(color.opacity(0.15), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .symbolEffect(.wiggle, options: .repeat(.periodic(delay: 2)), value: wiggle)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Theme.label(17))
                Text(text).font(.subheadline).foregroundStyle(Theme.dim)
            }
            Spacer()
        }
        .onAppear { wiggle = true }
    }
}

/// Welcome hero: the app icon's rider, flywheel turning and signal pulsing.
private struct AnimatedBikeHero: View {
    var body: some View {
        TimelineView(.animation) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            ZStack {
                Circle().fill(RadialGradient(colors: [Theme.accent.opacity(0.35), .clear],
                                             center: .center, startRadius: 0, endRadius: 150))
                    .frame(width: 300, height: 300)
                    .scaleEffect(1 + 0.05 * sin(t * 2))
                RiderMark(time: t.truncatingRemainder(dividingBy: 1000) + 0.001)
                    .frame(width: 250, height: 250)
                    .shadow(color: Theme.accent.opacity(0.5), radius: 20)
            }
        }
        .frame(height: 300)
    }
}

// MARK: - Confetti

/// Lightweight confetti burst drawn in a Canvas - for finished programs and saved rides.
struct ConfettiView: View {
    private struct Piece {
        let x: Double, speed: Double, drift: Double, spin: Double, size: Double, color: Color, delay: Double
    }

    private let pieces: [Piece] = (0..<90).map { _ in
        Piece(x: .random(in: 0...1), speed: .random(in: 180...380), drift: .random(in: -60...60),
              spin: .random(in: 2...9), size: .random(in: 6...12),
              color: [Theme.accent, Theme.heart, Theme.time, Theme.speed, Theme.cadence].randomElement()!,
              delay: .random(in: 0...0.6))
    }
    @State private var start = Date()

    var body: some View {
        TimelineView(.animation) { context in
            let t = context.date.timeIntervalSince(start)
            Canvas { ctx, size in
                for p in pieces {
                    let life = t - p.delay
                    guard life > 0 else { continue }
                    let y = -20 + p.speed * life + 40 * life * life
                    guard y < size.height + 20 else { continue }
                    let x = p.x * size.width + p.drift * sin(life * 2)
                    var piece = ctx
                    piece.translateBy(x: x, y: y)
                    piece.rotate(by: .radians(life * p.spin))
                    piece.fill(Path(CGRect(x: -p.size / 2, y: -p.size / 4, width: p.size, height: p.size / 2)),
                               with: .color(p.color))
                }
            }
        }
        .allowsHitTesting(false)
        .ignoresSafeArea()
    }
}

/// Shows what to tap in Apple's Health sheet before it appears. iOS 27 changed the sheet:
/// "Select all N topics" → "Continue" → choose a time range → "Allow".
private struct HealthSheetHint: View {
    private var steps: [LocalizedStringKey] {
        if #available(iOS 27, *) {
            return ["Alle Themen auswählen", "Fortfahren", "Zeitraum wählen, dann Erlauben"]
        }
        return ["Alle aktivieren", "Erlauben"]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Im nächsten Fenster:").font(.footnote).foregroundStyle(Theme.dim)
            ForEach(Array(steps.enumerated()), id: \.offset) { i, step in
                HStack(spacing: 10) {
                    Text(verbatim: "\(i + 1)")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.black)
                        .frame(width: 22, height: 22)
                        .background(Theme.accent, in: Circle())
                    Text(step).font(.system(size: 15, weight: .semibold))
                }
            }
        }
        .padding(14)
        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}

/// Some switches stayed off (usually calories or heart rate): say where to turn them on.
struct HealthFixHint: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(spacing: 10) {
            Text("Kalorien oder Puls sind noch aus. In der Health-App: Profilbild → Apps → Upcycle → alle Schalter einschalten.")
                .font(.footnote).foregroundStyle(.white.opacity(0.8))
                .multilineTextAlignment(.center)
            Button("Health öffnen") { if let url = URL(string: "x-apple-health://") { openURL(url) } }
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Theme.accent)
        }
    }
}
