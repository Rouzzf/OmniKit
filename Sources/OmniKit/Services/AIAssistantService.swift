import AppKit
import Foundation
import Observation
import OmniKitCore

@Observable
@MainActor
final class AIAssistantService {
    var config: AIAssistantConfig {
        didSet {
            saveCurrentProfileAndConfig(oldValue: oldValue)
            recomputeReadiness()
        }
    }

    private(set) var readiness: AIReadinessState = .unconfigured
    var isEffectivelyReady: Bool { readiness.isReady }

    var selectedAction: AIQuickActionKind = .ask
    var draftInput: String = ""
    var activeMessages: [AIConversationMessage] = []
    var currentOutput: String = ""
    var currentReasoning: String = ""
    var errorMessage: String? = nil
    var requestExpandSetup: Bool = false
    private(set) var isRunning: Bool = false
    private(set) var detectedOllamaModels: [String] = []
    private(set) var isProbingOllama: Bool = false
    var connectionTestStatus: String? = nil
    var isTestingConnection: Bool = false
    var lastRunLatencyMs: Int? = nil

    // Multimodal attachment (JPEG base64, stored only in memory for current turn)
    var pendingImageBase64: String? = nil
    var pendingImagePreview: NSImage? = nil
    @ObservationIgnored private var lastTurnImageBase64: String? = nil
    @ObservationIgnored private var lastTurnImagePreview: NSImage? = nil

    // History, Templates & Saved Quick-Switch Profiles
    private(set) var history: [AISessionRecord] = []
    var customTemplates: [AIPromptTemplate] = []
    private(set) var savedProfiles: [SavedAIProfile] = []
    var activeSavedProfileID: UUID? = nil
    var activeHistoryRecordID: UUID? = nil

    // Inline Command Palette streaming state (kept separate from standalone window chat)
    var inlinePrompt: String = ""
    var inlineOutput: String = ""
    var inlineError: String? = nil
    private(set) var inlineIsRunning: Bool = false

    // Floating Quick Action HUD streaming state (non-destructive; never aborts main chat)
    var quickHUDAction: AIQuickActionKind = .ask
    var quickHUDPrompt: String = ""
    var quickHUDOutput: String = ""
    var quickHUDReasoning: String = ""
    var quickHUDError: String? = nil
    private(set) var quickHUDIsRunning: Bool = false
    var quickHUDImagePreview: NSImage? = nil
    @ObservationIgnored private var quickHUDImageBase64: String? = nil
    @ObservationIgnored private var quickHUDTask: Task<Void, Never>?
    @ObservationIgnored private var quickHUDRunID: Int = 0

    @ObservationIgnored private let historyURL: URL
    @ObservationIgnored private let templatesURL: URL
    @ObservationIgnored private var activeTask: Task<Void, Never>?
    @ObservationIgnored private var inlineTask: Task<Void, Never>?
    @ObservationIgnored private var activeRunID: Int = 0
    @ObservationIgnored private var inlineRunID: Int = 0
    @ObservationIgnored private var keychainDebounceTask: Task<Void, Never>?
    @ObservationIgnored private var providerProfiles: [String: AIProviderProfile] = [:]
    @ObservationIgnored private var localServerVerified: Set<AIProviderPreset> = []
    @ObservationIgnored private var localServerLastError: [AIProviderPreset: String] = [:]
    @ObservationIgnored private var isSwitchingProfile = false

    private enum Keys {
        static let config = "omnikit.ai.config"
        static let profiles = "omnikit.ai.providerProfiles"
        static let savedProfiles = "omnikit.ai.savedProfiles"
        static let legacyKeychainAccount = "omnikit.ai.apiKey"
    }

    private static func keychainAccount(for provider: AIProviderPreset) -> String {
        "omnikit.ai.apiKey.\(provider.rawValue)"
    }

    private static func savedProfileKeychainAccount(for id: UUID) -> String {
        "omnikit.ai.savedProfileKey.\(id.uuidString)"
    }

    private static var shouldSkipNetworkStartupProbe: Bool {
        if NSClassFromString("XCTestCase") != nil { return true }
        let env = ProcessInfo.processInfo.environment
        if env["CI"] == "true" || env["XCTestConfigurationFilePath"] != nil { return true }
        let args = ProcessInfo.processInfo.arguments
        return args.contains("--smoke-test") || args.contains("--render-previews")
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

        if let pData = UserDefaults.standard.data(forKey: Keys.profiles),
           let decodedProfiles = try? JSONDecoder().decode([String: AIProviderProfile].self, from: pData) {
            self.providerProfiles = decodedProfiles
        }
        if let spData = UserDefaults.standard.data(forKey: Keys.savedProfiles),
           let decodedSaved = try? JSONDecoder().decode([SavedAIProfile].self, from: spData) {
            self.savedProfiles = decodedSaved
        }

        self.config = loadedConfig
        loadHistory()
        loadTemplates()
        recomputeReadiness()

        if !Self.shouldSkipNetworkStartupProbe && !loadedConfig.provider.requiresAPIKey {
            Task { @MainActor [weak self] in
                _ = await self?.detectLocalModels(silent: true)
            }
        }
    }

