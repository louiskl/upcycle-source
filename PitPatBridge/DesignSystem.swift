// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import SwiftUI

// Look and feel: the Upcycle brand (Shared/UCBrand.swift) – near-black ground, lime as the one
// accent, Barlow Condensed numbers, one card surface. `Theme` is the older name the screens use;
// it now points at the brand tokens so every screen speaks the same language.

enum Theme {
    static let background = LinearGradient(colors: [UC.surface, UC.ground], startPoint: .top, endPoint: .bottom)
    static let card = UC.surface
    static let accent = UC.lime
    static let heart = UC.Metric.heart
    static let resistance = UC.Metric.resistance
    static let speed = UC.Metric.speed
    static let cadence = UC.Metric.cadence
    static let time = UC.Metric.time
    static let dim = UC.inkMuted

    /// Heart rate zone colors 1...5 (0 = no reading).
    static let zones: [Color] = UC.zones

    /// Numbers: Barlow Condensed, like a bike computer – tall, tight, easy to read mid-effort.
    static func number(_ size: CGFloat) -> Font { UC.display(size, .bold) }
    static func label(_ size: CGFloat = 11) -> Font { .system(size: size, weight: .semibold) }
}

// MARK: - Big metric (Fitness style)

struct BigMetric: View {
    let value: String
    let unit: LocalizedStringKey
    let color: Color
    var size: CGFloat = 44

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(value)
                .font(Theme.number(size))
                .monospacedDigit()
                .foregroundStyle(.white)
                .contentTransition(.numericText())
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(unit)
                .textCase(.uppercase)
                .font(Theme.label(size * 0.3))
                .foregroundStyle(color)
        }
    }
}

// MARK: - Power ring

/// The centerpiece: watts as a ring that fills toward `maxWatts`, resistance as 32 ticks
/// around it. Dragging up/down anywhere on it changes resistance (handled by the parent).
struct PowerRing: View {
    let watts: Int
    let resistance: Int
    let maxResistance: Int
    let zoneColor: Color
    var maxWatts: Double = 350
    /// ERG target, shown instead of the level while ERG holds the power.
    var ergTarget: Int? = nil
    /// Power is estimated (no power meter): marked with "≈".
    var estimated = false
    /// Shown instead of "Stufe n" (treadmill speed and hill, rower split).
    var caption: String? = nil

