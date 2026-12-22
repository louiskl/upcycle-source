// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import Foundation
import CoreBluetooth
import UpcycleCore

/// Acts as a standard Bluetooth smart trainer so MyWhoosh (or Zwift, or any other
/// FTMS-compatible app) can connect to it directly, while we translate everything to/from
/// the bike's real proprietary protocol behind the scenes.
///
/// Exposes BOTH of the services real trainers expose, because apps differ in which one they
/// trust for which metric:
///  - Fitness Machine Service (0x1826): speed/cadence/distance/power + the control point that
///    lets the app set resistance or simulate a road grade.
///  - Cycling Power Service (0x1818): instantaneous power + crank revolutions. Many cycling
///    apps read power from here in preference to FTMS, and qdomyos-zwift advertises it too
///    (confirmed from its own service dump: 1826 + 1818 + 1816).
final class FTMSPeripheralManager: NSObject, ObservableObject {

    // MARK: - Standard Bluetooth SIG UUIDs

    private static let fitnessMachineServiceUUID = CBUUID(string: "1826")
    private static let fitnessMachineFeatureUUID = CBUUID(string: "2ACC")
    private static let indoorBikeDataUUID = CBUUID(string: "2AD2")
    private static let trainingStatusUUID = CBUUID(string: "2AD3")
    private static let supportedResistanceRangeUUID = CBUUID(string: "2AD6")
    private static let supportedPowerRangeUUID = CBUUID(string: "2AD8")
    private static let controlPointUUID = CBUUID(string: "2AD9")

    private static let cyclingPowerServiceUUID = CBUUID(string: "1818")
    private static let cyclingPowerMeasurementUUID = CBUUID(string: "2A63")
    private static let cyclingPowerFeatureUUID = CBUUID(string: "2A65")
    private static let sensorLocationUUID = CBUUID(string: "2A5D")

    private static let heartRateServiceUUID = CBUUID(string: "180D")
    private static let heartRateMeasurementUUID = CBUUID(string: "2A37")

    // Treadmill: also a running sensor (Running Speed and Cadence) for running apps.
    private static let runningServiceUUID = CBUUID(string: "1814")
    private static let rscMeasurementUUID = CBUUID(string: "2A53")
    private static let rscFeatureUUID = CBUUID(string: "2A54")
    // Treadmill and rower data in the FTMS service (as QZ): running/rowing modes of apps pick what they understand.
    private static let treadmillDataUUID = CBUUID(string: "2ACD")
    private static let rowerDataUUID = CBUUID(string: "2AD1")
    private static let inclinationRangeUUID = CBUUID(string: "2AD5")

    private var expectedServiceCount: Int { Self.garminMode ? 1 : Self.noHeartRate ? 3 : 4 }
    /// Garmin watches pair "Upcycle Bike" as a heart rate sensor when it offers several services; in this mode the
    /// bridge offers only Cycling Power, like a plain power meter (Bodytone SMB1 + fenix, 13.12.2026). Off: unchanged.
    static var garminMode: Bool { UserDefaults.standard.bool(forKey: "bridgeGarminMode") }
    /// iConsole+ consoles subscribe to the bridge's heart rate and then send no FTMS data on that connection; on every
    /// connection without that subscription data came (Hero iConsole+0406 18.12. 19:03/19:14, Wilfried iConsole+0169
    /// 15.12. 17:08). Set once such a console stayed silent (BikeManager): the bridge offers no heart rate from then on.
    static let noHeartRateKey = "bridgeNoHeartRate"
    static var noHeartRate: Bool { UserDefaults.standard.bool(forKey: noHeartRateKey) }
    var heartRateSubscribed: Bool { subscribedChannels.contains("Puls") }
    func dropHeartRate() {
        UserDefaults.standard.set(true, forKey: Self.noHeartRateKey)
        subscribedChannels.removeAll { $0 == "Puls" }
        restart()
    }
    /// Services in the advertisement. Without the heart rate flag exactly as before.
    static func advertisedServices(garmin: Bool, noHeartRate: Bool, treadmill: Bool) -> [CBUUID] {
        if garmin { return [cyclingPowerServiceUUID] }
        return [fitnessMachineServiceUUID, cyclingPowerServiceUUID] + (noHeartRate ? [] : [heartRateServiceUUID])
            + (treadmill ? [runningServiceUUID] : [])
    }

