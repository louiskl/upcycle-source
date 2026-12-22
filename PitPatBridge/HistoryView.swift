// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import SwiftUI
import Charts

/// Past rides: activity calendar and the week on top, then every ride as a card (curve + medals),
/// a detail page per ride.
struct HistoryView: View {
    @ObservedObject var store: ProStore
    @State private var rides: [Ride] = []
    @State private var showPaywall = false
    @State private var path: [Ride] = []
    @AppStorage("weeklyGoal") private var goal = 3

    /// Without Pro only the newest rides are shown; older ones stay saved and reappear.
    private var visibleRides: [Ride] {
        store.isPro ? rides : Array(rides.prefix(ProStore.FreeLimit.historyRides))
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: UC.Space.s4) {
                    SummaryCard(rides: rides, goal: goal)
                    if rides.isEmpty {
                        Text("Noch keine Trainings. Jedes Training ab einer Minute wird hier gespeichert.")
                            .font(UC.body).foregroundStyle(UC.inkMuted).padding(.top, UC.Space.s4)
                    }
                    // Month by month, each a card of compact rows.
                    ForEach(months, id: \.0) { month, list in
                        VStack(alignment: .leading, spacing: UC.Space.s2) {
                            Text(month, format: .dateTime.month(.wide).year()).font(UC.headline).foregroundStyle(UC.ink)
                                .padding(.top, UC.Space.s2)
                            VStack(spacing: 0) {
                                ForEach(Array(list.enumerated()), id: \.element.id) { i, ride in
                                    if i > 0 { Divider().overlay(UC.line).padding(.leading, 68) }
                                    NavigationLink(value: ride) { RideRow(ride: ride) }
                                        .buttonStyle(.plain)
                                        .contextMenu { rideMenu(ride) }
                                }
                            }
                            .padding(.horizontal, UC.Space.s3)
                            .background(UC.surface, in: RoundedRectangle(cornerRadius: UC.Radius.lg, style: .continuous))
                        }
                    }
                    if rides.count > visibleRides.count {
                        Button { showPaywall = true } label: {
                            Label("\(rides.count - visibleRides.count) ältere Trainings mit Pro", glyph: "lock.fill")
                                .font(UC.headline).foregroundStyle(UC.lime)
                                .frame(maxWidth: .infinity).padding(UC.Space.s4)
                                .background(UC.limeSoft, in: RoundedRectangle(cornerRadius: UC.Radius.md, style: .continuous))
                        }
                    }
                }
                .padding(.horizontal, UC.Space.s4)
                .padding(.bottom, UC.Space.s12)
                .frame(maxWidth: 720)
                .frame(maxWidth: .infinity)
            }
            .background(UC.ground)
            .navigationTitle("Verlauf")
            .navigationDestination(for: Ride.self) { RideDetailView(summary: $0, store: store) }
            .refreshable { rides = RideStore.all() }
            .onReceive(NotificationCenter.default.publisher(for: RideCloud.changed)) { _ in rides = RideStore.all() }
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

    private var months: [(Date, [Ride])] {
        let cal = Calendar.current
        let groups = Dictionary(grouping: visibleRides) { cal.dateInterval(of: .month, for: $0.date)!.start }
        return groups.keys.sorted(by: >).map { ($0, groups[$0]!) }
    }

    /// Long press on a ride: share, export or delete.
    @ViewBuilder private func rideMenu(_ ride: Ride) -> some View {
        ShareImageLink(ride: ride) { Label("Bild teilen", systemImage: "photo") }
        ShareLink(item: shareText(ride)) { Label("Text", systemImage: "text.quote") }
        ShareLink(item: RideFile(ride: ride, format: .tcx), preview: SharePreview(ride.name)) { Label("TCX", systemImage: "doc") }
        ShareLink(item: RideFile(ride: ride, format: .fit), preview: SharePreview(ride.name)) { Label("FIT", systemImage: "doc") }
        if Strava.shared.isConnected && Strava.shared.activityURL(ride.id) == nil {
            Button("Auf Strava hochladen", systemImage: "arrow.up.circle") { Task { await Strava.shared.upload(ride) } }
        }
        Button("Löschen", systemImage: "trash", role: .destructive) {
            withAnimation { RideStore.delete(ride.id); rides = RideStore.all() }
            RideCloud.shared.sync()
        }
    }
}

