import Foundation

public enum DetectedIntentKind: String, Sendable, Equatable {
    case mathExpression
    case json
    case timestamp
    case dateString
    case numberBase
    case jwt
    case cron
    case hexColor
    case urlEncoded
    case base64
    case url
    case unitConversion
    case timezone
    case stackTrace
}

public struct SmartMatchResult: Identifiable, Equatable, Sendable {
    public let id: String
    public let kind: DetectedIntentKind
    public let title: String
    public let subtitle: String
    public let badge: String
    public let sfSymbol: String
    public let toolPayload: String
    public let initialInput: String
    public let instantCopyValue: String?
    public let previewContent: String?
    public let previewLanguage: String?

    public init(
        id: String,
        kind: DetectedIntentKind,
        title: String,
        subtitle: String,
        badge: String,
        sfSymbol: String,
        toolPayload: String,
        initialInput: String,
        instantCopyValue: String? = nil,
        previewContent: String? = nil,
        previewLanguage: String? = nil
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.subtitle = subtitle
        self.badge = badge
        self.sfSymbol = sfSymbol
        self.toolPayload = toolPayload
        self.initialInput = initialInput
        self.instantCopyValue = instantCopyValue
        self.previewContent = previewContent
        self.previewLanguage = previewLanguage
    }

    public func asCommandAction(sourceLabel: String = OmniL10n.loc("智能匹配")) -> CommandAction {
        CommandAction(
            id: "smart.\(id)",
            title: title,
            subtitle: subtitle,
            category: sourceLabel,
            sfSymbol: sfSymbol,
            shortcutLabel: badge,
            keywords: [title, badge],
            payload: toolPayload,
            initialInput: initialInput,
            instantCopyValue: instantCopyValue,
            previewTitle: OmniL10n.locf("%@ · 即时结果", "\(badge)"),
            previewContent: previewContent,
            previewLanguage: previewLanguage,
            secondaryToolPayload: toolPayload.hasPrefix("tool:") ? toolPayload : nil
        )
    }
}

