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
    var hoverTimer: Timer?

    deinit {
        if let mouseDownMonitor { NSEvent.removeMonitor(mouseDownMonitor) }
        if let mouseUpMonitor { NSEvent.removeMonitor(mouseUpMonitor) }
        if let mouseMovedMonitor { NSEvent.removeMonitor(mouseMovedMonitor) }
        if let flagsChangedMonitor { NSEvent.removeMonitor(flagsChangedMonitor) }
        hoverTimer?.invalidate()
    }
}

@Observable
@MainActor
final class TranslationService {
    @ObservationIgnored private let synthesizer = AVSpeechSynthesizer()
    @ObservationIgnored private let monitorBag = TranslationMonitorBag()
    private let historyURL: URL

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

    private(set) var isModuleEnabled: Bool = true
    private(set) var isTranslating: Bool = false
    private(set) var latestResult: TranslationResult?
    private(set) var history: [TranslationResult] = []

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
    }

    init(storageDirectory: URL) {
        self.historyURL = storageDirectory.appendingPathComponent("translations.json")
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

        loadHistory()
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

        var result = await TranslationEngine.translate(
            text: text,
            source: source ?? sourceLanguage,
            target: target ?? targetLanguage,
            customAPI: activeCustomAPI
        )
        if activeCustomAPI != nil, let err = result.errorMessage, !err.isEmpty, fallbackToFreeOnAIError {
            result = await TranslationEngine.translate(
                text: text,
                source: source ?? sourceLanguage,
                target: target ?? targetLanguage,
                customAPI: nil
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
        return await Task.detached(priority: .userInitiated) {
            Self.readHoverWordOffMain(at: screenLocation, primaryMaxY: primaryMaxY)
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
               let focusedObj {
                let focusedElement = focusedObj as! AXUIElement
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
              let focusedObj else {
            return nil
        }
        let focusedElement = focusedObj as! AXUIElement
        var selectedObj: CFTypeRef?
        guard AXUIElementCopyAttributeValue(focusedElement, kAXSelectedTextAttribute as CFString, &selectedObj) == .success,
              let str = selectedObj as? String else {
            return nil
        }
        let clean = str.trimmingCharacters(in: .whitespacesAndNewlines)
        return clean.isEmpty ? nil : clean
    }

    nonisolated private static func readHoverWordOffMain(at screenLocation: NSPoint, primaryMaxY: CGFloat?) -> String? {
        guard AXIsProcessTrusted(), let primaryMaxY else { return nil }
        let axY = primaryMaxY - screenLocation.y
        let systemWide = AXUIElementCreateSystemWide()
        var hitElement: AXUIElement?
        guard AXUIElementCopyElementAtPosition(systemWide, Float(screenLocation.x), Float(axY), &hitElement) == .success,
              let element = hitElement else {
            return nil
        }

        var pid: pid_t = 0
        if AXUIElementGetPid(element, &pid) == .success, pid > 0 {
            let appEl = AXUIElementCreateApplication(pid)
            AXUIElementSetAttributeValue(appEl, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        }

        var selectedObj: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXSelectedTextAttribute as CFString, &selectedObj) == .success,
           let selected = selectedObj as? String {
            let clean = selected.trimmingCharacters(in: .whitespacesAndNewlines)
            if !clean.isEmpty {
                return clean.count <= 320 ? clean : String(clean.prefix(320))
            }
        }

        if let cursorToken = extractWordAtPoint(screenPoint: CGPoint(x: screenLocation.x, y: axY), element: element) {
            return cursorToken
        }

        for attr in [kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute] {
            var val: CFTypeRef?
            if AXUIElementCopyAttributeValue(element, attr as CFString, &val) == .success,
               let text = val as? String {
                let firstLine = text
                    .components(separatedBy: .newlines)
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .first { !$0.isEmpty } ?? ""
                if !firstLine.isEmpty && firstLine.count <= 220 {
                    return firstLine
                }
            }
        }
        return nil
    }

    nonisolated private static func extractWordAtPoint(screenPoint: CGPoint, element: AXUIElement) -> String? {
        var pt = screenPoint
        guard let axPoint = AXValueCreate(.cgPoint, &pt) else { return nil }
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
        return Self.extractTokenAroundCursor(in: snippet, utf16Offset: relOffset)
    }

    nonisolated static func extractTokenAroundCursor(in snippet: String, utf16Offset: Int) -> String? {
        let ns = snippet as NSString
        guard ns.length > 0 else { return nil }
        let clampedOffset = max(0, min(ns.length - 1, utf16Offset))

        // Trim to the line containing clampedOffset
        let lineRange = ns.lineRange(for: NSRange(location: clampedOffset, length: 0))
        let lineStr = ns.substring(with: lineRange)
        let inLineOffset = max(0, min((lineStr as NSString).length, clampedOffset - lineRange.location))

        if !TranslationEngine.containsCJK(lineStr) {
            let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_'’"))
            let lineNS = lineStr as NSString
            var start = inLineOffset
            while start > 0 {
                let code = lineNS.character(at: start - 1)
                guard let scalar = UnicodeScalar(code), allowed.contains(scalar) else { break }
                start -= 1
            }
            var end = inLineOffset
            while end < lineNS.length {
                let code = lineNS.character(at: end)
                guard let scalar = UnicodeScalar(code), allowed.contains(scalar) else { break }
                end += 1
            }
            if end > start {
                let token = lineNS.substring(with: NSRange(location: start, length: end - start))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if !token.isEmpty { return token }
            }
        }

        let trimmedLine = lineStr.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedLine.isEmpty else { return nil }
        return trimmedLine.count <= 140 ? trimmedLine : String(trimmedLine.prefix(140))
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
            let filter = SCContentFilter(display: display, excludingWindows: [])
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
                    if let hit = observations.first(where: {
                        $0.boundingBox.insetBy(dx: -0.025, dy: -0.04).contains(normalizedPoint)
                    }) {
                        let text = hit.topCandidates(1).first?.string.trimmingCharacters(in: .whitespacesAndNewlines)
                        continuation.resume(returning: text?.isEmpty == false ? text : nil)
                        return
                    }

                    // Otherwise nearest observation center within threshold
                    var bestText: String?
                    var bestDist: CGFloat = 0.28
                    for obs in observations {
                        let cx = obs.boundingBox.midX
                        let cy = obs.boundingBox.midY
                        let dist = hypot(cx - normalizedPoint.x, cy - normalizedPoint.y)
                        if dist < bestDist, let str = obs.topCandidates(1).first?.string.trimmingCharacters(in: .whitespacesAndNewlines), !str.isEmpty {
                            bestDist = dist
                            bestText = str
                        }
                    }
                    continuation.resume(returning: bestText)
                } catch {
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    private func synthesizeCmdC() {
        // Use .privateState so physically held Option/Shift keys from ⌥D never bleed into ⌥⌘C
        guard let src = CGEventSource(stateID: .privateState),
              let down = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(kVK_ANSI_C), keyDown: true),
              let up = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(kVK_ANSI_C), keyDown: false) else {
            return
        }
        down.flags = .maskCommand
        up.flags = .maskCommand
        down.post(tap: .cghidEventTap)
        up.post(tap: .cghidEventTap)
    }

    func syncPassiveMonitors() {
        if let m = monitorBag.mouseDownMonitor { NSEvent.removeMonitor(m); monitorBag.mouseDownMonitor = nil }
        if let m = monitorBag.mouseUpMonitor { NSEvent.removeMonitor(m); monitorBag.mouseUpMonitor = nil }
        if let m = monitorBag.mouseMovedMonitor { NSEvent.removeMonitor(m); monitorBag.mouseMovedMonitor = nil }
        if let m = monitorBag.flagsChangedMonitor { NSEvent.removeMonitor(m); monitorBag.flagsChangedMonitor = nil }
        monitorBag.hoverTimer?.invalidate()
        monitorBag.hoverTimer = nil

        guard isModuleEnabled else { return }

        if enableSelectionBadge {
            monitorBag.mouseDownMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.dragStartPoint = NSEvent.mouseLocation
                }
            }
            monitorBag.mouseUpMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, let start = self.dragStartPoint else { return }
                    self.dragStartPoint = nil
                    if NSWorkspace.shared.frontmostApplication?.bundleIdentifier == Bundle.main.bundleIdentifier {
                        return
                    }
                    let end = NSEvent.mouseLocation
                    let dist = hypot(end.x - start.x, end.y - start.y)
                    guard dist > 16 else { return }
                    try? await Task.sleep(for: .milliseconds(80))
                    if let selected = await self.readAXSelectedTextAsync(targetPID: nil), !selected.isEmpty {
                        self.onSelectionBadgeReady?(end, selected)
                    } else if !AXIsProcessTrusted() {
                        // Silent failure is the worst outcome here: tell the user (throttled by the delegate).
                        self.onSelectionBadgeFailed?()
                    }
                }
            }
        }

        if enableHoverTranslate {
            let scheduleHover: @MainActor () -> Void = { [weak self] in
                guard let self else { return }
                self.monitorBag.hoverTimer?.invalidate()
                guard NSEvent.modifierFlags.intersection(.deviceIndependentFlagsMask) == .option else { return }
                let loc = NSEvent.mouseLocation
                self.monitorBag.hoverTimer = Timer.scheduledTimer(withTimeInterval: 0.6, repeats: false) { [weak self] _ in
                    Task { @MainActor [weak self] in
                        guard let self,
                              !self.isResolvingHover,
                              self.enableHoverTranslate,
                              NSEvent.modifierFlags.intersection(.deviceIndependentFlagsMask) == .option else {
                            return
                        }
                        self.isResolvingHover = true
                        defer { self.isResolvingHover = false }

                        if let axText = await self.readHoverWordAsync(at: loc) {
                            guard self.enableHoverTranslate,
                                  NSEvent.modifierFlags.intersection(.deviceIndependentFlagsMask) == .option,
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
                                  NSEvent.modifierFlags.intersection(.deviceIndependentFlagsMask) == .option,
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
