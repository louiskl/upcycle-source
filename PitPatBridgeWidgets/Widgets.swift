// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import ActivityKit
import AppIntents
import Charts
import SwiftUI
import WidgetKit

private let lime = Color(red: 0.72, green: 1.0, blue: 0.20)
private let heartPink = Color(red: 1.0, green: 0.35, blue: 0.42)
private let widgetBackground = LinearGradient(
    colors: [Color(red: 0.10, green: 0.12, blue: 0.17), Color(red: 0.02, green: 0.02, blue: 0.04)],
    startPoint: .top, endPoint: .bottom)

@main
struct PitPatWidgets: WidgetBundle {
    var body: some Widget {
        StatsWidget()
        LastRideWidget()
        RideLiveActivity()
    }
}

// MARK: - Stats widget (configurable period)

enum StatsPeriod: String, AppEnum {
    case week, month, all
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Zeitraum"
    static var caseDisplayRepresentations: [StatsPeriod: DisplayRepresentation] = [
        .week: "Diese Woche", .month: "Dieser Monat", .all: "Gesamt",
    ]
    var start: Date {
        switch self {
        case .week: return RideStore.startOfWeek
        case .month: return Calendar.current.dateInterval(of: .month, for: Date())?.start ?? Date()
        case .all: return .distantPast
        }
    }
}

struct StatsIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Statistik"
    static var description = IntentDescription("Deine Trainings im gewählten Zeitraum.")
    @Parameter(title: "Zeitraum", default: .week) var period: StatsPeriod
}

struct StatsEntry: TimelineEntry {
    let date: Date
    let period: StatsPeriod
    let rides: Int, seconds: Int, km: Double, kcal: Double
}

struct StatsProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> StatsEntry {
        StatsEntry(date: .now, period: .week, rides: 3, seconds: 5400, km: 42, kcal: 900)
    }
    func snapshot(for configuration: StatsIntent, in context: Context) async -> StatsEntry { entry(configuration) }
    func timeline(for configuration: StatsIntent, in context: Context) async -> Timeline<StatsEntry> {
        // The app reloads widgets after every ride; the hourly refresh only rolls over weeks.
        Timeline(entries: [entry(configuration)], policy: .after(.now.addingTimeInterval(3600)))
    }
    private func entry(_ c: StatsIntent) -> StatsEntry {
        let t = RideStore.totals(since: c.period.start)
        return StatsEntry(date: .now, period: c.period, rides: t.rides, seconds: t.seconds, km: t.km, kcal: t.kcal)
    }
}

struct StatsWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "PitPatStats", intent: StatsIntent.self, provider: StatsProvider()) { entry in
            StatsWidgetView(entry: entry).containerBackground(widgetBackground, for: .widget)
        }
        .configurationDisplayName("Upcycle Statistik")
        .description("Trainings, Zeit, Distanz und Kalorien – Zeitraum wählbar.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryCircular])
    }
}

struct StatsWidgetView: View {
    let entry: StatsEntry
    @Environment(\.widgetFamily) private var family

    private var hours: String { String(format: "%d:%02d h", entry.seconds / 3600, entry.seconds % 3600 / 60) }
    private var periodName: String {
        switch entry.period { case .week: String(localized: "Woche"); case .month: String(localized: "Monat"); case .all: String(localized: "Gesamt") }
    }

    var body: some View {
        switch family {
        case .accessoryCircular:
            VStack(spacing: 0) {
                Image(systemName: "figure.indoor.cycle").font(.caption)
                Text(Units.distanceText(entry.km, digits: 0)).font(.system(.title3).bold())
                Text(verbatim: Units.distanceUnit).font(.caption2)
            }
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                Label("Upcycle · \(periodName)", systemImage: "figure.indoor.cycle").font(.caption.bold())
                Text(verbatim: "\(Units.distanceText(entry.km, digits: 1)) \(Units.distanceUnit) · \(hours)").font(.caption)
                Text("\(entry.rides) Trainings · \(Int(entry.kcal)) kcal").font(.caption2)
            }
        case .systemMedium:
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    Label(periodName.uppercased(), systemImage: "figure.indoor.cycle").font(.caption.bold()).foregroundStyle(lime)
                    Text(Units.distanceText(entry.km, digits: 1))
                        .font(.system(size: 44, weight: .bold)).foregroundStyle(.white)
                    Text("Kilometer").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment: .leading, spacing: 8) {
                    stat("\(entry.rides)", "Trainings")
                    stat(hours, "Zeit")
                    stat("\(Int(entry.kcal))", "kcal")
                }
            }
        default:
            VStack(alignment: .leading, spacing: 2) {
                Label(periodName.uppercased(), systemImage: "figure.indoor.cycle").font(.caption2.bold()).foregroundStyle(lime)
                Spacer()
                Text(Units.distanceText(entry.km, digits: 1))
                    .font(.system(size: 38, weight: .bold)).foregroundStyle(.white)
                Text(String(localized: "km · \(entry.rides) Trainings").replacingOccurrences(of: "km", with: Units.distanceUnit)).font(.caption2).foregroundStyle(.secondary)
                Text(hours).font(.caption.bold()).foregroundStyle(.white)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func stat(_ value: String, _ label: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value).font(.system(.headline)).foregroundStyle(.white)
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
    }
}

