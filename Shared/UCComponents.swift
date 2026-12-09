// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.
//
// Upcycle components (design system: Button, MetricTile, ProgressRing, Banner, ZoneBar, ActivityCalendar,
// RideCard, Medal). iOS 17+, iPadOS 17+, watchOS 10+ (ActivityCalendar/RideCard sized for iPhone/iPad).

import SwiftUI

// MARK: - Button

/// The one lime action per screen (START, "Unlock Pro").
struct UCPrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 17, weight: .bold))
            .foregroundStyle(UC.onLime)
            .padding(.horizontal, 26).frame(minHeight: 52)
            .background(configuration.isPressed ? UC.limeDeep : UC.lime, in: Capsule())
            .shadow(color: UC.lime.opacity(0.35), radius: 20)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.snappy(duration: 0.15), value: configuration.isPressed)
    }
}

/// Quiet actions: Share, Programs, Settings.
struct UCSecondaryButtonStyle: ButtonStyle {
    var tint: Color = UC.ink
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(tint)
            .padding(.horizontal, 22).frame(minHeight: 48)
            .background(UC.surface.opacity(configuration.isPressed ? 0.6 : 1), in: Capsule())
            .overlay(Capsule().strokeBorder(tint == UC.ink ? UC.line : tint))
    }
}

// MARK: - MetricTile

struct UCMetricTile: View {
    let icon: String
    let label: LocalizedStringKey
    let value: String
    var unit: String = ""
    let color: Color
    var estimated = false

    var body: some View {
        VStack(alignment: .leading, spacing: UC.Space.s2) {
            HStack(spacing: UC.Space.s2) {
                UCIcon(name: icon, size: 18).foregroundStyle(color)
                Text(label).ucLabel(color)
            }
            HStack(alignment: .firstTextBaseline, spacing: UC.Space.s1) {
                Text((estimated ? "≈ " : "") + value).font(UC.metricL).monospacedDigit()
                    .foregroundStyle(UC.ink).contentTransition(.numericText()).lineLimit(1).minimumScaleFactor(0.6)
                if !unit.isEmpty { Text(unit).font(.system(size: 15, weight: .medium)).foregroundStyle(UC.inkMuted) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .ucCard()
        .accessibilityElement(children: .combine)
    }
}

// MARK: - ProgressRing

/// Weekly goal / challenge ring. At most one per screen (it is the lime focus).
struct UCProgressRing: View {
    let progress: Double          // 0...1
    let value: String             // "3/4"
    let label: LocalizedStringKey // "TRAININGS"
    var size: CGFloat = 168

    var body: some View {
        let line = size * 0.095
        ZStack {
            Circle().stroke(UC.surfaceRaised, lineWidth: line)
            Circle().trim(from: 0, to: max(0.001, min(progress, 1)))
                .stroke(LinearGradient(colors: [UC.lime, UC.limeDeep], startPoint: .topLeading, endPoint: .bottomTrailing),
                        style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .shadow(color: UC.lime.opacity(progress >= 1 ? 0.6 : 0.3), radius: progress >= 1 ? 16 : 8)
            VStack(spacing: 2) {
                Text(value).font(UC.display(size * 0.27)).monospacedDigit().foregroundStyle(UC.ink)
                Text(label).ucLabel(UC.lime).lineLimit(1).minimumScaleFactor(0.5).frame(maxWidth: size * 0.66)
            }
        }
        .frame(width: size, height: size)
        .animation(.smooth(duration: 0.6), value: progress)
    }
}

// MARK: - Banner (milestones, splits, ghost)

struct UCBannerItem: Equatable, Identifiable {
    let id = UUID()
    var icon: String? = nil        // own icon on lime-soft…
    var badge: String? = nil       // …or a number ("3" for km 3)
    var badgeColor: Color = UC.Metric.time
    let title: String
    var subtitle: String = ""
    var trailing: String = ""
    var seconds = 2.5              // how long it stays
}

struct UCBanner: View {
    let item: UCBannerItem
    var body: some View {
        HStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous).fill(item.icon != nil ? UC.limeSoft : UC.surface)
                if let icon = item.icon { UCIcon(name: icon).foregroundStyle(UC.lime) }
                if let badge = item.badge { Text(badge).font(UC.display(22)).foregroundStyle(item.badgeColor) }
            }
            .frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).font(UC.headline).foregroundStyle(UC.ink)
                if !item.subtitle.isEmpty { Text(item.subtitle).font(UC.caption).foregroundStyle(UC.inkMuted) }
            }
            Spacer(minLength: 0)
            if !item.trailing.isEmpty {
                Text(item.trailing).font(UC.display(17, .semibold)).monospacedDigit().foregroundStyle(UC.inkMuted)
                    .multilineTextAlignment(.trailing)
            }
        }
        .padding(12).padding(.trailing, 6)
        .background(UC.surfaceRaised, in: RoundedRectangle(cornerRadius: UC.Radius.lg, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: UC.Radius.lg, style: .continuous).strokeBorder(UC.line))
        .shadow(color: .black.opacity(0.65), radius: 30, y: 20)
        .accessibilityElement(children: .combine)
    }
}