    /// Re-publishes the services, e.g. after the Garmin mode changed.
    func restart() {
        guard peripheralManager.state == .poweredOn else { return }
        peripheralManager.stopAdvertising()
        peripheralManager.removeAllServices()
        setupServices()
    }

    /// Real trainers stream at a steady 1-4 Hz. We notify on our own clock rather than only
    /// when a bike packet happens to arrive, so a hiccup on the bike side can never stall the
    /// stream the training app sees.
    private static let notifyInterval: TimeInterval = 0.5

    // MARK: - Published state (also drives the on-screen diagnostics)

    @Published var isAdvertising = false
    @Published var subscriberCount = 0
    /// A ride app subscribed at least once on this device: only then the home orb pulses for it.
    static let everUsedKey = "bridgeEverUsed"
    @Published var notificationsSent = 0
    @Published var notificationsDropped = 0
    @Published var heartRateSent = 0
    @Published var lastControlPointCommand = "–"
    /// Human-readable list of which data channels a central actually subscribed to, so it's
    /// visible whether e.g. the heart rate channel was picked up as well as the bike data.
    @Published var subscribedChannels: [String] = []

    /// Called when MyWhoosh asks to change resistance/simulated grade. Wired up to
    /// BikeManager.requestResistance by the app.
    var onResistanceLevelRequested: ((UInt8) -> Void)?
    /// Zwift/MyWhoosh ERG: hold this power. Set → the app regulates continuously; unset →
    /// one-off level estimate below.
    var onTargetPowerRequested: ((Int) -> Void)?
    /// A running app set the hill (treadmill only; the belt speed is never taken from an app).
    var onInclineRequested: ((Double) -> Void)?

    private var peripheralManager: CBPeripheralManager!
    private var indoorBikeDataChar: CBMutableCharacteristic?
    private var controlPointChar: CBMutableCharacteristic?
    private var cyclingPowerMeasurementChar: CBMutableCharacteristic?
    private var trainingStatusChar: CBMutableCharacteristic?
    private var heartRateMeasurementChar: CBMutableCharacteristic?
    private var rscMeasurementChar: CBMutableCharacteristic?
    private var treadmillDataChar: CBMutableCharacteristic?
    private var rowerDataChar: CBMutableCharacteristic?
    /// The connected machine. A treadmill also sends Treadmill Data and the running sensor, which is only then
    /// advertised (so a bike's advertisement stays exactly as before); a rower sends Rower Data.
    var equipment = Equipment.bike {
        didSet {
            guard equipment != oldValue, peripheralManager.isAdvertising else { return }
            peripheralManager.stopAdvertising()
            beginAdvertising()
        }
    }
    private var treadmill: Bool { equipment == .treadmill }
    var incline = 0.0
    var inclineMax = 15.0

    private var coreKind: UpcycleCore.Equipment {
        switch equipment {
        case .bike: .bike
        case .treadmill: .treadmill
        case .rower: .rower
        case .elliptical: .elliptical
        }
    }

    private var servicesAdded = 0
    private var notifyTimer: Timer?

    /// Latest values from the bike, re-sent on every notify tick.
    private var latestCadence = 0
    private var latestWatts = 0
    private var latestSpeedKmh: Double = 0
    private var latestDistanceKm: Double = 0
    private var latestHeartRate = 0

    /// Cycling Power Measurement needs a monotonically increasing crank counter plus the
    /// timestamp of the last crank event (1/1024 s units), which we derive from cadence.
    private var cumulativeCrankRevs: UInt16 = 0
    private var lastCrankEventTime: UInt16 = 0
    private var crankFraction: Double = 0