// MARK: - Last ride widget (configurable curve)

enum RideCurve: String, AppEnum {
    case power, heartRate, speed, resistance
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Kurve"
    static var caseDisplayRepresentations: [RideCurve: DisplayRepresentation] = [
        .power: "Leistung", .heartRate: "Puls", .speed: "Tempo", .resistance: "Widerstand",
    ]
    var color: Color {
        switch self { case .power: lime; case .heartRate: heartPink; case .speed: .cyan; case .resistance: .orange }
    }
    func value(_ s: Ride.Sample) -> Double {
        switch self {
        case .power: Double(s.watts); case .heartRate: Double(s.heartRate)
        case .speed: s.speed; case .resistance: Double(s.resistance)
        }
    }
}

struct LastRideIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Letztes Training"
    static var description = IntentDescription("Dein letztes Training mit Verlaufskurve.")
    @Parameter(title: "Kurve", default: .power) var curve: RideCurve
}

struct LastRideEntry: TimelineEntry {
    let date: Date
    let ride: Ride?
    let curve: RideCurve
}

struct LastRideProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> LastRideEntry { LastRideEntry(date: .now, ride: nil, curve: .power) }
    func snapshot(for configuration: LastRideIntent, in context: Context) async -> LastRideEntry { entry(configuration) }
    func timeline(for configuration: LastRideIntent, in context: Context) async -> Timeline<LastRideEntry> {
        Timeline(entries: [entry(configuration)], policy: .never)
    }
    private func entry(_ c: LastRideIntent) -> LastRideEntry {
        var ride = RideStore.all().first.flatMap { RideStore.load($0.id) }
        // A widget only needs the shape of the curve.
        if let r = ride { ride?.samples = RideDetailDownsample.run(r.samples, to: 80) }
        return LastRideEntry(date: .now, ride: ride, curve: c.curve)
    }
}

enum RideDetailDownsample {
    static func run(_ samples: [Ride.Sample], to count: Int) -> [Ride.Sample] {
        let stride = max(1, samples.count / count)
        return samples.enumerated().compactMap { $0.offset % stride == 0 ? $0.element : nil }
    }
}

struct LastRideWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "PitPatLastRide", intent: LastRideIntent.self, provider: LastRideProvider()) { entry in
            LastRideView(entry: entry).containerBackground(widgetBackground, for: .widget)
        }
        .configurationDisplayName("Letztes Training")
        .description("Zusammenfassung und Kurve deines letzten Trainings – Kurve wählbar.")
        .supportedFamilies([.systemMedium, .systemLarge])
    }
}

struct LastRideView: View {
    let entry: LastRideEntry

    var body: some View {
        if let ride = entry.ride {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(ride.name).font(.headline).foregroundStyle(.white).lineLimit(1)
                    Spacer()
                    Text(ride.date, style: .relative).font(.caption2).foregroundStyle(.secondary)
                }
                HStack(spacing: 14) {
                    metric(String(format: "%d:%02d", ride.duration / 60, ride.duration % 60), "Zeit")
                    metric(Units.distanceText(ride.distanceKm, digits: 1), LocalizedStringKey(Units.distanceUnit))
                    metric("\(ride.avgWatts)", "Ø W")
                    if ride.avgHeartRate > 0 { metric("\(ride.avgHeartRate)", "Ø bpm") }
                }
                Chart(Array(ride.samples.enumerated()), id: \.offset) { item in
                    AreaMark(x: .value("t", item.offset), y: .value("v", entry.curve.value(item.element)))
                        .foregroundStyle(entry.curve.color.opacity(0.25))
                        .interpolationMethod(.monotone)
                    LineMark(x: .value("t", item.offset), y: .value("v", entry.curve.value(item.element)))
                        .foregroundStyle(entry.curve.color)
                        .interpolationMethod(.monotone)
                }
                .chartXAxis(.hidden)
                .chartYAxis(.hidden)
            }
        } else {
            VStack(spacing: 6) {
                Image(systemName: "figure.indoor.cycle").font(.largeTitle).foregroundStyle(lime)
                Text("Noch kein Training").font(.headline).foregroundStyle(.white)
            }
        }
    }

    private func metric(_ value: String, _ label: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value).font(.system(.title3).bold()).foregroundStyle(.white).monospacedDigit()
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
    }
}

// MARK: - Live Activity

