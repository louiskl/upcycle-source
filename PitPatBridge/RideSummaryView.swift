// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import SwiftUI
import Charts
import StoreKit

/// Shown right after a ride: confetti, the numbers rolling up, a power curve, then details.
/// The proudest moment of a session - so it also carries a new record and, for free riders,
/// a quiet look at Pro (never a blocking sheet).
struct RideSummaryView: View {
    let ride: Ride
    @ObservedObject var store: ProStore
    let onClose: () -> Void

    @State private var revealed = false
    @State private var showPaywall = false
    /// Best max power of all *earlier* rides; nil when there's nothing to compare with.
    @State private var previousBest: Int?
    /// Why Pro, for this ride – or nil when the card shouldn't show this time.
    @State private var nudge: ProNudge?
    @Environment(\.requestReview) private var requestReview

    static func headline(_ kind: Equipment) -> LocalizedStringKey {
        switch kind {
        case .bike: "Stark gefahren!"
        case .treadmill: "Stark gelaufen!"
        case .rower: "Stark gerudert!"
        case .elliptical: "Starkes Training!"
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                RadialGradient(colors: [Theme.accent.opacity(0.25), .clear], center: .top, startRadius: 0, endRadius: 480)
                    .ignoresSafeArea()
                ScrollView {
                    VStack(spacing: 22) {
                        if let badges = ride.badges, !badges.isEmpty {
                            MedalRevealView(ids: badges)
                        } else {
                            Glyph("trophy.fill", size: 72)
                                .foregroundStyle(Theme.accent)
                                .shadow(color: Theme.accent.opacity(0.5), radius: 20)
                                .symbolEffect(.bounce, value: revealed)
                                .padding(.top, 24)
                        }
                        VStack(spacing: 4) {
                            Text(Self.headline(ride.kind)).font(UC.display(44)).multilineTextAlignment(.center)
                            Text(ride.name).font(.subheadline).foregroundStyle(Theme.dim)
                        }
                        if let best = previousBest, ride.maxWatts > best, revealed {
                            Label("Neuer Rekord: \(ride.maxWatts) W", glyph: "bolt.fill")
                                .font(Theme.label(15)).foregroundStyle(.black)
                                .padding(.horizontal, 16).frame(height: 36)
                                .background(Theme.accent, in: Capsule())
                                .transition(.scale.combined(with: .opacity))
                        }
                        if let test = powerTest { powerCard(test) }
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 18) {
                            stat(revealed ? ProgramRunner.format(ride.duration) : "0:00", ride.kind == .bike ? "Fahrzeit" : "Zeit", UC.inkMuted)
                            stat(Units.distanceText(revealed ? ride.distanceKm : 0), LocalizedStringKey(Units.distanceUnit), UC.inkMuted)
                            stat("\(revealed ? Int(ride.kcal) : 0)", "kcal", UC.inkMuted)
                            stat("\(revealed ? ride.avgWatts : 0)", "Ø Watt", UC.inkMuted)
                            if ride.avgHeartRate > 0 {
                                stat("\(revealed ? ride.avgHeartRate : 0)", "Ø Puls", UC.inkMuted)
                            }
                            // Treadmill: pace instead of peak watts (estimated from speed anyway); rower: the split.
                            switch ride.kind {
                            case .treadmill:
                                stat(revealed ? Units.paceText(ride.avgSpeed) : "--", LocalizedStringKey("Ø \(Units.paceUnit)"), UC.inkMuted)
                            case .rower:
                                stat(revealed ? MachineMath.splitText(speedKmh: ride.avgSpeed) : "--", "Ø /500 m", UC.inkMuted)
                            default:
                                stat("\(revealed ? ride.maxWatts : 0)", "Max Watt", UC.inkMuted)
                            }
                        }
                        .padding(18)
                        .background(Theme.card, in: RoundedRectangle(cornerRadius: UC.Radius.lg, style: .continuous))

                        if !ride.samples.isEmpty {
                            Chart(Array(RideDetailView.downsample(ride.samples).enumerated()), id: \.offset) { item in
                                AreaMark(x: .value("t", item.offset), y: .value("W", revealed ? item.element.watts : 0))
                                    .foregroundStyle(LinearGradient(colors: [Theme.accent.opacity(0.5), .clear],
                                                                    startPoint: .top, endPoint: .bottom))
                                    .interpolationMethod(.monotone)
                                LineMark(x: .value("t", item.offset), y: .value("W", revealed ? item.element.watts : 0))
                                    .foregroundStyle(Theme.accent)
                                    .interpolationMethod(.monotone)
                            }
                            .chartXAxis(.hidden)
                            .chartYAxis(.hidden)
                            .frame(height: 110)
                        }

                        if !store.isPro, let nudge { proCard(nudge) }
                        ShareImageLink(ride: ride) {
                            Label("Bild teilen", systemImage: "square.and.arrow.up")
                                .font(Theme.label(16)).foregroundStyle(UC.lime)
                                .frame(maxWidth: .infinity).padding(.vertical, 16)
                                .background(UC.limeSoft, in: Capsule())
                        }
                        StravaButton(ride: ride)
                        NavigationLink {
                            RideDetailView(summary: ride, store: store)
                        } label: {
                            Label("Alle Details", glyph: "chart.xyaxis.line", size: 18)
                                .font(Theme.label(16)).foregroundStyle(.white)
                                .frame(maxWidth: .infinity).padding(.vertical, 16)
                                .background(Theme.card, in: Capsule())
                        }
                        Button {
                            onClose()
                            // Happy moments after a real ride: a new personal record, or from the 2nd saved ride of
                            // 10+ min (iOS shows it at most 3x a year; demo rides are never saved). Asked 1 s after the
                            // summary closes: a prompt requested while the cover goes away can be dropped.
                            let isRecord = previousBest.map { ride.maxWatts > $0 } ?? false
                            if (isRecord && ride.duration >= 300) || (ride.duration >= 600 && RideStore.all().count >= 2) {
                                let ask = requestReview
                                Task { @MainActor in try? await Task.sleep(for: .seconds(1)); ask() }
                            }
                        } label: {
                            Text("Fertig").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(UCPrimaryButtonStyle())
                    }
                    .padding(.horizontal, 22)
                    .padding(.bottom, 24)
                }
                ConfettiView()
            }
            .preferredColorScheme(.dark)
            .toolbar { ExportMenu(ride: ride) }
        }
        .sensoryFeedback(.success, trigger: revealed)
        .fullScreenCover(isPresented: $showPaywall) { PaywallView(store: store, reason: nudge?.reason ?? .general) }
        .task {
            let all = RideStore.all()
            let others = all.filter { $0.id != ride.id }
            // Records only against the same kind of machine (a rower's watts aren't a bike's).
            let same = others.filter { $0.kind == ride.kind }
            if !same.isEmpty { previousBest = same.map(\.maxWatts).max() }
            if !store.isPro, ride.duration >= 300 {
                let d = UserDefaults.standard
                let start = OnboardingView.startProgram(aim: d.string(forKey: "riderAim") ?? "", level: d.string(forKey: "riderLevel") ?? "")
                nudge = ProNudge.pick(rideNumber: others.count + 1, rideMinutes: ride.duration / 60,
                                      bridgeSeconds: ride.bridgeSeconds ?? 0, bridgeLimitReached: store.bridgeLocked,
                                      planProgram: store.requiresPro(start) ? start.name : nil,
                                      lastShown: d.object(forKey: ProNudge.shownKey) as? Date, now: Date())
                if nudge != nil { d.set(Date(), forKey: ProNudge.shownKey) }
            }
            try? await Task.sleep(for: .seconds(0.35))
            withAnimation(.spring(duration: 1.2)) { revealed = true }
        }
    }

    /// Free riders, after a real ride: what *this* ride would have had with Pro – said plainly, now and then.
    /// Power test result: the new value, the change, what it's used for.
    private var powerTest: (now: Int, before: Int)? {
        let d = UserDefaults.standard
        guard ride.programId == "ftp-test", let at = d.object(forKey: SettingsKey.ftpTestedAt) as? Date, at >= ride.date else { return nil }
        return (d.ftp, d.integer(forKey: SettingsKey.ftpPrevious))
    }

    private func powerCard(_ t: (now: Int, before: Int)) -> some View {
        let change = t.before > 0 ? Int((Double(t.now - t.before) / Double(t.before) * 100).rounded()) : 0
        return VStack(spacing: UC.Space.s2) {
            Text("Deine Leistung").font(UC.caption).foregroundStyle(UC.lime)
            Text(verbatim: "\(t.now) W").font(UC.display(64)).monospacedDigit().foregroundStyle(UC.ink)
            if t.before > 0 && change != 0 {
                Text(change > 0 ? "▲ \(change) % mehr als beim letzten Mal (\(t.before) W)" : "▼ \(-change) % weniger als beim letzten Mal (\(t.before) W)")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(change > 0 ? UC.lime : UC.inkMuted)
            }
            Text("So viele Watt hältst du etwa eine Stunde. Trainings und Auto-Watt richten sich ab jetzt danach. Nächster Test in 6 Wochen.")
                .font(UC.caption).foregroundStyle(UC.inkMuted).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .ucCard(UC.Radius.lg)
        .overlay(RoundedRectangle(cornerRadius: UC.Radius.lg, style: .continuous).strokeBorder(UC.lime.opacity(0.4)))
    }

    private func proCard(_ n: ProNudge) -> some View {
        VStack(alignment: .leading, spacing: UC.Space.s3) {
            HStack(spacing: 8) {
                Glyph(n.icon, size: 20).foregroundStyle(Theme.accent)
                    .frame(width: 36, height: 36).background(UC.limeSoft, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                Text("Upcycle Pro").font(UC.caption.weight(.semibold)).foregroundStyle(Theme.accent)
                Spacer()
                Text("Einmalkauf · kein Abo").font(UC.caption).foregroundStyle(UC.inkMuted)
            }
            Text(n.title(ride.kind)).font(UC.headline).foregroundStyle(UC.ink).fixedSize(horizontal: false, vertical: true)
            Text(n.text).font(UC.caption).foregroundStyle(UC.inkMuted).fixedSize(horizontal: false, vertical: true)
            Button { showPaywall = true } label: {
                Group {
                    if store.canStartTrial { Text("\(ProStore.trialDays) Tage gratis testen") }
                    else if store.offer != nil, let price = store.offerProduct?.displayPrice { Text("Pro für \(price)") }
                    else { Text("Pro ansehen") }
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(UCPrimaryButtonStyle())
        }
        .padding(UC.Space.s4)
        .background(UC.surface, in: RoundedRectangle(cornerRadius: UC.Radius.lg, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: UC.Radius.lg, style: .continuous).strokeBorder(Theme.accent.opacity(0.4), lineWidth: 1))
    }

    private func stat(_ value: String, _ label: LocalizedStringKey, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value)
                .font(Theme.number(32))
                .monospacedDigit()
                .contentTransition(.numericText())
            Text(label).textCase(.uppercase).font(Theme.label(11)).tracking(1).foregroundStyle(color)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// The Pro card after a ride: what this rider just missed, and when to show it at all
/// (rides 1, 3 and 5, after that at most once a week – a card every ride gets ignored).
struct ProNudge: Equatable {
    enum Kind: Equatable { case bridge(minutes: Int, of: Int), history(ride: Int), plan(String), programs }
    let kind: Kind
    static let shownKey = "proNudgeShownAt"

    static func pick(rideNumber: Int, rideMinutes: Int, bridgeSeconds: Int, bridgeLimitReached: Bool,
                     planProgram: String?, lastShown: Date?, now: Date) -> ProNudge? {
        let due = [1, 3, 5].contains(rideNumber)
            || (rideNumber > 5 && (lastShown.map { now.timeIntervalSince($0) >= 7 * 86_400 } ?? true))
        guard due else { return nil }
        if bridgeSeconds > 0, bridgeLimitReached {
            return ProNudge(kind: .bridge(minutes: min(bridgeSeconds / 60, ProStore.FreeLimit.bridgeMinutes), of: rideMinutes))
        }
        if rideNumber > ProStore.FreeLimit.historyRides { return ProNudge(kind: .history(ride: rideNumber)) }
        if let planProgram { return ProNudge(kind: .plan(planProgram)) }
        return ProNudge(kind: .programs)
    }

    var reason: PaywallView.Reason {
        switch kind { case .bridge: .bridge; case .history: .history; case .plan, .programs: .training }
    }
    var icon: String {
        switch kind { case .bridge: "antenna.radiowaves.left.and.right"; case .history: "chart.xyaxis.line"; case .plan: "flag.checkered"; case .programs: "list.bullet.rectangle.fill" }
    }
    func title(_ machine: Equipment) -> LocalizedStringKey {
        switch kind {
        case .bridge(let m, let of): machine.appRan(m, of: of)
        case .history(let n): "Das war dein \(n). Training."
        case .plan(let name): "Für dein Ziel passt „\(name)“."
        case .programs: "Stark trainiert! Lust auf mehr Abwechslung?"
        }
    }
    var text: LocalizedStringKey {
        switch kind {
        case .bridge: "Mit Pro läuft die Brücke das ganze Training – jeden Tag."
        case .history: "Gratis zeigt der Verlauf die letzten 5 Trainings. Mit Pro bleibt jedes Training."
        case .plan: "Alle Trainings, Auto-Watt und eigene Workouts mit Pro."
        case .programs: "Alle Trainings, Zufall und Auto-Watt mit Pro."
        }
    }
}
