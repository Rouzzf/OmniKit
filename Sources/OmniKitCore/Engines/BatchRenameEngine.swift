import Foundation

public enum RenameCaseMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case unchanged
    case lowercase
    case uppercase
    case titleCase
    case snakeCase
    case kebabCase

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .unchanged: return OmniL10n.loc("保持原样")
        case .lowercase: return OmniL10n.loc("全小写")
        case .uppercase: return OmniL10n.loc("全大写")
        case .titleCase: return OmniL10n.loc("首字母大写")
        case .snakeCase: return "snake_case"
        case .kebabCase: return "kebab-case"
        }
    }
}

public enum RenameNumberPosition: String, CaseIterable, Identifiable, Codable, Sendable {
    case suffix
    case prefix

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .suffix: return OmniL10n.loc("后缀")
        case .prefix: return OmniL10n.loc("前缀")
        }
    }
}

public struct BatchRenameRule: Codable, Sendable, Equatable {
    public var findText: String
    public var replaceText: String
    public var useRegex: Bool
    public var caseInsensitive: Bool
    public var prefix: String
    public var suffix: String
    public var addNumbering: Bool
    public var numberStart: Int
    public var numberStep: Int
    public var numberPadding: Int
    public var numberSeparator: String
    public var numberPosition: RenameNumberPosition
    public var caseMode: RenameCaseMode
    public var customExtension: String

    public init(
        findText: String = "",
        replaceText: String = "",
        useRegex: Bool = false,
        caseInsensitive: Bool = false,
        prefix: String = "",
        suffix: String = "",
        addNumbering: Bool = false,
        numberStart: Int = 1,
        numberStep: Int = 1,
        numberPadding: Int = 2,
        numberSeparator: String = "_",
        numberPosition: RenameNumberPosition = .suffix,
        caseMode: RenameCaseMode = .unchanged,
        customExtension: String = ""
    ) {
        self.findText = findText
        self.replaceText = replaceText
        self.useRegex = useRegex
        self.caseInsensitive = caseInsensitive
        self.prefix = prefix
        self.suffix = suffix
        self.addNumbering = addNumbering
        self.numberStart = numberStart
        self.numberStep = numberStep
        self.numberPadding = numberPadding
        self.numberSeparator = numberSeparator
        self.numberPosition = numberPosition
        self.caseMode = caseMode
        self.customExtension = customExtension
    }
}

public struct BatchRenamePreviewItem: Identifiable, Sendable, Equatable {
    public let id: String
    public let sourceURL: URL
    public let originalName: String
    public let newName: String
    public let destinationURL: URL
    public let isChanged: Bool
    public let hasCollision: Bool
    public let errorMessage: String?

    public init(
        sourceURL: URL,
        originalName: String,
        newName: String,
        destinationURL: URL,
        isChanged: Bool,
        hasCollision: Bool,
        errorMessage: String?
    ) {
        self.id = sourceURL.path
        self.sourceURL = sourceURL
        self.originalName = originalName
        self.newName = newName
        self.destinationURL = destinationURL
        self.isChanged = isChanged
        self.hasCollision = hasCollision
        self.errorMessage = errorMessage
    }
}

public struct BatchRenameUndoEntry: Sendable, Equatable {
    public let from: URL
    public let to: URL

    public init(from: URL, to: URL) {
        self.from = from
        self.to = to
    }
}

public struct BatchRenameResult: Sendable, Equatable {
    public let renamedCount: Int
    public let skippedCount: Int
    public let errors: [String]
    public let undoJournal: [BatchRenameUndoEntry]
}

