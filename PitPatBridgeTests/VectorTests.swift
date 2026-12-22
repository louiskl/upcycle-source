// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import CoreBluetooth
import Foundation
import Testing
@testable import PitPatBridge

// Shared test vectors (core/testdata/*.json): the Kotlin core runs the same files, so both
// sides agree on "these bytes in → these values out". Record mode (fills "out" from this app):
// TEST_RUNNER_UPCYCLE_RECORD=1 xcodebuild test … -only-testing:PitPatBridgeTests/VectorTests

struct VectorTests {
    static let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent("core/testdata")
    static let files = ["power", "ftms", "matching", "drivers", "programs", "bridge", "ride", "pro"]

    @Test(arguments: files) func vectors(_ file: String) throws {
        let url = Self.folder.appendingPathComponent("\(file).json")
        var cases = try #require(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [[String: Any]])
        let record = ProcessInfo.processInfo.environment["UPCYCLE_RECORD"] == "1"
        for i in cases.indices {
            let fn = cases[i]["fn"] as! String
            if cases[i]["swift"] as? Bool == false { continue }   // private in the app; Kotlin-only
            let args = cases[i]["args"] as? [String: Any] ?? [:]
            let actual = normalize(try VectorEval.run(fn, args))
            if record {
                cases[i]["out"] = actual
            } else {
                let expected = cases[i]["out"] ?? "<missing>"
                #expect(same(expected, actual), "\(file) \(fn) \(args): expected \(expected), got \(actual)")
            }
        }
        if record {
            let data = try JSONSerialization.data(withJSONObject: cases, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
            try (data + Data("\n".utf8)).write(to: url)
        }
    }

    private func normalize(_ v: Any) -> Any {
        let data = try! JSONSerialization.data(withJSONObject: [v], options: [.fragmentsAllowed])
        return (try! JSONSerialization.jsonObject(with: data) as! [Any])[0]
    }

    private func same(_ a: Any, _ b: Any) -> Bool {
        switch (a, b) {
        case (is NSNull, is NSNull): return true
        case let (x as String, y as String): return x == y
        case let (x as NSNumber, y as NSNumber):
            return abs(x.doubleValue - y.doubleValue) <= 1e-9 * max(1, abs(x.doubleValue))
        case let (x as [Any], y as [Any]): return x.count == y.count && zip(x, y).allSatisfy(same)
        case let (x as [String: Any], y as [String: Any]):
            return Set(x.keys) == Set(y.keys) && x.allSatisfy { same($0.value, y[$0.key]!) }
        default: return false
        }
    }
}

private struct VectorError: Error { var fn: String }

private extension Dictionary where Key == String, Value == Any {
    func int(_ k: String) -> Int { (self[k] as! NSNumber).intValue }
    func dbl(_ k: String) -> Double { (self[k] as! NSNumber).doubleValue }
    func bool(_ k: String) -> Bool { (self[k] as! NSNumber).boolValue }
    func str(_ k: String) -> String { self[k] as! String }
    func data(_ k: String) -> Data { hexData(str(k)) }
    func u8(_ k: String) -> UInt8 { UInt8(int(k)) }
    func services() -> [CBUUID] { (self["services"] as! [String]).map { CBUUID(string: $0) } }
    func list(_ k: String) -> [[String: Any]] { self[k] as! [[String: Any]] }
}

private func hexData(_ s: String) -> Data {
    var d = Data()
    var i = s.startIndex
    while i < s.endIndex {
        let j = s.index(i, offsetBy: 2)
        d.append(UInt8(s[i..<j], radix: 16)!)
        i = j
    }
    return d
}

private func hex<S: Sequence>(_ b: S) -> String where S.Element == UInt8 { b.map { String(format: "%02x", $0) }.joined() }
private func opt(_ v: Any?) -> Any { v ?? NSNull() }

private func reading(_ r: BikeReading?) -> Any {
    guard let r else { return NSNull() }
    return ["cadence": r.cadence, "watts": opt(r.watts), "speedKmh": opt(r.speedKmh),
            "level": opt(r.level.map { Int($0) }), "distanceKm": opt(r.distanceKm)]
}

private func rev(_ r: RevolutionData?) -> Any { r.map { ["revolutions": $0.revolutions, "eventTime": $0.eventTime] } ?? NSNull() }
private func range(_ r: FTMSResistanceRange?) -> Any { r.map { ["min": $0.min, "max": $0.max, "step": $0.step] } ?? NSNull() }

private func steps(_ p: TrainingProgram) -> [[String: Any]] {
    p.steps.map { ["seconds": $0.seconds, "delta": opt($0.resistanceDelta), "ftpPercent": opt($0.ftpPercent), "measuresFTP": $0.measuresFTP] }
}

private func ride(_ a: [String: Any]) -> Ride {
    let samples = (a["samples"] as! [[NSNumber]]).map {
        Ride.Sample(t: $0[0].intValue, watts: $0[1].intValue, cadence: $0[2].intValue, speed: $0[3].doubleValue,
                    heartRate: $0[4].intValue, resistance: $0[5].intValue)
    }
    return Ride(date: Date(timeIntervalSince1970: a.dbl("date")), name: a.str("name"), distanceKm: a.dbl("distanceKm"), samples: samples)
}

/// core/testdata/fixtures.json: rides shared by many cases ("hist").
private let fixtures: [String: Any] = {
    let url = VectorTests.folder.appendingPathComponent("fixtures.json")
    return (try? JSONSerialization.jsonObject(with: Data(contentsOf: url))) as? [String: Any] ?? [:]
}()

/// UTC, weeks start Monday – the calendar every date vector uses.
private let utc: Calendar = {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "UTC")!
    c.firstWeekday = 2
    return c
}()

