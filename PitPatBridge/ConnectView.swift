// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import SwiftUI
import UniformTypeIdentifiers

/// First screen: everything connects in the background (bike, MyWhoosh, strap, watch app
/// opens), the rider picks a training, then starts. Works without MyWhoosh as a plain gym
/// bike: free ride (optionally timed), preset programs or random intervals.
struct ConnectView: View {
    @AppStorage("homeEquipment") private var homeKind: Equipment = .bike
    enum Mode: CaseIterable {
        case free, presets, random
        var title: LocalizedStringKey {
            switch self {
            case .free: "Frei"
            case .presets: "Programme"
            case .random: "Zufall"
            }
        }
    }

    @ObservedObject var bike: BikeManager
    @ObservedObject var ftms: FTMSPeripheralManager
    @ObservedObject var heart: HeartRateManager
    @ObservedObject var watch: WatchLink
    @ObservedObject var store: ProStore
    @ObservedObject var custom: CustomWorkouts
    @Binding var program: TrainingProgram?
    /// Nothing else on screen (summary, resume question, paywall): a start by Siri may go ahead.
    var mayAutoStart = true
    let onStart: () -> Void

    @ObservedObject private var siri = SiriStart.shared
    @State private var showPulse = UserDefaults.standard.string(forKey: "shot") == "pulse"
    @State private var showBridgeInfo = UserDefaults.standard.string(forKey: "shot") == "bridgeinfo"
    @State private var showDiagnostics = false
    @State private var showPicker = false
    @State private var editing: EditorRequest?
    @State private var showImporter = false
    @State private var importError: String?
    @State private var showCountdown = false
    @State private var showPaywall = false
    @State private var paywallReason = PaywallView.Reason.general
    @State private var mode = UserDefaults.standard.string(forKey: "shot") == "programs" ? Mode.presets : .free
    @State private var freeMinutes = 0
    @State private var randomMinutes = 30
    @State private var randomIntensity = 2
    @State private var diceSpin = 0.0
    @Namespace private var modeNS
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    /// Two columns whenever the screen is wider than tall (iPhone and iPad landscape, wide Mac
    /// windows); portrait keeps one centered column.
    @State private var isWide = false
    /// Portrait: height of everything above START and of the visible area. When the big circle
    /// wouldn't fit (programs, small iPhones), START becomes a pill pinned above the tab bar.
    @State private var mainHeight: CGFloat = 0
    @State private var viewportHeight: CGFloat = 0
    private var startPinned: Bool {
        horizontalSizeClass != .regular && viewportHeight > 0
            && mainHeight + 24 + (bike.isConnected ? 160 : 200) > viewportHeight
    }

    var body: some View {
        content
            .onGeometryChange(for: Bool.self) { $0.size.width > $0.size.height } action: { isWide = $0 }
            .task(id: [siri.requestedAt != nil, bike.isConnected, mayAutoStart]) {
                guard siri.requestedAt != nil, bike.isConnected, mayAutoStart, !showCountdown else { return }
                try? await Task.sleep(for: .seconds(1))   // launch: "Training fortsetzen?" may still come up
                guard !Task.isCancelled, siri.take() else { return }
                startBySiri()
            }
    }

    private var content: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            RadialGradient(colors: [Theme.accent.opacity(bike.isConnected ? 0.16 : 0.05), .clear],
                           center: .topLeading, startRadius: 0, endRadius: 420)
                .ignoresSafeArea()
                .animation(.easeInOut(duration: 1), value: bike.isConnected)