/// Collision-safe batch file renaming engine supporting regex, numbering, case transforms & undo.
public enum BatchRenameEngine {
    public static func preview(urls: [URL], rule: BatchRenameRule) -> [BatchRenamePreviewItem] {
        var drafts: [(url: URL, orig: String, newName: String, dest: URL, err: String?)] = []
        drafts.reserveCapacity(urls.count)

        for (index, url) in urls.enumerated() {
            let orig = url.lastPathComponent
            let ext = url.pathExtension
            var stem = ext.isEmpty ? orig : url.deletingPathExtension().lastPathComponent
            var itemError: String?

            // 1. Find / Replace
            if !rule.findText.isEmpty {
                if rule.useRegex {
                    let options: NSRegularExpression.Options = rule.caseInsensitive ? [.caseInsensitive] : []
                    if let regex = try? NSRegularExpression(pattern: rule.findText, options: options) {
                        let range = NSRange(stem.startIndex..<stem.endIndex, in: stem)
                        stem = regex.stringByReplacingMatches(in: stem, options: [], range: range, withTemplate: rule.replaceText)
                    } else {
                        itemError = OmniL10n.loc("正则表达式语法错误")
                    }
                } else {
                    let opts: String.CompareOptions = rule.caseInsensitive ? [.caseInsensitive] : []
                    stem = stem.replacingOccurrences(of: rule.findText, with: rule.replaceText, options: opts)
                }
            }

            // 2. Case Transform
            stem = applyCase(stem, mode: rule.caseMode)

            // 3. Prefix & Suffix
            stem = rule.prefix + stem + rule.suffix

            // 4. Numbering
            if rule.addNumbering {
                let seq = rule.numberStart + (index * rule.numberStep)
                let padded = String(format: "%0\(max(1, min(8, rule.numberPadding)))d", max(0, seq))
                switch rule.numberPosition {
                case .prefix:
                    stem = padded + rule.numberSeparator + stem
                case .suffix:
                    stem = stem + rule.numberSeparator + padded
                }
            }

            // 5. Extension
            let cleanExt = rule.customExtension.trimmingCharacters(in: CharacterSet(charactersIn: ". "))
            let finalExt = cleanExt.isEmpty ? ext : cleanExt
            let newName = finalExt.isEmpty ? stem : "\(stem).\(finalExt)"

            if stem.isEmpty
                || newName.isEmpty
                || newName == "."
                || newName == ".."
                || newName.contains("/")
                || newName.contains(":")
                || newName.contains("\0")
                || newName.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) {
                itemError = itemError ?? OmniL10n.loc("文件名不能为空或包含非法字符")
            }

            let dest = url.deletingLastPathComponent().appendingPathComponent(newName)
            drafts.append((url: url, orig: orig, newName: newName, dest: dest, err: itemError))
        }

        // Detect collisions among destination paths (case-insensitive for APFS compatibility)
        var destCounts: [String: Int] = [:]
        for d in drafts {
            destCounts[d.dest.path.lowercased(), default: 0] += 1
        }
        let sourcePaths = Set(drafts.map { $0.url.path.lowercased() })

