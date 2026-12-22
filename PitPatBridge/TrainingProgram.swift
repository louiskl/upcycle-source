// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import Foundation

/// A training: a list of timed steps. Resistance is relative to the flat-ground level from the
/// settings, so trainings scale with whatever the rider calibrated as "easy". A step without a
/// resistance leaves it alone (free riding: the rider or MyWhoosh controls it).
struct TrainingProgram: Identifiable, Hashable, Codable {
    struct Step: Hashable, Codable {
        let name: String
        let seconds: Int
        let resistanceDelta: Int?
        /// ERG step: hold this share of the rider's FTP (e.g. 0.9 = 90 %).
        var ftpPercent: Double? = nil
        /// The FTP test's all-out block: its average power sets the new FTP.
        var measuresFTP = false
        /// Treadmill: hill in % the app sets for this step.
        var incline: Double? = nil
        /// Treadmill: suggested speed in km/h, only shown – the belt speed changes on the runner's tap alone.
        var speedHint: Double? = nil

        /// One number for "how hard" for the workout graph, across all step kinds.
        var intensity: Double? {
            // Treadmill: hill plus how far the suggested speed is above an easy 5 km/h walk.
            resistanceDelta.map(Double.init) ?? ftpPercent.map { ($0 - 0.75) * 30 } ?? incline.map { $0 + ((speedHint ?? 5) - 5) * 2 }
        }
    }

    let id: String
    let name: String
    let detail: String
    let steps: [Step]

    var totalSeconds: Int { steps.reduce(0) { $0 + $1.seconds } }

    private static func repeated(_ count: Int, _ block: [Step]) -> [Step] {
        (0..<count).flatMap { _ in block }
    }

    private static let warmUp = Step(name: String(localized: "Einfahren"), seconds: 300, resistanceDelta: 0)
    private static let coolDown = Step(name: String(localized: "Ausfahren"), seconds: 300, resistanceDelta: -3)

    /// Free riding for a fixed time - the clock counts down, resistance stays manual.
    static func freeRide(minutes: Int) -> TrainingProgram {
        TrainingProgram(id: "free-\(minutes)", name: String(localized: "Freies Fahren \(minutes) min"), detail: String(localized: "Widerstand selbst wählen"),
                        steps: [Step(name: String(localized: "Freies Fahren"), seconds: minutes * 60, resistanceDelta: nil)])
    }

    /// Random intervals: hard efforts and recoveries of random length and strength between a
    /// fixed warm-up and cool-down. `intensity` 1...3 raises how hard the hard parts get.
    static func random(minutes: Int, intensity: Int) -> TrainingProgram {
        var steps = [warmUp]
        var left = max(minutes * 60 - 600, 120)
        while left > 0 {
            let work = min([20, 30, 45, 60, 90].randomElement()!, left)
            steps.append(Step(name: String(localized: "Hart"), seconds: work, resistanceDelta: Int.random(in: 3...(5 + 3 * intensity))))
            left -= work
            guard left > 0 else { break }
            let rest = min([30, 60, 90, 120].randomElement()!, left)
            steps.append(Step(name: String(localized: "Locker"), seconds: rest, resistanceDelta: Int.random(in: -3...0)))
            left -= rest
        }
        steps.append(coolDown)
        let label = ["", String(localized: "Leicht"), String(localized: "Mittel"), String(localized: "Hart")][intensity]
        return TrainingProgram(id: "random-\(UUID().uuidString)", name: String(localized: "Zufall \(minutes) min · \(label)"),
                               detail: String(localized: "\(steps.count - 2) zufällige Abschnitte"), steps: steps)
    }

    private static func walk(_ name: String, _ seconds: Int, _ incline: Double, _ speed: Double) -> Step {
        Step(name: name, seconds: seconds, resistanceDelta: nil, incline: incline, speedHint: speed)
    }
    private static let walkWarmUp = walk(String(localized: "Einfahren"), 300, 1, 4)
    private static let walkCoolDown = walk(String(localized: "Ausfahren"), 300, 0, 3.5)

