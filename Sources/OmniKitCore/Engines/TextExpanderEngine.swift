import Foundation

public struct TextExpansionRule: Identifiable, Codable, Sendable, Equatable {
    public let id: UUID
    public var trigger: String
    public var expansion: String
    public var note: String
    public var isEnabled: Bool

    public init(
        id: UUID = UUID(),
        trigger: String,
        expansion: String,
        note: String = "",
        isEnabled: Bool = true
    ) {
        self.id = id
        self.trigger = trigger
        self.expansion = expansion
        self.note = note
        self.isEnabled = isEnabled
    }
}

public struct TextExpansionMatch: Sendable, Equatable {
    public let snippet: SnippetItem
    public let trigger: String
    public let triggerLength: Int

    public init(snippet: SnippetItem, trigger: String, triggerLength: Int) {
        self.snippet = snippet
        self.trigger = trigger
        self.triggerLength = triggerLength
    }
}

public struct TextExpansionOutput: Sendable, Equatable {
    public let text: String
    public let cursorOffsetFromEnd: Int?

    public init(text: String, cursorOffsetFromEnd: Int?) {
        self.text = text
        self.cursorOffsetFromEnd = cursorOffsetFromEnd
    }
}

/// Espanso-style trigger & dynamic macro engine (`{{date}}`, `{{time}}`, `{{datetime}}`, `{{iso8601}}`, `{{timestamp}}`, `{{uuid}}`, `{{clipboard}}`, `{{cursor}}`).
public enum TextExpanderEngine {
    public static let supportedPrefixes: [String] = [";", ":", "//", ";;"]

    public static var supportedVariables: [(token: String, label: String)] {
        [
            ("{{date}}", OmniL10n.loc("日期")),
            ("{{time}}", OmniL10n.loc("时间")),
            ("{{datetime}}", OmniL10n.loc("日期时间")),
            ("{{uuid}}", "UUID"),
            ("{{clipboard}}", OmniL10n.loc("剪贴板")),
            ("{{cursor}}", OmniL10n.loc("光标位置"))
        ]
    }

    private static let explicitPrefixes: [String] = ["//", ";", ":", "/", "!"]
    private static let boundaryChars = CharacterSet.whitespacesAndNewlines.union(
        CharacterSet(charactersIn: "([{\"'<,:;")
    )

    public static let defaultRules: [TextExpansionRule] = [
        TextExpansionRule(trigger: ";date", expansion: "{{date}}", note: OmniL10n.loc("插入今日日期 (yyyy-MM-dd)")),
        TextExpansionRule(trigger: ";now", expansion: "{{datetime}}", note: OmniL10n.loc("插入当前精确日期时间")),
        TextExpansionRule(trigger: ";ts", expansion: "{{timestamp}}", note: OmniL10n.loc("插入当前 Unix 秒时间戳")),
        TextExpansionRule(trigger: ";uuid", expansion: "{{uuid}}", note: OmniL10n.loc("生成随机 UUID (小写)")),
        TextExpansionRule(trigger: ";shrug", expansion: "¯\\_(ツ)_/¯", note: OmniL10n.loc("摊手表情"))
    ]

    public static func resolveMacros(
        in template: String,
        now: Date = Date(),
        clipboardText: String = "",
        uuidProvider: () -> String = { UUID().uuidString.lowercased() }
    ) -> String {
        var result = template
        if result.contains("{{date}}") {
            let df = DateFormatter()
            df.locale = Locale(identifier: "en_US_POSIX")
            df.dateFormat = "yyyy-MM-dd"
            result = result.replacingOccurrences(of: "{{date}}", with: df.string(from: now))
        }
        if result.contains("{{time}}") {
            let df = DateFormatter()
            df.locale = Locale(identifier: "en_US_POSIX")
            df.dateFormat = "HH:mm"
            result = result.replacingOccurrences(of: "{{time}}", with: df.string(from: now))
        }
        if result.contains("{{datetime}}") {
            let df = DateFormatter()
            df.locale = Locale(identifier: "en_US_POSIX")
            df.dateFormat = "yyyy-MM-dd HH:mm:ss"
            result = result.replacingOccurrences(of: "{{datetime}}", with: df.string(from: now))
        }
        if result.contains("{{iso8601}}") {
            let isoFmt = ISO8601DateFormatter()
            result = result.replacingOccurrences(of: "{{iso8601}}", with: isoFmt.string(from: now))
        }
        if result.contains("{{timestamp}}") {
            result = result.replacingOccurrences(of: "{{timestamp}}", with: String(Int(now.timeIntervalSince1970)))
        }
        while result.contains("{{uuid}}") {
            if let r = result.range(of: "{{uuid}}") {
                result.replaceSubrange(r, with: uuidProvider())
            }
        }
        if result.contains("{{clipboard}}") {
            result = result.replacingOccurrences(of: "{{clipboard}}", with: clipboardText)
        }
        return result
    }