public enum ClipboardIntentDetector {
    public static func detect(from rawText: String, timeZone: TimeZone = .current) -> [SmartMatchResult] {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 200_000 else { return [] }

        var matches: [SmartMatchResult] = []

        // 1. Arithmetic expression (supports decimal and 0x hex literals)
        if trimmed.count <= 120,
           !isDateStringCandidate(trimmed),
           !isPhoneOrCodeHyphenPattern(trimmed),
           let mathVal = evaluateArithmetic(trimmed) {
            let formatted = formatNumber(mathVal)
            var lines = [
                OmniL10n.locf("计算结果: %@", "\(formatted)"),
                OmniL10n.locf("原始算式: %@", "\(trimmed)")
            ]
            if mathVal.rounded() == mathVal, let intVal = Int64(exactly: mathVal) {
                let hexPrefix = intVal < 0 ? "-0x" : "0x"
                lines.append(OmniL10n.locf("十六进制: %@%@", "\(hexPrefix)", "\(String(intVal.magnitude, radix: 16, uppercase: true))"))
                if intVal >= 0 && intVal <= 65535 {
                    lines.append(OmniL10n.locf("二进制:   0b%@", "\(String(intVal, radix: 2))"))
                }
            }
            matches.append(SmartMatchResult(
                id: "math",
                kind: .mathExpression,
                title: "= \(formatted)",
                subtitle: OmniL10n.loc("↩ 复制结果 · ⌥↩ 直接粘贴"),
                badge: OmniL10n.loc("快速计算"),
                sfSymbol: "equal.square.fill",
                toolPayload: "copy:\(formatted)",
                initialInput: trimmed,
                instantCopyValue: formatted,
                previewContent: lines.joined(separator: "\n"),
                previewLanguage: "kv"
            ))
        }

        // 2. Unix Timestamp (10 digits seconds or 13 digits milliseconds)
        if isTimestampCandidate(trimmed),
           let conv = try? DevToolsEngine.timestampToDate(trimmed, timeZone: timeZone) {
            let rel = DevToolsEngine.relativeTimeDescription(from: Date(timeIntervalSince1970: TimeInterval(conv.seconds)))
            let preview = [
                OmniL10n.locf("本地时间: %@", "\(conv.localFormatted)"),
                OmniL10n.locf("UTC 时间: %@", "\(conv.iso8601UTC)"),
                OmniL10n.locf("相对时间: %@", "\(rel)"),
                OmniL10n.locf("Unix 秒:  %@", "\(conv.seconds)"),
                OmniL10n.locf("Unix 毫秒: %@", "\(conv.milliseconds)")
            ].joined(separator: "\n")
            matches.append(SmartMatchResult(
                id: "timestamp",
                kind: .timestamp,
                title: OmniL10n.locf("时间戳 → %@", "\(conv.localFormatted)"),
                subtitle: OmniL10n.loc("↩ 复制转换时间 · ⌘O 打开时间戳工具"),
                badge: OmniL10n.loc("时间戳"),
                sfSymbol: "clock.arrow.2.circlepath",
                toolPayload: "tool:timestamp",
                initialInput: trimmed,
                instantCopyValue: conv.localFormatted,
                previewContent: preview,
                previewLanguage: "kv"
            ))
        }

        // 3. Date string -> Unix Timestamp
        if isDateStringCandidate(trimmed),
           let conv = try? DevToolsEngine.dateToTimestamp(trimmed, timeZone: timeZone) {
            let rel = DevToolsEngine.relativeTimeDescription(from: Date(timeIntervalSince1970: TimeInterval(conv.seconds)))
            let preview = [
                OmniL10n.locf("Unix 秒:  %@", "\(conv.seconds)"),
                OmniL10n.locf("Unix 毫秒: %@", "\(conv.milliseconds)"),
                OmniL10n.locf("本地时间: %@", "\(conv.localFormatted)"),
                OmniL10n.locf("UTC 时间: %@", "\(conv.iso8601UTC)"),
                OmniL10n.locf("相对时间: %@", "\(rel)")
            ].joined(separator: "\n")
            matches.append(SmartMatchResult(
                id: "dateString",
                kind: .dateString,
                title: OmniL10n.locf("日期 → %@ (Unix s)", "\(conv.seconds)"),
                subtitle: OmniL10n.loc("↩ 复制秒级时间戳 · ⌘O 打开时间戳工具"),
                badge: OmniL10n.loc("日期转码"),
                sfSymbol: "calendar.badge.clock",
                toolPayload: "tool:timestamp",
                initialInput: String(conv.seconds),
                instantCopyValue: String(conv.seconds),
                previewContent: preview,
                previewLanguage: "kv"
            ))
        }

        // 4. JSON Object or Array
        if (trimmed.hasPrefix("{") && trimmed.hasSuffix("}")) || (trimmed.hasPrefix("[") && trimmed.hasSuffix("]")),
           let formatted = try? DevToolsEngine.formatJSON(trimmed) {
            let lineCount = formatted.components(separatedBy: "\n").count
            let preview = formatted.count > 4000 ? String(formatted.prefix(4000)) + "\n…" : formatted
            matches.append(SmartMatchResult(
                id: "json",
                kind: .json,
                title: OmniL10n.locf("JSON 格式化（%@ 行）", "\(lineCount)"),
                subtitle: OmniL10n.loc("↩ 复制格式化 JSON · ⌘O 打开独立编辑器"),
                badge: "JSON",
                sfSymbol: "curlybraces",
                toolPayload: "tool:json",
                initialInput: trimmed,
                instantCopyValue: formatted,
                previewContent: preview,
                previewLanguage: "json"
            ))
        }

        // 5. JWT Token
        if trimmed.hasPrefix("eyJ"),
           trimmed.split(separator: ".").count == 3,
           let jwt = try? DevToolsEngine.decodeJWT(trimmed) {
            let status = jwt.isExpired.map { $0 ? OmniL10n.loc("已过期") : OmniL10n.loc("有效") } ?? OmniL10n.loc("已解析")
            let combined = "// Header\n\(jwt.headerJSON)\n\n// Payload\n\(jwt.payloadJSON)"
            matches.append(SmartMatchResult(
                id: "jwt",
                kind: .jwt,
                title: OmniL10n.locf("JWT 解码（%@）", "\(status)"),
                subtitle: OmniL10n.loc("↩ 复制 Payload JSON · ⌘O 查看 Claim 详情"),
                badge: "JWT",
                sfSymbol: "key.viewfinder",
                toolPayload: "tool:jwt",
                initialInput: trimmed,
                instantCopyValue: jwt.payloadJSON,
                previewContent: combined,
                previewLanguage: "json"
            ))
        }

        // 6. Cron Expression (5 fields)
        if trimmed.contains(" "),
           trimmed.split(whereSeparator: { $0.isWhitespace }).count == 5,
           let cron = try? DevToolsEngine.explainCron(trimmed) {
            let nextLines = cron.nextRuns.prefix(5).map { "• " + $0.formatted(date: .numeric, time: .standard) }
            let preview = ([OmniL10n.locf("规则: %@", "\(cron.summary)"), "", OmniL10n.loc("接下来触发:")] + nextLines).joined(separator: "\n")
            matches.append(SmartMatchResult(
                id: "cron",
                kind: .cron,
                title: "Cron: \(cron.summary)",
                subtitle: OmniL10n.loc("↩ 复制规则摘要 · ⌘O 打开解析器"),
                badge: "Cron",
                sfSymbol: "calendar.badge.clock",
                toolPayload: "tool:cron",
                initialInput: trimmed,
                instantCopyValue: cron.summary,
                previewContent: preview,
                previewLanguage: "text"
            ))
        }

        // 7. HEX Color
        if let normalized = ClipboardStore.normalizedHexColor(trimmed) {
            let info = DevToolsExtrasEngine.inspectColor(hex: normalized)
            let preview: String
            if let info {
                preview = [
                    "HEX:     \(info.hex)",
                    "RGB:     \(info.rgb)",
                    "HSL:     \(info.hsl)",
                    "SwiftUI: \(info.swiftUI)",
                    String(format: OmniL10n.loc("白底对比度: %.2f:1  |  黑底对比度: %.2f:1"), info.contrastWhite, info.contrastBlack)
                ].joined(separator: "\n")
            } else {
                preview = normalized
            }
            matches.append(SmartMatchResult(
                id: "hex",
                kind: .hexColor,
                title: OmniL10n.locf("颜色 %@", "\(normalized)"),
                subtitle: OmniL10n.loc("↩ 复制 HEX · ⌘O 打开色阶实验室"),
                badge: OmniL10n.loc("颜色"),
                sfSymbol: "paintpalette.fill",
                toolPayload: "tool:colorLab",
                initialInput: normalized,
                instantCopyValue: normalized,
                previewContent: preview,
                previewLanguage: "color"
            ))
        }

        // 8. Hex / Binary Literal -> Number Base Converter (only if not already a math expression)
        if matches.isEmpty, let (baseInput, baseRadix) = detectNumberBaseCandidate(trimmed),
           let conv = DevToolsExtrasEngine.convertNumberBase(baseInput, fromBase: baseRadix) {
            let preview = [
                OmniL10n.locf("十进制 (DEC):   %@", "\(conv.decimal)"),
                OmniL10n.locf("十六进制 (HEX): %@", "\(conv.hex)"),
                OmniL10n.locf("二进制 (BIN):   %@", "\(conv.binary)"),
                OmniL10n.locf("八进制 (OCT):   %@", "\(conv.octal)"),
                "ASCII:         \(conv.asciiPreview)"
            ].joined(separator: "\n")
            matches.append(SmartMatchResult(
                id: "numberBase",
                kind: .numberBase,
                title: OmniL10n.locf("进制转换 → 十进制 %@", "\(conv.decimal)"),
                subtitle: OmniL10n.loc("↩ 复制十进制值 · ⌘O 打开进制转换器"),
                badge: OmniL10n.loc("进制"),
                sfSymbol: "number",
                toolPayload: "tool:numberBase",
                initialInput: baseInput,
                instantCopyValue: conv.decimal,
                previewContent: preview,
                previewLanguage: "kv"
            ))
        }

        // 9. URL-Encoded string
        if trimmed.contains("%"),
           let decoded = try? DevToolsEngine.urlDecode(trimmed),
           decoded != trimmed {
            matches.append(SmartMatchResult(
                id: "urlDecode",
                kind: .urlEncoded,
                title: OmniL10n.locf("URL 解码 → %@", "\(previewSnippet(decoded))"),
                subtitle: OmniL10n.loc("↩ 复制解码结果 · ⌘O 打开编码转换器"),
                badge: OmniL10n.loc("URL解码"),
                sfSymbol: "arrow.left.arrow.right.square",
                toolPayload: "tool:encoder",
                initialInput: trimmed,
                instantCopyValue: decoded,
                previewContent: decoded,
                previewLanguage: "text"
            ))
        }

        // 10. Base64 string
        if isLikelyBase64(trimmed),
           let decoded = try? DevToolsEngine.base64Decode(trimmed),
           decoded != trimmed,
           isReadableUTF8(decoded) {
            matches.append(SmartMatchResult(
                id: "base64",
                kind: .base64,
                title: OmniL10n.locf("Base64 解码 → %@", "\(previewSnippet(decoded))"),
                subtitle: OmniL10n.loc("↩ 复制解码文本 · ⌘O 打开编码转换器"),
                badge: "Base64",
                sfSymbol: "arrow.left.arrow.right.square",
                toolPayload: "tool:encoder",
                initialInput: trimmed,
                instantCopyValue: decoded,
                previewContent: decoded,
                previewLanguage: "text"
            ))
        }

        // 11. Unit & Size / Temperature / CSS px↔rem conversion ("2gb to mb", "100km to mi", "37c to f", "32px to rem")
        if trimmed.count <= 60, let unitMatch = evaluateUnitConversion(trimmed) {
            matches.append(unitMatch)
        }

        // 12. World Timezone Lookup ("tokyo time", "utc time", "纽约时间")
        if trimmed.count <= 40, let tzMatch = evaluateTimezoneQuery(trimmed, localTimeZone: timeZone) {
            matches.append(tzMatch)
        }

        // 13. URL
        if !trimmed.contains(where: { $0.isWhitespace || $0.isNewline }),
           let url = URL(string: trimmed),
           let scheme = url.scheme?.lowercased(),
           (scheme == "http" || scheme == "https"),
           url.host != nil,
           matches.isEmpty {
            let queryLines = (URLComponents(string: trimmed)?.queryItems ?? []).map { "• \($0.name) = \($0.value ?? "")" }
            let preview = queryLines.isEmpty
                ? trimmed
                : ([trimmed, "", OmniL10n.loc("Query 参数:")] + queryLines).joined(separator: "\n")
            matches.append(SmartMatchResult(
                id: "url",
                kind: .url,
                title: OmniL10n.loc("URL 编解码与参数解析"),
                subtitle: trimmed,
                badge: OmniL10n.loc("链接"),
                sfSymbol: "link",
                toolPayload: "tool:encoder",
                initialInput: trimmed,
                instantCopyValue: nil,
                previewContent: preview,
                previewLanguage: "text"
            ))
        }

        // 14. Error / Stack trace detection (eligible for contextual AI diagnosis when ready)
        if matches.isEmpty, looksLikeErrorOrStackTrace(trimmed) {
            matches.append(SmartMatchResult(
                id: "stackTrace",
                kind: .stackTrace,
                title: OmniL10n.loc("检测到报错堆栈 / 异常日志"),
                subtitle: trimmed.components(separatedBy: .newlines).first ?? String(trimmed.prefix(80)),
                badge: OmniL10n.loc("报错日志"),
                sfSymbol: "ladybug.fill",
                toolPayload: "module:aiAssistant",
                initialInput: trimmed,
                instantCopyValue: nil,
                previewContent: trimmed,
                previewLanguage: "text"
            ))
        }

        return matches
    }

