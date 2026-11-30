// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import CoreBluetooth
import Foundation

/// DeerRun S500 / PitPat bikes: proprietary protocol on service FBB0. Verified on a real bike.
///
/// Quirks (all confirmed with our own logs):
/// - advertises FBA0 while scanning, but serves FBB0 once connected;
/// - only reports *fresh* cadence after a "set resistance" command - a plain poll returns
///   stale values - so every tick re-sends the current level;
/// - the very first command must be the poll, or the notify channel never starts sending
///   telemetry;
/// - has no power meter: bytes 23-24 are speed, not watts.
final class PitPatDriver: NSObject, BikeDriver {
    static let displayName = "PitPat / DeerRun"
    static let isBeta = false

    private static let advertisedServiceUUID = CBUUID(string: "FBA0")
    private static let serviceUUID = CBUUID(string: "FBB0")
    private static let writeCharUUID = CBUUID(string: "FBB1")
    private static let notifyCharUUID = CBUUID(string: "FBB2")
    /// The bike's own resistance scale happens to be the app scale.
    private static let maxLevel: UInt8 = 32

    static func matches(name: String, advertisedServices: [CBUUID]) -> Bool {
        name.uppercased().contains("PITPAT")
            || advertisedServices.contains(advertisedServiceUUID)
            || advertisedServices.contains(serviceUUID)
    }

    let capabilities = BikeCapabilities(measuresPower: false, canSetResistance: true, canSetTargetPower: false)

    private let peripheral: CBPeripheral
    private let events: BikeDriverEvents
    private var writeChar: CBCharacteristic?
    private var hasPolledOnce = false

    init(peripheral: CBPeripheral, events: BikeDriverEvents) {
        self.peripheral = peripheral
        self.events = events
        super.init()
        peripheral.delegate = self
    }

    func start() {
        peripheral.discoverServices(nil)
    }

    func tick(targetLevel: UInt8) {
        if !hasPolledOnce {
            hasPolledOnce = true
            write([0x6a, 0x05, 0xfd, 0xf8, 0x43], label: "poll")
        } else {
            write(Self.resistanceCommand(targetLevel), label: "force resistance \(targetLevel)")
        }
    }

    /// The next tick sends it anyway (once a second), which also keeps telemetry fresh.
    func setLevel(_ level: UInt8) {}

    func setTargetPower(_ watts: Int) -> Bool { false }

    // MARK: - Protocol

    /// `6a 06 51 82 01 <level> <crc> 43`, crc = 0xD4 ^ level. Level clamped to 1...32: the
    /// bike reports 0 right after connecting, which it doesn't accept back.
    static func resistanceCommand(_ level: UInt8) -> [UInt8] {
        let safe = min(max(level, 1), maxLevel)
        return [0x6a, 0x06, 0x51, 0x82, 0x01, safe, 0xD4 ^ safe, 0x43]
    }

    /// Telemetry is exactly 30 bytes; shorter packets on the same channel are command acks.
    /// Byte 5 = level, 23-24 = speed (BE, 0.1 km/h), 25 = cadence (verified on hardware).
    /// No distance: bytes 7-8 were assumed to be an odometer, but on a real S500 they stayed at
    /// 0-1 for a whole ride. The manager integrates the (verified) speed instead.
    /// Unverified reading of a stopped bike after a ride (Build 12, 30.11.2026):
    /// `6a 1c b0 02 16 0c 00 00 00 91 00 06 00 69 00 00 00 a2 00 … 01 e9 43` - BE 8-9 = 145 (seconds?),
    /// 10-11 = 6 (kcal?), 12-13 = 105 (distance in 10 m?), 16-17 = 162 (crank revolutions?).
    static func parse(_ data: Data) -> BikeReading? {
        guard data.count == 30 else { return nil }
        let b = [UInt8](data)
        return BikeReading(
            cadence: Int(b[25]),
            watts: nil,
            speedKmh: Double(Int(b[23]) << 8 | Int(b[24])) / 10,
            level: b[5],
            distanceKm: nil)
    }

    private func write(_ bytes: [UInt8], label: String) {
        guard let writeChar else { return events.log("write(\(label)) skipped: not ready") }
        let type: CBCharacteristicWriteType = writeChar.properties.contains(.writeWithoutResponse)
            ? .withoutResponse : .withResponse
        peripheral.writeValue(Data(bytes), for: writeChar, type: type)
    }

    // MARK: - CBPeripheralDelegate

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        events.log("Dienste: \(peripheral.services?.map(\.uuid.uuidString) ?? [])")
        guard let service = peripheral.services?.first(where: { $0.uuid == Self.serviceUUID }) else {
            return events.log("FBB0 not found: \(peripheral.services?.map(\.uuid.uuidString) ?? [])")
        }
        peripheral.discoverCharacteristics(nil, for: service)
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        for c in service.characteristics ?? [] {
            if c.uuid == Self.writeCharUUID { writeChar = c }
            if c.uuid == Self.notifyCharUUID { peripheral.setNotifyValue(true, for: c) }
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic,
                    error: Error?) {
        guard characteristic.uuid == Self.notifyCharUUID, characteristic.isNotifying else { return }
        events.ready()
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard characteristic.uuid == Self.notifyCharUUID, let data = characteristic.value else { return }
        events.raw(data)
        if let reading = Self.parse(data) { events.reading(reading) }
    }
}
