// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import CoreBluetooth
import Foundation

/// Shared plumbing for the proprietary "serial over BLE" bikes (Domyos old, Echelon,
/// Sportstech, Yesoul old, FitShow, Lifespan, Keep, Schwinn 170/270): one service, one write
/// characteristic, notify characteristic(s), an init sequence and a poll. Every spec says the
/// same about pacing: one command in flight, the next after the bike answers or after 300 ms.
/// Commands longer than 20 bytes go out in 20-byte pieces (the bikes' console MCUs expect that).
///
/// Subclasses conform to `BikeDriver` themselves and override the hooks below.
class SerialBikeDriver: NSObject, CBPeripheralDelegate {
    struct GATT {
        /// nil = discover and use every service (Schwinn 170/270).
        var service: CBUUID?
        /// Characteristic used for writing; earlier entries win if several exist.
        var write: [CBUUID]
        /// Empty = subscribe every characteristic that can notify or indicate.
        var notify: [CBUUID]
    }

    class var gatt: GATT { fatalError("override gatt") }
    /// The GATT layout for this instance (override when it depends on the model).
    var activeGATT: GATT { type(of: self).gatt }
    class var pollInterval: TimeInterval { 1 }
    /// How often each init command is re-sent while unanswered (Domyos repeats until answered).
    class var initRetries: Int { 0 }

    let peripheral: CBPeripheral
    let events: BikeDriverEvents
    /// The last command written, so question/answer protocols (Lifespan) can match replies.
    private(set) var lastCommand: [UInt8]?

    private var writeChar: CBCharacteristic?
    /// Every characteristic found, for commands to a named one (PitPat treadmill unlock).
    private var characteristics: [CBUUID: CBCharacteristic] = [:]
    private typealias Command = (bytes: [UInt8], retries: Int, to: CBUUID?)
    private var queue: [Command] = []
    /// The command in flight and how often it may still be re-sent if unanswered.
    private var inFlight: Command?
    private var waitToken = 0
    private var waiting = false
    private var pollTimer: Timer?
    private var isReady = false

    required init(peripheral: CBPeripheral, events: BikeDriverEvents) {
        self.peripheral = peripheral
        self.events = events
        super.init()
        peripheral.delegate = self
    }

    deinit { pollTimer?.invalidate() }

    // MARK: - Hooks

    /// Sent once notifications are on.
    var initSequence: [[UInt8]] { [] }
    /// Called every `pollInterval` while nothing is queued.
    func poll() -> [UInt8]? { nil }
    /// One notification from the bike.
    func received(_ data: Data) {}
    /// Same, with the characteristic it came on (drivers that listen on several).
    func received(_ data: Data, from characteristic: CBUUID) { received(data) }
    /// UUID of the characteristic we write to, once found.
    var writeCharacteristicUUID: CBUUID? { writeChar?.uuid }
    /// Whether a notification answers the command in flight (Domyos: only length ≠ 20 does).
    func isAnswer(_ data: Data) -> Bool { true }

    // MARK: - BikeDriver defaults

    func start() {
        peripheral.discoverServices(activeGATT.service.map { [$0] })
    }

    func tick(targetLevel: UInt8) {}
    func setLevel(_ level: UInt8) {}
    func setTargetPower(_ watts: Int) -> Bool { false }

    // MARK: - Writing

    /// Queues a command. `retries` > 0: re-send it while the bike doesn't answer within 300 ms.
    /// `to`: a named characteristic instead of the write one; dropped if the machine doesn't have it.
    func send(_ bytes: [UInt8], retries: Int = 0, to: CBUUID? = nil) {
        queue.append((bytes, retries, to))
        pump()
    }

