// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import SwiftUI

/// "Deine Auswertung" on the ride detail: the strongest finding as a headline, the rest as short lines.
/// Without Pro it's there but blurred – the rider sees that their ride was analysed, not what it says.
struct InsightCard: View {
    let insights: [Insight]
    let locked: Bool
    let unlock: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: UC.Space.s3) {
            HStack(spacing: 6) {
                Glyph("sparkles", size: 16).foregroundStyle(UC.lime)
                Text("Deine Auswertung").font(UC.caption.weight(.semibold)).foregroundStyle(UC.lime)
                Spacer()
                if locked { ProChip() }
            }
            VStack(alignment: .leading, spacing: UC.Space.s3) {
                if let first = insights.first {
                    Text(Self.text(first)).font(UC.headline).foregroundStyle(UC.ink)
                    ForEach(Array(insights.dropFirst().prefix(3).enumerated()), id: \.offset) { _, i in
                        HStack(alignment: .firstTextBaseline, spacing: 8) {
                            Circle().fill(Self.positive(i) ? UC.lime : UC.inkMuted).frame(width: 6, height: 6).offset(y: -2)
                            Text(Self.text(i)).font(.subheadline).foregroundStyle(UC.inkMuted)
                        }
                    }
                } else {
                    Text("Solides Training. Trainier noch ein paar Mal – dann vergleicht Upcycle deine Trainings miteinander.")
                        .font(UC.headline).foregroundStyle(UC.ink)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .blur(radius: locked ? 7 : 0)
            .overlay { if locked { unlockButton } }
            .allowsHitTesting(locked)
        }
        .ucCard(UC.Radius.lg)
        .overlay(RoundedRectangle(cornerRadius: UC.Radius.lg, style: .continuous).strokeBorder(UC.lime.opacity(0.35)))
    }

    private var unlockButton: some View {
        VStack(spacing: UC.Space.s2) {
            if insights.count > 0 {
                Text("\(insights.count) Erkenntnisse zu diesem Training").font(.subheadline.weight(.semibold)).foregroundStyle(UC.ink)
            }
            unlockPill
        }
    }

    private var unlockPill: some View {
        Button(action: unlock) {
            Label("Mit Pro freischalten", glyph: "lock.fill", size: 15)
                .font(.subheadline.weight(.bold)).foregroundStyle(Color.black)
                .padding(.horizontal, 16).frame(height: 40)
                .background(UC.lime, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    static func positive(_ i: Insight) -> Bool {
        switch i {
        case .faded, .heartDrift: false
        case .vsSimilar(let p, _): p > 0
        default: true
        }
    }

    static func text(_ i: Insight) -> LocalizedStringKey {
        switch i {
        case .record(.avgWatts): "Neuer Rekord: so viel Ø-Leistung wie noch nie."
        case .record(.distance): "Neuer Rekord: deine längste Strecke bisher."
        case .record(.duration): "Neuer Rekord: dein längstes Training bisher."
        case .zoneFocus(1, let p): "\(p) % der Zeit in Zone 1 – ein echtes Erholungstraining."
        case .zoneFocus(2, let p): "\(p) % der Zeit in Zone 2 – genau richtig für Ausdauer und Fettverbrennung."
        case .zoneFocus(3, let p): "\(p) % der Zeit in Zone 3 – zügiges Tempo, das macht dich ausdauernder."
        case .zoneFocus(4, let p): "\(p) % der Zeit in Zone 4 – an der Schwelle, das macht dich schneller."
        case .zoneFocus(_, let p): "\(p) % der Zeit in Zone 5 – volle Power, gönn dir danach Erholung."
        case .vsSimilar(let p, let n) where p > 0: "\(p) % mehr Leistung als bei deinen letzten \(n) ähnlichen Trainings."
        case .vsSimilar(let p, _): "\(-p) % weniger Leistung als bei ähnlichen Trainings – lockere Tage gehören dazu."
        case .efficiency(let p): "\(p) % mehr Watt pro Herzschlag als sonst – du wirst fitter."
        case .strongFinish(let p): "Starkes Finale: in der zweiten Hälfte \(p) % mehr Leistung."
        case .faded(let p): "Hinten raus \(p) % weniger Leistung – starte nächstes Mal etwas ruhiger."
        case .heartDrift(let b): "Dein Puls stieg bei gleicher Leistung um \(b) bpm – trink genug und sorg für frische Luft."
        }
    }
}
