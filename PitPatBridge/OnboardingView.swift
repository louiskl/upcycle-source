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
    @State private var goalSet = false
    @AppStorage("weeklyGoal") private var goal = 3
    /// Two quick questions, kept on this iPhone: what the rider wants, and how fit they are now.
    @AppStorage("riderAim") private var aim = ""
    @AppStorage("riderLevel") private var level = ""
    /// The machine at home: sets the words, the hints and the start program until a real one connects.
    @AppStorage("homeEquipment") private var homeKind: Equipment = .bike
    private let pages = 7
    private let healthPage = 5

    private var healthOK: Bool { healthState == .complete }
    /// Setup as a game: every step done fills the "Startklar" bar (with a tap on the hand). Health only
    /// counts when it's really on – "later" leaves the bar short of 100 %, and the last page says what's missing.
    private var steps: [Bool] { [page > 0, !aim.isEmpty && !level.isEmpty, bike.isConnected || bike.isDemo, page > 3, goalSet, healthOK] }
    private var progress: Double { Double(steps.filter { $0 }.count) / Double(steps.count) }

    var body: some View {
        ZStack {
            UC.ground.ignoresSafeArea()
            RadialGradient(colors: [Theme.accent.opacity(0.22), .clear], center: .top, startRadius: 0, endRadius: 520)
                .ignoresSafeArea()
                .hueRotation(.degrees(Double(page) * 20))
                .animation(.easeInOut(duration: 0.8), value: page)

            VStack(spacing: 0) {
                startBar.padding(.horizontal, 28).padding(.top, 12)
                TabView(selection: $page) {
                    welcome.tag(0)
                    aimPage.tag(1)
                    connect.tag(2)
                    gestures.tag(3)
                    goalPage.tag(4)
                    health.tag(healthPage)
                    ready.tag(6)
                }
                .tabViewStyle(.page(indexDisplayMode: .never))

                nextButton.padding(.horizontal, 24).padding(.bottom, 20)
            }
            .frame(maxWidth: 640)
            if page == pages - 1 && progress >= 1 { ConfettiView().transition(.opacity) }
        }
        .preferredColorScheme(.dark)
        .sensoryFeedback(.selection, trigger: page)
        .sensoryFeedback(.success, trigger: steps.filter { $0 }.count)
        .onAppear { healthState = HealthAccess.state(HKHealthStore()) }
    }

    /// "Startklar 60 %": a lime bar that fills with every step done.
    private var startBar: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Startklar").font(UC.caption.weight(.semibold)).foregroundStyle(UC.inkMuted)
                Spacer()
                Text("\(Int((progress * 100).rounded())) %").font(UC.display(17, .bold)).monospacedDigit()
                    .foregroundStyle(progress >= 1 ? UC.lime : UC.ink)
                    .contentTransition(.numericText())
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(UC.surfaceRaised)
                    Capsule().fill(LinearGradient(colors: [UC.limeDeep, UC.lime], startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(8, geo.size.width * progress))
                        .shadow(color: UC.lime.opacity(0.5), radius: 8)
                }
            }
            .frame(height: 8)
        }
        .animation(.spring(duration: 0.6), value: progress)
        .accessibilityElement(children: .combine)
    }

    // MARK: - Pages

    private var welcome: some View {
        OnboardingPage(title: "Dein Gerät.\nSmart.", text: "Upcycle macht dein Bluetooth-Bike, Laufband oder Rudergerät smart – mit Trainings, Puls, Verlauf und Medaillen.") {
            VStack(spacing: UC.Space.s4) {
                AnimatedBikeHero().frame(height: 240).scaleEffect(0.8)
                HStack(spacing: UC.Space.s3) {
                    ForEach(Equipment.allCases, id: \.self) { k in
                        VStack(spacing: 6) {
                            UCIcon(name: k.icon, size: 30).foregroundStyle(UC.lime)
                                .frame(width: 60, height: 60)
                                .background(UC.limeSoft, in: Circle())
                            Text(k.title).font(.caption2.weight(.semibold)).foregroundStyle(UC.inkMuted)
                                .lineLimit(1).minimumScaleFactor(0.7)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
            }
        }
    }

    enum Aim: String, CaseIterable { case lose, fit, race, fun }
    enum Level: String, CaseIterable { case new, regular, sporty }

    private func aimTitle(_ a: Aim) -> LocalizedStringKey { Self.aimTitle(a.rawValue) }
    static func aimTitle(_ raw: String) -> LocalizedStringKey {
        switch Aim(rawValue: raw) {
        case .lose: "Abnehmen"; case .fit: "Fitter werden"; case .race: "Für einen Wettkampf"; case .fun, nil: "Spaß & Gewohnheit"
        }
    }
    private func aimIcon(_ a: Aim) -> String {
        switch a { case .lose: "flame.fill"; case .fit: "heart.fill"; case .race: "trophy.fill"; case .fun: "sparkles" }
    }
    private func levelTitle(_ l: Level) -> LocalizedStringKey {
        switch l { case .new: "Einsteiger"; case .regular: "Regelmäßig"; case .sporty: "Sportlich" }
    }

    /// The first program that fits the answers (beginners always start easy).
    static func startProgram(aim: String, level: String, kind: Equipment = Equipment.home) -> TrainingProgram {
        let easy = level == Level.new.rawValue || aim == Aim.fun.rawValue || aim.isEmpty
        if kind == .treadmill {
            let id = easy ? "tm-walk-intervals" : aim == Aim.lose.rawValue ? "tm-endurance-walk"
                : aim == Aim.race.rawValue ? "tm-run-intervals" : "tm-hill-walk"
            return TrainingProgram.treadmillPresets.first { $0.id == id } ?? TrainingProgram.treadmillPresets[0]
        }
        let id = easy ? "first-ride" : aim == Aim.lose.rawValue ? "endurance" : aim == Aim.race.rawValue ? "ftp-test" : "intervals"
        return TrainingProgram.presets.first { $0.id == id } ?? TrainingProgram.presets[0]
    }

    private var aimPage: some View {
        OnboardingPage(title: "Was ist\ndein Ziel?", text: "Zwei kurze Fragen, damit Upcycle zu dir passt. Deine Antworten bleiben auf deinem iPhone.") {
            VStack(alignment: .leading, spacing: UC.Space.s4) {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    ForEach(Aim.allCases, id: \.self) { a in
                        let on = aim == a.rawValue
                        Button { withAnimation(.snappy) { aim = a.rawValue } } label: {
                            VStack(alignment: .leading, spacing: 10) {
                                Glyph(aimIcon(a), size: 26).foregroundStyle(UC.lime)
                                Text(aimTitle(a)).font(.subheadline.weight(.semibold)).foregroundStyle(UC.ink)
                                    .multilineTextAlignment(.leading).lineLimit(2).minimumScaleFactor(0.8)
                            }
                            .frame(maxWidth: .infinity, minHeight: 84, alignment: .topLeading)
                            .padding(12)
                            // Chosen: a lime edge, a faint lime glow and a check – not a lime slab.
                            .background(on ? UC.limeSoft : UC.surface, in: RoundedRectangle(cornerRadius: UC.Radius.md, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: UC.Radius.md, style: .continuous)
                                .strokeBorder(on ? UC.lime : UC.line, lineWidth: on ? 2 : 1))
                            .overlay(alignment: .topTrailing) {
                                if on {
                                    UCIcon(name: "check", size: 14).foregroundStyle(Color.black)
                                        .frame(width: 24, height: 24).background(UC.lime, in: Circle())
                                        .padding(10).transition(.scale.combined(with: .opacity))
                                }
                            }
                        }
                        .buttonStyle(PressScaleStyle())
                    }
                }
                Text("Wie fit bist du gerade?").font(UC.caption).foregroundStyle(UC.inkMuted)
                HStack(spacing: 6) {
                    ForEach(Level.allCases, id: \.self) { l in
                        let on = level == l.rawValue
                        Button {
                            withAnimation(.snappy) {
                                level = l.rawValue
                                // Suggest a weekly goal that fits – the goal page lets the rider change it.
                                if !goalSet { goal = l == .new ? 2 : l == .regular ? 3 : 4 }
                                // A starting power that fits, until the rider takes the test.
                                if UserDefaults.standard.object(forKey: SettingsKey.ftpTestedAt) == nil {
                                    UserDefaults.standard.set(Power.startValue(level: l.rawValue), forKey: SettingsKey.ftp)
                                }
                            }
                        } label: {
                            Text(levelTitle(l)).font(.subheadline.weight(.semibold))
                                .foregroundStyle(on ? UC.lime : UC.ink)
                                .frame(maxWidth: .infinity).padding(.vertical, 12)
                                .background(on ? UC.limeSoft : UC.surface, in: Capsule())
                                .overlay(Capsule().strokeBorder(on ? UC.lime : UC.line, lineWidth: on ? 2 : 1))
                        }
                        .buttonStyle(PressScaleStyle())
                    }
                }
            }
            .sensoryFeedback(.selection, trigger: aim + level)
        }
    }

    /// What's at home, then the real search right in the onboarding: tap your machine, or try the demo.
    private var connect: some View {
        OnboardingPage(title: "Was hast du\nzu Hause?", text: "Tipp dein Gerät an. Upcycle merkt es sich und verbindet sich künftig von selbst.") {
            VStack(spacing: 10) {
                HStack(spacing: 8) {
                    ForEach(Equipment.allCases, id: \.self) { k in
                        let on = homeKind == k
                        Button {
                            withAnimation(.snappy) { homeKind = k }
                            if bike.isDemo { bike.startDemo(k) } else if !bike.isConnected { bike.equipment = k }
                        } label: {
                            VStack(spacing: 6) {
                                UCIcon(name: k.icon, size: 30).foregroundStyle(on ? .black : UC.lime)
                                Text(k.title).font(.caption2.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                                    .foregroundStyle(on ? .black : UC.ink)
                            }
                            .frame(maxWidth: .infinity, minHeight: 74)
                            .background(on ? UC.lime : Theme.card, in: RoundedRectangle(cornerRadius: UC.Radius.md, style: .continuous))
                        }
                        .buttonStyle(PressScaleStyle())
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                .sensoryFeedback(.selection, trigger: homeKind)
                if bike.candidates.isEmpty, !bike.isDemo {
                    SearchingRow(kind: homeKind)
                        .padding(14)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.card, in: RoundedRectangle(cornerRadius: UC.Radius.md, style: .continuous))
                }
                ForEach(bike.candidates.prefix(3)) { c in
                    Button { bike.connect(to: c.id) } label: {
                        BikeCandidateRow(candidate: c, bike: bike)
                            .padding(12)
                            .background(Theme.card, in: RoundedRectangle(cornerRadius: UC.Radius.md, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
                DemoRow(bike: bike, showOthers: false)
                    .padding(12)
                    .background(Theme.card, in: RoundedRectangle(cornerRadius: UC.Radius.md, style: .continuous))
            }
            .animation(.snappy, value: bike.candidates)
        }
    }

    private var gestures: some View {
        OnboardingPage(title: "Trainieren ohne\nKnöpfe-Suchen", text: "Große Flächen statt kleiner Buttons – auch mitten im Sprint.") {
            VStack(alignment: .leading, spacing: 14) {
                if homeKind == .treadmill {
                    GestureHint(icon: "speedometer", title: "Tempo & Steigung ziehen", text: "Ziehen oder + und − tippen")
                } else {
                    GestureHint(icon: "dial.high.fill", title: "Ring drehen", text: "Im Uhrzeigersinn schwerer – oder − und + tippen")
                }
                GestureHint(icon: "pause.fill", title: "Doppeltippen", text: "Pause und weiter")
                GestureHint(icon: "list.bullet.rectangle.fill", title: "Lange drücken", text: "Intervall überspringen")
                GestureHint(icon: "applewatch", title: "Krone drehen", text: homeKind == .treadmill ? "Steigung an der Watch" : "Widerstand an der Watch")
            }
            .padding(.horizontal, 8)
        }
    }

    /// A promise to yourself: the weekly goal, and the first medals it leads to.
    private var goalPage: some View {
        OnboardingPage(title: "Dein\nWochenziel", text: "Wie oft willst du pro Woche trainieren? Schaffst du das Woche für Woche, wächst deine Serie – und die Medaillen kommen.") {
            VStack(spacing: UC.Space.s6) {
                HStack(spacing: UC.Space.s6) {
                    goalButton("minus", -1)
                    VStack(spacing: 0) {
                        Text("\(goal)").font(UC.display(96)).monospacedDigit().foregroundStyle(UC.lime)
                            .contentTransition(.numericText())
                        Text("Trainings pro Woche").font(UC.caption).foregroundStyle(UC.inkMuted)
                    }
                    .frame(minWidth: 150)
                    goalButton("plus", 1)
                }
                HStack(spacing: UC.Space.s4) {
                    ForEach(["first-ride", "streak-2", "streak-4"], id: \.self) { id in
                        Image("Badges/badge-\(id)").resizable().frame(width: 64, height: 64)
                            .saturation(0).brightness(-0.25).opacity(0.8)
                    }
                }
            }
            .animation(.snappy, value: goal)
            .onAppear { goalSet = true }
        }
    }

    private func goalButton(_ icon: String, _ step: Int) -> some View {
        Button { goal = min(7, max(1, goal + step)) } label: {
            Glyph(icon, size: 26).foregroundStyle(UC.ink)
                .frame(width: 56, height: 56)
                .background(UC.surfaceRaised, in: Circle())
        }
        .buttonStyle(PressScaleStyle())
        .disabled(step < 0 ? goal <= 1 : goal >= 7)
        .accessibilityLabel(step < 0 ? Text("Weniger") : Text("Mehr"))
    }

    private var health: some View {
        OnboardingPage(title: "Puls &\nTrainings", text: "Mit Health-Zugriff misst deine Apple Watch den Puls live und jedes Training landet mit Kalorien in Fitness. Einmal hier erlauben – das gilt auch für die Watch.") {
            VStack(spacing: 22) {
                ZStack {
                    Circle().fill(Theme.heart.opacity(0.15)).frame(width: 170)
                    if healthAsked {
                        Image(systemName: healthState == .complete ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                            .font(.system(size: 86))
                            .foregroundStyle(healthState == .complete ? Theme.accent : .orange)
                            .transition(.scale.combined(with: .opacity))
                    } else {
                        Glyph("heart", size: 96).foregroundStyle(Theme.heart)
                            .shadow(color: Theme.heart.opacity(0.6), radius: 24)
                    }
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

    /// The finish line: the first medal waiting, the program to start with, and what's still missing.
    private var ready: some View {
        let start = Self.startProgram(aim: aim, level: level, kind: homeKind)
        return OnboardingPage(title: progress >= 1 ? "Startklar!" : "Fast startklar", text: "Deine erste Medaille wartet schon. Starte dein erstes Training und hol sie dir.") {
            VStack(spacing: UC.Space.s4) {
                Image("Badges/badge-first-ride").resizable().frame(width: 140, height: 140)
                    .saturation(0.15).brightness(-0.1)
                    .shadow(color: UC.lime.opacity(0.35), radius: 26)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Dein Start-Training").font(UC.caption).foregroundStyle(UC.inkMuted)
                    Text(start.name).font(UC.headline).foregroundStyle(UC.ink)
                    Text(start.detail).font(UC.caption).foregroundStyle(UC.inkMuted).lineLimit(2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .ucCard(UC.Radius.md)
                if !healthOK {
                    HStack(spacing: UC.Space.s3) {
                        Glyph("heart", size: 22).foregroundStyle(Theme.heart)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Noch offen: Health").font(.subheadline.weight(.semibold)).foregroundStyle(UC.ink)
                            Text("Für Puls von der Watch und Kalorien in Fitness.").font(UC.caption).foregroundStyle(UC.inkMuted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                        Button("Erlauben") { askHealth() }
                            .font(.subheadline.weight(.bold)).foregroundStyle(Color.black)
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            .background(UC.lime, in: Capsule())
                    }
                    .ucCard(UC.Radius.md)
                }
            }
        }
    }

    private func askHealth() {
        requestHealth {
            withAnimation(.spring) {
                healthState = HealthAccess.state(HKHealthStore())
                healthAsked = true
            }
        }
    }

    // MARK: - Navigation

    private var nextButton: some View {
        Button {
            if page == healthPage, !healthAsked {
                askHealth()
            } else if page < pages - 1 {
                withAnimation(.spring) { page += 1 }
            } else {
                onFinish()
            }
        } label: {
            Text(page == pages - 1 ? "Los geht's" : (page == healthPage && !healthAsked ? "Health erlauben" : "Weiter"))
                .frame(maxWidth: .infinity)
                .contentTransition(.interpolate)
        }
        .buttonStyle(UCPrimaryButtonStyle())
        .overlay(alignment: .bottom) {
            if page == healthPage && !healthAsked {
                Button("Später") { withAnimation(.spring) { healthAsked = true; page += 1 } }
                    .font(.footnote).foregroundStyle(Theme.dim)
                    .offset(y: 28)
            }
        }
    }
}

private struct OnboardingPage<Hero: View>: View {
    let title: String.LocalizationValue
    let text: LocalizedStringKey
    @ViewBuilder let hero: Hero
    @State private var shown = false

    var body: some View {
        // Question first, then the answer: title and text on top, the page's content below.
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: -10) {
                ForEach(String(localized: title).components(separatedBy: "\n"), id: \.self) { Text($0) }
            }
                .font(UC.display(46))
                .offset(y: shown ? 0 : 20)
                .opacity(shown ? 1 : 0)
            Text(text)
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(UC.inkMuted)
                .fixedSize(horizontal: false, vertical: true)
                .offset(y: shown ? 0 : 20)
                .opacity(shown ? 1 : 0)
            Spacer(minLength: 16)
            hero
                .frame(maxWidth: .infinity)
                .scaleEffect(shown ? 1 : 0.9)
                .opacity(shown ? 1 : 0)
            Spacer(minLength: 16)
        }
        .padding(.top, 24)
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
    @State private var wiggle = false

    var body: some View {
        HStack(spacing: 14) {
            Glyph(icon, size: 28)
                .foregroundStyle(Theme.accent)
                .frame(width: 52, height: 52)
                .background(UC.limeSoft, in: RoundedRectangle(cornerRadius: UC.Radius.md, style: .continuous))
                .periodicWiggle(value: wiggle)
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
    /// Every piece has fallen out after ~4 s: then stop redrawing (it ran forever and cost battery).
    @State private var running = true

    var body: some View {
        TimelineView(.animation(paused: !running)) { context in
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
        .task {
            try? await Task.sleep(for: .seconds(4))
            running = false
        }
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
        .background(.white.opacity(0.08), in: RoundedRectangle(cornerRadius: UC.Radius.md, style: .continuous))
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

private extension View {
    /// Repeating wiggle on iOS 18+, a single bounce on iOS 17.
    @ViewBuilder func periodicWiggle(value: Bool) -> some View {
        if #available(iOS 18.0, *) {
            symbolEffect(.wiggle, options: .repeat(.periodic(delay: 2)), value: value)
        } else {
            symbolEffect(.bounce, value: value)
        }
    }
}
