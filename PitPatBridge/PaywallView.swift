// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import StoreKit
import SwiftUI

/// Upcycle Pro: what you get, one price, no subscription. Opened from where the rider hit a
/// limit, so the headline answers *that* wish and its feature comes first.
struct PaywallView: View {
    enum Reason: Identifiable { case general, welcome, bridge, training, history, erg, trialEnded, winter
        var id: Self { self }
    }

    @ObservedObject var store: ProStore
    var reason: Reason = .general
    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    private struct Feature { let icon: String; let title: LocalizedStringKey; let color: Color; let reason: Reason }
    private let allFeatures: [Feature] = [
        Feature(icon: "antenna.radiowaves.left.and.right", title: "Rad-Apps ohne Zeitlimit", color: Theme.speed, reason: .bridge),
        Feature(icon: "list.bullet.rectangle.fill", title: "Alle Trainings & Zufall", color: Theme.accent, reason: .training),
        Feature(icon: "square.and.pencil", title: "Eigene Trainings & .zwo-Import", color: Theme.time, reason: .training),
        Feature(icon: "scope", title: "ERG-Modus & FTP-Test", color: Theme.resistance, reason: .erg),
        Feature(icon: "chart.xyaxis.line", title: "Ganzer Verlauf & Auswertungen", color: Theme.cadence, reason: .history),
    ]
    /// The feature the rider just asked for goes first.
    private var features: [Feature] { allFeatures.filter { $0.reason == reason } + allFeatures.filter { $0.reason != reason } }

    /// The free trial is the main button; the purchase sits below it (not during the Winter-Challenge offer).
    private var trialFirst: Bool { store.canStartTrial && !store.winterOfferActive }

    private var headline: LocalizedStringKey {
        switch reason {
        case .bridge: "Deine Rad-App.\nOhne Zeitlimit."
        case .training: "Alle Trainings.\nEinmal freischalten."
        case .history: "Jede Fahrt bleibt.\nFür immer."
        case .erg: "Watt halten.\nAutomatisch."
        case .general: "Einmal zahlen.\nFür immer fahren."
        case .welcome: "Dein Bike ist smart.\nHol alles raus."
        case .trialEnded: "Dein Test ist vorbei.\nBleib dabei."
        case .winter: "Challenge geschafft.\nPro zum halben Preis."
        }
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            RadialGradient(colors: [Theme.accent.opacity(0.3), .clear], center: .top, startRadius: 0, endRadius: 460)
                .ignoresSafeArea()
            if verticalSizeClass == .compact {
                // iPhone landscape: no room to stack - offer left, buttons right.
                HStack(alignment: .top, spacing: 24) {
                    info
                    VStack(spacing: 12) {
                        closeButton
                        Spacer(minLength: 0)
                        actions
                    }
                    .frame(maxWidth: 340)
                }
                .padding(.horizontal, 24)
                .padding(.vertical, 12)
            } else {
                VStack(spacing: 14) {
                    closeButton
                    info
                    actions
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 12)
                .frame(maxWidth: 560)
            }
        }
        .preferredColorScheme(.dark)
        .sensoryFeedback(.success, trigger: store.isPro)
        .onChange(of: store.isPro) { _, pro in
            if pro { Task { try? await Task.sleep(for: .seconds(1.2)); dismiss() } }
        }
        .alert("Hinweis", isPresented: Binding(get: { store.lastError != nil }, set: { if !$0 { store.lastError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(store.lastError ?? "")
        }
    }

    private var closeButton: some View {
        HStack {
            Spacer()
            Button { dismiss() } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 34, height: 34)
                    .background(Theme.card, in: Circle())
            }
            .accessibilityLabel("Schließen")
        }
    }

