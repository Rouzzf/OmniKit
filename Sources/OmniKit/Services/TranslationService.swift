import AppKit
import AVFoundation
import ApplicationServices
import Carbon.HIToolbox
import Foundation
import NaturalLanguage
import Observation
import OmniKitCore
@preconcurrency import ScreenCaptureKit
@preconcurrency import Vision

private final class TranslationMonitorBag {
    var mouseDownMonitor: Any?
    var mouseUpMonitor: Any?
    var mouseMovedMonitor: Any?
    var flagsChangedMonitor: Any?
    var localMouseMovedMonitor: Any?
    var localFlagsChangedMonitor: Any?
    var hoverTimer: Timer?

    deinit {
        if let mouseDownMonitor { NSEvent.removeMonitor(mouseDownMonitor) }
        if let mouseUpMonitor { NSEvent.removeMonitor(mouseUpMonitor) }
        if let mouseMovedMonitor { NSEvent.removeMonitor(mouseMovedMonitor) }
        if let flagsChangedMonitor { NSEvent.removeMonitor(flagsChangedMonitor) }
        if let localMouseMovedMonitor { NSEvent.removeMonitor(localMouseMovedMonitor) }
        if let localFlagsChangedMonitor { NSEvent.removeMonitor(localFlagsChangedMonitor) }
        hoverTimer?.invalidate()
    }
}

@Observable
@MainActor
final class TranslationService {
    @ObservationIgnored private let synthesizer = AVSpeechSynthesizer()
    @ObservationIgnored private let monitorBag = TranslationMonitorBag()
    @ObservationIgnored private var isPerformingInPlaceTranslation = false
    private let historyURL: URL
    private let vocabularyStore: TranslationVocabularyStore
    private let glossaryStore: TranslationGlossaryStore

    var sourceLanguage: TranslationLanguage {
        didSet { UserDefaults.standard.set(sourceLanguage.rawValue, forKey: Keys.sourceLang) }
    }
    var targetLanguage: TranslationLanguage {
        didSet { UserDefaults.standard.set(targetLanguage.rawValue, forKey: Keys.targetLang) }
    }
    var backendMode: TranslationBackendMode {
        didSet { UserDefaults.standard.set(backendMode.rawValue, forKey: Keys.backendMode) }
    }
    var fallbackToFreeOnAIError: Bool {
        didSet { UserDefaults.standard.set(fallbackToFreeOnAIError, forKey: Keys.fallbackToFree) }
    }
    var customAPI: CustomTranslateAPIConfig {
        didSet {
            if customAPI.apiKey != oldValue.apiKey {
                OmniKeychainStore.save(secret: customAPI.apiKey, forAccount: Keys.customAPIKeychain)
            }
            var sanitized = customAPI
            sanitized.apiKey = ""
            if let data = try? JSONEncoder().encode(sanitized) {
                UserDefaults.standard.set(data, forKey: Keys.customAPI)
            }
        }
    }
    @ObservationIgnored var unifiedAIConfigProvider: (() -> AIAssistantConfig?)?

    /// One-time hint the first time hover translation actually fires, so the
    /// default-on feature never feels unexplained. Shown at most once ever.
    private func showHoverHintIfNeeded() {
        let key = "omnikit.translator.hoverHintShown"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        ToastHUDController.shared.show(
            message: OmniL10n.loc("悬停翻译：按住 ⌥ 停留在文字上即可翻译，可在翻译页关闭"),
            symbol: "character.book.closed",
            accent: .indigo
        )
    }

    /// Whether translations currently leave the machine: the free web engines are
    /// remote by definition; a unified-AI endpoint counts as local only when it
    /// points at a local/LAN host (Ollama / LM Studio), per AIAssistantConfig.
    var activeEngineIsRemote: Bool {
        if backendMode == .unifiedOmniAI,
           let cfg = unifiedAIConfigProvider?(),
           CustomTranslateAPIConfig(baseURL: cfg.baseURL, apiKey: cfg.apiKey, model: cfg.model).isConfigured {
            return !cfg.isLocalEndpoint
        }
        return true
    }
    var enableSelectionBadge: Bool {
        didSet {
            UserDefaults.standard.set(enableSelectionBadge, forKey: Keys.selectionBadge)
            syncPassiveMonitors()
        }
    }
    var enableHoverTranslate: Bool {
        didSet {
            UserDefaults.standard.set(enableHoverTranslate, forKey: Keys.hoverTranslate)
            syncPassiveMonitors()
        }
    }
    var enableVisualOCRHover: Bool {
        didSet {
            UserDefaults.standard.set(enableVisualOCRHover, forKey: Keys.visualOCRHover)
        }
    }
    var excludedSelectionBundleIDs: Set<String> {
        didSet {
            UserDefaults.standard.set(Array(excludedSelectionBundleIDs).sorted(), forKey: Keys.excludedSelectionBundles)
        }
    }

    enum FocusDNDSource: Hashable {
        case focusMode
        case focusTimer
    }

    private(set) var isModuleEnabled: Bool = true
    private var activeFocusDNDSources: Set<FocusDNDSource> = []
    var isFocusDNDActive: Bool { !activeFocusDNDSources.isEmpty }

    func setFocusDND(_ active: Bool, source: FocusDNDSource) {
        if active {
            activeFocusDNDSources.insert(source)
        } else {
            activeFocusDNDSources.remove(source)
        }
        syncPassiveMonitors()
    }
    private(set) var isTranslating: Bool = false
    private(set) var latestResult: TranslationResult?
    private(set) var history: [TranslationResult] = []
    private(set) var vocabulary: [VocabularyEntry] = []
    private(set) var glossary: [GlossaryEntry] = []

    var onSelectionBadgeReady: ((NSPoint, String) -> Void)?
    /// Fired when a drag-selection ends but no text could be read because Accessibility is not granted.
    var onSelectionBadgeFailed: (() -> Void)?
    var onHoverTextReady: ((NSPoint, String, String) -> Void)?

    private var dragStartPoint: NSPoint?
    private var lastHoverWord: String = ""
    private var isResolvingHover: Bool = false
    private var isCapturingSelection: Bool = false
    private var activeTranslationCount: Int = 0
    @ObservationIgnored private var translationSequence: Int = 0