    public static func looksLikeErrorOrStackTrace(_ text: String) -> Bool {
        let lower = text.lowercased()
        let lineCount = text.components(separatedBy: .newlines).count
        let indicators = [
            "traceback (most recent call last)",
            "fatal error:",
            "unhandled exception",
            "nullpointerexception",
            "typeerror:",
            "referenceerror:",
            "syntaxerror:",
            "segfault",
            "segmentation fault",
            "panic:",
            "stack trace:",
            "caused by:",
            "error: command ",
            "exit code ",
            "errno "
        ]
        if indicators.contains(where: { lower.contains($0) }) {
            return true
        }
        return lineCount >= 3 && (lower.contains("error:") || lower.contains("exception"))
    }

    private static func isTimestampCandidate(_ text: String) -> Bool {
        guard (text.count == 10 || text.count == 13), text.allSatisfy(\.isNumber) else {
            return false
        }
        guard let value = Double(text) else { return false }
        let seconds = text.count == 13 ? value / 1000.0 : value
        return seconds >= 946_684_800 && seconds <= 4_102_444_800
    }

    private static func isDateStringCandidate(_ text: String) -> Bool {
        guard text.count >= 10, text.count <= 32 else { return false }
        let hasDateSep = text.contains("-") || text.contains("/")
        let hasTimeHint = text.contains(":") || text.contains("T") || text.contains("t")
        guard hasDateSep, (hasTimeHint || text.count == 10) else {
            return false
        }
        let allowed = CharacterSet(charactersIn: "0123456789-/:TtZz .+")
        return text.unicodeScalars.allSatisfy { allowed.contains($0) }
    }

