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
    var onDiscard: () -> Void = {}
    @State private var confirmDiscard = false
    /// 0...1 while the pause pill is held to end the ride.
    @State private var endHold: CGFloat = UserDefaults.standard.string(forKey: "shot") == "endhold" ? 0.6 : 0
    @State private var endHoldShown = UserDefaults.standard.string(forKey: "shot") == "endhold"

    @State private var dragSteps = 0
    /// Treadmill: target speed shown while dragging the speed dial; sent to the belt on release.
    @State private var speedPreview: Double?
    @State private var bannerItem: UCBannerItem?
    @AppStorage(RideTile.key) private var rideTilesBike = RideTile.store(RideTile.standard)
    @AppStorage(RideTile.key(.treadmill)) private var rideTilesTreadmill = ""
    @AppStorage(RideTile.key(.rower)) private var rideTilesRower = ""
    /// Each machine keeps its own four tiles.
    private var rideTiles: String {
        get {
            switch bike.equipment {
            case .treadmill: rideTilesTreadmill
            case .rower: rideTilesRower
            default: rideTilesBike
            }
        }
        nonmutating set {
            switch bike.equipment {
            case .treadmill: rideTilesTreadmill = newValue
            case .rower: rideTilesRower = newValue
            default: rideTilesBike = newValue
            }
        }
    }
    @State private var isDragging = false
    @State private var ringSize = CGSize.zero
    /// Angle where a turn of the ring last counted a step; nil = straight swipe.
    @State private var ringTurn: Double?
    @State private var showDiagnostics = false
    @State private var showSettings = false
    @State private var showPower = UserDefaults.standard.string(forKey: "shot") == "power"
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
                    VStack(spacing: 8) { bannerTop; hero }.frame(maxWidth: 620)
                    VStack(spacing: 12) { bridgeBanner; programSection; heartRow; metricTiles; controls }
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
                    hero.frame(maxHeight: horizontalSizeClass == .regular ? 460 : 290)
                        .layoutPriority(1)
                    heartRow
                    metricTiles
                    controls
                }
                .frame(maxWidth: 640)
                .padding(.horizontal, 20)
                .padding(.bottom, 8)
            }

            if session.isPaused { pauseOverlay }
            if runner.isFinished { ConfettiView() }
        }
        .preferredColorScheme(.dark)
        .alert("Training verwerfen?", isPresented: $confirmDiscard) {
            Button("Verwerfen", role: .destructive, action: onDiscard)
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Das Training wird nicht gespeichert – auch nicht in Apple Health oder Strava.")
        }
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
            if UserDefaults.standard.bool(forKey: "ghostDemo") {
                // Ghost banner look: overtaking an earlier ride.
                let day = Date().addingTimeInterval(-3 * 86_400).formatted(.dateTime.day().month(.abbreviated))
                for _ in 0..<30 {
                    bannerItem = UCBannerItem(icon: "ghost", title: String(localized: "Ghost überholt!"),
                                              subtitle: String(localized: "Gegen dein Training vom \(day)"), trailing: "+" + GhostRace.distance(24))
                    try? await Task.sleep(for: .seconds(2))
                }
                return
            }
            for i in 0..<30 {
                bannerItem = i % 2 == 0
                    ? UCBannerItem(badge: "3", title: String(localized: "Kilometer \(3)"), subtitle: "Ø 31,4 km/h · ≈162 W · ♥ 148", trailing: "1:55 ▲")
                    : UCBannerItem(icon: "trophy", title: String(localized: "Neue Medaille: \(NSLocalizedString("medal.km-100.name", comment: ""))"),
                                   subtitle: String(localized: "Insgesamt \(100) km geschafft."))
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
                connectionDot(bike.equipment.icon, bike.isConnected)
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
                    .accessibilityLabel(bike.equipment.appUnlock)
                } else {
                    connectionDot("antenna.radiowaves.left.and.right", ftms.subscriberCount > 0)
                }
                Menu {
                    if runner.isRunning {
                        Button("Abschnitt überspringen", systemImage: "forward.end.fill") { runner.skipStep() }
                    }
                    if canHoldWatts {
                        Button(erg.isActive ? "Auto-Watt aus" : "Auto-Watt an", systemImage: "scope") { toggleErg() }
                    }
                    Button("Deine Leistung", systemImage: "bolt.fill") { showPower = true }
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
                        VStack(alignment: .leading, spacing: 2) {
                            Text(bike.equipment.stepName(step.name)).textCase(.uppercase).font(Theme.label(14)).tracking(1.5)
                                .foregroundStyle(Theme.accent)
                            // Treadmill programs suggest a speed; the runner sets it with a tap (the app never moves the belt).
                            if bike.equipment == .treadmill, let hint = step.speedHint {
                                Text("Tempo-Tipp \(Units.speedText(hint)) \(Units.speedUnit)").font(Theme.label(13)).foregroundStyle(UC.inkMuted)
                            }
                        }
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

    /// Treadmill: the ticks are the hill (0…15 %), the caption speed and hill. Rower: the split under the watts.
    private var ringTicks: (value: Int, count: Int) {
        let incline = bike.inclinePercent ?? bike.targetIncline
        switch bike.equipment {
        case .treadmill: return (min(max(Int(incline.rounded()), 0), 15), 16)
        case .rower where !bike.capabilities.canSetResistance: return (0, LevelScale.shownMax)
        default: return (LevelScale.shown(Int(bike.targetResistance)), LevelScale.shownMax)
        }
    }

    private var ringCaption: String? {
        let incline = bike.inclinePercent ?? bike.targetIncline
        switch bike.equipment {
        case .treadmill:
            if bike.speedKmh <= 0.3, bike.capabilities.canSetSpeed { return String(localized: "Tippe +, um loszulaufen") }
            return "\(Units.speedText(bike.speedKmh)) \(Units.speedUnit) · \(incline.formatted(.number.precision(.fractionLength(1)))) %"
        case .rower where !bike.capabilities.canSetResistance:
            return "\(MachineMath.splitText(speedKmh: bike.speedKmh)) /500 m"
        default: return nil
        }
    }

    /// Treadmill with speed or hill control: the two dials are the main thing, power is secondary.
    @ViewBuilder private var hero: some View {
        if bike.equipment == .treadmill, bike.capabilities.canSetSpeed || bike.capabilities.canSetIncline { treadmillHero } else { ring }
    }

    private var treadmillHero: some View {
        let step = Units.imperial ? Units.kmPerMile * 0.1 : 0.5
        let speed = bike.speedKmh > 0.3 ? bike.speedKmh : bike.targetSpeed
        let shown = speedPreview ?? speed
        let incline = bike.inclinePercent ?? bike.targetIncline
        let sr = bike.capabilities.speedRange, ir = bike.capabilities.inclineRange
        return VStack(spacing: 10) {
            HStack(spacing: 12) {
                if bike.capabilities.canSetSpeed {
                    MachineDial(label: "Tempo", unit: Units.speedUnit, value: Units.speedText(shown),
                                fraction: shown / sr.upperBound, pending: speedPreview != nil,
                                hint: shown <= 0.3 ? "Hochziehen oder +" : nil,
                                minus: { bike.changeSpeed(by: -step) }, plus: { bike.changeSpeed(by: step) },
                                onDrag: { steps in
                                    // Same rule as the buttons: from standstill the belt starts at its lowest speed.
                                    speedPreview = speed <= 0.3 ? (steps > 0 ? sr.lowerBound : 0)
                                        : min(max(speed + Double(steps) * step, sr.lowerBound), sr.upperBound)
                                },
                                onEnd: { steps in
                                    if steps != 0 { bike.changeSpeed(by: Double(steps) * step) }
                                    speedPreview = nil
                                })
                }
                if bike.capabilities.canSetIncline {
                    MachineDial(label: "Steigung", unit: "%", value: incline.formatted(.number.precision(.fractionLength(1))),
                                fraction: (incline - ir.lowerBound) / max(ir.upperBound - ir.lowerBound, 1), pending: false, hint: nil,
                                minus: { bike.changeIncline(by: -0.5) }, plus: { bike.changeIncline(by: 0.5) },
                                onDrag: { steps in
                                    bike.changeIncline(by: Double(steps - dragSteps) * 0.5)
                                    dragSteps = steps
                                },
                                onEnd: { _ in dragSteps = 0 })
                }
            }
            HStack(spacing: 16) {
                Text(verbatim: "≈ \(bike.watts) W")
                Text(verbatim: "\(Units.paceText(bike.speedKmh)) \(Units.paceUnit)")
            }
            .font(Theme.label(14)).monospacedDigit().foregroundStyle(UC.inkMuted)
        }
        .sensoryFeedback(.selection, trigger: speedPreview)
        .sensoryFeedback(.selection, trigger: bike.targetSpeed)
        .sensoryFeedback(.selection, trigger: bike.targetIncline)
    }

    private var ring: some View {
        PowerRing(watts: bike.watts, resistance: ringTicks.value,
                  maxResistance: ringTicks.count, zoneColor: Theme.zones[zone],
                  maxWatts: max(350, Double(UserDefaults.standard.ftp) * 1.6),
                  ergTarget: erg.targetWatts, estimated: !bike.capabilities.measuresPower, caption: ringCaption)
            .scaleEffect(isDragging ? 1.04 : 1)
            .animation(.spring(duration: 0.3), value: isDragging)
            .contentShape(Rectangle())
            .onGeometryChange(for: CGSize.self) { $0.size } action: { ringSize = $0 }
            .gesture(
                DragGesture(minimumDistance: 8)
                    .onChanged { value in
                        let c = CGPoint(x: ringSize.width / 2, y: ringSize.height / 2)
                        func angle(_ p: CGPoint) -> Double { atan2(p.y - c.y, p.x - c.x) }
                        if !isDragging {
                            isDragging = true
                            // Started on the arc: follow it round (riders trace the circle, 14.12.2026).
                            // Started in the middle: swipe up/down as before.
                            let r = hypot(value.startLocation.x - c.x, value.startLocation.y - c.y)
                            ringTurn = r > min(ringSize.width, ringSize.height) * 0.3 ? angle(value.startLocation) : nil
                        }
                        if let last = ringTurn {
                            // Clockwise (the way the arc fills) = more. One step per 9°.
                            var d = angle(value.location) - last
                            if d > .pi { d -= 2 * .pi } else if d < -.pi { d += 2 * .pi }
                            let stepAngle = Double.pi / 20
                            let steps = Int(d / stepAngle)
                            if steps != 0 { nudge(steps); ringTurn = last + Double(steps) * stepAngle }
                        } else {
                            let steps = Int(-value.translation.height / 24)
                            if steps != dragSteps {
                                nudge(steps - dragSteps)
                                dragSteps = steps
                            }
                        }
                    }
                    .onEnded { _ in dragSteps = 0; ringTurn = nil; isDragging = false })
            .onTapGesture(count: 2, perform: togglePause)
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(bike.watts) Watt, Widerstand \(LevelScale.shown(Int(bike.targetResistance)))")
            .accessibilityAdjustableAction { direction in
                nudge(direction == .increment ? 1 : -1)
            }
            // − and + next to the ring: riders followed the circle with a finger instead of swiping up/down
            // (Albert, Sebastian, 14.12.2026). The swipe stays.
            .overlay(alignment: .bottom) {
                if canNudge {
                    HStack {
                        nudgeButton("−", -1).accessibilityLabel("Weniger")
                        Spacer()
                        nudgeButton("+", 1).accessibilityLabel("Mehr")
                    }
                    // Hug the ring: on iPad/landscape the ring's frame is much wider than the ring.
                    .frame(maxWidth: min(ringSize.width, ringSize.height) + 60)
                }
            }
    }

    /// What the ring's swipe and −/+ change. ERG: target power in 5 W steps. Treadmill: the hill.
    private func nudge(_ steps: Int) {
        if bike.equipment == .treadmill {
            bike.changeIncline(by: Double(steps) * 0.5)
        } else if erg.isActive {
            erg.adjust(by: steps * 5)
        } else {
            bike.adjustResistance(by: steps)
        }
    }

    /// Also for bikes we only read without their own power (cadence sensors on a console bike, Kettler Skylon via
    /// sensor, 15.12.2026): − / + tell the app the console's level, so the estimated watts follow it.
    private var canNudge: Bool {
        bike.equipment == .treadmill ? bike.capabilities.canSetIncline
            : (erg.isActive || bike.capabilities.canSetResistance || !bike.capabilities.measuresPower)
    }

    private func nudgeButton(_ symbol: String, _ steps: Int) -> some View {
        Button { nudge(steps) } label: {
            Text(verbatim: symbol).font(.system(size: 26, weight: .bold)).foregroundStyle(Theme.accent)
                .frame(width: 50, height: 50)
                .background(UC.surfaceRaised, in: Circle())
        }
        .buttonStyle(PressScaleStyle())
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
        // One calm language: white numbers, grey units – colour is kept for what means something (heart, zones).
        let tiles = RideTile.parse(rideTiles, kind: bike.equipment)
        return Grid(horizontalSpacing: 10, verticalSpacing: 10) {
            ForEach(0..<(tiles.count / columns), id: \.self) { row in
                GridRow {
                    ForEach(0..<columns, id: \.self) { col in
                        let i = row * columns + col
                        tile(value(tiles[i]), tiles[i].unit(bike.equipment), UC.inkMuted)
                            .contextMenu { tileMenu(i, tiles) }
                    }
                }
            }
        }
        .frame(minHeight: isWide ? 58 : 84, maxHeight: 360)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tileAreaHeight = $0 }
    }

    private func value(_ t: RideTile) -> String {
        let s = session.samples
        switch t {
        case .cadence: return "\(bike.cadence)"
        case .speed: return Units.speedText(bike.speedKmh)
        case .distance: return Units.distanceText(bike.distanceKm)
        case .kcal: return "\(Int(session.kcal))"
        case .resistance: return "\(LevelScale.shown(Int(bike.resistance)))"
        case .avgWatts: return s.isEmpty ? "0" : "\(s.map(\.watts).reduce(0, +) / s.count)"
        case .maxWatts: return "\(s.map(\.watts).max() ?? 0)"
        case .avgSpeed: return Units.speedText(session.elapsed > 0 ? bike.distanceKm / (Double(session.elapsed) / 3600) : 0)
        case .pace: return Units.paceText(bike.speedKmh)
        case .incline: return (bike.inclinePercent ?? bike.targetIncline).formatted(.number.precision(.fractionLength(1)))
        case .split: return MachineMath.splitText(speedKmh: bike.speedKmh)
        case .strokes: return bike.strokes.map(String.init) ?? "--"
        }
    }

    /// Long press a tile: swap what it shows (Pro).
    @ViewBuilder private func tileMenu(_ i: Int, _ tiles: [RideTile]) -> some View {
        if store.isPro {
            Picker(selection: Binding(get: { tiles[i] }, set: { var t = tiles; t[i] = $0; rideTiles = RideTile.store(t) })) {
                ForEach(RideTile.choices(bike.equipment)) { Text($0.title(bike.equipment)).tag($0) }
            } label: { Text("Kachel zeigt") }
        } else {
            Button("Trainings-Bildschirm anpassen (Pro)", systemImage: "lock.fill") { openPaywall(.general) }
        }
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

    /// Auto-Watt next to pause: visible instead of hidden in the menu – it's what makes a non-smart bike
    /// feel smart. Free riders see it too (with PRO) and land on the Auto-Watt paywall.
    @ViewBuilder private var controls: some View {
        if bike.equipment == .treadmill { pausePill } else { bikeControls }
    }

    private var canHoldWatts: Bool { bike.capabilities.canSetResistance || bike.capabilities.canSetTargetPower }

    private var bikeControls: some View {
        HStack(spacing: 10) {
            // A machine whose brake the app can't set (lever-only GR7, Schwinn 170, rowers…) has nothing
            // for Auto-Watt to hold (Dietmar, 14.12.2026).
            if canHoldWatts {
            Button(action: toggleErg) {
                VStack(spacing: 1) {
                    Text("Auto-Watt").font(.system(size: 13, weight: .bold))
                    if let w = erg.targetWatts { Text(verbatim: "\(w) W").font(Theme.number(18)).monospacedDigit() }
                    else if !store.isPro { Text(verbatim: "PRO").font(.system(size: 10, weight: .heavy)).foregroundStyle(UC.lime) }
                    else { Text("aus").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.dim) }
                }
                .foregroundStyle(erg.isActive ? Color.black : .white)
                .frame(width: 104, height: 60)
                .background(erg.isActive ? Theme.accent : UC.surfaceRaised, in: Capsule())
            }
            .buttonStyle(PressScaleStyle())
            .accessibilityValue(erg.isActive ? Text("an") : Text("aus"))
            }
            pausePill
        }
    }

    /// Tap = pause. Hold = a red line runs round the pill, full after 1.2 s ends the ride (Albert wanted an end
    /// button, Louis: on the pause button, 16.12.2026).
    private var pausePill: some View {
        let holding = endHoldShown
        return HStack(spacing: 8) {
            Glyph(holding ? "stop.fill" : "pause.fill", size: holding ? 22 : 30)
            if holding { Text("Beenden").font(.system(size: 17, weight: .bold)) }
        }
        .foregroundStyle(holding ? Color.red : Theme.accent)
        .frame(maxWidth: .infinity)
        .frame(height: 60)
        .background(UC.surfaceRaised, in: Capsule())
        .overlay(Capsule().strokeBorder(Theme.accent.opacity(holding ? 0 : 0.35), lineWidth: 1.5))
        .overlay(Capsule().inset(by: 1.5).trim(from: 0, to: endHold).stroke(Color.red, style: StrokeStyle(lineWidth: 3, lineCap: .round)))
        .scaleEffect(holding ? 0.97 : 1)
        .contentShape(Capsule())
        .onTapGesture(perform: togglePause)
        .onLongPressGesture(minimumDuration: 1.2) {
            endHold = 0
            onEnd()
        } onPressingChanged: { pressing in
            withAnimation(pressing ? .linear(duration: 1.2) : .easeOut(duration: 0.2)) { endHold = pressing ? 1 : 0 }
            // A normal tap must not flash "end": the label turns red only once it's clearly a hold.
            endHoldShown = false
            if pressing {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                    if endHold > 0 { withAnimation(.snappy) { endHoldShown = true } }
                }
            }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: endHoldShown) { _, shown in shown }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Pause")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { togglePause() }
        .accessibilityAction(named: "Beenden", onEnd)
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
            Button("Ohne Speichern beenden") { confirmDiscard = true }
                .font(Theme.label(14)).foregroundStyle(Theme.dim)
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
            runner.riderSetErg(on: false)
        } else if !store.isPro {
            openPaywall(.erg)
        } else {
            let start = bike.watts > 50 ? bike.watts / 5 * 5 : UserDefaults.standard.ftp * 6 / 10
            erg.set(start)
            runner.riderSetErg(on: true)
            // First time: say what just happened, in one line.
            if !UserDefaults.standard.bool(forKey: "ergExplained") {
                UserDefaults.standard.set(true, forKey: "ergExplained")
                bannerItem = UCBannerItem(icon: "target", title: String(localized: "Auto-Watt hält \(start) W"),
                                          subtitle: String(localized: "Der Widerstand passt sich an, egal wie schnell du trittst. Ring drehen oder − / + = mehr oder weniger Watt."), seconds: 6)
            }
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
                        Text(bike.equipment.appPaused).font(.system(size: 15, weight: .bold))
                        Text("Dein Training hier läuft weiter.").font(.system(size: 13)).foregroundStyle(Theme.dim)
                    } else {
                        Text(bike.equipment.appFreeLeft(ProgramRunner.format(left))).font(.system(size: 15, weight: .bold)).monospacedDigit()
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
        if session.isPaused { bike.stopBelt() }
        watch.setPaused(session.isPaused)
    }
}