            if isWide {
                HStack(alignment: .top, spacing: 28) {
                    ScrollView { VStack(spacing: 18) { header; ProgressStrip(store: store, onStartPlan: startPlanned); orbs; startButton } }
                        .frame(maxWidth: 460)
                    ScrollView { trainingPicker.padding(.top, horizontalSizeClass == .regular ? 24 : 0) }
                        .frame(maxWidth: 620)
                }
                .frame(maxWidth: 1100)
                .padding(.horizontal, 20)
            } else {
                ScrollView {
                    VStack(spacing: 24) {
                        VStack(spacing: 24) { header; ProgressStrip(store: store, onStartPlan: startPlanned); orbs; trainingPicker }
                            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { mainHeight = $0 }
                        if !startPinned { startButton }
                    }
                        .frame(maxWidth: 640)
                        .padding(.horizontal, 20)
                        .padding(.bottom, 24)
                        .frame(maxWidth: .infinity)
                        // iPad portrait: the column fits, so center it instead of hugging the top.
                        .containerRelativeFrame(horizontalSizeClass == .regular ? .vertical : [], alignment: .center)
                }
                .scrollIndicators(.hidden)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { viewportHeight = $0 }
                .safeAreaInset(edge: .bottom) {
                    if startPinned { startPill.padding(.horizontal, 20).padding(.bottom, 6) }
                }
            }

