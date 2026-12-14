import Foundation

public enum AIProviderPreset: String, CaseIterable, Codable, Sendable, Identifiable {
    case ollama
    case lmStudio
    case openAI
    case deepSeek
    case openRouter
    case custom

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .ollama: return OmniL10n.loc("Ollama (本地零费用)")
        case .lmStudio: return OmniL10n.loc("LM Studio (本地)")
        case .openAI: return "OpenAI"
        case .deepSeek: return "DeepSeek"
        case .openRouter: return "OpenRouter"
        case .custom: return OmniL10n.loc("自定义兼容端点")
        }
    }

    public var defaultBaseURL: String {
        switch self {
        case .ollama: return "http://127.0.0.1:11434/v1"
        case .lmStudio: return "http://127.0.0.1:1234/v1"
        case .openAI: return "https://api.openai.com/v1"
        case .deepSeek: return "https://api.deepseek.com/v1"
        case .openRouter: return "https://openrouter.ai/api/v1"
        case .custom: return "https://api.openai.com/v1"
        }
    }

    public var defaultModel: String {
        switch self {
        case .ollama: return "qwen2.5:7b"
        case .lmStudio: return "local-model"
        case .openAI: return "gpt-4o-mini"
        case .deepSeek: return "deepseek-chat"
        case .openRouter: return "openai/gpt-4o-mini"
        case .custom: return "gpt-4o-mini"
        }
    }

    public var requiresAPIKey: Bool {
        switch self {
        case .ollama, .lmStudio: return false
        case .openAI, .deepSeek, .openRouter, .custom: return true
        }
    }
}

public enum AIReadinessState: Equatable, Sendable {
    case unconfigured
    case probing
    case missingAPIKey(AIProviderPreset)
    case localOffline(AIProviderPreset, String)
    case ready(provider: AIProviderPreset, model: String)

    public var isReady: Bool {
        if case .ready = self { return true }
        return false
    }
}

public struct AIProviderProfile: Codable, Sendable, Equatable {
    public var baseURL: String
    public var model: String
    public var temperature: Double

    public init(baseURL: String, model: String, temperature: Double = 0.3) {
        self.baseURL = baseURL
        self.model = model
        self.temperature = temperature
    }
}

public struct SavedAIProfile: Identifiable, Codable, Sendable, Equatable {
    public let id: UUID
    public var name: String
    public var provider: AIProviderPreset
    public var baseURL: String
    public var model: String
    public var temperature: Double
    public var customSystemPrompt: String

    public init(
        id: UUID = UUID(),
        name: String,
        provider: AIProviderPreset,
        baseURL: String,
        model: String,
        temperature: Double = 0.3,
        customSystemPrompt: String = ""
    ) {
        self.id = id
        self.name = name
        self.provider = provider
        self.baseURL = baseURL
        self.model = model
        self.temperature = temperature
        self.customSystemPrompt = customSystemPrompt
    }
}

public struct AIAssistantConfig: Codable, Sendable, Equatable {
    public var provider: AIProviderPreset
    public var baseURL: String
    public var apiKey: String
    public var model: String
    public var temperature: Double
    public var customSystemPrompt: String

    public var isLocalEndpoint: Bool {
        Self.isLocalOrLANHost(baseURL)
    }

    public var effectivelyRequiresAPIKey: Bool {
        provider.requiresAPIKey && !isLocalEndpoint
    }

    public static func isLocalOrLANHost(_ rawBaseURL: String) -> Bool {
        let trimmed = rawBaseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let host = (URLComponents(string: trimmed)?.host ?? trimmed).lowercased()
        if host == "localhost" || host == "127.0.0.1" || host == "::1" || host == "[::1]" || host.hasSuffix(".local") {
            return true
        }
        if host.hasPrefix("10.") || host.hasPrefix("192.168.") {
            return true
        }
        if host.hasPrefix("172.") {
            let parts = host.split(separator: ".")
            if parts.count >= 2, let second = Int(parts[1]), (16...31).contains(second) {
                return true
            }
        }
        return false
    }

    public init(
        provider: AIProviderPreset = .ollama,
        baseURL: String? = nil,
        apiKey: String = "",
        model: String? = nil,
        temperature: Double = 0.3,
        customSystemPrompt: String = ""
    ) {
        self.provider = provider
        self.baseURL = baseURL ?? provider.defaultBaseURL
        self.apiKey = apiKey
        self.model = model ?? provider.defaultModel
        self.temperature = temperature
        self.customSystemPrompt = customSystemPrompt
    }