    /// Treadmill programs (same as the core's `treadmillPresets`): they set the hill, the speed is a hint (safety).
    static let treadmillPresets: [TrainingProgram] = [
        TrainingProgram(
            id: "tm-walk-intervals", name: String(localized: "Geh-Intervalle"), detail: String(localized: "5 × 3 min zügig gehen, 2 min locker"),
            steps: [walkWarmUp] + repeated(5, [walk(String(localized: "Zügig"), 180, 1, 6), walk(String(localized: "Locker"), 120, 1, 4.5)]) + [walkCoolDown]),
        TrainingProgram(
            id: "tm-hill-walk", name: String(localized: "Hügel-Walk"), detail: String(localized: "Steigung in 3-min-Stufen hoch bis 10 % und wieder runter"),
            steps: [walkWarmUp] + [2.0, 4, 6, 8].map { walk(String(localized: "Anstieg"), 180, $0, 5) } + [walk(String(localized: "Gipfel"), 180, 10, 4.5)]
                + [8.0, 6, 4, 2].map { walk(String(localized: "Bergab"), 180, $0, 5) } + [walkCoolDown]),
        TrainingProgram(
            id: "tm-endurance-walk", name: String(localized: "Ausdauer-Walk 40"), detail: String(localized: "30 min zügig bei 5 % Steigung"),
            steps: [walkWarmUp, walk(String(localized: "Bergauf"), 1800, 5, 5.5), walkCoolDown]),
        TrainingProgram(
            id: "tm-run-intervals", name: String(localized: "Lauf-Intervalle"), detail: String(localized: "8 × 1 min laufen, 2 min gehen"),
            steps: [walkWarmUp] + repeated(8, [walk(String(localized: "Laufen"), 60, 1, 9), walk(String(localized: "Gehen"), 120, 1, 5)]) + [walkCoolDown]),
    ]

    /// The program list for a machine: treadmills get their own.
    static func presets(for kind: Equipment) -> [TrainingProgram] { kind == .treadmill ? treadmillPresets : presets }

