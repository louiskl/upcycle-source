// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import CoreBluetooth
import Foundation

/// Finds and connects the bike, then hands the protocol to the matching `BikeDriver`.
/// Everything that is the same for every bike lives here: scanning, reconnecting, the ride
/// distance, the target resistance, and the power estimate for bikes without a power meter.
final class BikeManager: NSObject, ObservableObject {

    /// The app's resistance scale. Drivers map it onto their bike's own range.
    static let maxResistance: UInt8 = 32

    // MARK: - Published state

    @Published var isConnected = false
    @Published var statusText = String(localized: "Suche nach Gerät…")
    @Published var cadence: Int = 0
    @Published var watts: Int = 0
    /// What we want the bike at (buttons, gestures, programs, MyWhoosh), app scale.
    /// Starts at the rider's flat-ground level, so connecting never drops the bike to level 1.
    @Published var targetResistance: UInt8 = UInt8(clamping: UserDefaults.standard.flatResistance)
    /// What the bike reports back, app scale. Trails the target by up to a second.
    @Published var resistance: UInt8 = 1
    @Published var speedKmh: Double = 0
    @Published var distanceKm: Double = 0
    /// What the machine is (bike, treadmill, rower, cross trainer). Nothing connected: the one
    /// picked at home or used last, so the idle screens don't fall back to a bike.
    @Published var equipment: Equipment = .home
    /// Treadmill/cross trainer hill in percent, rower stroke count.
    @Published var inclinePercent: Double?
    @Published var strokes: Int?
    /// Treadmills: the belt speed and hill the rider asked for.
    @Published var targetSpeed: Double = 0
    @Published var targetIncline: Double = 0
    /// Seconds with cadence > 0 since `startSession`.
    @Published var elapsedSeconds: Int = 0
    /// Driver in use, for diagnostics and the "Beta" badge.
    @Published var driverName = "–"
    @Published var isBetaDriver = false
    @Published var capabilities = BikeCapabilities()
    /// All device names seen during scanning, for diagnostics.
    @Published var discoveredDeviceNames: [String] = []
    /// Devices that look like fitness equipment but no driver handles ("Name [FFF0, 1826]"),
    /// for the diagnostics report, so new bikes can be added from user reports (issue #7).
    @Published var unknownFitnessDevices: [String] = []
    /// Bikes found nearby that a driver can handle, for the bike picker.
    @Published private(set) var candidates: [BikeCandidate] = []
    /// The bike we're connected or connecting to.
    @Published private(set) var connectedID: UUID?
    /// Demo bike instead of real hardware ("Ohne Bike ausprobieren", also for App Review).
    @Published private(set) var isDemo = false
    /// The connected machine sends cross trainer data. Some bike consoles do (JC303, Peter 13.12.2026),
    /// so the rider can tell us it's a bike: then it rides, saves and bridges as one.
    @Published private(set) var reportsAsCrossTrainer = false
    @Published var crossTrainerIsBike = false {
        didSet {
            guard let id = connectedID else { return }
            UserDefaults.standard.set(crossTrainerIsBike, forKey: "crossTrainerIsBike.\(id)")
            if reportsAsCrossTrainer { equipment = crossTrainerIsBike ? .bike : .elliptical }
            bikeHasSpeed = false   // speed and distance switch source with it (see `handle`)
        }
    }
    /// Rider sets resistance on the console only; Upcycle just reads (FTMS bikes).
    var canBeReadOnly: Bool { driver is FTMSDriver }
    @Published var readOnlyResistance = false {
        didSet {
            guard let id = connectedID else { return }
            UserDefaults.standard.set(readOnlyResistance, forKey: "readOnlyResistance.\(id)")
        }
    }
    /// iConsole+ consoles run bikes and treadmills under the same name: the rider tells us (cardiostrong TX50, 14.12.2026).
    var canBeIConsoleTreadmill: Bool { driver is ToorxDriver && ToorxDriver.isIConsolePlus(peripheral?.name ?? "") }
    @Published var iConsoleIsTreadmill = false {
        didSet {
            guard oldValue != iConsoleIsTreadmill, let id = connectedID else { return }
            UserDefaults.standard.set(iConsoleIsTreadmill, forKey: ToorxDriver.treadmillKey(id))
            // Same connection, new frames: restart the driver with the other variant.
            guard canBeIConsoleTreadmill, let peripheral else { return }
            driver = ToorxDriver(peripheral: peripheral, events: makeEvents())
            driver?.start()
            capabilities = driver?.capabilities ?? capabilities
            equipment = iConsoleIsTreadmill ? .treadmill : .bike
        }
    }
    /// Demo look (badge, sparkles); off for store screenshots (`-storeShots`).
    /// Store screenshots (`-storeShots`) and the App Store preview video (`-appPreview`) show the real look.
    var showsDemoLook: Bool { isDemo && !["-storeShots", "-appPreview"].contains(where: ProcessInfo.processInfo.arguments.contains) }
    /// Demo heart rate, so the whole ride screen can be tried.
    var onDemoHeartRate: ((Int) -> Void)?
    @Published var lastRawPacket: String = "–"
    @Published var packetsReceived: Int = 0
    @Published var packetHistory: [String] = []