    private func saveCurrentProfileAndConfig(oldValue: AIAssistantConfig) {
        if config.provider == oldValue.provider && config.baseURL != oldValue.baseURL {
            localServerVerified.remove(config.provider)
            localServerLastError.removeValue(forKey: config.provider)
        }
        if isSwitchingProfile {
            keychainDebounceTask?.cancel()
            keychainDebounceTask = nil
        } else {
            activeSavedProfileID = nil
            if config.provider == oldValue.provider && config.apiKey != oldValue.apiKey {
                let acct = Self.keychainAccount(for: config.provider)
                let secret = config.apiKey
                keychainDebounceTask?.cancel()
                keychainDebounceTask = Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(350))
                    guard !Task.isCancelled else { return }
                    OmniKeychainStore.save(secret: secret, forAccount: acct)
                }
            }
        }
        providerProfiles[config.provider.rawValue] = AIProviderProfile(
            baseURL: config.baseURL,
            model: config.model,
            temperature: config.temperature
        )
        if let pData = try? JSONEncoder().encode(providerProfiles) {
            UserDefaults.standard.set(pData, forKey: Keys.profiles)
        }
        var sanitized = config
        sanitized.apiKey = ""
        if let data = try? JSONEncoder().encode(sanitized) {
            UserDefaults.standard.set(data, forKey: Keys.config)
        }
    }

    func commitAPIKeyNow() {
        keychainDebounceTask?.cancel()
        keychainDebounceTask = nil
        if config.provider.requiresAPIKey {
            OmniKeychainStore.save(secret: config.apiKey, forAccount: Self.keychainAccount(for: config.provider))
        }
        recomputeReadiness()
    }

    func recomputeReadiness() {
        let prov = config.provider
        let cleanBase = config.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanModel = config.model.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanKey = config.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !cleanBase.isEmpty, !cleanModel.isEmpty else {
            readiness = .unconfigured
            return
        }

        if config.effectivelyRequiresAPIKey {
            if cleanKey.isEmpty {
                readiness = .missingAPIKey(prov)
            } else {
                readiness = .ready(provider: prov, model: cleanModel)
            }
            return
        }

        if isProbingOllama {
            readiness = .probing
            return
        }
        if localServerVerified.contains(prov) {
            readiness = .ready(provider: prov, model: cleanModel)
        } else if let offlineMsg = localServerLastError[prov] {
            readiness = .localOffline(prov, offlineMsg)
        } else {
            readiness = .unconfigured
        }
    }

    func saveCurrentAsProfile(name: String) {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else { return }
        commitAPIKeyNow()
        let entry = SavedAIProfile(
            name: cleanName,
            provider: config.provider,
            baseURL: config.baseURL,
            model: config.model,
            temperature: config.temperature,
            customSystemPrompt: config.customSystemPrompt
        )
        let cleanKey = config.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanKey.isEmpty {
            OmniKeychainStore.save(secret: config.apiKey, forAccount: Self.savedProfileKeychainAccount(for: entry.id))
        }
        savedProfiles.insert(entry, at: 0)
        activeSavedProfileID = entry.id
        persistSavedProfiles()
    }

    func activateSavedProfile(_ profile: SavedAIProfile) {
        cancelCurrentRun()
        cancelInlinePaletteQuery()
        keychainDebounceTask?.cancel()
        keychainDebounceTask = nil
        if activeSavedProfileID == nil && config.provider.requiresAPIKey {
            OmniKeychainStore.save(secret: config.apiKey, forAccount: Self.keychainAccount(for: config.provider))
        }

        // Strict per-profile isolation: NEVER fall back to shared per-provider Keychain slot,
        // preventing key leakage when switching to a keyless .custom endpoint.
        let key = OmniKeychainStore.load(forAccount: Self.savedProfileKeychainAccount(for: profile.id)) ?? ""

        if !profile.provider.requiresAPIKey {
            localServerVerified.remove(profile.provider)
            localServerLastError.removeValue(forKey: profile.provider)
        }

        isSwitchingProfile = true
        config = AIAssistantConfig(
            provider: profile.provider,
            baseURL: profile.baseURL,
            apiKey: key,
            model: profile.model,
            temperature: profile.temperature,
            customSystemPrompt: profile.customSystemPrompt
        )
        isSwitchingProfile = false
        activeSavedProfileID = profile.id
        errorMessage = nil
        connectionTestStatus = nil
        if !config.effectivelyRequiresAPIKey && !Self.shouldSkipNetworkStartupProbe {
            Task { @MainActor [weak self] in
                _ = await self?.detectLocalModels(silent: true)
            }
        }
        ToastHUDController.shared.show(
            message: OmniL10n.locf("已切换 AI 配置档：%@", profile.name),
            symbol: "sparkles",
            accent: .purple
        )
    }

    func deleteSavedProfile(id: UUID) {
        OmniKeychainStore.delete(forAccount: Self.savedProfileKeychainAccount(for: id))
        savedProfiles.removeAll { $0.id == id }
        if activeSavedProfileID == id {
            activeSavedProfileID = nil
        }
        persistSavedProfiles()
    }

    private func persistSavedProfiles() {
        if let data = try? JSONEncoder().encode(savedProfiles) {
            UserDefaults.standard.set(data, forKey: Keys.savedProfiles)
        }
    }

    func applyProviderPreset(_ preset: AIProviderPreset) {
        commitAPIKeyNow()
        var next = config
        next.provider = preset
        if let savedProfile = providerProfiles[preset.rawValue] {
            next.baseURL = savedProfile.baseURL.isEmpty ? preset.defaultBaseURL : savedProfile.baseURL
            next.model = savedProfile.model.isEmpty ? preset.defaultModel : savedProfile.model
            next.temperature = savedProfile.temperature
        } else {
            next.baseURL = preset.defaultBaseURL
            next.model = preset.defaultModel
        }
        next.apiKey = preset.requiresAPIKey ? (OmniKeychainStore.load(forAccount: Self.keychainAccount(for: preset)) ?? "") : ""
        config = next
        errorMessage = nil
        connectionTestStatus = nil
        if !preset.requiresAPIKey && !Self.shouldSkipNetworkStartupProbe {
            Task { @MainActor [weak self] in
                _ = await self?.detectLocalModels(silent: true)
            }
        }
    }

    func applyBackupConfig(
        provider: AIProviderPreset,
        baseURL: String?,
        model: String?,
        temperature: Double?,
        customSystemPrompt: String?
    ) {
        var next = config
        next.provider = provider
        if let baseURL, !baseURL.isEmpty { next.baseURL = baseURL }
        if let model, !model.isEmpty { next.model = model }
        if let temperature { next.temperature = temperature }
        if let customSystemPrompt { next.customSystemPrompt = customSystemPrompt }
        next.apiKey = provider.requiresAPIKey ? (OmniKeychainStore.load(forAccount: Self.keychainAccount(for: provider)) ?? "") : ""
        config = next
        if !config.effectivelyRequiresAPIKey && !Self.shouldSkipNetworkStartupProbe {
            Task { @MainActor [weak self] in
                _ = await self?.detectLocalModels(silent: true)
            }
        }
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
        if !config.effectivelyRequiresAPIKey && !Self.shouldSkipNetworkStartupProbe {
            Task { @MainActor [weak self] in
                _ = await self?.detectLocalModels(silent: true)
            }
        }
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

    func detectLocalOllamaModels(silent: Bool = false) async -> [String] {
        await detectLocalModels(silent: silent)
    }

    func detectLocalModels(silent: Bool = false) async -> [String] {
        guard !isProbingOllama else { return detectedOllamaModels }
        let prov = config.provider
        let targetProvider: AIProviderPreset = config.effectivelyRequiresAPIKey ? .ollama : prov
        let targetBase = config.effectivelyRequiresAPIKey ? AIProviderPreset.ollama.defaultBaseURL : config.baseURL

        let probeURL: URL?
        if targetProvider == .ollama {
            probeURL = AIAssistantEngine.ollamaTagsURL(from: targetBase)
        } else {
            let trimmed = targetBase.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            probeURL = URL(string: "\(trimmed)/models")
        }
        guard let probeURL else { return detectedOllamaModels }

        isProbingOllama = true
        recomputeReadiness()
        defer {
            isProbingOllama = false
            recomputeReadiness()
        }

        var req = URLRequest(url: probeURL, timeoutInterval: 1.8)
        req.httpMethod = "GET"
        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                let err = "HTTP \(http.statusCode)"
                localServerVerified.remove(targetProvider)
                localServerLastError[targetProvider] = err
                if !silent { connectionTestStatus = err }
                return []
            }
            let names: [String]
            if targetProvider == .ollama {
                names = AIAssistantEngine.parseOllamaModelNames(from: data)
            } else {
                names = AIAssistantEngine.parseOpenAICompatibleModelNames(from: data)
            }
            detectedOllamaModels = names
            if names.isEmpty {
                let msg = OmniL10n.loc("本机服务已连接，但尚未检测到可用模型")
                localServerVerified.remove(targetProvider)
                localServerLastError[targetProvider] = msg
                if !silent { connectionTestStatus = msg }
            } else {
                localServerVerified.insert(targetProvider)
                localServerLastError.removeValue(forKey: targetProvider)
                if !silent {
                    connectionTestStatus = OmniL10n.locf("已发现 %@ 个本机可用模型", "\(names.count)")
                }
                if config.provider == targetProvider && !names.contains(config.model) {
                    var next = config
                    next.model = names[0]
                    config = next
                }
            }
            return names
        } catch {
            let msg = targetProvider == .ollama
                ? OmniL10n.loc("未检测到运行中的本机 Ollama (127.0.0.1:11434)")
                : OmniL10n.loc("未检测到运行中的本机 LM Studio (127.0.0.1:1234)")
            localServerVerified.remove(targetProvider)
            localServerLastError[targetProvider] = msg
            if !silent { connectionTestStatus = msg }
            return []
        }
    }

    @discardableResult
    func testConnection(lang: AppLanguage) async -> Bool {
        guard !isTestingConnection else { return false }
        commitAPIKeyNow()
        isTestingConnection = true
        connectionTestStatus = nil
        defer {
            isTestingConnection = false
            recomputeReadiness()
        }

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
            return false
        }

        let start = Date()
        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            let ms = Int(Date().timeIntervalSince(start) * 1000)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                let msg = AIAssistantEngine.extractErrorMessage(from: data, statusCode: http.statusCode)
                connectionTestStatus = msg
                if !config.effectivelyRequiresAPIKey {
                    localServerVerified.remove(config.provider)
                    localServerLastError[config.provider] = msg
                }
                return false
            }
            _ = try AIAssistantEngine.parseChatCompletionResponse(from: data)
            if !config.effectivelyRequiresAPIKey {
                localServerVerified.insert(config.provider)
                localServerLastError.removeValue(forKey: config.provider)
            }
            connectionTestStatus = OmniL10n.locf("连接成功 · %@ ms", "\(ms)")
            return true
        } catch {
            connectionTestStatus = error.localizedDescription
            if !config.effectivelyRequiresAPIKey {
                localServerVerified.remove(config.provider)
                localServerLastError[config.provider] = error.localizedDescription
            }
            return false
        }
    }

    func archiveCurrentConversationIfNeeded() {
        let userFirst = activeMessages.first(where: { $0.role == "user" })?.content ?? ""
        let lastOut = activeMessages.last(where: { $0.role == "assistant" && !$0.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })?.content ?? ""
        if !userFirst.isEmpty && !lastOut.isEmpty {
            saveOrUpdateHistory(action: selectedAction, firstInput: userFirst, latestOutput: lastOut)
        }
        activeHistoryRecordID = nil
        activeMessages.removeAll()
        currentOutput = ""
        currentReasoning = ""
        errorMessage = nil
    }

    func startNewConversation() {
        cancelCurrentRun()
        activeHistoryRecordID = nil
        activeMessages.removeAll()
        draftInput = ""
        currentOutput = ""
        currentReasoning = ""
        errorMessage = nil
        clearPendingImage()
    }

    func cancelCurrentRun() {
        activeRunID &+= 1
        activeTask?.cancel()
        activeTask = nil
        isRunning = false
    }

    func startRun(action: AIQuickActionKind? = nil, input: String? = nil, lang: AppLanguage, resetThread: Bool = false) {
        commitAPIKeyNow()
        cancelCurrentRun()
        if resetThread {
            activeMessages.removeAll()
            activeHistoryRecordID = nil
        }
        if let action { selectedAction = action }
        if let input { draftInput = input }
        let runID = activeRunID
        activeTask = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.run(action: self.selectedAction, input: self.draftInput, lang: lang, runID: runID)
        }
    }

    func regenerateLastReply(lang: AppLanguage) {
        guard !isRunning else { return }
        if let last = activeMessages.last, last.role == "assistant" {
            activeMessages.removeLast()
        }
        guard let lastUser = activeMessages.last(where: { $0.role == "user" }) else { return }
        cancelCurrentRun()
        let runID = activeRunID
        let fallbackImg = lastUser.hasImageAttachment ? lastTurnImageBase64 : nil
        activeTask = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.streamConversation(
                action: self.selectedAction,
                appendUserText: nil,
                explicitImageBase64: fallbackImg,
                fallbackTitleInput: lastUser.content,
                lang: lang,
                runID: runID
            )
        }
    }

    func run(action: AIQuickActionKind, input: String, lang: AppLanguage, runID: Int? = nil) async {
        selectedAction = action
        let trimmedInput = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedInput.isEmpty || pendingImageBase64 != nil else {
            errorMessage = AIAssistantError.emptyInput.localizedDescription
            return
        }
        let targetRunID: Int
        if let runID {
            targetRunID = runID
        } else {
            activeRunID &+= 1
            targetRunID = activeRunID
        }
        await streamConversation(
            action: action,
            appendUserText: trimmedInput,
            explicitImageBase64: nil,
            fallbackTitleInput: trimmedInput,
            lang: lang,
            runID: targetRunID
        )
    }

    func runStructuredPrompt(
        systemPrompt: String,
        userPrompt: String,
        temperature: Double = 0.1
    ) async throws -> String {
        commitAPIKeyNow()
        var customConfig = config
        customConfig.temperature = temperature
        customConfig.customSystemPrompt = systemPrompt
        let req = try AIAssistantEngine.buildChatCompletionsRequest(
            config: customConfig,
            action: .ask,
            input: userPrompt,
            lang: .en,
            stream: false
        )
        let (data, response) = try await URLSession.shared.data(for: req)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw AIAssistantError.serverError(AIAssistantEngine.extractErrorMessage(from: data, statusCode: http.statusCode))
        }
        return try AIAssistantEngine.parseChatCompletionResponse(from: data)
    }

    private func streamConversation(
        action: AIQuickActionKind,
        appendUserText: String?,
        explicitImageBase64: String? = nil,
        fallbackTitleInput: String,
        lang: AppLanguage,
        runID: Int
    ) async {
        errorMessage = nil
        currentOutput = ""
        currentReasoning = ""
        lastRunLatencyMs = nil
        let startTime = Date()

        var snapshotMessages = activeMessages
        let attachedImage = explicitImageBase64 ?? pendingImageBase64
        let thumbB64 = attachedImage.flatMap { Self.makeCompactThumbnailBase64(fromJPEG: $0) }
        if let appendUserText {
            let userMsg = AIConversationMessage(
                role: "user",
                content: appendUserText.isEmpty ? OmniL10n.loc("请分析图片内容", lang: lang) : appendUserText,
                hasImageAttachment: attachedImage != nil,
                imageThumbnailBase64: thumbB64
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

        let savedDraftBackup = draftInput
        let savedImgB64 = pendingImageBase64
        let savedImgPreview = pendingImagePreview
        if let attachedImage {
            lastTurnImageBase64 = attachedImage
            if let savedImgPreview {
                lastTurnImagePreview = savedImgPreview
            }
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
        defer {
            if self.activeRunID == runID {
                self.isRunning = false
            }
        }

        do {
            let (bytes, response) = try await URLSession.shared.bytes(for: request)
            if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                var rawData = Data()
                for try await b in bytes {
                    rawData.append(b)
                    if rawData.count > 16_384 { break }
                }
                removeMessageIfEmpty(id: assistantID)
                if appendUserText != nil && savedDraftBackup.isEmpty == false {
                    draftInput = savedDraftBackup
                }
                if pendingImageBase64 == nil, let savedImgB64, let savedImgPreview {
                    pendingImageBase64 = savedImgB64
                    pendingImagePreview = savedImgPreview
                }
                errorMessage = AIAssistantEngine.extractErrorMessage(from: rawData, statusCode: http.statusCode)
                return
            }

            var accumulated = ""
            var accumulatedReasoning = ""
            var nonStreamBuffer: [String] = []
            var lastUIUpdate = ContinuousClock.now
            for try await line in bytes.lines {
                if Task.isCancelled || self.activeRunID != runID { break }
                let chunk = AIAssistantEngine.parseSSEChunk(fromLine: line)
                if let rDelta = chunk.reasoning {
                    accumulatedReasoning += rDelta
                    let now = ContinuousClock.now
                    if now - lastUIUpdate >= .milliseconds(35) {
                        currentReasoning = accumulatedReasoning
                        updateMessageContent(id: assistantID, content: accumulated, reasoning: accumulatedReasoning)
                        lastUIUpdate = now
                    }
                }
                if let delta = chunk.content {
                    accumulated += delta
                    let now = ContinuousClock.now
                    if now - lastUIUpdate >= .milliseconds(35) {
                        currentOutput = accumulated
                        currentReasoning = accumulatedReasoning
                        updateMessageContent(id: assistantID, content: accumulated, reasoning: accumulatedReasoning)
                        lastUIUpdate = now
                    }
                } else if chunk.finished {
                    break
                } else if !line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !line.hasPrefix("data:") {
                    nonStreamBuffer.append(line)
                }
            }

            guard !Task.isCancelled && self.activeRunID == runID else {
                removeMessageIfEmpty(id: assistantID)
                return
            }

            let finalReasoning = accumulatedReasoning.trimmingCharacters(in: .whitespacesAndNewlines)
            if accumulatedReasoning != currentReasoning {
                currentReasoning = accumulatedReasoning
            }
            if accumulated != currentOutput {
                currentOutput = accumulated
            }
            updateMessageContent(
                id: assistantID,
                content: accumulated,
                reasoning: finalReasoning.isEmpty ? nil : finalReasoning
            )

            if accumulated.isEmpty && !nonStreamBuffer.isEmpty {
                let raw = nonStreamBuffer.joined(separator: "\n")
                if let data = raw.data(using: .utf8),
                   let full = try? AIAssistantEngine.parseChatCompletionResponse(from: data) {
                    accumulated = full
                    currentOutput = full
                    updateMessageContent(
                        id: assistantID,
                        content: full,
                        reasoning: finalReasoning.isEmpty ? nil : finalReasoning
                    )
                }
            }

            let trimmedOut = currentOutput.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedOut.isEmpty {
                if !config.provider.requiresAPIKey {
                    localServerVerified.insert(config.provider)
                    localServerLastError.removeValue(forKey: config.provider)
                    recomputeReadiness()
                }
                lastRunLatencyMs = max(1, Int(Date().timeIntervalSince(startTime) * 1000))
                updateMessageContent(
                    id: assistantID,
                    content: trimmedOut,
                    reasoning: finalReasoning.isEmpty ? nil : finalReasoning
                )
                saveOrUpdateHistory(
                    action: action,
                    firstInput: activeMessages.first(where: { $0.role == "user" })?.content ?? fallbackTitleInput,
                    latestOutput: trimmedOut
                )
            } else {
                removeMessageIfEmpty(id: assistantID)
                if errorMessage == nil {
                    errorMessage = OmniL10n.loc("AI 未返回有效文本", lang: lang)
                }
            }
        } catch {
            removeMessageIfEmpty(id: assistantID)
            guard !Task.isCancelled && self.activeRunID == runID else { return }
            if appendUserText != nil && !savedDraftBackup.isEmpty {
                draftInput = savedDraftBackup
            }
            if pendingImageBase64 == nil, let savedImgB64, let savedImgPreview {
                pendingImageBase64 = savedImgB64
                pendingImagePreview = savedImgPreview
            }
            errorMessage = error.localizedDescription
            if !config.provider.requiresAPIKey {
                localServerVerified.remove(config.provider)
                localServerLastError[config.provider] = error.localizedDescription
                recomputeReadiness()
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

        inlineRunID &+= 1
        let myRunID = inlineRunID
        inlineIsRunning = true
        inlineTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                if self.inlineRunID == myRunID {
                    self.inlineIsRunning = false
                }
            }
            do {
                let (bytes, response) = try await URLSession.shared.bytes(for: request)
                guard !Task.isCancelled && self.inlineRunID == myRunID else { return }
                if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                    var rawData = Data()
                    for try await b in bytes {
                        if Task.isCancelled || self.inlineRunID != myRunID { return }
                        rawData.append(b)
                        if rawData.count > 16_384 { break }
                    }
                    guard !Task.isCancelled && self.inlineRunID == myRunID else { return }
                    self.inlineError = AIAssistantEngine.extractErrorMessage(from: rawData, statusCode: http.statusCode)
                    return
                }
                var accumulated = ""
                var fallbackLines: [String] = []
                for try await line in bytes.lines {
                    if Task.isCancelled || self.inlineRunID != myRunID { break }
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
                guard !Task.isCancelled && self.inlineRunID == myRunID else { return }
                if accumulated.isEmpty && !fallbackLines.isEmpty,
                   let data = fallbackLines.joined(separator: "\n").data(using: .utf8),
                   let full = try? AIAssistantEngine.parseChatCompletionResponse(from: data) {
                    accumulated = full
                    self.inlineOutput = full
                }
                let finalInline = self.inlineOutput.trimmingCharacters(in: .whitespacesAndNewlines)
                if finalInline.isEmpty {
                    self.inlineError = OmniL10n.loc("AI 未返回有效文本", lang: lang)
                } else {
                    self.recordOneShotToHistory(action: .ask, prompt: clean, output: finalInline)
                }
            } catch {
                guard !Task.isCancelled && self.inlineRunID == myRunID else { return }
                self.inlineError = error.localizedDescription
            }
        }
    }

    func cancelInlinePaletteQuery() {
        inlineRunID &+= 1
        inlineTask?.cancel()
        inlineTask = nil
        inlineIsRunning = false
    }

    // MARK: - Non-Destructive Quick Action HUD Streaming

    func runQuickHUDAction(
        action: AIQuickActionKind,
        prompt: String,
        cgImage: CGImage? = nil,
        lang: AppLanguage
    ) {
        commitAPIKeyNow()
        quickHUDRunID &+= 1
        let myRunID = quickHUDRunID
        quickHUDTask?.cancel()

        let clean = prompt.trimmingCharacters(in: .whitespacesAndNewlines)
        quickHUDAction = action
        quickHUDPrompt = clean
        quickHUDOutput = ""
        quickHUDReasoning = ""
        quickHUDError = nil

        var encodedImage: String?
        if let cgImage {
            let maxEdge: CGFloat = 1280
            let w = CGFloat(cgImage.width)
            let h = CGFloat(cgImage.height)
            let scale = min(1.0, maxEdge / max(1, max(w, h)))
            let targetW = max(1, Int((w * scale).rounded()))
            let targetH = max(1, Int((h * scale).rounded()))
            let rep = NSBitmapImageRep(cgImage: cgImage)
            let resized = NSImage(size: NSSize(width: targetW, height: targetH))
            resized.lockFocus()
            rep.draw(in: NSRect(x: 0, y: 0, width: targetW, height: targetH))
            resized.unlockFocus()
            if let tiff = resized.tiffRepresentation,
               let outRep = NSBitmapImageRep(data: tiff),
               let jpeg = outRep.representation(using: .jpeg, properties: [.compressionFactor: 0.82]) {
                encodedImage = jpeg.base64EncodedString()
                quickHUDImagePreview = resized
            } else {
                quickHUDImagePreview = NSImage(cgImage: cgImage, size: NSSize(width: w, height: h))
            }
        } else {
            quickHUDImagePreview = nil
        }
        quickHUDImageBase64 = encodedImage

        let request: URLRequest
        do {
            let effectivePrompt = clean.isEmpty && encodedImage != nil ? OmniL10n.loc("请分析图片内容", lang: lang) : clean
            let userMsg = AIConversationMessage(
                role: "user",
                content: effectivePrompt,
                hasImageAttachment: encodedImage != nil
            )
            request = try AIAssistantEngine.buildMultiTurnChatRequest(
                config: config,
                action: action,
                messages: [userMsg],
                imageBase64JPEG: encodedImage,
                lang: lang,
                stream: true
            )
        } catch {
            quickHUDError = error.localizedDescription
            return
        }

        quickHUDIsRunning = true
        quickHUDTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                if self.quickHUDRunID == myRunID {
                    self.quickHUDIsRunning = false
                }
            }
            do {
                let (bytes, response) = try await URLSession.shared.bytes(for: request)
                guard !Task.isCancelled && self.quickHUDRunID == myRunID else { return }
                if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                    var rawData = Data()
                    for try await b in bytes {
                        if Task.isCancelled || self.quickHUDRunID != myRunID { return }
                        rawData.append(b)
                        if rawData.count > 16_384 { break }
                    }
                    guard !Task.isCancelled && self.quickHUDRunID == myRunID else { return }
                    self.quickHUDError = AIAssistantEngine.extractErrorMessage(from: rawData, statusCode: http.statusCode)
                    return
                }
                var accumulated = ""
                var accumulatedReasoning = ""
                var fallbackLines: [String] = []
                for try await line in bytes.lines {
                    if Task.isCancelled || self.quickHUDRunID != myRunID { break }
                    let chunk = AIAssistantEngine.parseSSEChunk(fromLine: line)
                    if let r = chunk.reasoning {
                        accumulatedReasoning += r
                        self.quickHUDReasoning = accumulatedReasoning
                    }
                    if let delta = chunk.content {
                        accumulated += delta
                        self.quickHUDOutput = accumulated
                    } else if chunk.finished {
                        break
                    } else if !line.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !line.hasPrefix("data:") {
                        fallbackLines.append(line)
                    }
                }
                guard !Task.isCancelled && self.quickHUDRunID == myRunID else { return }
                if accumulated.isEmpty && !fallbackLines.isEmpty,
                   let data = fallbackLines.joined(separator: "\n").data(using: .utf8),
                   let full = try? AIAssistantEngine.parseChatCompletionResponse(from: data) {
                    accumulated = full
                    self.quickHUDOutput = full
                }
                let finalOut = self.quickHUDOutput.trimmingCharacters(in: .whitespacesAndNewlines)
                if finalOut.isEmpty {
                    self.quickHUDError = OmniL10n.loc("AI 未返回有效文本", lang: lang)
                } else {
                    self.recordOneShotToHistory(
                        action: action,
                        prompt: clean.isEmpty ? OmniL10n.loc("截图识图", lang: lang) : clean,
                        output: finalOut,
                        reasoning: self.quickHUDReasoning.isEmpty ? nil : self.quickHUDReasoning
                    )
                }
            } catch {
                guard !Task.isCancelled && self.quickHUDRunID == myRunID else { return }
                self.quickHUDError = error.localizedDescription
            }
        }
    }

    func cancelQuickHUDRun() {
        quickHUDRunID &+= 1
        quickHUDTask?.cancel()
        quickHUDTask = nil
        quickHUDIsRunning = false
    }

    func promoteQuickHUDToMainThread() {
        let prompt = quickHUDPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let answer = quickHUDOutput.trimmingCharacters(in: .whitespacesAndNewlines)
        let reasoning = quickHUDReasoning.trimmingCharacters(in: .whitespacesAndNewlines)
        let action = quickHUDAction
        let thumbB64 = quickHUDImageBase64.flatMap { Self.makeCompactThumbnailBase64(fromJPEG: $0) }
        cancelQuickHUDRun()
        cancelCurrentRun()
        archiveCurrentConversationIfNeeded()
        selectedAction = action
        errorMessage = quickHUDError
        activeHistoryRecordID = nil
        if !prompt.isEmpty || !answer.isEmpty {
            var msgs = [
                AIConversationMessage(
                    role: "user",
                    content: prompt.isEmpty ? OmniL10n.loc("请分析图片内容") : prompt,
                    hasImageAttachment: quickHUDImageBase64 != nil,
                    imageThumbnailBase64: thumbB64
                )
            ]
            if !answer.isEmpty {
                msgs.append(AIConversationMessage(
                    role: "assistant",
                    content: answer,
                    reasoning: reasoning.isEmpty ? nil : reasoning
                ))
                saveOrUpdateHistory(action: action, firstInput: prompt, latestOutput: answer)
            }
            activeMessages = msgs
            currentOutput = answer
            currentReasoning = reasoning
            draftInput = ""
            lastTurnImageBase64 = quickHUDImageBase64
            lastTurnImagePreview = quickHUDImagePreview
        }
    }

    func recordOneShotToHistory(action: AIQuickActionKind, prompt: String, output: String, reasoning: String? = nil) {
        let cleanOut = output.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanOut.isEmpty else { return }
        let recID = UUID()
        let msgs = [
            AIConversationMessage(role: "user", content: prompt),
            AIConversationMessage(role: "assistant", content: cleanOut, reasoning: reasoning)
        ]
        let rec = AISessionRecord(
            id: recID,
            createdAt: Date(),
            action: action,
            input: prompt,
            output: cleanOut,
            model: config.model,
            providerName: config.provider.title,
            messages: msgs
        )
        history.insert(rec, at: 0)
        if history.count > 50 {
            history = Array(history.prefix(50))
        }
        persistHistory()
    }

    func promoteInlineToMainThread() {
        let prompt = inlinePrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        let answer = inlineOutput.trimmingCharacters(in: .whitespacesAndNewlines)
        cancelInlinePaletteQuery()
        archiveCurrentConversationIfNeeded()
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

    private func updateMessageContent(id: UUID, content: String, reasoning: String? = nil) {
        if let idx = activeMessages.firstIndex(where: { $0.id == id }) {
            let old = activeMessages[idx]
            activeMessages[idx] = AIConversationMessage(
                id: old.id,
                role: old.role,
                content: content,
                reasoning: reasoning ?? old.reasoning,
                hasImageAttachment: old.hasImageAttachment,
                imageThumbnailBase64: old.imageThumbnailBase64,
                createdAt: old.createdAt
            )
        }
    }

    private static func makeCompactThumbnailBase64(fromJPEG base64: String) -> String? {
        guard let data = Data(base64Encoded: base64),
              let img = NSImage(data: data) else { return nil }
        let maxSide: CGFloat = 240
        let scale = min(1.0, maxSide / max(1, max(img.size.width, img.size.height)))
        let w = max(1, (img.size.width * scale).rounded())
        let h = max(1, (img.size.height * scale).rounded())
        let small = NSImage(size: NSSize(width: w, height: h))
        small.lockFocus()
        img.draw(in: NSRect(x: 0, y: 0, width: w, height: h))
        small.unlockFocus()
        guard let tiff = small.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let jpeg = rep.representation(using: .jpeg, properties: [.compressionFactor: 0.65]) else {
            return nil
        }
        return jpeg.base64EncodedString()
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
