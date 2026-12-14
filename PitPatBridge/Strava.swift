// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import Foundation
import Observation
import Security

/// Strava upload without a backend: OAuth in the browser sheet, tokens in the Keychain,
/// rides as TCX through `POST /uploads`. Setup: docs/STRAVA.md.
@MainActor @Observable
final class Strava {
    static let shared = Strava()

    /// From Config/Strava.xcconfig via Info.plist; empty when not configured (section hidden).
    static let clientID = Bundle.main.object(forInfoDictionaryKey: "StravaClientID") as? String ?? ""
    // ponytail: the secret ships in the app and can be extracted; a tiny token-exchange proxy
    // is the fix (docs/STRAVA.md).
    private static let clientSecret = Bundle.main.object(forInfoDictionaryKey: "StravaClientSecret") as? String ?? ""
    /// Strava allows 10 athletes until it reviews the app, and reviews only once those are taken: TestFlight
    /// testers fill them, App Store users don't see Strava until then (14.12.2026). Debug builds always.
    static var isConfigured: Bool { !clientID.isEmpty && !clientSecret.isEmpty && (isBeta || allowsEveryone) }
    /// Flip to true once Strava raised the athlete capacity.
    static let allowsEveryone = false
    static var isBeta: Bool {
        #if DEBUG
        true
        #else
        Bundle.main.appStoreReceiptURL?.lastPathComponent == "sandboxReceipt"
        #endif
    }
    static let callbackScheme = "upcycle"
    nonisolated static let autoUploadKey = "stravaAutoUpload"

    private struct Token: Codable {
        var access_token: String
        var refresh_token: String
        var expires_at: Double
    }

    private struct UploadStatus: Decodable {
        let id: Int
        let error: String?
        let activity_id: Int?
    }

    private var token: Token? = Keychain.load().flatMap { try? JSONDecoder().decode(Token.self, from: $0) } {
        didSet { Keychain.save(token.flatMap { try? JSONEncoder().encode($0) }) }
    }
    var isConnected: Bool { token != nil }
    private(set) var uploading: Set<UUID> = []
    private(set) var errors: [UUID: String] = [:]
    /// Ride id → Strava activity id, so a ride is never uploaded twice.
    private(set) var activities = UserDefaults.standard.dictionary(forKey: "stravaActivities") as? [String: Int] ?? [:] {
        didSet { UserDefaults.standard.set(activities, forKey: "stravaActivities") }
    }

    func activityURL(_ ride: UUID) -> URL? {
        activities[ride.uuidString].flatMap { URL(string: "https://www.strava.com/activities/\($0)") }
    }

    var authorizeURL: URL {
        var c = URLComponents(string: "https://www.strava.com/oauth/mobile/authorize")!
        c.queryItems = [.init(name: "client_id", value: Self.clientID),
                        .init(name: "redirect_uri", value: "\(Self.callbackScheme)://localhost"),
                        .init(name: "response_type", value: "code"),
                        .init(name: "approval_prompt", value: "auto"),
                        .init(name: "scope", value: "activity:write")]
        return c.url!
    }

    /// Finishes the OAuth flow with the callback URL from the browser sheet.
    func connect(callback: URL) async throws {
        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        guard let code = items.first(where: { $0.name == "code" })?.value else {
            throw StravaError(items.first { $0.name == "error" }?.value ?? String(localized: "Abgebrochen"))
        }
        guard items.first(where: { $0.name == "scope" })?.value?.contains("activity:write") == true else {
            throw StravaError(String(localized: "Upload-Recht fehlt"))
        }
        token = try await tokenRequest(["code": code, "grant_type": "authorization_code"])
    }

    func disconnect() async {
        if let token {
            var req = URLRequest(url: URL(string: "https://www.strava.com/oauth/deauthorize")!)
            req.httpMethod = "POST"
            req.setValue("Bearer \(token.access_token)", forHTTPHeaderField: "Authorization")
            _ = try? await URLSession.shared.data(for: req)
        }
        token = nil
    }

