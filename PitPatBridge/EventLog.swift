// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import Foundation

/// What the app did (launch, front/background, ride start/end, bike, watch), kept on disk so
/// "Report a problem" still shows it after iOS closed the app. No health data, no ride values.
enum EventLog {
    static let maxLines = 200

    private static var url: URL {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("events.log")
    }

    private static let stamp: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "dd.MM. HH:mm:ss"
        return f
    }()

    // ponytail: rewrites the whole file per event; fine for a few events a minute.
    static func add(_ event: String, at date: Date = Date()) {
        DispatchQueue.main.async {
            let lines = (text.isEmpty ? [] : text.components(separatedBy: "\n")) + ["\(stamp.string(from: date)) \(event)"]
            try? lines.suffix(maxLines).joined(separator: "\n").write(to: url, atomically: true, encoding: .utf8)
        }
    }

    static var text: String { (try? String(contentsOf: url, encoding: .utf8)) ?? "" }

    static func clear() { try? FileManager.default.removeItem(at: url) }
}

#if os(iOS)
import MetricKit

/// Why iOS ended the app last time (crash, memory, watchdog …), from MetricKit, into the event log. MetricKit
/// delivers on a later launch; the data stays on the device and only leaves with "Report a problem".
/// Tester report 10.12.2026: the app was gone twice in the background mid-ride, with no way to tell why.
final class ExitReasons: NSObject, MXMetricManagerSubscriber {
    static let shared = ExitReasons()
    func start() { MXMetricManager.shared.add(self) }

    func didReceive(_ payloads: [MXDiagnosticPayload]) {
        for crash in payloads.flatMap({ $0.crashDiagnostics ?? [] }) {
            let m = crash.metaData
            let parts = [crash.exceptionType.map { "exception \($0)" }, crash.exceptionCode.map { "code \($0)" },
                         crash.signal.map { "signal \($0)" }, crash.terminationReason, "\(m.applicationBuildVersion)"]
            EventLog.add("Absturz: " + parts.compactMap { $0 }.joined(separator: ", "))
        }
    }

    func didReceive(_ payloads: [MXMetricPayload]) {
        for p in payloads {
            guard let bg = p.applicationExitMetrics?.backgroundExitData else { continue }
            let counts = [("Speicher", bg.cumulativeMemoryResourceLimitExitCount), ("Speicherdruck", bg.cumulativeMemoryPressureExitCount),
                          ("CPU", bg.cumulativeCPUResourceLimitExitCount), ("Watchdog", bg.cumulativeAppWatchdogExitCount),
                          ("Absturz", bg.cumulativeAbnormalExitCount), ("Sperre", bg.cumulativeSuspendedWithLockedFileExitCount),
                          ("Zeit", bg.cumulativeBackgroundTaskAssertionTimeoutExitCount)].filter { $0.1 > 0 }
            guard !counts.isEmpty else { continue }
            EventLog.add("Im Hintergrund beendet (\(p.metaData?.applicationBuildVersion ?? "?")): "
                + counts.map { "\($0.0) \($0.1)" }.joined(separator: ", "))
        }
    }
}
#endif
