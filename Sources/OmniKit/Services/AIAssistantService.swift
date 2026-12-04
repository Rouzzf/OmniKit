import AppKit
import Foundation
import Observation
import OmniKitCore

@Observable
@MainActor
final class AIAssistantService {
    var config: AIAssistantConfig {
        didSet {
            if config.provider == oldValue.provider && config.apiKey != oldValue.apiKey {
                OmniKeychainStore.save(secret: config.apiKey, forAccount: Self.keychainAccount(for: config.provider))
            }
            var sanitized = config
            sanitized.apiKey = ""
            if let data = try? JSONEncoder().encode(sanitized) {
                UserDefaults.standard.set(data, forKey: Keys.config)
            }
        }
    }

    var selectedAction: AIQuickActionKind = .ask
    var draftInput: String = ""
    var activeMessages: [AIConversationMessage] = []
    var currentOutput: String = ""
    var errorMessage: String? = nil
    private(set) var isRunning: Bool = false
    private(set) var detectedOllamaModels: [String] = []
    private(set) var isProbingOllama: Bool = false
    var connectionTestStatus: String? = nil
    var isTestingConnection: Bool = false

    // Multimodal attachment (JPEG base64, stored only in memory for current turn)
    var pendingImageBase64: String? = nil
    var pendingImagePreview: NSImage? = nil

    // History & Templates
    private(set) var history: [AISessionRecord] = []
    var customTemplates: [AIPromptTemplate] = []
    var activeHistoryRecordID: UUID? = nil

    // Inline Command Palette streaming state (kept separate from standalone window chat)
    var inlinePrompt: String = ""
    var inlineOutput: String = ""
    var inlineError: String? = nil
    private(set) var inlineIsRunning: Bool = false

    @ObservationIgnored private let historyURL: URL
    @ObservationIgnored private let templatesURL: URL
    @ObservationIgnored private var activeTask: Task<Void, Never>?
    @ObservationIgnored private var inlineTask: Task<Void, Never>?

    private enum Keys {
        static let config = "omnikit.ai.config"
        static let legacyKeychainAccount = "omnikit.ai.apiKey"
    }

    private static func keychainAccount(for provider: AIProviderPreset) -> String {
        "omnikit.ai.apiKey.\(provider.rawValue)"
    }

    init(storageDirectory: URL) {
        self.historyURL = storageDirectory.appendingPathComponent("ai_history.json")
        self.templatesURL = storageDirectory.appendingPathComponent("ai_templates.json")

        var loadedConfig = AIAssistantConfig()
        if let data = UserDefaults.standard.data(forKey: Keys.config),
           let decoded = try? JSONDecoder().decode(AIAssistantConfig.self, from: data) {
            loadedConfig = decoded
        }

        // Migrate any legacy UserDefaults API key or single-slot Keychain entry into per-provider Keychain slot
        let slot = Self.keychainAccount(for: loadedConfig.provider)
        let providerSecret = OmniKeychainStore.load(forAccount: slot) ?? ""
        let legacyKeychainSecret = OmniKeychainStore.load(forAccount: Keys.legacyKeychainAccount) ?? ""
        let legacyUserDefaultsKey = loadedConfig.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)

        if !legacyUserDefaultsKey.isEmpty {
            OmniKeychainStore.save(secret: legacyUserDefaultsKey, forAccount: slot)
            loadedConfig.apiKey = legacyUserDefaultsKey
            var scrubbed = loadedConfig
            scrubbed.apiKey = ""
            if let cleaned = try? JSONEncoder().encode(scrubbed) {
                UserDefaults.standard.set(cleaned, forKey: Keys.config)
            }
        } else if !providerSecret.isEmpty {
            loadedConfig.apiKey = providerSecret
        } else if !legacyKeychainSecret.isEmpty {
            OmniKeychainStore.save(secret: legacyKeychainSecret, forAccount: slot)
            OmniKeychainStore.delete(forAccount: Keys.legacyKeychainAccount)
            loadedConfig.apiKey = legacyKeychainSecret
        }

