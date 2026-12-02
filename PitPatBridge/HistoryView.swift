// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import SwiftUI
import Charts

/// Past rides, newest first, with weekly totals on top and a detail page per ride.
struct HistoryView: View {
    @ObservedObject var store: ProStore
    @State private var rides: [Ride] = []
    @State private var showPaywall = false
    @State private var path: [Ride] = []

    /// Without Pro only the newest rides are shown; older ones stay saved and reappear.
    private var visibleRides: [Ride] {
        store.isPro ? rides : Array(rides.prefix(ProStore.FreeLimit.historyRides))
    }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section {
                    WeekHeader(rides: rides)
                }
                if rides.isEmpty {
                    Text("Noch keine Fahrten. Jede Fahrt ab einer Minute wird hier gespeichert.")
                        .foregroundStyle(.secondary)
                }
                ForEach(visibleRides) { ride in
                    NavigationLink(value: ride) { RideRow(ride: ride) }
                        // Long press: quick look at the ride's curve, share or delete.
                        .contextMenu {
                            ShareLink(item: shareText(ride)) { Label("Teilen", systemImage: "square.and.arrow.up") }
                            ShareLink(item: RideFile(ride: ride, format: .tcx), preview: SharePreview(ride.name)) {
                                Label("TCX", systemImage: "doc")
                            }
                            ShareLink(item: RideFile(ride: ride, format: .fit), preview: SharePreview(ride.name)) {
                                Label("FIT", systemImage: "doc")
                            }
                            if Strava.shared.isConnected && Strava.shared.activityURL(ride.id) == nil {
                                Button("Auf Strava hochladen", systemImage: "arrow.up.circle") {
                                    Task { await Strava.shared.upload(ride) }
                                }
                            }
                            Button("Löschen", systemImage: "trash", role: .destructive) {
                                withAnimation { RideStore.delete(ride.id); rides = RideStore.all() }
                            }
                        } preview: {
                            RidePreview(ride: ride)
                        }
                }
                .onDelete { offsets in
                    offsets.map { visibleRides[$0].id }.forEach(RideStore.delete)
                    rides = RideStore.all()
                }
                if rides.count > visibleRides.count {
                    Button { showPaywall = true } label: {
                        Label("\(rides.count - visibleRides.count) ältere Fahrten mit Pro", systemImage: "lock.fill")
                            .foregroundStyle(Theme.accent)
                    }
                }
            }
            .navigationTitle("Verlauf")
            .navigationDestination(for: Ride.self) { RideDetailView(summary: $0) }
            .refreshable { rides = RideStore.all() }
        }
        .onAppear {
            rides = RideStore.all()
            if UserDefaults.standard.string(forKey: "shot") == "detail", path.isEmpty, let first = rides.first { path = [first] }
            #if DEBUG
            if AppPreview.isOn, path.isEmpty, let first = rides.first {
                Task { try? await Task.sleep(for: .seconds(2.5)); path = [first] }
            }
            #endif
        }
        .fullScreenCover(isPresented: $showPaywall) { PaywallView(store: store, reason: .history) }
    }
}

private func shareText(_ ride: Ride) -> String {
    let km = Units.distanceText(ride.distanceKm, digits: 1)
    var text = String(localized: "🚴 \(ride.name): \(ProgramRunner.format(ride.duration)) min, \(km) km, Ø \(ride.avgWatts) W")
        .replacingOccurrences(of: " km,", with: " \(Units.distanceUnit),")   // ponytail: unit swap in the translated text
    if ride.avgHeartRate > 0 { text += String(localized: ", Ø \(ride.avgHeartRate) bpm") }
    return text + " – Upcycle"
}

private struct RidePreview: View {
    let ride: Ride
    @State private var full: Ride?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(ride.name).font(.headline)
            RideRow(ride: ride)
            if let full, !full.samples.isEmpty {
                Chart(Array(RideDetailView.downsample(full.samples).enumerated()), id: \.offset) { item in
                    AreaMark(x: .value("t", item.offset), y: .value("W", item.element.watts))
                        .foregroundStyle(LinearGradient(colors: [Theme.accent.opacity(0.5), .clear],
                                                        startPoint: .top, endPoint: .bottom))
                    LineMark(x: .value("t", item.offset), y: .value("W", item.element.watts))
                        .foregroundStyle(Theme.accent)
                }
                .chartXAxis(.hidden)
                .frame(height: 120)
            }
        }
        .padding()
        .frame(width: 340)
        .background(Color.black)
        .onAppear { full = RideStore.load(ride.id) }
    }
}

private struct WeekHeader: View {
    let rides: [Ride]

