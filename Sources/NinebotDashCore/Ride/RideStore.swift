// Copyright (c) 2026 Fancy (zyfzsi) <https://github.com/zyfzsi/NinebotDash>
// SPDX-License-Identifier: GPL-3.0-only
// Licensed under the GNU General Public License v3.0 with additional terms under Section 7 (see NOTICE).

import Foundation

/// Flat-file JSON storage for ride records: one `<uuid>.json` per ride plus an
/// in-memory cache. Rides are small (1 Hz), so a plain directory scan is enough
/// and keeps the format inspectable / shareable.
public final class RideStore: @unchecked Sendable {
    public static let shared = RideStore()

    /// Newest N rides are kept; older ones are pruned to bound disk usage.
    public static let maxRecords = 200

    private let directory: URL
    private let queue = DispatchQueue(label: "com.ninebotdash.ride.store", qos: .utility)
    private let lock = NSLock()
    private var cache: [RideRecord]?

    public init(directory: URL? = nil) {
        if let directory {
            self.directory = directory
        } else {
            let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            self.directory = base.appendingPathComponent("Rides", isDirectory: true)
        }
    }

    public var directoryURL: URL { directory }

    public func loadAll() -> [RideRecord] {
        lock.lock()
        if let cache {
            lock.unlock()
            return cache
        }
        lock.unlock()

        let records = readFromDisk()
        lock.lock()
        cache = records
        lock.unlock()
        return records
    }

    public func save(_ record: RideRecord) {
        let url = directory.appendingPathComponent("\(record.id.uuidString).json")
        queue.async { [directory] in
            do {
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                let encoder = JSONEncoder()
                encoder.dateEncodingStrategy = .secondsSince1970
                let data = try encoder.encode(record)
                try data.write(to: url, options: .atomic)
                self.pruneIfNeeded()
            } catch {
                // Persisting a ride must never crash a live dashboard session.
            }
        }

        lock.lock()
        var next = cache ?? readFromDisk()
        next.removeAll { $0.id == record.id }
        next.insert(record, at: 0)
        cache = next
        lock.unlock()
    }

    public func delete(id: UUID) {
        let url = directory.appendingPathComponent("\(id.uuidString).json")
        queue.async {
            try? FileManager.default.removeItem(at: url)
        }
        lock.lock()
        cache?.removeAll { $0.id == id }
        lock.unlock()
    }

    public func deleteAll() {
        queue.async { [directory] in
            try? FileManager.default.removeItem(at: directory)
        }
        lock.lock()
        cache = []
        lock.unlock()
    }

    // MARK: - Private

    /// 最近若干条有效骑行的加权平均电耗（Wh/km，正数）。无足够数据时返回 nil。
    public func recentWhPerKm(minDistanceKm: Double = 2.0, limit: Int = 10) -> Double? {
        let records = loadAll().prefix(limit).filter { $0.distanceKm >= minDistanceKm }
        guard !records.isEmpty else { return nil }
        var energy: Double = 0
        var distance: Double = 0
        for record in records {
            let e = abs(record.energyWh)
            guard e > 1 else { continue }
            energy += e
            distance += record.distanceKm
        }
        guard distance > 0.5, energy > 0 else { return nil }
        return energy / distance
    }

    private func readFromDisk() -> [RideRecord] {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else {
            return []
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        var records: [RideRecord] = []
        records.reserveCapacity(files.count)
        for url in files where url.pathExtension.lowercased() == "json" {
            guard let data = try? Data(contentsOf: url),
                  let record = try? decoder.decode(RideRecord.self, from: data) else { continue }
            records.append(record)
        }
        records.sort { $0.startedAt > $1.startedAt }
        return records
    }

    private func pruneIfNeeded() {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.contentModificationDateKey]) else {
            return
        }
        let jsons = files.filter { $0.pathExtension.lowercased() == "json" }
        guard jsons.count > RideStore.maxRecords else { return }
        let sorted = jsons.sorted { lhs, rhs in
            let l = (try? lhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            let r = (try? rhs.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
            return l > r
        }
        for url in sorted.dropFirst(RideStore.maxRecords) {
            try? fm.removeItem(at: url)
        }
    }
}