    private enum Keys {
        static let sourceLang = "omnikit.translator.source"
        static let targetLang = "omnikit.translator.target"
        static let backendMode = "omnikit.translator.backendMode"
        static let fallbackToFree = "omnikit.translator.fallbackToFree"
        static let customAPI = "omnikit.translator.customAPI"
        static let customAPIKeychain = "omnikit.translator.apiKey"
        static let selectionBadge = "omnikit.translator.selectionBadge"
        static let hoverTranslate = "omnikit.translator.hoverTranslate"
        static let visualOCRHover = "omnikit.translator.visualOCRHover"
        static let excludedSelectionBundles = "omnikit.translator.excludedSelectionBundles"
    }

    static let defaultExcludedSelectionBundleIDs: Set<String> = [
        "com.apple.Terminal",
        "com.googlecode.iterm2",
        "dev.warp.Warp-Stable",
        "com.mitchellh.ghostty"
    ]

    init(storageDirectory: URL) {
        self.historyURL = storageDirectory.appendingPathComponent("translations.json")
        self.vocabularyStore = TranslationVocabularyStore(storageDirectory: storageDirectory)
        self.glossaryStore = TranslationGlossaryStore(storageDirectory: storageDirectory)
        let defaults = UserDefaults.standard

        self.sourceLanguage = defaults.string(forKey: Keys.sourceLang)
            .flatMap(TranslationLanguage.init(rawValue:)) ?? .auto
        self.targetLanguage = defaults.string(forKey: Keys.targetLang)
            .flatMap(TranslationLanguage.init(rawValue:)) ?? .zhHans
        self.fallbackToFreeOnAIError = defaults.object(forKey: Keys.fallbackToFree) as? Bool ?? false

        var loadedCustom = CustomTranslateAPIConfig()
        if let data = defaults.data(forKey: Keys.customAPI),
           let decoded = try? JSONDecoder().decode(CustomTranslateAPIConfig.self, from: data) {
            loadedCustom = decoded
        }
        let keychainAPIKey = OmniKeychainStore.load(forAccount: Keys.customAPIKeychain) ?? ""
        let legacyKey = loadedCustom.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !legacyKey.isEmpty {
            OmniKeychainStore.save(secret: legacyKey, forAccount: Keys.customAPIKeychain)
            loadedCustom.apiKey = legacyKey
            var scrubbed = loadedCustom
            scrubbed.apiKey = ""
            if let cleaned = try? JSONEncoder().encode(scrubbed) {
                defaults.set(cleaned, forKey: Keys.customAPI)
            }
        } else if !keychainAPIKey.isEmpty {
            loadedCustom.apiKey = keychainAPIKey
        }
        self.customAPI = loadedCustom
        if let rawBackend = defaults.string(forKey: Keys.backendMode),
           let parsedMode = TranslationBackendMode(rawValue: rawBackend) {
            self.backendMode = parsedMode
        } else {
            self.backendMode = loadedCustom.isConfigured ? .unifiedOmniAI : .freeEngines
        }

        self.enableSelectionBadge = defaults.object(forKey: Keys.selectionBadge) as? Bool ?? false
        self.enableHoverTranslate = defaults.object(forKey: Keys.hoverTranslate) as? Bool ?? false
        self.enableVisualOCRHover = defaults.object(forKey: Keys.visualOCRHover) as? Bool ?? true
        if let savedExcluded = defaults.stringArray(forKey: Keys.excludedSelectionBundles) {
            self.excludedSelectionBundleIDs = Set(savedExcluded)
        } else {
            self.excludedSelectionBundleIDs = Self.defaultExcludedSelectionBundleIDs
        }

        loadHistory()
        self.vocabulary = vocabularyStore.entries
        self.glossary = glossaryStore.entries
    }

    @discardableResult
    func addGlossaryTerm(sourceTerm: String, targetTerm: String, caseSensitive: Bool = false, note: String? = nil) -> GlossaryEntry? {
        let added = glossaryStore.addOrUpdate(sourceTerm: sourceTerm, targetTerm: targetTerm, caseSensitive: caseSensitive, note: note)
        glossary = glossaryStore.entries
        return added
    }

    func removeGlossaryTerm(id: UUID) {
        glossaryStore.remove(id: id)
        glossary = glossaryStore.entries
    }

    func isInVocabulary(_ result: TranslationResult) -> Bool {
        // Read @Observable `vocabulary` so views like TranslationHUDView track updates reactively
        let cleanKey = result.sourceText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !cleanKey.isEmpty else { return false }
        return vocabulary.contains {
            $0.sourceText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == cleanKey
                && $0.targetLanguage.caseInsensitiveCompare(result.targetLanguage) == .orderedSame
        }
    }

    @discardableResult
    func toggleVocabulary(_ result: TranslationResult) -> Bool {
        let added = vocabularyStore.toggle(
            sourceText: result.sourceText,
            translatedText: result.translatedText,
            phonetic: result.phonetic,
            sourceLanguage: result.sourceLanguage,
            targetLanguage: result.targetLanguage
        )
        vocabulary = vocabularyStore.entries
        return added
    }

    func removeVocabulary(id: UUID) {
        vocabularyStore.remove(id: id)
        vocabulary = vocabularyStore.entries
    }

    func exportVocabularyCSV() -> String {
        vocabularyStore.exportCSV()
    }

    func setModuleEnabled(_ enabled: Bool) {
        isModuleEnabled = enabled
        syncPassiveMonitors()
    }

    func resetLastHoverWord() {
        lastHoverWord = ""
    }

