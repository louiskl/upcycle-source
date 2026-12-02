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