private func fixtureRide(_ d: [String: Any]) -> Ride {
    var r = ride(d)
    r = Ride(id: UUID(uuidString: d.str("id"))!, date: r.date, name: r.name, distanceKm: r.distanceKm, samples: r.samples)
    r.programId = d["programId"] as? String
    r.completedProgram = d["completedProgram"] as? Bool
    r.bridgeSeconds = d["bridgeSeconds"] as? Int
    r.watchHeartRate = d["watchHeartRate"] as? Bool
    return r
}

private func rides(_ a: [String: Any]) -> [Ride] {
    let all = (fixtures[a.str("rides")] as! [[String: Any]]).map(fixtureRide)
    return a["count"].map { Array(all.prefix(($0 as! NSNumber).intValue)) } ?? all
}

private func fixtureRide(id: String) -> Ride {
    (fixtures["hist"] as! [[String: Any]]).map(fixtureRide).first { $0.id.uuidString == id.uppercased() }!
}

private func samples(_ a: [String: Any]) -> [Ride.Sample] {
    if let id = a["ride"] as? String { return fixtureRide(id: id).samples }
    return ride(["date": 0, "name": "", "distanceKm": 0, "samples": a["samples"]!]).samples
}

private func insight(_ i: Insight) -> [String: Any] {
    switch i {
    case .record(let r): ["type": "record", "record": "\(r)"]
    case .zoneFocus(let z, let p): ["type": "zoneFocus", "zone": z, "percent": p]
    case .vsSimilar(let p, let n): ["type": "vsSimilar", "percent": p, "rides": n]
    case .efficiency(let p): ["type": "efficiency", "percent": p]
    case .strongFinish(let p): ["type": "strongFinish", "percent": p]
    case .faded(let p): ["type": "faded", "percent": p]
    case .heartDrift(let b): ["type": "heartDrift", "bpm": b]
    }
}