    private var info: some View {
        ScrollView {
        VStack(spacing: 20) {
        VStack(spacing: 6) {
            RiderMark().frame(width: 64, height: 64).padding(.bottom, 4)
            Text("UPCYCLE PRO").font(Theme.label(14)).tracking(3).foregroundStyle(Theme.accent)
            Text(headline)
                .font(.system(size: 34, weight: .bold))
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.8)
                .fixedSize(horizontal: false, vertical: true)
            if !store.isPro && !store.winterOfferActive {
                // Anchor: what free gives, so "unlimited" means something.
                Text("Gratis: \(ProStore.FreeLimit.bridgeMinutes) min Rad-App pro App-Start · \(ProStore.FreeLimit.presets) Trainings · \(ProStore.FreeLimit.historyRides) Fahrten im Verlauf")
                    .font(.footnote).foregroundStyle(Theme.dim)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 4)
            }
        }
        VStack(alignment: .leading, spacing: 14) {
            ForEach(Array(features.enumerated()), id: \.element.icon) { i, f in
                HStack(spacing: 14) {
                    Glyph(f.icon, size: 22)
                        .foregroundStyle(Theme.accent)
                        .frame(width: 40, height: 40)
                        .background(UC.limeSoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    Text(f.title).font(.system(size: 17, weight: .semibold))
                        .lineLimit(1).minimumScaleFactor(0.75)
                    Spacer(minLength: 4)
                    if i == 0, ![.general, .welcome, .trialEnded].contains(reason) {
                        Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.accent)
                    }
                }
            }
        }
        .padding(18)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: UC.Radius.lg, style: .continuous))
        }
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    @ViewBuilder private var actions: some View {
        if (!store.isPro || store.isOnTrial) && !store.canStartTrial && !store.winterOfferActive {
            // Price anchor right where the decision happens.
            Text("Andere Trainings-Apps kosten jeden Monat. Pro zahlst du einmal.")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.white.opacity(0.8))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        if store.isPro, !store.isOnTrial {
            Label("Du hast Pro", systemImage: "checkmark.seal.fill")
                .font(Theme.label(18)).foregroundStyle(Theme.accent)
        } else {
            if store.isOnTrial {
                Label("Testphase: noch \(store.trialDaysLeft) Tage", systemImage: "hourglass")
                    .font(Theme.label(15)).foregroundStyle(Theme.accent)
            }
            if store.winterOfferActive, let ends = store.winterOfferEnds {
                OfferBanner(regular: store.product, offer: store.winterProduct, ends: ends)
            }
            if store.canStartTrial && !store.winterOfferActive {
                // Trial first: nothing to lose, the purchase stays one tap below.
                Button { Task { await store.startTrial() } } label: {
                    Text("\(ProStore.trialDays) Tage gratis testen")
                        .font(.system(size: 19, weight: .bold)).foregroundStyle(.black)
                        .frame(maxWidth: .infinity).frame(height: 60)
                        .background(Theme.accent, in: Capsule())
                }
                .buttonStyle(PressScaleStyle())
                .disabled(store.isPurchasing)
                Text("Endet nach \(ProStore.trialDays) Tagen von selbst – kein Abo, nichts wird berechnet.")
                    .font(.footnote).foregroundStyle(Theme.dim)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button { Task { await store.purchase() } } label: {
                Group {
                    if store.isPurchasing {
                        ProgressView().tint(trialFirst ? .white : .black)
                    } else if let product = store.offerProduct {
                        Text("Pro für \(product.displayPrice)")
                    } else {
                        Text("Pro freischalten")
                    }
                }
                .font(.system(size: trialFirst ? 17 : 19, weight: .bold))
                .foregroundStyle(trialFirst ? .white : .black)
                .frame(maxWidth: .infinity)
                .frame(height: trialFirst ? 50 : 60)
                .background(trialFirst ? Theme.card : Theme.accent, in: Capsule())
            }
            .buttonStyle(PressScaleStyle())
            .disabled(store.isPurchasing)
            Text("Einmalkauf · kein Abo · Familienfreigabe").font(.footnote).foregroundStyle(Theme.dim)
            Button("Käufe wiederherstellen") { Task { await store.restore() } }
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.white.opacity(0.7))
        }
    }
}

/// Winter-Challenge reward: new price big, old price struck through, the saving as a badge and a
/// live countdown to the end of the 7 days.
private struct OfferBanner: View {
    let regular: Product?
    let offer: Product?
    let ends: Date

    private var offerPrice: String? {
        if let offer { return offer.displayPrice }
        #if DEBUG
        // Simulator (`-winterOffer`): the product only exists in App Store Connect.
        if let regular { return (regular.price / 2).formatted(regular.priceFormatStyle) }
        #endif
        return nil
    }

    private var percent: Int? {
        guard let regular, regular.price > 0 else { return nil }
        let new = offer?.price ?? regular.price / 2
        return Int((NSDecimalNumber(decimal: (1 - new / regular.price) * 100)).doubleValue.rounded())
    }

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                if let old = regular?.displayPrice {
                    Text(old).font(.system(size: 20, weight: .semibold)).strikethrough(color: Theme.dim).foregroundStyle(Theme.dim)
                }
                if let offerPrice {
                    Text(offerPrice).font(UC.display(44)).foregroundStyle(Theme.accent)
                }
                if let percent {
                    Text(verbatim: "–\(percent) %").font(.caption.weight(.heavy)).foregroundStyle(.black)
                        .padding(.horizontal, 8).padding(.vertical, 4).background(Theme.accent, in: Capsule())
                }
            }
            Text("Angebot endet in").font(.footnote).foregroundStyle(Theme.dim)
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                let s = max(0, Int(ends.timeIntervalSince(ctx.date)))
                HStack(spacing: 6) {
                    unit(s / 86_400, "Tage")
                    unit(s % 86_400 / 3600, "Std.")
                    unit(s % 3600 / 60, "Min.")
                    unit(s % 60, "Sek.")
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity)
        .background(Theme.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: UC.Radius.lg, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: UC.Radius.lg, style: .continuous).strokeBorder(Theme.accent.opacity(0.35)))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text("Angebot endet am \(ends.formatted(date: .long, time: .shortened))"))
    }

    private func unit(_ value: Int, _ label: LocalizedStringKey) -> some View {
        VStack(spacing: 2) {
            Text(value, format: .number.precision(.integerLength(2))).font(UC.display(26, .bold)).monospacedDigit()
                .contentTransition(.numericText(countsDown: true))
            Text(label).font(.caption2).foregroundStyle(Theme.dim)
        }
        .frame(width: 58, height: 56)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}