    /// Uploads once; errors land in `errors[ride.id]` for the UI.
    func upload(_ ride: Ride) async {
        guard isConnected, activities[ride.id.uuidString] == nil, !uploading.contains(ride.id) else { return }
        uploading.insert(ride.id)
        errors[ride.id] = nil
        defer { uploading.remove(ride.id) }
        do {
            let full = ride.samples.isEmpty ? RideStore.load(ride.id) ?? ride : ride
            let boundary = UUID().uuidString
            var req = try await authorized("uploads")
            req.httpMethod = "POST"
            req.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
            req.httpBody = Self.multipart(boundary: boundary, fields: [
                "data_type": "tcx", "trainer": "1", "name": ride.name, "external_id": "\(ride.id).tcx",
            ], file: RideExport.data(full, .tcx), fileName: "\(ride.id).tcx")
            var status: UploadStatus = try await send(req)
            // Strava processes uploads asynchronously; usually a few seconds.
            for _ in 0..<30 where status.activity_id == nil && status.error == nil {
                try await Task.sleep(for: .seconds(2))
                status = try await send(try await authorized("uploads/\(status.id)"))
            }
            if let error = status.error {
                // Already on Strava (e.g. after a reinstall): just link it.
                if let existing = Self.duplicateID(error) { activities[ride.id.uuidString] = existing; return }
                throw StravaError(error)
            }
            guard let activity = status.activity_id else { throw StravaError(String(localized: "Zeitüberschreitung")) }
            activities[ride.id.uuidString] = activity
            // Uploads can't set the type; TCX "Biking" + trainer lands as indoor Ride. Best effort.
            var update = try await authorized("activities/\(activity)")
            update.httpMethod = "PUT"
            update.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            update.httpBody = Data("sport_type=VirtualRide".utf8)
            _ = try? await URLSession.shared.data(for: update)
        } catch {
            errors[ride.id] = error.localizedDescription
        }
    }

    private var verified: Set<UUID> = []

    /// Forgets the link when the activity was deleted on Strava, so the ride can go up again.
    /// An empty PUT is the only existence check `activity:write` allows (GET needs read scope);
    /// once per ride and app launch.
    func verify(_ ride: UUID) async {
        guard isConnected, let id = activities[ride.uuidString], verified.insert(ride).inserted,
              var req = try? await authorized("activities/\(id)") else { return }
        req.httpMethod = "PUT"
        if let (_, response) = try? await URLSession.shared.data(for: req),
           (response as? HTTPURLResponse)?.statusCode == 404 {
            activities[ride.uuidString] = nil
        }
    }

    /// Strava answers a re-upload with e.g. "x.tcx duplicate of <a href='/activities/123'>…".
    static func duplicateID(_ error: String) -> Int? {
        guard let match = error.firstMatch(of: #/duplicate of\D*(\d+)/#) else { return nil }
        return Int(match.1)
    }

    // MARK: - HTTP

    private func authorized(_ path: String) async throws -> URLRequest {
        guard var token else { throw StravaError(String(localized: "Nicht verbunden")) }
        if token.expires_at < Date().timeIntervalSince1970 + 60 {
            token = try await tokenRequest(["refresh_token": token.refresh_token, "grant_type": "refresh_token"])
            self.token = token
        }
        var req = URLRequest(url: URL(string: "https://www.strava.com/api/v3/\(path)")!)
        req.setValue("Bearer \(token.access_token)", forHTTPHeaderField: "Authorization")
        return req
    }

    private func tokenRequest(_ params: [String: String]) async throws -> Token {
        var req = URLRequest(url: URL(string: "https://www.strava.com/oauth/token")!)
        req.httpMethod = "POST"
        var form = URLComponents()
        form.queryItems = (params.merging(["client_id": Self.clientID, "client_secret": Self.clientSecret]) { a, _ in a })
            .map { URLQueryItem(name: $0.key, value: $0.value) }
        req.httpBody = Data((form.percentEncodedQuery ?? "").replacingOccurrences(of: "+", with: "%2B").utf8)
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        return try await send(req)
    }

    private func send<T: Decodable>(_ req: URLRequest) async throws -> T {
        let (data, response) = try await URLSession.shared.data(for: req)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else {
            if code == 401 { token = nil } // revoked on strava.com
            throw StravaError("Strava \(code)")
        }
        return try JSONDecoder().decode(T.self, from: data)
    }

    static func multipart(boundary: String, fields: [String: String], file: Data, fileName: String) -> Data {
        var body = Data()
        for (name, value) in fields {
            body += Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n".utf8)
        }
        body += Data(("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"\(fileName)\"\r\n"
                      + "Content-Type: application/octet-stream\r\n\r\n").utf8)
        body += file
        body += Data("\r\n--\(boundary)--\r\n".utf8)
        return body
    }
}

struct StravaError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

/// One generic-password item holding the token JSON.
private enum Keychain {
    private static let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                               kSecAttrService as String: "strava"]

    static func load() -> Data? {
        var result: AnyObject?
        let q = query.merging([kSecReturnData as String: true]) { a, _ in a }
        return SecItemCopyMatching(q as CFDictionary, &result) == errSecSuccess ? result as? Data : nil
    }

    static func save(_ data: Data?) {
        SecItemDelete(query as CFDictionary)
        guard let data else { return }
        let q = query.merging([kSecValueData as String: data,
                               kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock]) { a, _ in a }
        SecItemAdd(q as CFDictionary, nil)
    }
}