    public static func expandTemplate(
        _ template: String,
        now: Date = Date(),
        clipboardText: String? = nil,
        uuidString: String? = nil
    ) -> TextExpansionOutput {
        let provider: () -> String = {
            if let uuidString { return uuidString }
            return UUID().uuidString.lowercased()
        }
        let cursorToken = "{{cursor}}"
        if let firstRange = template.range(of: cursorToken) {
            let rawPrefix = String(template[..<firstRange.lowerBound])
            let rawSuffix = String(template[firstRange.upperBound...])
                .replacingOccurrences(of: cursorToken, with: "")
            let renderedPrefix = resolveMacros(
                in: rawPrefix,
                now: now,
                clipboardText: clipboardText ?? "",
                uuidProvider: provider
            )
            let renderedSuffix = resolveMacros(
                in: rawSuffix,
                now: now,
                clipboardText: clipboardText ?? "",
                uuidProvider: provider
            )
            return TextExpansionOutput(
                text: renderedPrefix + renderedSuffix,
                cursorOffsetFromEnd: renderedSuffix.count
            )
        }

        let rendered = resolveMacros(
            in: template,
            now: now,
            clipboardText: clipboardText ?? "",
            uuidProvider: provider
        )
        return TextExpansionOutput(text: rendered, cursorOffsetFromEnd: nil)
    }

    public static func matchSuffix(
        buffer: String,
        rules: [TextExpansionRule],
        now: Date = Date(),
        clipboardText: String = ""
    ) -> (rule: TextExpansionRule, expanded: String)? {
        guard !buffer.isEmpty else { return nil }
        for rule in rules where rule.isEnabled && !rule.trigger.isEmpty {
            if buffer.hasSuffix(rule.trigger) {
                let expanded = resolveMacros(in: rule.expansion, now: now, clipboardText: clipboardText)
                return (rule, expanded)
            }
        }
        return nil
    }

    public static func effectiveTrigger(for keyword: String, defaultPrefix: String) -> String? {
        let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if explicitPrefixes.contains(where: { trimmed.hasPrefix($0) }) {
            return trimmed
        }
        let prefix = defaultPrefix.trimmingCharacters(in: .whitespacesAndNewlines)
        return prefix.isEmpty ? nil : prefix + trimmed
    }

    public static func matchTrigger(
        in buffer: String,
        snippets: [SnippetItem],
        defaultPrefix: String
    ) -> TextExpansionMatch? {
        guard !buffer.isEmpty, !snippets.isEmpty else { return nil }
        var best: TextExpansionMatch?

        for snippet in snippets {
            guard let trigger = effectiveTrigger(for: snippet.keyword, defaultPrefix: defaultPrefix),
                  !trigger.isEmpty,
                  buffer.hasSuffix(trigger) else {
                continue
            }
            let triggerLen = trigger.count
            if buffer.count > triggerLen {
                let boundaryIdx = buffer.index(buffer.endIndex, offsetBy: -(triggerLen + 1))
                let prevChar = buffer[boundaryIdx]
                let isBoundary = prevChar.unicodeScalars.allSatisfy { boundaryChars.contains($0) }
                guard isBoundary else { continue }
            }
            if best == nil || triggerLen > best!.triggerLength {
                best = TextExpansionMatch(snippet: snippet, trigger: trigger, triggerLength: triggerLen)
            }
        }
        return best
    }
}
