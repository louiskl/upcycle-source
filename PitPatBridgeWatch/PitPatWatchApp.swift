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
    static let accent = Color(red: 0.72, green: 1.0, blue: 0.20)
    static let heart = Color(red: 1.0, green: 0.35, blue: 0.42)
    static let resistance = Color(red: 1.0, green: 0.62, blue: 0.18)
    static let speed = Color(red: 0.35, green: 0.85, blue: 1.0)
    static let cadence = Color(red: 0.72, green: 0.55, blue: 1.0)
    static let time = Color(red: 1.0, green: 0.85, blue: 0.2)
    static let card = Color.white.opacity(0.1)
    static let zones: [Color] = [.gray, Color(red: 0.4, green: 0.7, blue: 1.0), .green, .yellow, .orange, .red]

    static func number(_ size: CGFloat) -> Font { .system(size: size, weight: .bold).width(.condensed) }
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
                ReadyView(workout: workout)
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
                Text("Starte deine Fahrt auf dem iPhone")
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
    enum Page { case controls, overview, heart, bike, music }

    @ObservedObject var workout: WorkoutManager
    /// Store screenshots: `-shot heart|bike` opens that page.
    @State private var page = ["heart": Page.heart, "bike": .bike][UserDefaults.standard.string(forKey: "shot") ?? ""] ?? .overview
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
        }
        .tabViewStyle(.page(indexDisplayMode: isLuminanceReduced ? .never : .automatic))
        // Digital Crown = resistance, one level per detent, on every page.
        .focusable()
        .digitalCrownRotation($crown, from: -1000, through: 1000, by: 1, sensitivity: .low,
                              isContinuous: true, isHapticFeedbackEnabled: true)
        .onChange(of: crown) { _, value in
            let level = Int(value.rounded())
            if level != crownApplied {
                workout.changeResistance(by: level - crownApplied)
                crownApplied = level
            }
        }
        // Always-On: back to the main numbers when the wrist drops.
        .onChange(of: isLuminanceReduced) { _, reduced in
            if reduced { page = .overview }
        }
        // Pausing (here or on the iPhone) brings up the controls.
        .onChange(of: workout.state) { _, state in
            withAnimation { page = state == .paused ? .controls : .overview }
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
                LinkIcon(icon: "figure.indoor.cycle", ok: workout.bikeConnected && workout.phoneAlive)
            }
            if let step = workout.programStep {
                Text(step).font(WTheme.label(12)).foregroundStyle(WTheme.accent).lineLimit(1)
            }
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text("\(workout.watts)")
                    .font(WTheme.number(52))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Text("W").font(WTheme.label(14)).foregroundStyle(WTheme.accent)
                Spacer()
                VStack(alignment: .trailing, spacing: 0) {
                    Text("\(workout.resistance)").font(WTheme.number(26)).foregroundStyle(WTheme.resistance)
                    Image(systemName: "dial.high.fill").font(.system(size: 10)).foregroundStyle(WTheme.resistance)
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
                Tile(value: "\(workout.cadence)", unit: "RPM", color: WTheme.cadence)
                Tile(value: Units.speedText(workout.speedKmh), unit: LocalizedStringKey(Units.speedUnit.uppercased()), color: WTheme.speed)
            }
            GridRow {
                Tile(value: Units.distanceText(workout.distanceKm), unit: LocalizedStringKey(Units.distanceUnit.uppercased()), color: .white)
                Tile(value: "\(Int(workout.activeKcal))", unit: "KCAL", color: WTheme.heart)
            }
            GridRow {
                Tile(value: "\(workout.avgWatts)", unit: "Ø W", color: WTheme.accent)
                Tile(value: "\(workout.maxWatts)", unit: "MAX W", color: WTheme.resistance)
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
            .handGestureShortcut(.primaryAction)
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