    /// If CoreBluetooth's notify queue is full, updateValue returns false and the payload is
    /// dropped. We stash the most recent payload per characteristic and resend it from
    /// peripheralManagerIsReady. Keyed by characteristic so a busy queue can't systematically
    /// starve whichever channel happens to be sent last in a tick - which is exactly what was
    /// happening to heart rate.
    private var pendingPayloads: [CBUUID: Data] = [:]

    override init() {
        super.init()
        peripheralManager = CBPeripheralManager(delegate: self, queue: nil)
        #if DEBUG
        // Store screenshots: show the bridge as connected (the simulator has no Bluetooth).
        if ProcessInfo.processInfo.arguments.contains("-shotBridge") { subscriberCount = 1 }
        #endif
    }

    // MARK: - Telemetry in from the bike

    func updateIndoorBikeData(cadence: Int, watts: Int, speedKmh: Double, distanceKm: Double) {
        latestCadence = cadence
        // Already modelled from resistance x cadence in BikeManager - the bike itself
        // reports no usable power figure.
        latestWatts = watts
        latestSpeedKmh = speedKmh
        latestDistanceKm = distanceKm
    }

    func updateHeartRate(_ bpm: Int) {
        latestHeartRate = bpm
    }

    // MARK: - Notify loop

    private func startNotifyLoop() {
        notifyTimer?.invalidate()
        notifyTimer = Timer.scheduledTimer(withTimeInterval: Self.notifyInterval, repeats: true) { [weak self] _ in
            self?.notifyTick()
        }
    }

    private func notifyTick() {
        advanceCrankCounter()
        // Heart rate goes first: it is the cheapest packet and the one a central is most
        // likely to give up on if it arrives irregularly.
        sendHeartRateMeasurement()
        sendIndoorBikeData()
        sendCyclingPowerMeasurement()
        if treadmill, let rscMeasurementChar {
            let payload = FtmsBridge.shared.runningSpeedCadence(speedKmh: latestSpeedKmh, cadence: Int32(latestCadence),
                                                                distanceKm: latestDistanceKm).data
            _ = send(payload, on: rscMeasurementChar)
            if let treadmillDataChar {
                send(FtmsBridge.shared.treadmillData(speedKmh: latestSpeedKmh, distanceKm: latestDistanceKm,
                                                     inclinePercent: incline, heartRate: Int32(latestHeartRate)).data, on: treadmillDataChar)
            }
        }
        if equipment == .rower, let rowerDataChar {
            // Stroke count from the stroke rate (the crank counter counts the same way).
            send(FtmsBridge.shared.rowerData(strokeRate: Int32(latestCadence), strokes: Int32(cumulativeCrankRevs),
                                             distanceKm: latestDistanceKm, speedKmh: latestSpeedKmh, watts: Int32(latestWatts),
                                             heartRate: Int32(latestHeartRate)).data, on: rowerDataChar)
        }
    }

    private func sendHeartRateMeasurement() {
        guard let characteristic = heartRateMeasurementChar,
              subscriberCount > 0,
              latestHeartRate > 0 else { return }
        // Flags byte 0x00 = uint8 heart rate value follows.
        let payload = Data([0x00, UInt8(clamping: latestHeartRate)])
        if send(payload, on: characteristic) {
            DispatchQueue.main.async { self.heartRateSent += 1 }
        }
    }

    /// Single funnel for every notification, so failures are always retried rather than
    /// silently dropped.
    @discardableResult
    private func send(_ payload: Data, on characteristic: CBMutableCharacteristic) -> Bool {
        if peripheralManager.updateValue(payload, for: characteristic, onSubscribedCentrals: nil) {
            pendingPayloads[characteristic.uuid] = nil
            return true
        }
        pendingPayloads[characteristic.uuid] = payload
        return false
    }