    static let presets: [TrainingProgram] = [
        // First, and free: a gentle success for someone's very first ride (the App Store's
        // casual riders), before any intervals.
        TrainingProgram(
            id: "first-ride", name: String(localized: "Erstes Training"), detail: String(localized: "20 min locker mit sanften Wellen – zum Reinkommen"),
            steps: [warmUp] + repeated(2, [Step(name: String(localized: "Locker"), seconds: 180, resistanceDelta: 0),
                                            Step(name: String(localized: "Etwas zügiger"), seconds: 120, resistanceDelta: 2)]) + [coolDown]),
        TrainingProgram(
            id: "intervals", name: String(localized: "Intervalle 6×1"), detail: String(localized: "6 × 1 min hart, 2 min locker"),
            steps: [warmUp] + repeated(6, [Step(name: String(localized: "Hart"), seconds: 60, resistanceDelta: 8),
                                            Step(name: String(localized: "Locker"), seconds: 120, resistanceDelta: -2)]) + [coolDown]),
        TrainingProgram(
            id: "pyramid", name: String(localized: "Pyramide"), detail: String(localized: "In 2-min-Stufen hoch und wieder runter"),
            steps: [warmUp] + [2, 4, 6, 8, 6, 4, 2].map { (delta: Int) in
                Step(name: String(localized: "Stufe +\(delta)"), seconds: 120, resistanceDelta: delta)
            } + [coolDown]),
        TrainingProgram(
            id: "tabata", name: String(localized: "Tabata"), detail: String(localized: "8 × 20 s Vollgas, 10 s Pause"),
            steps: [warmUp] + repeated(8, [Step(name: String(localized: "Vollgas"), seconds: 20, resistanceDelta: 12),
                                            Step(name: String(localized: "Pause"), seconds: 10, resistanceDelta: -4)]) + [coolDown]),
        TrainingProgram(
            id: "hills", name: String(localized: "Bergtour"), detail: String(localized: "3 lange Anstiege mit Abfahrten"),
            steps: [warmUp] + repeated(3, [Step(name: String(localized: "Anstieg"), seconds: 180, resistanceDelta: 4),
                                            Step(name: String(localized: "Steil"), seconds: 120, resistanceDelta: 8),
                                            Step(name: String(localized: "Gipfel"), seconds: 60, resistanceDelta: 11),
                                            Step(name: String(localized: "Abfahrt"), seconds: 180, resistanceDelta: -3)]) + [coolDown]),
        TrainingProgram(
            id: "sweetspot", name: String(localized: "Sweet Spot"), detail: String(localized: "3 × 8 min zügig, 3 min locker"),
            steps: [warmUp] + repeated(3, [Step(name: String(localized: "Sweet Spot"), seconds: 480, resistanceDelta: 5),
                                            Step(name: String(localized: "Locker"), seconds: 180, resistanceDelta: -2)]) + [coolDown]),
        TrainingProgram(
            id: "sprints", name: String(localized: "Sprints"), detail: String(localized: "10 × 15 s Sprint, 45 s rollen"),
            steps: [warmUp] + repeated(10, [Step(name: String(localized: "Sprint"), seconds: 15, resistanceDelta: 10),
                                             Step(name: String(localized: "Rollen"), seconds: 45, resistanceDelta: -3)]) + [coolDown]),
        TrainingProgram(
            id: "endurance", name: String(localized: "Ausdauer 45"), detail: String(localized: "35 min gleichmäßig, leicht über flach"),
            steps: [warmUp, Step(name: String(localized: "Ausdauer"), seconds: 2100, resistanceDelta: 2), coolDown]),
        TrainingProgram(
            id: "ftp-test", name: String(localized: "Leistungstest"), detail: String(localized: "20 min so hart wie möglich – misst deine Leistung"),
            steps: [Step(name: String(localized: "Einfahren"), seconds: 600, resistanceDelta: 0)]
                + repeated(3, [Step(name: String(localized: "Antritt"), seconds: 60, resistanceDelta: 6),
                               Step(name: String(localized: "Locker"), seconds: 60, resistanceDelta: -2)])
                + [Step(name: String(localized: "Erholen"), seconds: 300, resistanceDelta: -2),
                   Step(name: String(localized: "20 min Vollgas"), seconds: 1200, resistanceDelta: nil, measuresFTP: true),
                   coolDown]),
        TrainingProgram(
            id: "erg-sweetspot", name: String(localized: "Auto-Watt Sweet Spot"), detail: String(localized: "3 × 8 min bei 90 % deiner Leistung – Watt werden gehalten"),
            steps: [Step(name: String(localized: "Einfahren"), seconds: 300, resistanceDelta: nil, ftpPercent: 0.55)]
                + repeated(3, [Step(name: String(localized: "Sweet Spot"), seconds: 480, resistanceDelta: nil, ftpPercent: 0.9),
                               Step(name: String(localized: "Locker"), seconds: 180, resistanceDelta: nil, ftpPercent: 0.55)])
                + [Step(name: String(localized: "Ausfahren"), seconds: 300, resistanceDelta: nil, ftpPercent: 0.5)]),
        TrainingProgram(
            id: "erg-vo2", name: String(localized: "Auto-Watt VO2max"), detail: String(localized: "5 × 3 min bei 110 % deiner Leistung"),
            steps: [Step(name: String(localized: "Einfahren"), seconds: 600, resistanceDelta: nil, ftpPercent: 0.55)]
                + repeated(5, [Step(name: String(localized: "Hart"), seconds: 180, resistanceDelta: nil, ftpPercent: 1.1),
                               Step(name: String(localized: "Locker"), seconds: 180, resistanceDelta: nil, ftpPercent: 0.5)])
                + [Step(name: String(localized: "Ausfahren"), seconds: 300, resistanceDelta: nil, ftpPercent: 0.5)]),
        TrainingProgram(
            id: "recovery", name: String(localized: "Regeneration"), detail: String(localized: "20 min ganz locker"),
            steps: [Step(name: String(localized: "Locker"), seconds: 1200, resistanceDelta: -3)]),
    ]
}

/// Walks through a training's steps and sets the resistance for each. The clock only runs
/// while the rider is pedalling and not paused, so a break doesn't eat into an interval.
final class ProgramRunner: ObservableObject {

    @Published private(set) var program: TrainingProgram?
    @Published private(set) var stepIndex = 0
    @Published private(set) var stepRemaining = 0
    @Published private(set) var isFinished = false
    @Published var isPaused = false
    /// The machine: step names read "Aufwärmen" instead of "Einfahren" off the bike.
    var equipment: () -> Equipment = { .bike }

    /// Current step name as shown (machine wording).
    var stepName: String? { currentStep.map { equipment().stepName($0.name) } }

    var onResistance: ((UInt8) -> Void)?
    /// ERG target for the current step (nil = no ERG).
    var onErgTarget: ((Int?) -> Void)?
    /// Treadmill step: set this hill (%).
    var onIncline: ((Double) -> Void)?
    var onStepChange: (() -> Void)?
    /// Every second of a step after its first.
    var onTick: (() -> Void)?
    /// Current power, for the FTP test.
    var currentWatts: () -> Int = { 0 }

    /// Set when an FTP test finishes its all-out block.
    @Published private(set) var ftpResult: Int?
    private var ftpSum = 0
    private var ftpCount = 0
    /// Read on every tick to decide whether the clock advances.
    var isPedaling: () -> Bool = { true }

