import CoreServices
import Foundation
import NaturalLanguage

public enum TranslationLanguage: String, CaseIterable, Codable, Sendable, Identifiable {
    case auto
    case zhHans
    case zhHant
    case en
    case ja
    case ko
    case fr
    case de
    case es
    case ru
    case pt
    case it

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .auto: return OmniL10n.loc("自动检测")
        case .zhHans: return OmniL10n.loc("简体中文")
        case .zhHant: return OmniL10n.loc("繁体中文")
        case .en: return OmniL10n.loc("英语")
        case .ja: return OmniL10n.loc("日语")
        case .ko: return OmniL10n.loc("韩语")
        case .fr: return OmniL10n.loc("法语")
        case .de: return OmniL10n.loc("德语")
        case .es: return OmniL10n.loc("西班牙语")
        case .ru: return OmniL10n.loc("俄语")
        case .pt: return OmniL10n.loc("葡萄牙语")
        case .it: return OmniL10n.loc("意大利语")
        }
    }

    public var googleCode: String {
        switch self {
        case .auto: return "auto"
        case .zhHans: return "zh-CN"
        case .zhHant: return "zh-TW"
        case .en: return "en"
        case .ja: return "ja"
        case .ko: return "ko"
        case .fr: return "fr"
        case .de: return "de"
        case .es: return "es"
        case .ru: return "ru"
        case .pt: return "pt"
        case .it: return "it"
        }
    }

    public var myMemoryCode: String {
        switch self {
        case .auto: return "Autodetect"
        case .zhHans: return "zh-CN"
        case .zhHant: return "zh-TW"
        case .en: return "en"
        case .ja: return "ja"
        case .ko: return "ko"
        case .fr: return "fr"
        case .de: return "de"
        case .es: return "es"
        case .ru: return "ru"
        case .pt: return "pt"
        case .it: return "it"
        }
    }

    public var voiceLocalePrefix: String {
        switch self {
        case .auto, .zhHans, .zhHant: return "zh"
        case .en: return "en"
        case .ja: return "ja"
        case .ko: return "ko"
        case .fr: return "fr"
        case .de: return "de"
        case .es: return "es"
        case .ru: return "ru"
        case .pt: return "pt"
        case .it: return "it"
        }
    }

    public static var targetCases: [TranslationLanguage] {
        allCases.filter { $0 != .auto }
    }
}

public enum TranslationBackendMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case freeEngines
    case unifiedOmniAI

    public var id: String { rawValue }
}

public struct CustomTranslateAPIConfig: Codable, Sendable, Equatable {
    public var baseURL: String
    public var apiKey: String
    public var model: String

    public init(
        baseURL: String = "https://api.openai.com/v1",
        apiKey: String = "",
        model: String = "gpt-4o-mini"
    ) {
        self.baseURL = baseURL
        self.apiKey = apiKey
        self.model = model
    }

    public var isLocalEndpoint: Bool {
        AIAssistantConfig.isLocalOrLANHost(baseURL)
    }

