// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import Foundation
import StoreKit

/// Upcycle Pro: one non-consumable purchase, no subscription. StoreKit 2 keeps the
/// entitlement; we only mirror it for the UI.
@MainActor
final class ProStore: ObservableObject {
    static let productID = "com.louisklinke.upcycle.pro"

    /// What the free version can do - one place, so the gates stay consistent.
    enum FreeLimit {
        /// Minutes per ride the bridge to Zwift/MyWhoosh runs without Pro.
        static let bridgeMinutes = 10
        /// Presets available without Pro (the first ones in `TrainingProgram.presets`).
        static let presets = 2
        /// Rides kept visible in the history without Pro.
        static let historyRides = 5
    }

    @Published private(set) var isPro = false
    @Published private(set) var product: Product?
    @Published private(set) var isPurchasing = false
    @Published var lastError: String?
    /// Seconds the bridge has sent data without Pro in this app session.
    @Published private(set) var bridgeSeconds = 0

    var bridgeLocked: Bool { !isPro && bridgeSeconds >= FreeLimit.bridgeMinutes * 60 }

    /// Counts bridge time while someone is connected and pedalling.
    func countBridgeSecond() {
        guard !isPro, !bridgeLocked else { return }
        bridgeSeconds += 1
    }

    /// Which trainings need Pro: presets after the first few, random, ERG and the FTP test.
    func requiresPro(_ program: TrainingProgram?) -> Bool {
        guard !isPro, let program else { return false }
        if program.id.hasPrefix("random") || program.id.hasPrefix("custom") { return true }
        if program.steps.contains(where: { $0.ftpPercent != nil || $0.measuresFTP }) { return true }
        if let i = TrainingProgram.presets.firstIndex(of: program), i >= FreeLimit.presets { return true }
        return false
    }

    private var updates: Task<Void, Never>?

    init() {
        #if DEBUG
        // Simulator UI checks run as Pro unless told otherwise.
        if ProcessInfo.processInfo.arguments.contains("-pro") { isPro = true }
        // UI check of the free-limit banner: `-bridgeUsed 600` = free bridge time used up.
        if UserDefaults.standard.object(forKey: "bridgeUsed") != nil { bridgeSeconds = UserDefaults.standard.integer(forKey: "bridgeUsed") }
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
        product = try? await Product.products(for: [Self.productID]).first
        await refresh()
    }

    func refresh() async {
        var owned = false
        for await result in Transaction.currentEntitlements {
            if case .verified(let t) = result, t.productID == Self.productID, t.revocationDate == nil {
                owned = true
            }
        }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-pro") { owned = true }
        #endif
        isPro = owned
    }

    func purchase() async {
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
