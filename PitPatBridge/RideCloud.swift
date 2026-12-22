// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Louis Manuel Klinke, Upcycle contributions. See NOTICE for upstream attribution.

import Foundation
import WidgetKit

/// Copies of all rides in the rider's own iCloud (hidden app folder), so history and medals come back on a new
/// iPhone or after a reinstall. One small file per ride; a deleted ride leaves a `<id>.deleted` marker, because
/// a file that's merely missing may just not have arrived yet.
@MainActor final class RideCloud {
    static let shared = RideCloud()
    nonisolated static let key = "rideCloud"
    static let changed = Notification.Name("RideCloudChanged")

    static var isOn: Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }
    static var isAvailable: Bool { FileManager.default.ubiquityIdentityToken != nil }

    private var folder: URL?
    private var query: NSMetadataQuery?
    private var starting = false
    private var gathered = false
    private var busy = false
    private var again = false
    /// Files already asked for, or unreadable (written by a newer version): not again in this run.
    private var requested = Set<UUID>()
    private var unreadable = Set<UUID>()

    /// Safe to call often (every time the app comes to the front).
    func start() {
        guard Self.isOn, Self.isAvailable, query == nil, !starting else { return }
        starting = true
        Task.detached(priority: .utility) {
            // May block for a while the first time (Apple: never on the main thread).
            let url = FileManager.default.url(forUbiquityContainerIdentifier: nil)?.appendingPathComponent("Rides", isDirectory: true)
            if let url { try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
            await self.watch(url)
        }
    }

    func stop() {
        query?.stop()
        query = nil
        gathered = false
        requested = []
    }

    private func watch(_ url: URL?) {
        starting = false
        guard let url, Self.isOn, query == nil else {
            if url == nil { EventLog.add("iCloud: kein Ordner") }
            return
        }
        folder = url
        let q = NSMetadataQuery()
        q.searchScopes = [NSMetadataQueryUbiquitousDataScope]
        q.predicate = NSPredicate(format: "%K LIKE '*.ride' OR %K LIKE '*.deleted'", NSMetadataItemFSNameKey, NSMetadataItemFSNameKey)
        for name in [Notification.Name.NSMetadataQueryDidFinishGathering, .NSMetadataQueryDidUpdate] {
            NotificationCenter.default.addObserver(forName: name, object: q, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.gathered = true
                    self?.sync()
                }
            }
        }
        query = q
        q.start()
    }

    /// Compares both sides and moves what's missing. Also called after a ride was saved or deleted.
    func sync() {
        guard let query, let folder, gathered else { return }
        guard !busy else { again = true; return }
        query.disableUpdates()
        var cloud = [UUID: URL](), waiting = [UUID: URL](), cloudDeleted = Set<UUID>()
        for case let item as NSMetadataItem in query.results {
            guard let url = item.value(forAttribute: NSMetadataItemURLKey) as? URL,
                  let id = UUID(uuidString: url.deletingPathExtension().lastPathComponent) else { continue }
            if url.pathExtension == "deleted" { cloudDeleted.insert(id); continue }
            cloud[id] = url
            if item.value(forAttribute: NSMetadataUbiquitousItemDownloadingStatusKey) as? String == NSMetadataUbiquitousItemDownloadingStatusNotDownloaded {
                waiting[id] = url
            }
        }
        query.enableUpdates()

        let plan = Self.plan(local: Set(RideStore.all().map(\.id)), deleted: RideStore.deleted,
                             cloud: Set(cloud.keys), cloudDeleted: cloudDeleted)
        for id in plan.fetch { if let url = waiting[id], requested.insert(id).inserted { try? FileManager.default.startDownloadingUbiquitousItem(at: url) } }
        let ready = plan.fetch.filter { waiting[$0] == nil && !unreadable.contains($0) }.compactMap { id in cloud[id].map { (id, $0) } }
        guard !(plan.upload.isEmpty && plan.mark.isEmpty && plan.remove.isEmpty && ready.isEmpty) else { return }

        busy = true
        Task.detached(priority: .utility) {
            var uploaded = 0
            for id in plan.upload {
                guard let ride = RideStore.load(id), let data = Self.encode(ride) else { continue }
                if Self.write(data, to: folder.appendingPathComponent("\(id).ride")) { uploaded += 1 }
            }
            for id in plan.mark where Self.write(Data(), to: folder.appendingPathComponent("\(id).deleted")) {
                try? FileManager.default.removeItem(at: folder.appendingPathComponent("\(id).ride"))
            }
            var fetched = [Ride](), failed = Set<UUID>()
            for (id, url) in ready {
                if let ride = Self.read(url).flatMap(Self.decode), ride.id == id {
                    RideStore.writeFile(ride)
                    fetched.append(ride.summary)
                } else { failed.insert(id) }
            }
            await self.finish(fetched, remove: plan.remove, failed: failed, uploaded: uploaded)
        }
    }

    private func finish(_ fetched: [Ride], remove: Set<UUID>, failed: Set<UUID>, uploaded: Int) {
        busy = false
        unreadable.formUnion(failed)
        // Deleted here while it was being fetched: stays deleted.
        let gone = RideStore.deleted
        RideStore.addToIndex(fetched.filter { !gone.contains($0.id) })
        for id in remove { RideStore.delete(id) }
        EventLog.add("iCloud: \(uploaded) gesichert, \(fetched.count) geholt, \(remove.count) entfernt, \(failed.count) unlesbar")
        if !fetched.isEmpty || !remove.isEmpty {
            NotificationCenter.default.post(name: Self.changed, object: nil)
            WidgetCenter.shared.reloadAllTimelines()
        }
        if again { again = false; sync() }
    }

    // MARK: - Pure parts (tested)

    struct Plan: Equatable {
        var upload, fetch, remove, mark: Set<UUID>
    }

    /// `deleted`: rides the rider deleted here; `cloudDeleted`: markers in iCloud. A marker always wins.
    nonisolated static func plan(local: Set<UUID>, deleted: Set<UUID>, cloud: Set<UUID>, cloudDeleted: Set<UUID>) -> Plan {
        let gone = deleted.union(cloudDeleted)
        return Plan(upload: local.subtracting(cloud).subtracting(gone), fetch: cloud.subtracting(local).subtracting(gone),
                    remove: local.intersection(cloudDeleted), mark: deleted.subtracting(cloudDeleted))
    }

    /// Without heart rate: Apple allows no health data in iCloud (Review Guideline 5.1.3).
    nonisolated static func encode(_ ride: Ride) -> Data? {
        var copy = Ride(id: ride.id, date: ride.date, name: ride.name, distanceKm: ride.distanceKm, samples: ride.samples.map {
            .init(t: $0.t, watts: $0.watts, cadence: $0.cadence, speed: $0.speed, heartRate: 0, resistance: $0.resistance)
        })
        copy.programId = ride.programId
        copy.completedProgram = ride.completedProgram
        copy.bridgeSeconds = ride.bridgeSeconds
        copy.watchHeartRate = ride.watchHeartRate   // only "a watch was there", for its medal
        copy.badges = ride.badges
        copy.equipment = ride.equipment
        return try? (JSONEncoder().encode(copy) as NSData).compressed(using: .zlib) as Data
    }

    nonisolated static func decode(_ data: Data) -> Ride? {
        guard let json = try? (data as NSData).decompressed(using: .zlib) as Data else { return nil }
        return try? JSONDecoder().decode(Ride.self, from: json)
    }

    nonisolated private static func write(_ data: Data, to url: URL) -> Bool {
        var error: NSError?, ok = false
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &error) {
            ok = (try? data.write(to: $0, options: .atomic)) != nil
        }
        return ok
    }

    nonisolated private static func read(_ url: URL) -> Data? {
        var error: NSError?, data: Data?
        NSFileCoordinator().coordinate(readingItemAt: url, options: .withoutChanges, error: &error) { data = try? Data(contentsOf: $0) }
        return data
    }
}