    public var isReadyToRun: Bool {
        let cleanBase = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanModel = model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanBase.isEmpty, !cleanModel.isEmpty else { return false }
        if effectivelyRequiresAPIKey {
            return !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        return true
    }
}

public enum AIQuickActionKind: String, CaseIterable, Codable, Sendable, Identifiable {
    case ask
    case summarize
    case explainError
    case polish
    case generateCommand
    case reviewCode
    case ocrDigest

    public var id: String { rawValue }

    public var sfSymbol: String {
        switch self {
        case .ask: return "bubble.left.and.sparkles"
        case .summarize: return "text.alignleft"
        case .explainError: return "ladybug.fill"
        case .polish: return "wand.and.stars"
        case .generateCommand: return "terminal.fill"
        case .reviewCode: return "chevron.left.forwardslash.chevron.right"
        case .ocrDigest: return "doc.text.viewfinder"
        }
    }

    public var title: String {
        switch self {
        case .ask: return OmniL10n.loc("自由问答")
        case .summarize: return OmniL10n.loc("摘要提炼")
        case .explainError: return OmniL10n.loc("报错排查")
        case .polish: return OmniL10n.loc("文本润色")
        case .generateCommand: return OmniL10n.loc("命令 / SQL / 正则")
        case .reviewCode: return OmniL10n.loc("代码审查")
        case .ocrDigest: return OmniL10n.loc("截图文字总结")
        }
    }

    public func systemPrompt(for lang: AppLanguage, customOverride: String = "") -> String {
        let custom = customOverride.trimmingCharacters(in: .whitespacesAndNewlines)
        if !custom.isEmpty { return custom }
        let resolved = OmniL10n.resolvedLanguage(for: lang)
        let replyInstruction: String
        switch resolved {
        case .zhHans: replyInstruction = "Reply concisely in Simplified Chinese using clear Markdown when helpful."
        case .zhHant: replyInstruction = "Reply concisely in Traditional Chinese using clear Markdown when helpful."
        case .ja: replyInstruction = "Reply concisely in natural Japanese using clear Markdown when helpful."
        case .ko: replyInstruction = "Reply concisely in natural Korean using clear Markdown when helpful."
        case .es: replyInstruction = "Reply concisely in natural Spanish using clear Markdown when helpful."
        case .en, .system: replyInstruction = "Reply concisely in English using clear Markdown when helpful."
        }
        let rolePrompt: String
        switch self {
        case .ask:
            rolePrompt = "You are OmniKit AI, an accurate native macOS & software engineering assistant."
        case .summarize:
            rolePrompt = "Distill the input into key takeaways and actionable bullet points without losing critical numbers or names."
        case .explainError:
            rolePrompt = "Diagnose the stack trace, compiler error, or shell error: state the exact root cause and give the concrete fix."
        case .polish:
            rolePrompt = "Rewrite the text so it reads clearly, naturally, and professionally while preserving technical meaning."
        case .generateCommand:
            rolePrompt = "Output the exact macOS/Unix CLI command, cron, regex, or SQL needed, followed by a brief flag breakdown."
        case .reviewCode:
            rolePrompt = "Review the code snippet for correctness bugs, concurrency hazards, edge cases, and concrete improvements."
        case .ocrDigest:
            rolePrompt = "Clean up OCR line breaks/artifacts from this screenshot text, then summarize key facts and next actions."
        }
        return "\(rolePrompt) \(replyInstruction)"
    }
}

public struct AIConversationMessage: Identifiable, Codable, Sendable, Equatable {
    public let id: UUID
    public let role: String // "user" or "assistant"
    public let content: String
    public let reasoning: String?
    public let hasImageAttachment: Bool
    public let imageThumbnailBase64: String?
    public let createdAt: Date

    public init(
        id: UUID = UUID(),
        role: String,
        content: String,
        reasoning: String? = nil,
        hasImageAttachment: Bool = false,
        imageThumbnailBase64: String? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.role = role
        self.content = content
        self.reasoning = reasoning
        self.hasImageAttachment = hasImageAttachment
        self.imageThumbnailBase64 = imageThumbnailBase64
        self.createdAt = createdAt
    }

