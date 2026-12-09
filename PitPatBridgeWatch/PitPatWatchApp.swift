// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import SwiftUI
import HealthKit
import WatchKit

/// The iPhone launches this app via `HKHealthStore.startWatchApp`, which arrives here as a
/// workout configuration: the workout is prepared (sensors warm, "ready" reported to the
/// iPhone) and starts when the ride starts - on the iPhone or here.
final class AppDelegate: NSObject, WKApplicationDelegate {
    let workout = WorkoutManager()

    func handle(_ workoutConfiguration: HKWorkoutConfiguration) {
        workout.prepare(with: workoutConfiguration)
    }

    /// watchOS relaunched the app after it quit mid-workout.
    func handleActiveWorkoutRecovery() {
        workout.recoverActiveWorkout()
    }

    /// Back in front (opened by hand, wrist raised): measure only if the iPhone wants it.
    func applicationDidBecomeActive() {
        workout.appBecameActive()
    }
}

@main
struct PitPatWatchApp: App {
    @WKApplicationDelegateAdaptor private var delegate: AppDelegate

    var body: some Scene {
        WindowGroup {
            RootView(workout: delegate.workout)
                .onAppear {
                    // Store screenshots run the demo without the Health prompt.
                    if !ProcessInfo.processInfo.arguments.contains("-storeShots") { delegate.workout.requestAuthorization() }
                    #if DEBUG
                    if ProcessInfo.processInfo.arguments.contains("-demo") { delegate.workout.startDemo() }
                    #endif
                }
        }
    }
}

// MARK: - Design (same language as the iPhone app)

enum WTheme {
    static let accent = UC.lime
    static let heart = UC.Metric.heart
    static let resistance = UC.Metric.resistance
    static let speed = UC.Metric.speed
    static let cadence = UC.Metric.cadence
    static let time = UC.Metric.time
    static let card = UC.surfaceRaised
    static let zones: [Color] = UC.zones

    static func number(_ size: CGFloat) -> Font { UC.display(size, .bold) }
    static func label(_ size: CGFloat) -> Font { .system(size: size, weight: .semibold) }
}

struct RootView: View {
    @ObservedObject var workout: WorkoutManager

    var body: some View {
        Group {
            if let summary = workout.summary {
                SummaryView(summary: summary) { workout.closeSummary() }
            } else if workout.isActive {
                WorkoutPager(workout: workout)
            } else {
                NavigationStack { ReadyView(workout: workout) }
            }
        }
        .animation(.smooth, value: workout.isActive)
    }
}

// MARK: - Ready

