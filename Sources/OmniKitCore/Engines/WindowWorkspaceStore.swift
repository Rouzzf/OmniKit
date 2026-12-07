import Foundation

public struct WindowLayoutEntry: Identifiable, Codable, Sendable, Equatable {
    public let id: UUID
    public let bundleID: String
    public let appName: String
    public let relX: Double
    public let relY: Double
    public let relWidth: Double
    public let relHeight: Double
    public let displayID: UInt32?

    public init(
        id: UUID = UUID(),
        bundleID: String,
        appName: String,
        relX: Double,
        relY: Double,
        relWidth: Double,
        relHeight: Double,
        displayID: UInt32? = nil
    ) {
        self.id = id
        self.bundleID = bundleID
        self.appName = appName
        self.relX = relX
        self.relY = relY
        self.relWidth = relWidth
        self.relHeight = relHeight
        self.displayID = displayID
    }
}

public struct WindowWorkspacePreset: Identifiable, Codable, Sendable, Equatable {
    public let id: UUID
    public var name: String
    public var entries: [WindowLayoutEntry]
    public var updatedAt: Date

    public init(id: UUID = UUID(), name: String, entries: [WindowLayoutEntry], updatedAt: Date = Date()) {
        self.id = id
        self.name = name
        self.entries = entries
        self.updatedAt = updatedAt
    }
}

/// Persists multi-window workspace presets for 1-click desktop arrangement restoration.
public final class WindowWorkspaceStore {
    private let fileURL: URL?
    public private(set) var presets: [WindowWorkspacePreset] = []

    public init(storageDirectory: URL? = nil) {
        self.fileURL = storageDirectory?.appendingPathComponent("window_workspaces.json")
        load()
    }

    public func load() {
        guard let url = fileURL,
              let data = try? Data(contentsOf: url),
              let decoded = try? JSONDecoder().decode([WindowWorkspacePreset].self, from: data) else {
            presets = []
            return
        }
        presets = decoded
    }

    @discardableResult
    public func savePreset(name: String, entries: [WindowLayoutEntry]) -> WindowWorkspacePreset {
        let preset = WindowWorkspacePreset(name: name, entries: entries)
        presets.insert(preset, at: 0)
        persist()
        return preset
    }

    public func delete(id: UUID) {
        presets.removeAll { $0.id == id }
        persist()
    }

    public func replaceAll(_ next: [WindowWorkspacePreset]) {
        presets = next
        persist()
    }

    private func persist() {
        guard let url = fileURL else { return }
        if let dir = fileURL?.deletingLastPathComponent() {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        if let data = try? JSONEncoder().encode(presets) {
            try? data.write(to: url, options: .atomic)
        }
    }
}
