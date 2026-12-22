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
public final class ScreenshotHistoryStore: @unchecked Sendable {
    public let maxEntries: Int
    public let directoryURL: URL?
    private let lock = NSLock()
    private var _entries: [ScreenshotHistoryEntry] = []
    public var entries: [ScreenshotHistoryEntry] {
        lock.lock()
        defer { lock.unlock() }
        return _entries
    }
    private let indexFileName = "index.json"

    public init(storageDirectory: URL? = nil, maxEntries: Int = 20) {
        self.maxEntries = max(1, maxEntries)
        self.directoryURL = storageDirectory?.appendingPathComponent("ScreenshotHistory", isDirectory: true)
        reload()
    }

    public static func isSafeFileName(_ name: String, in directoryURL: URL) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              trimmed != ".",
              trimmed != "..",
              !trimmed.contains("/"),
              !trimmed.contains("\\"),
              !trimmed.contains(".."),
              !trimmed.contains("\0") else {
            return false
        }
        let candidate = directoryURL.appendingPathComponent(trimmed).standardizedFileURL
        return candidate.deletingLastPathComponent() == directoryURL.standardizedFileURL
    }

    public func reload() {
        lock.lock()
        defer { lock.unlock() }
        guard let dir = directoryURL else {
            _entries = []
            return
        }
        let indexURL = dir.appendingPathComponent(indexFileName)
        guard FileManager.default.fileExists(atPath: indexURL.path) else {
            _entries = []
            return
        }
        if let data = try? Data(contentsOf: indexURL),
           let decoded = try? JSONDecoder.iso.decode([ScreenshotHistoryEntry].self, from: data) {
            let valid = decoded.filter { entry in
                Self.isSafeFileName(entry.fileName, in: dir)
                    && FileManager.default.fileExists(atPath: dir.appendingPathComponent(entry.fileName).path)
            }
            _entries = valid
            if valid.count != decoded.count {
                saveIndexLocked()
            }
            return
        }
        let backupURL = dir.appendingPathComponent("index.corrupt.json")
        if !FileManager.default.fileExists(atPath: backupURL.path) {
            try? FileManager.default.copyItem(at: indexURL, to: backupURL)
        }
        removeOrphanedCaptureFiles(in: dir)
        _entries = []
        saveIndexLocked()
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
        lock.lock()
        defer { lock.unlock() }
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
        _entries.insert(entry, at: 0)

        if _entries.count > maxEntries {
            let evicted = _entries.suffix(from: maxEntries)
            for old in evicted where Self.isSafeFileName(old.fileName, in: dir) {
                try? FileManager.default.removeItem(at: dir.appendingPathComponent(old.fileName))
            }
            _entries = Array(_entries.prefix(maxEntries))
        }
        saveIndexLocked()
        return entry
    }

    public func imageURL(for entry: ScreenshotHistoryEntry) -> URL? {
        guard let dir = directoryURL, Self.isSafeFileName(entry.fileName, in: dir) else { return nil }
        let url = dir.appendingPathComponent(entry.fileName)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    public func delete(id: UUID) {
        lock.lock()
        defer { lock.unlock() }
        guard let dir = directoryURL else { return }
        let removed = _entries.filter { $0.id == id }
        for item in removed where Self.isSafeFileName(item.fileName, in: dir) {
            try? FileManager.default.removeItem(at: dir.appendingPathComponent(item.fileName))
        }
        _entries.removeAll { $0.id == id }
        saveIndexLocked()
    }

    public func clearAll() {
        lock.lock()
        defer { lock.unlock() }
        guard let dir = directoryURL else { return }
        for item in _entries where Self.isSafeFileName(item.fileName, in: dir) {
            try? FileManager.default.removeItem(at: dir.appendingPathComponent(item.fileName))
        }
        removeOrphanedCaptureFiles(in: dir)
        _entries.removeAll()
        saveIndexLocked()
    }

    private func removeOrphanedCaptureFiles(in dir: URL) {
        guard let items = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { return }
        for url in items where url.lastPathComponent.hasPrefix("cap_") && url.pathExtension.lowercased() == "png" {
            try? FileManager.default.removeItem(at: url)
        }
    }

    private func saveIndexLocked() {
        guard let dir = directoryURL else { return }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if let data = try? JSONEncoder.iso.encode(_entries) {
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