    public var isConfigured: Bool {
        let cleanBase = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanBase.isEmpty else { return false }
        if isLocalEndpoint {
            return !model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        return !apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

public struct TranslationResult: Identifiable, Codable, Sendable, Equatable {
    public let id: UUID
    public let sourceText: String
    public let translatedText: String
    public let phonetic: String?
    public let dictionaryDefinitions: String?
    public let engineName: String
    public let sourceLanguage: String
    public let targetLanguage: String
    public let latencyMs: Int
    public let createdAt: Date
    public let errorMessage: String?

    public init(
        id: UUID = UUID(),
        sourceText: String,
        translatedText: String,
        phonetic: String? = nil,
        dictionaryDefinitions: String? = nil,
        engineName: String,
        sourceLanguage: String,
        targetLanguage: String,
        latencyMs: Int = 0,
        createdAt: Date = Date(),
        errorMessage: String? = nil
    ) {
        self.id = id
        self.sourceText = sourceText
        self.translatedText = translatedText
        self.phonetic = phonetic
        self.dictionaryDefinitions = dictionaryDefinitions
        self.engineName = engineName
        self.sourceLanguage = sourceLanguage
        self.targetLanguage = targetLanguage
        self.latencyMs = latencyMs
        self.createdAt = createdAt
        self.errorMessage = errorMessage
    }
}

public enum TranslationEngine {
    private static let publicSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 4.5
        config.timeoutIntervalForResource = 5.0
        return URLSession(configuration: config)
    }()

    private static let customAPISession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 10.0
        config.timeoutIntervalForResource = 12.0
        return URLSession(configuration: config)
    }()

    private enum DetectedScriptKind {
        case chinese
        case japanese
        case korean
        case other
    }

    private static func detectScriptKind(_ text: String) -> DetectedScriptKind {
        var hasKana = false
        var hasHangul = false
        var hasHan = false
        for scalar in text.unicodeScalars {
            let v = scalar.value
            if (0x3040...0x30FF).contains(v) || (0x31F0...0x31FF).contains(v) {
                hasKana = true
            } else if (0xAC00...0xD7AF).contains(v) || (0x1100...0x11FF).contains(v) {
                hasHangul = true
            } else if (0x4E00...0x9FFF).contains(v) || (0x3400...0x4DBF).contains(v) {
                hasHan = true
            }
        }
        if hasKana { return .japanese }
        if hasHangul { return .korean }
        if hasHan { return .chinese }
        return .other
    }

    public static func containsCJK(_ text: String) -> Bool {
        detectScriptKind(text) != .other
    }

    public static func resolveTargetLanguage(
        source: TranslationLanguage,
        preferredTarget: TranslationLanguage,
        text: String
    ) -> TranslationLanguage {
        let script = detectScriptKind(text)
        if preferredTarget == .auto {
            return script == .chinese ? .en : .zhHans
        }
        if source == .auto {
            switch script {
            case .chinese:
                if preferredTarget == .zhHans || preferredTarget == .zhHant { return .en }
            case .japanese:
                if preferredTarget == .ja { return .zhHans }
            case .korean:
                if preferredTarget == .ko { return .zhHans }
            case .other:
                // Flip En -> Zh when user kept target = En, but preserve Non-English European -> En
                let asciiLetters = text.unicodeScalars.filter { $0.isASCII && $0.properties.isAlphabetic }.count
                let nonASCII = text.unicodeScalars.filter { !$0.isASCII && !$0.properties.isWhitespace }.count
                if preferredTarget == .en && asciiLetters > 0 && nonASCII == 0 {
                    let recognizer = NLLanguageRecognizer()
                    recognizer.processString(text)
                    let lang = recognizer.dominantLanguage
                    if lang == nil || lang == .english || lang == .undetermined {
                        return .zhHans
                    }
                }
            }
        }
        return preferredTarget
    }

    public static func lookupSystemDictionary(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 40, !trimmed.contains("\n") else {
            return nil
        }
        let nsText = trimmed as NSString
        guard let raw = DCSCopyTextDefinition(nil, trimmed as CFString, CFRange(location: 0, length: nsText.length))?.takeRetainedValue() as String? else {
            return nil
        }
        let cleaned = raw
            .replacingOccurrences(of: "\u{00A0}", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? nil : cleaned
    }

    public static func parseGoogleTranslateJSON(_ data: Data) -> (translated: String, phonetic: String?, detectedLang: String?)? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [Any],
              let segments = root.first as? [Any] else {
            return nil
        }

        var translatedParts: [String] = []
        var phoneticParts: [String] = []

        for item in segments {
            guard let row = item as? [Any] else { continue }
            if let piece = row.first as? String, !piece.isEmpty {
                translatedParts.append(piece)
            } else if row.count >= 3 {
                if row.count >= 4, let translit = row[3] as? String, !translit.isEmpty {
                    phoneticParts.append(translit)
                } else if let translitAlt = row[2] as? String, !translitAlt.isEmpty {
                    phoneticParts.append(translitAlt)
                }
            }
        }

        let joined = translatedParts.joined().trimmingCharacters(in: .whitespacesAndNewlines)
        guard !joined.isEmpty else { return nil }
        let phonetic = phoneticParts.isEmpty ? nil : phoneticParts.joined(separator: " ")
        let detected = root.count > 2 ? (root[2] as? String) : nil
        return (joined, phonetic, detected)
    }

    public static func parseMyMemoryJSON(_ data: Data) -> String? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        if let quotaFinished = json["quotaFinished"] as? Bool, quotaFinished {
            return nil
        }
        if let statusInt = json["responseStatus"] as? Int, statusInt != 200 {
            return nil
        }
        if let statusStr = json["responseStatus"] as? String, Int(statusStr) != 200 {
            return nil
        }
        guard let respData = json["responseData"] as? [String: Any],
              let translated = respData["translatedText"] as? String else {
            return nil
        }
        let decoded = DevToolsEngine.htmlEntityDecode(translated).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !decoded.isEmpty,
              !decoded.uppercased().hasPrefix("MYMEMORY WARNING:") else {
            return nil
        }
        return decoded
    }