struct RideLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: RideActivityAttributes.self) { context in
            LockScreenView(name: context.attributes.name, state: context.state)
                .activityBackgroundTint(Color.black.opacity(0.85))
                .activitySystemActionForegroundColor(lime)
        } dynamicIsland: { context in
            let s = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(s.mainValue).font(.system(size: 32, weight: .bold)).foregroundStyle(lime)
                        Text(verbatim: s.kind == .treadmill ? s.mainUnit.uppercased() : "WATT").font(.caption2.bold()).foregroundStyle(.secondary)
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    VStack(alignment: .trailing, spacing: 0) {
                        Text(s.heartRate > 0 ? "\(s.heartRate)" : "–")
                            .font(.system(size: 32, weight: .bold)).foregroundStyle(heartPink)
                        Text("BPM").font(.caption2.bold()).foregroundStyle(.secondary)
                    }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack {
                        // Fixed width: a running timer otherwise takes all the space it can get.
                        RideClock(state: s).foregroundStyle(.yellow).frame(width: 62, alignment: .leading)
                        Spacer()
                        Label { Text(verbatim: "\(s.cadence) \(s.kind.cadenceUnit)") } icon: { Image(systemName: "arrow.triangle.2.circlepath") }
                        Spacer()
                        Label { Text(verbatim: s.levelText) } icon: { Image(systemName: s.kind == .treadmill ? "arrow.up.right" : "dial.high") }
                        Spacer()
                        if let step = s.stepName, let ends = s.stepEnds, !s.isPaused {
                            Text("\(step) ") + Text(timerInterval: Date()...max(ends, Date()), countsDown: true)
                        } else {
                            Label { Text(verbatim: "\(Units.distanceText(s.distanceKm, digits: 1)) \(Units.distanceUnit)") } icon: { Image(systemName: "map") }
                        }
                    }
                    .font(.caption.bold())
                    .monospacedDigit()
                }
            } compactLeading: {
                Label { Text(s.mainValue) } icon: { Image(systemName: s.kind == .treadmill ? "figure.run" : "bolt.fill") }
                    .font(.caption.bold()).foregroundStyle(lime)
            } compactTrailing: {
                Text(s.heartRate > 0 ? "\(s.heartRate)♥" : "\(s.cadence)").font(.caption.bold())
                    .foregroundStyle(s.heartRate > 0 ? heartPink : .white)
            } minimal: {
                Text(s.mainValue).font(.caption2.bold()).foregroundStyle(lime)
            }
            .keylineTint(lime)
        }
    }
}

struct RideClock: View {
    let state: RideActivityAttributes.ContentState
    var body: some View {
        if state.isPaused {
            Text("Pause")
        } else {
            Text(timerInterval: state.clockStart...Date.distantFuture, countsDown: false).monospacedDigit()
        }
    }
}

struct LockScreenView: View {
    let name: String
    let state: RideActivityAttributes.ContentState

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label(name, systemImage: state.kind.symbol).font(.caption.bold()).foregroundStyle(lime).lineLimit(1)
                Spacer()
                RideClock(state: state).font(.system(.headline)).foregroundStyle(.yellow)
                    .frame(width: 70, alignment: .trailing)
            }
            // The two numbers a rider glances at; everything else is secondary.
            HStack(alignment: .firstTextBaseline) {
                big(state.mainValue, LocalizedStringKey(state.mainUnit), lime)
                Spacer()
                big(state.heartRate > 0 ? "\(state.heartRate)" : "–", "bpm", heartPink)
            }
            HStack(spacing: 0) {
                small("\(state.cadence)", LocalizedStringKey(state.kind.cadenceUnit))
                Spacer()
                if state.kind == .treadmill {
                    small(Units.paceText(state.speedKmh), LocalizedStringKey(Units.paceUnit))
                    Spacer()
                    small((state.incline ?? 0).formatted(.number.precision(.fractionLength(1))), "%")
                } else {
                    small(Units.speedText(state.speedKmh), LocalizedStringKey(Units.speedUnit))
                    Spacer()
                    small("\(state.resistance)", "Stufe")
                }
                Spacer()
                small(Units.distanceText(state.distanceKm, digits: 1), LocalizedStringKey(Units.distanceUnit))
            }
            if let step = state.stepName, let ends = state.stepEnds, !state.isPaused {
                HStack {
                    Text(step).font(.subheadline.bold()).lineLimit(1)
                    Spacer()
                    Text(timerInterval: Date()...max(ends, Date()), countsDown: true)
                        .font(.subheadline.bold()).monospacedDigit().foregroundStyle(lime)
                        .frame(width: 60, alignment: .trailing)
                }
            }
        }
        .padding(16)
        .foregroundStyle(.white)
    }

    private func big(_ value: String, _ unit: LocalizedStringKey, _ color: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(value).font(.system(size: 40, weight: .bold)).foregroundStyle(color).monospacedDigit()
            Text(unit).font(.caption.bold()).foregroundStyle(.secondary)
        }
        .lineLimit(1)
    }

    private func small(_ value: String, _ unit: LocalizedStringKey) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 2) {
            Text(value).font(.headline).monospacedDigit()
            Text(unit).font(.caption2).foregroundStyle(.secondary)
        }
        .lineLimit(1)
    }
}