    /// Fresh telemetry, so the FTMS side can notify MyWhoosh and the watch can update.
    var onTelemetryUpdate: ((_ cadence: Int, _ watts: Int, _ speedKmh: Double, _ resistance: UInt8, _ distanceKm: Double) -> Void)?
    /// Something holds the bridge's heart rate: drop it there (true) or leave it (false). Set by the app.
    var releaseBridgeHeartRate: (() -> Bool)?

    // MARK: - Private

    private var central: CBCentralManager!
    private var peripheral: CBPeripheral?
    private var driver: BikeDriver?
    private var timer: Timer?
    /// When the driver became ready and how many packets had arrived by then (iConsole+ fallback).
    private var readyAt: Date?
    private var packetsAtReady = 0
    private var switchedDriver = false
    private var lastTargetChange = Date.distantPast
    private var distanceBase = 0.0
    private var distanceCarry = 0.0
    private var baseOnFirstOdometer = false
    private var lastRawDistance = 0.0
    private var readings = 0
    /// False until the bike sends its own distance; until then distance is integrated from speed.
    private var bikeHasOdometer = false
    /// False until the bike sends its own speed; until then speed comes from cadence.
    private var bikeHasSpeed = false
    private var lastReadingAt: Date?
    /// What the bike itself sends as power, before the rider's correction; nil = it sends none.
    private(set) var bikeWatts: Int?

    override init() {
        super.init()
        central = CBCentralManager(delegate: self, queue: nil)
        ExtraSensors.shared.start()
    }

    // MARK: - Ride / resistance API

    /// "Training starten": ride time and distance count from zero from here on.
    /// `carryKm`: distance already ridden (a ride picked up after iOS closed the app).
    func startSession(carryKm: Double = 0) {
        elapsedSeconds = 0
        distanceBase = lastRawDistance
        distanceCarry = carryKm
        distanceKm = carryKm
        // Not connected yet (resume right at launch): the odometer counts from its first reading.
        baseOnFirstOdometer = !isConnected
    }

    /// Sets the TARGET immediately. Target and reported level are kept apart on purpose: a
    /// bike needs up to a second to acknowledge, and deriving the next step from the stale
    /// reported value made fast taps snap back.
    func requestResistance(_ level: UInt8) {
        let clamped = min(max(level, 1), Self.maxResistance)
        guard clamped != targetResistance else { return }
        targetResistance = clamped
        lastTargetChange = Date()
        driver?.setLevel(clamped)
    }

    /// Steps from the current TARGET, never from the bike's last report.
    func adjustResistance(by delta: Int) {
        requestResistance(UInt8(LevelScale.stepped(Int(targetResistance), by: delta)))
    }

    /// ERG on the bike itself, if it can. Returns false otherwise (the app then regulates).
    func setTargetPower(_ watts: Int) -> Bool {
        // The bike holds its own watts: undo the rider's correction, or it would hold the wrong power.
        let factor = bikeWatts == nil ? 1 : UserDefaults.standard.wattCorrection
        return driver?.setTargetPower(factor == 1 ? watts : Int((Double(watts) / factor).rounded())) ?? false
    }

