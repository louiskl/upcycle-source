// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import CoreBluetooth
import Foundation

/// One bike protocol. `BikeManager` does everything every bike has in common (scan, connect,
/// reconnect, ride clock, distance, target resistance, power estimate); a driver only knows
/// its bike: how to recognise it, set it up, read its packets and send it commands.
///
/// Resistance crosses this boundary in **app levels 1...`BikeManager.maxResistance`** (32).
/// Each driver maps that onto its bike's own scale, so programs, the power ring, settings and
/// the FTMS bridge work the same for every bike.
///
/// Everything runs on the main queue (the central manager is created with `queue: nil`).
protocol BikeDriver: AnyObject, CBPeripheralDelegate {
    /// Shown in diagnostics and the compatibility list.
    static var displayName: String { get }
    /// Beta drivers are written from protocol specs but not yet confirmed on a real bike.
    static var isBeta: Bool { get }
    /// Decides from the advertisement whether this driver handles the device.
    static func matches(name: String, advertisedServices: [CBUUID]) -> Bool

    init(peripheral: CBPeripheral, events: BikeDriverEvents)

    var capabilities: BikeCapabilities { get }

    /// Connected: discover services, subscribe, run the bike's handshake. Call
    /// `events.ready` once data can flow.
    func start()
    /// Once a second while connected. `targetLevel` is the app level the bike should be at.
    func tick(targetLevel: UInt8)
    /// The target app level changed (buttons, gestures, programs, MyWhoosh).
    func setLevel(_ level: UInt8)
    /// ERG: hold this power. Returns false if the bike can't do it itself.
    func setTargetPower(_ watts: Int) -> Bool

    /// What the machine is (a generic FTMS machine learns it from its first data packet).
    var equipment: Equipment { get }
    /// Treadmills: belt speed. Only ever called on the rider's tap (safety). False = not supported.
    func setSpeed(_ kmh: Double) -> Bool
    func setIncline(_ percent: Double) -> Bool
    /// Start or stop the belt (treadmills); start only on the rider's tap.
    func startStop(_ start: Bool)
}

extension BikeDriver {
    var equipment: Equipment { .bike }
    func setSpeed(_ kmh: Double) -> Bool { false }
    func setIncline(_ percent: Double) -> Bool { false }
    func startStop(_ start: Bool) {}
}

/// What a driver can tell the manager.
struct BikeDriverEvents {
    var ready: () -> Void
    var reading: (BikeReading) -> Void
    var raw: (Data) -> Void
    var log: (String) -> Void
}

/// One telemetry update. `nil` means the bike doesn't report that value.
struct BikeReading: Equatable {
    var cadence: Int
    /// Measured power. nil → the manager estimates it from level × cadence.
    var watts: Int?
    var speedKmh: Double?
    /// Current resistance in app levels (1...32).
    var level: UInt8?
    /// The bike's own odometer in km (the manager makes it start at 0 per ride).
    var distanceKm: Double?
    var equipment: Equipment = .bike
    /// Treadmill/cross trainer hill in percent.
    var inclinePercent: Double? = nil
    /// Rower stroke count.
    var strokes: Int? = nil
}

struct BikeCapabilities: Equatable {
    /// The bike measures power itself (instead of us estimating it).
    var measuresPower = false
    var canSetResistance = true
    /// ERG handled by the bike (FTMS "set target power").
    var canSetTargetPower = false
    /// Treadmills: belt speed and hill can be set from the app.
    var canSetSpeed = false
    var canSetIncline = false
    var speedRange: ClosedRange<Double> = 1...16
    var inclineRange: ClosedRange<Double> = 0...15
}

/// All drivers, in matching order: specific protocols first (some proprietary bikes also
/// advertise FTMS but speak it badly), then the generic FTMS driver, then bare power meters
/// and cadence sensors.
enum BikeDrivers {
    static let all: [BikeDriver.Type] = [
        // Treadmills first: a PitPat treadmill also advertises FBA0 like the PitPat bike.
        PitPatTreadmillDriver.self, KingsmithDriver.self, EslinkerDriver.self, EchelonRowerDriver.self, SmartRowDriver.self,
        PitPatDriver.self,
        // Beta, from docs/protocols (not yet confirmed on a real bike).
        DomyosDriver.self, EchelonDriver.self, SportstechDriver.self, YesoulDriver.self,
        FitShowDriver.self, Schwinn170Driver.self, LifespanDriver.self, KeepDriver.self,
        SoleDriver.self, ToorxDriver.self, SportsplusDriver.self, SkandikaDriver.self, UltrasportDriver.self,
        PafersDriver.self, NautilusDriver.self, FlywheelDriver.self, MCFDriver.self, InspireDriver.self,
        ChronoDriver.self, VolavaDriver.self, XCXDriver.self, MePanelDriver.self, ApexDriver.self,
        HorizonGR7Driver.self, TechnogymDriver.self, CycleOpsDriver.self, BkoolDriver.self,
        KettlerC12Driver.self, NPECableDriver.self,
        FTMSDriver.self,
        CyclingPowerDriver.self, CadenceSensorDriver.self,
    ]

    static func driver(name: String, advertisedServices: [CBUUID]) -> BikeDriver.Type? {
        all.first { $0.matches(name: name, advertisedServices: advertisedServices) }
    }
}

extension Data {
    var hexString: String { map { String(format: "%02x", $0) }.joined(separator: " ") }
}