        return drafts.map { d in
            let changed = d.orig != d.newName
            let dupCount = destCounts[d.dest.path.lowercased()] ?? 0
            let collidesWithDisk = changed && !sourcePaths.contains(d.dest.path.lowercased()) && FileManager.default.fileExists(atPath: d.dest.path)
            let hasCollision = dupCount > 1 || collidesWithDisk
            return BatchRenamePreviewItem(
                sourceURL: d.url,
                originalName: d.orig,
                newName: d.newName,
                destinationURL: d.dest,
                isChanged: changed,
                hasCollision: hasCollision,
                errorMessage: hasCollision ? (d.err ?? OmniL10n.loc("目标文件名冲突")) : d.err
            )
        }
    }

    /// Executes collision-free 2-phase rename (source -> temp -> destination) so swap cycles work cleanly.
    public static func apply(items: [BatchRenamePreviewItem]) -> BatchRenameResult {
        let toRename = items.filter { $0.isChanged && !$0.hasCollision && $0.errorMessage == nil }
        let skipped = items.count - toRename.count
        guard !toRename.isEmpty else {
            return BatchRenameResult(renamedCount: 0, skippedCount: skipped, errors: [], undoJournal: [])
        }

        let fm = FileManager.default
        let token = UUID().uuidString.prefix(8)
        var staged: [(item: BatchRenamePreviewItem, tempURL: URL)] = []
        var errors: [String] = []

        // Phase 1: move sources to temporary unique siblings
        for (idx, item) in toRename.enumerated() {
            let tempURL = item.sourceURL
                .deletingLastPathComponent()
                .appendingPathComponent(".omnikit_rename_\(token)_\(idx)_\(item.originalName)")
            do {
                try fm.moveItem(at: item.sourceURL, to: tempURL)
                staged.append((item, tempURL))
            } catch {
                errors.append("\(item.originalName): \(error.localizedDescription)")
            }
        }

        // Phase 2: move temps to final destinations
        var renamed = 0
        var undoJournal: [BatchRenameUndoEntry] = []
        for entry in staged {
            do {
                try fm.moveItem(at: entry.tempURL, to: entry.item.destinationURL)
                renamed += 1
                undoJournal.append(BatchRenameUndoEntry(from: entry.item.destinationURL, to: entry.item.sourceURL))
            } catch {
                errors.append("\(entry.item.newName): \(error.localizedDescription)")
                // Best-effort rollback of this item
                try? fm.moveItem(at: entry.tempURL, to: entry.item.sourceURL)
            }
        }

        return BatchRenameResult(
            renamedCount: renamed,
            skippedCount: skipped,
            errors: errors,
            undoJournal: undoJournal
        )
    }

    @discardableResult
    public static func undo(journal: [BatchRenameUndoEntry]) -> Int {
        guard !journal.isEmpty else { return 0 }
        let items = journal.map { entry in
            BatchRenamePreviewItem(
                sourceURL: entry.from,
                originalName: entry.from.lastPathComponent,
                newName: entry.to.lastPathComponent,
                destinationURL: entry.to,
                isChanged: entry.from != entry.to,
                hasCollision: false,
                errorMessage: nil
            )
        }
        return apply(items: items).renamedCount
    }

    private static func applyCase(_ text: String, mode: RenameCaseMode) -> String {
        switch mode {
        case .unchanged:
            return text
        case .lowercase:
            return text.lowercased()
        case .uppercase:
            return text.uppercased()
        case .titleCase:
            return text.localizedCapitalized
        case .snakeCase:
            return splitWords(text).map { $0.lowercased() }.joined(separator: "_")
        case .kebabCase:
            return splitWords(text).map { $0.lowercased() }.joined(separator: "-")
        }
    }

    private static func splitWords(_ raw: String) -> [String] {
        var words: [String] = []
        var cur = ""
        for ch in raw {
            if !ch.isLetter && !ch.isNumber {
                if !cur.isEmpty {
                    words.append(cur)
                    cur = ""
                }
            } else if ch.isUppercase, let last = cur.last, last.isLowercase {
                words.append(cur)
                cur = String(ch)
            } else {
                cur.append(ch)
            }
        }
        if !cur.isEmpty { words.append(cur) }
        return words
    }

    public struct AIRuleDraft: Codable, Sendable {
        public var findText: String?
        public var replaceText: String?
        public var useRegex: Bool?
        public var caseInsensitive: Bool?
        public var prefix: String?
        public var suffix: String?
        public var extensionOverride: String?
        public var enableNumbering: Bool?
        public var startNumber: Int?
        public var paddingDigits: Int?
        public var numberSeparator: String?
        public var caseTransform: String?
    }

    public static func decodeAIRuleJSON(from rawResponse: String) -> BatchRenameRule? {
        var jsonCandidate = rawResponse.trimmingCharacters(in: .whitespacesAndNewlines)
        if let start = jsonCandidate.firstIndex(of: "{"),
           let end = jsonCandidate.lastIndex(of: "}"),
           start <= end {
            jsonCandidate = String(jsonCandidate[start...end])
        }
        guard let data = jsonCandidate.data(using: .utf8),
              let draft = try? JSONDecoder().decode(AIRuleDraft.self, from: data) else {
            return nil
        }

        let resolvedCase: RenameCaseMode
        switch draft.caseTransform?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "lowercase": resolvedCase = .lowercase
        case "uppercase": resolvedCase = .uppercase
        case "titlecase", "title": resolvedCase = .titleCase
        case "snakecase", "snake_case", "snake": resolvedCase = .snakeCase
        case "kebabcase", "kebab-case", "kebab": resolvedCase = .kebabCase
        default: resolvedCase = .unchanged
        }

        return BatchRenameRule(
            findText: draft.findText ?? "",
            replaceText: draft.replaceText ?? "",
            useRegex: draft.useRegex ?? false,
            caseInsensitive: draft.caseInsensitive ?? true,
            prefix: draft.prefix ?? "",
            suffix: draft.suffix ?? "",
            addNumbering: draft.enableNumbering ?? false,
            numberStart: max(0, draft.startNumber ?? 1),
            numberStep: 1,
            numberPadding: max(1, min(8, draft.paddingDigits ?? 2)),
            numberSeparator: draft.numberSeparator ?? "_",
            numberPosition: .suffix,
            caseMode: resolvedCase,
            customExtension: draft.extensionOverride ?? ""
        )
    }
}
