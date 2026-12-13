import Foundation

public struct GlossaryEntry: Identifiable, Codable, Sendable, Equatable {
    public let id: UUID
    public var sourceTerm: String
    public var targetTerm: String
    public var caseSensitive: Bool
    public var note: String?
    public let createdAt: Date

    public init(
        id: UUID = UUID(),
        sourceTerm: String,
        targetTerm: String,
        caseSensitive: Bool = false,
        note: String? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.sourceTerm = sourceTerm
        self.targetTerm = targetTerm
        self.caseSensitive = caseSensitive
        self.note = note
        self.createdAt = createdAt
    }
}

/// Persistent personal terminology glossary ensuring consistent translations across AI & free translation engines.
public final class TranslationGlossaryStore {
    public private(set) var entries: [GlossaryEntry] = []
    private let fileURL: URL?

    public init(storageDirectory: URL?) {
        self.fileURL = storageDirectory?.appendingPathComponent("glossary.json")
        load()
    }

    @discardableResult
    public func addOrUpdate(
        sourceTerm: String,
        targetTerm: String,
        caseSensitive: Bool = false,
        note: String? = nil
    ) -> GlossaryEntry? {
        let cleanSource = sourceTerm.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanTarget = targetTerm.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanSource.isEmpty, !cleanTarget.isEmpty else { return nil }
        let cleanNote = note?.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = cleanSource.lowercased()

        if let idx = entries.firstIndex(where: {
            ($0.caseSensitive || caseSensitive) ? ($0.sourceTerm == cleanSource) : ($0.sourceTerm.lowercased() == normalized)
        }) {
            entries[idx].sourceTerm = cleanSource
            entries[idx].targetTerm = cleanTarget
            entries[idx].caseSensitive = caseSensitive
            entries[idx].note = (cleanNote?.isEmpty == false) ? cleanNote : nil
            save()
            return entries[idx]
        }

        let item = GlossaryEntry(
            sourceTerm: cleanSource,
            targetTerm: cleanTarget,
            caseSensitive: caseSensitive,
            note: (cleanNote?.isEmpty == false) ? cleanNote : nil
        )
        entries.insert(item, at: 0)
        save()
        return item
    }

    public func remove(id: UUID) {
        entries.removeAll { $0.id == id }
        save()
    }

    public func filtered(query: String) -> [GlossaryEntry] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return entries }
        return entries.filter {
            $0.sourceTerm.lowercased().contains(q)
                || $0.targetTerm.lowercased().contains(q)
                || ($0.note?.lowercased().contains(q) ?? false)
        }
    }

    /// Returns glossary entries present in `text`, ordered longest-source-term first.
    public func matchingEntries(in text: String) -> [GlossaryEntry] {
        guard !text.isEmpty else { return [] }
        return entries
            .filter { entry in
                let options: String.CompareOptions = entry.caseSensitive ? [] : [.caseInsensitive]
                return text.range(of: entry.sourceTerm, options: options) != nil
            }
            .sorted { $0.sourceTerm.count > $1.sourceTerm.count }
    }

    /// Generates an imperative AI prompt suffix enforcing matching glossary pairs.
    public func promptInstruction(for text: String) -> String? {
        let hits = matchingEntries(in: text)
        guard !hits.isEmpty else { return nil }
        let pairs = hits.prefix(20).map { "\"\($0.sourceTerm)\" -> \"\($0.targetTerm)\"" }.joined(separator: "; ")
        return "Strictly preserve/translate the following personal glossary terms as specified: \(pairs)."
    }

    /// Replaces matched glossary source terms with collision-free ASCII tokens in a single immutable pass.
    public func protectTerms(in text: String) -> (maskedText: String, replacements: [(token: String, target: String)]) {
        let hits = matchingEntries(in: text)
        guard !hits.isEmpty else { return (text, []) }

        var prefix = "OMNIGLOSS"
        var suffix = 0
        while text.range(of: prefix, options: .caseInsensitive) != nil {
            suffix += 1
            prefix = "OMNIGLOSS\(suffix)_"
        }

        var output = ""
        output.reserveCapacity(text.count)
        var tokenForEntryID: [UUID: String] = [:]
        var replacements: [(token: String, target: String)] = []
        var cursor = text.startIndex

        while cursor < text.endIndex {
            var matchedEntry: GlossaryEntry?
            var matchedRange: Range<String.Index>?
            for entry in hits {
                let options: String.CompareOptions = entry.caseSensitive ? [.anchored] : [.caseInsensitive, .anchored]
                if let range = text.range(of: entry.sourceTerm, options: options, range: cursor..<text.endIndex) {
                    matchedEntry = entry
                    matchedRange = range
                    break
                }
            }

            if let entry = matchedEntry, let range = matchedRange {
                let token: String
                if let existing = tokenForEntryID[entry.id] {
                    token = existing
                } else {
                    let generated = "\(prefix)\(replacements.count)X"
                    tokenForEntryID[entry.id] = generated
                    replacements.append((generated, entry.targetTerm))
                    token = generated
                }
                output.append(token)
                cursor = range.upperBound
            } else {
                output.append(text[cursor])
                cursor = text.index(after: cursor)
            }
        }
        return (output, replacements)
    }

    /// Restores glossary tokens back into their fixed target terms after translation.
    public func restoreTerms(in translated: String, replacements: [(token: String, target: String)]) -> String {
        guard !replacements.isEmpty else { return translated }
        var out = translated
        for (token, target) in replacements {
            // Handle occasional spacing or lowercase munging done by public machine translators
            out = out.replacingOccurrences(of: token, with: target, options: .caseInsensitive)
        }
        return out
    }

    private func load() {
        guard let fileURL,
              let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([GlossaryEntry].self, from: data) else {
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