    var body: some View {
        GeometryReader { geo in
            let size = min(geo.size.width, geo.size.height)
            let line = size * 0.075
            ZStack {
                // Resistance ticks.
                ForEach(0..<maxResistance, id: \.self) { i in
                    Capsule()
                        .fill(i < resistance ? UC.ink.opacity(0.85) : Color.white.opacity(0.12))
                        .frame(width: size * 0.012, height: size * (i < resistance ? 0.05 : 0.035))
                        .offset(y: -size / 2 + size * 0.025)
                        .rotationEffect(.degrees(-135 + 270 * Double(i) / Double(maxResistance - 1)))
                }
                // Power track + fill.
                Circle()
                    .trim(from: 0, to: 0.75)
                    .stroke(Color.white.opacity(0.08), style: StrokeStyle(lineWidth: line, lineCap: .round))
                    .rotationEffect(.degrees(135))
                    .padding(size * 0.11)
                // Glow: a wide, faint arc underneath. A blur shadow here was redrawn every frame
                // of the per-second spring and was the biggest CPU cost of a ride.
                Circle()
                    .trim(from: 0, to: 0.75 * min(Double(watts) / maxWatts, 1))
                    .stroke(Theme.accent.opacity(0.18), style: StrokeStyle(lineWidth: line * 2.2, lineCap: .round))
                    .rotationEffect(.degrees(135))
                    .padding(size * 0.11)
                    .animation(.spring(duration: 0.6), value: watts)
                Circle()
                    .trim(from: 0, to: 0.75 * min(Double(watts) / maxWatts, 1))
                    .stroke(AngularGradient(colors: [UC.limeDeep, Theme.accent, Theme.accent],
                                            center: .center, startAngle: .degrees(0), endAngle: .degrees(270)),
                            style: StrokeStyle(lineWidth: line, lineCap: .round))
                    .rotationEffect(.degrees(135))
                    .padding(size * 0.11)
                    .animation(.spring(duration: 0.6), value: watts)
                VStack(spacing: -4) {
                    // Plain update: rolling digits (blurred per frame) every second were the
                    // biggest battery cost of a ride.
                    Text("\(watts)")
                        .font(Theme.number(size * 0.27))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                    Text(estimated ? "≈ WATT" : "WATT").font(Theme.label(size * 0.05)).tracking(3).foregroundStyle(Theme.accent)
                    HStack(spacing: 4) {
                        if let ergTarget {
                            Glyph("scope", size: size * 0.06)
                            Text("Auto \(ergTarget) W").contentTransition(.numericText())
                        } else if let caption {
                            Text(verbatim: caption).lineLimit(1).minimumScaleFactor(0.6)
                        } else {
                            Glyph("dial.high.fill", size: size * 0.06)
                            Text("Stufe \(resistance)").contentTransition(.numericText())
                        }
                    }
                    .font(Theme.label(size * 0.05))
                    .foregroundStyle(ergTarget == nil ? UC.inkMuted : Theme.accent)
                    .padding(.top, size * 0.04)
                    .animation(.snappy, value: ergTarget)
                }
            }
            .frame(width: size, height: size)
            .background(
                Circle().fill(RadialGradient(colors: [zoneColor.opacity(0.22), .clear],
                                             center: .center, startRadius: 0, endRadius: size * 0.55))
                    .animation(.easeInOut(duration: 1.2), value: zoneColor))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

// MARK: - Interval graph

/// Strava/Zwift-style workout profile: one block per step, height = resistance, width =
/// duration, already ridden part dimmed, a marker at "now".
struct IntervalGraph: View {
    let program: TrainingProgram
    let stepIndex: Int
    let stepRemaining: Int

    var body: some View {
        GeometryReader { geo in
            let total = Double(program.totalSeconds)
            let deltas = program.steps.compactMap(\.intensity)
            let lo = (deltas.min() ?? 0) - 2, hi = (deltas.max() ?? 0) + 1
            let done = Double(program.steps.prefix(stepIndex).reduce(0) { $0 + $1.seconds }
                              + program.steps[stepIndex].seconds - stepRemaining)
            HStack(alignment: .bottom, spacing: 1.5) {
                ForEach(Array(program.steps.enumerated()), id: \.offset) { i, step in
                    let level = step.intensity.map { ($0 - lo) / max(hi - lo, 1) } ?? 0.45
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(color(step.intensity, lo: lo, hi: hi).opacity(i < stepIndex ? 0.35 : 1))
                        .frame(width: max(geo.size.width * Double(step.seconds) / total - 1.5, 1),
                               height: geo.size.height * (0.2 + 0.8 * level))
                }
            }
            .frame(maxHeight: .infinity, alignment: .bottom)
            .overlay(alignment: .leading) {
                // Glow as a faint wide capsule, not a blur shadow: the cursor moves all ride long,
                // and a shadow would be re-blurred every frame.
                Capsule().fill(.white)
                    .frame(width: 3, height: geo.size.height + 8)
                    .background(Capsule().fill(.white.opacity(0.25)).frame(width: 9))
                    .offset(x: geo.size.width * done / total)
                    .animation(.linear(duration: 1), value: done)
            }
        }
    }

    private func color(_ delta: Double?, lo: Double, hi: Double) -> Color {
        guard let delta else { return Color.white.opacity(0.25) }
        let t = (delta - lo) / max(hi - lo, 1)
        switch t {
        case ..<0.3: return Theme.zones[1]
        case ..<0.55: return Theme.zones[2]
        case ..<0.75: return Theme.zones[3]
        case ..<0.9: return Theme.zones[4]
        default: return Theme.zones[5]
        }
    }
}

// MARK: - Slide to confirm

/// Ending a ride by accident mid-sprint would be painful, so it's a slide, not a tap.
struct SlideToConfirm: View {
    let label: LocalizedStringKey
    let icon: String
    let tint: Color
    let action: () -> Void

    @State private var offset: CGFloat = 0
    @State private var fired = false

    var body: some View {
        GeometryReader { geo in
            let knob = geo.size.height - 8
            let maxOffset = geo.size.width - knob - 8
            ZStack(alignment: .leading) {
                Capsule().fill(Color.black.opacity(0.5))
                Capsule().fill(tint.opacity(0.18))
                Capsule().fill(tint.opacity(0.35)).frame(width: offset + knob + 8)
                Text(label)
                    .font(Theme.label(15))
                    .foregroundStyle(.white.opacity(0.8 - offset / maxOffset * 0.8))
                    .frame(maxWidth: .infinity)
                Circle().fill(tint)
                    .overlay(Glyph(icon, size: 22).foregroundStyle(.white))
                    .frame(width: knob, height: knob)
                    .padding(4)
                    .offset(x: offset)
                    .gesture(DragGesture()
                        .onChanged { offset = min(max(0, $0.translation.width), maxOffset) }
                        .onEnded { _ in
                            if offset > maxOffset * 0.85 {
                                fired.toggle()
                                action()
                            }
                            withAnimation(.spring) { offset = 0 }
                        })
            }
            .contentShape(Capsule())
            // A tap does nothing on a slider: nudge the knob so it shows how (iPad tester tapped "Beenden", 17.12.2026).
            .onTapGesture {
                withAnimation(.spring(response: 0.25, dampingFraction: 0.5)) { offset = maxOffset * 0.3 }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { withAnimation(.spring) { offset = 0 } }
            }
        }
        .frame(height: 62)
        .sensoryFeedback(.success, trigger: fired)
    }
}

// MARK: - Connection orb

struct ConnectionOrb: View {
    enum State { case good, ready, waiting }

    let icon: String
    let title: LocalizedStringKey
    var subtitle: String = ""
    let state: State
    /// Shown instead of the icon when set, e.g. the live heart rate.
    var value: String? = nil
    /// No pulsing ring: optional things the rider never used (Rad-App, Albert 15.12.2026).
    var calm = false

    @SwiftUI.State private var pulse = false

    private var color: Color {
        switch state {
        case .good: return Theme.accent
        case .ready: return Theme.time
        case .waiting: return .white.opacity(0.5)
        }
    }

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                if state != .good, !calm {
                    Circle().stroke(color.opacity(0.5), lineWidth: 2)
                        .scaleEffect(pulse ? 1.35 : 1)
                        .opacity(pulse ? 0 : 1)
                        .animation(.easeOut(duration: 1.6).repeatForever(autoreverses: false), value: pulse)
                }
                Circle().fill(color.opacity(state == .good ? 0.22 : 0.1))
                Circle().stroke(color.opacity(state == .good ? 0.9 : 0.35), lineWidth: 2)
                if let value {
                    Text(value)
                        .font(Theme.number(30))
                        .monospacedDigit()
                        .foregroundStyle(.white)
                        .contentTransition(.numericText())
                        .animation(.snappy, value: value)
                } else {
                    Glyph(icon, size: 30)
                        .foregroundStyle(color)
                        .symbolEffect(.bounce, value: state == .good)
                }
                if state == .good {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(.black, Theme.accent)
                        .offset(x: 24, y: -24)
                        .transition(.scale.combined(with: .opacity))
                }
            }
            .frame(width: 68, height: 68)
            .shadow(color: state == .good ? color.opacity(0.5) : .clear, radius: 12)
            VStack(spacing: 1) {
                Text(title).font(Theme.label(13)).foregroundStyle(.white)
                if !subtitle.isEmpty {
                    Text(subtitle).font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Theme.dim).lineLimit(1).minimumScaleFactor(0.8)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .animation(.spring, value: state == .good)
        .onAppear { pulse = true }
    }
}

// MARK: - Countdown

/// 3 · 2 · 1 · LOS before the ride starts, like Apple Fitness.
struct CountdownOverlay: View {
    let onDone: () -> Void
    @State private var count = 3

    var body: some View {
        ZStack {
            Color.black.opacity(0.85).ignoresSafeArea()
            Text(count > 0 ? "\(count)" : "LOS!")
                .font(Theme.number(count > 0 ? 160 : 90))
                .foregroundStyle(Theme.accent)
                .shadow(color: Theme.accent.opacity(0.6), radius: 30)
                .id(count)
                .transition(.asymmetric(insertion: .scale(scale: 1.8).combined(with: .opacity),
                                        removal: .scale(scale: 0.4).combined(with: .opacity)))
        }
        .sensoryFeedback(.impact(weight: .heavy), trigger: count)
        .task {
            for next in [2, 1, 0] {
                try? await Task.sleep(for: .seconds(0.8))
                withAnimation(.spring(duration: 0.4)) { count = next }
            }
            try? await Task.sleep(for: .seconds(0.6))
            onDone()
        }
    }
}

// MARK: - Small parts

struct DiagRow: View {
    let label: LocalizedStringKey
    let value: String

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Text(label)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Theme.dim)
                .frame(width: 118, alignment: .leading)
            Text(value)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.white.opacity(0.8))
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// A heart that beats at the measured rate - a sharp "lub" pulse once per beat.
/// One short keyframe animation per beat instead of redrawing every frame: a whole ride long,
/// a 120 Hz TimelineView with an animated shadow cost the iPhone real battery.
struct BeatingHeart: View {
    let bpm: Int
    @State private var beats = 0