            if showCountdown {
                CountdownOverlay {
                    showCountdown = false
                    onStart()
                }
                .transition(.opacity)
            }
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showPulse) { InfoSheet { PulseView(heart: heart, watch: watch) } }
        .sheet(isPresented: $showBridgeInfo) { InfoSheet { BridgeInfoView(ftms: ftms, store: store, kind: kind) } }
        .sheet(isPresented: $showDiagnostics) { DiagnosticsView(bike: bike, ftms: ftms, heart: heart, watch: watch) }
        #if DEBUG
        // App Store preview video (Tools/store-art/record-preview.sh): start the ride by itself.
        .task {
            guard AppPreview.isOn, UserDefaults.standard.string(forKey: "shot") == nil else { return }
            try? await Task.sleep(for: .seconds(AppPreview.homeSeconds))
            withAnimation { showCountdown = true }
        }
        #endif
        .modifier(WorkoutTools(editing: $editing, showImporter: $showImporter, importError: $importError,
                               onSave: { saved in custom.save(saved); program = saved },
                               onImport: importZwo))
        .sheet(isPresented: $showPicker) { BikePickerView(bike: bike, ftms: ftms, heart: heart, watch: watch) }
        .fullScreenCover(isPresented: $showPaywall) { PaywallView(store: store, reason: paywallReason) }
        .onChange(of: mode) { _, _ in updateProgram() }
        .onChange(of: freeMinutes) { _, _ in updateProgram() }
        .onChange(of: randomMinutes) { _, _ in updateProgram() }
        .onChange(of: randomIntensity) { _, _ in updateProgram() }
        .sensoryFeedback(.selection, trigger: mode)
        .sensoryFeedback(.success, trigger: bike.isConnected)
    }

    // MARK: - Header

    private var greeting: LocalizedStringKey {
        // Store screenshots and the preview video show 9:41 in the status bar: greet accordingly.
        let storeShots = ["-storeShots", "-appPreview"].contains(where: ProcessInfo.processInfo.arguments.contains)
        switch storeShots ? 9 : Calendar.current.component(.hour, from: Date()) {
        case 5..<11: return "Guten Morgen"
        case 11..<17: return "Guten Tag"
        case 17..<22: return "Guten Abend"
        default: return "Späte Runde?"
        }
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text(bike.isConnected ? greeting : (bike.candidates.isEmpty ? "Gerät wird gesucht…" : "Gerät wählen") as LocalizedStringKey)
                    .font(.system(size: 32, weight: .bold))
                    .foregroundStyle(.white)
                    .contentTransition(.opacity)
                    .animation(.snappy, value: bike.isConnected)
            }
            Spacer()
            if !store.isPro || store.isOnTrial {
                Button { paywallReason = .general; showPaywall = true } label: {
                    Group {
                        if store.isOnTrial {
                            Label("\(store.trialDaysLeft)", systemImage: "hourglass")
                        } else {
                            Text("PRO")
                        }
                    }
                        .font(Theme.label(13)).tracking(1.5)
                        .foregroundStyle(.black)
                        .padding(.horizontal, 12).frame(height: 42)
                        .background(Theme.accent, in: Capsule())
                }
                .accessibilityLabel("Upcycle Pro")
            }
        }
        .padding(.top, 12)
    }

    // MARK: - Connections

    private var orbs: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionLabel("Verbindungen")
            orbRow
        }
    }

    private var orbRow: some View {
        HStack(alignment: .top) {
            // Tap → pick the machine (and diagnostics, from inside the picker).
            Button { showPicker = true } label: {
                ConnectionOrb(icon: bike.showsDemoLook ? "sparkles" : kind.icon,
                              title: bike.showsDemoLook ? "Demo" : LocalizedStringKey(kind.title),
                              subtitle: "",
                              state: bike.isConnected ? .good : (bike.candidates.isEmpty ? .waiting : .ready),
                              value: !bike.isConnected && !bike.candidates.isEmpty ? "\(bike.candidates.count)" : nil)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Gerät wählen")
            Button { showPulse = true } label: { heartOrb }
                .buttonStyle(.plain)
                .accessibilityHint("Pulsquelle wählen")
            // The bridge is a bike trainer, a treadmill (+ running sensor) or a rower: name the app it talks to.
            Button { showBridgeInfo = true } label: {
                ConnectionOrb(icon: "antenna.radiowaves.left.and.right",
                              title: kind.appTitle,
                              subtitle: "",
                              // Optional: only lit once there's a bike whose data it could pass on,
                              // so a first-time user's eye goes to the bike circle first.
                              state: ftms.subscriberCount > 0 ? .good : (bike.isConnected ? .ready : .waiting),
                              calm: !UserDefaults.standard.bool(forKey: FTMSPeripheralManager.everUsedKey))
            }
            .buttonStyle(.plain)
            .accessibilityHint("Erklärung: Rad-Apps verbinden")
        }
    }

    /// The connected machine, else the one picked in the onboarding.
    private var kind: Equipment { bike.isConnected ? bike.equipment : homeKind }

    /// Live heart rate right in the orb - from the strap or the watch's warm-up measurement.
    @ViewBuilder private var heartOrb: some View {
        let bpm = heart.isConnected ? heart.bpm : watch.bpm
        if bpm > 0 {
            ConnectionOrb(icon: "heart.fill", title: "Puls", subtitle: "",
                          state: .good, value: "\(bpm)")
        } else if heart.isConnected {
            ConnectionOrb(icon: "heart.fill", title: "Puls", subtitle: "", state: .good)
        } else if watch.watchState == .ready || watch.watchState == .running {
            ConnectionOrb(icon: "applewatch", title: "Puls", subtitle: "", state: .ready)
        } else {
            ConnectionOrb(icon: watch.isPaired ? "applewatch" : "heart", title: "Puls", subtitle: "", state: .waiting)
        }
    }

    // MARK: - Training choice

    private var trainingPicker: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionLabel("Training wählen")
            modePicker
            Group {
                switch mode {
                case .free: freeOptions
                case .presets: presetCards
                case .random: randomOptions
                }
            }
            .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 12)), removal: .opacity))
        }
        .animation(.snappy, value: mode)
    }

    /// Segmented control with a sliding lime pill.
    private var modePicker: some View {
        HStack(spacing: 4) {
            ForEach(Mode.allCases, id: \.self) { m in
                Text(m.title)
                    .font(Theme.label(15))
                    .foregroundStyle(mode == m ? .black : .white.opacity(0.7))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background {
                        if mode == m {
                            Capsule().fill(Theme.accent).matchedGeometryEffect(id: "pill", in: modeNS)
                        }
                    }
                    .contentShape(Capsule())
                    .onTapGesture { withAnimation(.spring(duration: 0.35)) { mode = m } }
            }
        }
        .padding(4)
        .background(Theme.card, in: Capsule())
    }

    private var freeOptions: some View {
        VStack(alignment: .leading, spacing: 12) {
            DurationScrubber(values: [0, 10, 15, 20, 30, 45, 60, 75, 90, 120], value: $freeMinutes)
            Label(freeMinutes == 0 ? "Ohne Zeitlimit – so lange du willst, du beendest selbst."
                                   : "Endet nach \(freeMinutes) Minuten. Ganz links = ohne Zeitlimit.",
                  glyph: freeMinutes == 0 ? "infinity" : "timer", size: 18)
                .font(.subheadline).foregroundStyle(Theme.dim)
                .contentTransition(.opacity)
        }
        .padding(18)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: UC.Radius.lg, style: .continuous))
    }

    /// iPhone landscape: little height, but a wide column.
    private var compactHeight: Bool { verticalSizeClass == .compact }
    private var cardHeight: CGFloat { compactHeight ? 170 : 230 }

    /// Portrait: cards, then "Eigenes Training" as a full row. Landscape: the row would sit
    /// under the tab bar, and the column is wide enough for a "+" tile in the carousel.
    @ViewBuilder private var presetCards: some View {
        if compactHeight {
            programCarousel
        } else {
            VStack(spacing: 12) {
                programCarousel
                newWorkoutRow
            }
        }
    }

    private var programCarousel: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: 12) {
                if compactHeight {
                    newWorkoutTile.containerRelativeFrame(.horizontal) { w, _ in w * 0.34 }
                }
                ForEach(custom.all) { p in
                    ProgramCard(program: p, selected: program?.id == p.id, locked: store.requiresPro(p), height: cardHeight)
                        .containerRelativeFrame(.horizontal) { w, _ in w * 0.78 }
                        .onTapGesture { withAnimation(.spring) { program = p } }
                        .contextMenu {
                            Button("Bearbeiten", systemImage: "pencil") { editing = EditorRequest(program: p) }
                            Button("Löschen", systemImage: "trash", role: .destructive) {
                                withAnimation { custom.delete(p.id); if program?.id == p.id { program = nil } }
                            }
                        }
                }
                ForEach(TrainingProgram.presets(for: bike.equipment)) { p in
                    ProgramCard(program: p, selected: program?.id == p.id, locked: store.requiresPro(p), height: cardHeight)
                        .containerRelativeFrame(.horizontal) { w, _ in w * 0.78 }
                        .onTapGesture { withAnimation(.spring) { program = p } }
                        .scrollTransition { content, phase in
                            content.scaleEffect(phase.isIdentity ? 1 : 0.92).opacity(phase.isIdentity ? 1 : 0.6)
                        }
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.viewAligned)
        .scrollIndicators(.hidden)
        // A horizontal ScrollView soaks up all spare height (iPad portrait); hug the cards instead.
        .fixedSize(horizontal: false, vertical: true)
        .sensoryFeedback(.selection, trigger: program?.id)
    }

    /// "+ Eigenes Training": build one or import a Zwift .zwo file (Pro). A full-width row,
    /// so the program cards keep their room.
    @ViewBuilder private var newWorkoutMenu: some View {
        Button("Neues Training", systemImage: "square.and.pencil") { proOr { editing = EditorRequest(program: nil) } }
        Button("Aus Datei (.zwo)", systemImage: "square.and.arrow.down") { proOr { showImporter = true } }
    }

    /// Landscape variant: a "+" tile at the start of the carousel.
    private var newWorkoutTile: some View {
        Menu { newWorkoutMenu } label: {
            VStack(spacing: 10) {
                Glyph("plus", size: 26)
                    .foregroundStyle(.black)
                    .frame(width: 50, height: 50)
                    .background(Theme.accent, in: Circle())
                Text("Eigenes Training").font(Theme.label(14)).foregroundStyle(.white)
                    .multilineTextAlignment(.center)
            }
            .padding(10)
            .frame(maxWidth: .infinity).frame(height: cardHeight)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: UC.Radius.lg, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: UC.Radius.lg, style: .continuous)
                .strokeBorder(Theme.accent.opacity(0.4), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5])))
        }
        .accessibilityLabel("Eigenes Training erstellen oder importieren")
    }

    private var newWorkoutRow: some View {
        Menu { newWorkoutMenu } label: {
            HStack(spacing: 14) {
                Glyph("plus", size: 20)
                    .foregroundStyle(.black)
                    .frame(width: 40, height: 40)
                    .background(Theme.accent, in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text("Eigenes Training").font(Theme.label(16)).foregroundStyle(.white)
                    Text("Selbst bauen oder .zwo laden").font(.footnote).foregroundStyle(Theme.dim).lineLimit(1)
                }
                Spacer()
                if !store.isPro { Text(verbatim: "PRO").font(Theme.label(11)).tracking(1).foregroundStyle(Theme.accent).padding(.horizontal, 7).padding(.vertical, 3).overlay(Capsule().strokeBorder(Theme.accent.opacity(0.7), lineWidth: 1)) }
                Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(Theme.dim)
            }
            .padding(14)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: UC.Radius.lg, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: UC.Radius.lg, style: .continuous)
                .strokeBorder(Theme.accent.opacity(0.35), style: StrokeStyle(lineWidth: 1.5, dash: [6, 5])))
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Eigenes Training erstellen oder importieren")
    }

    private func proOr(_ action: () -> Void) {
        if store.isPro { action() } else { paywallReason = .training; showPaywall = true }
    }

    private func importZwo(_ result: Result<URL, Error>) {
        do {
            let url = try result.get()
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            let workout = try ZwoImporter.parse(try Data(contentsOf: url),
                                                fallbackName: url.deletingPathExtension().lastPathComponent)
            custom.save(workout)
            withAnimation(.spring) { program = workout }
        } catch {
            importError = error.localizedDescription
        }
    }

    private var randomOptions: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 16) {
                Glyph("dice.fill", size: 50)
                    .foregroundStyle(Theme.accent)
                    .rotationEffect(.degrees(diceSpin))
                    .shadow(color: Theme.accent.opacity(0.5), radius: 10)
                if let program, program.id.hasPrefix("random") {
                    IntervalGraph(program: program, stepIndex: 0, stepRemaining: program.steps[0].seconds)
                        .frame(height: 50)
                        .id(program.id)
                        .transition(.opacity.combined(with: .scale(scale: 0.95)))
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { reroll() }
            .sensoryFeedback(.impact(weight: .heavy), trigger: diceSpin)

            DurationScrubber(values: Array(stride(from: 15, through: 120, by: 5)), value: $randomMinutes)
            HStack(spacing: 6) {
                ForEach([(1, "Leicht"), (2, "Mittel"), (3, "Hart")] as [(Int, LocalizedStringKey)], id: \.0) { level, name in
                    Text(name)
                        .font(Theme.label(14))
                        .foregroundStyle(randomIntensity == level ? .black : .white)
                        .frame(maxWidth: .infinity).padding(.vertical, 11)
                        .background(randomIntensity == level ? Theme.zones[level + 2] : Theme.card, in: Capsule())
                        .onTapGesture { withAnimation(.snappy) { randomIntensity = level } }
                }
            }
        }
        .padding(18)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: UC.Radius.lg, style: .continuous))
    }

    private func reroll() {
        withAnimation(.spring(duration: 0.6)) {
            diceSpin += 360
            program = .random(minutes: randomMinutes, intensity: randomIntensity)
        }
    }

    private func updateProgram() {
        withAnimation(.snappy) {
            switch mode {
            case .free: program = freeMinutes == 0 ? nil : .freeRide(minutes: freeMinutes)
            case .presets: if !(program.map { p in TrainingProgram.presets(for: bike.equipment).contains(p) || custom.all.contains(p) } ?? false) {
                program = TrainingProgram.presets(for: bike.equipment).first
            }
            case .random: program = .random(minutes: randomMinutes, intensity: randomIntensity)
            }
        }
    }

    // MARK: - Start

    /// A training plan session: select it like a picked program and start.
    private func startPlanned(_ p: TrainingProgram) {
        mode = .presets
        program = p
        startTapped()
    }

    private func startBySiri() {
        if let p = SiriStart.planned(bike.equipment), !store.requiresPro(p) { return startPlanned(p) }
        if store.requiresPro(program) { mode = .free; program = nil }
        startTapped()
    }

    private func startTapped() {
        if !bike.isConnected { showPicker = true }
        else if store.requiresPro(program) { paywallReason = .training; showPaywall = true }
        else { withAnimation { showCountdown = true } }
    }

    @ViewBuilder private var startButton: some View {
        if verticalSizeClass == .compact {
            // iPhone landscape: the big circle would sit under the tab bar - a pill fits.
            startPill
        } else {
            startCircle
        }
    }

    private var startPill: some View {
        Button(action: startTapped) {
            Label(bike.isConnected ? "START" : "Gerät wählen", glyph: bike.isConnected ? "play.fill" : kind.icon, size: 18)
                .font(Theme.label(17)).tracking(1.5)
                .foregroundStyle(.black)
                .frame(maxWidth: .infinity).frame(height: 56)
                .background(Theme.accent.opacity(bike.isConnected ? 1 : 0.6), in: Capsule())
                .shadow(color: Theme.accent.opacity(bike.isConnected ? 0.4 : 0), radius: 16)
        }
        .buttonStyle(PressScaleStyle())
    }

    private var startCircle: some View {
        VStack(spacing: 10) {
            Button(action: startTapped) {
                ZStack {
                    Circle().fill(Theme.accent.opacity(0.15)).frame(width: 150, height: 150)
                        .scaleEffect(bike.isConnected ? 1 : 0.85)
                    Circle().fill(Theme.accent).frame(width: 118, height: 118)
                        .shadow(color: Theme.accent.opacity(0.6), radius: 24)
                    VStack(spacing: 0) {
                        Glyph("play.fill", size: 32)
                        Text("START").font(Theme.label(14)).tracking(2)
                    }
                    .foregroundStyle(.black)
                }
            }
            .buttonStyle(PressScaleStyle())
            // Not connected yet: still tappable, it opens the bike picker.
            .opacity(bike.isConnected ? 1 : 0.35)
            .animation(.spring, value: bike.isConnected)
            if !bike.isConnected {
                // The dimmed button looks disabled; say what a tap does (bike list + demo).
                Text("Antippen: Gerät wählen oder ohne Gerät ausprobieren")
                    .font(.footnote).foregroundStyle(Theme.dim)
                    .multilineTextAlignment(.center)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 4)
    }
}