private func shareText(_ ride: Ride) -> String {
    let km = Units.distanceText(ride.distanceKm, digits: 1)
    var text = String(localized: "🚴 \(ride.name): \(ProgramRunner.format(ride.duration)) min, \(km) km, Ø \(ride.avgWatts) W")
        .replacingOccurrences(of: " km,", with: " \(Units.distanceUnit),")   // ponytail: unit swap in the translated text
    if ride.kind == .treadmill { text = text.replacingOccurrences(of: "🚴", with: "🏃") }
    if ride.kind == .rower { text = text.replacingOccurrences(of: "🚴", with: "🚣") }
    if ride.avgHeartRate > 0 { text += String(localized: ", Ø \(ride.avgHeartRate) bpm") }
    return text + " – Upcycle https://getupcycle.de"
}

/// The one header: this week (ring against the weekly goal, ride time big, km and kcal small),
/// a slim activity strip, all-time totals.
private struct SummaryCard: View {
    let rides: [Ride]
    let goal: Int

    var body: some View {
        let week = rides.filter { $0.date >= RideStore.startOfWeek }
        let seconds = week.reduce(0) { $0 + $1.duration }
        let total = rides.reduce(0) { $0 + $1.duration }
        VStack(alignment: .leading, spacing: UC.Space.s4) {
            HStack(spacing: UC.Space.s4) {
                UCProgressRing(progress: Double(week.count) / Double(max(1, goal)), value: "\(week.count)/\(goal)",
                               label: "TRAININGS", size: 76)
                VStack(alignment: .leading, spacing: 0) {
                    Text("Diese Woche").font(UC.caption).foregroundStyle(UC.inkMuted)
                    Text("\(seconds / 3600):\(String(format: "%02d", seconds % 3600 / 60)) h")
                        .font(UC.display(44)).monospacedDigit().foregroundStyle(UC.ink)
                    Text("\(Units.distanceText(week.reduce(0) { $0 + $1.distanceKm }, digits: 1)) \(Units.distanceUnit) · \(Int(week.reduce(0) { $0 + $1.kcal })) kcal")
                        .font(UC.caption.weight(.semibold)).monospacedDigit().foregroundStyle(UC.inkMuted)
                }
                Spacer(minLength: 0)
            }
            UCActivityCalendar(minutes: Ride.minutesPerDay(rides), weeks: 22, cell: 10)
            HStack {
                Text("Gesamt").font(UC.caption).foregroundStyle(UC.inkMuted)
                Spacer()
                Text("\(rides.count) Trainings · \(total / 3600) h · \(Units.distanceText(rides.reduce(0) { $0 + $1.distanceKm }, digits: 0)) \(Units.distanceUnit)")
                    .font(UC.caption.weight(.semibold)).monospacedDigit().foregroundStyle(UC.ink)
            }
        }
        .ucCard(UC.Radius.lg)
    }
}

/// One ride in one line: its curve as a thumbnail, name with the medals it earned and the date,
/// the ride time big on the right with distance and watts under it.
private struct RideRow: View {
    let ride: Ride
    @State private var curve: [Double] = []

    var body: some View {
        HStack(spacing: UC.Space.s3) {
            UCSparkline(values: curve.count > 1 ? curve : [0.3, 0.3])
                .padding(.horizontal, 6).padding(.vertical, 8)
                .frame(width: 56, height: 44)
                .background(UC.surfaceRaised, in: RoundedRectangle(cornerRadius: UC.Radius.sm, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    if ride.kind != .bike { Glyph(ride.kind.icon, size: 16).foregroundStyle(UC.lime) }
                    Text(ride.name).font(.body.weight(.semibold)).foregroundStyle(UC.ink).lineLimit(1)
                    if let medals = ride.badges, !medals.isEmpty {
                        HStack(spacing: -6) {
                            ForEach(medals.prefix(3), id: \.self) { Image("Badges/badge-\($0)").resizable().frame(width: 20, height: 20) }
                        }
                    }
                }
                Text(ride.date, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated).hour().minute())
                    .font(UC.caption).foregroundStyle(UC.inkMuted)
            }
            Spacer(minLength: 0)
            VStack(alignment: .trailing, spacing: 0) {
                Text(ProgramRunner.format(ride.duration)).font(UC.display(24, .bold)).monospacedDigit().foregroundStyle(UC.ink)
                Text("\(Units.distanceText(ride.distanceKm, digits: 1)) \(Units.distanceUnit) · \(ride.avgWatts) W")
                    .font(UC.caption).monospacedDigit().foregroundStyle(UC.inkMuted)
            }
        }
        .padding(.vertical, UC.Space.s3)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .task {
            // The index has no samples: load this ride's curve when its row appears.
            let id = ride.id
            curve = await Task.detached(priority: .utility) {
                guard let full = RideStore.load(id), !full.samples.isEmpty else { return [Double]() }
                let w = RideDetailView.downsample(full.samples, to: 24).map { Double($0.watts) }
                let top = max(1, w.max() ?? 1)
                return w.map { $0 / top }
            }.value
        }
    }
}