    private func pump() {
        guard !waiting, !queue.isEmpty, writeChar != nil else { return }
        let item = queue.removeFirst()
        guard let writeChar = item.to.map({ characteristics[$0] }) ?? writeChar else {
            events.log("command for missing \(item.to?.uuidString ?? "-") dropped")
            return pump()
        }
        inFlight = item
        let bytes = item.bytes
        lastCommand = bytes
        let type: CBCharacteristicWriteType = writeChar.properties.contains(.writeWithoutResponse)
            ? .withoutResponse : .withResponse
        for chunk in stride(from: 0, to: bytes.count, by: 20) {
            peripheral.writeValue(Data(bytes[chunk..<min(chunk + 20, bytes.count)]), for: writeChar, type: type)
        }
        waiting = true
        waitToken += 1
        let token = waitToken
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            guard let self, self.waitToken == token else { return }
            self.waiting = false
            if let unanswered = self.inFlight, unanswered.retries > 0 {
                self.queue.insert((unanswered.bytes, unanswered.retries - 1, unanswered.to), at: 0)
            }
            self.inFlight = nil
            self.pump()
        }
    }

    private func becomeReady() {
        guard !isReady else { return }
        isReady = true
        initSequence.forEach { send($0, retries: type(of: self).initRetries) }
        events.ready()
        pollTimer = Timer.scheduledTimer(withTimeInterval: type(of: self).pollInterval, repeats: true) { [weak self] _ in
            guard let self, self.queue.isEmpty, !self.waiting, let p = self.poll() else { return }
            self.send(p)
        }
    }

    // MARK: - CBPeripheralDelegate

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        let wanted = activeGATT.service
        let services = (peripheral.services ?? []).filter { wanted == nil || $0.uuid == wanted }
        if services.isEmpty {
            events.log("service \(wanted?.uuidString ?? "-") missing: \(peripheral.services?.map(\.uuid.uuidString) ?? [])")
        }
        services.forEach { peripheral.discoverCharacteristics(nil, for: $0) }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        let gatt = activeGATT
        Self.logLayoutOnce(peripheral, service)
        for c in service.characteristics ?? [] {
            characteristics[c.uuid] = c
            if let rank = gatt.write.firstIndex(of: c.uuid),
               writeChar.flatMap({ gatt.write.firstIndex(of: $0.uuid) }).map({ rank < $0 }) ?? true {
                writeChar = c
            }
            let notifies = gatt.notify.isEmpty
                ? !c.properties.isDisjoint(with: [.notify, .indicate])
                : gatt.notify.contains(c.uuid)
            if notifies { peripheral.setNotifyValue(true, for: c) }
        }
        pump()
    }

    /// What the machine offers (services, characteristics, w = write, n = notify), once per machine and launch, so
    /// "Report a problem" shows why a connected machine sends nothing (Finnlo "TC174", 11.12.2026).
    private static var loggedLayouts = Set<String>()
    private static func logLayoutOnce(_ peripheral: CBPeripheral, _ service: CBService) {
        let key = "\(peripheral.identifier) \(service.uuid)"
        guard loggedLayouts.insert(key).inserted else { return }
        let chars = (service.characteristics ?? []).map { c in
            let p = c.properties
            return c.uuid.uuidString + (p.isDisjoint(with: [.write, .writeWithoutResponse]) ? "" : " w")
                + (p.isDisjoint(with: [.notify, .indicate]) ? "" : " n")
        }
        EventLog.add("Dienst \(service.uuid.uuidString): \(chars.joined(separator: ", "))")
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateNotificationStateFor characteristic: CBCharacteristic,
                    error: Error?) {
        if let error { EventLog.add("Abo \(characteristic.uuid.uuidString) fehlgeschlagen: \(error.localizedDescription)") }
        if characteristic.isNotifying { becomeReady() }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard let data = characteristic.value else { return }
        if Self.loggedLayouts.insert("\(peripheral.identifier) first \(characteristic.uuid)").inserted {
            EventLog.add("Erstes Paket von \(characteristic.uuid.uuidString) (\(data.count) B)")
        }
        events.raw(data)
        // An answer frees the line for the next command.
        if isAnswer(data) {
            waiting = false
            waitToken += 1
            inFlight = nil
        }
        received(data, from: characteristic.uuid)
        pump()
    }
}

// MARK: - Shared helpers (pure)

extension Array where Element == UInt8 {
    /// Sum of all bytes mod 256 (Domyos, Echelon, Sportstech).
    var sum8: UInt8 { reduce(0, &+) }
    /// The frame with its sum checksum appended.
    var withSum8: [UInt8] { self + [sum8] }
    /// XOR of all bytes (FitShow).
    var xor8: UInt8 { reduce(0, ^) }
}

extension Data {
    func u16be(_ i: Int) -> Int { Int(self[startIndex + i]) << 8 | Int(self[startIndex + i + 1]) }
    func u16le(_ i: Int) -> Int { Int(self[startIndex + i]) | Int(self[startIndex + i + 1]) << 8 }
    func s16le(_ i: Int) -> Int { Int(Int16(bitPattern: UInt16(u16le(i)))) }
    func u32le(_ i: Int) -> Int { u16le(i) | u16le(i + 2) << 16 }
    func byte(_ i: Int) -> Int { Int(self[startIndex + i]) }
    /// Packed BCD byte: 0x45 → 45.
    func bcd(_ i: Int) -> Int { (byte(i) >> 4) * 10 + (byte(i) & 0x0F) }
}

extension String {
    /// Upper-cased name starts with any of these.
    func hasAnyPrefix(_ prefixes: [String]) -> Bool { prefixes.contains(where: uppercased().hasPrefix) }
}

enum BikeLevels {
    /// App level 1...32 ↔ a bike's own range `lo...hi`, linear (same mapping as FTMS).
    static func device(_ app: UInt8, lo: Int, hi: Int) -> Int {
        Int(FTMSResistanceRange(min: Double(lo), max: Double(hi), step: 1)
            .deviceValue(forAppLevel: app, appMax: BikeManager.maxResistance))
    }

    static func app(_ device: Int, lo: Int, hi: Int) -> UInt8 {
        // Clamp first: the FTMS mapper treats values far above the range as ×10.
        let v = Swift.min(Swift.max(device, lo), hi)
        return FTMSResistanceRange(min: Double(lo), max: Double(hi), step: 1)
            .appLevel(forDeviceValue: Double(v), appMax: BikeManager.maxResistance)
    }

    /// Bikes without a speed sensor (Echelon, Yesoul spec): km/h from cadence.
    static func speed(cadence: Int) -> Double { 0.37497622 * Double(cadence) }
}
