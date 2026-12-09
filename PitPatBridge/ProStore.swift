// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import Foundation
import StoreKit

/// Upcycle Pro: one non-consumable purchase, no subscription. StoreKit 2 keeps the
/// entitlement; we only mirror it for the UI.
///
/// Free trial: a second, free non-consumable ("7-day Trial", App Review 3.1.1). Pro counts
/// as unlocked for `trialDays` from its purchase date, then simply ends - nothing renews.
@MainActor
final class ProStore: ObservableObject {
    static let productID = "com.louisklinke.upcycle.pro"
    static let trialProductID = "com.louisklinke.upcycle.trial7"
    /// Same Pro, half price: only offered for 7 days to riders who finished the Winter-Challenge.
    static let winterProductID = "com.louisklinke.upcycle.pro.winter"
    nonisolated static let trialDays = 7

    /// What the free version can do - one place, so the gates stay consistent.
    enum FreeLimit {
        /// Minutes per day the bridge to Zwift/MyWhoosh runs without Pro (was per app launch – too easy to get around).
        static let bridgeMinutes = 10
        /// Presets available without Pro (the first ones in `TrainingProgram.presets`).
        static let presets = 2
        /// Rides kept visible in the history without Pro.
        static let historyRides = 5
    }

    @Published private(set) var isPro = false
    @Published private(set) var product: Product?
    @Published private(set) var trialProduct: Product?
    @Published private(set) var winterProduct: Product?
    /// Winter-Challenge reward runs until then (see `Achievements.winterOfferEnd`).
    @Published private(set) var winterOfferEnds: Date?

    /// Bought (either Pro product), not just on trial.
    @Published private(set) var ownsPro = false
    var winterOfferActive: Bool {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-winterOffer") { return true }   // simulator: no StoreKit products
        #endif
        return !ownsPro && winterProduct != nil && (winterOfferEnds ?? .distantPast) > Date()
    }
    /// After the free trial: 48 hours of Pro at the offer price (same product as the Winter-Challenge reward).
    nonisolated static let trialOfferHours = 48
    @Published private(set) var trialOfferEnds: Date?
    var trialOfferActive: Bool {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-trialOffer") { return true }
        #endif
        return !ownsPro && winterProduct != nil && (trialOfferEnds ?? .distantPast) > Date()
    }

    enum Offer { case winter, afterTrial }
    /// The time-limited offer running now, if any (the Winter-Challenge one wins: it lasts longer).
    var offer: Offer? { winterOfferActive ? .winter : trialOfferActive ? .afterTrial : nil }
    var offerEnds: Date? {
        switch offer {
        case .winter: winterOfferEnds
        case .afterTrial:
            trialOfferEnds ?? Date().addingTimeInterval(Double(Self.trialOfferHours) * 3600)   // DEBUG preview has no date
        case nil: nil
        }
    }

    /// What the buy button sells right now.
    var offerProduct: Product? { offer != nil ? winterProduct : product }
    /// Set while the trial runs (and Pro isn't bought): when it ends.
    @Published private(set) var trialEnds: Date?
    /// The trial was taken once - it can't be started again.
    @Published private(set) var trialUsed = false

    var isOnTrial: Bool { trialEnds != nil }
    var canStartTrial: Bool { !isPro && !trialUsed }
    /// Whole days left, rounded up ("noch 1 Tag" on the last day).
    var trialDaysLeft: Int {
        guard let trialEnds else { return 0 }
        return max(1, Int((trialEnds.timeIntervalSinceNow / 86_400).rounded(.up)))
    }
    @Published private(set) var isPurchasing = false
    @Published var lastError: String?
    /// Seconds the bridge has sent data without Pro today (kept across launches, starts over each day).
    @Published private(set) var bridgeSeconds = 0
    private static let bridgeKey = "bridgeUsedSeconds", bridgeDayKey = "bridgeUsedDay"

    var bridgeLocked: Bool { !isPro && bridgeSeconds >= FreeLimit.bridgeMinutes * 60 }

    nonisolated static func dayKey(_ date: Date, _ cal: Calendar = .current) -> String {
        let c = cal.dateComponents([.year, .month, .day], from: date)
        return "\(c.year!)-\(c.month!)-\(c.day!)"
    }

    /// Today's bridge seconds from what was stored: a stored count from another day doesn't count.
    nonisolated static func bridgeUsedToday(stored: Int, storedDay: String?, today: String) -> Int {
        storedDay == today ? stored : 0
    }

    /// Counts bridge time while someone is connected and pedalling.
    func countBridgeSecond() {
        guard !isPro else { return }
        let today = Self.dayKey(Date())
        let d = UserDefaults.standard
        if d.string(forKey: Self.bridgeDayKey) != today {   // a new day: the free minutes start over
            bridgeSeconds = 0
            d.set(today, forKey: Self.bridgeDayKey)
        }
        guard !bridgeLocked else { return }
        bridgeSeconds += 1
        d.set(bridgeSeconds, forKey: Self.bridgeKey)
    }

    /// Which trainings need Pro: presets after the first few, random, ERG and the FTP test.
    func requiresPro(_ program: TrainingProgram?) -> Bool {
        guard !isPro, let program else { return false }
        if program.id.hasPrefix("random") || program.id.hasPrefix("custom") { return true }
        if program.steps.contains(where: { $0.ftpPercent != nil || $0.measuresFTP }) { return true }
        if let i = TrainingProgram.presets.firstIndex(of: program) ?? TrainingProgram.treadmillPresets.firstIndex(of: program),
           i >= FreeLimit.presets { return true }
        return false
    }

