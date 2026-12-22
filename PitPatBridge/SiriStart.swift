// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import AppIntents

/// "Starte mein Training mit Upcycle" (Siri, Shortcuts, Spotlight, Action button): opens the app, which starts
/// the ride as soon as the machine is connected. Same as tapping START – a treadmill belt never moves by voice.
struct StartTrainingIntent: AppIntent {
    static let title: LocalizedStringResource = "Training starten"
    static let description = IntentDescription("Öffnet Upcycle und startet dein Training, sobald dein Gerät verbunden ist.")
    static let openAppWhenRun = true

    @MainActor func perform() async throws -> some IntentResult {
        SiriStart.shared.requestedAt = .now
        return .result()
    }
}

struct UpcycleShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: StartTrainingIntent(),
                    phrases: ["Starte mein Training mit \(.applicationName)",
                              "Training starten mit \(.applicationName)",
                              "Starte \(.applicationName)"],
                    shortTitle: "Training starten", systemImageName: "figure.indoor.cycle")
    }
    static let shortcutTileColor: ShortcutTileColor = .lime
}

/// The wish to start, until the machine is connected. Too old = forgotten: a ride must not start
/// by itself long after the rider asked.
@MainActor final class SiriStart: ObservableObject {
    static let shared = SiriStart()
    static let window: TimeInterval = 90
    @Published var requestedAt: Date?

    /// True once if there's a fresh wish.
    func take(now: Date = .now) -> Bool {
        defer { requestedAt = nil }
        return requestedAt.map { now.timeIntervalSince($0) < Self.window } ?? false
    }

    /// Today's plan session (bikes only), else nil = keep what's selected.
    static func planned(_ equipment: Equipment) -> TrainingProgram? {
        guard equipment == .bike, let plan = TrainingPlan.load(), let next = plan.progress(RideStore.all()).next else { return nil }
        return TrainingPlan.program(plan.sessions(week: next.week)[next.index])
    }
}