    // MARK: - Treadmill

    private var lastSpeedTap = Date.distantPast
    private var lastInclineTap = Date.distantPast

    /// Belt speed ± on the rider's tap only (safety: the app never changes it on its own). From standstill the
    /// first + starts the belt at the lowest speed. Quick taps build on the last target; otherwise on what the
    /// belt does (the console may have changed it).
    func changeSpeed(by delta: Double) {
        let range = capabilities.speedRange
        let recent = Date().timeIntervalSince(lastSpeedTap) < 3
        lastSpeedTap = Date()
        let from = recent && targetSpeed > 0 ? targetSpeed : (speedKmh > 0.3 ? speedKmh : 0)
        let to: Double
        if from == 0 {
            guard delta > 0 else { return }
            to = range.lowerBound
        } else {
            to = min(max(from + delta, range.lowerBound), range.upperBound)
        }
        if isDemo { targetSpeed = to; return }
        guard let driver else { return }
        if from == 0 { driver.startStop(true) }
        if driver.setSpeed(to) { targetSpeed = to }
    }

    func changeIncline(by delta: Double) {
        let range = capabilities.inclineRange
        let recent = Date().timeIntervalSince(lastInclineTap) < 3
        lastInclineTap = Date()
        let to = min(max((recent ? targetIncline : inclinePercent ?? targetIncline) + delta, range.lowerBound), range.upperBound)
        if isDemo { targetIncline = to; return }
        if driver?.setIncline(to) == true { targetIncline = to }
    }

    /// A program step's hill (absolute %). Only the hill – programs never touch the belt speed.
    func setIncline(_ percent: Double) {
        guard equipment == .treadmill, capabilities.canSetIncline else { return }
        let to = min(max(percent, capabilities.inclineRange.lowerBound), capabilities.inclineRange.upperBound)
        if isDemo { targetIncline = to; return }
        if driver?.setIncline(to) == true { targetIncline = to }
    }

    /// Pause or end: stop the belt. Resuming never starts it again by itself.
    func stopBelt() {
        guard equipment == .treadmill else { return }
        targetSpeed = 0
        if !isDemo { driver?.startStop(false) }
    }

    // MARK: - Driver events

    private func makeEvents() -> BikeDriverEvents {
        BikeDriverEvents(
            ready: { [weak self] in self?.driverReady() },
            reading: { [weak self] in self?.handle($0) },
            raw: { [weak self] in self?.recordRaw($0) },
            log: { print("[Bike] \($0)") })
    }

    private func driverReady() {
        print("[Bike] Treiber bereit: \(driverName)")
        isConnected = true
        statusText = String(localized: "Verbunden")
        capabilities = driver?.capabilities ?? BikeCapabilities()
        readyAt = Date()
        packetsAtReady = packetsReceived
        timer?.invalidate()
        // First tick right away so telemetry starts without waiting a second.
        tick()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
    }

    private func tick() {
        if cadence > 0 { elapsedSeconds += 1 }
        switchDriverIfSilent()
        driver?.tick(targetLevel: targetResistance)
        var caps = driver?.capabilities ?? capabilities
        if ExtraSensors.shared.hasFreshPower { caps.measuresPower = true }   // power meter next to the bike
        capabilities = caps
    }

