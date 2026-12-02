// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import SwiftUI

/// The ride screen. Apple Fitness-style: black canvas, one huge power ring in the middle,
/// big numbers below, the workout profile on top. Controls are gestures and large areas:
/// drag on the ring = resistance, double tap = pause, long press the profile = skip step,
/// slide to end.
struct ContentView: View {
    @ObservedObject var bike: BikeManager
    @ObservedObject var ftms: FTMSPeripheralManager
    @ObservedObject var heart: HeartRateManager
    @ObservedObject var watch: WatchLink
    @ObservedObject var runner: ProgramRunner
    @ObservedObject var session: RideSession
    @ObservedObject var erg: ErgController
    @ObservedObject var store: ProStore
    let onEnd: () -> Void

    @State private var dragSteps = 0
    @State private var bannerItem: UCBannerItem?
    @State private var isDragging = false
    @State private var showDiagnostics = false
    @State private var showSettings = false
    @State private var showPower = false
    @State private var showPaywall = false
    @State private var paywallReason = PaywallView.Reason.general
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    /// Two columns whenever the screen is wider than tall (iPhone and iPad landscape, wide Mac
    /// windows); portrait keeps one centered column.
    @State private var isWide = false
    /// Height left for the value tiles: a thin row when tight, a big 2 × 2 grid when there's room.
    @State private var tileAreaHeight: CGFloat = 0

    /// Strap wins when both are present: it's the more accurate sensor during hard efforts.
    private var heartRate: Int { heart.isConnected ? heart.bpm : watch.bpm }
    private var zone: Int { HeartZones.zone(heartRate) }

    var body: some View {
        content
            .onGeometryChange(for: Bool.self) { $0.size.width > $0.size.height } action: { isWide = $0 }
    }

    private var content: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            // Ambient glow in the current heart rate zone color.
            RadialGradient(colors: [Theme.zones[zone].opacity(0.18), .clear],
                           center: .top, startRadius: 0, endRadius: 500)
                .ignoresSafeArea()
                .animation(.easeInOut(duration: 1.5), value: zone)

            if isWide {
                HStack(spacing: 28) {
                    // Time and status sit above the ring: the right column needs every point of
                    // height for program, heart rate, values and pause (iPhone landscape).
                    VStack(spacing: 8) { bannerTop; ring }.frame(maxWidth: 620)
                    VStack(spacing: 12) { bridgeBanner; programSection; heartRow; metricTiles; pausePill }
                        .frame(maxWidth: 520)
                }
                .frame(maxWidth: 1200)
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
            } else {
                VStack(spacing: 14) {
                    bannerTop
                    bridgeBanner
                    programSection
                    ring.frame(maxHeight: horizontalSizeClass == .regular ? 460 : 290)
                        .layoutPriority(1)
                    heartRow
                    metricTiles
                    pausePill
                }
                .frame(maxWidth: 640)
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
            }