    private static func isPhoneOrCodeHyphenPattern(_ text: String) -> Bool {
        guard !text.contains(where: \.isWhitespace) else { return false }
        let pattern = #"^\d{3,4}-\d{3,4}-\d{3,4}$"#
        return text.range(of: pattern, options: .regularExpression) != nil
    }

    private static func evaluateUnitConversion(_ text: String) -> SmartMatchResult? {
        let lower = text.lowercased()
        let pattern = #"^\s*([-+]?\d+(?:\.\d+)?)\s*([a-z°]+)\s*(?:\s+(?:to|in)\s+|->)\s*([a-z°]+)\s*$"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: lower, range: NSRange(lower.startIndex..<lower.endIndex, in: lower)),
              let valRange = Range(match.range(at: 1), in: lower),
              let fromRange = Range(match.range(at: 2), in: lower),
              let toRange = Range(match.range(at: 3), in: lower),
              let value = Double(lower[valRange]) else {
            return nil
        }

        let from = String(lower[fromRange]).replacingOccurrences(of: "°", with: "")
        let to = String(lower[toRange]).replacingOccurrences(of: "°", with: "")
        guard let converted = convertUnits(value: value, from: from, to: to) else {
            return nil
        }

        let outStr = "\(formatNumber(converted.value)) \(converted.displayUnit)"
        let preview = [
            OmniL10n.locf("原始输入: %@ %@", "\(formatNumber(value))", "\(from)"),
            OmniL10n.locf("换算结果: %@", "\(outStr)"),
            OmniL10n.locf("参考比例: %@", "\(converted.note)")
        ].joined(separator: "\n")

        return SmartMatchResult(
            id: "unit",
            kind: .unitConversion,
            title: "\(formatNumber(value)) \(from) = \(outStr)",
            subtitle: OmniL10n.loc("↩ 复制换算结果 · ⌥↩ 直接粘贴"),
            badge: OmniL10n.loc("单位换算"),
            sfSymbol: "arrow.left.arrow.right.circle.fill",
            toolPayload: "copy:\(outStr)",
            initialInput: text,
            instantCopyValue: outStr,
            previewContent: preview,
            previewLanguage: "kv"
        )
    }