    var body: some View {
        let week = rides.filter { $0.date >= RideStore.startOfWeek }
        HStack {
            stat("\(week.count)", "Fahrten")
            Spacer()
            let seconds = week.reduce(0) { $0 + $1.duration }
            stat("\(seconds / 3600):\(String(format: "%02d", seconds % 3600 / 60))", "Stunden")
            Spacer()
            stat(Units.distanceText(week.reduce(0) { $0 + $1.distanceKm }, digits: 1), LocalizedStringKey(Units.distanceUnit))
            Spacer()
            stat("\(Int(week.reduce(0) { $0 + $1.kcal }))", "kcal")
        }
        .padding(.vertical, 4)
        .overlay(alignment: .topLeading) {
            Text("DIESE WOCHE").font(.caption2.bold()).foregroundStyle(.secondary).offset(y: -18)
        }
        .padding(.top, 14)
    }

    private func stat(_ value: String, _ label: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value).font(.system(.title3).weight(.bold)).monospacedDigit()
                .foregroundStyle(Theme.accent)
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
    }
}

private struct RideRow: View {
    let ride: Ride

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(ride.name).font(.headline)
                Spacer()
                Text(ride.date.formatted(.dateTime.day().month(.abbreviated).hour().minute()))
                    .font(.caption).foregroundStyle(.secondary)
            }
            HStack(spacing: 12) {
                Label { Text(ProgramRunner.format(ride.duration)) } icon: { Glyph("clock", size: 13) }
                Label { Text(verbatim: "\(Units.distanceText(ride.distanceKm, digits: 1)) \(Units.distanceUnit)") } icon: { Glyph("map", size: 13) }
                Label("\(ride.avgWatts) W", glyph: "bolt.fill", size: 13)
                if ride.avgHeartRate > 0 { Label("\(ride.avgHeartRate)", glyph: "heart.fill", size: 13) }
            }
            .labelStyle(TightLabel())
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
        }
        .padding(.vertical, 2)
    }
}

/// Icon close to its value, so four values fit one row on a narrow iPhone.
private struct TightLabel: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) { configuration.icon; configuration.title }
    }
}

/// One ride: totals plus a chart per metric over time.
struct RideDetailView: View {
    let summary: Ride
    @State private var ride: Ride?

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                statsGrid
                StravaButton(ride: summary)
                if let ride, !ride.samples.isEmpty {
                    let points = Self.downsample(ride.samples)
                    MetricChart(title: "Puls", unit: "bpm", color: Theme.heart, points: points, value: \.heartRate,
                                skipZero: true)
                    MetricChart(title: "Leistung", unit: "W", color: Theme.accent, points: points, value: \.watts)
                    MetricChart(title: "Tempo", unit: LocalizedStringKey(Units.speedUnit), color: .cyan, points: points,
                                value: \.speedInt)
                    MetricChart(title: "Widerstand", unit: "Stufe", color: .orange, points: points,
                                value: \.resistance, stepped: true)
                    MetricChart(title: "Kadenz", unit: "rpm", color: .purple, points: points, value: \.cadence)
                }
            }
            .padding()
        }
        .background(Theme.background.ignoresSafeArea())
        .navigationTitle(summary.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ExportMenu(ride: summary) }
        .onAppear { ride = RideStore.load(summary.id) }
    }

    private var statsGrid: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: 10)], spacing: 10) {
            tile(ProgramRunner.format(summary.duration), "Fahrzeit")
            tile("\(Units.distanceText(summary.distanceKm)) \(Units.distanceUnit)", "Distanz")
            tile(String(localized: "\(Int(summary.kcal)) kcal"), "Energie")
            tile("\(summary.avgWatts) / \(summary.maxWatts) W", "Ø / Max Watt")
            tile(summary.avgHeartRate > 0 ? "\(summary.avgHeartRate) / \(summary.maxHeartRate)" : "–", "Ø / Max Puls")
            tile("\(Units.speedText(summary.avgSpeed)) \(Units.speedUnit)", "Ø Tempo")
            tile(String(localized: "\(summary.avgCadence) rpm"), "Ø Kadenz")
            tile(summary.avgResistance.formatted(.number.precision(.fractionLength(1))), "Ø Widerstand")
            // Narrow tiles (iPad landscape fits all nine in one row): fall back to a shorter date.
            tile("Start") {
                ViewThatFits(in: .horizontal) {
                    tileValue(summary.date.formatted(.dateTime.day().month(.abbreviated).hour().minute()))
                    tileValue(summary.date.formatted(.dateTime.day().month(.twoDigits).hour().minute()))
                    tileValue(summary.date.formatted(.dateTime.day().month(.twoDigits)))
                }
            }
        }
    }

    private func tile(_ value: String, _ label: LocalizedStringKey) -> some View {
        tile(label) { tileValue(value).minimumScaleFactor(0.7) }
    }

    private func tileValue(_ value: String) -> some View {
        Text(value).font(.system(.subheadline).weight(.bold)).monospacedDigit().lineLimit(1)
    }

    private func tile(_ label: LocalizedStringKey, @ViewBuilder value: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            value()
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    /// Long rides have thousands of samples; ~300 points look the same and draw fast.
    static func downsample(_ samples: [Ride.Sample]) -> [Ride.Sample] {
        let stride = max(1, samples.count / 300)
        return samples.enumerated().compactMap { $0.offset % stride == 0 ? $0.element : nil }
    }
}