    var body: some View {
        Glyph("heart", size: 34)
            .foregroundStyle(Theme.heart)
            .keyframeAnimator(initialValue: 1.0, trigger: beats) { heart, scale in
                heart.scaleEffect(scale)
            } keyframes: { _ in
                CubicKeyframe(1.22, duration: 0.09)
                CubicKeyframe(1.0, duration: 0.22)
            }
            .frame(width: 40)
            .task(id: bpm) {
                while bpm > 0, !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(60 / Double(bpm)))
                    beats += 1
                }
            }
    }
}

/// The app icon's rider on a spin bike, drawn in code so it stays sharp and can move.
/// Coordinates are the icon's 1024 grid (Tools/icon/render.mjs). `time` drives the flywheel
/// spoke and the signal pulse; leave it at 0 for a still mark.
struct RiderMark: View {
    var color: Color = Theme.accent
    var time: Double = 0

    var body: some View {
        Canvas { ctx, size in
            let s = min(size.width, size.height) / 1024
            ctx.translateBy(x: (size.width - 1024 * s) / 2, y: (size.height - 1024 * s) / 2)
            ctx.scaleBy(x: s, y: s)
            ctx.translateBy(x: -44, y: 12)
            func stroke(_ pts: [CGPoint], _ w: CGFloat, _ c: Color) {
                var p = Path(); p.addLines(pts)
                ctx.stroke(p, with: .color(c), style: StrokeStyle(lineWidth: w, lineCap: .round, lineJoin: .round))
            }
            func arc(_ cx: Double, _ cy: Double, _ r: Double, _ a0: Double, _ a1: Double) -> [CGPoint] {
                stride(from: a0, through: a1, by: 3).map { a in
                    CGPoint(x: cx + r * cos(a * .pi / 180), y: cy + r * sin(a * .pi / 180))
                }
            }
            // Bike
            for line in [[(196, 850), (424, 850)], [(576, 850), (824, 850)], [(318, 850), (350, 524)],
                         [(262, 508), (418, 508)], [(700, 700), (628, 432)], [(628, 432), (736, 432)]] {
                stroke(line.map { CGPoint(x: $0.0, y: $0.1) }, 54, color)
            }
            // Rider
            for line in [[(360, 470), (560, 328)], [(560, 328), (706, 432)], [(360, 470), (524, 590), (470, 720)]] {
                stroke(line.map { CGPoint(x: $0.0, y: $0.1) }, 64, color)
            }
            ctx.fill(Path(ellipseIn: CGRect(x: 542, y: 150, width: 144, height: 144)), with: .color(color))
            // Flywheel with a turning spoke
            ctx.stroke(Path(ellipseIn: CGRect(x: 588, y: 588, width: 224, height: 224)), with: .color(color), lineWidth: 48)
            ctx.fill(Path(ellipseIn: CGRect(x: 666, y: 666, width: 68, height: 68)), with: .color(color))
            if time != 0 {
                let a = time * 5
                stroke([CGPoint(x: 700, y: 700), CGPoint(x: 700 + 70 * cos(a), y: 700 + 70 * sin(a))], 22, color)
            }
            // Signal waves ("smart"), pulsing outwards while animated
            for (i, w) in [(739.14, 372.27, 110.0, -77.5, 1.5), (746.28, 398.65, 180.0, -79.8, 3.8)].enumerated() {
                let pulse = time == 0 ? 1 : 0.35 + 0.65 * max(0, sin(time * 3 - Double(i) * 0.9))
                stroke(arc(w.0, w.1, w.2, w.3, w.4), 40, color.opacity(pulse))
            }
        }
        .accessibilityHidden(true)
    }
}