extension View {
    /// Slides `item` in from the top for 2.5 s, then out. Never covers the metrics: attach to the
    /// header area, not the whole ride screen. Haptic tap on show (iPhone; Watch plays its own).
    func ucBanner(_ item: Binding<UCBannerItem?>) -> some View {
        overlay(alignment: .top) {
            if let value = item.wrappedValue {
                UCBanner(item: value)
                    .fixedSize(horizontal: false, vertical: true)   // may grow taller than the view it's attached to
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .task(id: value.id) {
                        try? await Task.sleep(for: .seconds(value.seconds))
                        withAnimation(.smooth) { item.wrappedValue = nil }
                    }
            }
        }
        .animation(.spring(duration: 0.45, bounce: 0.2), value: item.wrappedValue)
        .sensoryFeedback(.impact(weight: .light), trigger: item.wrappedValue?.id)
    }
}

// MARK: - ZoneBar

struct UCZoneBar: View {
    /// Seconds in zones 1...5.
    let seconds: [Int]

    var body: some View {
        let total = max(1, seconds.reduce(0, +))
        VStack(alignment: .leading, spacing: UC.Space.s3) {
            Text("Puls-Zonen").ucLabel()
            GeometryReader { geo in
                HStack(spacing: 2) {
                    ForEach(0..<5, id: \.self) { z in
                        UC.zones[z + 1].frame(width: max(0, (geo.size.width - 8) * Double(seconds[z]) / Double(total)))
                    }
                }
            }
            .frame(height: 14).clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            ForEach(0..<5, id: \.self) { z in
                HStack(spacing: 10) {
                    Text("Z\(z + 1)").ucLabel(UC.zones[z + 1]).frame(width: 30, alignment: .leading)
                    ProgressView(value: Double(seconds[z]), total: Double(total)).tint(UC.zones[z + 1])
                    Text(Duration.seconds(seconds[z]).formatted(.time(pattern: .minuteSecond)))
                        .font(UC.display(17, .bold)).monospacedDigit().frame(width: 56, alignment: .trailing)
                    Text("\(Int((Double(seconds[z]) / Double(total) * 100).rounded())) %")
                        .font(UC.display(15, .semibold)).foregroundStyle(UC.inkMuted).frame(width: 42, alignment: .trailing)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }
}

// MARK: - ActivityCalendar (GitHub-style)

struct UCActivityCalendar: View {
    /// Minutes ridden per day (start of day → minutes).
    let minutes: [Date: Int]
    var weeks = 20
    var cell: CGFloat = 18
    var onSelect: (Date) -> Void = { _ in }

    private func level(_ m: Int) -> Color {
        switch m {
        case 0: UC.surfaceRaised   // on a `surface` card: empty days still visible
        case ..<20: UC.lime.opacity(0.2)
        case ..<40: UC.lime.opacity(0.4)
        case ..<60: UC.lime.opacity(0.67)
        default: UC.lime
        }
    }

    var body: some View {
        let cal = Calendar.current
        let today = cal.startOfDay(for: .now)
        let weekStart = cal.dateInterval(of: .weekOfYear, for: today)!.start
        let first = cal.date(byAdding: .weekOfYear, value: -(weeks - 1), to: weekStart)!
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                ForEach(0..<weeks, id: \.self) { w in
                    VStack(spacing: 4) {
                        ForEach(0..<7, id: \.self) { d in
                            let day = cal.date(byAdding: .day, value: w * 7 + d, to: first)!
                            RoundedRectangle(cornerRadius: cell * 0.28, style: .continuous)
                                .fill(day > today ? .clear : level(minutes[day] ?? 0))
                                .overlay { if day == today { RoundedRectangle(cornerRadius: cell * 0.28).strokeBorder(UC.ink) } }
                                .frame(width: cell, height: cell)
                                .onTapGesture { if day <= today { onSelect(day) } }
                        }
                    }
                }
            }
        }
        .defaultScrollAnchor(.trailing)
    }
}

// MARK: - RideCard

struct UCRideCard: View {
    struct Value: Identifiable { let id = UUID(); let label: LocalizedStringKey; let value: String; let color: Color }
    let title: String
    let date: Date
    let values: [Value]
    let curve: [Double]          // normalised 0...1 power curve
    var medals: [String] = []    // badge ids earned in this ride