// MARK: - Detail

struct RideDetailView: View {
    let summary: Ride
    @ObservedObject var store: ProStore
    @State private var ride: Ride?
    @State private var others: [Ride] = []
    @State private var showPaywall = false

    var body: some View {
        ScrollView {
            VStack(spacing: UC.Space.s4) {
                hero
                if let ride, !ride.samples.isEmpty {
                    InsightCard(insights: RideInsights.make(ride, earlier: others), locked: !store.isPro) { showPaywall = true }
                    CurveCard(samples: Self.downsample(ride.samples), hasHeart: summary.avgHeartRate > 0,
                              similar: RideInsights.similar(to: summary, in: others), kind: summary.kind, locked: !store.isPro) { showPaywall = true }
                    let zones = Ride.zoneSeconds(ride.samples)
                    if zones.reduce(0, +) > 60 { ZoneStrip(seconds: zones) }
                    SplitBars(splits: Ride.splits(ride.samples, unitKm: Units.imperial ? Units.kmPerMile : 1))
                }
                StravaButton(ride: summary)
            }
            .padding(UC.Space.s4)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .background(UC.ground.ignoresSafeArea())
        .navigationTitle(summary.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ExportMenu(ride: summary) }
        .fullScreenCover(isPresented: $showPaywall) { PaywallView(store: store, reason: .insights) }
        .onAppear { ride = RideStore.load(summary.id) }
        .task { others = await Task.detached(priority: .userInitiated) { RideStore.all() }.value }
    }

    /// One big number (ride time), three medium ones, then the averages as small chips.
    private var hero: some View {
        VStack(alignment: .leading, spacing: UC.Space.s4) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(summary.date, format: .dateTime.weekday(.wide).day().month(.wide).hour().minute())
                        .font(UC.caption).foregroundStyle(UC.inkMuted)
                    Text(ProgramRunner.format(summary.duration)).font(UC.display(64)).monospacedDigit().foregroundStyle(UC.ink)
                }
                Spacer()
                if let medals = summary.badges, !medals.isEmpty {
                    HStack(spacing: -12) {
                        ForEach(medals.prefix(3), id: \.self) { Image("Badges/badge-\($0)").resizable().frame(width: 48, height: 48) }
                    }
                }
            }
            HStack(alignment: .top) {
                medium(Units.distanceText(summary.distanceKm, digits: 1), LocalizedStringKey(Units.distanceUnit))
                medium("\(summary.avgWatts)", "Ø W")
                medium(summary.avgHeartRate > 0 ? "\(summary.avgHeartRate)" : "–", "Ø bpm")
                medium("\(Int(summary.kcal))", "kcal")
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 8)], spacing: 8) {
                chip("Max W", "\(summary.maxWatts)")
                if summary.maxHeartRate > 0 { chip("Max bpm", "\(summary.maxHeartRate)") }
                chip(LocalizedStringKey("Ø \(Units.speedUnit)"), Units.speedText(summary.avgSpeed))
                chip(LocalizedStringKey("Ø \(summary.kind.cadenceUnit)"), "\(summary.avgCadence)")
                switch summary.kind {
                case .treadmill: chip(LocalizedStringKey("Ø \(Units.paceUnit)"), Units.paceText(summary.avgSpeed))
                case .rower: chip("Ø /500 m", MachineMath.splitText(speedKmh: summary.avgSpeed))
                default: chip("Ø Stufe", LevelScale.shown(summary.avgResistance).formatted(.number.precision(.fractionLength(1))))
                }
            }
        }
        .ucCard(UC.Radius.lg)
    }

    private func medium(_ v: String, _ label: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(v).font(UC.metricM).monospacedDigit().foregroundStyle(UC.ink).lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(UC.caption).foregroundStyle(UC.inkMuted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func chip(_ label: LocalizedStringKey, _ v: String) -> some View {
        HStack(spacing: 6) {
            Text(label).font(.caption2).foregroundStyle(UC.inkMuted).lineLimit(1)
            Spacer(minLength: 0)
            Text(v).font(UC.display(16, .bold)).monospacedDigit().foregroundStyle(UC.ink)
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(UC.surfaceRaised, in: RoundedRectangle(cornerRadius: UC.Radius.sm, style: .continuous))
    }

    /// Long rides have thousands of samples; ~300 points look the same and draw fast.
    static func downsample(_ samples: [Ride.Sample], to count: Int = 300) -> [Ride.Sample] {
        let stride = max(1, samples.count / count)
        return samples.enumerated().compactMap { $0.offset % stride == 0 ? $0.element : nil }
    }
}

extension Ride.Sample {
    var speedInt: Int { Int(Units.speed(speed).rounded()) }
}

/// One chart, one metric at a time (chips switch it). Touch the curve: every value at that minute.
private struct CurveCard: View {
    enum Metric: CaseIterable, Identifiable {
        case heart, watts, speed, cadence, resistance
        var id: Self { self }
        var title: LocalizedStringKey {
            switch self { case .heart: "Puls"; case .watts: "Leistung"; case .speed: "Tempo"; case .cadence: "Kadenz"; case .resistance: "Widerstand" }
        }
        var unit: String {
            switch self { case .heart: "bpm"; case .watts: "W"; case .speed: Units.speedUnit; case .cadence: "rpm"; case .resistance: String(localized: "Stufe") }
        }
        var color: Color {
            switch self { case .heart: UC.Metric.heart; case .watts: UC.lime; case .speed: UC.Metric.speed; case .cadence: UC.Metric.cadence; case .resistance: UC.Metric.resistance }
        }
        var key: KeyPath<Ride.Sample, Int> {
            switch self { case .heart: \.heartRate; case .watts: \.watts; case .speed: \.speedInt; case .cadence: \.cadence; case .resistance: \.shownResistance }
        }
    }

    let samples: [Ride.Sample]
    let hasHeart: Bool
    /// Similar earlier rides (summaries) for "vs. usual"; Pro, blurred without.
    let similar: [Ride]
    var kind: Equipment = .bike
    let locked: Bool
    let unlock: () -> Void
    @State private var metric = Metric.watts
    @State private var selected: Double?
    /// Cadence is rpm on a bike, steps or strokes per minute on the rest.
    var unit: String { metric == .cadence ? kind.cadenceUnit : metric.unit }

    var body: some View {
        // A treadmill has no resistance.
        let metrics = Metric.allCases.filter { ($0 != .heart || hasHeart) && ($0 != .resistance || kind != .treadmill) }
        let shown = metric == .heart ? samples.filter { $0.heartRate > 0 } : samples
        let values = shown.map { $0[keyPath: metric.key] }
        let avg = values.isEmpty ? 0 : values.reduce(0, +) / values.count
        let end = max(1, Double(samples.last?.t ?? 0) / 60)
        let hit = selected.flatMap { m in samples.min { abs(Double($0.t) / 60 - m) < abs(Double($1.t) / 60 - m) } }
        VStack(alignment: .leading, spacing: UC.Space.s3) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(metrics) { m in
                        Text(m.title).font(.subheadline.weight(.semibold))
                            .foregroundStyle(m == metric ? Color.black : UC.inkMuted)
                            .padding(.horizontal, 12).padding(.vertical, 7)
                            .background(m == metric ? m.color : UC.surfaceRaised, in: Capsule())
                            .onTapGesture { withAnimation(.snappy) { metric = m } }
                    }
                }
            }
            // Header: the average and peak – or, while touching, every value at that minute.
            Group {
                if let hit {
                    HStack(spacing: 10) {
                        Text(Duration.seconds(hit.t).formatted(.time(pattern: .minuteSecond))).foregroundStyle(UC.ink)
                        ForEach(metrics) { m in
                            Text(verbatim: "\(hit[keyPath: m.key]) \(m.unit)").foregroundStyle(m.color)
                        }
                    }
                    .font(UC.display(17, .bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("\(avg)").font(UC.display(32)).monospacedDigit().foregroundStyle(UC.ink)
                        Text(verbatim: "Ø \(unit)").font(UC.caption).foregroundStyle(UC.inkMuted)
                        Spacer()
                        if let top = values.max() {
                            Text(verbatim: "max \(top) \(unit)").font(UC.caption).foregroundStyle(UC.inkMuted)
                        }
                    }
                }
            }
            .frame(height: 38, alignment: .bottomLeading)
            Chart {
                ForEach(shown, id: \.t) { s in
                    AreaMark(x: .value("Minute", Double(s.t) / 60), y: .value("y", s[keyPath: metric.key]))
                        .interpolationMethod(metric == .resistance ? .stepEnd : .monotone)
                        .foregroundStyle(LinearGradient(colors: [metric.color.opacity(0.35), metric.color.opacity(0)], startPoint: .top, endPoint: .bottom))
                    LineMark(x: .value("Minute", Double(s.t) / 60), y: .value("y", s[keyPath: metric.key]))
                        .interpolationMethod(metric == .resistance ? .stepEnd : .monotone)
                        .foregroundStyle(metric.color)
                        .lineStyle(StrokeStyle(lineWidth: 2))
                }
                RuleMark(y: .value("Ø", avg)).foregroundStyle(UC.inkMuted.opacity(0.6)).lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                if let hit {
                    RuleMark(x: .value("Minute", Double(hit.t) / 60)).foregroundStyle(UC.ink.opacity(0.5))
                    PointMark(x: .value("Minute", Double(hit.t) / 60), y: .value("y", hit[keyPath: metric.key]))
                        .foregroundStyle(metric.color).symbolSize(70)
                }
            }
            .chartXScale(domain: 0...end)
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 5)) { v in
                    AxisGridLine().foregroundStyle(UC.line)
                    AxisValueLabel { if let m = v.as(Double.self) { Text("\(Int(m)) min") } }.foregroundStyle(UC.inkMuted)
                }
            }
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) {
                    AxisGridLine().foregroundStyle(UC.line)
                    AxisValueLabel().foregroundStyle(UC.inkMuted)
                }
            }
            // Apple's selection gesture: works inside the scroll view (a plain drag would block scrolling).
            .chartXSelection(value: $selected)
            .frame(height: 170)
            .animation(.snappy, value: metric)
            tips(values: values, avg: avg)
        }
        .ucCard(UC.Radius.lg)
        .sensoryFeedback(.selection, trigger: hit?.t)
        .onAppear { if hasHeart { metric = .heart } }
    }
}

