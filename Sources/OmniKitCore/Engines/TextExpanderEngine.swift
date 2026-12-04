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

/// Espanso-style trigger & dynamic macro engine (`{{date}}`, `{{datetime}}`, `{{timestamp}}`, `{{uuid}}`, `{{clipboard}}`).
public enum TextExpanderEngine {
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
            df.dateFormat = "yyyy-MM-dd"
            result = result.replacingOccurrences(of: "{{date}}", with: df.string(from: now))
        }
        if result.contains("{{datetime}}") {
            let df = DateFormatter()
            df.dateFormat = "yyyy-MM-dd HH:mm:ss"
            result = result.replacingOccurrences(of: "{{datetime}}", with: df.string(from: now))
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
}