    /// Advances the crank revolution counter by however many revolutions the current cadence
    /// implies for one notify interval, and moves the "last crank event" timestamp with it.
    private func advanceCrankCounter() {
        guard latestCadence > 0 else { return }
        let revsThisTick = Double(latestCadence) / 60.0 * Self.notifyInterval
        crankFraction += revsThisTick
        let wholeRevs = Int(crankFraction)
        guard wholeRevs > 0 else { return }
        crankFraction -= Double(wholeRevs)
        cumulativeCrankRevs = cumulativeCrankRevs &+ UInt16(wholeRevs)
        // 1024 ticks per second; time for `wholeRevs` revolutions at the current cadence.
        let secondsPerRev = 60.0 / Double(latestCadence)
        let ticks = UInt16(clamping: Int((secondsPerRev * Double(wholeRevs) * 1024.0).rounded()))
        lastCrankEventTime = lastCrankEventTime &+ ticks
    }

    private func sendIndoorBikeData() {
        guard let characteristic = indoorBikeDataChar, subscriberCount > 0 else { return }

        // Flags (uint16). Bit 0 is "More Data" and is INVERTED: 0 means Instantaneous Speed
        // IS present. Bit 2 = Instantaneous Cadence, bit 4 = Total Distance,
        // bit 6 = Instantaneous Power, bit 9 = Heart Rate.
        let includeHeartRate = latestHeartRate > 0
        var flags: UInt16 = 0
        flags |= 1 << 2
        flags |= 1 << 4
        flags |= 1 << 6
        if includeHeartRate { flags |= 1 << 9 }

        var payload = Data()
        payload.append(uint16: flags)
        // Instantaneous Speed: uint16, 0.01 km/h resolution.
        payload.append(uint16: UInt16(clamping: Int((latestSpeedKmh * 100.0).rounded())))
        // Instantaneous Cadence: uint16, 0.5 rpm resolution (i.e. rpm * 2).
        payload.append(uint16: UInt16(clamping: latestCadence * 2))
        // Total Distance: uint24, 1 metre resolution.
        payload.append(uint24: UInt32(clamping: Int((latestDistanceKm * 1000.0).rounded())))
        // Instantaneous Power: sint16, 1 watt resolution.
        payload.append(int16: Int16(clamping: latestWatts))
        // Heart Rate: uint8 bpm. Must come after the power fields, per the field order in
        // the FTMS spec.
        if includeHeartRate {
            payload.append(UInt8(clamping: latestHeartRate))
        }

        if send(payload, on: characteristic) {
            DispatchQueue.main.async { self.notificationsSent += 1 }
        } else {
            DispatchQueue.main.async { self.notificationsDropped += 1 }
        }
    }

    private func sendCyclingPowerMeasurement() {
        guard let characteristic = cyclingPowerMeasurementChar, subscriberCount > 0 else { return }
        send(cyclingPowerPayload, on: characteristic)
    }

    private var cyclingPowerPayload: Data {
        // Flags (uint16), bit 5 = Crank Revolution Data present.
        var payload = Data()
        payload.append(uint16: 1 << 5)
        payload.append(int16: Int16(clamping: latestWatts))
        payload.append(uint16: cumulativeCrankRevs)
        payload.append(uint16: lastCrankEventTime)
        return payload
    }

    // MARK: - GATT setup

