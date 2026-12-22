import Foundation

public struct ScreenshotHistoryEntry: Identifiable, Codable, Sendable, Equatable {
    public let id: UUID
    public let createdAt: Date
    public let width: Int
    public let height: Int
    public let fileName: String
    public let label: String
    public let sourceMode: String

    public init(
        id: UUID = UUID(),
        createdAt: Date = Date(),
        width: Int,
        height: Int,
        fileName: String,
        label: String,
        sourceMode: String
    ) {
        self.id = id
        self.createdAt = createdAt
        self.width = width
        self.height = height
        self.fileName = fileName
        self.label = label
        self.sourceMode = sourceMode
    }
}

/// Stores up to `maxEntries` lossless PNG captures on disk for non-destructive re-editing.
public final class ScreenshotHistoryStore {
    public let maxEntries: Int
    public let directoryURL: URL?
    public private(set) var entries: [ScreenshotHistoryEntry] = []
    private let indexFileName = "index.json"

    public init(storageDirectory: URL? = nil, maxEntries: Int = 20) {
        self.maxEntries = max(1, maxEntries)
        self.directoryURL = storageDirectory?.appendingPathComponent("ScreenshotHistory", isDirectory: true)
        reload()
    }

    public func reload() {
        guard let dir = directoryURL else {
            entries = []
            return
        }
        let indexURL = dir.appendingPathComponent(indexFileName)
        guard FileManager.default.fileExists(atPath: indexURL.path) else {
            entries = []
            return
        }
        if let data = try? Data(contentsOf: indexURL),
           let decoded = try? JSONDecoder.iso.decode([ScreenshotHistoryEntry].self, from: data) {
            entries = decoded.filter { entry in
                FileManager.default.fileExists(atPath: dir.appendingPathComponent(entry.fileName).path)
            }
            return
        }
        let backupURL = dir.appendingPathComponent("index.corrupt.json")
        if !FileManager.default.fileExists(atPath: backupURL.path) {
            try? FileManager.default.copyItem(at: indexURL, to: backupURL)
        }
        entries = []
    }

    @discardableResult
    public func record(
        pngData: Data,
        width: Int,
        height: Int,
        label: String,
        sourceMode: String,
        createdAt: Date = Date()
    ) -> ScreenshotHistoryEntry? {
        guard let dir = directoryURL, !pngData.isEmpty else { return nil }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let id = UUID()
        let fileName = "cap_\(id.uuidString).png"
        let fileURL = dir.appendingPathComponent(fileName)
        do {
            try pngData.write(to: fileURL, options: .atomic)
        } catch {
            return nil
        }

        let entry = ScreenshotHistoryEntry(
            id: id,
            createdAt: createdAt,
            width: width,
            height: height,
            fileName: fileName,
            label: label,
            sourceMode: sourceMode
        )
        entries.insert(entry, at: 0)

        if entries.count > maxEntries {
            let evicted = entries.suffix(from: maxEntries)
            for old in evicted {
                try? FileManager.default.removeItem(at: dir.appendingPathComponent(old.fileName))
            }
            entries = Array(entries.prefix(maxEntries))
        }
        saveIndex()
        return entry
    }

    public func imageURL(for entry: ScreenshotHistoryEntry) -> URL? {
        guard let dir = directoryURL else { return nil }
        let url = dir.appendingPathComponent(entry.fileName)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    public func delete(id: UUID) {
        guard let dir = directoryURL else { return }
        let removed = entries.filter { $0.id == id }
        for item in removed {
            try? FileManager.default.removeItem(at: dir.appendingPathComponent(item.fileName))
        }
        entries.removeAll { $0.id == id }
        saveIndex()
    }

    public func clearAll() {
        guard let dir = directoryURL else { return }
        for item in entries {
            try? FileManager.default.removeItem(at: dir.appendingPathComponent(item.fileName))
        }
        entries.removeAll()
        saveIndex()
    }

    private func saveIndex() {
        guard let dir = directoryURL else { return }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if let data = try? JSONEncoder.iso.encode(entries) {
            try? data.write(to: dir.appendingPathComponent(indexFileName), options: .atomic)
        }
    }
}

private extension JSONEncoder {
    static var iso: JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        return e
    }
}

private extension JSONDecoder {
    static var iso: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }
}