    private enum CodingKeys: String, CodingKey {
        case id, role, content, reasoning, hasImageAttachment, imageThumbnailBase64, createdAt
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        self.role = try c.decode(String.self, forKey: .role)
        self.content = try c.decode(String.self, forKey: .content)
        self.reasoning = try c.decodeIfPresent(String.self, forKey: .reasoning)
        self.hasImageAttachment = try c.decodeIfPresent(Bool.self, forKey: .hasImageAttachment) ?? false
        self.imageThumbnailBase64 = try c.decodeIfPresent(String.self, forKey: .imageThumbnailBase64)
        self.createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
    }
}

public struct AIPromptTemplate: Identifiable, Codable, Sendable, Equatable {
    public var id: String
    public var name: String
    public var prompt: String
    public var action: AIQuickActionKind
    public var sfSymbol: String

    public init(
        id: String = UUID().uuidString,
        name: String,
        prompt: String,
        action: AIQuickActionKind = .ask,
        sfSymbol: String = "sparkles"
    ) {
        self.id = id
        self.name = name
        self.prompt = prompt
        self.action = action
        self.sfSymbol = sfSymbol
    }

    public func render(input: String, clipboard: String) -> String {
        var rendered = prompt
            .replacingOccurrences(of: "{{input}}", with: input)
            .replacingOccurrences(of: "{{clipboard}}", with: clipboard)
        if !prompt.contains("{{input}}") && !input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            rendered += "\n\n\(input)"
        }
        return rendered.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static let defaults: [AIPromptTemplate] = [
        AIPromptTemplate(
            id: "preset.commit",
            name: "Conventional Commit",
            prompt: "Generate a concise Conventional Commit title and 3 bullet points summarizing these changes:\n{{input}}",
            action: .reviewCode,
            sfSymbol: "arrow.triangle.branch"
        ),
        AIPromptTemplate(
            id: "preset.clip.summary",
            name: "Summarize Clipboard",
            prompt: "Extract key facts, action items, and dates from my clipboard:\n{{clipboard}}",
            action: .summarize,
            sfSymbol: "doc.on.clipboard"
        ),
        AIPromptTemplate(
            id: "preset.bash.oneliner",
            name: "macOS Terminal One-Liner",
            prompt: "Write a safe macOS zsh/bash one-liner for this goal and explain each flag:\n{{input}}",
            action: .generateCommand,
            sfSymbol: "terminal.fill"
        )
    ]
}

public struct OmniChecklistItem: Sendable, Equatable, Identifiable {
    public let id: String
    public let isChecked: Bool
    public let text: String
    public let lineIndex: Int

    public init(id: String, isChecked: Bool, text: String, lineIndex: Int) {
        self.id = id
        self.isChecked = isChecked
        self.text = text
        self.lineIndex = lineIndex
    }
}

public enum OmniMarkdownBlock: Identifiable, Sendable, Equatable {
    case heading(id: String, level: Int, text: String)
    case code(id: String, language: String, code: String)
    case bulletList(id: String, items: [String])
    case checklist(id: String, items: [OmniChecklistItem])
    case blockquote(id: String, text: String)
    case divider(id: String)
    case paragraph(id: String, text: String)