extension Ride.Sample {
    var speedInt: Int { Int(Units.speed(speed).rounded()) }
}

private struct MetricChart: View {
    let title: LocalizedStringKey
    let unit: LocalizedStringKey
    let color: Color
    let points: [Ride.Sample]
    let value: KeyPath<Ride.Sample, Int>
    var skipZero = false
    var stepped = false

    var body: some View {
        let shown = skipZero ? points.filter { $0[keyPath: value] > 0 } : points
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                if let maxValue = shown.map({ $0[keyPath: value] }).max() {
                    (Text("max \(maxValue) ") + Text(unit)).font(.caption).foregroundStyle(.secondary)
                }
            }
            if shown.isEmpty {
                Text("Keine Daten").font(.caption).foregroundStyle(.secondary).frame(height: 120)
            } else {
                Chart(shown, id: \.t) { s in
                    LineMark(x: .value("Minute", Double(s.t) / 60), y: .value("y", s[keyPath: value]))
                        .interpolationMethod(stepped ? .stepEnd : .monotone)
                        .foregroundStyle(color)
                    AreaMark(x: .value("Minute", Double(s.t) / 60), y: .value("y", s[keyPath: value]))
                        .interpolationMethod(stepped ? .stepEnd : .monotone)
                        .foregroundStyle(color.opacity(0.15))
                }
                .chartXAxisLabel("min")
                // Curves end at the right edge instead of where the axis happens to round to.
                .chartXScale(domain: 0...max(1, Double(shown.last?.t ?? 0) / 60))
                .frame(height: 140)
            }
        }
        .padding(14)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: UC.Radius.md, style: .continuous))
    }
}

// MARK: - Export

/// Share menu with the ride as text, TCX or FIT file.
struct ExportMenu: View {
    let ride: Ride

    var body: some View {
        Menu {
            ShareLink(item: shareText(ride)) { Label("Text", systemImage: "text.quote") }
            ShareLink(item: RideFile(ride: ride, format: .tcx), preview: SharePreview(ride.name)) {
                Label("TCX", systemImage: "doc")
            }
            ShareLink(item: RideFile(ride: ride, format: .fit), preview: SharePreview(ride.name)) {
                Label("FIT", systemImage: "doc")
            }
        } label: {
            Image(systemName: "square.and.arrow.up")
        }
    }
}

/// "Auf Strava hochladen" → progress → link to the activity. Hidden until Strava is connected.
struct StravaButton: View {
    let ride: Ride
    /// #FC5200, the orange the Strava brand guidelines name.
    static let orange = Color(red: 0xFC / 255, green: 0x52 / 255, blue: 0)

    var body: some View {
        let strava = Strava.shared
        if strava.isConnected || strava.activityURL(ride.id) != nil {
            VStack(spacing: 6) {
                if let url = strava.activityURL(ride.id) {
                    Link(destination: url) { label(Text(verbatim: "View on Strava"), "checkmark.circle.fill") } // wording fixed by Strava
                } else if strava.uploading.contains(ride.id) {
                    HStack(spacing: 8) { ProgressView().tint(.white); Text("Lädt hoch") }
                        .font(Theme.label(16)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity).padding(.vertical, 16)
                        .background(Self.orange.opacity(0.6), in: Capsule())
                } else {
                    Button { Task { await strava.upload(ride) } } label: {
                        label(Text("Auf Strava hochladen"), "arrow.up.circle.fill")
                    }
                    .buttonStyle(PressScaleStyle())
                }
                if let error = strava.errors[ride.id] {
                    Text(error).font(.caption).foregroundStyle(Theme.dim)
                }
            }
            .task { await strava.verify(ride.id) }
        }
    }

    private func label(_ text: Text, _ icon: String) -> some View {
        Label { text } icon: { Glyph(icon, size: 18) }
            .font(Theme.label(16)).foregroundStyle(.white)
            .frame(maxWidth: .infinity).padding(.vertical, 16)
            .background(Self.orange, in: Capsule())
    }
}