    private static func convertUnits(value: Double, from: String, to: String) -> (value: Double, displayUnit: String, note: String)? {
        // Digital storage (1024-based + bit)
        let bytesScale: [String: Double] = [
            "bit": 0.125, "bits": 0.125,
            "b": 1, "bytes": 1, "kb": 1024, "mb": 1024 * 1024,
            "gb": 1024 * 1024 * 1024, "tb": 1024 * 1024 * 1024 * 1024
        ]
        if let fScale = bytesScale[from], let tScale = bytesScale[to] {
            let unitDisplay = (to == "bit" || to == "bits") ? "bit" : to.uppercased()
            return ((value * fScale) / tScale, unitDisplay, OmniL10n.loc("按 IEC 1024 进制换算"))
        }

        // CSS px <-> rem (16px root)
        if from == "px" && to == "rem" {
            return (value / 16.0, "rem", OmniL10n.loc("基于默认 1rem = 16px"))
        }
        if from == "rem" && to == "px" {
            return (value * 16.0, "px", OmniL10n.loc("基于默认 1rem = 16px"))
        }

        // Temperature
        if (from == "c" || from == "celsius") && (to == "f" || to == "fahrenheit") {
            return (value * 9.0 / 5.0 + 32.0, "°F", "°F = °C × 1.8 + 32")
        }
        if (from == "f" || from == "fahrenheit") && (to == "c" || to == "celsius") {
            return ((value - 32.0) * 5.0 / 9.0, "°C", "°C = (°F - 32) / 1.8")
        }
        if (from == "c" || from == "celsius") && (to == "k" || to == "kelvin") {
            return (value + 273.15, "K", "K = °C + 273.15")
        }
        if (from == "k" || from == "kelvin") && (to == "c" || to == "celsius") {
            return (value - 273.15, "°C", "°C = K - 273.15")
        }
        if (from == "k" || from == "kelvin") && (to == "f" || to == "fahrenheit") {
            return ((value - 273.15) * 9.0 / 5.0 + 32.0, "°F", "°F = (K - 273.15) × 1.8 + 32")
        }
        if (from == "f" || from == "fahrenheit") && (to == "k" || to == "kelvin") {
            return ((value - 32.0) * 5.0 / 9.0 + 273.15, "K", "K = (°F - 32) / 1.8 + 273.15")
        }

        // Length (base meter)
        let meterScale: [String: Double] = [
            "mm": 0.001, "cm": 0.01, "m": 1, "km": 1000,
            "in": 0.0254, "ft": 0.3048, "yd": 0.9144, "mi": 1609.344
        ]
        if let fLen = meterScale[from], let tLen = meterScale[to] {
            return ((value * fLen) / tLen, to, OmniL10n.loc("公制/英制长度换算"))
        }

        // Mass (base gram)
        let gramScale: [String: Double] = [
            "g": 1, "kg": 1000, "oz": 28.349523125, "lb": 453.59237, "lbs": 453.59237
        ]
        if let fMass = gramScale[from], let tMass = gramScale[to] {
            return ((value * fMass) / tMass, to, OmniL10n.loc("质量换算"))
        }

        return nil
    }

