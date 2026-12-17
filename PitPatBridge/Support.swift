// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import Foundation
import UIKit

/// Support contact and legal links in one place. Fill these in before the release; empty
/// values hide the matching button instead of opening a dead link.
enum AppLinks {
    static let supportEmail = "info@klinkewebdesign.com"
    static let privacyURL = "https://louiskl.github.io/upcycle-site/privacy.html"
    static let imprintURL = "https://louiskl.github.io/upcycle-site/imprint.html"
    /// For App Store Connect: Support-URL.
    static let supportURL = "https://louiskl.github.io/upcycle-site/"
    // Site source: docs/site, published from the public repo louiskl/upcycle-site.

    static var version: String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let b = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        return "\(v) (\(b))"
    }
}

/// What a support request needs to find a bike or connection problem - and nothing about the
/// rider's health: no heart rate values, no rides, no Health data.
struct DiagnosticsReport {
    var appVersion: String
    var system: String
    var device: String
    var bikeStatus: String
    var driver: String
    var candidates: [String]
    var unknownDevices: [String]
    /// Every other Bluetooth name seen: a machine with an unusual name shows up here (Kettler Skylon S, 14.12.2026).
    var otherDevices: [String] = []
    var lastPacket: String
    var bridge: String
    var watch: String
    var events: String

    var text: String {
        var lines = [
            "Upcycle \(appVersion) · \(system) · \(device)",
            "",
            "Bike: \(bikeStatus)",
            "Treiber: \(driver)",
            "Gefundene Bikes:",
        ]
        lines += candidates.isEmpty ? ["  –"] : candidates.map { "  \($0)" }
        lines.append("Nicht unterstützte Fitnessgeräte:")
        lines += unknownDevices.isEmpty ? ["  –"] : unknownDevices.map { "  \($0)" }
        lines.append("Andere Bluetooth-Geräte: " + (otherDevices.isEmpty ? "–" : otherDevices.joined(separator: ", ")))
        lines += [
            "Letzte Bike-Pakete:\n  \(lastPacket)",
            "Brücke (Rad-App): \(bridge)" + (FTMSPeripheralManager.garminMode ? " · Garmin-Modus an" : ""),
            "Zusatz-Sensoren: \(ExtraSensors.shared.reportLine)",
            "Apple Watch: \(watch)",
            "",
            "Ablauf:",
            events.isEmpty ? "  –" : events,
        ]
        return lines.joined(separator: "\n")
    }

    static func current(bike: BikeManager, ftms: FTMSPeripheralManager, watch: WatchLink) -> DiagnosticsReport {
        var size = utsname()
        uname(&size)
        let model = withUnsafeBytes(of: &size.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        return DiagnosticsReport(
            appVersion: AppLinks.version,
            system: "iOS \(UIDevice.current.systemVersion)",
            device: model,
            bikeStatus: bike.isDemo ? "Demo" : (bike.isConnected ? "verbunden" : bike.statusText),
            driver: bike.driverName + (bike.isBetaDriver ? " (Beta)" : "")
                + (bike.capabilities.measuresPower ? ", echte Watt" : ", Watt geschätzt"),
            candidates: bike.candidates.map { "\($0.name) → \($0.driverName)\($0.isBeta ? " (Beta)" : "") RSSI \($0.rssi)" },
            unknownDevices: bike.unknownFitnessDevices,
            otherDevices: Array(bike.discoveredDeviceNames.prefix(40)),
            // Several packets, not one: beta bikes mix packet types (Schwinn 170: 14/17/20 B).
            lastPacket: bike.packetHistory.isEmpty ? bike.lastRawPacket : bike.packetHistory.suffix(8).joined(separator: "\n  "),
            bridge: ftms.subscriberCount > 0 ? "verbunden (\(ftms.subscribedChannels.joined(separator: ", ")))" : "nicht verbunden",
            watch: "\(watch.watchState?.rawValue ?? "–"), \(watch.isReachable ? "erreichbar" : "nicht erreichbar") · \(watch.diagnostics)",
            events: EventLog.text)
    }
}