/// Treadmill speed or hill: a tall card with + on top and − below, draggable up and down. Fills from the bottom
/// like a gauge. `pending`: the value is a target still being chosen (speed is sent on release).
private struct MachineDial: View {
    let label: LocalizedStringKey
    let unit: String
    let value: String
    let fraction: Double
    let pending: Bool
    let hint: LocalizedStringKey?
    let minus: () -> Void
    let plus: () -> Void
    let onDrag: (Int) -> Void
    let onEnd: (Int) -> Void
    @State private var steps = 0
    @State private var dragging = false
    private let shape = RoundedRectangle(cornerRadius: 28, style: .continuous)

    var body: some View {
        VStack(spacing: 0) {
            round("+", plus).accessibilityLabel("Mehr")
            Spacer(minLength: 6)
            Text(label).textCase(.uppercase).font(Theme.label(12)).tracking(1.5)
                .foregroundStyle(pending ? Theme.accent : UC.inkMuted)
            Text(verbatim: value).font(Theme.number(64)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.5)
                .foregroundStyle(pending ? Theme.accent : UC.ink)
                .contentTransition(.numericText()).animation(.snappy, value: value)
            Group { if let hint { Text(hint) } else { Text(verbatim: unit) } }
                .font(Theme.label(13)).foregroundStyle(UC.inkMuted).lineLimit(1).minimumScaleFactor(0.7)
            Spacer(minLength: 6)
            round("−", minus).accessibilityLabel("Weniger")
        }
        .padding(.vertical, 12)
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            shape.fill(UC.surface)
                .overlay(alignment: .bottom) {
                    GeometryReader { g in
                        LinearGradient(colors: [Theme.accent.opacity(0.30), Theme.accent.opacity(0.06)], startPoint: .top, endPoint: .bottom)
                            .frame(height: g.size.height * min(max(fraction, 0), 1))
                            .frame(maxHeight: .infinity, alignment: .bottom)
                    }
                }
                .clipShape(shape)
                .animation(.easeOut(duration: 0.35), value: fraction)
        }
        .overlay(shape.strokeBorder(Theme.accent.opacity(dragging ? 0.7 : 0.14), lineWidth: 1.5))
        .scaleEffect(dragging ? 1.02 : 1)
        .animation(.spring(duration: 0.3), value: dragging)
        .contentShape(shape)
        .gesture(
            DragGesture(minimumDistance: 6)
                .onChanged { v in
                    dragging = true
                    let s = Int(-v.translation.height / 22)
                    if s != steps { steps = s; onDrag(s) }
                }
                .onEnded { _ in onEnd(steps); steps = 0; dragging = false })
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(label))
        .accessibilityValue(Text(verbatim: "\(value) \(unit)"))
        .accessibilityAdjustableAction { $0 == .increment ? plus() : minus() }
    }

    private func round(_ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(verbatim: symbol).font(.system(size: 28, weight: .bold)).foregroundStyle(Theme.accent)
                .frame(width: 56, height: 56)
                .background(UC.surfaceRaised, in: Circle())
        }
        .buttonStyle(PressScaleStyle())
    }
}