    public var id: String {
        switch self {
        case .heading(let id, _, _),
             .code(let id, _, _),
             .bulletList(let id, _),
             .checklist(let id, _),
             .blockquote(let id, _),
             .divider(let id),
             .paragraph(let id, _):
            return id
        }
    }
}

/// Pure lightweight Markdown parser for AI streaming outputs & Scratchpad with fenced code blocks, headings, lists, checklists, blockquotes & rules.
public enum OmniMarkdownParser {
    public static func parse(_ markdown: String) -> [OmniMarkdownBlock] {
        let lines = markdown.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var blocks: [OmniMarkdownBlock] = []
        var paragraphBuffer: [String] = []
        var listBuffer: [String] = []
        var checklistBuffer: [OmniChecklistItem] = []
        var quoteBuffer: [String] = []
        var inCode = false
        var codeLang = ""
        var codeBuffer: [String] = []
        var blockIndex = 0

        func nextID(_ kind: String) -> String {
            defer { blockIndex += 1 }
            return "\(kind)-\(blockIndex)"
        }

        func flushParagraph() {
            let joined = paragraphBuffer.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            if !joined.isEmpty {
                blocks.append(.paragraph(id: nextID("p"), text: joined))
            }
            paragraphBuffer.removeAll()
        }

        func flushList() {
            if !listBuffer.isEmpty {
                blocks.append(.bulletList(id: nextID("ul"), items: listBuffer))
                listBuffer.removeAll()
            }
        }

        func flushChecklist() {
            if !checklistBuffer.isEmpty {
                blocks.append(.checklist(id: nextID("chk"), items: checklistBuffer))
                checklistBuffer.removeAll()
            }
        }

        func flushQuote() {
            if !quoteBuffer.isEmpty {
                blocks.append(.blockquote(id: nextID("bq"), text: quoteBuffer.joined(separator: "\n")))
                quoteBuffer.removeAll()
            }
        }

        func flushAllNonCode() {
            flushParagraph()
            flushList()
            flushChecklist()
            flushQuote()
        }

        for (lineIndex, line) in lines.enumerated() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("```") {
                if inCode {
                    let body = codeBuffer.joined(separator: "\n")
                    blocks.append(.code(id: nextID("code"), language: codeLang, code: body))
                    codeBuffer.removeAll()
                    codeLang = ""
                    inCode = false
                } else {
                    flushAllNonCode()
                    inCode = true
                    codeLang = String(trimmed.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                }
                continue
            }

            if inCode {
                codeBuffer.append(line)
                continue
            }

            if trimmed.isEmpty {
                flushAllNonCode()
                continue
            }

            if trimmed == "---" || trimmed == "***" || trimmed == "___" {
                flushAllNonCode()
                blocks.append(.divider(id: nextID("hr")))
                continue
            }

            if trimmed.hasPrefix("> ") || trimmed == ">" {
                flushParagraph()
                flushList()
                flushChecklist()
                let text = trimmed == ">" ? "" : String(trimmed.dropFirst(2)).trimmingCharacters(in: .whitespaces)
                quoteBuffer.append(text)
                continue
            }

            if let heading = parseHeading(trimmed) {
                flushAllNonCode()
                blocks.append(.heading(id: nextID("h"), level: heading.level, text: heading.text))
                continue
            }

            if let check = parseChecklist(trimmed, lineIndex: lineIndex) {
                flushParagraph()
                flushList()
                flushQuote()
                checklistBuffer.append(check)
                continue
            }

            if let item = parseBulletOrNumbered(trimmed) {
                flushParagraph()
                flushChecklist()
                flushQuote()
                listBuffer.append(item)
                continue
            }

            flushList()
            flushChecklist()
            flushQuote()
            paragraphBuffer.append(line)
        }

        if inCode {
            let body = codeBuffer.joined(separator: "\n")
            blocks.append(.code(id: nextID("code"), language: codeLang, code: body))
        }
        flushAllNonCode()
        return blocks
    }

    private static func parseChecklist(_ trimmed: String, lineIndex: Int) -> OmniChecklistItem? {
        if trimmed.hasPrefix("- [ ] ") || trimmed.hasPrefix("* [ ] ") {
            let text = String(trimmed.dropFirst(6)).trimmingCharacters(in: .whitespaces)
            return OmniChecklistItem(id: "chk-\(lineIndex)", isChecked: false, text: text, lineIndex: lineIndex)
        }
        if trimmed.hasPrefix("- [x] ") || trimmed.hasPrefix("- [X] ")
            || trimmed.hasPrefix("* [x] ") || trimmed.hasPrefix("* [X] ") {
            let text = String(trimmed.dropFirst(6)).trimmingCharacters(in: .whitespaces)
            return OmniChecklistItem(id: "chk-\(lineIndex)", isChecked: true, text: text, lineIndex: lineIndex)
        }
        return nil
    }

    private static func parseHeading(_ trimmed: String) -> (level: Int, text: String)? {
        var level = 0
        for ch in trimmed {
            if ch == "#" { level += 1 } else { break }
        }
        guard (1...4).contains(level), trimmed.dropFirst(level).first == " " else {
            return nil
        }
        let text = String(trimmed.dropFirst(level + 1)).trimmingCharacters(in: .whitespaces)
        return text.isEmpty ? nil : (level, text)
    }

    private static func parseBulletOrNumbered(_ trimmed: String) -> String? {
        if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") || trimmed.hasPrefix("• ") {
            return String(trimmed.dropFirst(2)).trimmingCharacters(in: .whitespaces)
        }
        if let dotIdx = trimmed.firstIndex(of: "."), dotIdx > trimmed.startIndex {
            let prefix = trimmed[..<dotIdx]
            let restIdx = trimmed.index(after: dotIdx)
            if prefix.allSatisfy(\.isNumber), restIdx < trimmed.endIndex, trimmed[restIdx] == " " {
                return String(trimmed[trimmed.index(after: restIdx)...]).trimmingCharacters(in: .whitespaces)
            }
        }
        return nil
    }
}

