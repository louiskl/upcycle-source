// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import SwiftUI
import WidgetKit

/// Watch face complication: a one-tap shortcut into the watch app. Static on purpose - live
/// ride data is already on screen while riding, since the workout keeps the app in front.
struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> SimpleEntry { SimpleEntry(date: .now) }
    func getSnapshot(in context: Context, completion: @escaping (SimpleEntry) -> Void) {
        completion(SimpleEntry(date: .now))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<SimpleEntry>) -> Void) {
        completion(Timeline(entries: [SimpleEntry(date: .now)], policy: .never))
    }
}

struct SimpleEntry: TimelineEntry {
    let date: Date
}

struct ComplicationView: View {
    @Environment(\.widgetFamily) private var family
    private let accent = Color(red: 0.72, green: 1.0, blue: 0.20)

    var body: some View {
        switch family {
        case .accessoryRectangular:
            HStack(spacing: 6) {
                Image(systemName: "figure.indoor.cycle").font(.title3.bold()).foregroundStyle(accent)
                VStack(alignment: .leading, spacing: 0) {
                    Text("Upcycle").font(.headline)
                    Text("Indoor-Rad").font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
            }
        case .accessoryInline:
            Label("Upcycle", systemImage: "figure.indoor.cycle")
        case .accessoryCorner:
            Image(systemName: "figure.indoor.cycle").font(.title3.bold()).foregroundStyle(accent)
                .widgetLabel("Upcycle")
        default:
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "figure.indoor.cycle").font(.title3.bold()).foregroundStyle(accent)
            }
        }
    }
}

@main
struct PitPatComplication: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "PitPatComplication", provider: Provider()) { _ in
            ComplicationView()
                .containerBackground(.clear, for: .widget)
        }
        .configurationDisplayName("Upcycle")
        .description("Startet Upcycle auf der Watch.")
        .supportedFamilies([.accessoryCircular, .accessoryCorner, .accessoryRectangular, .accessoryInline])
    }
}