    /// Advertising only starts once CoreBluetooth confirms BOTH services were actually added;
    /// advertising before the GATT database is ready lets a central connect and then find
    /// nothing usable.
    private func setupServices() {
        servicesAdded = 0

        // ---- Fitness Machine Service (0x1826) ----
        let feature = CBMutableCharacteristic(
            type: Self.fitnessMachineFeatureUUID,
            properties: [.read], value: nil, permissions: [.readable])

        let indoorBikeData = CBMutableCharacteristic(
            type: Self.indoorBikeDataUUID,
            properties: [.notify], value: nil, permissions: [])
        indoorBikeDataChar = indoorBikeData

        let controlPoint = CBMutableCharacteristic(
            type: Self.controlPointUUID,
            properties: [.write, .indicate], value: nil, permissions: [.writeable])
        controlPointChar = controlPoint

        // Supported Resistance Level Range: min/max/increment as sint16 at 0.1 resolution,
        // so our 1...32 levels become 10...320 step 10.
        var resistanceRange = Data()
        resistanceRange.append(int16: 10)
        resistanceRange.append(int16: Int16(BikeManager.maxResistance) * 10)
        resistanceRange.append(uint16: 10)
        let supportedResistance = CBMutableCharacteristic(
            type: Self.supportedResistanceRangeUUID,
            properties: [.read], value: resistanceRange, permissions: [.readable])

        // Supported Power Range: min/max sint16 watts + uint16 increment.
        var powerRange = Data()
        powerRange.append(int16: 0)
        powerRange.append(int16: 2000)
        powerRange.append(uint16: 1)
        let supportedPower = CBMutableCharacteristic(
            type: Self.supportedPowerRangeUUID,
            properties: [.read], value: powerRange, permissions: [.readable])

        // Training Status: flags byte + status byte (0x01 = idle).
        let trainingStatus = CBMutableCharacteristic(
            type: Self.trainingStatusUUID,
            properties: [.read, .notify], value: nil, permissions: [.readable])
        trainingStatusChar = trainingStatus

        // Fitness Machine Features: answered on read from the core (`FtmsBridge.features`), per connected machine.

        let treadmillData = CBMutableCharacteristic(type: Self.treadmillDataUUID, properties: [.notify], value: nil, permissions: [])
        treadmillDataChar = treadmillData
        let rowerData = CBMutableCharacteristic(type: Self.rowerDataUUID, properties: [.notify], value: nil, permissions: [])
        rowerDataChar = rowerData
        let inclinationRange = CBMutableCharacteristic(type: Self.inclinationRangeUUID, properties: [.read], value: nil, permissions: [.readable])

        let ftmsService = CBMutableService(type: Self.fitnessMachineServiceUUID, primary: true)
        ftmsService.characteristics = [feature, indoorBikeData, controlPoint,
                                       supportedResistance, supportedPower, trainingStatus,
                                       treadmillData, rowerData, inclinationRange]

        // ---- Cycling Power Service (0x1818) ----
        // Feature bit 3 = Crank Revolution Data Supported (matches what qdomyos-zwift reports).
        var cpFeature = Data()
        cpFeature.append(uint32: 1 << 3)
        let powerFeature = CBMutableCharacteristic(
            type: Self.cyclingPowerFeatureUUID,
            properties: [.read], value: cpFeature, permissions: [.readable])

        // Readable as in QZ: Garmin watches read it while pairing a power meter and otherwise keep "connecting" (14.12.2026).
        let powerMeasurement = CBMutableCharacteristic(
            type: Self.cyclingPowerMeasurementUUID,
            properties: [.notify, .read], value: nil, permissions: [.readable])
        cyclingPowerMeasurementChar = powerMeasurement

        // Sensor Location 13 = "Rear Hub", same value qdomyos-zwift reports.
        let sensorLocation = CBMutableCharacteristic(
            type: Self.sensorLocationUUID,
            properties: [.read], value: Data([13]), permissions: [.readable])

        let cpsService = CBMutableService(type: Self.cyclingPowerServiceUUID, primary: true)
        cpsService.characteristics = [powerFeature, powerMeasurement, sensorLocation]

        // ---- Heart Rate Service (0x180D) ----
        // Lets the bridge re-broadcast the chest strap, so the training app only has to pair
        // with one device to get power, cadence AND heart rate.
        let heartRateMeasurement = CBMutableCharacteristic(
            type: Self.heartRateMeasurementUUID,
            properties: [.notify], value: nil, permissions: [])
        heartRateMeasurementChar = heartRateMeasurement

        let hrService = CBMutableService(type: Self.heartRateServiceUUID, primary: true)
        hrService.characteristics = [heartRateMeasurement]

        // ---- Running Speed and Cadence (0x1814) ----
        let rscMeasurement = CBMutableCharacteristic(
            type: Self.rscMeasurementUUID, properties: [.notify], value: nil, permissions: [])
        rscMeasurementChar = rscMeasurement
        let rscFeature = CBMutableCharacteristic(
            type: Self.rscFeatureUUID, properties: [.read], value: FtmsBridge.shared.rscFeature.data, permissions: [.readable])
        let rscService = CBMutableService(type: Self.runningServiceUUID, primary: true)
        rscService.characteristics = [rscMeasurement, rscFeature]

        if Self.garminMode {
            log("Garmin mode: adding Cycling Power only")
            // Nothing may be sent on characteristics that aren't published.
            indoorBikeDataChar = nil; controlPointChar = nil; trainingStatusChar = nil
            heartRateMeasurementChar = nil; rscMeasurementChar = nil; treadmillDataChar = nil; rowerDataChar = nil
            peripheralManager.add(cpsService)
            return
        }
        log("adding FTMS + Cycling Power + Heart Rate + Running services")
        peripheralManager.add(ftmsService)
        peripheralManager.add(cpsService)
        if Self.noHeartRate { heartRateMeasurementChar = nil } else { peripheralManager.add(hrService) }
        peripheralManager.add(rscService)
    }