    func translate(
        _ text: String,
        source: TranslationLanguage? = nil,
        target: TranslationLanguage? = nil,
        recordHistory: Bool = true
    ) async -> TranslationResult {
        activeTranslationCount += 1
        isTranslating = true
        defer {
            activeTranslationCount = max(0, activeTranslationCount - 1)
            isTranslating = activeTranslationCount > 0
        }

        translationSequence &+= 1
        let mySeq = translationSequence

        var activeCustomAPI: CustomTranslateAPIConfig? = nil
        if backendMode == .unifiedOmniAI {
            if let aiCfg = unifiedAIConfigProvider?() {
                let candidate = CustomTranslateAPIConfig(
                    baseURL: aiCfg.baseURL,
                    apiKey: aiCfg.apiKey,
                    model: aiCfg.model
                )
                if candidate.isConfigured {
                    activeCustomAPI = candidate
                }
            }
            if activeCustomAPI == nil && !fallbackToFreeOnAIError {
                let cleanedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
                let errResult = TranslationResult(
                    sourceText: cleanedText,
                    translatedText: "",
                    dictionaryDefinitions: TranslationEngine.lookupSystemDictionary(cleanedText),
                    engineName: OmniL10n.loc("AI 引擎"),
                    sourceLanguage: (source ?? sourceLanguage).googleCode,
                    targetLanguage: (target ?? targetLanguage).googleCode,
                    latencyMs: 0,
                    errorMessage: OmniL10n.loc("尚未检测到可用本机 Ollama 或云端 API Key")
                )
                if mySeq == translationSequence {
                    latestResult = errResult
                }
                return errResult
            }
        }

        let glossaryPrompt = glossaryStore.promptInstruction(for: text)
        var result: TranslationResult
        if activeCustomAPI != nil {
            result = await TranslationEngine.translate(
                text: text,
                source: source ?? sourceLanguage,
                target: target ?? targetLanguage,
                customAPI: activeCustomAPI,
                glossaryPrompt: glossaryPrompt
            )
            if let err = result.errorMessage, !err.isEmpty, fallbackToFreeOnAIError {
                result = await translateWithProtectedGlossary(
                    text: text,
                    source: source ?? sourceLanguage,
                    target: target ?? targetLanguage
                )
            }
        } else {
            result = await translateWithProtectedGlossary(
                text: text,
                source: source ?? sourceLanguage,
                target: target ?? targetLanguage
            )
        }
        if mySeq == translationSequence {
            latestResult = result
        }

        if recordHistory && result.errorMessage == nil && !result.translatedText.isEmpty {
            history.removeAll { $0.sourceText == result.sourceText && $0.targetLanguage == result.targetLanguage }
            history.insert(result, at: 0)
            if history.count > 100 {
                history.removeLast(history.count - 100)
            }
            saveHistory()
        }
        return result
    }

    private func translateWithProtectedGlossary(
        text: String,
        source: TranslationLanguage,
        target: TranslationLanguage
    ) async -> TranslationResult {
        let protected = glossaryStore.protectTerms(in: text)
        var raw = await TranslationEngine.translate(
            text: protected.maskedText,
            source: source,
            target: target,
            customAPI: nil
        )
        if !protected.replacements.isEmpty {
            let restored = raw.translatedText.isEmpty
                ? raw.translatedText
                : glossaryStore.restoreTerms(in: raw.translatedText, replacements: protected.replacements)
            raw = TranslationResult(
                id: raw.id,
                sourceText: text.trimmingCharacters(in: .whitespacesAndNewlines),
                translatedText: restored,
                phonetic: raw.phonetic,
                dictionaryDefinitions: raw.dictionaryDefinitions,
                engineName: raw.engineName,
                sourceLanguage: raw.sourceLanguage,
                targetLanguage: raw.targetLanguage,
                latencyMs: raw.latencyMs,
                createdAt: raw.createdAt,
                errorMessage: raw.errorMessage
            )
        }
        return raw
    }

