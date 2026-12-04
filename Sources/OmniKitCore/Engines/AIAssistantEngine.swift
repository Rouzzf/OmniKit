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

public struct AIAssistantConfig: Codable, Sendable, Equatable {
    public var provider: AIProviderPreset
    public var baseURL: String
    public var apiKey: String
    public var model: String
    public var temperature: Double
    public var customSystemPrompt: String

    public init(
        provider: AIProviderPreset = .ollama,
        baseURL: String = AIProviderPreset.ollama.defaultBaseURL,
        apiKey: String = "",
        model: String = AIProviderPreset.ollama.defaultModel,
        temperature: Double = 0.3,
        customSystemPrompt: String = ""
    ) {
        self.provider = provider
        self.baseURL = baseURL
        self.apiKey = apiKey
        self.model = model
        self.temperature = temperature
        self.customSystemPrompt = customSystemPrompt
    }

    public var isReadyToRun: Bool {
        let cleanBase = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanModel = model.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanBase.isEmpty, !cleanModel.isEmpty else { return false }
        if provider.requiresAPIKey {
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

public struct AISessionRecord: Identifiable, Codable, Sendable, Equatable {
    public let id: UUID
    public let createdAt: Date
    public let action: AIQuickActionKind
    public let input: String
    public let output: String
    public let model: String
    public let providerName: String

    public init(
        id: UUID = UUID(),
        createdAt: Date = Date(),
        action: AIQuickActionKind,
        input: String,
        output: String,
        model: String,
        providerName: String
    ) {
        self.id = id
        self.createdAt = createdAt
        self.action = action
        self.input = input
        self.output = output
        self.model = model
        self.providerName = providerName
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
        let cleanInput = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanInput.isEmpty else {
            throw AIAssistantError.emptyInput
        }
        guard let url = chatCompletionsURL(from: config.baseURL) else {
            throw AIAssistantError.invalidEndpoint
        }
        let cleanKey = config.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if config.provider.requiresAPIKey && cleanKey.isEmpty {
            throw AIAssistantError.missingAPIKey
        }

        let cleanModel = config.model.trimmingCharacters(in: .whitespacesAndNewlines)
        let payload: [String: Any] = [
            "model": cleanModel.isEmpty ? config.provider.defaultModel : cleanModel,
            "temperature": config.temperature,
            "stream": stream,
            "messages": [
                ["role": "system", "content": action.systemPrompt(for: lang, customOverride: config.customSystemPrompt)],
                ["role": "user", "content": cleanInput]
            ]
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

    /// Parses one `data: {...}` SSE line from OpenAI / Ollama streaming responses. Returns `nil` when stream completes (`[DONE]`) or line carries no delta.
    public static func parseSSEDelta(fromLine line: String) -> (delta: String?, finished: Bool) {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("data:") else { return (nil, false) }
        let jsonStr = trimmed.dropFirst("data:".count).trimmingCharacters(in: .whitespaces)
        if jsonStr == "[DONE]" {
            return (nil, true)
        }
        guard let data = jsonStr.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = obj["choices"] as? [[String: Any]],
              let first = choices.first,
              let delta = first["delta"] as? [String: Any] else {
            return (nil, false)
        }
        if let text = delta["content"] as? String {
            return (text, false)
        }
        return (nil, false)
    }

    public static func parseOllamaModelNames(from data: Data) -> [String] {
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let models = obj["models"] as? [[String: Any]] else {
            return []
        }
        return models.compactMap { $0["name"] as? String }.filter { !$0.isEmpty }
    }
}