    private static func evaluateTimezoneQuery(_ text: String, localTimeZone: TimeZone = .current) -> SmartMatchResult? {
        let lower = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let map: [(keys: [String], id: String, label: String)] = [
            (["utc time", OmniL10n.loc("utc时间"), "gmt time"], "UTC", OmniL10n.loc("UTC 协调世界时")),
            (["tokyo time", "jp time", OmniL10n.loc("东京时间")], "Asia/Tokyo", OmniL10n.loc("东京 (JST)")),
            (["ny time", "nyc time", "new york time", OmniL10n.loc("纽约时间"), OmniL10n.loc("美东时间")], "America/New_York", OmniL10n.loc("纽约 (ET)")),
            (["sf time", "la time", "pst time", "pt time", OmniL10n.loc("旧金山时间"), OmniL10n.loc("美西时间")], "America/Los_Angeles", OmniL10n.loc("旧金山 (PT)")),
            (["london time", "uk time", OmniL10n.loc("伦敦时间")], "Europe/London", OmniL10n.loc("伦敦 (UK)")),
            (["paris time", "berlin time", "cet time", OmniL10n.loc("巴黎时间"), OmniL10n.loc("柏林时间")], "Europe/Paris", OmniL10n.loc("欧洲中部 (CET)")),
            (["beijing time", "shanghai time", "cn time", OmniL10n.loc("北京时间"), OmniL10n.loc("上海时间")], "Asia/Shanghai", OmniL10n.loc("北京 / 上海 (CST)")),
            (["singapore time", "sg time", OmniL10n.loc("新加坡时间")], "Asia/Singapore", OmniL10n.loc("新加坡 (SGT)"))
        ]

        guard let target = map.first(where: { $0.keys.contains(lower) }),
              let tz = TimeZone(identifier: target.id) else {
            return nil
        }

        let now = Date()
        let fmt = DateFormatter()
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.timeZone = tz
        fmt.dateFormat = "yyyy-MM-dd HH:mm:ss (zzz)"
        let formatted = fmt.string(from: now)

        let localFmt = DateFormatter()
        localFmt.locale = Locale(identifier: "en_US_POSIX")
        localFmt.timeZone = localTimeZone
        localFmt.dateFormat = "yyyy-MM-dd HH:mm:ss (zzz)"
        let offsetHours = Double(tz.secondsFromGMT(for: now) - localTimeZone.secondsFromGMT(for: now)) / 3600.0
        let diffText = offsetHours == 0 ? OmniL10n.loc("与本机相同") : String(format: OmniL10n.loc("相对本机 %+.1f 小时"), offsetHours)

        let preview = [
            OmniL10n.locf("目标城市: %@", "\(target.label)"),
            OmniL10n.locf("当前时刻: %@", "\(formatted)"),
            OmniL10n.locf("本机时间: %@", "\(localFmt.string(from: now))"),
            OmniL10n.locf("时差对比: %@", "\(diffText)")
        ].joined(separator: "\n")

        return SmartMatchResult(
            id: "tz.\(target.id)",
            kind: .timezone,
            title: "\(target.label) → \(formatted)",
            subtitle: OmniL10n.loc("↩ 复制目标时区时间 · ⌥↩ 直接粘贴"),
            badge: OmniL10n.loc("世界时钟"),
            sfSymbol: "globe.desk.fill",
            toolPayload: "copy:\(formatted)",
            initialInput: text,
            instantCopyValue: formatted,
            previewContent: preview,
            previewLanguage: "kv"
        )
    }

