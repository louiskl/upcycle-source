// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

@preconcurrency import AVFoundation

/// Speaks during a ride: every step with its length and watts, what comes next, halfway, the last
/// 30 seconds of a hard step, milestones. Pro, off until switched on. Music only gets quieter.
final class VoiceCoach: NSObject, AVSpeechSynthesizerDelegate {
    static let key = "voiceCoach"
    static var enabled: Bool { UserDefaults.standard.bool(forKey: key) }

    private let synth = AVSpeechSynthesizer()
    private lazy var voice = Self.bestVoice()

    override init() {
        super.init()
        synth.delegate = self
    }

    // MARK: - What to say

    /// The line for this second of the program, nil = quiet. `entered`: the step has just begun.
    static func line(_ program: TrainingProgram, step index: Int, remaining: Int, entered: Bool, ftp: Int,
                     name: (String) -> String = { $0 }) -> String? {
        let step = program.steps[index], total = program.totalSeconds
        let left = remaining + program.steps[(index + 1)...].reduce(0) { $0 + $1.seconds }
        let hard = step.measuresFTP || (step.intensity ?? 0) >= 3
        var parts: [String] = []
        if entered {
            if index == 0 { parts.append(String(localized: "Los geht's")) }
            parts += [name(step.name), spoken(step.seconds)]
            if let pct = step.ftpPercent { parts.append(String(localized: "\(Int((Double(ftp) * pct).rounded())) Watt")) }
            if let kmh = step.speedHint {
                parts.append(Measurement(value: Units.speed(kmh), unit: Units.imperial ? UnitSpeed.milesPerHour : .kilometersPerHour)
                    .formatted(.measurement(width: .wide, usage: .asProvided, numberFormatStyle: .number.precision(.fractionLength(0...1))).locale(locale)))
            }
        } else if remaining == 5, step.seconds >= 20 {
            parts.append(index + 1 < program.steps.count ? String(localized: "Gleich: \(name(program.steps[index + 1].name))")
                                                         : String(localized: "Gleich hast du es geschafft"))
        } else if hard, remaining == 30, step.seconds >= 60 {
            parts.append(index % 2 == 0 ? String(localized: "Noch 30 Sekunden. Zieh durch!") : String(localized: "Noch 30 Sekunden. Du schaffst das!"))
        } else if hard, step.seconds >= 120, remaining == step.seconds / 2, left != total / 2 {
            parts.append(String(localized: "Hälfte geschafft. Bleib dran!"))
        }
        if total >= 600, left == total / 2 { parts.append(String(localized: "Halbzeit! Noch \(spoken(left))")) }
        return parts.isEmpty ? nil : parts.joined(separator: ". ")
    }

    /// The app's language, not the phone's region: the voice has to fit the words.
    private static var locale: Locale { Locale(identifier: Bundle.main.preferredLocalizations.first ?? "en") }

    static func spoken(_ seconds: Int) -> String {
        Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .wide).locale(locale))
    }

    // MARK: - Speaking

    func tick(_ runner: ProgramRunner, entered: Bool) {
        guard let program = runner.program else { return }
        if runner.isFinished { return say(String(localized: "Geschafft! Starkes Training.")) }
        if let line = Self.line(program, step: runner.stepIndex, remaining: runner.stepRemaining, entered: entered,
                                ftp: UserDefaults.standard.ftp, name: runner.equipment().stepName) {
            // Skipping through steps: only the one we landed on.
            if entered { synth.stopSpeaking(at: .immediate) }
            say(line)
        }
    }

    /// Milestones; the split after every kilometer would be too much talk.
    func say(_ banner: RideMilestones.Banner) {
        guard banner.badge == nil else { return }
        say(banner.title + ". " + banner.subtitle)
    }

    func say(_ text: String) {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .voicePrompt, options: [.duckOthers, .interruptSpokenAudioAndMixWithOthers])
        try? session.setActive(true)
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = voice
        synth.speak(utterance)
    }

    func stop() { synth.stopSpeaking(at: .immediate) }

    private static func bestVoice() -> AVSpeechSynthesisVoice? {
        let language = locale.language.languageCode?.identifier ?? "en"
        let fallback = AVSpeechSynthesisVoice(language: language == "en" ? AVSpeechSynthesisVoice.currentLanguageCode() : language)
        // A downloaded better voice wins; the novelty voices are all standard quality.
        let better = AVSpeechSynthesisVoice.speechVoices().filter { $0.language.hasPrefix(language) && $0.quality != .default }
        return better.max { $0.quality.rawValue < $1.quality.rawValue } ?? (fallback?.language.hasPrefix(language) == true ? fallback : AVSpeechSynthesisVoice(language: language))
    }

    func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) { release() }
    func speechSynthesizer(_ s: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) { release() }

    /// Quiet again: the rider's music goes back to full volume.
    private func release() {
        DispatchQueue.main.async { [synth] in
            guard !synth.isSpeaking else { return }
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }
}
