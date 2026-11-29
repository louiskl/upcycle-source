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

        /// One number for "how hard" for the workout graph, across both step kinds.
        var intensity: Double? {
            resistanceDelta.map(Double.init) ?? ftpPercent.map { ($0 - 0.75) * 30 }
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

    static let presets: [TrainingProgram] = [
        // First, and free: a gentle success for someone's very first ride (the App Store's
        // casual riders), before any intervals.
        TrainingProgram(
            id: "first-ride", name: String(localized: "Erste Fahrt"), detail: String(localized: "20 min locker mit sanften Wellen – zum Reinkommen"),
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
            id: "ftp-test", name: String(localized: "FTP-Test"), detail: String(localized: "20 min so hart wie möglich – setzt deine Zonen"),
            steps: [Step(name: String(localized: "Einfahren"), seconds: 600, resistanceDelta: 0)]
                + repeated(3, [Step(name: String(localized: "Antritt"), seconds: 60, resistanceDelta: 6),
                               Step(name: String(localized: "Locker"), seconds: 60, resistanceDelta: -2)])
                + [Step(name: String(localized: "Erholen"), seconds: 300, resistanceDelta: -2),
                   Step(name: String(localized: "20 min Vollgas"), seconds: 1200, resistanceDelta: nil, measuresFTP: true),
                   coolDown]),
        TrainingProgram(
            id: "erg-sweetspot", name: String(localized: "ERG Sweet Spot"), detail: String(localized: "3 × 8 min bei 90 % FTP – Watt werden gehalten"),
            steps: [Step(name: String(localized: "Einfahren"), seconds: 300, resistanceDelta: nil, ftpPercent: 0.55)]
                + repeated(3, [Step(name: String(localized: "Sweet Spot"), seconds: 480, resistanceDelta: nil, ftpPercent: 0.9),
                               Step(name: String(localized: "Locker"), seconds: 180, resistanceDelta: nil, ftpPercent: 0.55)])
                + [Step(name: String(localized: "Ausfahren"), seconds: 300, resistanceDelta: nil, ftpPercent: 0.5)]),
        TrainingProgram(
            id: "erg-vo2", name: String(localized: "ERG VO2max"), detail: String(localized: "5 × 3 min bei 110 % FTP"),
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

    var onResistance: ((UInt8) -> Void)?
    /// ERG target for the current step (nil = no ERG).
    var onErgTarget: ((Int?) -> Void)?
    var onStepChange: (() -> Void)?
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
        isRunning && (currentStep?.resistanceDelta != nil || currentStep?.ftpPercent != nil)
    }

    /// "Hart · 0:42 (3/14)", nil while riding freely or after the training is done.
    var stepLabel: String? {
        guard isRunning, let program, let step = currentStep else { return nil }
        return "\(step.name) · \(Self.format(stepRemaining)) (\(stepIndex + 1)/\(program.steps.count))"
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
        enter(step: 0)
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        program = nil
        isFinished = false
        isPaused = false
        onErgTarget?(nil)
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
        if stepRemaining <= 0 { skipStep() }
    }

    private func enter(step index: Int) {
        guard let program else { return }
        stepIndex = index
        stepRemaining = program.steps[index].seconds
        let step = program.steps[index]
        onErgTarget?(step.ftpPercent.map { Int((Double(UserDefaults.standard.ftp) * $0).rounded()) })
        if let delta = step.resistanceDelta { applyResistance(delta: delta) }
        if step.measuresFTP { ftpSum = 0; ftpCount = 0; ftpResult = nil }
        onStepChange?()
    }

    private func finish() {
        isFinished = true
        timer?.invalidate()
        onErgTarget?(nil)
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
        UserDefaults.standard.set(ftp, forKey: SettingsKey.ftp)
        ftpResult = ftp
    }

    static func ftp(fromAverageWatts watts: Int) -> Int {
        Int((Double(watts) * 0.95).rounded())
    }

    static func format(_ seconds: Int) -> String {
        String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}