/// Before the ride: just the live heart rate, big. The ride is started on the iPhone.
struct ReadyView: View {
    @ObservedObject var workout: WorkoutManager

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 14) {
                LinkIcon(icon: "iphone", ok: workout.phoneAlive)
                LinkIcon(icon: "figure.indoor.cycle", ok: workout.bikeConnected)
                NavigationLink { WatchSettingsView() } label: {
                    Image(systemName: "gearshape.fill").font(.system(size: 12, weight: .bold)).foregroundStyle(.gray)
                        .frame(width: 26, height: 26).background(Color.gray.opacity(0.18), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Einstellungen")
            }
            Spacer(minLength: 0)
            if workout.healthDenied {
                // Without Health access the workout delivers no heart rate at all.
                Button { workout.requestAuthorization() } label: {
                    Image(systemName: "heart.slash.fill")
                        .font(.system(size: 40, weight: .bold))
                        .foregroundStyle(WTheme.heart)
                        .frame(width: 76, height: 76)
                        .background(WTheme.heart.opacity(0.15), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Health-Zugriff erlauben")
                // Denied permissions can't be asked again here: say where to switch them on.
                Text("Puls in Health auf dem iPhone erlauben")
                    .font(.footnote)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .foregroundStyle(.secondary)
            } else if workout.phase == .idle {
                // Resting between rides: no session, nothing measured.
                Image(systemName: "figure.indoor.cycle")
                    .font(.system(size: 40, weight: .bold))
                    .foregroundStyle(WTheme.accent)
                    .frame(width: 76, height: 76)
                    .background(WTheme.accent.opacity(0.15), in: Circle())
                Text("Starte dein Training auf dem iPhone")
                    .font(.footnote)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .foregroundStyle(.secondary)
            } else {
                BeatingHeart(bpm: workout.heartRate, size: 30)
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text(workout.heartRate > 0 ? "\(workout.heartRate)" : "--")
                        .font(WTheme.number(76))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                        .animation(.snappy, value: workout.heartRate)
                    Text("BPM").font(WTheme.label(13)).foregroundStyle(WTheme.heart)
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity)
    }
}

struct LinkIcon: View {
    let icon: String
    let ok: Bool

    var body: some View {
        Image(systemName: icon)
            .font(.system(size: 12, weight: .bold))
            .foregroundStyle(ok ? WTheme.accent : .gray)
            .frame(width: 26, height: 26)
            .background((ok ? WTheme.accent : .gray).opacity(0.18), in: Circle())
            .animation(.smooth, value: ok)
    }
}

// MARK: - Workout pages

struct WorkoutPager: View {
    enum Page: String { case controls, overview, heart, bike, music, settings }

    @ObservedObject var workout: WorkoutManager
    /// Store screenshots: `-shot heart|bike|settings` opens that page.
    @State private var page = ["heart": Page.heart, "bike": .bike, "settings": .settings][UserDefaults.standard.string(forKey: "shot") ?? ""] ?? WorkoutPager.startPage
    @AppStorage(WatchSettings.crown) private var crownOn = true
    /// The page chosen in the settings (overview, heart rate or bike values).
    static var startPage: Page { Page(rawValue: WatchSettings.start) ?? .overview }
    @State private var crown = 0.0
    @State private var crownApplied = 0
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced

    var body: some View {
        TabView(selection: $page) {
            ControlsView(workout: workout) { page = .overview }.tag(Page.controls)
            OverviewView(workout: workout).tag(Page.overview)
            HeartView(workout: workout).tag(Page.heart)
            BikeView(workout: workout).tag(Page.bike)
            NowPlayingView().tag(Page.music)
            NavigationStack { WatchSettingsView() }.tag(Page.settings)
        }
        .tabViewStyle(.page(indexDisplayMode: isLuminanceReduced ? .never : .automatic))
        // Digital Crown = resistance, one level per detent, on every page.
        .focusable(crownOn)
        .digitalCrownRotation($crown, from: -1000, through: 1000, by: 1, sensitivity: .low,
                              isContinuous: true, isHapticFeedbackEnabled: true)
        .onChange(of: crown) { _, value in
            let level = Int(value.rounded())
            if level != crownApplied, crownOn {
                workout.changeResistance(by: level - crownApplied)
                crownApplied = level
            }
        }
        .overlay(alignment: .top) {
            if let b = workout.banner, !isLuminanceReduced {
                WatchBanner(banner: b)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .task(id: b) {
                        try? await Task.sleep(for: .seconds(3.5))
                        withAnimation { workout.banner = nil }
                    }
                    .onTapGesture { withAnimation { workout.banner = nil } }
            }
        }
        .animation(.spring(duration: 0.45, bounce: 0.2), value: workout.banner)
        // Always-On: back to the main numbers when the wrist drops.
        .onChange(of: isLuminanceReduced) { _, reduced in
            if reduced { page = Self.startPage }
        }
        // Pausing (here or on the iPhone) brings up the controls.
        .onChange(of: workout.state) { _, state in
            withAnimation { page = state == .paused ? .controls : Self.startPage }
        }
    }
}

/// Elapsed time that respects pauses (the builder knows them). Ticks once a second, or once a
/// minute in Always-On mode, where seconds are hidden to save power.
struct ElapsedTimeView: View {
    let builder: HKLiveWorkoutBuilder?
    var size: CGFloat = 24
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced

    var body: some View {
        TimelineView(.periodic(from: .now, by: isLuminanceReduced ? 60 : 1)) { context in
            let elapsed = builder?.elapsedTime(at: context.date)
                ?? WorkoutManager.demoStart.map { context.date.timeIntervalSince($0) } ?? 0
            Text(Duration.seconds(elapsed).formatted(
                isLuminanceReduced ? .time(pattern: .hourMinute) : .time(pattern: .hourMinuteSecond)))
                .font(WTheme.number(size))
                .monospacedDigit()
                .foregroundStyle(WTheme.time)
        }
    }
}

/// A heart that beats at the measured rate.
struct BeatingHeart: View {
    let bpm: Int
    var size: CGFloat = 18
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced

    var body: some View {
        TimelineView(.animation(paused: bpm == 0 || isLuminanceReduced)) { context in
            let phase = context.date.timeIntervalSinceReferenceDate * Double(bpm) / 60
            let beat = pow(max(0, sin(phase * 2 * .pi)), 12)
            Image(systemName: bpm > 0 ? "heart.fill" : "heart")
                .font(.system(size: size, weight: .bold))
                .foregroundStyle(WTheme.heart)
                .scaleEffect(1 + 0.22 * beat)
        }
    }
}

struct OverviewView: View {
    @ObservedObject var workout: WorkoutManager

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                ElapsedTimeView(builder: workout.builder)
                Spacer()
                LinkIcon(icon: workout.equipment.symbol, ok: workout.bikeConnected && workout.phoneAlive)
            }
            if let step = workout.programStep {
                Text(step).font(WTheme.label(12)).foregroundStyle(WTheme.accent).lineLimit(1)
            }
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                // Treadmill: speed is what you run by (watts are an estimate); the hill sits where the level would.
                let treadmill = workout.equipment == .treadmill
                Text(treadmill ? Units.speedText(workout.speedKmh) : "\(workout.watts)")
                    .font(WTheme.number(52))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Text(verbatim: treadmill ? Units.speedUnit : "W").font(WTheme.label(14)).foregroundStyle(WTheme.accent)
                Spacer()
                VStack(alignment: .trailing, spacing: 0) {
                    if treadmill {
                        Text(workout.incline.formatted(.number.precision(.fractionLength(1)))).font(WTheme.number(26)).foregroundStyle(WTheme.resistance)
                        Text(verbatim: "%").font(WTheme.label(10)).foregroundStyle(WTheme.resistance)
                    } else {
                        Text("\(workout.resistance)").font(WTheme.number(26)).foregroundStyle(WTheme.resistance)
                        Image(systemName: "dial.high.fill").font(.system(size: 10)).foregroundStyle(WTheme.resistance)
                    }
                }
            }
            HStack(alignment: .center, spacing: 6) {
                BeatingHeart(bpm: workout.heartRate)
                Text(workout.heartRate > 0 ? "\(workout.heartRate)" : "--")
                    .font(WTheme.number(32))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Spacer()
                if workout.heartRateZone > 0 {
                    Text("Z\(workout.heartRateZone)")
                        .font(WTheme.number(18))
                        .foregroundStyle(WTheme.zones[workout.heartRateZone])
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(WTheme.zones[workout.heartRateZone].opacity(0.18), in: Capsule())
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .animation(.snappy, value: workout.watts)
    }
}

struct HeartView: View {
    @ObservedObject var workout: WorkoutManager

    var body: some View {
        VStack(spacing: 6) {
            BeatingHeart(bpm: workout.heartRate, size: 34)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(workout.heartRate > 0 ? "\(workout.heartRate)" : "--")
                    .font(WTheme.number(60))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Text("BPM").font(WTheme.label(12)).foregroundStyle(WTheme.heart)
            }
            HStack(spacing: 3) {
                ForEach(1...5, id: \.self) { z in
                    Capsule()
                        .fill(WTheme.zones[z].opacity(z == workout.heartRateZone ? 1 : 0.25))
                        .frame(height: z == workout.heartRateZone ? 9 : 5)
                }
            }
            .animation(.spring, value: workout.heartRateZone)
            HStack {
                stat("Ø", workout.avgHeartRate)
                Spacer()
                stat("MAX", workout.maxHeartRate)
            }
        }
    }

    private func stat(_ label: LocalizedStringKey, _ value: Int) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(label).font(WTheme.label(11)).foregroundStyle(.gray)
            Text(value > 0 ? "\(value)" : "--").font(WTheme.number(20)).monospacedDigit()
        }
    }
}