    private var updates: Task<Void, Never>?
    private var expiry: Task<Void, Never>?

    init() {
        #if DEBUG
        // Simulator UI checks run as Pro unless told otherwise.
        if ProcessInfo.processInfo.arguments.contains("-pro") { isPro = true }
        // UI check of the free-limit banner: `-bridgeUsed 600` = free bridge time used up.
        if UserDefaults.standard.object(forKey: "bridgeUsed") != nil { bridgeSeconds = UserDefaults.standard.integer(forKey: "bridgeUsed") }
        else { bridgeSeconds = Self.bridgeUsedToday(stored: UserDefaults.standard.integer(forKey: Self.bridgeKey),
                                                    storedDay: UserDefaults.standard.string(forKey: Self.bridgeDayKey), today: Self.dayKey(Date())) }
        #else
        bridgeSeconds = Self.bridgeUsedToday(stored: UserDefaults.standard.integer(forKey: Self.bridgeKey),
                                             storedDay: UserDefaults.standard.string(forKey: Self.bridgeDayKey), today: Self.dayKey(Date()))
        #endif
        // Purchases from other devices, Ask to Buy approvals, refunds.
        updates = Task { [weak self] in
            for await result in Transaction.updates {
                if case .verified(let transaction) = result {
                    await transaction.finish()
                    await self?.refresh()
                }
            }
        }
        Task { await load() }
    }

    deinit { updates?.cancel() }

    func load() async {
        let products = (try? await Product.products(for: [Self.productID, Self.trialProductID, Self.winterProductID])) ?? []
        winterProduct = products.first { $0.id == Self.winterProductID }
        product = products.first { $0.id == Self.productID }
        trialProduct = products.first { $0.id == Self.trialProductID }
        await refresh()
    }

    func refresh() async {
        var owned = false
        var trialStart: Date?
        for await result in Transaction.currentEntitlements {
            guard case .verified(let t) = result, t.revocationDate == nil else { continue }
            if t.productID == Self.productID || t.productID == Self.winterProductID { owned = true }
            if t.productID == Self.trialProductID { trialStart = t.originalPurchaseDate }
        }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-pro") { owned = true }
        // UI checks: `-trialDaysLeft 3` = trial running, `-trialDaysLeft 0` = trial over.
        if UserDefaults.standard.object(forKey: "trialDaysLeft") != nil {
            let left = UserDefaults.standard.integer(forKey: "trialDaysLeft")
            trialStart = Date().addingTimeInterval(Double(left - Self.trialDays) * 86_400 - 3600)
        }
        #endif
        ownsPro = owned
        trialUsed = trialStart != nil
        trialEnds = Self.trialEnd(start: trialStart, owned: owned, now: Date())
        trialOfferEnds = Self.trialOfferEnd(start: trialStart, owned: owned, now: Date())
        isPro = owned || trialEnds != nil
        AppIconChoice.resetIfNotPro(isPro)
        // End the trial on time even if the app stays open.
        expiry?.cancel()
        if let trialEnds {
            expiry = Task { [weak self] in
                try? await Task.sleep(for: .seconds(max(trialEnds.timeIntervalSinceNow, 1)))
                guard !Task.isCancelled else { return }
                await self?.refresh()
            }
        }
    }

    /// The offer right after the trial: from its end for `trialOfferHours`; nil before, after, or once Pro is bought.
    nonisolated static func trialOfferEnd(start: Date?, owned: Bool, now: Date) -> Date? {
        guard !owned, let trialEnd = start?.addingTimeInterval(Double(trialDays) * 86_400) else { return nil }
        let end = trialEnd.addingTimeInterval(Double(trialOfferHours) * 3600)
        return now >= trialEnd && now < end ? end : nil
    }

    /// When a running trial ends; nil if there's none, it's over, or Pro is bought.
    nonisolated static func trialEnd(start: Date?, owned: Bool, now: Date) -> Date? {
        guard !owned, let end = start?.addingTimeInterval(Double(trialDays) * 86_400), end > now else { return nil }
        return end
    }

    func purchase() async { await buy(offerProduct) }

    /// Did the rider earn the Winter-Challenge price? Computed from the history (start tab calls it).
    func refreshWinterOffer() async {
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-winterOffer") { winterOfferEnds = Date().addingTimeInterval(5 * 86_400); return }
        #endif
        winterOfferEnds = await Task.detached(priority: .utility) { Achievements.winterOfferEnd(Achievements.evaluate(RideStore.all())) }.value
    }

    /// Starts the free trial (a free "purchase"; Apple asks to confirm, nothing is charged).
    func startTrial() async { await buy(trialProduct) }

    private func buy(_ product: Product?) async {
        guard let product else { lastError = String(localized: "Der Store ist gerade nicht erreichbar."); return }
        isPurchasing = true
        defer { isPurchasing = false }
        do {
            switch try await product.purchase() {
            case .success(.verified(let transaction)):
                await transaction.finish()
                await refresh()
            case .success(.unverified):
                lastError = String(localized: "Der Kauf konnte nicht bestätigt werden.")
            case .pending, .userCancelled:
                break
            @unknown default:
                break
            }
        } catch {
            lastError = error.localizedDescription
        }
    }

    func restore() async {
        try? await AppStore.sync()
        await refresh()
        if !isPro { lastError = String(localized: "Kein Kauf gefunden.") }
    }
}