private enum VectorEval {
    // swiftlint:disable:next cyclomatic_complexity function_body_length
    static func run(_ fn: String, _ a: [String: Any]) throws -> Any {
        switch fn {
        // shared helpers, power
        case "levels.device": return BikeLevels.device(UInt8(a.int("app")), lo: a.int("lo"), hi: a.int("hi"))
        case "levels.app": return Int(BikeLevels.app(a.int("device"), lo: a.int("lo"), hi: a.int("hi")))
        case "levels.speed": return BikeLevels.speed(cadence: a.int("cadence"))
        case "bytes.sum8": return Int([UInt8](a.data("hex")).sum8)
        case "bytes.xor8": return Int([UInt8](a.data("hex")).xor8)
        case "power.estimate": return BikeManager.estimatedWatts(level: a.u8("level"), cadence: a.int("cadence"), factor: a.dbl("factor"))
        case "power.distanceStep":
            let base = Date(timeIntervalSince1970: 1000)
            let dt = a["dt"] as? NSNumber
            return BikeManager.distanceStep(speedKmh: a.dbl("speedKmh"), since: dt == nil ? nil : base,
                                            now: base.addingTimeInterval(dt?.doubleValue ?? 0))
        case "erg.level":
            return Int(ErgController.level(forWatts: a.int("watts"), cadence: a.dbl("cadence"), factor: a.dbl("factor"), minLevel: a.int("minLevel")))
        case "manager.looksLikeFitness": return BikeManager.looksLikeFitnessEquipment(name: a.str("name"), services: a.services())
        case "drivers.match":
            return opt(BikeDrivers.driver(name: a.str("name"), advertisedServices: a.services()).map { String(describing: $0) })

        // FTMS + standard sensors
        case "ftms.indoorBikeData":
            guard let d = FTMSParser.indoorBikeData(a.data("hex")) else { return NSNull() }
            return ["speedKmh": opt(d.speedKmh), "cadence": opt(d.cadence), "distanceMeters": opt(d.distanceMeters),
                    "resistance": opt(d.resistance), "power": opt(d.power), "heartRate": opt(d.heartRate)]
        case "ftms.features":
            guard let f = FTMSParser.features(a.data("hex")) else { return NSNull() }
            return ["powerMeasurement": f.powerMeasurement, "resistanceTarget": f.resistanceTarget,
                    "powerTarget": f.powerTarget, "simulation": f.simulation]
        case "ftms.range": return range(FTMSParser.resistanceRange(a.data("hex")))
        case "ftms.deviceValue":
            return FTMSResistanceRange(min: a.dbl("min"), max: a.dbl("max"), step: a.dbl("step"))
                .deviceValue(forAppLevel: a.u8("level"), appMax: a.u8("appMax"))
        case "ftms.appLevel":
            return Int(FTMSResistanceRange(min: a.dbl("min"), max: a.dbl("max"), step: a.dbl("step"))
                .appLevel(forDeviceValue: a.dbl("value"), appMax: a.u8("appMax")))
        case "ftms.controlPoint":
            return opt(FTMSParser.controlPointResponse(a.data("hex")).map { ["opcode": Int($0.opcode), "result": Int($0.result.rawValue)] })
        case "ftms.cmd":
            let v = a.dbl("value")
            switch a.str("op") {
            case "setResistance": return hex(FTMSCommand.setResistance(v))
            case "setResistance16": return hex(FTMSCommand.setResistance16(v))
            case "setTargetPower": return hex(FTMSCommand.setTargetPower(Int(v)))
            case "simulation": return hex(FTMSCommand.simulation(gradePercent: v))
            case "requestControl": return hex(FTMSCommand.requestControl)
            case "startOrResume": return hex(FTMSCommand.startOrResume)
            default: return hex(FTMSCommand.stop)
            }
        case "ftms.quirks":
            let q = FTMSQuirks(name: a.str("name"))
            return ["readOnly": q.readOnly, "deviceRange": range(q.deviceRange), "levelScale": q.levelScale,
                    "twoByteResistance": q.twoByteResistance, "forceResistanceLevel": q.forceResistanceLevel,
                    "forcePowerTarget": q.forcePowerTarget, "minResistanceInterval": q.minResistanceInterval,
                    "controlRetryDelay": q.controlRetryDelay, "resendEveryTick": q.resendEveryTick,
                    "wakeWithSimulation": q.wakeWithSimulation, "stopBeforeStart": q.stopBeforeStart,
                    "sendLevelTimes10": q.sendLevelTimes10, "ignoresReportedLevel": q.ignoresReportedLevel]
        case "cps.power":
            return opt(CyclingParser.power(a.data("hex")).map { ["power": $0.power, "wheel": rev($0.wheel), "crank": rev($0.crank)] })
        case "csc.measure":
            return opt(CyclingParser.speedCadence(a.data("hex")).map { ["wheel": rev($0.wheel), "crank": rev($0.crank)] })
        case "cadence.track":
            var t = CadenceTracker()
            return a.list("steps").map { s -> Int in
                let now = Date(timeIntervalSince1970: s.dbl("t"))
                if s["expire"] != nil {
                    t.expire(now: now)
                } else {
                    t.update(RevolutionData(revolutions: s.int("revolutions"), eventTime: s.int("eventTime")),
                             ticksPerSecond: s.dbl("tps"), now: now)
                }
                return t.rpm
            }

        // drivers
        case "pitpat.parse": return reading(PitPatDriver.parse(a.data("hex")))
        case "pitpat.resistance": return hex(PitPatDriver.resistanceCommand(UInt8(clamping: a.int("level"))))
        case "domyos.parse": return reading(DomyosDriver.parse(a.data("hex")))
        case "domyos.resistance": return hex(DomyosDriver.resistanceCommand(a.int("level")))
        case "domyos.init": return DomyosDriver.initCommands(startPressed: a.bool("startPressed")).map(hex)
        case "domyos.reassemble":
            var pending = Data()
            return (a["chunks"] as! [String]).map { opt(DomyosDriver.reassemble(pending: &pending, hexData($0)).map(hex)) }
        case "echelon.parse":
            switch EchelonDriver.parse(a.data("hex")) {
            case .level(let l): return ["type": "level", "level": Int(l)]
            case .range(let lo, let hi): return ["type": "range", "min": lo, "max": hi]
            case .metrics(let c, let km): return ["type": "metrics", "cadence": c, "distanceKm": km]
            case .locked: return ["type": "locked"]
            case .unlocked: return ["type": "unlocked"]
            case nil: return NSNull()
            }
        case "echelon.poll": return hex(EchelonDriver.pollCommand(a.u8("counter")))
        case "echelon.resistance": return hex(EchelonDriver.resistanceCommand(a.u8("level")))
        case "echelon.watts": return EchelonDriver.watts(level: a.int("level"), cadence: a.int("cadence"))
        case "sportstech.parse": return reading(SportstechDriver.parse(a.data("hex")))
        case "sportstech.resistance": return hex(SportstechDriver.resistanceCommand(a.int("level")))
        case "yesoul.parse": return reading(YesoulDriver.parse(a.data("hex")))
        case "fitshow.variant": return opt(FitShowDriver.variant(name: a.str("name")).map { "\($0)" })
        case "fitshow.parse": return reading(FitShowDriver.parse(a.data("hex"), variant: fitShow(a.str("variant"))))
        case "fitshow.resistance": return hex(FitShowDriver.resistanceCommand(a.int("level")))
        case "fitshow.init": return FitShowDriver.initCommands(fitShow(a.str("variant"))).map(hex)
        case "fitshow.looksLikeBike": return FitShowDriver.looksLikeBikeAnswer(a.data("hex"))
        case "schwinn170.run":
            var s = Schwinn170Driver.State()
            return a.list("steps").map { step -> Any in
                let now = Date(timeIntervalSince1970: step.dbl("t"))
                return step["idle"] != nil ? reading(Schwinn170Driver.idle(&s, now: now))
                    : reading(Schwinn170Driver.apply(step.data("hex"), to: &s, now: now))
            }
        case "lifespan.run":
            var s = LifespanDriver.State()
            return a.list("steps").map { reading(LifespanDriver.apply($0.data("hex"), query: $0.u8("query"), to: &s)) }
        case "lifespan.watts": return LifespanDriver.watts(raw: a.int("raw"), level: a.int("level"), cadence: a.int("cadence"))
        case "keep.parseOld": return reading(KeepDriver.parseOld(a.data("hex")))
        case "keep.payloads":
            return ["oldInit": KeepDriver.oldInit.map(hex), "deviceID": hex(KeepDriver.deviceIDPayload), "auth": hex(KeepDriver.authPayload),
                    "mode": hex(KeepDriver.modePayload), "status": hex(KeepDriver.statusPayload), "metricsQuery": hex(KeepDriver.metricsQuery)]
        case "keep.frame":
            return hex(KeepDriver.frame(payload: [UInt8](a.data("payload")), seq: UInt16(a.int("seq")), session: UInt32(a.int("session"))))
        case "keep.crc16": return Int(KeepDriver.crc16([UInt8](a.data("hex"))))
        case "keep.varint": return hex(KeepDriver.varint((a["value"] as! NSNumber).uint64Value))
        case "keep.resistancePayload": return hex(KeepDriver.resistancePayload(a.int("level")))
        case "keep.fields":
            return opt(KeepDriver.fields([UInt8](a.data("hex"))).map { Dictionary(uniqueKeysWithValues: $0.map { ("\($0.key)", $0.value) }) })
        case "keep.parseNew":
            switch KeepDriver.parseNew(body: a.data("hex")) {
            case .metrics(let r): return ["type": "metrics", "reading": reading(r)]
            case .level(let l): return ["type": "level", "level": Int(l)]
            case nil: return NSNull()
            }
        case "keep.extract":
            var buffer = Data()
            return (a["chunks"] as! [String]).map { chunk -> [String] in
                buffer.append(hexData(chunk))
                return KeepDriver.extractFrames(&buffer).map(hex)
            }
        case "keep.extractFramed":
            let payloads = (a["payloads"] as! [String]).map { [UInt8](hexData($0)) }
            var buffer = Data(payloads.enumerated().flatMap {
                KeepDriver.frame(payload: $0.element, seq: UInt16(0xA0 + $0.offset * 0x100), session: UInt32(a.int("session")))
            })
            return KeepDriver.extractFrames(&buffer).map(hex)
        case "sole.parse": return reading(SoleDriver.parse(a.data("hex")))
        case "sole.parseLevel": return opt(SoleDriver.parseLevel(a.data("hex")))
        case "sole.step": return opt(SoleDriver.step(from: a.int("from"), to: a.int("to")).map(hex))
        case "sole.init": return (a.bool("r92") ? SoleDriver.initR92 : SoleDriver.initLCB).map(hex)
        case "toorx.variant":
            return opt(ToorxDriver.variant(name: a.str("name")).map {
                ["name": $0.name, "id": hex($0.id), "resistanceID": Int($0.resistanceID), "lengths": $0.lengths.sorted(),
                 "speedFromCadence": $0.speedFromCadence, "init": $0.initSequence.map(hex)] as [String: Any]
            })
        case "toorx.parse": return reading(ToorxDriver.parse(a.data("hex"), variant: ToorxDriver.variant(name: a.str("name"))!))
        case "toorx.resistance": return hex(ToorxDriver.resistanceCommand(a.int("level"), variant: ToorxDriver.variant(name: a.str("name"))!))
        case "toorx.poll": return hex(ToorxDriver.pollCommand(ToorxDriver.variant(name: a.str("name"))!))
        case "sportsplus.variant": return opt(SportsplusDriver.variant(name: a.str("name")).map { "\($0)" })
        case "sportsplus.poll": return hex(SportsplusDriver.pollCommand(a.int("level")))
        case "sportsplus.run":
            let v: SportsplusDriver.Variant = ["cardiofit": .cardiofit, "ht": .ht, "care": .care][a.str("variant")]!
            var s = SportsplusDriver.State()
            return (a["steps"] as! [String]).map { h -> [String: Any] in
                let changed = SportsplusDriver.apply(hexData(h), variant: v, to: &s)
                return ["changed": changed, "cadence": s.cadence, "speedKmh": s.speedKmh, "watts": s.watts]
            }
        case "skandika.poll": return hex(SkandikaDriver.pollCommand(a.int("level")))
        case "skandika.isX2000": return SkandikaDriver.isX2000(name: a.str("name"))
        case "skandika.run":
            var s = SkandikaDriver.State()
            return (a["steps"] as! [String]).map { h -> [String: Any] in
                let changed = SkandikaDriver.apply(hexData(h), to: &s, x2000: a.bool("x2000"))
                return ["changed": changed, "cadence": s.cadence, "speedKmh": s.speedKmh, "watts": s.watts, "level": opt(s.level)]
            }
        case "ultrasport.parse": return reading(UltrasportDriver.parse(a.data("hex")))
        case "pafers.parse": return reading(PafersDriver.parse(a.data("hex")))
        case "pafers.resistance": return hex(PafersDriver.resistanceCommand(a.int("level")))
        case "nautilus.parse": return reading(NautilusDriver.parse(a.data("hex"), milesPerHour: a.bool("mph")))
        case "flywheel.frame": return hex(FlywheelDriver.frame(id: a.u8("id"), data: [UInt8](a.data("hex"))))
        case "flywheel.extract":
            var buffer: [UInt8] = []
            return (a["chunks"] as! [String]).map { chunk -> [[String: Any]] in
                buffer += hexData(chunk)
                return FlywheelDriver.extractFrames(&buffer).map { ["id": Int($0.id), "data": hex($0.data)] }
            }
        case "flywheel.parseLive": return reading(FlywheelDriver.parseLive([UInt8](a.data("hex"))))
        case "mcf.frame": return hex(MCFDriver.frame(a.u8("cmd"), [UInt8](a.data("hex"))))
        case "mcf.parse": return reading(MCFDriver.parse(a.data("hex")))
        case "horizon.resistance": return hex(HorizonGR7Driver.resistanceCommand(a.int("level")))
        case "horizon.parseVendor": return reading(HorizonGR7Driver.parseVendor(a.data("hex")))
        case "inspire.parse": return reading(InspireDriver.parse(a.data("hex")))
        case "chrono.parse": return reading(ChronoDriver.parse(a.data("hex")))
        case "volava.parse": return reading(VolavaDriver.parse(a.data("hex")))
        case "xcx.parse": return reading(XCXDriver.parse(a.data("hex")))
        case "mepanel.run":
            var s = MePanelDriver.State()
            return (a["steps"] as! [String]).map { h -> [String: Any] in
                let changed = MePanelDriver.apply(hexData(h), to: &s)
                return ["changed": changed, "cadence": s.cadence, "speedKmh": s.speedKmh, "watts": s.watts]
            }
        case "apex.parse": return reading(ApexDriver.parse(a.data("hex")))
        case "apex.command": return opt(ApexDriver.command(atSecond: a.int("t")).map(hex))
        case "technogym.resistance": return hex(TechnogymDriver.resistanceCommand(a.int("level100")))
        case "technogym.power": return hex(TechnogymDriver.powerCommand(a.int("watts")))
        case "cycleops.watts": return CycleOpsDriver.watts(forLevel100: a.int("level100"))
        case "cycleops.erg": return hex(CycleOpsDriver.ergCommand(a.int("watts")))
        case "bkool.init": return BkoolDriver.initPages(fitnessBike: a.bool("fitnessBike")).map(hex)
        case "bkool.power": return hex(BkoolDriver.powerPage(a.int("watts")))
        case "bkool.grade": return hex(BkoolDriver.gradePage(a.dbl("grade")))
        case "bkool.vendorCadence": return opt(BkoolDriver.vendorCadence(a.data("hex")))
        case "kettler.power": return hex(KettlerC12Driver.powerCommand(a.int("watts"), seq: a.u8("seq")))
        case "npe.level": return opt(NPECableDriver.level(fromUART: a.data("hex")).map { Int($0) })

        // programs
        case "program.presets":
            return TrainingProgram.presets.map { ["id": $0.id, "totalSeconds": $0.totalSeconds, "steps": steps($0)] as [String: Any] }
        case "program.freeRide":
            let p = TrainingProgram.freeRide(minutes: a.int("minutes"))
            return ["id": p.id, "totalSeconds": p.totalSeconds, "steps": steps(p)]
        case "program.ftp": return ProgramRunner.ftp(fromAverageWatts: a.int("avg"))
        case "program.format": return ProgramRunner.format(a.int("seconds"))
        case "zwo.parse":
            guard let p = try? ZwoImporter.parse(Data(a.str("xml").utf8), fallbackName: a.str("fallback")) else { return NSNull() }
            return ["name": p.name, "totalSeconds": p.totalSeconds, "steps": steps(p)]

        // rides
        case "ride.stats":
            let r = ride(a)
            return ["duration": r.duration, "kcal": r.kcal, "avgWatts": r.avgWatts, "maxWatts": r.maxWatts,
                    "avgHeartRate": r.avgHeartRate, "maxHeartRate": r.maxHeartRate, "avgCadence": r.avgCadence,
                    "avgSpeed": r.avgSpeed, "avgResistance": r.avgResistance]
        case "ride.distances": return RideExport.distances(ride(a))
        case "export.tcx": return RideExport.tcx(ride(a))
        case "export.fit": return hex(RideExport.fit(ride(a)))
        case "export.fitCRC": return Int(RideExport.fitCRC([UInt8](a.data("hex"))))
        case "zones.limits": return HeartZones.limits(maxHR: a.int("maxHR"))
        case "zones.zone": return HeartZones.zone(a.int("bpm"), limits: (a["limits"] as! [NSNumber]).map(\.intValue))
        case "zones.valid": return opt(HeartZones.valid((a["limits"] as! [NSNumber]).map(\.intValue)))
        // 1.0.1 + Pro
        case "ride.longestNonstop": return Ride.longestNonstop(samples(a))
        case "ride.zoneSeconds": return Ride.zoneSeconds(samples(a), limits: (a["limits"] as! [NSNumber]).map(\.intValue))
        case "ride.splits":
            return Ride.splits(samples(a), unitKm: a.dbl("unitKm")).map {
                ["id": $0.id, "seconds": $0.seconds, "avgWatts": $0.avgWatts, "avgHeartRate": $0.avgHeartRate]
            }
        case "ride.minutesPerDay":
            return Dictionary(uniqueKeysWithValues: Ride.minutesPerDay(rides(a), calendar: utc).map { ("\(Int($0.key.timeIntervalSince1970))", $0.value) })
        case "ach.evaluate":
            let r = Achievements.evaluate(rides(a), weeklyGoal: a.int("goal"), calendar: utc)
            let s = r.stats
            return ["unlocked": r.unlocked.mapValues { $0.timeIntervalSince1970 },
                    "byRide": Dictionary(uniqueKeysWithValues: r.byRide.map { ($0.key.uuidString.lowercased(), $0.value) }),
                    "stats": ["rides": s.rides, "km": s.km, "seconds": s.seconds, "bestNonstop": s.bestNonstop, "earlyBird": s.earlyBird,
                              "nightOwl": s.nightOwl, "completedPrograms": s.completedPrograms.sorted(), "ftp": s.ftp, "bridge": s.bridge,
                              "watch": s.watch, "bestStreak": s.bestStreak, "currentStreak": s.currentStreak, "winterRides": s.winterRides] as [String: Any]]
        case "ach.week":
            let w = Achievements.week(rides(a), goal: a.int("goal"), now: Date(timeIntervalSince1970: a.dbl("now")), calendar: utc)
            return [w.rides, w.streak]
        case "ach.winterPhase": return "\(Achievements.winterPhase(now: Date(timeIntervalSince1970: a.dbl("now")), calendar: utc))"
        case "plan.sessions":
            return TrainingPlan(aim: a.str("aim"), perWeek: a.int("perWeek"), start: .now).sessions(week: a.int("week"))
        case "plan.progress":
            let plan = TrainingPlan(aim: a.str("aim"), perWeek: a.int("perWeek"), start: Date(timeIntervalSince1970: a.dbl("start")))
            let p = plan.progress(rides(a), now: Date(timeIntervalSince1970: a.dbl("now")), calendar: utc)
            return ["week": p.week, "done": p.done, "next": p.next.map { [$0.week, $0.index] } ?? NSNull()] as [String: Any]
        case "insights.make":
            return RideInsights.make(fixtureRide(id: a.str("ride")), earlier: rides(a), zoneLimits: (a["limits"] as! [NSNumber]).map(\.intValue)).map(insight)
        case "insights.similar":
            return RideInsights.similar(to: fixtureRide(id: a.str("ride")), in: rides(a)).map { $0.id.uuidString.lowercased() }
        default: throw VectorError(fn: fn)
        }
    }

    static func fitShow(_ s: String) -> FitShowDriver.Variant {
        ["merach": .merach, "virtufit": .virtufit, "h9110": .h9110, "generic": .generic][s]!
    }
}
