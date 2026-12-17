// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import CoreBluetooth
import Foundation

/// A cadence sensor and/or power meter next to the bike, like QZ's "cadence sensor" / "power sensor" settings:
/// the bike stays connected for everything else, cadence and watts come from the sensor while it sends.
/// Own central, so the bike connection is never touched. Nothing happens until the rider picks a sensor.
final class ExtraSensors: NSObject, ObservableObject {
    static let shared = ExtraSensors()

    enum Kind: String { case cadence, power }

    struct Found: Identifiable, Equatable {
        let id: UUID
        let name: String
        let kinds: Set<Kind>
    }

    @Published private(set) var found: [Found] = []
    @Published private(set) var connected: Set<UUID> = []

    static let cscService = CBUUID(string: "1816")
    static let cpsService = CBUUID(string: "1818")

    private var central: CBCentralManager?
    private var peripherals: [UUID: CBPeripheral] = [:]
    private var scanning = false
    private var cadenceTracker = CadenceTracker()
    private var powerCadenceTracker = CadenceTracker()
    private(set) var lastCadence: (rpm: Int, at: Date)?
    private(set) var lastPower: (watts: Int, at: Date)?

    // MARK: Choice (per role, remembered)

    static func selected(_ kind: Kind) -> UUID? {
        UserDefaults.standard.string(forKey: "extraSensor.\(kind.rawValue)").flatMap(UUID.init(uuidString:))
    }
    static func selectedName(_ kind: Kind) -> String? {
        UserDefaults.standard.string(forKey: "extraSensorName.\(kind.rawValue)")
    }
    var isActive: Bool { Self.selected(.cadence) != nil || Self.selected(.power) != nil }

    func select(_ sensor: Found?, as kind: Kind) {
        UserDefaults.standard.set(sensor?.id.uuidString, forKey: "extraSensor.\(kind.rawValue)")
        UserDefaults.standard.set(sensor?.name, forKey: "extraSensorName.\(kind.rawValue)")
        if kind == .cadence { lastCadence = nil } else { lastPower = nil }
        EventLog.add("Zusatz-Sensor \(kind == .cadence ? "Trittfrequenz" : "Leistung"): \(sensor?.name ?? "keiner")")
        objectWillChange.send()
        reconcile()
    }

    /// Start once at launch: connects remembered sensors, does nothing if none is picked.
    func start() {
        guard isActive else { return }
        ensureCentral()
        reconcile()
    }

    /// While the picker is open: look for sensors.
    func scan() {
        scanning = true
        ensureCentral()
        if central?.state == .poweredOn {
            central?.scanForPeripherals(withServices: [Self.cscService, Self.cpsService],
                                        options: [CBCentralManagerScanOptionAllowDuplicatesKey: false])
        }
    }

    func stopScan() {
        scanning = false
        central?.stopScan()
    }

    // MARK: Values for BikeManager

    /// Fresh sensor values replace the bike's (QZ does the same). 3 s without news = back to the bike's.
    func merged(_ reading: BikeReading, now: Date = Date()) -> BikeReading {
        guard isActive else { return reading }
        cadenceTracker.expire(now: now)
        powerCadenceTracker.expire(now: now)
        return Self.merge(reading,
                          cadence: lastCadence.flatMap { now.timeIntervalSince($0.at) < 3 ? $0.rpm : nil },
                          watts: lastPower.flatMap { now.timeIntervalSince($0.at) < 3 ? $0.watts : nil })
    }

    var hasFreshPower: Bool { lastPower.map { Date().timeIntervalSince($0.at) < 3 } ?? false }

    static func merge(_ r: BikeReading, cadence: Int?, watts: Int?) -> BikeReading {
        var r = r
        if let cadence { r.cadence = cadence }
        if let watts { r.watts = watts }
        return r
    }

    var reportLine: String {
        let parts = [Kind.cadence, .power].compactMap { k -> String? in
            guard let id = Self.selected(k) else { return nil }
            let state = connected.contains(id) ? "verbunden" : "nicht verbunden"
            return "\(k == .cadence ? "Trittfrequenz" : "Leistung"): \(Self.selectedName(k) ?? "?") (\(state))"
        }
        return parts.isEmpty ? "–" : parts.joined(separator: " · ")
    }

    // MARK: Internals

    private func ensureCentral() {
        if central == nil { central = CBCentralManager(delegate: self, queue: nil) }
    }

    private func reconcile() {
        guard let central, central.state == .poweredOn else { return }
        let wanted = Set([Self.selected(.cadence), Self.selected(.power)].compactMap { $0 })
        for (id, p) in peripherals where !wanted.contains(id) {
            central.cancelPeripheralConnection(p)
            peripherals[id] = nil
        }
        for p in central.retrievePeripherals(withIdentifiers: Array(wanted)) where peripherals[p.identifier] == nil {
            peripherals[p.identifier] = p
            p.delegate = self
            central.connect(p, options: nil)
        }
    }

    private func handle(_ data: Data, from characteristic: CBUUID, peripheral: UUID) {
        let now = Date()
        switch characteristic {
        case CBUUID(string: "2A5B") where Self.selected(.cadence) == peripheral:
            guard let m = CyclingParser.speedCadence(data), let rev = m.crank ?? m.wheel else { return }
            cadenceTracker.update(rev, ticksPerSecond: 1024, now: now)
            lastCadence = (cadenceTracker.rpm, now)
        case CBUUID(string: "2A63"):
            guard let m = CyclingParser.power(data) else { return }
            if Self.selected(.power) == peripheral { lastPower = (m.power, now) }
            // A power meter with crank data also gives cadence, unless a cadence sensor is picked.
            if let crank = m.crank, Self.selected(.cadence) == nil || Self.selected(.cadence) == peripheral {
                powerCadenceTracker.update(crank, ticksPerSecond: 1024, now: now)
                lastCadence = (powerCadenceTracker.rpm, now)
            }
        default:
            return
        }
    }
}

extension ExtraSensors: CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard central.state == .poweredOn else { return }
        reconcile()
        if scanning { scan() }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let services = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []
        var kinds = Set<Kind>()
        if services.contains(Self.cscService) { kinds.insert(.cadence) }
        if services.contains(Self.cpsService) { kinds.insert(.power); kinds.insert(.cadence) }
        guard !kinds.isEmpty else { return }
        let name = peripheral.name ?? advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? "(unbenannt)"
        guard !found.contains(where: { $0.id == peripheral.identifier }) else { return }
        found.append(Found(id: peripheral.identifier, name: name, kinds: kinds))
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        EventLog.add("Zusatz-Sensor verbunden: \(peripheral.name ?? "?")")
        connected.insert(peripheral.identifier)
        peripheral.discoverServices([Self.cscService, Self.cpsService])
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        connected.remove(peripheral.identifier)
        // Still wanted: connect again when it's back (a pending connect doesn't time out).
        if peripherals[peripheral.identifier] != nil { central.connect(peripheral, options: nil) }
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        if peripherals[peripheral.identifier] != nil { central.connect(peripheral, options: nil) }
    }
}

extension ExtraSensors: CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        for s in peripheral.services ?? [] {
            peripheral.discoverCharacteristics([CBUUID(string: "2A5B"), CBUUID(string: "2A63")], for: s)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        for c in service.characteristics ?? [] where c.properties.contains(.notify) {
            peripheral.setNotifyValue(true, for: c)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard let data = characteristic.value else { return }
        handle(data, from: characteristic.uuid, peripheral: peripheral.identifier)
    }
}
