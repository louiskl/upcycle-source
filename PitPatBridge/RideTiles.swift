// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import SwiftUI

/// The four value tiles under the power ring. Pro riders pick what they see (long press a tile,
/// or Settings → Fahrt-Bildschirm). Stored as a comma list in `RideTile.key`.
enum RideTile: String, CaseIterable, Identifiable {
    case cadence, speed, distance, kcal, resistance, avgWatts, maxWatts, avgSpeed, pace, incline, split, strokes
    var id: Self { self }

    static let key = "rideTiles"
    static let standard: [RideTile] = [.cadence, .speed, .distance, .kcal]
    static let count = 4

    /// Treadmills and rowers keep their own four tiles (same keys as Android).
    static func key(_ kind: Equipment) -> String {
        switch kind {
        case .treadmill: "rideTiles.treadmill"
        case .rower: "rideTiles.rower"
        default: key
        }
    }

    static func standard(_ kind: Equipment) -> [RideTile] {
        switch kind {
        case .treadmill: [.distance, .kcal, .cadence, .avgSpeed]
        case .rower: [.split, .cadence, .distance, .kcal]
        default: standard
        }
    }

    /// What a machine can show at all.
    static func choices(_ kind: Equipment) -> [RideTile] {
        switch kind {
        case .bike: [.cadence, .speed, .distance, .kcal, .resistance, .avgWatts, .maxWatts, .avgSpeed]
        case .treadmill: [.speed, .pace, .incline, .distance, .kcal, .cadence, .avgWatts, .avgSpeed]
        case .rower: [.split, .cadence, .strokes, .distance, .kcal, .resistance, .avgWatts, .maxWatts]
        case .elliptical: [.cadence, .speed, .distance, .kcal, .resistance, .incline, .avgWatts, .maxWatts]
        }
    }

    /// Saved choice, always exactly four tiles (unknown or missing ones fall back to the standard set).
    static func parse(_ stored: String, kind: Equipment = .bike) -> [RideTile] {
        let std = standard(kind)
        var tiles = stored.split(separator: ",").compactMap { RideTile(rawValue: String($0)) }
        tiles = Array(tiles.prefix(count))
        for (i, t) in std.enumerated() where tiles.count <= i { tiles.append(t) }
        return tiles
    }

    static func store(_ tiles: [RideTile]) -> String { tiles.map(\.rawValue).joined(separator: ",") }

    /// Label on the tile (the unit, upper-cased in the ride screen).
    func unit(_ kind: Equipment) -> LocalizedStringKey {
        self == .cadence ? LocalizedStringKey(kind.cadenceUnit) : unit
    }

    var unit: LocalizedStringKey {
        switch self {
        case .cadence: "rpm"
        case .speed: LocalizedStringKey(Units.speedUnit)
        case .distance: LocalizedStringKey(Units.distanceUnit)
        case .kcal: "kcal"
        case .resistance: "Stufe"
        case .avgWatts: "Ø W"
        case .maxWatts: "Max W"
        case .avgSpeed: LocalizedStringKey("Ø \(Units.speedUnit)")
        case .pace: LocalizedStringKey(Units.paceUnit)
        case .incline: "%"
        case .split: "/500 m"
        case .strokes: "Züge"
        }
    }

    func title(_ kind: Equipment) -> LocalizedStringKey {
        guard self == .cadence else { return title }
        switch kind {
        case .bike: return "Trittfrequenz"
        case .rower: return "Schlagzahl"
        default: return "Schrittfrequenz"
        }
    }

    /// Name in pickers.
    var title: LocalizedStringKey {
        switch self {
        case .cadence: "Trittfrequenz"
        case .speed: "Tempo"
        case .distance: "Strecke"
        case .kcal: "Kalorien"
        case .resistance: "Widerstand"
        case .avgWatts: "Ø Leistung"
        case .maxWatts: "Max. Leistung"
        case .avgSpeed: "Ø Tempo"
        case .pace: "Pace"
        case .incline: "Steigung"
        case .split: "Zeit pro 500 m"
        case .strokes: "Züge"
        }
    }
}

/// Settings → Fahrt-Bildschirm: the four tiles with a picker each, as a small preview.
struct RideScreenSettingsView: View {
    @ObservedObject var store: ProStore
    /// The machine whose tiles are edited (each kind keeps its own four).
    let kind: Equipment
    @AppStorage private var stored: String
    @State private var showPaywall = false

    init(store: ProStore, kind: Equipment = .bike) {
        self.store = store
        self.kind = kind
        _stored = AppStorage(wrappedValue: RideTile.store(RideTile.standard(kind)), RideTile.key(kind))
    }

    var body: some View {
        let tiles = RideTile.parse(stored, kind: kind)
        Form {
            Section {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    ForEach(0..<RideTile.count, id: \.self) { i in
                        Menu {
                            Picker(selection: binding(i, tiles)) {
                                ForEach(RideTile.choices(kind)) { Text($0.title(kind)).tag($0) }
                            } label: { EmptyView() }
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(tiles[i].unit(kind)).textCase(.uppercase).font(Theme.label(12)).foregroundStyle(UC.inkMuted)
                                Text(tiles[i].title(kind)).font(UC.display(22, .bold)).foregroundStyle(UC.ink)
                                    .lineLimit(1).minimumScaleFactor(0.6)
                            }
                            .frame(maxWidth: .infinity, minHeight: 64, alignment: .leading)
                            .padding(12)
                            .background(UC.surfaceRaised, in: RoundedRectangle(cornerRadius: UC.Radius.md, style: .continuous))
                        }
                        .disabled(!store.isPro)
                    }
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
                .onTapGesture { if !store.isPro { showPaywall = true } }
            } header: {
                HStack { Text("Kacheln unter dem Ring"); Spacer(); if !store.isPro { ProChip() } }
            } footer: {
                Text("Tipp: Im Training eine Kachel lang drücken, um sie zu tauschen.")
            }
            if stored != RideTile.store(RideTile.standard(kind)) {
                Button("Zurücksetzen") { stored = RideTile.store(RideTile.standard(kind)) }
            }
        }
        .navigationTitle("Trainings-Bildschirm")
        .fullScreenCover(isPresented: $showPaywall) { PaywallView(store: store, reason: .general) }
        .sensoryFeedback(.selection, trigger: stored)
    }

    private func binding(_ i: Int, _ tiles: [RideTile]) -> Binding<RideTile> {
        Binding(get: { tiles[i] }, set: { var t = tiles; t[i] = $0; stored = RideTile.store(t) })
    }
}