    private static func detectNumberBaseCandidate(_ text: String) -> (String, Int)? {
        let lower = text.lowercased()
        if lower.hasPrefix("0x") {
            let body = String(lower.dropFirst(2))
            if !body.isEmpty && body.count <= 16 && body.allSatisfy({ $0.isHexDigit }) {
                return (text, 16)
            }
        } else if lower.hasPrefix("0b") {
            let body = String(lower.dropFirst(2))
            if body.count >= 2 && body.count <= 64 && body.allSatisfy({ $0 == "0" || $0 == "1" }) {
                return (text, 2)
            }
        }
        return nil
    }

    private static func isLikelyBase64(_ text: String) -> Bool {
        guard text.count >= 16, !text.contains(" "), !text.contains("\n") else { return false }
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/=_-")
        guard text.unicodeScalars.allSatisfy({ allowed.contains($0) }) else { return false }
        return text.contains("=") || text.contains("+") || text.contains("/") || text.count % 4 == 0
    }

    private static func isReadableUTF8(_ text: String) -> Bool {
        guard !text.isEmpty else { return false }
        let controlCount = text.unicodeScalars.filter {
            $0.value < 0x20 && $0 != "\n" && $0 != "\r" && $0 != "\t"
        }.count
        return controlCount == 0
    }

    private static func previewSnippet(_ text: String) -> String {
        let flat = text.replacingOccurrences(of: "\n", with: " ")
        return flat.count > 44 ? String(flat.prefix(44)) + "…" : flat
    }

    // MARK: - Safe Pure-Swift Arithmetic Evaluator