struct BikeView: View {
    @ObservedObject var workout: WorkoutManager

    var body: some View {
        Grid(horizontalSpacing: 6, verticalSpacing: 6) {
            GridRow {
                Tile(value: "\(workout.cadence)", unit: LocalizedStringKey(workout.equipment.cadenceUnit.uppercased()), color: WTheme.cadence)
                Tile(value: Units.speedText(workout.speedKmh), unit: LocalizedStringKey(Units.speedUnit.uppercased()), color: WTheme.speed)
            }
            GridRow {
                Tile(value: Units.distanceText(workout.distanceKm), unit: LocalizedStringKey(Units.distanceUnit.uppercased()), color: .white)
                Tile(value: "\(Int(workout.activeKcal))", unit: "KCAL", color: WTheme.heart)
            }
            GridRow {
                if workout.equipment == .treadmill {
                    Tile(value: Units.paceText(workout.speedKmh), unit: LocalizedStringKey(Units.paceUnit.uppercased()), color: WTheme.accent)
                    Tile(value: "\(workout.watts)", unit: "≈ W", color: WTheme.resistance)
                } else {
                    Tile(value: "\(workout.avgWatts)", unit: "Ø W", color: WTheme.accent)
                    Tile(value: "\(workout.maxWatts)", unit: "MAX W", color: WTheme.resistance)
                }
            }
        }
    }
}