public struct AISessionRecord: Identifiable, Codable, Sendable, Equatable {
    public let id: UUID
    public let createdAt: Date
    public let action: AIQuickActionKind
    public let input: String
    public let output: String
    public let model: String
    public let providerName: String
    public let messages: [AIConversationMessage]?

    public init(
        id: UUID = UUID(),
        createdAt: Date = Date(),
        action: AIQuickActionKind,
        input: String,
        output: String,
        model: String,
        providerName: String,
        messages: [AIConversationMessage]? = nil
    ) {
        self.id = id
        self.createdAt = createdAt
        self.action = action
        self.input = input
        self.output = output
        self.model = model
        self.providerName = providerName
        self.messages = messages
    }
}

public enum AIAssistantError: LocalizedError, Equatable {
    case invalidEndpoint
    case missingAPIKey
    case emptyInput
    case serverError(String)

    public var errorDescription: String? {
        switch self {
        case .invalidEndpoint: return OmniL10n.loc("AI 接口地址无效")
        case .missingAPIKey: return OmniL10n.loc("当前提供商需要填写 API Key，或切换为本地 Ollama")
        case .emptyInput: return OmniL10n.loc("请输入提示词或从剪贴板粘贴内容")
        case .serverError(let detail): return detail
        }
    }
}

/// Pure, testable OpenAI-compatible & Ollama client protocol helpers with zero third-party packages.
public enum AIAssistantEngine {
    public static func normalizedBaseURL(_ raw: String) -> String {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasSuffix("/") {
            trimmed.removeLast()
        }
        return trimmed
    }

    public static func chatCompletionsURL(from baseURL: String) -> URL? {
        let base = normalizedBaseURL(baseURL)
        guard !base.isEmpty else { return nil }
        if base.hasSuffix("/chat/completions") {
            return URL(string: base)
        }
        return URL(string: "\(base)/chat/completions")
    }

    public static func ollamaTagsURL(from baseURL: String) -> URL? {
        var base = normalizedBaseURL(baseURL)
        if base.isEmpty {
            base = "http://127.0.0.1:11434"
        }
        if base.hasSuffix("/v1") {
            base = String(base.dropLast(3))
        }
        return URL(string: "\(base)/api/tags")
    }

    public static func buildChatCompletionsRequest(
        config: AIAssistantConfig,
        action: AIQuickActionKind,
        input: String,
        lang: AppLanguage,
        stream: Bool
    ) throws -> URLRequest {
        try buildMultiTurnChatRequest(
            config: config,
            action: action,
            messages: [AIConversationMessage(role: "user", content: input)],
            imageBase64JPEG: nil,
            lang: lang,
            stream: stream
        )
    }