    public static func evaluateArithmetic(_ input: String) -> Double? {
        let cleaned = input.replacingOccurrences(of: " ", with: "")
        guard !cleaned.isEmpty else { return nil }
        let operators = CharacterSet(charactersIn: "+-*/%")
        guard cleaned.rangeOfCharacter(from: operators) != nil else { return nil }
        if cleaned.hasPrefix("-") || cleaned.hasPrefix("+") {
            let tail = cleaned.dropFirst()
            if tail.rangeOfCharacter(from: operators) == nil { return nil }
        }

        let validChars = CharacterSet(charactersIn: "0123456789abcdefABCDEFxX.+-*/%()")
        guard cleaned.unicodeScalars.allSatisfy({ validChars.contains($0) }) else { return nil }

        var parser = ArithmeticParser(chars: Array(cleaned))
        guard let result = parser.parseExpression(), parser.isAtEnd, result.isFinite else {
            return nil
        }
        return result
    }

    private static func formatNumber(_ value: Double) -> String {
        let normalized = (value == 0 || !value.isFinite) ? 0.0 : value
        if normalized.rounded() == normalized && abs(normalized) < 1e15 {
            return String(format: "%.0f", normalized)
        }
        let fmtSpec = (abs(normalized) > 0 && abs(normalized) < 1e-5) ? "%.10f" : "%.6f"
        var trimmed = String(format: fmtSpec, normalized)
        while trimmed.contains(".") && (trimmed.hasSuffix("0") || trimmed.hasSuffix(".")) {
            trimmed.removeLast()
        }
        return trimmed == "-0" ? "0" : trimmed
    }
}

private struct ArithmeticParser {
    let chars: [Character]
    var idx: Int = 0
    private static let maxDepth = 128

    var isAtEnd: Bool { idx >= chars.count }

    mutating func parseExpression(depth: Int = 0) -> Double? {
        guard depth <= Self.maxDepth else { return nil }
        guard var left = parseTerm(depth: depth + 1) else { return nil }
        while !isAtEnd {
            let op = chars[idx]
            if op == "+" || op == "-" {
                idx += 1
                guard let right = parseTerm(depth: depth + 1) else { return nil }
                left = op == "+" ? (left + right) : (left - right)
            } else {
                break
            }
        }
        return left
    }

    mutating func parseTerm(depth: Int = 0) -> Double? {
        guard depth <= Self.maxDepth else { return nil }
        guard var left = parseFactor(depth: depth + 1) else { return nil }
        while !isAtEnd {
            let op = chars[idx]
            if op == "*" || op == "/" || op == "%" {
                idx += 1
                guard let right = parseFactor(depth: depth + 1) else { return nil }
                if op == "/" {
                    guard right != 0 else { return nil }
                    left /= right
                } else if op == "%" {
                    guard right != 0 else { return nil }
                    left = left.truncatingRemainder(dividingBy: right)
                } else {
                    left *= right
                }
            } else {
                break
            }
        }
        return left
    }

    mutating func parseFactor(depth: Int = 0) -> Double? {
        guard depth <= Self.maxDepth, !isAtEnd else { return nil }
        if chars[idx] == "+" {
            idx += 1
            return parseFactor(depth: depth + 1)
        }
        if chars[idx] == "-" {
            idx += 1
            guard let val = parseFactor(depth: depth + 1) else { return nil }
            return -val
        }
        if chars[idx] == "(" {
            idx += 1
            guard let inner = parseExpression(depth: depth + 1), !isAtEnd, chars[idx] == ")" else {
                return nil
            }
            idx += 1
            return inner
        }
        // Hex integer literal (0x...)
        if idx + 2 < chars.count, chars[idx] == "0", (chars[idx + 1] == "x" || chars[idx + 1] == "X") {
            idx += 2
            let start = idx
            while !isAtEnd && chars[idx].isHexDigit {
                idx += 1
            }
            guard idx > start, let uval = UInt64(String(chars[start..<idx]), radix: 16) else { return nil }
            return Double(uval)
        }
        let start = idx
        var dotCount = 0
        while !isAtEnd && (chars[idx].isNumber || chars[idx] == ".") {
            if chars[idx] == "." { dotCount += 1 }
            idx += 1
        }
        guard idx > start, dotCount <= 1 else { return nil }
        return Double(String(chars[start..<idx]))
    }
}