#if DEBUG
/// `-appPreview`: the App Store preview video drives itself (Tools/store-art/record-preview.sh).
enum AppPreview {
    static let isOn = ProcessInfo.processInfo.arguments.contains("-appPreview")
    static let homeSeconds = 4.0
}
#endif

// MARK: - Icons

/// Our own icon (medal style, `Assets/Icons`) for an SF Symbol name when we have one, else the symbol –
/// so screens keep their familiar names and still speak the brand language.
struct Glyph: View {
    let name: String
    var size: CGFloat

    init(_ name: String, size: CGFloat = 20) {
        self.name = name
        self.size = size
    }

    static let ours: [String: String] = [
        "figure.indoor.cycle": "spinbike", "heart": "heart", "heart.fill": "heart", "applewatch": "watch",
        "antenna.radiowaves.left.and.right": "bridge", "bolt.fill": "watts", "clock": "time", "timer": "time",
        "map": "distance", "chart.xyaxis.line": "history", "gearshape": "settings", "trophy.fill": "trophy",
        "play.fill": "start", "pause.fill": "pause", "scope": "target", "dial.high.fill": "resistance",
        "dice.fill": "dice", "infinity": "infinity", "plus": "plus", "lock.fill": "lock",
        "list.bullet.rectangle.fill": "programs", "square.and.pencil": "edit", "sparkles": "sparkle",
        "square.and.arrow.up": "share", "square.and.arrow.down": "import", "iphone": "iphone",
        "flag.checkered": "flag", "minus": "minus", "calendar": "calendar", "flame.fill": "kcal", "speedometer": "speed",
        // Machines (`Equipment.icon`).
        "spinbike": "spinbike", "treadmill": "treadmill", "rower": "rower", "elliptical": "elliptical",
    ]

    var body: some View {
        if let own = Self.ours[name] {
            UCIcon(name: own, size: size)
        } else {
            Image(systemName: name).font(.system(size: size * 0.8, weight: .bold)).frame(width: size, height: size)
        }
    }
}

extension Label where Title == Text, Icon == Glyph {
    init(_ title: LocalizedStringKey, glyph: String, size: CGFloat = 16) {
        self.init { Text(title) } icon: { Glyph(glyph, size: size) }
    }
}

/// Small "PRO" tag.
struct ProChip: View {
    var body: some View {
        Text(verbatim: "PRO").font(.caption2.weight(.heavy)).foregroundStyle(UC.lime)
            .padding(.horizontal, 6).padding(.vertical, 2).background(UC.limeSoft, in: Capsule())
    }
}
