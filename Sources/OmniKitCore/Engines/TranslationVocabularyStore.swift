import Foundation

public struct VocabularyEntry: Identifiable, Codable, Sendable, Equatable {
    public let id: UUID
    public let sourceText: String
    public let translatedText: String
    public let phonetic: String?
    public let sourceLanguage: String
    public let targetLanguage: String
    public let createdAt: Date

    public init(
        id: UUID = UUID(),
        sourceText: String,
        translatedText: String,
        phonetic: String? = nil,
        sourceLanguage: String,
        targetLanguage: String,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.sourceText = sourceText
        self.translatedText = translatedText
        self.phonetic = phonetic
        self.sourceLanguage = sourceLanguage
        self.targetLanguage = targetLanguage
        self.createdAt = createdAt
    }
}

/// Persistent personal vocabulary book supporting toggle save/remove, case-insensitive deduplication, search, and CSV export.
public final class TranslationVocabularyStore {
    public private(set) var entries: [VocabularyEntry] = []
    private let fileURL: URL?

    public init(storageDirectory: URL?) {
        self.fileURL = storageDirectory?.appendingPathComponent("vocabulary.json")
        load()
    }

    public func contains(sourceText: String, targetLanguage: String) -> Bool {
        let key = normalizeKey(sourceText)
        guard !key.isEmpty else { return false }
        return entries.contains {
            normalizeKey($0.sourceText) == key && $0.targetLanguage.caseInsensitiveCompare(targetLanguage) == .orderedSame
        }
    }

    /// Toggles an entry by `(sourceText, targetLanguage)`. Returns `true` if saved, `false` if removed.
    @discardableResult
    public func toggle(
        sourceText: String,
        translatedText: String,
        phonetic: String? = nil,
        sourceLanguage: String,
        targetLanguage: String
    ) -> Bool {
        let cleanSource = sourceText.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanTranslated = translatedText.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = cleanSource.lowercased()
        guard !cleanSource.isEmpty, !cleanTranslated.isEmpty else { return false }

        if let existingIdx = entries.firstIndex(where: {
            normalizeKey($0.sourceText) == key && $0.targetLanguage.caseInsensitiveCompare(targetLanguage) == .orderedSame
        }) {
            entries.remove(at: existingIdx)
            save()
            return false
        }

        let cleanPhonetic = phonetic?.trimmingCharacters(in: .whitespacesAndNewlines)
        let entry = VocabularyEntry(
            sourceText: cleanSource,
            translatedText: cleanTranslated,
            phonetic: (cleanPhonetic?.isEmpty == false) ? cleanPhonetic : nil,
            sourceLanguage: sourceLanguage,
            targetLanguage: targetLanguage
        )
        entries.insert(entry, at: 0)
        save()
        return true
    }

    public func remove(id: UUID) {
        entries.removeAll { $0.id == id }
        save()
    }

    public func filtered(query: String) -> [VocabularyEntry] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return entries }
        return entries.filter { entry in
            entry.sourceText.lowercased().contains(q)
                || entry.translatedText.lowercased().contains(q)
                || (entry.phonetic?.lowercased().contains(q) ?? false)
        }
    }

    /// Exports all vocabulary entries as RFC-4180 CSV with UTF-8 BOM for Excel / Numbers / Anki.
    public func exportCSV() -> String {
        let formatter = ISO8601DateFormatter()
        var lines: [String] = ["\u{FEFF}Source,Translation,Phonetic,SourceLang,TargetLang,SavedAt"]
        for item in entries {
            let cols = [
                csvEscape(item.sourceText),
                csvEscape(item.translatedText),
                csvEscape(item.phonetic ?? ""),
                csvEscape(item.sourceLanguage),
                csvEscape(item.targetLanguage),
                csvEscape(formatter.string(from: item.createdAt))
            ]
            lines.append(cols.joined(separator: ","))
        }
        return lines.joined(separator: "\n")
    }

    private func normalizeKey(_ s: String) -> String {
        s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private func csvEscape(_ raw: String) -> String {
        let needsQuotes = raw.contains(",") || raw.contains("\"") || raw.contains("\n") || raw.contains("\r")
        guard needsQuotes else { return raw }
        return "\"" + raw.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }

    private func load() {
        guard let fileURL,
              let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([VocabularyEntry].self, from: data) else {
            return
        }
        entries = decoded
    }

    private func save() {
        guard let fileURL, let data = try? JSONEncoder().encode(entries) else { return }
        try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }
}