/// Small caps heading that separates the home screen into clear steps.
struct SectionLabel: View {
    let text: LocalizedStringKey
    init(_ text: LocalizedStringKey) { self.text = text }

    var body: some View {
        Text(text).textCase(.uppercase)
            .font(Theme.label(12)).tracking(1.5)
            .foregroundStyle(Theme.dim)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }
}

/// Buttons shrink a little under the finger, like Apple Fitness.
struct PressScaleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .animation(.spring(duration: 0.25), value: configuration.isPressed)
    }
}

/// Big value you change by swiping sideways over a tick ruler - no tiny stepper buttons.
struct DurationScrubber: View {
    let values: [Int]
    @Binding var value: Int
    @State private var startIndex: Int?

    private var index: Int { values.firstIndex(of: value) ?? 0 }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(value == 0 ? "∞" : "\(value)")
                    .font(Theme.number(54))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Text(value == 0 ? "OFFEN" : "MIN").font(Theme.label(16)).foregroundStyle(Theme.accent)
                Spacer()
                Image(systemName: "chevron.left.chevron.right").foregroundStyle(Theme.dim)
            }
            GeometryReader { geo in
                HStack(spacing: 0) {
                    ForEach(values.indices, id: \.self) { i in
                        Capsule()
                            .fill(i == index ? Theme.accent : Color.white.opacity(i < index ? 0.5 : 0.18))
                            .frame(width: i == index ? 4 : 2, height: i == index ? 22 : 12)
                            .frame(maxWidth: .infinity)
                    }
                }
                .frame(height: 26)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .onChanged { g in
                        // Tap or drag anywhere on the ruler picks the nearest tick.
                        let i = Int((g.location.x / geo.size.width) * Double(values.count))
                        let clamped = min(max(i, 0), values.count - 1)
                        if values[clamped] != value { withAnimation(.snappy) { value = values[clamped] } }
                    })
            }
            .frame(height: 26)
            // Landmarks under the ruler, so ∞ and the minutes read as one scale.
            HStack(spacing: 0) {
                ForEach(values.indices, id: \.self) { i in
                    let v = values[i]
                    Text(v == 0 ? "∞" : (v % 30 == 0 ? "\(v)" : ""))
                        .font(.caption2.bold()).monospacedDigit()
                        .foregroundStyle(i == index ? Theme.accent : Theme.dim)
                        .fixedSize()
                        .frame(maxWidth: .infinity)
                }
            }
            .accessibilityHidden(true)
        }
        .sensoryFeedback(.selection, trigger: value)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(value == 0 ? Text("Unbegrenzt") : Text("\(value) Minuten"))
        .accessibilityAdjustableAction { dir in
            let i = min(max(index + (dir == .increment ? 1 : -1), 0), values.count - 1)
            value = values[i]
        }
    }
}