    public static func parseOpenAIChatJSON(_ data: Data) -> String? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let first = choices.first,
              let message = first["message"] as? [String: Any],
              let content = message["content"] as? String else {
            return nil
        }
        let clean = content.trimmingCharacters(in: .whitespacesAndNewlines)
        return clean.isEmpty ? nil : clean
    }

    public static func translate(
        text: String,
        source: TranslationLanguage = .auto,
        target: TranslationLanguage = .zhHans,
        customAPI: CustomTranslateAPIConfig? = nil,
        glossaryPrompt: String? = nil
    ) async -> TranslationResult {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedTarget = resolveTargetLanguage(source: source, preferredTarget: target, text: trimmed)
        let start = Date()

        guard !trimmed.isEmpty else {
            return TranslationResult(
                sourceText: "",
                translatedText: "",
                engineName: "OmniKit",
                sourceLanguage: source.googleCode,
                targetLanguage: resolvedTarget.googleCode,
                errorMessage: OmniL10n.loc("请输入需要翻译的文本")
            )
        }

        let dictDef = lookupSystemDictionary(trimmed)

        // 1. Custom OpenAI-compatible API if configured (do not silently leak to third-party endpoints on failure)
        if let api = customAPI, api.isConfigured {
            switch await translateViaCustomAPI(text: trimmed, target: resolvedTarget, config: api, glossaryPrompt: glossaryPrompt) {
            case .success(let customText):
                let ms = max(1, Int((Date().timeIntervalSince(start) * 1000).rounded()))
                return TranslationResult(
                    sourceText: trimmed,
                    translatedText: customText,
                    dictionaryDefinitions: dictDef,
                    engineName: "\(OmniL10n.loc("AI 引擎")) · \(api.model)",
                    sourceLanguage: source.googleCode,
                    targetLanguage: resolvedTarget.googleCode,
                    latencyMs: ms
                )
            case .failure(let apiErr):
                let ms = max(1, Int((Date().timeIntervalSince(start) * 1000).rounded()))
                return TranslationResult(
                    sourceText: trimmed,
                    translatedText: dictDef ?? "",
                    dictionaryDefinitions: dictDef,
                    engineName: "\(OmniL10n.loc("AI 引擎")) · \(api.model)",
                    sourceLanguage: source.googleCode,
                    targetLanguage: resolvedTarget.googleCode,
                    latencyMs: ms,
                    errorMessage: "\(OmniL10n.loc("AI 引擎")) · \(apiErr)"
                )
            }
        }

        // 2. Google Translate public GTX endpoint
        if let g = await translateViaGoogle(text: trimmed, sl: source.googleCode, tl: resolvedTarget.googleCode) {
            let ms = max(1, Int((Date().timeIntervalSince(start) * 1000).rounded()))
            return TranslationResult(
                sourceText: trimmed,
                translatedText: g.translated,
                phonetic: g.phonetic,
                dictionaryDefinitions: dictDef,
                engineName: OmniL10n.loc("Google 翻译"),
                sourceLanguage: g.detectedLang ?? source.googleCode,
                targetLanguage: resolvedTarget.googleCode,
                latencyMs: ms
            )
        }

        // 3. MyMemory public fallback endpoint
        let effectiveSourceForMyMemory: String
        if source == .auto {
            switch detectScriptKind(trimmed) {
            case .chinese: effectiveSourceForMyMemory = "zh-CN"
            case .japanese: effectiveSourceForMyMemory = "ja"
            case .korean: effectiveSourceForMyMemory = "ko"
            case .other: effectiveSourceForMyMemory = "en"
            }
        } else {
            effectiveSourceForMyMemory = source.myMemoryCode
        }
        if effectiveSourceForMyMemory != resolvedTarget.myMemoryCode,
           let mm = await translateViaMyMemory(text: trimmed, source: effectiveSourceForMyMemory, target: resolvedTarget.myMemoryCode) {
            let ms = max(1, Int((Date().timeIntervalSince(start) * 1000).rounded()))
            return TranslationResult(
                sourceText: trimmed,
                translatedText: mm,
                dictionaryDefinitions: dictDef,
                engineName: "MyMemory",
                sourceLanguage: effectiveSourceForMyMemory,
                targetLanguage: resolvedTarget.googleCode,
                latencyMs: ms
            )
        }

        // 4. Local macOS system dictionary fallback when offline
        let ms = max(1, Int((Date().timeIntervalSince(start) * 1000).rounded()))
        if let dictDef {
            return TranslationResult(
                sourceText: trimmed,
                translatedText: dictDef,
                dictionaryDefinitions: dictDef,
                engineName: OmniL10n.loc("macOS 系统词典 (离线)"),
                sourceLanguage: source.googleCode,
                targetLanguage: resolvedTarget.googleCode,
                latencyMs: ms
            )
        }

        return TranslationResult(
            sourceText: trimmed,
            translatedText: "",
            engineName: OmniL10n.loc("离线状态"),
            sourceLanguage: source.googleCode,
            targetLanguage: resolvedTarget.googleCode,
            latencyMs: ms,
            errorMessage: OmniL10n.loc("在线翻译服务暂不可用，请检查网络连接或配置自定义 API")
        )
    }

    private static func translateViaGoogle(
        text: String,
        sl: String,
        tl: String
    ) async -> (translated: String, phonetic: String?, detectedLang: String?)? {
        var comps = URLComponents(string: "https://translate.googleapis.com/translate_a/single")
        comps?.queryItems = [
            URLQueryItem(name: "client", value: "gtx"),
            URLQueryItem(name: "sl", value: sl),
            URLQueryItem(name: "tl", value: tl),
            URLQueryItem(name: "dt", value: "t"),
            URLQueryItem(name: "dt", value: "rm"),
            URLQueryItem(name: "q", value: text)
        ]
        if let q = comps?.percentEncodedQuery {
            comps?.percentEncodedQuery = q.replacingOccurrences(of: "+", with: "%2B")
        }
        guard let url = comps?.url else { return nil }

        var req = URLRequest(url: url)
        req.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")

        do {
            let (data, resp) = try await publicSession.data(for: req)
            guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                return nil
            }
            return parseGoogleTranslateJSON(data)
        } catch {
            return nil
        }
    }

    private static func translateViaMyMemory(text: String, source: String, target: String) async -> String? {
        guard text.utf8.count <= 480 else { return nil }
        var comps = URLComponents(string: "https://api.mymemory.translated.net/get")
        comps?.queryItems = [
            URLQueryItem(name: "q", value: text),
            URLQueryItem(name: "langpair", value: "\(source)|\(target)")
        ]
        if let q = comps?.percentEncodedQuery {
            comps?.percentEncodedQuery = q.replacingOccurrences(of: "+", with: "%2B")
        }
        guard let url = comps?.url else { return nil }

        do {
            let (data, resp) = try await publicSession.data(for: URLRequest(url: url))
            guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                return nil
            }
            return parseMyMemoryJSON(data)
        } catch {
            return nil
        }
    }

    private enum CustomAPIResult {
        case success(String)
        case failure(String)
    }

    private static func translateViaCustomAPI(
        text: String,
        target: TranslationLanguage,
        config apiConfig: CustomTranslateAPIConfig,
        glossaryPrompt: String? = nil
    ) async -> CustomAPIResult {
        let base = apiConfig.baseURL.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let endpointString = base.hasSuffix("/chat/completions") ? base : "\(base)/chat/completions"
        guard let url = URL(string: endpointString) else { return .failure(OmniL10n.loc("API 地址无效")) }

        let modelName = apiConfig.model.trimmingCharacters(in: .whitespacesAndNewlines)
        var sysPrompt = "You are a precise technical translator. Translate the user's input cleanly into \(target.title). Return only the translated result without extra explanation."
        if let glossaryPrompt, !glossaryPrompt.isEmpty {
            sysPrompt += " \(glossaryPrompt)"
        }
        let body: [String: Any] = [
            "model": modelName.isEmpty ? "gpt-4o-mini" : modelName,
            "temperature": 0.2,
            "messages": [
                [
                    "role": "system",
                    "content": sysPrompt
                ],
                [
                    "role": "user",
                    "content": text
                ]
            ]
        ]

        guard let bodyData = try? JSONSerialization.data(withJSONObject: body) else { return .failure(OmniL10n.loc("请求序列化失败")) }
        var req = URLRequest(url: url, timeoutInterval: 20)
        req.httpMethod = "POST"
        req.httpBody = bodyData
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let cleanKey = apiConfig.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanKey.isEmpty {
            req.setValue("Bearer \(cleanKey)", forHTTPHeaderField: "Authorization")
        }

        do {
            let (data, resp) = try await customAPISession.data(for: req)
            guard let http = resp as? HTTPURLResponse else {
                return .failure(OmniL10n.loc("无 HTTP 响应"))
            }
            guard (200...299).contains(http.statusCode) else {
                return .failure(AIAssistantEngine.extractErrorMessage(from: data, statusCode: http.statusCode))
            }
            if let text = parseOpenAIChatJSON(data) {
                return .success(text)
            }
            return .failure(OmniL10n.loc("响应解析为空"))
        } catch {
            return .failure(error.localizedDescription)
        }
    }

    /// Maps a multi-line translated block back onto its original source lines.
    /// Returns nil when the translation engine collapsed or split line breaks so
    /// the caller can safely fall back to smaller batches.
    public static func alignBatchLines(originals: [String], translatedBlock: String) -> [String]? {
        guard !originals.isEmpty else { return [] }
        var lines = translatedBlock
            .replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n")
        while lines.count > originals.count, lines.last?.trimmingCharacters(in: .whitespaces).isEmpty == true {
            lines.removeLast()
        }
        guard lines.count == originals.count else { return nil }
        return lines.enumerated().map { idx, raw in
            let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            return cleaned.isEmpty ? originals[idx] : cleaned
        }
    }

    /// Extracts the single word or CJK/multilingual lexical token around a UTF-16 offset.
    /// Returns `nil` when the cursor rests on whitespace rather than dumping surrounding text.
    public static func extractTokenAroundCursor(in snippet: String, utf16Offset: Int) -> String? {
        let utf16 = snippet.utf16
        guard utf16.count > 0 else { return nil }

        let clamped = max(0, min(utf16.count - 1, utf16Offset))
        var rawIdx = utf16.index(utf16.startIndex, offsetBy: clamped)
        var cursorIdx = rawIdx.samePosition(in: snippet)
        while cursorIdx == nil, rawIdx > utf16.startIndex {
            rawIdx = utf16.index(before: rawIdx)
            cursorIdx = rawIdx.samePosition(in: snippet)
        }
        guard let targetIdx = cursorIdx, targetIdx < snippet.endIndex else { return nil }

        let lineRange = snippet.lineRange(for: targetIdx..<snippet.index(after: targetIdx))
        var lineEnd = lineRange.upperBound
        while lineEnd > lineRange.lowerBound {
            let prev = snippet.index(before: lineEnd)
            if snippet[prev].isNewline {
                lineEnd = prev
            } else {
                break
            }
        }
        let line = String(snippet[lineRange.lowerBound..<lineEnd])
        guard !line.isEmpty else { return nil }

        let dist = snippet.distance(from: lineRange.lowerBound, to: targetIdx)
        guard dist >= 0 else { return nil }
        var inLineIdx = dist < line.count
            ? line.index(line.startIndex, offsetBy: dist)
            : line.index(before: line.endIndex)

        let cursorChar = line[inLineIdx]
        if cursorChar.isWhitespace {
            return nil
        }

        if !isTokenMemberCharacter(cursorChar) {
            if inLineIdx > line.startIndex {
                let prev = line.index(before: inLineIdx)
                if isTokenMemberCharacter(line[prev]) {
                    inLineIdx = prev
                } else if line.index(after: inLineIdx) < line.endIndex {
                    let next = line.index(after: inLineIdx)
                    if isTokenMemberCharacter(line[next]) {
                        inLineIdx = next
                    } else {
                        return nil
                    }
                } else {
                    return nil
                }
            } else if line.index(after: inLineIdx) < line.endIndex {
                let next = line.index(after: inLineIdx)
                if isTokenMemberCharacter(line[next]) {
                    inLineIdx = next
                } else {
                    return nil
                }
            } else {
                return nil
            }
        }

        let resolvedChar = line[inLineIdx]
        if isLatinWordCharacter(resolvedChar) {
            var start = inLineIdx
            while start > line.startIndex {
                let prev = line.index(before: start)
                if isLatinWordSpanMember(line[prev]) {
                    start = prev
                } else {
                    break
                }
            }
            var end = line.index(after: inLineIdx)
            while end < line.endIndex, isLatinWordSpanMember(line[end]) {
                end = line.index(after: end)
            }
            let trimSet = CharacterSet(charactersIn: "-_'’.")
            let token = String(line[start..<end])
                .trimmingCharacters(in: trimSet)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !token.isEmpty {
                return token.count <= 80 ? token : String(token.prefix(80))
            }
        }

        let tokenizer = NLTokenizer(unit: .word)
        tokenizer.string = line
        let range = tokenizer.tokenRange(at: inLineIdx)
        let token = String(line[range]).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else { return nil }
        return token.count <= 80 ? token : String(token.prefix(80))
    }

    private static func isLatinWordCharacter(_ ch: Character) -> Bool {
        guard let scalar = ch.unicodeScalars.first else { return false }
        if scalar.isASCII {
            return scalar.properties.isAlphabetic || (0x30...0x39).contains(scalar.value)
        }
        return scalar.properties.isAlphabetic && (0x00C0...0x024F).contains(scalar.value)
    }

    private static func isLatinWordSpanMember(_ ch: Character) -> Bool {
        if isLatinWordCharacter(ch) { return true }
        return ch == "-" || ch == "_" || ch == "'" || ch == "’"
    }

    private static func isTokenMemberCharacter(_ ch: Character) -> Bool {
        if isLatinWordCharacter(ch) { return true }
        return ch.unicodeScalars.contains { scalar in
            scalar.properties.isAlphabetic || CharacterSet.decimalDigits.contains(scalar)
        }
    }
}