    private func beginAdvertising() {
        log("startAdvertising…")
        peripheralManager.startAdvertising([
            CBAdvertisementDataServiceUUIDsKey: Self.advertisedServices(garmin: Self.garminMode, noHeartRate: Self.noHeartRate,
                                                                        treadmill: treadmill),
            // Kept deliberately short: a BLE advertisement is only 31 bytes, and with three
            // 16-bit service UUIDs in there a long name pushes data into the scan response
            // (or out entirely), which can stop a central from matching the heart rate
            // service. No third-party trainer brands in the name (App Store review).
            CBAdvertisementDataLocalNameKey: equipment == .treadmill ? "Upcycle Run" : equipment == .rower ? "Upcycle Row" : "Upcycle Bike"
        ])
    }

    private func log(_ message: String) {
        print("[FTMS] \(message)")
    }

    /// Bridge events in "Problem melden": what a watch or ride app actually did (Garmin kept "connecting", 14.12.2026).
    /// Capped, so a central retrying in a loop can't flood the log.
    private var notedEvents = 0
    private func note(_ message: String) {
        log(message)
        guard notedEvents < 40 else { return }
        notedEvents += 1
        EventLog.add("Brücke: \(message)")
    }

    // MARK: - Control point handling

    private func handleControlPointWrite(_ data: Data) {
        guard !data.isEmpty, let controlPointChar else { return }
        // Treadmill: the app sets the hill only (MyWhoosh/Zwift send a grade); speed is refused for belt safety.
        if treadmill, let r = FtmsBridge.shared.treadmillControlPoint(data: data.kotlin) {
            let incline = r.incline?.doubleValue
            let description = incline.map { String(format: "Steigung %.1f %%", $0) } ?? String(format: "op 0x%02x", data[data.startIndex])
            log("control point (treadmill): \(description)")
            DispatchQueue.main.async {
                self.lastControlPointCommand = description
                if let incline { self.onInclineRequested?(incline) }
            }
            peripheralManager.updateValue(r.response.data, for: controlPointChar, onSubscribedCentrals: nil)
            return
        }
        let bytes = [UInt8](data)
        let opCode = bytes[0]
        var resultCode: UInt8 = 0x01 // Success
        var description = String(format: "op 0x%02x", opCode)

        switch opCode {
        case 0x00: // Request Control
            description = "Request Control"
        case 0x01: // Reset
            description = "Reset"
        case 0x04: // Set Target Resistance Level (uint8, 0.1 resolution)
            if bytes.count >= 2 {
                // Value arrives at 0.1 resolution, so 80 means level 8.
                let level = UInt8(min(max(Int(bytes[1]) / 10, 1), Int(BikeManager.maxResistance)))
                description = "Set Resistance \(level)"
                onResistanceLevelRequested?(level)
            }
        case 0x05: // Set Target Power (sint16 watts) - ERG mode
            if bytes.count >= 3 {
                let targetWatts = Int(Int16(bitPattern: UInt16(bytes[1]) | (UInt16(bytes[2]) << 8)))
                if let onTargetPowerRequested {
                    description = "Set Target Power \(targetWatts) W (ERG)"
                    DispatchQueue.main.async { onTargetPowerRequested(targetWatts) }
                } else {
                    let level = resistanceLevel(forTargetWatts: targetWatts)
                    description = "Set Target Power \(targetWatts) W → level \(level)"
                    onResistanceLevelRequested?(level)
                }
            }
        case 0x07: // Start or Resume
            description = "Start/Resume"
        case 0x08: // Stop or Pause
            description = "Stop/Pause"
        case 0x11: // Set Indoor Bike Simulation Parameters
            if bytes.count >= 5 {
                let gradeRaw = Int16(bitPattern: UInt16(bytes[3]) | (UInt16(bytes[4]) << 8))
                let percentGrade = Double(gradeRaw) / 100.0
                let level = resistanceLevel(forGrade: percentGrade)
                description = String(format: "Grade %.1f%% → level %d", percentGrade, level)
                onResistanceLevelRequested?(level)
            }
        default:
            resultCode = 0x02 // Op Code not supported
        }

        log("control point: \(description) → result \(resultCode)")
        DispatchQueue.main.async { self.lastControlPointCommand = description }

        let response = Data([0x80, opCode, resultCode])
        peripheralManager.updateValue(response, for: controlPointChar, onSubscribedCentrals: nil)
    }

