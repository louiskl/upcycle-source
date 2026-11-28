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

    private var central: CBCentralManager!
    private var strap: CBPeripheral?

    override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: nil)
    }

    private func startScan() {
        guard central.state == .poweredOn else { return }
        statusText = String(localized: "Suche Herzfrequenzgurt…")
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
        log("found \(name)")
        central.stopScan()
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
        DispatchQueue.main.async {
            self.isConnected = false
            self.bpm = 0
            self.statusText = String(localized: "Gurt getrennt, suche erneut…")
        }
        startScan()
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        log("failed to connect: \(String(describing: error))")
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
