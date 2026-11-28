// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

// Simulated FTMS bike for testing Upcycle without hardware.
//
//   swift Tools/FTMSSimulator.swift
//
// Advertises as "UPCY-SIM" with the Fitness Machine Service (0x1826), sends Indoor Bike Data
// once a second (cadence ~85 rpm, speed, distance, resistance, measured power) and prints
// every Control Point command the app sends (request control, resistance, target power,
// simulation). Turn the real bike off while testing: the app connects to the first bike it finds.

import CoreBluetooth
import Foundation

final class Simulator: NSObject, CBPeripheralManagerDelegate {
    private var manager: CBPeripheralManager!
    private let feature = CBMutableCharacteristic(type: CBUUID(string: "2ACC"), properties: [.read], value: nil, permissions: [.readable])
    private let range = CBMutableCharacteristic(type: CBUUID(string: "2AD6"), properties: [.read], value: nil, permissions: [.readable])
    private let data = CBMutableCharacteristic(type: CBUUID(string: "2AD2"), properties: [.notify], value: nil, permissions: [.readable])
    private let control = CBMutableCharacteristic(type: CBUUID(string: "2AD9"), properties: [.write, .indicate], value: nil, permissions: [.writeable])

    private var level = 20.0            // device units, range 1...100
    private var targetPower: Int?       // ERG target if the app set one
    private var distance = 0.0
    private var hasControl = false

    override init() {
        super.init()
        manager = CBPeripheralManager(delegate: self, queue: nil)
    }

    func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) {
        guard peripheral.state == .poweredOn else { return print("Bluetooth state: \(peripheral.state.rawValue)") }
        let service = CBMutableService(type: CBUUID(string: "1826"), primary: true)
        service.characteristics = [feature, range, data, control]
        peripheral.add(service)
        peripheral.startAdvertising([CBAdvertisementDataLocalNameKey: "UPCY-SIM",
                                     CBAdvertisementDataServiceUUIDsKey: [CBUUID(string: "1826")]])
        print("Advertising as UPCY-SIM …")
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveRead request: CBATTRequest) {
        switch request.characteristic.uuid {
        case feature.uuid:
            // machine: cadence(1) | resistance(7) | power(14); target: resistance(2) | power(3) | simulation(13)
            let machine: UInt32 = 1 << 1 | 1 << 7 | 1 << 14
            let target: UInt32 = 1 << 2 | 1 << 3 | 1 << 13
            request.value = le32(machine) + le32(target)
        case range.uuid:
            request.value = le16(10) + le16(1000) + le16(10)   // 1.0 ... 100.0, step 1.0
        default:
            return peripheral.respond(to: request, withResult: .attributeNotFound)
        }
        peripheral.respond(to: request, withResult: .success)
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveWrite requests: [CBATTRequest]) {
        for r in requests where r.characteristic.uuid == control.uuid {
            let b = [UInt8](r.value ?? Data())
            guard let op = b.first else { continue }
            var result: UInt8 = 1
            switch op {
            case 0x00: hasControl = true; print("→ Request Control")
            case 0x07: print("→ Start/Resume")
            case 0x04 where b.count >= 2:
                level = Double(b[1]); targetPower = nil; print("→ Set Resistance \(b[1])")
            case 0x05 where b.count >= 3:
                targetPower = Int(Int16(bitPattern: UInt16(b[1]) | UInt16(b[2]) << 8)); print("→ ERG Target Power \(targetPower!) W")
            case 0x11 where b.count >= 5:
                let grade = Double(Int16(bitPattern: UInt16(b[3]) | UInt16(b[4]) << 8)) / 100
                level = min(max(20 + grade * 5, 1), 100); targetPower = nil
                print(String(format: "→ Simulation grade %.1f %% → level %.0f", grade, level))
            default:
                result = 2; print("→ op \(String(format: "%02x", op)) not supported")
            }
            peripheral.updateValue(Data([0x80, op, result]), for: control, onSubscribedCentrals: nil)
        }
        peripheral.respond(to: requests[0], withResult: .success)
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral, didSubscribeTo characteristic: CBCharacteristic) {
        print("App subscribed to \(characteristic.uuid)")
    }

    private func tick() {
        let cadence = 85.0 + Double.random(in: -3...3)
        let power = targetPower ?? Int(level * cadence * 0.03)
        let speed = cadence * 0.375
        distance += speed / 3.6
        // flags: cadence(2) | distance(4) | resistance(5) | power(6); speed present (bit 0 = 0)
        let flags: UInt16 = 1 << 2 | 1 << 4 | 1 << 5 | 1 << 6
        var p = le16(flags) + le16(UInt16(speed * 100)) + le16(UInt16(cadence * 2))
        let d = UInt32(distance)
        p += Data([UInt8(d & 0xff), UInt8(d >> 8 & 0xff), UInt8(d >> 16 & 0xff)])
        p += le16(UInt16(level)) + le16(UInt16(power))
        manager.updateValue(p, for: data, onSubscribedCentrals: nil)
    }

    private func le16(_ v: UInt16) -> Data { Data([UInt8(v & 0xff), UInt8(v >> 8)]) }
    private func le32(_ v: UInt32) -> Data { Data((0..<4).map { UInt8(truncatingIfNeeded: v >> (8 * $0)) }) }
}

setvbuf(stdout, nil, _IONBF, 0)
let simulator = Simulator()
RunLoop.main.run()