    /// Toorx-type consoles that didn't advertise FTMS but have it (Finnlo "TC174" advertised FTMS only sometimes and
    /// sent nothing on the Toorx channel, 11.12.2026): 8 s without a packet after "ready" → FTMS on the same
    /// connection, once. Never the other way: an iConsole+ with FTMS that gets iConsole commands turns its display
    /// off, stops sending and hangs until unplugged (Wilfried iConsole+0169, Hero iConsole+0406, 15.12.2026).
    /// An iConsole+ picked as Toorx because it didn't advertise FTMS this time, but has it: FTMS right away, it never
    /// got an iConsole command (Wilfried iConsole+0169, 17.12.2026).
    private func switchDriverIfSilent() {
        let iConsoleWithFTMS = (driver as? ToorxDriver)?.isIConsoleWithFTMS == true
        guard !switchedDriver, let peripheral, let readyAt,
              iConsoleWithFTMS || (Date().timeIntervalSince(readyAt) > 8 && packetsReceived == packetsAtReady) else { return }
        if driver is FTMSDriver, ToorxDriver.isIConsolePlus(peripheral.name ?? "") {
            // First: an iConsole+ that took the bridge's heart rate sends no FTMS data on that connection
            // (`FTMSPeripheralManager.noHeartRate`). Bridge without heart rate, then a fresh connection, once.
            if releaseBridgeHeartRate?() == true {
                switchedDriver = true
                self.readyAt = nil
                EventLog.add("Keine Daten von FTMS: Konsole hängt am Puls der Brücke, Brücke ohne Puls, verbinde neu")
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
                    guard let self, self.peripheral === peripheral else { return }
                    self.central.cancelPeripheralConnection(peripheral)
                }
                return
            }
            // The official iConsole+ app never uses FTMS: it talks its own protocol with the IDs the console gives
            // (docs/protocols/KINOMAP-AUDIT.md). Only here, where FTMS gave nothing, so a working console never changes.
            switchedDriver = true
            self.readyAt = nil
            EventLog.add("Keine Daten von FTMS: iConsole+ Original-Ablauf")
            ToorxDriver.originalFlow.insert(peripheral.identifier)
            driver = ToorxDriver(peripheral: peripheral, events: makeEvents())
            driverName = ToorxDriver.displayName
            isBetaDriver = true
            driver?.start()
            return
        }
        guard driver is ToorxDriver, peripheral.services?.contains(where: { $0.uuid == FTMSDriver.service }) == true
        else { return }
        switchedDriver = true
        self.readyAt = nil
        let next = FTMSDriver.self
        EventLog.add(iConsoleWithFTMS ? "iConsole+ mit FTMS: nutze FTMS" : "Keine Daten von \(driverName), wechsle auf \(next.displayName)")
        driver = next.init(peripheral: peripheral, events: makeEvents())
        driverName = next.displayName
        isBetaDriver = next.isBeta
        driver?.start()
    }

    private func recordRaw(_ data: Data) {
        let entry = "[\(data.count)B] \(data.hexString)"
        packetsReceived += 1
        lastRawPacket = entry
        packetHistory.append(entry)
        if packetHistory.count > 20 { packetHistory.removeFirst() }
    }

    private func handle(_ reading: BikeReading) {
        var reading = reading
        bikeWatts = reading.watts
        // Some bikes measure far too high (Marco, Ivan): the rider's correction, only for the bike's own watts.
        let factor = UserDefaults.standard.wattCorrection
        if factor != 1, let w = reading.watts { reading.watts = Int((Double(w) * factor).rounded()) }
        // Cadence sensor / power meter the rider picked next to the bike (QZ-style); unchanged without one.
        var r = isDemo ? reading : ExtraSensors.shared.merged(reading)
        if r.equipment == .elliptical {
            if !reportsAsCrossTrainer { reportsAsCrossTrainer = true }
            if crossTrainerIsBike {
                // A cross trainer's speed and distance are per stride: 1.3 km in 20 min on a bike (Peter, 14.12.2026).
                // As a bike they come from the cadence, like every bike without its own speed.
                r.equipment = .bike
                r.speedKmh = nil
                r.distanceKm = nil
            }
        }
        let level = r.level ?? targetResistance
        // Treadmills have no brake: walking/running power from speed, hill and body weight (ACSM).
        let newWatts = r.watts ?? (r.equipment == .treadmill
            ? MachineMath.treadmillWatts(speedKmh: r.speedKmh ?? 0, inclinePercent: r.inclinePercent ?? 0,
                                         weightKg: UserDefaults.standard.weightKg)
            : Self.estimatedWatts(level: level, cadence: r.cadence, factor: UserDefaults.standard.powerFactor))
        if equipment != r.equipment { equipment = r.equipment }
        // Remember the real machine, so the app shows it while nothing is connected.
        if !isDemo, Equipment.home != r.equipment { UserDefaults.standard.set(r.equipment.rawValue, forKey: "homeEquipment") }
        inclinePercent = r.inclinePercent
        strokes = r.strokes
        cadence = r.cadence
        watts = newWatts
        if let speed = r.speedKmh {
            bikeHasSpeed = true
            speedKmh = speed
        } else if !bikeHasSpeed {
            // Bikes without a speed field (FitShow, Keep, Horizon, Ultrasport): derive it, so
            // speed and distance don't stay at 0. QZ does the same (from power or cadence).
            speedKmh = BikeLevels.speed(cadence: r.cadence)
        }
        let now = Date()
        if let raw = r.distanceKm {
            bikeHasOdometer = true
            lastRawDistance = raw
            if baseOnFirstOdometer { distanceBase = raw; baseOnFirstOdometer = false }
            // Odometers run since power-on; a drop means the bike was reset.
            if raw < distanceBase { distanceBase = 0 }
            distanceKm = distanceCarry + raw - distanceBase
        } else if !bikeHasOdometer {
            // Many bikes send speed but no distance: integrate it (gaps capped, so a stall adds nothing).
            lastRawDistance += Self.distanceStep(speedKmh: speedKmh, since: lastReadingAt, now: now)
            distanceKm = distanceCarry + max(0, lastRawDistance - distanceBase)
        }
        lastReadingAt = now
        if let reported = r.level {
            resistance = reported
            // The bike reports a level we didn't ask for and we haven't changed it lately:
            // the rider used the bike's own console. Adopt it instead of fighting it.
            if reported != targetResistance, reported >= 1, reported <= Self.maxResistance,
               Date().timeIntervalSince(lastTargetChange) > 3 {
                targetResistance = reported
            }
        }
        statusText = String(localized: "Verbunden – \(newWatts) W / \(r.cadence) rpm")
        readings += 1
        if readings % 10 == 1 { print("[Bike] Werte: \(r.cadence) rpm, \(newWatts) W, Stufe \(r.level.map(String.init) ?? "–"), \(String(format: "%.1f", speedKmh)) km/h") }
        onTelemetryUpdate?(r.cadence, newWatts, speedKmh, resistance, distanceKm)
    }

    /// Kilometres covered at `speedKmh` since the previous reading; gaps over 2 s count as 2 s.
    static func distanceStep(speedKmh: Double, since last: Date?, now: Date) -> Double {
        guard let last else { return 0 }
        return speedKmh * min(max(now.timeIntervalSince(last), 0), 2) / 3600
    }

    /// Bikes without a power meter: a magnetic brake's torque scales with the level, and
    /// power = torque × angular velocity, so P ≈ factor × level × cadence (factor is
    /// calibratable in the settings).
    static func estimatedWatts(level: UInt8, cadence: Int, factor: Double) -> Int {
        cadence == 0 ? 0 : Int((factor * Double(level) * Double(cadence)).rounded())
    }

    private static let fitnessServices = ["1826", "1818", "1816", "FFF0"].map { CBUUID(string: $0) }
    /// Name starts from docs/protocols/README.md (bikes we have no driver for yet, and families).
    private static let fitnessNamePrefixes = [
        "DOMYOS", "ECH", "EW-", "YS_", "YESOUL", "KEEP_", "SCHWINN", "MRK-", "MERACH", "FS-", "TF-", "LIFESPAN",
        "RQ", "R-Q", "IC BIKE", "LCB", "LCR", "R92", "CARDIOFIT", "BFCP", "X-BIKE", "WLT", "MEPANEL", "PAFERS_",
        "TOORX", "I-CONSOLE", "ICONSOLE", "FITHIWAY", "VIRTUFIT", "IBIKING", "I_EB", "I_SB", "NAUTILUS", "FLYWHEEL",
        "MCF-", "CHRONO", "MYCYCLING", "JFIC", "ERGO C12", "KETTLER", "SMART CONTROL", "INDOORCYCLE", "XCX-",
        "BKOOL", "KICKR", "TACX", "WATTBIKE", "STAGES", "ZWIFT", ">CABLE", "BH-", "BH DUALKIT", "SPORTSTECH",
    ]

    /// Looks like fitness equipment: advertises FTMS, Cycling Power, CSC or the FFF0 UART
    /// service many console modules use, or has a known bike-maker name.
    static func looksLikeFitnessEquipment(name: String, services: [CBUUID]) -> Bool {
        let n = name.uppercased()
        return services.contains(where: fitnessServices.contains)
            || fitnessNamePrefixes.contains(where: n.hasPrefix)
            || n.contains("BIKE") || n.contains("CYCL")
    }

    // MARK: - Choosing the bike

    private var found: [UUID: (peripheral: CBPeripheral, driver: BikeDriver.Type)] = [:]
    private var autoConnectSuppressed = false
    private static let rememberedKey = "rememberedBikeID"

    private var rememberedID: UUID? {
        get { UserDefaults.standard.string(forKey: Self.rememberedKey).flatMap(UUID.init) }
        set { UserDefaults.standard.set(newValue?.uuidString, forKey: Self.rememberedKey) }
    }

    // MARK: - Demo

    private var demoTimer: Timer?
    private var demoDistanceKm = 0.0
    private var demoCadence = 88.0
    private var demoKind = Equipment.bike
    private var demoStrokes = 0.0

    /// A simulated bike: cadence drifts like a real rider's and drops a little when the
    /// resistance goes up; power is estimated exactly like for a real bike without a meter.
    /// `kind`: try a treadmill or rower instead.
    func startDemo(_ kind: Equipment = .bike) {
        if let current = peripheral { central.cancelPeripheralConnection(current) }
        reset()
        central.stopScan()
        isDemo = true
        driverName = "Demo"
        isBetaDriver = false
        demoKind = kind
        demoDistanceKm = 0
        demoStrokes = 0
        demoCadence = kind == .rower ? 24 : 88
        equipment = kind
        capabilities = kind == .treadmill
            ? BikeCapabilities(canSetResistance: false, canSetSpeed: true, canSetIncline: true, speedRange: 1...12, inclineRange: 0...12)
            : BikeCapabilities(measuresPower: false, canSetResistance: kind != .rower, canSetTargetPower: false)
        isConnected = true
        statusText = String(localized: "Demo")
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        demoTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.demoTick() }
        demoTick()
    }

    func stopDemo() {
        guard isDemo else { return }
        demoTimer?.invalidate()
        isDemo = false
        reset()
        cadence = 0; watts = 0; speedKmh = 0
        equipment = .home; targetSpeed = 0; targetIncline = 0
        onDemoHeartRate?(0)
        statusText = String(localized: "Suche nach Gerät…")
        startScan()
    }

    private func demoTick() {
        switch demoKind {
        case .treadmill:
            let v = targetSpeed <= 0 ? 0 : targetSpeed + Double.random(in: -0.05...0.05)
            demoDistanceKm += v / 3600
            handle(BikeReading(cadence: MachineMath.treadmillCadence(speedKmh: v), watts: nil, speedKmh: v, level: nil,
                               distanceKm: demoDistanceKm, equipment: .treadmill, inclinePercent: targetIncline))
            onDemoHeartRate?(v <= 0 ? 72 : Int(85 + v * 6 + targetIncline * 3 + Double.random(in: -2...2)))
            return
        case .rower:
            demoCadence = min(max(demoCadence + (26 - demoCadence) * 0.3 + Double.random(in: -1...1), 18), 34)
            let split = 125 - (demoCadence - 26) * 2 + Double.random(in: -2...2)
            let v = MachineMath.rowerSpeed(split: split)
            demoDistanceKm += v / 3600
            demoStrokes += demoCadence / 60
            handle(BikeReading(cadence: Int(demoCadence.rounded()), watts: MachineMath.rowerWatts(split: split), speedKmh: v,
                               level: targetResistance, distanceKm: demoDistanceKm, equipment: .rower, strokes: Int(demoStrokes)))
            onDemoHeartRate?(Int(110 + Double(watts) * 0.2 + Double.random(in: -2...2)))
            return
        default: break
        }
        let level = Double(targetResistance)
        let wanted = 95 - (level - 12) * 1.2
        demoCadence += (wanted - demoCadence) * 0.3 + Double.random(in: -2...2)
        demoCadence = min(max(demoCadence, 55), 110)
        let speed = demoCadence * 0.375
        demoDistanceKm += speed / 3600
        handle(BikeReading(cadence: Int(demoCadence.rounded()), watts: nil, speedKmh: speed,
                           level: targetResistance, distanceKm: demoDistanceKm))
        onDemoHeartRate?(Int(105 + Double(watts) * 0.25 + Double.random(in: -2...2)))
    }

    /// The rider picked this bike (or it's the remembered one): connect and remember it.
    func connect(to id: UUID) {
        if isDemo { stopDemo() }
        guard let (peripheral, driverType) = found[id] else { return print("[Bike] connect: \(id) nicht in der Liste") }
        print("[Bike] connect → \(peripheral.name ?? "?") mit \(driverType.displayName)")
        if let current = self.peripheral, current.identifier != id {
            central.cancelPeripheralConnection(current)
            reset()
        }
        guard self.peripheral == nil else { return }
        autoConnectSuppressed = false
        rememberedID = id
        connectedID = id
        crossTrainerIsBike = UserDefaults.standard.bool(forKey: "crossTrainerIsBike.\(id)")
        readOnlyResistance = UserDefaults.standard.bool(forKey: "readOnlyResistance.\(id)")
        iConsoleIsTreadmill = UserDefaults.standard.bool(forKey: ToorxDriver.treadmillKey(id))
        central.stopScan()
        self.peripheral = peripheral
        driver = driverType.init(peripheral: peripheral, events: makeEvents())
        driverName = driverType.displayName
        isBetaDriver = driverType.isBeta
        statusText = String(localized: "Verbinde mit \(peripheral.name ?? String(localized: "Gerät"))…")
        central.connect(peripheral, options: nil)
    }

    /// The picker is open: keep looking (also while connected) so the list stays fresh.
    func refreshCandidates() {
        guard central.state == .poweredOn else { return }
        startScan()
    }

    /// The picker closed: while connected, stop scanning - scanning next to an active
    /// connection competes for the radio and can make the bike link time out.
    func stopRefreshing() {
        if peripheral != nil { central.stopScan() }
    }

    /// In the background with no ride and no ride app: let the bike go so the iPhone can sleep.
    /// A connected bike sends several packets a second and kept the app running for hours after
    /// a ride - battery drain, then iOS closed the app (tester report 17.12., Schwinn).
    private(set) var isIdle = false
    func idle(_ on: Bool) {
        guard on != isIdle, !isDemo else { return }
        isIdle = on
        EventLog.add(on ? "Hintergrund ohne Fahrt: Bike getrennt" : "Bike wieder verbinden")
        if on {
            central.stopScan()
            if let peripheral { central.cancelPeripheralConnection(peripheral) }
            reset()
        } else if central.state == .poweredOn, peripheral == nil {
            startScan()
        }
    }

    /// No remembered bike in reach: connect on our own only when it's unambiguous - exactly
    /// one bike with a verified (non-beta) driver. Anything else waits for the rider's pick.
    private func autoConnectIfObvious() {
        guard peripheral == nil, !autoConnectSuppressed else { return }
        if let id = Self.obviousChoice(candidates) { connect(to: id) }
    }

    /// Known from the driver alone (a generic FTMS machine says what it is once connected).
    static func equipment(of driver: BikeDriver.Type) -> Equipment {
        switch driver {
        case is PitPatTreadmillDriver.Type, is KingsmithDriver.Type, is EslinkerDriver.Type: .treadmill
        case is EchelonRowerDriver.Type, is SmartRowDriver.Type: .rower
        default: .bike
        }
    }

    static func obviousChoice(_ candidates: [BikeCandidate]) -> UUID? {
        let verified = candidates.filter { !$0.isBeta }
        return verified.count == 1 ? verified[0].id : nil
    }

    private func startScan() {
        // No service filter: some cheap BLE chips only put their name in the scan response,
        // and filtering by service makes CoreBluetooth drop them before we see them.
        central.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
        // Give every nearby bike a moment to show up before deciding on our own.
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in self?.autoConnectIfObvious() }
    }

    private func reset() {
        connectedID = nil
        reportsAsCrossTrainer = false
        isConnected = false
        timer?.invalidate()
        driver = nil
        readyAt = nil
        switchedDriver = false
        peripheral = nil
        bikeHasOdometer = false
        bikeHasSpeed = false
        lastReadingAt = nil
        bikeWatts = nil
        equipment = .home
        inclinePercent = nil
        strokes = nil
        targetSpeed = 0
        targetIncline = 0
    }
}