extension CurveCard {
    /// Under the chart: lowest value and how this ride compares with similar ones (Pro).
    @ViewBuilder func tips(values: [Int], avg: Int) -> some View {
        let usual: Double? = similar.isEmpty ? nil : {
            let v: [Double] = similar.compactMap { r in
                switch metric {
                case .watts: Double(r.avgWatts)
                case .heart: r.avgHeartRate > 0 ? Double(r.avgHeartRate) : nil
                case .cadence: Double(r.avgCadence)
                case .speed: Units.speed(r.avgSpeed)
                case .resistance: LevelScale.shown(r.avgResistance)
                }
            }
            return v.isEmpty ? nil : v.reduce(0, +) / Double(v.count)
        }()
        HStack(spacing: UC.Space.s3) {
            if let low = values.filter({ $0 > 0 }).min() {
                Text(verbatim: "min \(low) \(unit)").font(UC.caption).foregroundStyle(UC.inkMuted)
            }
            Spacer(minLength: 0)
            if let usual, usual > 0 {
                let pct = Int(((Double(avg) - usual) / usual * 100).rounded())
                Group {
                    if pct >= 2 { Text("▲ \(pct) % über ähnlichen Trainings") }
                    else if pct <= -2 { Text("▼ \(-pct) % unter ähnlichen Trainings") }
                    else { Text("wie bei ähnlichen Trainings") }
                }
                .font(UC.caption.weight(.semibold)).foregroundStyle(pct >= 2 && [.watts, .speed, .cadence].contains(metric) ? metric.color : UC.inkMuted)   // a higher pulse isn't "better"
                .blur(radius: locked ? 5 : 0)
                .overlay { if locked { ProChip() } }
                .onTapGesture { if locked { unlock() } }
            } else {
                Text("Noch keine ähnlichen Trainings").font(UC.caption).foregroundStyle(UC.inkFaint)
            }
        }
        .lineLimit(1).minimumScaleFactor(0.8)
    }
}