    public static func buildMultiTurnChatRequest(
        config: AIAssistantConfig,
        action: AIQuickActionKind,
        messages: [AIConversationMessage],
        imageBase64JPEG: String? = nil,
        lang: AppLanguage,
        stream: Bool
    ) throws -> URLRequest {
        let cleanMessages = messages.filter { !$0.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard !cleanMessages.isEmpty || (imageBase64JPEG != nil) else {
            throw AIAssistantError.emptyInput
        }
        guard let url = chatCompletionsURL(from: config.baseURL) else {
            throw AIAssistantError.invalidEndpoint
        }
        let cleanKey = config.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if config.effectivelyRequiresAPIKey && cleanKey.isEmpty {
            throw AIAssistantError.missingAPIKey
        }

        let cleanModel = config.model.trimmingCharacters(in: .whitespacesAndNewlines)
        var apiMessages: [[String: Any]] = [
            ["role": "system", "content": action.systemPrompt(for: lang, customOverride: config.customSystemPrompt)]
        ]

        if cleanMessages.isEmpty, let b64 = imageBase64JPEG, !b64.isEmpty {
            let parts: [[String: Any]] = [
                ["type": "text", "text": "Analyze this image."],
                ["type": "image_url", "image_url": ["url": "data:image/jpeg;base64,\(b64)"]]
            ]
            apiMessages.append(["role": "user", "content": parts])
        } else {
            let lastIdx = cleanMessages.count - 1
            for (idx, msg) in cleanMessages.enumerated() {
                let trimmed = msg.content.trimmingCharacters(in: .whitespacesAndNewlines)
                if idx == lastIdx, msg.role == "user", let b64 = imageBase64JPEG, !b64.isEmpty {
                    let parts: [[String: Any]] = [
                        ["type": "text", "text": trimmed.isEmpty ? "Analyze this image." : trimmed],
                        ["type": "image_url", "image_url": ["url": "data:image/jpeg;base64,\(b64)"]]
                    ]
                    apiMessages.append(["role": "user", "content": parts])
                } else {
                    apiMessages.append(["role": msg.role, "content": trimmed])
                }
            }
        }

        let payload: [String: Any] = [
            "model": cleanModel.isEmpty ? config.provider.defaultModel : cleanModel,
            "temperature": min(1.5, max(0.0, config.temperature)),
            "stream": stream,
            "messages": apiMessages
        ]

        var request = URLRequest(url: url, timeoutInterval: 60)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !cleanKey.isEmpty {
            request.setValue("Bearer \(cleanKey)", forHTTPHeaderField: "Authorization")
        }
        request.httpBody = try JSONSerialization.data(withJSONObject: payload)
        return request
    }

    public static func extractErrorMessage(from data: Data, statusCode: Int) -> String {
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let errDict = obj["error"] as? [String: Any],
               let msg = errDict["message"] as? String, !msg.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return "HTTP \(statusCode): \(msg)"
            }
            if let errStr = obj["error"] as? String, !errStr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return "HTTP \(statusCode): \(errStr)"
            }
            if let msg = obj["message"] as? String, !msg.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return "HTTP \(statusCode): \(msg)"
            }
        }
        let text = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if text.isEmpty {
            return "HTTP \(statusCode)"
        }
        return "HTTP \(statusCode): \(text.prefix(240))"
    }

    public static func parseChatCompletionResponse(from data: Data) throws -> String {
        guard let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw AIAssistantError.serverError(OmniL10n.loc("无法解析 AI 返回内容"))
        }
        if let err = obj["error"] as? [String: Any],
           let msg = err["message"] as? String, !msg.isEmpty {
            throw AIAssistantError.serverError(msg)
        }
        if let choices = obj["choices"] as? [[String: Any]],
           let first = choices.first,
           let message = first["message"] as? [String: Any],
           let content = message["content"] as? String {
            return content.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let message = obj["message"] as? [String: Any],
           let content = message["content"] as? String {
            return content.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        throw AIAssistantError.serverError(OmniL10n.loc("AI 未返回有效文本"))
    }

    public struct SSEDeltaChunk: Sendable, Equatable {
        public let content: String?
        public let reasoning: String?
        public let finished: Bool

        public init(content: String? = nil, reasoning: String? = nil, finished: Bool = false) {
            self.content = content
            self.reasoning = reasoning
            self.finished = finished
        }
    }

    public static func parseSSEChunk(fromLine line: String) -> SSEDeltaChunk {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("data:") else { return SSEDeltaChunk() }
        let jsonStr = trimmed.dropFirst("data:".count).trimmingCharacters(in: .whitespaces)
        if jsonStr == "[DONE]" {
            return SSEDeltaChunk(finished: true)
        }
        guard let data = jsonStr.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = obj["choices"] as? [[String: Any]],
              let first = choices.first,
              let delta = first["delta"] as? [String: Any] else {
            return SSEDeltaChunk()
        }
        let text = delta["content"] as? String
        let reasoning = (delta["reasoning_content"] as? String) ?? (delta["reasoning"] as? String)
        return SSEDeltaChunk(content: text, reasoning: reasoning, finished: false)
    }

    /// Parses one `data: {...}` SSE line from OpenAI / Ollama streaming responses. Returns `nil` when stream completes (`[DONE]`) or line carries no delta.
    public static func parseSSEDelta(fromLine line: String) -> (delta: String?, finished: Bool) {
        let chunk = parseSSEChunk(fromLine: line)
        return (chunk.content, chunk.finished)
    }

    public static func parseOllamaModelNames(from data: Data) -> [String] {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let models = obj["models"] as? [[String: Any]] else {
            return []
        }
        return models.compactMap { $0["name"] as? String }.filter { !$0.isEmpty }
    }

    public static func parseOpenAICompatibleModelNames(from data: Data) -> [String] {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let items = obj["data"] as? [[String: Any]] else {
            return []
        }
        return items.compactMap { $0["id"] as? String }.filter { !$0.isEmpty }
    }
}