// MARK: - CBCentralManagerDelegate

extension BikeManager: CBCentralManagerDelegate {
    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        guard central.state == .poweredOn else {
            statusText = String(localized: "Bluetooth ist aus")
            return
        }
        statusText = String(localized: "Suche nach Gerät…")
        if !isIdle { startScan() }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral,
                        advertisementData: [String: Any], rssi RSSI: NSNumber) {
        let name = peripheral.name ?? advertisementData[CBAdvertisementDataLocalNameKey] as? String ?? ""
        let services = advertisementData[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID] ?? []
        let shown = name.isEmpty ? "(unbenannt)" : name
        if !discoveredDeviceNames.contains(shown) { discoveredDeviceNames.append(shown) }

        let driverType = BikeDrivers.driver(name: name, advertisedServices: services)
        if driverType == nil, Self.looksLikeFitnessEquipment(name: name, services: services) {
            let entry = "\(shown) [\(services.map(\.uuidString).joined(separator: ", "))]"
            if !unknownFitnessDevices.contains(entry), unknownFitnessDevices.count < 20 { unknownFitnessDevices.append(entry) }
        }
        guard let driverType else { return }
        found[peripheral.identifier] = (peripheral, driverType)
        let candidate = BikeCandidate(id: peripheral.identifier, name: shown, driverName: driverType.displayName,
                                      isBeta: driverType.isBeta, rssi: RSSI.intValue,
                                      equipment: Self.equipment(of: driverType))
        if let i = candidates.firstIndex(where: { $0.id == candidate.id }) {
            // Adverts arrive many times a second; only redraw on a real signal change.
            if abs(candidates[i].rssi - candidate.rssi) >= 6 { candidates[i].rssi = candidate.rssi }
        } else {
            candidates.append(candidate)
            candidates.sort(by: BikeCandidate.order)
            print("[Bike] Kandidat: \(shown) → \(driverType.displayName)\(driverType.isBeta ? " (Beta)" : "") RSSI \(RSSI) Dienste \(services.map(\.uuidString)) verbindbar \(advertisementData[CBAdvertisementDataIsConnectable] as? Bool ?? true)")
        }
        // The bike the rider chose last time: connect right away.
        if self.peripheral == nil, !autoConnectSuppressed, peripheral.identifier == rememberedID {
            connect(to: peripheral.identifier)
        }
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        print("[Bike] verbunden mit \(peripheral.name ?? "?"), suche Dienste")
        EventLog.add("Bike verbunden: \(peripheral.name ?? "?")")
        statusText = String(localized: "Suche Dienste…")
        driver?.start()
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        print("[Bike] getrennt: \(peripheral.name ?? "?") \(error?.localizedDescription ?? "")")
        EventLog.add("Bike getrennt: \(error?.localizedDescription ?? "ohne Fehler")")
        reset()
        guard !isIdle else { return }
        statusText = String(localized: "Verbindung verloren, suche erneut…")
        startScan()
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        print("[Bike] Verbindung fehlgeschlagen: \(peripheral.name ?? "?") \(error?.localizedDescription ?? "")")
        reset()
        statusText = String(localized: "Verbindung fehlgeschlagen, suche erneut…")
        startScan()
    }
}