struct Tile: View {
    let value: String
    let unit: LocalizedStringKey
    let color: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value)
                .font(WTheme.number(24))
                .monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.6)
            Text(unit).font(WTheme.label(9)).foregroundStyle(color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(WTheme.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// Pause/resume as a big pill; ending is hold-to-confirm (a ring fills while you hold), so a
/// stray tap mid-ride can't end it.
struct ControlsView: View {
    @ObservedObject var workout: WorkoutManager
    let didAct: () -> Void

    private var paused: Bool { workout.state == .paused }

    var body: some View {
        VStack(spacing: 10) {
            if paused {
                ElapsedTimeView(builder: workout.builder, size: 30)
            }
            Button { workout.togglePause(); didAct() } label: {
                Image(systemName: paused ? "play.fill" : "pause.fill")
                    .font(.system(size: 22, weight: .bold))
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(paused ? WTheme.accent : WTheme.time, in: Capsule())
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.plain)
            // Double tap (finger pinch) pauses/resumes without touching the screen.
            .primaryHandGesture()
            .accessibilityLabel(paused ? Text("Fortsetzen") : Text("Pause"))

            HoldToEnd { workout.end() }
        }
        .padding(.horizontal, 4)
    }
}

struct HoldToEnd: View {
    let action: () -> Void
    @State private var holding = false

    var body: some View {
        ZStack {
            Capsule().fill(Color.red.opacity(0.2))
            GeometryReader { geo in
                Capsule().fill(Color.red)
                    .frame(width: holding ? geo.size.width : 0)
                    .animation(holding ? .linear(duration: 1) : .spring, value: holding)
            }
            Image(systemName: "stop.fill")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(.white)
        }
        .frame(height: 44)
        .clipShape(Capsule())
        .onLongPressGesture(minimumDuration: 1, pressing: { holding = $0 }) {
            WKInterfaceDevice.current().play(.stop)
            action()
        }
        .accessibilityLabel("Gedrückt halten zum Beenden")
    }
}

// MARK: - Summary

struct SummaryView: View {
    let summary: WorkoutManager.Summary
    let done: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: "trophy.fill").foregroundStyle(WTheme.time)
                    Text(Duration.seconds(summary.duration).formatted(.time(pattern: .hourMinuteSecond)))
                        .font(WTheme.number(28)).monospacedDigit()
                }
                Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                    GridRow {
                        Tile(value: Units.distanceText(summary.distanceKm), unit: LocalizedStringKey(Units.distanceUnit.uppercased()), color: .white)
                        Tile(value: "\(Int(summary.kcal))", unit: "KCAL", color: WTheme.heart)
                    }
                    GridRow {
                        Tile(value: "\(summary.avgWatts)", unit: "Ø W", color: WTheme.accent)
                        Tile(value: "\(summary.maxWatts)", unit: "MAX W", color: WTheme.resistance)
                    }
                    GridRow {
                        Tile(value: summary.avgHeartRate > 0 ? "\(summary.avgHeartRate)" : "--", unit: "Ø BPM", color: WTheme.heart)
                        Tile(value: summary.maxHeartRate > 0 ? "\(summary.maxHeartRate)" : "--", unit: "MAX BPM", color: WTheme.heart)
                    }
                }
                Button(action: done) {
                    Image(systemName: "checkmark")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(.black)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(WTheme.accent, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

extension View {
    /// Double tap (watchOS 11+); older watches simply don't get the shortcut.
    @ViewBuilder func primaryHandGesture() -> some View {
        if #available(watchOS 11.0, *) { handGestureShortcut(.primaryAction) } else { self }
    }
}

/// Milestone / split card from the iPhone (texts already localized there).
struct WatchBanner: View {
    let banner: [String: String]

    var body: some View {
        HStack(spacing: 8) {
            if let badge = banner["badge"], !badge.isEmpty {
                Text(badge).font(UC.display(22)).foregroundStyle(UC.Metric.time)
                    .frame(width: 34, height: 34).background(UC.surface, in: RoundedRectangle(cornerRadius: 10))
            }
            VStack(alignment: .leading, spacing: 1) {
                HStack {
                    Text(banner["title"] ?? "").font(.system(size: 15, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
                    Spacer(minLength: 0)
                    Text(banner["trailing"] ?? "").font(.system(size: 13, weight: .semibold)).monospacedDigit()
                        .foregroundStyle(UC.lime)
                }
                if let sub = banner["subtitle"], !sub.isEmpty {
                    Text(sub).font(.system(size: 12)).foregroundStyle(UC.inkMuted).lineLimit(2).minimumScaleFactor(0.7)
                }
            }
        }
        .foregroundStyle(UC.ink)
        .padding(8)
        .background(UC.surfaceRaised, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(UC.lime.opacity(0.35)))
        .padding(.horizontal, 4)
        .accessibilityElement(children: .combine)
    }
}