/// A preset as a large card with its interval profile, like a workout tile in Apple Fitness.
struct ProgramCard: View {
    let program: TrainingProgram
    let selected: Bool
    var locked = false
    var height: CGFloat = 230

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("\(program.totalSeconds / 60) MIN")
                    .font(Theme.label(12)).tracking(1)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(.white.opacity(0.12), in: Capsule())
                Spacer()
                if locked {
                    Text(verbatim: "PRO").font(Theme.label(11)).tracking(1).foregroundStyle(Theme.accent).padding(.horizontal, 7).padding(.vertical, 3).overlay(Capsule().strokeBorder(Theme.accent.opacity(0.7), lineWidth: 1))
                        .accessibilityLabel("Pro")
                }
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(selected ? Theme.accent : Theme.dim)
                    .contentTransition(.symbolEffect(.replace))
            }
            Spacer(minLength: 0)
            IntervalGraph(program: program, stepIndex: 0, stepRemaining: program.steps[0].seconds)
                .frame(height: height > 200 ? 54 : 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(program.name).font(.system(size: 24, weight: .bold)).lineLimit(1)
                Text(program.detail).font(.footnote).foregroundStyle(Theme.dim).lineLimit(1)
            }
        }
        .padding(18)
        .frame(height: height)
        .background(
            LinearGradient(colors: [Color(red: 0.14, green: 0.17, blue: 0.2), Color(red: 0.06, green: 0.07, blue: 0.09)],
                           startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: UC.Radius.lg, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: UC.Radius.lg, style: .continuous)
            .stroke(selected ? Theme.accent : .white.opacity(0.08), lineWidth: selected ? 2.5 : 1))
        .shadow(color: selected ? Theme.accent.opacity(0.3) : .clear, radius: 16)
        .contentShape(RoundedRectangle(cornerRadius: UC.Radius.lg))
    }
}

/// Opens the workout editor: nil = new training.
struct EditorRequest: Identifiable {
    let id = UUID()
    let program: TrainingProgram?
}

/// Editor sheet, .zwo file picker and import error, kept out of ConnectView's long modifier
/// chain (the type checker gives up otherwise).
private struct WorkoutTools: ViewModifier {
    @Binding var editing: EditorRequest?
    @Binding var showImporter: Bool
    @Binding var importError: String?
    let onSave: (TrainingProgram) -> Void
    let onImport: (Result<URL, Error>) -> Void

    func body(content: Content) -> some View {
        content
            .sheet(item: $editing) { request in
                WorkoutEditorView(original: request.program, onSave: onSave)
            }
            .fileImporter(isPresented: $showImporter,
                          allowedContentTypes: [UTType(filenameExtension: "zwo") ?? .xml, .xml],
                          onCompletion: onImport)
            .alert("Import fehlgeschlagen", isPresented: Binding(get: { importError != nil },
                                                                 set: { if !$0 { importError = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(importError ?? "")
            }
    }
}
