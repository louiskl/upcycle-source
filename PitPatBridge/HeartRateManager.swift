// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import Foundation
import CoreBluetooth

/// Connects to a standard Bluetooth heart rate strap (e.g. Polar H9) so the bridge can show
/// the rider's heart rate and forward it to MyWhoosh together with the bike data.
///
/// Uses the standard Heart Rate Service, so this works with any BLE strap, not just Polar.
/// Note that most straps (the H9 included) accept only ONE Bluetooth connection at a time -
/// pairing the strap directly to MyWhoosh as well will not work; let the bridge own it and
/// MyWhoosh picks the heart rate up from the bridge.
final class HeartRateManager: NSObject, ObservableObject {

    private static let heartRateServiceUUID = CBUUID(string: "180D")
    private static let heartRateMeasurementUUID = CBUUID(string: "2A37")

    @Published var bpm: Int = 0
    @Published var isConnected = false
    @Published var statusText = String(localized: "Kein Gurt verbunden")
    @Published var deviceName = ""

    /// Fires whenever a new reading arrives, so the FTMS side can pass it on.
    var onHeartRateUpdate: ((Int) -> Void)?

    struct Strap: Identifiable, Hashable { let id: UUID; let name: String }
    /// Straps seen since launch, for the picker.
    @Published var nearby: [Strap] = UserDefaults.standard.string(forKey: "hrStrapChoice").flatMap(UUID.init)
        .map { [Strap(id: $0, name: UserDefaults.standard.string(forKey: "hrStrapName") ?? "Gurt")] } ?? []
    static let noStrap = "none"
    /// nil = the first strap found (as before), `noStrap` = none, else that strap's id. A colleague's strap in the
    /// same room got connected instead of the rider's (Hannes, 15.12.2026).
    @Published var choice: String? = UserDefaults.standard.string(forKey: "hrStrapChoice") {
        didSet {
            UserDefaults.standard.set(choice, forKey: "hrStrapChoice")
            UserDefaults.standard.set(nearby.first { $0.id.uuidString == choice }?.name, forKey: "hrStrapName")
            if let strap, !wants(strap.identifier) { central.cancelPeripheralConnection(strap) }
            if strap == nil { startScan() }
        }
    }
    private var browsing = false

    private var central: CBCentralManager!
    private var strap: CBPeripheral?

    override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: nil)
    }

    private func wants(_ id: UUID) -> Bool { choice == nil || choice == id.uuidString }

    /// Picker open: list nearby straps even while one is connected or none is wanted.
    func browse(_ on: Bool) {
        browsing = on
        if on { startScan() } else if strap != nil || choice == Self.noStrap { central.stopScan() }
    }

    private func startScan() {
        guard central.state == .poweredOn else { return }
        guard choice != Self.noStrap || browsing else {
            central.stopScan()
            statusText = String(localized: "Kein Gurt verbunden")
            return
        }
        if strap != nil { return central.scanForPeripherals(withServices: [Self.heartRateServiceUUID], options: nil) }
        // The chosen strap: connect directly, iOS completes it once the strap is in reach.
        if let id = choice.flatMap(UUID.init), let p = central.retrievePeripherals(withIdentifiers: [id]).first {
            connect(p, name: nearby.first { $0.id == id }?.name ?? p.name ?? "Gurt")
            if browsing { central.scanForPeripherals(withServices: [Self.heartRateServiceUUID], options: nil) }
            return
        }
        statusText = choice == Self.noStrap ? String(localized: "Kein Gurt verbunden") : String(localized: "Suche Herzfrequenzgurt…")
        // Filtering by the standard HR service is safe here (unlike the bike, which advertises
        // a different UUID than it serves): every compliant strap advertises 0x180D.
        central.scanForPeripherals(withServices: [Self.heartRateServiceUUID], options: nil)
    }

    private func log(_ message: String) {
        print("[HR] \(message)")
    }
}

// MARK: - CBCentralManagerDelegate

extension HeartRateManager: CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard central.state == .poweredOn else {
            statusText = String(localized: "Bluetooth ist aus")
            return
        }
        startScan()
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let name = peripheral.name ?? (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? "Gurt"
        if !nearby.contains(where: { $0.id == peripheral.identifier }) {
            nearby.append(Strap(id: peripheral.identifier, name: name))
        }
        guard strap == nil, wants(peripheral.identifier) else { return }
        log("found \(name)")
        if !browsing { central.stopScan() }
        connect(peripheral, name: name)
    }

    private func connect(_ peripheral: CBPeripheral, name: String) {
        strap = peripheral
        peripheral.delegate = self
        DispatchQueue.main.async {
            self.deviceName = name
            self.statusText = String(localized: "Verbinde mit \(name)…")
        }
        central.connect(peripheral, options: nil)
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        log("connected")
        peripheral.discoverServices([Self.heartRateServiceUUID])
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        log("disconnected: \(String(describing: error))")
        strap = nil
        DispatchQueue.main.async {
            self.isConnected = false
            self.bpm = 0
            self.statusText = String(localized: "Gurt getrennt, suche erneut…")
        }
        startScan()
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        log("failed to connect: \(String(describing: error))")
        strap = nil
        startScan()
    }
}

// MARK: - CBPeripheralDelegate

extension HeartRateManager: CBPeripheralDelegate {
    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard let service = peripheral.services?.first(where: { $0.uuid == Self.heartRateServiceUUID }) else { return }
        peripheral.discoverCharacteristics([Self.heartRateMeasurementUUID], for: service)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard let characteristic = service.characteristics?
            .first(where: { $0.uuid == Self.heartRateMeasurementUUID }) else { return }
        peripheral.setNotifyValue(true, for: characteristic)
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic, error: Error?) {
        guard characteristic.isNotifying else { return }
        DispatchQueue.main.async {
            self.isConnected = true
            self.statusText = String(localized: "Gurt verbunden")
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard let data = characteristic.value, !data.isEmpty else { return }
        let bytes = [UInt8](data)
        // Heart Rate Measurement: bit 0 of the flags byte says whether the value that follows
        // is uint8 (0) or uint16 little-endian (1).
        let isWide = (bytes[0] & 0x01) != 0
        let value: Int
        if isWide {
            guard bytes.count >= 3 else { return }
            value = Int(bytes[1]) | (Int(bytes[2]) << 8)
        } else {
            guard bytes.count >= 2 else { return }
            value = Int(bytes[1])
        }
        DispatchQueue.main.async {
            self.bpm = value
            self.onHeartRateUpdate?(value)
        }
    }
}