    /// Maps a simulated road grade onto the bike's 1...32 magnetic resistance levels, using
    /// the rider-tunable flat baseline and slope (see BridgeSettings for why the defaults
    /// were raised from the original 8 / 1.5).
    private func resistanceLevel(forGrade percentGrade: Double) -> UInt8 {
        let base = Double(UserDefaults.standard.flatResistance)
        let slope = UserDefaults.standard.gradeSlope
        let floor = UserDefaults.standard.minResistance
        let raw = base + percentGrade * slope
        return UInt8(min(max(Int(raw.rounded()), floor), Int(BikeManager.maxResistance)))
    }

    /// Rough ERG-mode mapping: pick the resistance level whose expected power at the rider's
    /// current cadence is closest to the requested target.
    private func resistanceLevel(forTargetWatts targetWatts: Int) -> UInt8 {
        guard targetWatts > 0 else { return 1 }
        let cadence = max(latestCadence, 60)
        // Empirically the bike produces roughly (level * cadence * 0.09) watts.
        let raw = Double(targetWatts) / (Double(cadence) * 0.09)
        return UInt8(min(max(Int(raw.rounded()), 1), Int(BikeManager.maxResistance)))
    }
}

// MARK: - CBPeripheralManagerDelegate

extension FTMSPeripheralManager: CBPeripheralManagerDelegate {
    func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) {
        log("state = \(peripheral.state.rawValue) (5=poweredOn)")
        guard peripheral.state == .poweredOn else { return }
        setupServices()
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didAdd service: CBService, error: Error?) {
        if let error {
            note("Dienst \(service.uuid) fehlgeschlagen: \(error.localizedDescription)")
            return
        }
        servicesAdded += 1
        log("didAdd \(service.uuid) succeeded (\(servicesAdded)/\(expectedServiceCount))")
        guard servicesAdded == expectedServiceCount else { return }
        beginAdvertising()
        startNotifyLoop()
    }

    func peripheralManagerDidStartAdvertising(_ peripheral: CBPeripheralManager, error: Error?) {
        if let error { note("Werben fehlgeschlagen: \(error.localizedDescription)") } else { note(Self.garminMode ? "sendet (Garmin-Modus)" : Self.noHeartRate ? "sendet (ohne Puls)" : "sendet") }
        DispatchQueue.main.async {
            self.isAdvertising = (error == nil)
        }
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveRead request: CBATTRequest) {
        note("liest \(request.characteristic.uuid)")
        switch request.characteristic.uuid {
        case Self.fitnessMachineFeatureUUID:
            request.value = FtmsBridge.shared.features(kind: coreKind).data
            peripheral.respond(to: request, withResult: .success)
        case Self.inclinationRangeUUID:
            request.value = FtmsBridge.shared.inclinationRange(min: 0, max: inclineMax).data
            peripheral.respond(to: request, withResult: .success)
        case Self.cyclingPowerMeasurementUUID:
            request.value = cyclingPowerPayload
            peripheral.respond(to: request, withResult: .success)
        case Self.trainingStatusUUID:
            request.value = Data([0x00, 0x01]) // flags 0, status "idle"
            peripheral.respond(to: request, withResult: .success)
        default:
            // Characteristics created with a static value are answered by CoreBluetooth itself;
            // anything else genuinely doesn't exist.
            peripheral.respond(to: request, withResult: .attributeNotFound)
        }
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didReceiveWrite requests: [CBATTRequest]) {
        for request in requests {
            let hex = request.value?.map { String(format: "%02x", $0) }.joined(separator: " ") ?? "nil"
            log("didReceiveWrite \(request.characteristic.uuid) value=\(hex)")
            if request.characteristic.uuid == Self.controlPointUUID, let value = request.value {
                handleControlPointWrite(value)
            }
        }
        if let first = requests.first {
            peripheral.respond(to: first, withResult: .success)
        }
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral,
                            didSubscribeTo characteristic: CBCharacteristic) {
        note("Abo \(characteristic.uuid) von \(central.identifier.uuidString.prefix(8))")
        let name = Self.channelName(for: characteristic.uuid)
        DispatchQueue.main.async {
            self.subscriberCount += 1
            UserDefaults.standard.set(true, forKey: Self.everUsedKey)
            if !self.subscribedChannels.contains(name) {
                self.subscribedChannels.append(name)
            }
        }
    }

    private static func channelName(for uuid: CBUUID) -> String {
        switch uuid {
        case indoorBikeDataUUID: return "Bike-Daten"
        case cyclingPowerMeasurementUUID: return "Leistung"
        case heartRateMeasurementUUID: return "Puls"
        case rscMeasurementUUID: return "Laufsensor"
        case treadmillDataUUID: return "Laufband"
        case rowerDataUUID: return "Rudergerät"
        case controlPointUUID: return "Steuerung"
        case trainingStatusUUID: return "Status"
        default: return uuid.uuidString
        }
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, central: CBCentral,
                            didUnsubscribeFrom characteristic: CBCharacteristic) {
        note("Abo beendet \(characteristic.uuid)")
        let name = Self.channelName(for: characteristic.uuid)
        DispatchQueue.main.async {
            self.subscriberCount = max(0, self.subscriberCount - 1)
            self.subscribedChannels.removeAll { $0 == name }
        }
    }

    /// CoreBluetooth's transmit queue drained - resend anything updateValue previously refused.
    func peripheralManagerIsReady(toUpdateSubscribers peripheral: CBPeripheralManager) {
        let characteristics: [CBMutableCharacteristic?] = [
            heartRateMeasurementChar, indoorBikeDataChar, cyclingPowerMeasurementChar, rscMeasurementChar,
            treadmillDataChar, rowerDataChar
        ]
        for case let characteristic? in characteristics {
            guard let payload = pendingPayloads[characteristic.uuid] else { continue }
            if peripheral.updateValue(payload, for: characteristic, onSubscribedCentrals: nil) {
                pendingPayloads[characteristic.uuid] = nil
                if characteristic.uuid == Self.indoorBikeDataUUID {
                    DispatchQueue.main.async { self.notificationsSent += 1 }
                }
            } else {
                // Queue filled up again - the rest will be retried on the next callback.
                break
            }
        }
    }
}

// MARK: - Little-endian payload helpers

private extension Data {
    mutating func append(uint16 value: UInt16) {
        append(contentsOf: Swift.withUnsafeBytes(of: value.littleEndian) { Array($0) })
    }

    mutating func append(int16 value: Int16) {
        append(contentsOf: Swift.withUnsafeBytes(of: value.littleEndian) { Array($0) })
    }

    mutating func append(uint32 value: UInt32) {
        append(contentsOf: Swift.withUnsafeBytes(of: value.littleEndian) { Array($0) })
    }

    mutating func append(uint24 value: UInt32) {
        let bytes = Swift.withUnsafeBytes(of: value.littleEndian) { Array($0) }
        append(contentsOf: bytes.prefix(3))
    }
}
