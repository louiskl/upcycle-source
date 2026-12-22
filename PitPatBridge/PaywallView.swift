// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import StoreKit
import SwiftUI

/// Upcycle Pro: what you get, one price, no subscription. Opened from where the rider hit a
/// limit, so the headline answers *that* wish and its feature comes first.
struct PaywallView: View {
    enum Reason: Identifiable { case general, welcome, bridge, training, plan, history, insights, erg, trialEnded, winter
        var id: Self { self }
    }

    @ObservedObject var store: ProStore
    var reason: Reason = .general
    @Environment(\.dismiss) private var dismiss
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    /// One row of the free-vs-Pro table. `free == nil`: not in the free version.
    private struct Feature { let icon: String; let title: LocalizedStringKey; let free: LocalizedStringKey?; let pro: LocalizedStringKey?; let reason: Reason }
    private var allFeatures: [Feature] { [
        Feature(icon: "antenna.radiowaves.left.and.right", title: Equipment.home.bridgeTitle, free: "\(ProStore.FreeLimit.bridgeMinutes) min/Tag", pro: "Ohne Limit", reason: .bridge),
        Feature(icon: "list.bullet.rectangle.fill", title: "Programme", free: "\(ProStore.FreeLimit.presets)", pro: "Alle + Zufall", reason: .training),
        Feature(icon: "speaker.wave.2.fill", title: "Sprach-Coach", free: nil, pro: nil, reason: .training),
        Feature(icon: "calendar", title: "Trainingspläne mit Erinnerung", free: nil, pro: nil, reason: .plan),
        Feature(icon: "square.and.pencil", title: "Eigene Trainings & .zwo", free: nil, pro: nil, reason: .training),
        Feature(icon: "scope", title: "Auto-Watt & Leistungstest", free: nil, pro: nil, reason: .erg),
        Feature(icon: "square.grid.2x2", title: "App-Icons & Kacheln", free: nil, pro: nil, reason: .general),
        Feature(icon: "sparkles", title: "Persönliche Auswertung", free: nil, pro: nil, reason: .insights),
        Feature(icon: "chart.xyaxis.line", title: "Verlauf", free: "\(ProStore.FreeLimit.historyRides) Trainings", pro: "Alle", reason: .history),
    ] }
    /// The feature the rider just asked for goes first.
    private var features: [Feature] { allFeatures.filter { $0.reason == reason } + allFeatures.filter { $0.reason != reason } }

    /// The free trial is the main button; the purchase sits below it (not during the Winter-Challenge offer).
    private var trialFirst: Bool { store.canStartTrial && store.offer == nil }