        self.config = loadedConfig
        loadHistory()
        loadTemplates()
    }

    func applyProviderPreset(_ preset: AIProviderPreset) {
        var next = config
        next.provider = preset
        next.baseURL = preset.defaultBaseURL
        next.model = preset.defaultModel
        next.apiKey = preset.requiresAPIKey ? (OmniKeychainStore.load(forAccount: Self.keychainAccount(for: preset)) ?? "") : ""
        config = next
        errorMessage = nil
        connectionTestStatus = nil
    }

    func syncFromTranslatorConfig(_ customAPI: CustomTranslateAPIConfig) {
        let base = customAPI.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let key = customAPI.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let model = customAPI.model.trimmingCharacters(in: .whitespacesAndNewlines)
        var next = config
        if base.contains("127.0.0.1:11434") || base.contains("localhost:11434") {
            next.provider = .ollama
        } else if base.contains("deepseek") {
            next.provider = .deepSeek
        } else if base.contains("openrouter") {
            next.provider = .openRouter
        } else if !base.contains("api.openai.com") && !base.isEmpty {
            next.provider = .custom
        } else {
            next.provider = .openAI
        }
        if !base.isEmpty { next.baseURL = base }
        if !key.isEmpty {
            next.apiKey = key
            OmniKeychainStore.save(secret: key, forAccount: Self.keychainAccount(for: next.provider))
        }
        if !model.isEmpty { next.model = model }
        config = next
        connectionTestStatus = nil
    }

    func buildTranslatorConfig() -> CustomTranslateAPIConfig {
        CustomTranslateAPIConfig(
            baseURL: config.baseURL,
            apiKey: config.apiKey,
            model: config.model
        )
    }

    func attachImage(cgImage: CGImage) {
        let maxDim: CGFloat = 1280
        let w = CGFloat(cgImage.width)
        let h = CGFloat(cgImage.height)
        let scale = min(1.0, maxDim / max(w, h, 1))
        let targetSize = NSSize(width: max(1, (w * scale).rounded()), height: max(1, (h * scale).rounded()))

        let nsImg = NSImage(cgImage: cgImage, size: targetSize)
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: Int(targetSize.width),
            pixelsHigh: Int(targetSize.height),
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )
        if let rep {
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            nsImg.draw(in: NSRect(origin: .zero, size: targetSize), from: .zero, operation: .copy, fraction: 1.0)
            NSGraphicsContext.restoreGraphicsState()
            if let jpegData = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.78]) {
                pendingImageBase64 = jpegData.base64EncodedString()
                pendingImagePreview = nsImg
                return
            }
        }
        pendingImagePreview = nsImg
    }

    func clearPendingImage() {
        pendingImageBase64 = nil
        pendingImagePreview = nil
    }

    func detectLocalOllamaModels() async -> [String] {
        guard !isProbingOllama else { return detectedOllamaModels }
        let targetBase = config.provider == .ollama ? config.baseURL : AIProviderPreset.ollama.defaultBaseURL
        guard let tagsURL = AIAssistantEngine.ollamaTagsURL(from: targetBase) else {
            return detectedOllamaModels
        }
        isProbingOllama = true
        defer { isProbingOllama = false }

        var req = URLRequest(url: tagsURL, timeoutInterval: 2.5)
        req.httpMethod = "GET"
        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                connectionTestStatus = "HTTP \(http.statusCode)"
                return []
            }
            let names = AIAssistantEngine.parseOllamaModelNames(from: data)
            detectedOllamaModels = names
            if names.isEmpty {
                connectionTestStatus = OmniL10n.loc("本机 Ollama 已连接，但尚未下载模型")
            } else {
                connectionTestStatus = OmniL10n.locf("已发现 %@ 个本机 Ollama 模型", "\(names.count)")
                if config.provider == .ollama && !names.contains(config.model) {
                    var next = config
                    next.model = names[0]
                    config = next
                }
            }
            return names
        } catch {
            connectionTestStatus = OmniL10n.loc("未检测到运行中的本机 Ollama (127.0.0.1:11434)")
            return []
        }
    }

    func testConnection(lang: AppLanguage) async {
        guard !isTestingConnection else { return }
        isTestingConnection = true
        connectionTestStatus = nil
        defer { isTestingConnection = false }

        let req: URLRequest
        do {
            req = try AIAssistantEngine.buildChatCompletionsRequest(
                config: config,
                action: .ask,
                input: "Reply OK",
                lang: lang,
                stream: false
            )
        } catch {
            connectionTestStatus = error.localizedDescription
            return
        }

        let start = Date()
        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            let ms = Int(Date().timeIntervalSince(start) * 1000)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                connectionTestStatus = AIAssistantEngine.extractErrorMessage(from: data, statusCode: http.statusCode)
                return
            }
            _ = try AIAssistantEngine.parseChatCompletionResponse(from: data)
            connectionTestStatus = OmniL10n.locf("连接成功 · %@ ms", "\(ms)")
        } catch {
            connectionTestStatus = error.localizedDescription
        }
    }

    func startNewConversation() {
        cancelCurrentRun()
        activeHistoryRecordID = nil
        activeMessages.removeAll()
        draftInput = ""
        currentOutput = ""
        errorMessage = nil
        clearPendingImage()
    }

    func cancelCurrentRun() {
        activeTask?.cancel()
        activeTask = nil
        isRunning = false
    }

    func startRun(action: AIQuickActionKind? = nil, input: String? = nil, lang: AppLanguage, resetThread: Bool = false) {
        if resetThread {
            activeMessages.removeAll()
            activeHistoryRecordID = nil
        }
        if let action { selectedAction = action }
        if let input { draftInput = input }
        activeTask?.cancel()
        activeTask = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.run(action: self.selectedAction, input: self.draftInput, lang: lang)
        }
    }

    func regenerateLastReply(lang: AppLanguage) {
        guard !isRunning else { return }
        if let last = activeMessages.last, last.role == "assistant" {
            activeMessages.removeLast()
        }
        guard let lastUser = activeMessages.last(where: { $0.role == "user" }) else { return }
        activeTask?.cancel()
        activeTask = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.streamConversation(action: self.selectedAction, appendUserText: nil, fallbackTitleInput: lastUser.content, lang: lang)
        }
    }

    func run(action: AIQuickActionKind, input: String, lang: AppLanguage) async {
        selectedAction = action
        let trimmedInput = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedInput.isEmpty || pendingImageBase64 != nil else {
            errorMessage = AIAssistantError.emptyInput.localizedDescription
            return
        }
        await streamConversation(action: action, appendUserText: trimmedInput, fallbackTitleInput: trimmedInput, lang: lang)
    }

    private func streamConversation(
        action: AIQuickActionKind,
        appendUserText: String?,
        fallbackTitleInput: String,
        lang: AppLanguage
    ) async {
        errorMessage = nil
        currentOutput = ""

        var snapshotMessages = activeMessages
        let attachedImage = pendingImageBase64
        if let appendUserText {
            let userMsg = AIConversationMessage(
                role: "user",
                content: appendUserText.isEmpty ? OmniL10n.loc("请分析图片内容", lang: lang) : appendUserText,
                hasImageAttachment: attachedImage != nil
            )
            snapshotMessages.append(userMsg)
        }

        let request: URLRequest
        do {
            request = try AIAssistantEngine.buildMultiTurnChatRequest(
                config: config,
                action: action,
                messages: snapshotMessages,
                imageBase64JPEG: attachedImage,
                lang: lang,
                stream: true
            )
        } catch {
            errorMessage = error.localizedDescription
            return
        }

        if appendUserText != nil {
            activeMessages = snapshotMessages
            draftInput = ""
            clearPendingImage()
        }

        let assistantPlaceholder = AIConversationMessage(role: "assistant", content: "")
        activeMessages.append(assistantPlaceholder)
        let assistantID = assistantPlaceholder.id

        isRunning = true
        defer { isRunning = false }

        do {
            let (bytes, response) = try await URLSession.shared.bytes(for: request)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                var rawData = Data()
                for try await b in bytes {
                    rawData.append(b)
                    if rawData.count > 16_384 { break }
                }
                removeMessageIfEmpty(id: assistantID)
                errorMessage = AIAssistantEngine.extractErrorMessage(from: rawData, statusCode: http.statusCode)
                return
            }

            var accumulated = ""
            var nonStreamBuffer: [String] = []
            for try await line in bytes.lines {
                if Task.isCancelled { break }
                let parsed = AIAssistantEngine.parseSSEDelta(fromLine: line)
                if let delta = parsed.delta {
                    accumulated += delta
                    currentOutput = accumulated
                    updateMessageContent(id: assistantID, content: accumulated)
                } else if parsed.finished {
                    break
                } else if !line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !line.hasPrefix("data:") {
                    nonStreamBuffer.append(line)
                }
            }

            if accumulated.isEmpty && !nonStreamBuffer.isEmpty {
                let raw = nonStreamBuffer.joined(separator: "\n")
                if let data = raw.data(using: .utf8),
                   let full = try? AIAssistantEngine.parseChatCompletionResponse(from: data) {
                    accumulated = full
                    currentOutput = full
                    updateMessageContent(id: assistantID, content: full)
                }
            }

            let trimmedOut = currentOutput.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedOut.isEmpty {
                updateMessageContent(id: assistantID, content: trimmedOut)
                saveOrUpdateHistory(
                    action: action,
                    firstInput: activeMessages.first(where: { $0.role == "user" })?.content ?? fallbackTitleInput,
                    latestOutput: trimmedOut
                )
            } else {
                removeMessageIfEmpty(id: assistantID)
                if !Task.isCancelled && errorMessage == nil {
                    errorMessage = OmniL10n.loc("AI 未返回有效文本", lang: lang)
                }
            }
        } catch {
            removeMessageIfEmpty(id: assistantID)
            if !Task.isCancelled {
                errorMessage = error.localizedDescription
            }
        }
    }

    // MARK: - Inline Command Palette Streaming

    func runInlinePaletteQuery(_ prompt: String, lang: AppLanguage) {
        let clean = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }

        inlineTask?.cancel()
        inlinePrompt = clean
        inlineOutput = ""
        inlineError = nil

        let request: URLRequest
        do {
            request = try AIAssistantEngine.buildChatCompletionsRequest(
                config: config,
                action: .ask,
                input: clean,
                lang: lang,
                stream: true
            )
        } catch {
            inlineError = error.localizedDescription
            return
        }

        inlineIsRunning = true
        inlineTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.inlineIsRunning = false }
            do {
                let (bytes, response) = try await URLSession.shared.bytes(for: request)
                if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                    var rawData = Data()
                    for try await b in bytes {
                        rawData.append(b)
                        if rawData.count > 16_384 { break }
                    }
                    self.inlineError = AIAssistantEngine.extractErrorMessage(from: rawData, statusCode: http.statusCode)
                    return
                }
                var accumulated = ""
                var fallbackLines: [String] = []
                for try await line in bytes.lines {
                    if Task.isCancelled { break }
                    let parsed = AIAssistantEngine.parseSSEDelta(fromLine: line)
                    if let delta = parsed.delta {
                        accumulated += delta
                        self.inlineOutput = accumulated
                    } else if parsed.finished {
                        break
                    } else if !line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !line.hasPrefix("data:") {
                        fallbackLines.append(line)
                    }
                }
                if accumulated.isEmpty && !fallbackLines.isEmpty,
                   let data = fallbackLines.joined(separator: "\n").data(using: .utf8),
                   let full = try? AIAssistantEngine.parseChatCompletionResponse(from: data) {
                    self.inlineOutput = full
                } else if self.inlineOutput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !Task.isCancelled {
                    self.inlineError = OmniL10n.loc("AI 未返回有效文本", lang: lang)
                }
            } catch {
                if !Task.isCancelled {
                    self.inlineError = error.localizedDescription
                }
            }
        }
    }

    func cancelInlinePaletteQuery() {
        inlineTask?.cancel()
        inlineTask = nil
        inlineIsRunning = false
    }

    func promoteInlineToMainThread() {
        let prompt = inlinePrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let answer = inlineOutput.trimmingCharacters(in: .whitespacesAndNewlines)
        cancelInlinePaletteQuery()
        selectedAction = .ask
        errorMessage = inlineError
        activeHistoryRecordID = nil
        if !prompt.isEmpty && !answer.isEmpty {
            activeMessages = [
                AIConversationMessage(role: "user", content: prompt),
                AIConversationMessage(role: "assistant", content: answer)
            ]
            currentOutput = answer
            draftInput = ""
            saveOrUpdateHistory(action: .ask, firstInput: prompt, latestOutput: answer)
        } else {
            activeMessages = []
            draftInput = prompt
            currentOutput = ""
        }
    }

    // MARK: - History & Templates

    func loadRecord(_ record: AISessionRecord) {
        cancelCurrentRun()
        activeHistoryRecordID = record.id
        selectedAction = record.action
        errorMessage = nil
        clearPendingImage()
        if let thread = record.messages, !thread.isEmpty {
            activeMessages = thread
            draftInput = ""
            currentOutput = thread.last(where: { $0.role == "assistant" })?.content ?? record.output
        } else {
            activeMessages = [
                AIConversationMessage(role: "user", content: record.input, createdAt: record.createdAt),
                AIConversationMessage(role: "assistant", content: record.output, createdAt: record.createdAt)
            ]
            draftInput = ""
            currentOutput = record.output
        }
    }

    func deleteHistoryRecord(id: UUID) {
        history.removeAll { $0.id == id }
        if activeHistoryRecordID == id {
            activeHistoryRecordID = nil
        }
        persistHistory()
    }

    func clearHistory() {
        history.removeAll()
        activeHistoryRecordID = nil
        persistHistory()
    }

    func addTemplate(_ template: AIPromptTemplate) {
        customTemplates.append(template)
        persistTemplates()
    }

    func removeTemplate(id: String) {
        customTemplates.removeAll { $0.id == id }
        persistTemplates()
    }

    func replaceTemplates(_ templates: [AIPromptTemplate]) {
        customTemplates = templates
        persistTemplates()
    }

    private func updateMessageContent(id: UUID, content: String) {
        if let idx = activeMessages.firstIndex(where: { $0.id == id }) {
            let old = activeMessages[idx]
            activeMessages[idx] = AIConversationMessage(
                id: old.id,
                role: old.role,
                content: content,
                hasImageAttachment: old.hasImageAttachment,
                createdAt: old.createdAt
            )
        }
    }

    private func removeMessageIfEmpty(id: UUID) {
        if let idx = activeMessages.firstIndex(where: { $0.id == id }),
           activeMessages[idx].content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            activeMessages.remove(at: idx)
        }
    }

    private func saveOrUpdateHistory(action: AIQuickActionKind, firstInput: String, latestOutput: String) {
        let recordID = activeHistoryRecordID ?? UUID()
        activeHistoryRecordID = recordID
        let rec = AISessionRecord(
            id: recordID,
            createdAt: Date(),
            action: action,
            input: firstInput,
            output: latestOutput,
            model: config.model,
            providerName: config.provider.title,
            messages: activeMessages
        )
        history.removeAll { $0.id == recordID }
        history.insert(rec, at: 0)
        if history.count > 50 {
            history = Array(history.prefix(50))
        }
        persistHistory()
    }

    private func loadHistory() {
        guard let data = try? Data(contentsOf: historyURL),
              let decoded = try? JSONDecoder().decode([AISessionRecord].self, from: data) else {
            return
        }
        history = decoded
    }

    private func persistHistory() {
        guard let data = try? JSONEncoder().encode(history) else { return }
        try? data.write(to: historyURL, options: .atomic)
    }

    private func loadTemplates() {
        if let data = try? Data(contentsOf: templatesURL),
           let decoded = try? JSONDecoder().decode([AIPromptTemplate].self, from: data),
           !decoded.isEmpty {
            customTemplates = decoded
        } else {
            customTemplates = AIPromptTemplate.defaults
        }
    }

    private func persistTemplates() {
        guard let data = try? JSONEncoder().encode(customTemplates) else { return }
        try? data.write(to: templatesURL, options: .atomic)
    }
}