/// Time in heart-rate zones as one bar, with the minutes per zone under it.
private struct ZoneStrip: View {
    let seconds: [Int]

    var body: some View {
        let total = max(1, seconds.reduce(0, +))
        VStack(alignment: .leading, spacing: UC.Space.s3) {
            Text("Puls-Zonen").font(UC.headline).foregroundStyle(UC.ink)
            GeometryReader { geo in
                HStack(spacing: 2) {
                    ForEach(0..<5, id: \.self) { z in
                        UC.zones[z + 1].frame(width: max(0, (geo.size.width - 8) * Double(seconds[z]) / Double(total)))
                    }
                }
            }
            .frame(height: 12).clipShape(Capsule())
            HStack {
                ForEach(0..<5, id: \.self) { z in
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Z\(z + 1)").font(.caption2.weight(.bold)).foregroundStyle(UC.zones[z + 1])
                        Text("\(seconds[z] / 60) min").font(UC.display(15, .bold)).monospacedDigit()
                            .foregroundStyle(seconds[z] > 0 ? UC.ink : UC.inkFaint)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .ucCard(UC.Radius.lg)
        .accessibilityElement(children: .combine)
    }
}

/// Splits like Apple Fitness, as bars: the longer, the faster. Fastest in lime; long rides fold after 8.
private struct SplitBars: View {
    let splits: [Ride.Split]
    @State private var all = false

    var body: some View {
        if splits.count > 1 {
            let fastest = splits.map(\.seconds).min() ?? 1
            let slowest = splits.map(\.seconds).max() ?? 1
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text("Zwischenzeiten").font(UC.headline).foregroundStyle(UC.ink)
                    Spacer()
                    Text(verbatim: "\(Units.distanceUnit) · Ø W").font(UC.caption).foregroundStyle(UC.inkMuted)
                }
                .padding(.bottom, 4)
                ForEach(all ? splits : Array(splits.prefix(8))) { s in
                    HStack(spacing: 10) {
                        Text("\(s.id)").font(UC.display(15, .bold)).foregroundStyle(UC.inkMuted).frame(width: 22, alignment: .leading)
                        GeometryReader { geo in
                            // 40 % for the slowest, full width for the fastest.
                            let share = slowest == fastest ? 1 : 0.4 + 0.6 * Double(slowest - s.seconds) / Double(slowest - fastest)
                            Capsule().fill(s.seconds == fastest ? UC.lime : UC.surfaceRaised)
                                .frame(width: geo.size.width * share)
                                .overlay(alignment: .leading) {
                                    Text(Duration.seconds(s.seconds).formatted(.time(pattern: .minuteSecond)))
                                        .font(UC.display(15, .bold)).monospacedDigit()
                                        .foregroundStyle(s.seconds == fastest ? Color.black : UC.ink).padding(.leading, 10)
                                }
                        }
                        .frame(height: 24)
                        Text("\(s.avgWatts)").font(UC.display(15, .bold)).monospacedDigit().foregroundStyle(UC.inkMuted)
                            .frame(width: 36, alignment: .trailing)
                    }
                }
                if splits.count > 8 {
                    Button(all ? "Weniger" : "Alle \(splits.count) anzeigen") { withAnimation(.snappy) { all.toggle() } }
                        .font(.subheadline.weight(.semibold)).foregroundStyle(UC.lime).padding(.top, 4)
                }
            }
            .ucCard(UC.Radius.lg)
        }
    }
}

// MARK: - Export

/// Share menu with the ride as picture, text, TCX or FIT file.
struct ExportMenu: View {
    let ride: Ride

    var body: some View {
        Menu {
            ShareImageLink(ride: ride) { Label("Bild teilen", systemImage: "photo") }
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
