// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import Foundation

/// The rider's own trainings (built in the editor or imported from .zwo), stored as JSON.
final class CustomWorkouts: ObservableObject {
    @Published private(set) var all: [TrainingProgram] = []

    private let url: URL

    init(url: URL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("custom-workouts.json")) {
        self.url = url
        if let data = try? Data(contentsOf: url),
           let list = try? JSONDecoder().decode([TrainingProgram].self, from: data) {
            all = list
        }
    }

    func save(_ workout: TrainingProgram) {
        if let i = all.firstIndex(where: { $0.id == workout.id }) { all[i] = workout } else { all.insert(workout, at: 0) }
        persist()
    }

    func delete(_ id: String) {
        all.removeAll { $0.id == id }
        persist()
    }

    private func persist() {
        try? JSONEncoder().encode(all).write(to: url, options: .atomic)
    }

    static func newID() -> String { "custom-\(UUID().uuidString)" }
}

// MARK: - Zwift .zwo import

/// Turns a Zwift workout file into our steps. Power in .zwo is a share of FTP, which maps
/// straight onto ERG steps (`ftpPercent`). Ramps (warm-up, cool-down, Ramp) become 1-minute
/// steps that climb or fall, so the graph and the ERG target follow the ramp.
enum ZwoImporter {
    struct Failure: Error, LocalizedError {
        var errorDescription: String? { String(localized: "Diese Datei ist kein gültiges Zwift-Workout (.zwo).") }
    }

    static func parse(_ data: Data, fallbackName: String = String(localized: "Import")) throws -> TrainingProgram {
        let delegate = Collector()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        guard parser.parse(), delegate.sawWorkout, !delegate.steps.isEmpty else { throw Failure() }
        let name = delegate.name.trimmingCharacters(in: .whitespacesAndNewlines)
        return TrainingProgram(id: CustomWorkouts.newID(), name: name.isEmpty ? fallbackName : name,
                               detail: String(localized: "Importiert aus Zwift"), steps: delegate.steps)
    }

    private final class Collector: NSObject, XMLParserDelegate {
        var steps: [TrainingProgram.Step] = []
        var name = ""
        var sawWorkout = false
        private var inName = false

        func parser(_ parser: XMLParser, didStartElement element: String, namespaceURI: String?,
                    qualifiedName: String?, attributes a: [String: String]) {
            func num(_ key: String) -> Double? { a.first { $0.key.lowercased() == key.lowercased() }.flatMap { Double($0.value) } }
            let duration = Int(num("Duration") ?? 0)
            switch element.lowercased() {
            case "workout": sawWorkout = true
            case "name": inName = true
            case "steadystate":
                if let p = num("Power") { steps.append(step(for: p, seconds: duration)) }
            case "warmup", "cooldown", "ramp":
                let low = num("PowerLow") ?? 0.5, high = num("PowerHigh") ?? low
                let label = element.lowercased() == "warmup" ? String(localized: "Einfahren") : (element.lowercased() == "cooldown" ? String(localized: "Ausfahren") : nil)
                steps += ramp(from: low, to: high, seconds: duration, name: label)
            case "intervalst":
                let repeats = Int(num("Repeat") ?? 1)
                let on = step(for: num("OnPower") ?? 1, seconds: Int(num("OnDuration") ?? 0))
                let off = step(for: num("OffPower") ?? 0.5, seconds: Int(num("OffDuration") ?? 0))
                for _ in 0..<max(repeats, 1) { steps += [on, off].filter { $0.seconds > 0 } }
            case "freeride", "maxeffort":
                if duration > 0 {
                    steps.append(TrainingProgram.Step(name: element.lowercased() == "maxeffort" ? String(localized: "Vollgas") : String(localized: "Frei"),
                                                      seconds: duration, resistanceDelta: nil))
                }
            default:
                break
            }
        }

        func parser(_ parser: XMLParser, didEndElement element: String, namespaceURI: String?, qualifiedName: String?) {
            if element.lowercased() == "name" { inName = false }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            if inName { name += string }
        }

        private func step(for power: Double, seconds: Int, name: String? = nil) -> TrainingProgram.Step {
            TrainingProgram.Step(name: name ?? ZwoImporter.label(for: power), seconds: seconds,
                                 resistanceDelta: nil, ftpPercent: (power * 100).rounded() / 100)
        }

        private func ramp(from low: Double, to high: Double, seconds: Int, name: String?) -> [TrainingProgram.Step] {
            guard seconds > 0 else { return [] }
            let chunks = max(1, min(seconds / 60, 10))
            let base = seconds / chunks
            return (0..<chunks).map { i in
                let t = chunks == 1 ? 0.5 : Double(i) / Double(chunks - 1)
                let len = i == chunks - 1 ? seconds - base * (chunks - 1) : base
                return step(for: low + (high - low) * t, seconds: len, name: name)
            }
        }
    }

    static func label(for power: Double) -> String {
        switch power {
        case ..<0.6: return String(localized: "Locker")
        case ..<0.76: return String(localized: "Ausdauer")
        case ..<0.91: return String(localized: "Tempo")
        case ..<1.06: return String(localized: "Schwelle")
        default: return String(localized: "Hart")
        }
    }
}