    var body: some View {
        VStack(alignment: .leading, spacing: UC.Space.s4) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(UC.headline).foregroundStyle(UC.ink)
                    Text(date, format: .dateTime.weekday(.abbreviated).day().month().hour().minute())
                        .font(UC.caption).foregroundStyle(UC.inkMuted)
                }
                Spacer()
                HStack(spacing: -10) {
                    ForEach(medals.prefix(3), id: \.self) { Image("Badges/badge-\($0)").resizable().frame(width: 44, height: 44) }
                    if medals.count > 3 { Text("+\(medals.count - 3)").font(UC.caption).foregroundStyle(UC.inkMuted).padding(.leading, 14) }
                }
            }
            HStack(spacing: UC.Space.s6) {
                ForEach(values) { v in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(v.label).ucLabel(v.color)
                        Text(v.value).font(UC.metricM).monospacedDigit().foregroundStyle(UC.ink).lineLimit(1).minimumScaleFactor(0.7)
                    }
                }
            }
            UCSparkline(values: curve).frame(height: 56)
        }
        .ucCard(UC.Radius.lg, padding: UC.Space.s6)
    }
}

struct UCSparkline: View {
    let values: [Double]
    var color: Color = UC.lime
    var body: some View {
        GeometryReader { geo in
            let pts = values.enumerated().map { i, v in
                CGPoint(x: geo.size.width * Double(i) / Double(max(1, values.count - 1)), y: geo.size.height * (1 - v))
            }
            Path { p in p.addLines(pts); p.addLine(to: CGPoint(x: geo.size.width, y: geo.size.height)); p.addLine(to: CGPoint(x: 0, y: geo.size.height)) }
                .fill(LinearGradient(colors: [color.opacity(0.35), color.opacity(0)], startPoint: .top, endPoint: .bottom))
            Path { p in p.addLines(pts) }.stroke(color, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Medal

struct UCMedalView: View {
    let id: String               // badge id, e.g. "km-1000"
    let name: LocalizedStringKey
    var detail: String = ""      // date, or "372 / 1000 km" when locked
    var progress: Double? = nil  // nil = unlocked
    var tier: Color = UC.Medal.gold
    var size: CGFloat = 120

    var body: some View {
        VStack(spacing: 6) {
            Image("Badges/badge-\(id)").resizable().frame(width: size, height: size)
                .saturation(progress == nil ? 1 : 0).brightness(progress == nil ? 0 : -0.35).opacity(progress == nil ? 1 : 0.55)
            Text(name).font(.system(size: 14, weight: .semibold)).foregroundStyle(progress == nil ? UC.ink : UC.inkMuted)
                .multilineTextAlignment(.center)
            if let progress {
                ProgressView(value: progress).tint(tier).frame(width: size * 0.8)
            }
            if !detail.isEmpty { Text(detail).font(UC.caption).monospacedDigit().foregroundStyle(UC.inkMuted) }
        }
        .frame(width: size)
        .accessibilityElement(children: .combine)
    }
}