    private var timer: Timer?

    var isRunning: Bool { program != nil && !isFinished }
    var currentStep: TrainingProgram.Step? { program.map { $0.steps[stepIndex] } }
    /// Only then does the training override manual / MyWhoosh resistance.
    var controlsResistance: Bool {
        isRunning && (currentStep?.resistanceDelta != nil || currentStep?.ftpPercent != nil || currentStep?.incline != nil)
    }

    /// "Hart · 0:42 (3/14)", nil while riding freely or after the training is done.
    var stepLabel: String? {
        guard isRunning, let program, let step = currentStep else { return nil }
        return "\(equipment().stepName(step.name)) · \(Self.format(stepRemaining)) (\(stepIndex + 1)/\(program.steps.count))"
    }

    var totalRemaining: Int {
        guard let program, isRunning else { return 0 }
        return stepRemaining + program.steps[(stepIndex + 1)...].reduce(0) { $0 + $1.seconds }
    }

    func start(_ program: TrainingProgram?) {
        stop()
        guard let program else { return }
        self.program = program
        isFinished = false
        ergDeclined = false
        enter(step: 0)
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        program = nil
        isFinished = false
        isPaused = false
        releaseErg()
    }

    /// Auto-Watt the program switched on itself. A rider's own Auto-Watt stays on through
    /// resistance steps (Peter, 13.12.2026: it switched off at every zone change).
    private var ergFromProgram = false

    /// The rider switched Auto-Watt off during the program: watt steps stop turning it back on
    /// until they switch it on again (Albert, 14.12.2026: it came back at every step).
    private var ergDeclined = false

    func riderSetErg(on: Bool) {
        guard program != nil else { return }
        ergDeclined = !on
        if !on { ergFromProgram = false }
    }

    private func releaseErg() {
        if ergFromProgram { onErgTarget?(nil) }
        ergFromProgram = false
    }

    func skipStep() {
        guard let program, isRunning else { return }
        finishFTPMeasurement()
        stepIndex + 1 < program.steps.count ? enter(step: stepIndex + 1) : finish()
    }

    private func tick() {
        guard isRunning, !isPaused, isPedaling() else { return }
        if currentStep?.measuresFTP == true {
            ftpSum += currentWatts()
            ftpCount += 1
        }
        stepRemaining -= 1
        if stepRemaining <= 0 { skipStep() } else { onTick?() }
    }

    private func enter(step index: Int) {
        guard let program else { return }
        stepIndex = index
        stepRemaining = program.steps[index].seconds
        let step = program.steps[index]
        if let pct = step.ftpPercent, !ergDeclined {
            onErgTarget?(Int((Double(UserDefaults.standard.ftp) * pct).rounded()))
            ergFromProgram = true
        } else if step.ftpPercent == nil {
            releaseErg()
        }
        if let delta = step.resistanceDelta { applyResistance(delta: delta) }
        if let incline = step.incline { onIncline?(incline) }
        if step.measuresFTP { ftpSum = 0; ftpCount = 0; ftpResult = nil }
        onStepChange?()
    }

    private func finish() {
        isFinished = true
        timer?.invalidate()
        releaseErg()
        if program?.steps.contains(where: { $0.resistanceDelta != nil }) == true { applyResistance(delta: 0) }
        onStepChange?()
    }

    private func applyResistance(delta: Int) {
        let base = UserDefaults.standard.flatResistance
        let level = min(max(base + delta, UserDefaults.standard.minResistance), Int(BikeManager.maxResistance))
        onResistance?(UInt8(level))
    }

    /// Standard 20-minute test: FTP ≈ 95 % of the average power. Needs at least 10 minutes
    /// of pedalling in the block, or the result would be meaningless.
    private func finishFTPMeasurement() {
        guard currentStep?.measuresFTP == true, ftpCount >= 600 else { return }
        let ftp = Self.ftp(fromAverageWatts: ftpSum / ftpCount)
        let d = UserDefaults.standard
        d.set(d.ftp, forKey: SettingsKey.ftpPrevious)
        d.set(Date(), forKey: SettingsKey.ftpTestedAt)
        d.set(ftp, forKey: SettingsKey.ftp)
        ftpResult = ftp
    }

    static func ftp(fromAverageWatts watts: Int) -> Int {
        Int((Double(watts) * 0.95).rounded())
    }

    static func format(_ seconds: Int) -> String {
        String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}
