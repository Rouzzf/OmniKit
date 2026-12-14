import Foundation

public struct ScratchpadNote: Identifiable, Codable, Sendable, Equatable {
    public let id: UUID
    public var title: String
    public var content: String
    public var accentHex: String
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        title: String,
        content: String,
        accentHex: String,
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.content = content
        self.accentHex = accentHex
        self.updatedAt = updatedAt
    }
}

public final class ScratchpadStore {
    private let fileURL: URL
    public private(set) var notes: [ScratchpadNote] = []
    private let writeQueue = DispatchQueue(label: "com.omnikit.scratchpad.io", qos: .utility)
    private var pendingSaveWorkItem: DispatchWorkItem?

    public init(storageDirectory: URL) {
        try? FileManager.default.createDirectory(at: storageDirectory, withIntermediateDirectories: true)
        self.fileURL = storageDirectory.appendingPathComponent("scratchpad.json")
        load()
    }

    public func load() {
        let fm = FileManager.default
        if fm.fileExists(atPath: fileURL.path) {
            if let data = try? Data(contentsOf: fileURL),
               let decoded = try? JSONDecoder().decode([ScratchpadNote].self, from: data),
               !decoded.isEmpty {
                notes = decoded
                return
            }
            let backupURL = fileURL.deletingLastPathComponent().appendingPathComponent("scratchpad.corrupt.json")
            try? fm.removeItem(at: backupURL)
            try? fm.copyItem(at: fileURL, to: backupURL)
        }
        notes = Self.defaultNotes()
        saveImmediate()
    }

    public func update(_ note: ScratchpadNote, immediate: Bool = true) {
        var updated = note
        updated.updatedAt = Date()
        if let idx = notes.firstIndex(where: { $0.id == note.id }) {
            notes[idx] = updated
        } else {
            notes.append(updated)
        }
        if immediate {
            saveImmediate()
        } else {
            scheduleDebouncedSave()
        }
    }

    @discardableResult
    public func add(title: String, content: String = "", accentHex: String = "#3B82F6") -> ScratchpadNote {
        let item = ScratchpadNote(title: title, content: content, accentHex: accentHex)
        notes.append(item)
        saveImmediate()
        return item
    }

    public func delete(id: UUID) {
        notes.removeAll { $0.id == id }
        if notes.isEmpty {
            notes = Self.defaultNotes()
        }
        saveImmediate()
    }

    public func replaceAll(_ nextNotes: [ScratchpadNote]) {
        notes = nextNotes.isEmpty ? Self.defaultNotes() : nextNotes
        saveImmediate()
    }

    public func flushImmediately() {
        pendingSaveWorkItem?.cancel()
        pendingSaveWorkItem = nil
        saveImmediate()
    }

    private func scheduleDebouncedSave() {
        pendingSaveWorkItem?.cancel()
        let snapshot = notes
        let targetURL = fileURL
        let work = DispatchWorkItem {
            if let data = try? JSONEncoder().encode(snapshot) {
                try? data.write(to: targetURL, options: .atomic)
            }
        }
        pendingSaveWorkItem = work
        writeQueue.asyncAfter(deadline: .now() + .milliseconds(400), execute: work)
    }

    private func saveImmediate() {
        pendingSaveWorkItem?.cancel()
        pendingSaveWorkItem = nil
        let snapshot = notes
        let targetURL = fileURL
        writeQueue.sync {
            if let data = try? JSONEncoder().encode(snapshot) {
                try? data.write(to: targetURL, options: .atomic)
            }
        }
    }

    public static func defaultNotes() -> [ScratchpadNote] {
        [
            ScratchpadNote(
                title: OmniL10n.loc("灵感草稿"),
                content: OmniL10n.loc("# 随时记录你的想法\n\n支持即时行内数学与单位换算，例如在某行末尾输入 `=` 后点击「行内算式计算」：\n128 * 24 =\n10 in to cm\n"),
                accentHex: "#3B82F6"
            ),
            ScratchpadNote(
                title: OmniL10n.loc("临时代码"),
                content: "{\n  \"service\": \"OmniKit\",\n  \"status\": \"ready\"\n}\n",
                accentHex: "#10B981"
            ),
            ScratchpadNote(
                title: OmniL10n.loc("待办清单"),
                content: OmniL10n.loc("- [ ] 完成接口联调\n- [ ] 检查线上端口与监控\n- [ ] 更新本机 Homebrew 工具\n"),
                accentHex: "#F59E0B"
            ),
            ScratchpadNote(
                title: OmniL10n.loc("会议速记"),
                content: OmniL10n.loc("## 今日要点\n\n1. 核心交付目标\n2. 下一步行动项\n"),
                accentHex: "#8B5CF6"
            ),
            ScratchpadNote(
                title: OmniL10n.loc("随手粘贴"),
                content: "",
                accentHex: "#EC4899"
            )
        ]
    }

    /// Evaluates inline math or unit expressions on a single scratchpad line (Antinote-style).
    public static func evaluateInlineLine(_ line: String) -> String? {
        var cleaned = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return nil }
        if cleaned.hasSuffix("=") {
            cleaned = String(cleaned.dropLast()).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard !cleaned.isEmpty else { return nil }

        let matches = ClipboardIntentDetector.detect(from: cleaned)
        for m in matches {
            if m.kind == .mathExpression || m.kind == .unitConversion || m.kind == .timestamp,
               let rawCopy = m.instantCopyValue {
                let copy = rawCopy.trimmingCharacters(in: .whitespacesAndNewlines)
                if !copy.isEmpty {
                    return copy
                }
            }
        }
        return nil
    }
}
