import Foundation

public struct CommandUsageRecord: Codable, Sendable, Equatable {
    public var count: Int
    public var lastUsed: Date

    public init(count: Int, lastUsed: Date) {
        self.count = count
        self.lastUsed = lastUsed
    }
}

/// Frecency (frequency + recency decay) tracker so Command Palette adapts to each user's top workflows.
public final class CommandFrecencyStore {
    private let storageURL: URL?
    private let defaultsKey: String?
    private var records: [String: CommandUsageRecord] = [:]

    public init(storageURL: URL) {
        self.storageURL = storageURL
        self.defaultsKey = nil
        load()
    }

    public init(defaultsKey: String? = "omnikit.commandFrecency") {
        self.storageURL = nil
        self.defaultsKey = defaultsKey
        load()
    }

    public func recordUse(id: String, now: Date = Date()) {
        guard !id.isEmpty else { return }
        var entry = records[id] ?? CommandUsageRecord(count: 0, lastUsed: now)
        entry.count += 1
        entry.lastUsed = now
        records[id] = entry
        if records.count > 250 {
            let trimmed = records.sorted { $0.value.lastUsed > $1.value.lastUsed }.prefix(200)
            records = Dictionary(uniqueKeysWithValues: trimmed.map { ($0.key, $0.value) })
        }
        save()
    }

    /// Returns a 0...60 additive score boost combining frequency and recency decay.
    public func frecencyBoost(for id: String, now: Date = Date()) -> Int {
        guard let record = records[id] else { return 0 }
        let score = rawScore(for: record, now: now)
        return min(60, max(1, Int((score * 6.0).rounded())))
    }

    public func topIDs(limit: Int = 5, now: Date = Date()) -> [String] {
        guard limit > 0 else { return [] }
        return records
            .map { (id: $0.key, score: rawScore(for: $0.value, now: now), last: $0.value.lastUsed) }
            .sorted { lhs, rhs in
                if abs(lhs.score - rhs.score) > 0.01 {
                    return lhs.score > rhs.score
                }
                return lhs.last > rhs.last
            }
            .prefix(limit)
            .map(\.id)
    }

    public func allRecords() -> [String: CommandUsageRecord] {
        records
    }

    public func clearAll() {
        records.removeAll()
        save()
    }

    private func rawScore(for record: CommandUsageRecord, now: Date) -> Double {
        let age = max(0, now.timeIntervalSince(record.lastUsed))
        let recencyMultiplier: Double
        if age < 3_600 {
            recencyMultiplier = 4.0
        } else if age < 86_400 {
            recencyMultiplier = 2.5
        } else if age < 7 * 86_400 {
            recencyMultiplier = 1.5
        } else {
            recencyMultiplier = 1.0
        }
        return log2(Double(max(1, record.count)) + 1.0) * recencyMultiplier
    }

    private func load() {
        if let storageURL,
           let data = try? Data(contentsOf: storageURL),
           let decoded = try? JSONDecoder().decode([String: CommandUsageRecord].self, from: data) {
            records = decoded
            return
        }
        if let defaultsKey,
           let data = UserDefaults.standard.data(forKey: defaultsKey),
           let decoded = try? JSONDecoder().decode([String: CommandUsageRecord].self, from: data) {
            records = decoded
        }
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(records) else { return }
        if let storageURL {
            try? FileManager.default.createDirectory(at: storageURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? data.write(to: storageURL, options: .atomic)
        } else if let defaultsKey {
            UserDefaults.standard.set(data, forKey: defaultsKey)
        }
    }
}
