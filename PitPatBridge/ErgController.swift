// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import Foundation

/// ERG mode: hold a target power no matter how fast the rider pedals.
///
/// - Bikes that can do it themselves (FTMS "set target power") get the target and regulate.
/// - Bikes whose power we *estimate* (P = factor × level × cadence) get the level computed
///   directly: level = target / (factor × cadence), from a smoothed cadence.
/// - Bikes that *measure* power but can't regulate get a gentle step controller.
///
/// Sources: the manual ERG switch on the ride screen, workout steps with a target power, and
/// Zwift/MyWhoosh ERG workouts through our FTMS bridge.
final class ErgController: ObservableObject {
    /// nil = ERG off.
    @Published private(set) var targetWatts: Int?

    private let bike: BikeManager
    private var timer: Timer?
    private var bikeRegulates = false
    private var cadenceHistory: [Int] = []
    private var lastStep = Date.distantPast

    init(bike: BikeManager) {
        self.bike = bike
    }

    var isActive: Bool { targetWatts != nil }

    func set(_ watts: Int?) {
        let clamped = watts.map { min(max($0, 30), 1500) }
        guard clamped != targetWatts else { return }
        targetWatts = clamped
        guard let clamped else {
            timer?.invalidate()
            timer = nil
            bikeRegulates = false
            return
        }
        bikeRegulates = bike.setTargetPower(clamped)
        if timer == nil {
            timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        }
        tick()
    }

    func adjust(by delta: Int) {
        set((targetWatts ?? 100) + delta)
    }

    private func tick() {
        guard let target = targetWatts, !bikeRegulates else { return }
        cadenceHistory.append(bike.cadence)
        if cadenceHistory.count > 3 { cadenceHistory.removeFirst() }
        // Not pedalling: keep the level, don't slam it to max.
        guard bike.cadence > 20 else { return }
        let cadence = Double(cadenceHistory.reduce(0, +)) / Double(cadenceHistory.count)

        if bike.capabilities.measuresPower {
            // Measured power: one level every 2 s while clearly off target.
            guard Date().timeIntervalSince(lastStep) >= 2 else { return }
            let error = target - bike.watts
            guard abs(error) > max(10, target / 12) else { return }
            lastStep = Date()
            bike.requestResistance(UInt8(max(1, Int(bike.targetResistance) + (error > 0 ? 1 : -1))))
        } else {
            bike.requestResistance(Self.level(forWatts: target, cadence: cadence,
                                              factor: UserDefaults.standard.powerFactor,
                                              minLevel: UserDefaults.standard.minResistance))
        }
    }

    /// Inverse of `BikeManager.estimatedWatts`.
    static func level(forWatts watts: Int, cadence: Double, factor: Double, minLevel: Int) -> UInt8 {
        guard cadence > 0, factor > 0 else { return UInt8(minLevel) }
        let level = Int((Double(watts) / (factor * cadence)).rounded())
        return UInt8(min(max(level, minLevel), Int(BikeManager.maxResistance)))
    }
}