            if session.isPaused { pauseOverlay }
            if runner.isFinished { ConfettiView() }
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $showSettings) { SettingsView(bike: bike, ftms: ftms, heart: heart, watch: watch, store: store) }
        .sheet(isPresented: $showDiagnostics) { DiagnosticsView(bike: bike, ftms: ftms, heart: heart, watch: watch) }
        .sheet(isPresented: $showPower) { PowerSetupView(bike: bike) }
        .fullScreenCover(isPresented: $showPaywall) { PaywallView(store: store, reason: paywallReason) }
        .sensoryFeedback(.warning, trigger: store.bridgeLocked) { _, locked in locked }
        #if DEBUG
        // App Store preview video: climb the resistance like a rider dragging the ring.
        .task {
            guard AppPreview.isOn else { return }
            try? await Task.sleep(for: .seconds(4))
            for _ in 0..<6 { bike.adjustResistance(by: 1); try? await Task.sleep(for: .milliseconds(180)) }
        }
        // Simulator look at the milestone banner (`-bannerDemo YES`): a split, kept up for screenshots.
        .task {
            guard UserDefaults.standard.bool(forKey: "bannerDemo") else { return }
            for i in 0..<30 {
                bannerItem = i % 2 == 0
                    ? UCBannerItem(badge: "3", title: String(localized: "Kilometer \(3)"), subtitle: "Ø 31,4 km/h · ≈162 W · ♥ 148", trailing: "1:55 ▲")
                    : UCBannerItem(icon: "trophy", title: String(localized: "Neue Medaille: \(NSLocalizedString("medal.km-100.name", comment: ""))"),
                                   subtitle: String(localized: "Insgesamt \(100) km gefahren."))
                try? await Task.sleep(for: .seconds(2))
            }
        }
        #endif
        .sensoryFeedback(.selection, trigger: erg.targetWatts)
        .sensoryFeedback(.selection, trigger: bike.targetResistance)
        .sensoryFeedback(.impact(weight: .medium), trigger: session.isPaused)
        .sensoryFeedback(.success, trigger: runner.stepIndex)
        .onChange(of: session.banner) { _, b in
            guard let b else { return }
            bannerItem = UCBannerItem(icon: b.icon, badge: b.badge, title: b.title, subtitle: b.subtitle, trailing: b.trailing)
        }
    }

    /// Milestones and splits slide in over the top bar (time + status), never over the numbers.
    private var bannerTop: some View { topBar.ucBanner($bannerItem).zIndex(1) }

    // MARK: - Top bar

    private var topBar: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 0) {
                Text(String(format: "%d:%02d:%02d", session.elapsed / 3600, session.elapsed % 3600 / 60, session.elapsed % 60))
                    .font(Theme.number(40))
                    .monospacedDigit()
                    .foregroundStyle(UC.ink)
                if bike.showsDemoLook {
                    Text("DEMO").font(Theme.label(12)).tracking(2)
                        .foregroundStyle(Theme.accent)
                        .padding(.horizontal, 10).padding(.vertical, 4)
                        .background(UC.limeSoft, in: Capsule())
                        .accessibilityLabel("Demo-Modus, nichts wird gespeichert")
                }
            }
            Spacer()
            HStack(spacing: 10) {
                connectionDot("figure.indoor.cycle", bike.isConnected)
                connectionDot(heart.isConnected ? "heart.fill" : "applewatch", heartRate > 0)
                if store.bridgeLocked {
                    // Free bridge time used up: tap to unlock.
                    Button { openPaywall(.bridge) } label: {
                        Image(systemName: "lock.fill")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.black)
                            .frame(width: 28, height: 28)
                            .background(Theme.accent, in: Circle())
                    }
                    .accessibilityLabel("Rad-App freischalten")
                } else {
                    connectionDot("antenna.radiowaves.left.and.right", ftms.subscriberCount > 0)
                }
                Menu {
                    if runner.isRunning {
                        Button("Abschnitt überspringen", systemImage: "forward.end.fill") { runner.skipStep() }
                    }
                    Button(erg.isActive ? "ERG aus" : "ERG an", systemImage: "scope") { toggleErg() }
                    Button("Leistung & FTP", systemImage: "bolt.fill") { showPower = true }
                    Button("Einstellungen", systemImage: "slider.horizontal.3") { showSettings = true }
                    Button("Diagnose", systemImage: "waveform.path.ecg") { showDiagnostics = true }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 17, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 40, height: 40)
                        .background(Theme.card, in: Circle())
                }
            }
        }
        .padding(.top, 6)
    }

    private func connectionDot(_ icon: String, _ ok: Bool) -> some View {
        Glyph(icon, size: 15)
            .foregroundStyle(ok ? Theme.accent : Theme.dim)
            .frame(width: 28, height: 28)
            .background((ok ? Theme.accent : Color.white).opacity(0.1), in: Circle())
    }

    // MARK: - Program

    @ViewBuilder private var programSection: some View {
        if let program = runner.program {
            VStack(alignment: .leading, spacing: 8) {
                if runner.isFinished {
                    HStack {
                        Glyph("trophy.fill", size: 20).foregroundStyle(Theme.accent)
                        Text("\(program.name) geschafft!").font(Theme.label(18))
                        Spacer()
                        if let ftp = runner.ftpResult {
                            Text("FTP \(ftp) W").font(Theme.number(22)).foregroundStyle(Theme.accent)
                        }
                    }
                } else if let step = runner.currentStep {
                    HStack(alignment: .firstTextBaseline) {
                        Text(step.name).textCase(.uppercase).font(Theme.label(14)).tracking(1.5)
                            .foregroundStyle(Theme.accent)
                        Spacer()
                        Text(ProgramRunner.format(runner.stepRemaining))
                            .font(Theme.number(30))
                            .monospacedDigit()
                            .foregroundStyle(runner.stepRemaining <= 5 ? Theme.heart : .white)
                    }
                    IntervalGraph(program: program, stepIndex: runner.stepIndex, stepRemaining: runner.stepRemaining)
                        .frame(height: 46)
                }
            }
            .padding(14)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: UC.Radius.lg, style: .continuous))
            .contentShape(Rectangle())
            .onLongPressGesture { runner.skipStep() }
        }
    }

    // MARK: - Ring

    private var ring: some View {
        PowerRing(watts: bike.watts, resistance: Int(bike.targetResistance),
                  maxResistance: Int(BikeManager.maxResistance), zoneColor: Theme.zones[zone],
                  maxWatts: max(350, Double(UserDefaults.standard.ftp) * 1.6),
                  ergTarget: erg.targetWatts, estimated: !bike.capabilities.measuresPower)
            .scaleEffect(isDragging ? 1.04 : 1)
            .animation(.spring(duration: 0.3), value: isDragging)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 8)
                    .onChanged { value in
                        isDragging = true
                        let steps = Int(-value.translation.height / 24)
                        if steps != dragSteps {
                            // ERG: the same gesture moves the target power in 5 W steps.
                            if erg.isActive {
                                erg.adjust(by: (steps - dragSteps) * 5)
                            } else {
                                bike.adjustResistance(by: steps - dragSteps)
                            }
                            dragSteps = steps
                        }
                    }
                    .onEnded { _ in dragSteps = 0; isDragging = false })
            .onTapGesture(count: 2, perform: togglePause)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(bike.watts) Watt, Widerstand \(bike.targetResistance)")
            .accessibilityAdjustableAction { direction in
                bike.adjustResistance(by: direction == .increment ? 1 : -1)
            }
    }

    // MARK: - Metrics

    /// Heart rate gets its own row: the heart beats at the measured rate, zone bar on the right.
    private var heartRow: some View {
        HStack(alignment: .center, spacing: 14) {
            BeatingHeart(bpm: heartRate)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(heartRate > 0 ? "\(heartRate)" : "--")
                    .font(Theme.number(56))
                    .monospacedDigit()
                Text("BPM").font(Theme.label(13)).foregroundStyle(Theme.heart)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 6) {
                Text(zone > 0 ? "Z\(zone)" : "").font(Theme.number(22)).foregroundStyle(Theme.zones[zone])
                zoneBar
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Theme.zones[zone].opacity(0.12), in: RoundedRectangle(cornerRadius: UC.Radius.lg, style: .continuous))
        .animation(.easeInOut(duration: 0.8), value: zone)
    }

    /// The four values fill whatever height is left, so they read from the saddle: big numbers
    /// in a 2 × 2 grid instead of a thin row with empty space below.
    private var metricTiles: some View {
        let columns = tileAreaHeight >= 190 ? 2 : 4
        let tiles: [(String, LocalizedStringKey, Color)] = [
            // One calm language: white numbers, grey units – colour is kept for what means something (heart, zones).
            ("\(bike.cadence)", "rpm", UC.inkMuted),
            (Units.speedText(bike.speedKmh), LocalizedStringKey(Units.speedUnit), UC.inkMuted),
            (Units.distanceText(bike.distanceKm), LocalizedStringKey(Units.distanceUnit), UC.inkMuted),
            ("\(Int(session.kcal))", "kcal", UC.inkMuted),
        ]
        return Grid(horizontalSpacing: 10, verticalSpacing: 10) {
            ForEach(0..<(tiles.count / columns), id: \.self) { row in
                GridRow {
                    ForEach(0..<columns, id: \.self) { col in
                        let t = tiles[row * columns + col]
                        tile(t.0, t.1, t.2)
                    }
                }
            }
        }
        .frame(minHeight: isWide ? 58 : 84, maxHeight: 360)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tileAreaHeight = $0 }
    }

    private func tile(_ value: String, _ unit: LocalizedStringKey, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(unit).textCase(.uppercase).font(Theme.label(13)).foregroundStyle(color)
            // As large as the tile allows: shrinks to fit, never wraps.
            Text(value)
                .font(Theme.number(120))
                .monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.2)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: UC.Radius.md, style: .continuous))
    }

    private var zoneBar: some View {
        HStack(spacing: 3) {
            ForEach(1...5, id: \.self) { z in
                Capsule()
                    .fill(Theme.zones[z].opacity(z == zone ? 1 : 0.25))
                    .frame(width: z == zone ? 18 : 8, height: 6)
            }
        }
        .animation(.spring, value: zone)
    }

    // MARK: - Controls

    private var pausePill: some View {
        Button(action: togglePause) {
            Glyph("pause.fill", size: 30)
                .foregroundStyle(Theme.accent)
                .frame(maxWidth: .infinity)
                .frame(height: 60)
                .background(UC.surfaceRaised, in: Capsule())
                .overlay(Capsule().strokeBorder(Theme.accent.opacity(0.35), lineWidth: 1.5))
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityLabel("Pause")
    }

    /// Paused: the time stands still in the middle, resume is the big obvious pill, ending
    /// needs a deliberate swipe.
    private var pauseOverlay: some View {
        VStack(spacing: 14) {
            Spacer()
            Glyph("pause.fill", size: 34).foregroundStyle(Theme.accent)
            Text(String(format: "%d:%02d:%02d", session.elapsed / 3600, session.elapsed % 3600 / 60, session.elapsed % 60))
                .font(Theme.number(72)).monospacedDigit()
            HStack(spacing: 22) {
                Text(verbatim: "\(Units.distanceText(bike.distanceKm)) \(Units.distanceUnit)")
                Text(verbatim: "\(Int(session.kcal)) kcal")
                if let program = runner.program, !runner.isFinished { Text(program.name) }
            }
            .font(Theme.label(15)).foregroundStyle(Theme.dim)
            Spacer()
            Button(action: togglePause) {
                Label("Fortsetzen", glyph: "play.fill", size: 20)
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity)
                    .frame(height: 62)
                    .background(Theme.accent, in: Capsule())
            }
            .buttonStyle(PressScaleStyle())
            SlideToConfirm(label: "Beenden", icon: "stop.fill", tint: .red, action: onEnd)
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.ultraThinMaterial)
        .transition(.opacity.combined(with: .scale(scale: 1.04)))
    }

    /// ERG on: start from the current power (rounded to 5 W), or 60 % FTP when not riding yet.
    private func toggleErg() {
        if erg.isActive {
            erg.set(nil)
        } else if !store.isPro {
            openPaywall(.erg)
        } else {
            let start = bike.watts > 50 ? bike.watts / 5 * 5 : UserDefaults.standard.ftp * 6 / 10
            erg.set(start)
        }
    }

    private func openPaywall(_ reason: PaywallView.Reason) {
        paywallReason = reason
        showPaywall = true
    }

    // MARK: - Free bridge limit

    /// Free riders get the bridge for a while. Instead of the cycling app silently going quiet,
    /// count down the last two minutes and then say clearly what stopped (only the app link -
    /// the ride here goes on) and how to keep going.
    @ViewBuilder private var bridgeBanner: some View {
        let left = ProStore.FreeLimit.bridgeMinutes * 60 - store.bridgeSeconds
        if !store.isPro, store.bridgeLocked || (ftms.subscriberCount > 0 && left <= 120) {
            HStack(spacing: 12) {
                Glyph(store.bridgeLocked ? "pause.fill" : "timer", size: 24)
                    .foregroundStyle(store.bridgeLocked ? Theme.resistance : Theme.time)
                VStack(alignment: .leading, spacing: 1) {
                    if store.bridgeLocked {
                        Text("Rad-App pausiert").font(.system(size: 15, weight: .bold))
                        Text("Deine Fahrt hier läuft weiter.").font(.system(size: 13)).foregroundStyle(Theme.dim)
                    } else {
                        Text("Rad-App: noch \(ProgramRunner.format(left)) gratis").font(.system(size: 15, weight: .bold)).monospacedDigit()
                        Text("Mit Pro ohne Zeitlimit.").font(.system(size: 13)).foregroundStyle(Theme.dim)
                    }
                }
                Spacer(minLength: 8)
                Button { openPaywall(.bridge) } label: {
                    Text(store.bridgeLocked ? "Freischalten" : "Pro")
                        .font(Theme.label(14)).foregroundStyle(.black)
                        .padding(.horizontal, 14).frame(height: 36)
                        .background(Theme.accent, in: Capsule())
                }
                .buttonStyle(PressScaleStyle())
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: UC.Radius.md, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: UC.Radius.md, style: .continuous)
                .strokeBorder((store.bridgeLocked ? Theme.resistance : Theme.time).opacity(0.5), lineWidth: 1))
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }

    private func togglePause() {
        withAnimation(.snappy) { session.togglePause() }
        runner.isPaused = session.isPaused
        watch.setPaused(session.isPaused)
    }
}