    private var headline: LocalizedStringKey {
        switch reason {
        case .bridge: Equipment.home.appNoLimit
        case .training: "Alle Trainings.\nEinmal freischalten."
        case .plan: "Dein Plan.\nDein Ziel."
        case .history: "Jedes Training bleibt.\nFür immer."
        case .insights: "Dein Training.\nVerstanden."
        case .erg: "Watt halten.\nAutomatisch."
        case .general: "Einmal zahlen.\nFür immer trainieren."
        case .welcome: Equipment.home == .bike ? "Dein Bike ist smart.\nHol alles raus." : "Dein Gerät ist smart.\nHol alles raus."
        case .trialEnded: store.offer == .afterTrial ? "Dein Test ist vorbei.\nPro jetzt zum halben Preis." : "Dein Test ist vorbei.\nBleib dabei."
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
            RiderMark().frame(width: 48, height: 48)
            Text("UPCYCLE PRO").font(Theme.label(14)).tracking(3).foregroundStyle(Theme.accent)
            Text(headline)
                .font(.system(size: 30, weight: .bold))
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.8)
                .fixedSize(horizontal: false, vertical: true)
        }
        if reason == .welcome { planCard }
        compareTable
        }
        }
        .scrollBounceBehavior(.basedOnSize)
    }

    /// After the onboarding: the rider's own answers, and what Pro does for that plan.
    @ViewBuilder private var planCard: some View {
        let aim = UserDefaults.standard.string(forKey: "riderAim") ?? ""
        let goal = UserDefaults.standard.object(forKey: "weeklyGoal") as? Int ?? 3
        if !aim.isEmpty {
            let start = OnboardingView.startProgram(aim: aim, level: UserDefaults.standard.string(forKey: "riderLevel") ?? "")
            HStack(alignment: .top, spacing: UC.Space.s3) {
                Glyph("flag.checkered", size: 22).foregroundStyle(Theme.accent)
                    .frame(width: 40, height: 40).background(UC.limeSoft, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                VStack(alignment: .leading, spacing: 2) {
                    Text("Dein Plan").font(UC.caption).foregroundStyle(UC.inkMuted)
                    (Text(OnboardingView.aimTitle(aim)) + Text(verbatim: " · ") + Text("\(goal)× pro Woche"))
                        .font(UC.headline).foregroundStyle(UC.ink)
                    Text(store.requiresPro(start) ? "Start mit „\(start.name)“ – mit Pro" : "Start mit „\(start.name)“")
                        .font(UC.caption).foregroundStyle(UC.inkMuted)
                }
                Spacer(minLength: 0)
            }
            .ucCard(UC.Radius.lg)
            .overlay(RoundedRectangle(cornerRadius: UC.Radius.lg, style: .continuous).strokeBorder(Theme.accent.opacity(0.35)))
        }
    }

    /// Free vs Pro at a glance – the free column shows how much is already free (trust), Pro what it adds.
    private var compareTable: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                Text("Gratis").frame(width: 76)
                Text("Pro").foregroundStyle(Theme.accent).frame(width: 86)
            }
            .font(UC.caption.weight(.semibold)).foregroundStyle(UC.inkMuted)
            .padding(.bottom, 8)
            row(icon: Equipment.home.icon, title: "Training, Watch, Medaillen", free: "check", pro: "check", highlight: false)
            ForEach(features, id: \.icon) { f in
                Divider().overlay(UC.line)
                row(icon: f.icon, title: f.title, free: f.free, pro: f.pro ?? "check", highlight: f.reason == reason)
            }
            Divider().overlay(UC.line)
            Text("Kein Abo: einmal zahlen statt jeden Monat wie bei anderen Trainings-Apps.")
                .font(.footnote).foregroundStyle(UC.inkMuted).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true).padding(.top, 12)
        }
        .padding(16)
        .background(Theme.card, in: RoundedRectangle(cornerRadius: UC.Radius.lg, style: .continuous))
    }

    /// `"check"` draws a check, `nil` a dash, anything else is shown as text.
    private func row(icon: String, title: LocalizedStringKey, free: LocalizedStringKey?, pro: LocalizedStringKey, highlight: Bool) -> some View {
        HStack(spacing: 10) {
            Glyph(icon, size: 20).foregroundStyle(Theme.accent).frame(width: 28)
            Text(title).font(.footnote.weight(.semibold)).foregroundStyle(UC.ink)
                .lineLimit(2).minimumScaleFactor(0.8).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            cell(free, lime: false).frame(width: 76)
            cell(pro, lime: true).frame(width: 86)
        }
        .padding(.vertical, 10)
        .background(highlight ? UC.limeSoft : .clear, in: RoundedRectangle(cornerRadius: UC.Radius.sm))
    }

    @ViewBuilder private func cell(_ v: LocalizedStringKey?, lime: Bool) -> some View {
        if v == "check" {
            UCIcon(name: "check", size: 16).foregroundStyle(lime ? Theme.accent : UC.inkMuted)
        } else if let v {
            Text(v).font(.caption.weight(lime ? .bold : .medium)).foregroundStyle(lime ? Theme.accent : UC.inkMuted)
                .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.8)
        } else {
            Text(verbatim: "–").font(.caption).foregroundStyle(UC.inkFaint)
        }
    }

    @ViewBuilder private var actions: some View {
        if store.isPro, !store.isOnTrial {
            Label("Du hast Pro", systemImage: "checkmark.seal.fill")
                .font(Theme.label(18)).foregroundStyle(Theme.accent)
        } else {
            if store.isOnTrial {
                Label("Testphase: noch \(store.trialDaysLeft) Tage", systemImage: "hourglass")
                    .font(Theme.label(15)).foregroundStyle(Theme.accent)
            }
            if store.offer != nil, let ends = store.offerEnds {
                OfferBanner(regular: store.product, offer: store.winterProduct, ends: ends)
            }
            if store.canStartTrial && store.offer == nil {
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