    func speak(_ text: String, languageCode: String? = nil) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
        let utterance = AVSpeechUtterance(string: trimmed)
        let resolvedCode: String
        if let languageCode, !languageCode.isEmpty {
            resolvedCode = languageCode
        } else {
            resolvedCode = Self.inferVoiceLanguage(for: trimmed)
        }
        utterance.voice = AVSpeechSynthesisVoice(language: resolvedCode)
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate
        synthesizer.speak(utterance)
    }

    private static func inferVoiceLanguage(for text: String) -> String {
        for scalar in text.unicodeScalars {
            let v = scalar.value
            if (0x3040...0x30FF).contains(v) { return "ja-JP" }
            if (0xAC00...0xD7AF).contains(v) { return "ko-KR" }
        }
        if TranslationEngine.containsCJK(text) {
            return "zh-CN"
        }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        switch recognizer.dominantLanguage {
        case .japanese: return "ja-JP"
        case .korean: return "ko-KR"
        case .simplifiedChinese, .traditionalChinese: return "zh-CN"
        case .french: return "fr-FR"
        case .german: return "de-DE"
        default: return "en-US"
        }
    }

    func clearHistory() {
        history.removeAll()
        saveHistory()
    }

    /// Grabs currently highlighted text from frontmost/target app via AX first, then lossless Cmd+C pasteboard fallback.
    func captureSelectedText(
        targetApp: NSRunningApplication? = nil,
        clipboardMonitor: ClipboardMonitorService? = nil
    ) async -> String? {
        guard !isCapturingSelection else { return nil }
        isCapturingSelection = true
        defer { isCapturingSelection = false }

        let targetPID = targetApp?.isTerminated == false ? targetApp?.processIdentifier : nil
        if let axText = await readAXSelectedTextAsync(targetPID: targetPID), !axText.isEmpty {
            return axText
        }

        guard AXIsProcessTrusted() else {
            return nil
        }

        // Prevent ClipboardMonitorService from recording this transient Cmd+C grab
        clipboardMonitor?.isSuppressed = true
        defer {
            clipboardMonitor?.syncChangeCount()
            clipboardMonitor?.isSuppressed = false
        }

        // If OmniKit temporarily owns focus (e.g. from menu/popover trigger), reactivate the target external app first
        if NSWorkspace.shared.frontmostApplication?.bundleIdentifier == Bundle.main.bundleIdentifier,
           let targetApp, !targetApp.isTerminated {
            targetApp.activate(options: [])
            try? await Task.sleep(for: .milliseconds(75))
            if let axRetry = await readAXSelectedTextAsync(targetPID: targetApp.processIdentifier), !axRetry.isEmpty {
                return axRetry
            }
        }

        let pasteboard = NSPasteboard.general
        let hadExistingItems = !(pasteboard.pasteboardItems ?? []).isEmpty
        let savedItems = snapshotPasteboardItems(pasteboard)
        let priorChangeCount = pasteboard.changeCount

        synthesizeCmdC()

        var didChange = false
        for _ in 0..<22 {
            try? await Task.sleep(for: .milliseconds(20))
            if pasteboard.changeCount != priorChangeCount {
                didChange = true
                break
            }
        }

        guard didChange else {
            return nil
        }

        let captured = pasteboard.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines)
        if !savedItems.isEmpty || !hadExistingItems {
            restorePasteboardItems(savedItems, to: pasteboard)
        }

        guard let captured, !captured.isEmpty else {
            return nil
        }
        return captured
    }

    private func snapshotPasteboardItems(_ pasteboard: NSPasteboard) -> [[NSPasteboard.PasteboardType: Data]] {
        guard let items = pasteboard.pasteboardItems else { return [] }
        return items.compactMap { item in
            var dict: [NSPasteboard.PasteboardType: Data] = [:]
            for type in item.types {
                if let data = item.data(forType: type) {
                    dict[type] = data
                }
            }
            return dict.isEmpty ? nil : dict
        }
    }

    private func restorePasteboardItems(_ snapshot: [[NSPasteboard.PasteboardType: Data]], to pasteboard: NSPasteboard) {
        pasteboard.clearContents()
        guard !snapshot.isEmpty else { return }
        let restored: [NSPasteboardItem] = snapshot.map { dict in
            let item = NSPasteboardItem()
            for (type, data) in dict {
                item.setData(data, forType: type)
            }
            return item
        }
        pasteboard.writeObjects(restored)
    }

    private func readAXSelectedTextAsync(targetPID: pid_t?) async -> String? {
        let front = NSWorkspace.shared.frontmostApplication
        let frontPID: pid_t? = (front?.bundleIdentifier != Bundle.main.bundleIdentifier) ? front?.processIdentifier : nil
        return await Task.detached(priority: .userInitiated) {
            Self.readAXSelectedTextOffMain(frontPID: frontPID, targetPID: targetPID)
        }.value
    }

    private func readHoverWordAsync(at screenLocation: NSPoint) async -> String? {
        let primaryMaxY = NSScreen.screens.first?.frame.maxY
        let front = NSWorkspace.shared.frontmostApplication
        let frontPID: pid_t? = (front?.bundleIdentifier != Bundle.main.bundleIdentifier) ? front?.processIdentifier : nil
        return await Task.detached(priority: .userInitiated) {
            Self.readHoverWordOffMain(at: screenLocation, primaryMaxY: primaryMaxY, frontmostPID: frontPID)
        }.value
    }

    nonisolated private static func readAXSelectedTextOffMain(frontPID: pid_t?, targetPID: pid_t?) -> String? {
        guard AXIsProcessTrusted() else { return nil }

        var candidatePIDs: [pid_t] = []
        if let frontPID { candidatePIDs.append(frontPID) }
        if let targetPID, !candidatePIDs.contains(targetPID) { candidatePIDs.append(targetPID) }

        for pid in candidatePIDs {
            let appEl = AXUIElementCreateApplication(pid)
            AXUIElementSetAttributeValue(appEl, "AXManualAccessibility" as CFString, kCFBooleanTrue)
            var focusedObj: CFTypeRef?
            if AXUIElementCopyAttributeValue(appEl, kAXFocusedUIElementAttribute as CFString, &focusedObj) == .success,
               let focusedObj,
               CFGetTypeID(focusedObj) == AXUIElementGetTypeID() {
                let focusedElement = unsafeDowncast(focusedObj, to: AXUIElement.self)
                var selectedObj: CFTypeRef?
                if AXUIElementCopyAttributeValue(focusedElement, kAXSelectedTextAttribute as CFString, &selectedObj) == .success,
                   let str = selectedObj as? String {
                    let clean = str.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !clean.isEmpty { return clean }
                }
            }
        }

        let systemWide = AXUIElementCreateSystemWide()
        var focusedObj: CFTypeRef?
        guard AXUIElementCopyAttributeValue(systemWide, kAXFocusedUIElementAttribute as CFString, &focusedObj) == .success,
              let focusedObj,
              CFGetTypeID(focusedObj) == AXUIElementGetTypeID() else {
            return nil
        }
        let focusedElement = unsafeDowncast(focusedObj, to: AXUIElement.self)
        var selectedObj: CFTypeRef?
        guard AXUIElementCopyAttributeValue(focusedElement, kAXSelectedTextAttribute as CFString, &selectedObj) == .success,
              let str = selectedObj as? String else {
            return nil
        }
        let clean = str.trimmingCharacters(in: .whitespacesAndNewlines)
        return clean.isEmpty ? nil : clean
    }

    nonisolated private static func enableAXTreeAccessibility(for pid: pid_t) {
        guard pid > 0 else { return }
        let appEl = AXUIElementCreateApplication(pid)
        AXUIElementSetAttributeValue(appEl, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
        AXUIElementSetAttributeValue(appEl, "AXManualAccessibility" as CFString, kCFBooleanTrue)
    }

    nonisolated private static let textInputRoles: Set<String> = [
        "AXTextField",
        "AXTextArea",
        "AXComboBox",
        "AXSearchField",
        "AXWebArea"
    ]

    nonisolated private static let textSelectionCapableRoles: Set<String> = [
        "AXTextField",
        "AXTextArea",
        "AXComboBox",
        "AXSearchField",
        "AXWebArea",
        "AXStaticText"
    ]

    nonisolated private static func focusedElementAcceptsTextInputOffMain(frontPID: pid_t?, targetPID: pid_t?) -> Bool {
        guard AXIsProcessTrusted() else { return false }
        var candidateElements: [AXUIElement] = []
        var pids: [pid_t] = []
        if let frontPID { pids.append(frontPID) }
        if let targetPID, !pids.contains(targetPID) { pids.append(targetPID) }
        for pid in pids {
            let appEl = AXUIElementCreateApplication(pid)
            var focusedObj: CFTypeRef?
            if AXUIElementCopyAttributeValue(appEl, kAXFocusedUIElementAttribute as CFString, &focusedObj) == .success,
               let focusedObj,
               CFGetTypeID(focusedObj) == AXUIElementGetTypeID() {
                candidateElements.append(unsafeDowncast(focusedObj, to: AXUIElement.self))
            }
        }
        let systemWide = AXUIElementCreateSystemWide()
        var sysObj: CFTypeRef?
        if AXUIElementCopyAttributeValue(systemWide, kAXFocusedUIElementAttribute as CFString, &sysObj) == .success,
           let sysObj,
           CFGetTypeID(sysObj) == AXUIElementGetTypeID() {
            candidateElements.append(unsafeDowncast(sysObj, to: AXUIElement.self))
        }

        for el in candidateElements {
            if let role = readAXRole(of: el), textInputRoles.contains(role) {
                return true
            }
            var settable: DarwinBoolean = false
            if AXUIElementIsAttributeSettable(el, kAXValueAttribute as CFString, &settable) == .success, settable.boolValue {
                return true
            }
        }
        return false
    }

    nonisolated private static func focusedAXSelectionForPillOffMain(frontPID: pid_t?, requireTextRole: Bool) -> String? {
        guard AXIsProcessTrusted() else { return nil }
        var candidates: [AXUIElement] = []
        if let frontPID {
            let appEl = AXUIElementCreateApplication(frontPID)
            AXUIElementSetAttributeValue(appEl, "AXManualAccessibility" as CFString, kCFBooleanTrue)
            var focusedObj: CFTypeRef?
            if AXUIElementCopyAttributeValue(appEl, kAXFocusedUIElementAttribute as CFString, &focusedObj) == .success,
               let focusedObj,
               CFGetTypeID(focusedObj) == AXUIElementGetTypeID() {
                candidates.append(unsafeDowncast(focusedObj, to: AXUIElement.self))
            }
        }
        let systemWide = AXUIElementCreateSystemWide()
        var sysObj: CFTypeRef?
        if AXUIElementCopyAttributeValue(systemWide, kAXFocusedUIElementAttribute as CFString, &sysObj) == .success,
           let sysObj,
           CFGetTypeID(sysObj) == AXUIElementGetTypeID() {
            candidates.append(unsafeDowncast(sysObj, to: AXUIElement.self))
        }

        for el in candidates {
            if requireTextRole {
                let role = readAXRole(of: el)
                if let role, !textSelectionCapableRoles.contains(role) {
                    continue
                }
            }
            var selectedObj: CFTypeRef?
            if AXUIElementCopyAttributeValue(el, kAXSelectedTextAttribute as CFString, &selectedObj) == .success,
               let str = selectedObj as? String {
                let clean = str.trimmingCharacters(in: .whitespacesAndNewlines)
                if !clean.isEmpty { return clean }
            }
        }
        return nil
    }

    nonisolated private static func readAXRole(of element: AXUIElement) -> String? {
        var roleObj: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &roleObj) == .success else {
            return nil
        }
        return roleObj as? String
    }

    nonisolated private static func readHoverWordOffMain(
        at screenLocation: NSPoint,
        primaryMaxY: CGFloat?,
        frontmostPID: pid_t?
    ) -> String? {
        guard AXIsProcessTrusted(), let primaryMaxY else { return nil }
        let axY = primaryMaxY - screenLocation.y

        if let frontmostPID {
            enableAXTreeAccessibility(for: frontmostPID)
        }

        let systemWide = AXUIElementCreateSystemWide()
        var hitElement: AXUIElement?
        guard AXUIElementCopyElementAtPosition(systemWide, Float(screenLocation.x), Float(axY), &hitElement) == .success,
              var element = hitElement else {
            return nil
        }

        var pid: pid_t = 0
        if AXUIElementGetPid(element, &pid) == .success, pid > 0 {
            let role = readAXRole(of: element)
            let containerRoles: Set<String> = [
                kAXWindowRole, "AXWebArea", kAXGroupRole, kAXScrollAreaRole, kAXSplitGroupRole, kAXApplicationRole
            ]
            if pid != frontmostPID || (role.map { containerRoles.contains($0) } ?? false) {
                enableAXTreeAccessibility(for: pid)
                var rehit: AXUIElement?
                if AXUIElementCopyElementAtPosition(systemWide, Float(screenLocation.x), Float(axY), &rehit) == .success,
                   let better = rehit {
                    element = better
                }
            }
        }

        if let cursorToken = extractWordAtPoint(screenPoint: CGPoint(x: screenLocation.x, y: axY), element: element) {
            return cursorToken
        }

        // Only allow title/description fallback on discrete controls; never dump window titles or whole lines
        // on text/web containers so Visual OCR fallback can inspect the exact hovered word cleanly.
        let discreteControlRoles: Set<String> = [
            kAXButtonRole, kAXMenuItemRole, "AXTab", kAXCheckBoxRole, kAXRadioButtonRole, kAXPopUpButtonRole
        ]
        if let role = readAXRole(of: element), discreteControlRoles.contains(role) {
            for attr in [kAXTitleAttribute, kAXDescriptionAttribute] {
                var val: CFTypeRef?
                if AXUIElementCopyAttributeValue(element, attr as CFString, &val) == .success,
                   let text = val as? String {
                    let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !clean.isEmpty && !clean.contains("\n") && clean.count <= 40 {
                        return clean
                    }
                }
            }
        }
        return nil
    }

    nonisolated private static func extractWordAtPoint(screenPoint: CGPoint, element: AXUIElement) -> String? {
        var pt = screenPoint
        guard let axPoint = AXValueCreate(.cgPoint, &pt) else { return nil }

        // Path A: AXTextMarker (Safari / WebKit / Preview PDF / Chromium AXWebArea)
        if let markerToken = extractWordViaTextMarker(axPoint: axPoint, element: element) {
            return markerToken
        }

        // Path B: CFRange parameterized attributes (AppKit NSTextView / Xcode / native editors)
        var rangeRef: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(
            element,
            kAXRangeForPositionParameterizedAttribute as CFString,
            axPoint,
            &rangeRef
        ) == .success,
        let rangeVal = rangeRef,
        CFGetTypeID(rangeVal) == AXValueGetTypeID() else {
            return nil
        }

        var charRange = CFRange(location: 0, length: 0)
        guard AXValueGetValue(rangeVal as! AXValue, .cfRange, &charRange),
              charRange.location != kCFNotFound else {
            return nil
        }

        var totalChars = Int.max
        var countRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXNumberOfCharactersAttribute as CFString, &countRef) == .success,
           let num = countRef as? NSNumber {
            totalChars = num.intValue
        }

        let windowRadius = 48
        let windowStart = max(0, charRange.location - windowRadius)
        let windowEnd = min(totalChars, charRange.location + windowRadius)
        let windowLen = max(1, windowEnd - windowStart)
        var sliceRange = CFRange(location: windowStart, length: windowLen)
        guard let axSlice = AXValueCreate(.cfRange, &sliceRange) else { return nil }

        var strRef: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(
            element,
            kAXStringForRangeParameterizedAttribute as CFString,
            axSlice,
            &strRef
        ) == .success,
        let snippet = strRef as? String,
        !snippet.isEmpty else {
            return nil
        }

        let relOffset = max(0, min(snippet.utf16.count, charRange.location - windowStart))
        return TranslationEngine.extractTokenAroundCursor(in: snippet, utf16Offset: relOffset)
    }

    nonisolated private static func extractWordViaTextMarker(axPoint: AXValue, element: AXUIElement) -> String? {
        var markerRef: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(
            element,
            "AXTextMarkerForPosition" as CFString,
            axPoint,
            &markerRef
        ) == .success, let marker = markerRef else {
            return nil
        }

        // Prefer extracting the full line containing the marker plus the prefix before the marker,
        // then running our multilingual tokenizer so mixed CJK+English resolves identically to AppKit.
        var lineRangeRef: CFTypeRef?
        if AXUIElementCopyParameterizedAttributeValue(
            element,
            "AXLineTextMarkerRangeForTextMarker" as CFString,
            marker,
            &lineRangeRef
        ) == .success, let lineRange = lineRangeRef {
            var lineStrRef: CFTypeRef?
            var lineStartRef: CFTypeRef?
            if AXUIElementCopyParameterizedAttributeValue(
                element,
                "AXStringForTextMarkerRange" as CFString,
                lineRange,
                &lineStrRef
            ) == .success,
               let lineStr = lineStrRef as? String,
               !lineStr.isEmpty,
               AXUIElementCopyParameterizedAttributeValue(
                element,
                "AXStartTextMarkerForTextMarkerRange" as CFString,
                lineRange,
                &lineStartRef
               ) == .success,
               let lineStart = lineStartRef {
                let pair = [lineStart, marker] as CFArray
                var prefixRangeRef: CFTypeRef?
                if AXUIElementCopyParameterizedAttributeValue(
                    element,
                    "AXTextMarkerRangeForUnorderedTextMarkers" as CFString,
                    pair,
                    &prefixRangeRef
                ) == .success, let prefixRange = prefixRangeRef {
                    var prefixStrRef: CFTypeRef?
                    if AXUIElementCopyParameterizedAttributeValue(
                        element,
                        "AXStringForTextMarkerRange" as CFString,
                        prefixRange,
                        &prefixStrRef
                    ) == .success, let prefixStr = prefixStrRef as? String {
                        if let token = TranslationEngine.extractTokenAroundCursor(
                            in: lineStr,
                            utf16Offset: prefixStr.utf16.count
                        ) {
                            return token
                        }
                        return nil
                    }
                }
            }
        }

        for rangeAttr in ["AXLeftWordTextMarkerRangeForTextMarker", "AXRightWordTextMarkerRangeForTextMarker"] {
            var wordRangeRef: CFTypeRef?
            if AXUIElementCopyParameterizedAttributeValue(
                element,
                rangeAttr as CFString,
                marker,
                &wordRangeRef
            ) == .success, let wordRange = wordRangeRef {
                var strRef: CFTypeRef?
                if AXUIElementCopyParameterizedAttributeValue(
                    element,
                    "AXStringForTextMarkerRange" as CFString,
                    wordRange,
                    &strRef
                ) == .success,
                   let str = strRef as? String {
                    let clean = str.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !clean.isEmpty && clean.count <= 80 {
                        return clean
                    }
                }
            }
        }
        return nil
    }

    private func captureVisualOCRHover(at screenLocation: NSPoint) async -> String? {
        guard enableVisualOCRHover, CGPreflightScreenCaptureAccess() else { return nil }
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(screenLocation) }) ?? NSScreen.main else {
            return nil
        }

        let boxW: CGFloat = 380
        let boxH: CGFloat = 120
        let cropX = max(screen.frame.minX, min(screen.frame.maxX - boxW, screenLocation.x - boxW / 2))
        let cropY = max(screen.frame.minY, min(screen.frame.maxY - boxH, screenLocation.y - boxH / 2))
        let localLeft = cropX - screen.frame.minX
        let localTop = screen.frame.maxY - (cropY + boxH)
        let sourceRect = CGRect(x: localLeft, y: localTop, width: boxW, height: boxH)

        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            let screenNumber = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
            guard let display = content.displays.first(where: { $0.displayID == screenNumber }) ?? content.displays.first else {
                return nil
            }
            let ownPID = ProcessInfo.processInfo.processIdentifier
            let ownWindows = content.windows.filter { $0.owningApplication?.processID == ownPID }
            let filter = SCContentFilter(display: display, excludingWindows: ownWindows)
            let config = SCStreamConfiguration()
            config.sourceRect = sourceRect
            config.width = Int(boxW * screen.backingScaleFactor)
            config.height = Int(boxH * screen.backingScaleFactor)
            config.showsCursor = false

            let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            let nx = (screenLocation.x - cropX) / boxW
            let ny = (screenLocation.y - cropY) / boxH
            return await Self.recognizeTextNearestPoint(in: image, normalizedPoint: CGPoint(x: nx, y: ny))
        } catch {
            return nil
        }
    }

    nonisolated private static func recognizeTextNearestPoint(in image: CGImage, normalizedPoint: CGPoint) async -> String? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let request = VNRecognizeTextRequest()
                request.recognitionLevel = .accurate
                request.recognitionLanguages = ["zh-Hans", "zh-Hant", "en-US", "ja-JP", "ko-KR"]
                request.usesLanguageCorrection = true

                let handler = VNImageRequestHandler(cgImage: image, options: [:])
                do {
                    try handler.perform([request])
                    let observations = request.results ?? []
                    var matchedObs: VNRecognizedTextObservation?
                    if let hit = observations.first(where: {
                        $0.boundingBox.insetBy(dx: -0.015, dy: -0.025).contains(normalizedPoint)
                    }) {
                        matchedObs = hit
                    } else {
                        var bestObs: VNRecognizedTextObservation?
                        var bestDist: CGFloat = 0.06
                        for obs in observations {
                            let dist = hypot(obs.boundingBox.midX - normalizedPoint.x, obs.boundingBox.midY - normalizedPoint.y)
                            if dist < bestDist {
                                bestDist = dist
                                bestObs = obs
                            }
                        }
                        matchedObs = bestObs
                    }

                    guard let obs = matchedObs, let top = obs.topCandidates(1).first else {
                        continuation.resume(returning: nil)
                        return
                    }

                    let candidateStr = top.string
                    if let wordToken = extractWordAtOCRPoint(candidate: top, normalizedPoint: normalizedPoint) {
                        continuation.resume(returning: wordToken)
                        return
                    }
                    let clean = candidateStr.trimmingCharacters(in: .whitespacesAndNewlines)
                    continuation.resume(returning: (!clean.isEmpty && clean.count <= 40) ? clean : nil)
                } catch {
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    nonisolated private static func extractWordAtOCRPoint(
        candidate: VNRecognizedText,
        normalizedPoint: CGPoint
    ) -> String? {
        let str = candidate.string
        guard !str.isEmpty else { return nil }

        // Enumerate NLTokenizer words + contiguous ASCII word runs
        var wordRanges: [Range<String.Index>] = []
        let tokenizer = NLTokenizer(unit: .word)
        tokenizer.string = str
        tokenizer.enumerateTokens(in: str.startIndex..<str.endIndex) { range, _ in
            let sub = String(str[range]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !sub.isEmpty { wordRanges.append(range) }
            return true
        }
        guard !wordRanges.isEmpty else { return nil }

        var nearestToken: String?
        var nearestDist: CGFloat = 0.06
        for range in wordRanges {
            guard let box = try? candidate.boundingBox(for: range)?.boundingBox else { continue }
            if box.insetBy(dx: -0.01, dy: -0.02).contains(normalizedPoint) {
                return String(str[range]).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            let dy = abs(box.midY - normalizedPoint.y)
            let dx = normalizedPoint.x < box.minX ? (box.minX - normalizedPoint.x) : (normalizedPoint.x > box.maxX ? (normalizedPoint.x - box.maxX) : 0)
            let dist = hypot(dx, dy)
            if dist < nearestDist {
                nearestDist = dist
                nearestToken = String(str[range]).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return nearestToken
    }

    private func synthesizeCmdC() {
        // Use .privateState so physically held Option/Shift keys from ⌥D never bleed into ⌥⌘C
        synthesizeCommandShortcut(keyCode: CGKeyCode(kVK_ANSI_C))
    }

    private func synthesizeCommandShortcut(keyCode: CGKeyCode) {
        guard let src = CGEventSource(stateID: .privateState),
              let down = CGEvent(keyboardEventSource: src, virtualKey: keyCode, keyDown: true),
              let up = CGEvent(keyboardEventSource: src, virtualKey: keyCode, keyDown: false) else {
            return
        }
        down.flags = .maskCommand
        up.flags = .maskCommand
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }

    /// Reads selected text (or selects all in the active text input via ⌘A + ⌘C when no selection exists),
    /// translates via active engine + Glossary, and pastes back in-place via ⌘V.
    func performInPlaceInputTranslation(targetApp: NSRunningApplication?, clipboardMonitor: ClipboardMonitorService?) {
        guard !isPerformingInPlaceTranslation else { return }
        guard AXIsProcessTrusted() else {
            ToastHUDController.shared.show(
                message: OmniL10n.loc("输入框内就地翻译需要「辅助功能」权限，请在设置中开启"),
                symbol: "hand.raised.fill",
                accent: .orange
            )
            return
        }

        isPerformingInPlaceTranslation = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.isPerformingInPlaceTranslation = false }

            var grabbed = await self.captureSelectedText(targetApp: targetApp, clipboardMonitor: clipboardMonitor)
            if grabbed == nil || grabbed?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == true {
                if let targetApp, targetApp.bundleIdentifier != Bundle.main.bundleIdentifier, !targetApp.isTerminated {
                    targetApp.activate(options: [])
                    try? await Task.sleep(for: .milliseconds(45))
                }
                let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
                let targetPID = targetApp?.processIdentifier
                let acceptsText = await Task.detached(priority: .userInitiated) {
                    Self.focusedElementAcceptsTextInputOffMain(frontPID: frontPID, targetPID: targetPID)
                }.value
                guard acceptsText else {
                    ToastHUDController.shared.show(
                        message: OmniL10n.loc("请先将光标置于文本输入框中再触发就地翻译"),
                        symbol: "character.textbox",
                        accent: .orange
                    )
                    return
                }
                self.synthesizeCommandShortcut(keyCode: CGKeyCode(kVK_ANSI_A))
                try? await Task.sleep(for: .milliseconds(35))
                grabbed = await self.captureSelectedText(targetApp: targetApp, clipboardMonitor: clipboardMonitor)
            }

            guard let sourceText = grabbed?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !sourceText.isEmpty else {
                ToastHUDController.shared.show(
                    message: OmniL10n.loc("未获取到输入框中的文本"),
                    symbol: "character.textbox",
                    accent: .orange
                )
                return
            }

            let targetLang = TranslationEngine.resolveTargetLanguage(
                source: .auto,
                preferredTarget: self.targetLanguage,
                text: sourceText
            )
            let res = await self.translate(sourceText, source: .auto, target: targetLang, recordHistory: true)
            let translated = res.translatedText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard res.errorMessage == nil, !translated.isEmpty else {
                ToastHUDController.shared.show(
                    message: res.errorMessage ?? OmniL10n.loc("就地翻译失败，请检查网络或引擎配置"),
                    symbol: "exclamationmark.triangle.fill",
                    accent: .red
                )
                return
            }

            // If user switched to a different external app while translation was running, avoid yanking focus back.
            let frontmostApp = NSWorkspace.shared.frontmostApplication
            let omniBundleID = Bundle.main.bundleIdentifier
            let frontIsOmniKit = (frontmostApp?.bundleIdentifier == omniBundleID)
            let frontMatchesTarget = (targetApp != nil && frontmostApp?.processIdentifier == targetApp?.processIdentifier)
            if let targetApp, !targetApp.isTerminated, !frontMatchesTarget && !frontIsOmniKit {
                clipboardMonitor?.copyPlainText(translated, toastMessage: OmniL10n.loc("已切换到其他应用，译文已复制到剪贴板"))
                return
            }

            let pb = NSPasteboard.general
            let backupItems: [[NSPasteboard.PasteboardType: Data]] = (pb.pasteboardItems ?? []).map { item in
                var map: [NSPasteboard.PasteboardType: Data] = [:]
                for t in item.types {
                    if let d = item.data(forType: t) { map[t] = d }
                }
                return map
            }

            clipboardMonitor?.isSuppressed = true
            defer {
                clipboardMonitor?.syncChangeCount()
                clipboardMonitor?.isSuppressed = false
            }

            pb.clearContents()
            pb.setString(translated, forType: .string)

            var needsLongerDelay = false
            if let targetApp, targetApp.bundleIdentifier != omniBundleID, !targetApp.isTerminated, !frontMatchesTarget {
                targetApp.activate(options: [])
                needsLongerDelay = true
            }
            try? await Task.sleep(for: .milliseconds(needsLongerDelay ? 120 : 40))

            self.synthesizeCommandShortcut(keyCode: CGKeyCode(kVK_ANSI_V))
            OmniHaptics.alignment()
            ToastHUDController.shared.show(
                message: OmniL10n.loc("已就地替换译文"),
                symbol: "character.bubble.fill",
                accent: .indigo
            )

            try? await Task.sleep(for: .milliseconds(420))
            pb.clearContents()
            let restored = backupItems.compactMap { dict -> NSPasteboardItem? in
                guard !dict.isEmpty else { return nil }
                let item = NSPasteboardItem()
                for (t, d) in dict { item.setData(d, forType: t) }
                return item
            }
            if !restored.isEmpty {
                pb.writeObjects(restored)
            }
        }
    }

    func syncPassiveMonitors() {
        if let m = monitorBag.mouseDownMonitor { NSEvent.removeMonitor(m); monitorBag.mouseDownMonitor = nil }
        if let m = monitorBag.mouseUpMonitor { NSEvent.removeMonitor(m); monitorBag.mouseUpMonitor = nil }
        if let m = monitorBag.mouseMovedMonitor { NSEvent.removeMonitor(m); monitorBag.mouseMovedMonitor = nil }
        if let m = monitorBag.flagsChangedMonitor { NSEvent.removeMonitor(m); monitorBag.flagsChangedMonitor = nil }
        if let m = monitorBag.localMouseMovedMonitor { NSEvent.removeMonitor(m); monitorBag.localMouseMovedMonitor = nil }
        if let m = monitorBag.localFlagsChangedMonitor { NSEvent.removeMonitor(m); monitorBag.localFlagsChangedMonitor = nil }
        monitorBag.hoverTimer?.invalidate()
        monitorBag.hoverTimer = nil

        guard isModuleEnabled, !isFocusDNDActive else { return }

        if enableSelectionBadge {
            monitorBag.mouseDownMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.dragStartPoint = NSEvent.mouseLocation
                }
            }
            monitorBag.mouseUpMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { [weak self] event in
                let clickCount = event.clickCount
                Task { @MainActor [weak self] in
                    guard let self, let start = self.dragStartPoint else { return }
                    self.dragStartPoint = nil
                    if let bid = NSWorkspace.shared.frontmostApplication?.bundleIdentifier,
                       bid == Bundle.main.bundleIdentifier || self.excludedSelectionBundleIDs.contains(bid) {
                        return
                    }
                    let end = NSEvent.mouseLocation
                    let dist = hypot(end.x - start.x, end.y - start.y)
                    let isDoubleClick = clickCount == 2 && dist <= 8
                    let isTextDrag = dist > 16
                    guard isTextDrag || isDoubleClick else { return }

                    try? await Task.sleep(for: .milliseconds(85))
                    guard !self.isFocusDNDActive else { return }
                    // Reject stale triggers if pointer moved far away during settle wait
                    guard hypot(NSEvent.mouseLocation.x - end.x, NSEvent.mouseLocation.y - end.y) <= 44 else { return }

                    let frontPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
                    let selected = await Task.detached(priority: .userInitiated) {
                        Self.focusedAXSelectionForPillOffMain(frontPID: frontPID, requireTextRole: isDoubleClick)
                    }.value
                    if let selected, !selected.isEmpty {
                        guard !self.isFocusDNDActive else { return }
                        self.onSelectionBadgeReady?(end, selected)
                    } else if isTextDrag && !AXIsProcessTrusted() {
                        self.onSelectionBadgeFailed?()
                    }
                }
            }
        }

        if enableHoverTranslate {
            let isOnlyOptionHeld: () -> Bool = {
                NSEvent.modifierFlags.intersection([.command, .option, .control, .shift]) == .option
            }
            let scheduleHover: @MainActor () -> Void = { [weak self] in
                guard let self else { return }
                self.monitorBag.hoverTimer?.invalidate()
                guard isOnlyOptionHeld() else {
                    self.lastHoverWord = ""
                    return
                }
                let scheduledLoc = NSEvent.mouseLocation
                self.monitorBag.hoverTimer = Timer.scheduledTimer(withTimeInterval: 0.6, repeats: false) { [weak self] _ in
                    Task { @MainActor [weak self] in
                        guard let self,
                              !self.isResolvingHover,
                              self.enableHoverTranslate,
                              isOnlyOptionHeld() else {
                            return
                        }
                        let loc = NSEvent.mouseLocation
                        guard hypot(loc.x - scheduledLoc.x, loc.y - scheduledLoc.y) <= 14 else {
                            return
                        }
                        self.isResolvingHover = true
                        defer { self.isResolvingHover = false }

                        if let axText = await self.readHoverWordAsync(at: loc) {
                            guard self.enableHoverTranslate,
                                  !self.isFocusDNDActive,
                                  isOnlyOptionHeld(),
                                  hypot(NSEvent.mouseLocation.x - loc.x, NSEvent.mouseLocation.y - loc.y) <= 14 else {
                                return
                            }
                            if axText != self.lastHoverWord {
                                self.lastHoverWord = axText
                                self.showHoverHintIfNeeded()
                                self.onHoverTextReady?(loc, axText, OmniL10n.loc("AX 悬停"))
                            }
                            return
                        }

                        if self.enableVisualOCRHover,
                           let ocrText = await self.captureVisualOCRHover(at: loc) {
                            guard self.enableHoverTranslate,
                                  !self.isFocusDNDActive,
                                  isOnlyOptionHeld(),
                                  hypot(NSEvent.mouseLocation.x - loc.x, NSEvent.mouseLocation.y - loc.y) <= 14 else {
                                return
                            }
                            if ocrText != self.lastHoverWord {
                                self.lastHoverWord = ocrText
                                self.showHoverHintIfNeeded()
                                self.onHoverTextReady?(loc, ocrText, OmniL10n.loc("视觉 OCR"))
                            }
                        }
                    }
                }
            }

            monitorBag.mouseMovedMonitor = NSEvent.addGlobalMonitorForEvents(matching: .mouseMoved) { _ in
                Task { @MainActor in scheduleHover() }
            }
            monitorBag.flagsChangedMonitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged) { _ in
                Task { @MainActor in scheduleHover() }
            }
            monitorBag.localMouseMovedMonitor = NSEvent.addLocalMonitorForEvents(matching: .mouseMoved) { event in
                Task { @MainActor in scheduleHover() }
                return event
            }
            monitorBag.localFlagsChangedMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { event in
                Task { @MainActor in scheduleHover() }
                return event
            }
        }
    }

    private func loadHistory() {
        if let data = try? Data(contentsOf: historyURL),
           let decoded = try? JSONDecoder().decode([TranslationResult].self, from: data) {
            history = decoded
        }
    }

    private func saveHistory() {
        if let data = try? JSONEncoder().encode(history) {
            try? data.write(to: historyURL, options: .atomic)
        }
    }
}
