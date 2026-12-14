import CryptoKit
import Foundation

public enum DevToolKind: String, CaseIterable, Identifiable, Sendable {
    case json
    case encoder
    case jwt
    case timestamp
    case generator
    case hash
    case regex
    case diff
    case cron

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .json: return OmniL10n.loc("JSON 格式化")
        case .encoder: return "Base64 / URL"
        case .jwt: return OmniL10n.loc("JWT 解码")
        case .timestamp: return OmniL10n.loc("时间戳转换")
        case .generator: return OmniL10n.loc("UUID / 密码")
        case .hash: return OmniL10n.loc("Hash 摘要")
        case .regex: return OmniL10n.loc("正则测试")
        case .diff: return OmniL10n.loc("文本对比")
        case .cron: return OmniL10n.loc("Cron 解析")
        }
    }

    public var sfSymbol: String {
        switch self {
        case .json: return "curlybraces"
        case .encoder: return "arrow.left.arrow.right.square"
        case .jwt: return "key.viewfinder"
        case .timestamp: return "clock.arrow.2.circlepath"
        case .generator: return "die.face.5"
        case .hash: return "number.square"
        case .regex: return "asterisk.circle"
        case .diff: return "square.split.2x1"
        case .cron: return "clock.badge.checkmark"
        }
    }
}

public enum DevToolsEngine {
    public enum ToolError: LocalizedError, Equatable {
        case invalidJSON(String)
        case invalidBase64
        case invalidURLPercentEncoding
        case invalidJWT(String)
        case invalidTimestamp
        case invalidDateString
        case invalidRegex(String)
        case invalidCron(String)
        case certificateInspectionFailed(String)

        public var errorDescription: String? {
            switch self {
            case .invalidJSON(let detail): return OmniL10n.locf("JSON 格式无效：%@", "\(detail)")
            case .invalidBase64: return OmniL10n.loc("Base64 字符串格式无效")
            case .invalidURLPercentEncoding: return OmniL10n.loc("URL 编码格式无效")
            case .invalidJWT(let detail): return OmniL10n.locf("JWT 格式无效：%@", "\(detail)")
            case .invalidTimestamp: return OmniL10n.loc("无法识别的时间戳")
            case .invalidDateString: return OmniL10n.loc("无法识别的日期格式（支持 ISO8601 或 yyyy-MM-dd HH:mm:ss）")
            case .invalidRegex(let detail): return OmniL10n.locf("正则表达式语法错误：%@", "\(detail)")
            case .invalidCron(let detail): return OmniL10n.locf("Cron 表达式无效：%@", "\(detail)")
            case .certificateInspectionFailed(let detail): return detail
            }
        }
    }

    // MARK: - 1. JSON (Exact-Precision RFC 8259 Parser & Formatter)

    internal enum ExactJSONValue: Equatable {
        case null
        case bool(Bool)
        case number(String)
        case string(String)
        case array([ExactJSONValue])
        case object([(String, ExactJSONValue)])

        static func == (lhs: ExactJSONValue, rhs: ExactJSONValue) -> Bool {
            switch (lhs, rhs) {
            case (.null, .null):
                return true
            case (.bool(let a), .bool(let b)):
                return a == b
            case (.number(let a), .number(let b)):
                return a == b
            case (.string(let a), .string(let b)):
                return a == b
            case (.array(let a), .array(let b)):
                return a == b
            case (.object(let a), .object(let b)):
                guard a.count == b.count else { return false }
                for idx in a.indices {
                    if a[idx].0 != b[idx].0 || a[idx].1 != b[idx].1 { return false }
                }
                return true
            default:
                return false
            }
        }
    }

    internal static func parseExactJSON(_ input: String) throws -> ExactJSONValue {
        var parser = ExactJSONParser(input)
        return try parser.parseDocument()
    }

    public static func formatJSON(_ input: String, indentSpaces: Int = 2, sortedKeys: Bool = true) throws -> String {
        let value = try parseExactJSON(input)
        let indentUnit = String(repeating: " ", count: max(1, indentSpaces))
        return serializeExactJSON(value, pretty: true, indentUnit: indentUnit, sortedKeys: sortedKeys, level: 0)
    }

    public static func minifyJSON(_ input: String) throws -> String {
        let value = try parseExactJSON(input)
        return serializeExactJSON(value, pretty: false, indentUnit: "", sortedKeys: true, level: 0)
    }

    private static func serializeExactJSON(
        _ value: ExactJSONValue,
        pretty: Bool,
        indentUnit: String,
        sortedKeys: Bool,
        level: Int
    ) -> String {
        switch value {
        case .null:
            return "null"
        case .bool(let flag):
            return flag ? "true" : "false"
        case .number(let lexeme):
            return lexeme
        case .string(let text):
            return escapeJSONString(text)
        case .array(let items):
            if items.isEmpty { return "[]" }
            let rendered = items.map {
                serializeExactJSON($0, pretty: pretty, indentUnit: indentUnit, sortedKeys: sortedKeys, level: level + 1)
            }
            if !pretty {
                return "[" + rendered.joined(separator: ",") + "]"
            }
            let childIndent = String(repeating: indentUnit, count: level + 1)
            let closingIndent = String(repeating: indentUnit, count: level)
            return "[\n"
                + rendered.map { childIndent + $0 }.joined(separator: ",\n")
                + "\n" + closingIndent + "]"
        case .object(let pairs):
            if pairs.isEmpty { return "{}" }
            let orderedPairs = sortedKeys
                ? pairs.sorted { $0.0 < $1.0 }
                : pairs
            if !pretty {
                let entries = orderedPairs.map { key, val in
                    escapeJSONString(key) + ":" + serializeExactJSON(val, pretty: false, indentUnit: "", sortedKeys: sortedKeys, level: 0)
                }
                return "{" + entries.joined(separator: ",") + "}"
            }
            let childIndent = String(repeating: indentUnit, count: level + 1)
            let closingIndent = String(repeating: indentUnit, count: level)
            let entries = orderedPairs.map { key, val in
                childIndent + escapeJSONString(key) + ": "
                    + serializeExactJSON(val, pretty: true, indentUnit: indentUnit, sortedKeys: sortedKeys, level: level + 1)
            }
            return "{\n" + entries.joined(separator: ",\n") + "\n" + closingIndent + "}"
        }
    }

    private static func escapeJSONString(_ text: String) -> String {
        var out = "\""
        out.reserveCapacity(text.count + 2)
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 0x22: out += "\\\""
            case 0x5C: out += "\\\\"
            case 0x08: out += "\\b"
            case 0x0C: out += "\\f"
            case 0x0A: out += "\\n"
            case 0x0D: out += "\\r"
            case 0x09: out += "\\t"
            case 0x00..<0x20:
                out += String(format: "\\u%04x", scalar.value)
            default:
                out.unicodeScalars.append(scalar)
            }
        }
        out += "\""
        return out
    }

    private struct ExactJSONParser {
        private let scalars: String.UnicodeScalarView
        private var index: String.UnicodeScalarView.Index

        init(_ source: String) {
            self.scalars = source.unicodeScalars
            self.index = scalars.startIndex
        }

        private var isAtEnd: Bool { index >= scalars.endIndex }
        private var current: UnicodeScalar? { isAtEnd ? nil : scalars[index] }

        private static let maxDepth = 512

        mutating func parseDocument() throws -> ExactJSONValue {
            skipWhitespace()
            guard !isAtEnd else {
                throw ToolError.invalidJSON(OmniL10n.loc("输入为空"))
            }
            let value = try parseValue(depth: 0)
            skipWhitespace()
            if !isAtEnd {
                throw ToolError.invalidJSON(OmniL10n.locf("末尾存在多余字符 '%@'", "\(scalars[index])"))
            }
            return value
        }

        private mutating func parseValue(depth: Int) throws -> ExactJSONValue {
            guard depth <= Self.maxDepth else {
                throw ToolError.invalidJSON(OmniL10n.loc("JSON 嵌套层级过深"))
            }
            skipWhitespace()
            guard let ch = current else {
                throw ToolError.invalidJSON(OmniL10n.loc("意外结束"))
            }
            switch ch {
            case "{": return try parseObject(depth: depth + 1)
            case "[": return try parseArray(depth: depth + 1)
            case "\"": return .string(try parseString())
            case "t":
                try expectLiteral("true")
                return .bool(true)
            case "f":
                try expectLiteral("false")
                return .bool(false)
            case "n":
                try expectLiteral("null")
                return .null
            case "-", "0"..."9":
                return .number(try parseNumberLexeme())
            default:
                throw ToolError.invalidJSON(OmniL10n.locf("非法字符 '%@'", "\(ch)"))
            }
        }

        private mutating func parseObject(depth: Int) throws -> ExactJSONValue {
            advance() // '{'
            skipWhitespace()
            var pairs: [(String, ExactJSONValue)] = []
            if current == "}" {
                advance()
                return .object(pairs)
            }
            while true {
                skipWhitespace()
                guard current == "\"" else {
                    throw ToolError.invalidJSON(OmniL10n.loc("对象键必须为双引号字符串"))
                }
                let key = try parseString()
                skipWhitespace()
                guard current == ":" else {
                    throw ToolError.invalidJSON(OmniL10n.loc("对象键后缺少冒号 ':'"))
                }
                advance()
                let val = try parseValue(depth: depth)
                pairs.append((key, val))
                skipWhitespace()
                if current == "," {
                    advance()
                    continue
                } else if current == "}" {
                    advance()
                    return .object(pairs)
                } else {
                    throw ToolError.invalidJSON(OmniL10n.loc("对象中缺少 ',' 或 '}'"))
                }
            }
        }

        private mutating func parseArray(depth: Int) throws -> ExactJSONValue {
            advance() // '['
            skipWhitespace()
            var items: [ExactJSONValue] = []
            if current == "]" {
                advance()
                return .array(items)
            }
            while true {
                let item = try parseValue(depth: depth)
                items.append(item)
                skipWhitespace()
                if current == "," {
                    advance()
                    continue
                } else if current == "]" {
                    advance()
                    return .array(items)
                } else {
                    throw ToolError.invalidJSON(OmniL10n.loc("数组中缺少 ',' 或 ']'"))
                }
            }
        }

        private mutating func parseString() throws -> String {
            advance() // opening '"'
            var result = ""
            while let ch = current {
                if ch == "\"" {
                    advance()
                    return result
                }
                if ch == "\\" {
                    advance()
                    guard let esc = current else {
                        throw ToolError.invalidJSON(OmniL10n.loc("字符串转义未结束"))
                    }
                    switch esc {
                    case "\"": result.append("\""); advance()
                    case "\\": result.append("\\"); advance()
                    case "/": result.append("/"); advance()
                    case "b": result.append("\u{08}"); advance()
                    case "f": result.append("\u{0C}"); advance()
                    case "n": result.append("\n"); advance()
                    case "r": result.append("\r"); advance()
                    case "t": result.append("\t"); advance()
                    case "u":
                        advance()
                        let high = try readHex4()
                        if (0xD800...0xDBFF).contains(high) {
                            guard current == "\\" else {
                                throw ToolError.invalidJSON(OmniL10n.loc("无效的 Unicode 代理对"))
                            }
                            advance()
                            guard current == "u" else {
                                throw ToolError.invalidJSON(OmniL10n.loc("无效的 Unicode 代理对"))
                            }
                            advance()
                            let low = try readHex4()
                            guard (0xDC00...0xDFFF).contains(low) else {
                                throw ToolError.invalidJSON(OmniL10n.loc("无效的 Unicode 低位代理项"))
                            }
                            let combined = 0x10000 + ((high - 0xD800) << 10) + (low - 0xDC00)
                            guard let scalar = UnicodeScalar(combined) else {
                                throw ToolError.invalidJSON(OmniL10n.loc("无效的 Unicode 码点"))
                            }
                            result.unicodeScalars.append(scalar)
                        } else if let scalar = UnicodeScalar(high) {
                            result.unicodeScalars.append(scalar)
                        } else {
                            throw ToolError.invalidJSON(OmniL10n.loc("无效的 Unicode 转义"))
                        }
                    default:
                        throw ToolError.invalidJSON(OmniL10n.locf("不支持的转义字符 '\\%@'", "\(esc)"))
                    }
                } else if ch.value < 0x20 {
                    throw ToolError.invalidJSON(OmniL10n.loc("字符串包含未转义控制字符"))
                } else {
                    result.unicodeScalars.append(ch)
                    advance()
                }
            }
            throw ToolError.invalidJSON(OmniL10n.loc("字符串缺少闭合引号"))
        }

        private mutating func readHex4() throws -> UInt32 {
            var value: UInt32 = 0
            for _ in 0..<4 {
                guard let ch = current, let digit = hexDigitValue(ch) else {
                    throw ToolError.invalidJSON(OmniL10n.loc("\\u 转义后需要 4 位十六进制字符"))
                }
                value = (value << 4) | digit
                advance()
            }
            return value
        }

        private func hexDigitValue(_ ch: UnicodeScalar) -> UInt32? {
            switch ch.value {
            case 48...57: return ch.value - 48
            case 65...70: return ch.value - 55
            case 97...102: return ch.value - 87
            default: return nil
            }
        }

        private mutating func parseNumberLexeme() throws -> String {
            let start = index
            if current == "-" {
                advance()
            }
            guard let firstDigit = current else {
                throw ToolError.invalidJSON(OmniL10n.loc("数字格式无效"))
            }
            if firstDigit == "0" {
                advance()
                if let next = current, isDigit(next) {
                    throw ToolError.invalidJSON(OmniL10n.loc("JSON 数字不允许前导零"))
                }
            } else if isDigit1to9(firstDigit) {
                while let d = current, isDigit(d) {
                    advance()
                }
            } else {
                throw ToolError.invalidJSON(OmniL10n.loc("数字格式无效"))
            }

            if current == "." {
                advance()
                guard let fracFirst = current, isDigit(fracFirst) else {
                    throw ToolError.invalidJSON(OmniL10n.loc("小数点后缺少数字"))
                }
                while let d = current, isDigit(d) {
                    advance()
                }
            }

            if current == "e" || current == "E" {
                advance()
                if current == "+" || current == "-" {
                    advance()
                }
                guard let expFirst = current, isDigit(expFirst) else {
                    throw ToolError.invalidJSON(OmniL10n.loc("指数部分缺少数字"))
                }
                while let d = current, isDigit(d) {
                    advance()
                }
            }

            return String(scalars[start..<index])
        }

        private mutating func expectLiteral(_ literal: String) throws {
            for expected in literal.unicodeScalars {
                guard current == expected else {
                    throw ToolError.invalidJSON(OmniL10n.locf("期望 '%@'", "\(literal)"))
                }
                advance()
            }
        }

        private mutating func skipWhitespace() {
            while let ch = current, ch == " " || ch == "\t" || ch == "\n" || ch == "\r" {
                advance()
            }
        }

        private mutating func advance() {
            index = scalars.index(after: index)
        }

        private func isDigit(_ ch: UnicodeScalar) -> Bool {
            ch.value >= 48 && ch.value <= 57
        }

        private func isDigit1to9(_ ch: UnicodeScalar) -> Bool {
            ch.value >= 49 && ch.value <= 57
        }
    }

    // MARK: - 2. Base64 & URL

    public static func base64Encode(_ input: String, urlSafe: Bool = false) -> String {
        let encoded = Data(input.utf8).base64EncodedString()
        guard urlSafe else { return encoded }
        return encoded
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    public static func base64Decode(_ input: String) throws -> String {
        var normalized = input
            .filter { !$0.isWhitespace && !$0.isNewline }
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        guard !normalized.isEmpty else {
            throw ToolError.invalidBase64
        }
        let remainder = normalized.count % 4
        if remainder > 0 {
            normalized += String(repeating: "=", count: 4 - remainder)
        }
        guard let data = Data(base64Encoded: normalized),
              let decoded = String(data: data, encoding: .utf8) else {
            throw ToolError.invalidBase64
        }
        return decoded
    }

    public static func urlEncode(_ input: String) -> String {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&+=?")
        return input.addingPercentEncoding(withAllowedCharacters: allowed) ?? input
    }

    public static func urlDecode(_ input: String) throws -> String {
        let plusFixed = input.replacingOccurrences(of: "+", with: " ")
        guard let decoded = plusFixed.removingPercentEncoding else {
            throw ToolError.invalidURLPercentEncoding
        }
        return decoded
    }

    // MARK: - 3. JWT

    public struct DecodedJWT: Equatable, Sendable {
        public let headerJSON: String
        public let payloadJSON: String
        public let signature: String
        public let expiresAt: Date?
        public let isExpired: Bool?
    }

    public static func decodeJWT(_ token: String) throws -> DecodedJWT {
        let parts = token.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3 else {
            throw ToolError.invalidJWT(OmniL10n.loc("JWT 必须包含 Header.Payload.Signature 三段"))
        }

        let headerData = try decodeBase64URLData(String(parts[0]))
        let payloadData = try decodeBase64URLData(String(parts[1]))

        let headerRaw = String(data: headerData, encoding: .utf8) ?? ""
        let payloadRaw = String(data: payloadData, encoding: .utf8) ?? ""

        let headerFormatted = (try? formatJSON(headerRaw)) ?? headerRaw
        let payloadFormatted = (try? formatJSON(payloadRaw)) ?? payloadRaw

        var expiresAt: Date?
        var isExpired: Bool?
        if let json = try? JSONSerialization.jsonObject(with: payloadData) as? [String: Any],
           let expValue = json["exp"] as? TimeInterval {
            let expDate = Date(timeIntervalSince1970: expValue)
            expiresAt = expDate
            isExpired = expDate < Date()
        }

        return DecodedJWT(
            headerJSON: headerFormatted,
            payloadJSON: payloadFormatted,
            signature: String(parts[2]),
            expiresAt: expiresAt,
            isExpired: isExpired
        )
    }

    private static func decodeBase64URLData(_ input: String) throws -> Data {
        var base64 = input
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let mod = base64.count % 4
        if mod > 0 {
            base64 += String(repeating: "=", count: 4 - mod)
        }
        guard let data = Data(base64Encoded: base64) else {
            throw ToolError.invalidJWT(OmniL10n.loc("无法解析 Base64URL 分段"))
        }
        return data
    }

    // MARK: - 4. Timestamp

    public struct TimestampConversion: Equatable, Sendable {
        public let seconds: Int64
        public let milliseconds: Int64
        public let iso8601UTC: String
        public let localFormatted: String
    }

    public static func timestampToDate(_ input: String, timeZone: TimeZone = .current) throws -> TimestampConversion {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let numeric = Double(trimmed), numeric.isFinite else {
            throw ToolError.invalidTimestamp
        }
        // Treat >= 1e11 (~1973 in ms or year 5138 in sec) as milliseconds
        let secondsDouble = abs(numeric) >= 100_000_000_000 ? numeric / 1000.0 : numeric
        guard secondsDouble.isFinite, abs(secondsDouble) <= 8.64e12 else {
            throw ToolError.invalidTimestamp
        }
        let date = Date(timeIntervalSince1970: secondsDouble)
        return formatConversion(for: date, timeZone: timeZone)
    }

    public static func dateToTimestamp(_ input: String, timeZone: TimeZone = .current) throws -> TimestampConversion {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = iso.date(from: trimmed) {
            return formatConversion(for: d, timeZone: timeZone)
        }
        iso.formatOptions = [.withInternetDateTime]
        if let d = iso.date(from: trimmed) {
            return formatConversion(for: d, timeZone: timeZone)
        }

        let patterns = [
            "yyyy-MM-dd HH:mm:ss",
            "yyyy/MM/dd HH:mm:ss",
            "yyyy-MM-dd HH:mm",
            "yyyy-MM-dd"
        ]
        for pattern in patterns {
            let df = DateFormatter()
            df.locale = Locale(identifier: "en_US_POSIX")
            df.timeZone = timeZone
            df.dateFormat = pattern
            if let d = df.date(from: trimmed) {
                return formatConversion(for: d, timeZone: timeZone)
            }
        }
        throw ToolError.invalidDateString
    }

    public static func formatConversion(for date: Date, timeZone: TimeZone = .current) -> TimestampConversion {
        let rawInterval = date.timeIntervalSince1970
        let boundedSeconds = rawInterval.isFinite ? max(-8.64e12, min(8.64e12, rawInterval)) : 0
        let secs = Int64(boundedSeconds.rounded(.towardZero))
        let ms = Int64((boundedSeconds * 1000).rounded(.towardZero))

        let iso = ISO8601DateFormatter()
        iso.timeZone = TimeZone(secondsFromGMT: 0)
        iso.formatOptions = [.withInternetDateTime]

        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = timeZone
        df.dateFormat = "yyyy-MM-dd HH:mm:ss"

        return TimestampConversion(
            seconds: secs,
            milliseconds: ms,
            iso8601UTC: iso.string(from: date),
            localFormatted: df.string(from: date)
        )
    }

    // MARK: - 5. UUID & Password

    public static func generateUUIDs(count: Int = 5, uppercase: Bool = false) -> [String] {
        let bounded = max(1, min(100, count))
        return (0..<bounded).map { _ in
            let id = UUID().uuidString
            return uppercase ? id.uppercased() : id.lowercased()
        }
    }

    public static func generatePassword(
        length: Int = 20,
        includeUppercase: Bool = true,
        includeLowercase: Bool = true,
        includeDigits: Bool = true,
        includeSymbols: Bool = true
    ) -> String {
        let lower = Array("abcdefghijkmnopqrstuvwxyz")
        let upper = Array("ABCDEFGHJKLMNPQRSTUVWXYZ")
        let digits = Array("23456789")
        let symbols = Array("!@#$%^&*-_=+?")

        var pools: [[Character]] = []
        if includeLowercase { pools.append(lower) }
        if includeUppercase { pools.append(upper) }
        if includeDigits { pools.append(digits) }
        if includeSymbols { pools.append(symbols) }
        if pools.isEmpty { pools = [lower, digits] }

        let targetLength = max(4, min(128, length))
        let combined = pools.flatMap { $0 }
        var chars: [Character] = []

        for pool in pools where chars.count < targetLength {
            if let pick = pool.randomElement() {
                chars.append(pick)
            }
        }
        while chars.count < targetLength {
            if let pick = combined.randomElement() {
                chars.append(pick)
            }
        }
        return String(chars.shuffled())
    }

    // MARK: - 6. Hash

    public struct HashDigests: Equatable, Sendable {
        public let md5: String
        public let sha1: String
        public let sha256: String
        public let sha512: String
    }

    public static func computeHashes(_ input: String) -> HashDigests {
        let data = Data(input.utf8)
        return HashDigests(
            md5: hexString(Insecure.MD5.hash(data: data)),
            sha1: hexString(Insecure.SHA1.hash(data: data)),
            sha256: hexString(SHA256.hash(data: data)),
            sha512: hexString(SHA512.hash(data: data))
        )
    }

    private static func hexString<D: Digest>(_ digest: D) -> String {
        digest.map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - 7. Regex

    public struct RegexMatchResult: Equatable, Sendable {
        public let matchIndex: Int
        public let fullMatch: String
        public let rangeLocation: Int
        public let rangeLength: Int
        public let groups: [String]
    }

    public static func evaluateRegex(
        pattern: String,
        text: String,
        caseInsensitive: Bool = false,
        multiline: Bool = false
    ) throws -> [RegexMatchResult] {
        var options: NSRegularExpression.Options = []
        if caseInsensitive { options.insert(.caseInsensitive) }
        if multiline { options.insert(.anchorsMatchLines) }

        let regex: NSRegularExpression
        do {
            regex = try NSRegularExpression(pattern: pattern, options: options)
        } catch {
            throw ToolError.invalidRegex(error.localizedDescription)
        }

        let nsText = text as NSString
        let matches = regex.matches(in: text, options: [], range: NSRange(location: 0, length: nsText.length))
        return matches.enumerated().map { idx, match in
            var groups: [String] = []
            if match.numberOfRanges > 1 {
                for g in 1..<match.numberOfRanges {
                    let r = match.range(at: g)
                    groups.append(r.location != NSNotFound ? nsText.substring(with: r) : "")
                }
            }
            let charLoc: Int
            let charLen: Int
            let fullMatch: String
            if let swiftRange = Range(match.range, in: text) {
                charLoc = text.distance(from: text.startIndex, to: swiftRange.lowerBound)
                charLen = text.distance(from: swiftRange.lowerBound, to: swiftRange.upperBound)
                fullMatch = String(text[swiftRange])
            } else {
                charLoc = match.range.location
                charLen = match.range.length
                fullMatch = nsText.substring(with: match.range)
            }
            return RegexMatchResult(
                matchIndex: idx + 1,
                fullMatch: fullMatch,
                rangeLocation: charLoc,
                rangeLength: charLen,
                groups: groups
            )
        }
    }

    // MARK: - 8. Diff

    public enum DiffKind: Equatable, Sendable {
        case unchanged
        case added
        case removed
    }

    public struct DiffLine: Identifiable, Equatable, Sendable {
        public let id: Int
        public let kind: DiffKind
        public let leftLineNumber: Int?
        public let rightLineNumber: Int?
        public let content: String
    }

    public static func diffLines(left: String, right: String) -> [DiffLine] {
        let leftLines = left.components(separatedBy: "\n")
        let rightLines = right.components(separatedBy: "\n")
        let m = leftLines.count
        let n = rightLines.count

        // Guard against extreme inputs with fallback simple diff if huge
        if m * n > 250_000 {
            var fallback: [DiffLine] = []
            var nextId = 0
            for (i, line) in leftLines.enumerated() {
                fallback.append(DiffLine(id: nextId, kind: .removed, leftLineNumber: i + 1, rightLineNumber: nil, content: line))
                nextId += 1
            }
            for (j, line) in rightLines.enumerated() {
                fallback.append(DiffLine(id: nextId, kind: .added, leftLineNumber: nil, rightLineNumber: j + 1, content: line))
                nextId += 1
            }
            return fallback
        }

        var dp = Array(repeating: Array(repeating: 0, count: n + 1), count: m + 1)
        for i in stride(from: m - 1, through: 0, by: -1) {
            for j in stride(from: n - 1, through: 0, by: -1) {
                if leftLines[i] == rightLines[j] {
                    dp[i][j] = dp[i + 1][j + 1] + 1
                } else {
                    dp[i][j] = max(dp[i + 1][j], dp[i][j + 1])
                }
            }
        }

        var output: [DiffLine] = []
        var i = 0
        var j = 0
        var idx = 0
        while i < m && j < n {
            if leftLines[i] == rightLines[j] {
                output.append(DiffLine(id: idx, kind: .unchanged, leftLineNumber: i + 1, rightLineNumber: j + 1, content: leftLines[i]))
                i += 1
                j += 1
            } else if dp[i + 1][j] >= dp[i][j + 1] {
                output.append(DiffLine(id: idx, kind: .removed, leftLineNumber: i + 1, rightLineNumber: nil, content: leftLines[i]))
                i += 1
            } else {
                output.append(DiffLine(id: idx, kind: .added, leftLineNumber: nil, rightLineNumber: j + 1, content: rightLines[j]))
                j += 1
            }
            idx += 1
        }
        while i < m {
            output.append(DiffLine(id: idx, kind: .removed, leftLineNumber: i + 1, rightLineNumber: nil, content: leftLines[i]))
            i += 1
            idx += 1
        }
        while j < n {
            output.append(DiffLine(id: idx, kind: .added, leftLineNumber: nil, rightLineNumber: j + 1, content: rightLines[j]))
            j += 1
            idx += 1
        }
        return output
    }

    // MARK: - 9. Cron

    public struct CronExplanation: Equatable, Sendable {
        public let summary: String
        public let nextRuns: [Date]
    }

    public static func explainCron(_ expression: String, from startDate: Date = Date(), count: Int = 5) throws -> CronExplanation {
        let fields = expression.trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
        guard fields.count == 5 else {
            throw ToolError.invalidCron(OmniL10n.loc("需要 5 个字段：分 时 日 月 周"))
        }

        let minutes = try parseCronField(fields[0], min: 0, max: 59)
        let hours = try parseCronField(fields[1], min: 0, max: 23)
        let days = try parseCronField(fields[2], min: 1, max: 31)
        let months = try parseCronField(fields[3], min: 1, max: 12)
        let weekdays = try parseCronField(fields[4], min: 0, max: 7).map { $0 == 7 ? 0 : $0 }
        let weekdaySet = Set(weekdays)

        let summary = buildCronSummary(fields: fields)

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .current

        // Start on next whole minute
        let truncated = calendar.dateInterval(of: .minute, for: startDate)?.start ?? startDate
        var candidate = truncated.addingTimeInterval(60)

        var runs: [Date] = []
        let dayIsWildcard = fields[2] == "*"
        let weekdayIsWildcard = fields[4] == "*"

        // Search up to 8 years ahead (covers leap-year Feb 29 cycles; skips non-matching months/days/hours cleanly)
        let horizonDate = calendar.date(byAdding: .year, value: 8, to: startDate) ?? startDate.addingTimeInterval(8 * 366 * 86400)
        let maxLoops = 60_000
        var loops = 0

        while runs.count < count && candidate <= horizonDate && loops < maxLoops {
            loops += 1
            let comps = calendar.dateComponents([.month, .day, .weekday, .hour, .minute], from: candidate)
            guard let m = comps.month, let d = comps.day, let wd = comps.weekday, let h = comps.hour, let minVal = comps.minute else {
                break
            }
            let cronWeekday = wd - 1 // Calendar: 1=Sunday..7=Saturday -> Cron: 0=Sunday..6=Saturday

            if !months.contains(m) {
                // Advance to next day at 00:00
                candidate = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: candidate)) ?? candidate.addingTimeInterval(86400)
                continue
            }

            let dayMatch: Bool
            if dayIsWildcard && weekdayIsWildcard {
                dayMatch = true
            } else if dayIsWildcard {
                dayMatch = weekdaySet.contains(cronWeekday)
            } else if weekdayIsWildcard {
                dayMatch = days.contains(d)
            } else {
                dayMatch = days.contains(d) || weekdaySet.contains(cronWeekday)
            }

            if !dayMatch {
                candidate = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: candidate)) ?? candidate.addingTimeInterval(86400)
                continue
            }

            if !hours.contains(h) {
                candidate = candidate.addingTimeInterval(TimeInterval((60 - minVal) * 60))
                continue
            }

            if minutes.contains(minVal) {
                runs.append(candidate)
            }

            candidate = candidate.addingTimeInterval(60)
        }

        return CronExplanation(summary: summary, nextRuns: runs)
    }

    private static func parseCronField(_ field: String, min: Int, max: Int) throws -> Set<Int> {
        var values = Set<Int>()
        for segment in field.split(separator: ",", omittingEmptySubsequences: false) {
            let part = String(segment)
            guard !part.isEmpty else {
                throw ToolError.invalidCron(OmniL10n.locf("空字段段: %@", "\(field)"))
            }
            let stepParts = part.split(separator: "/", omittingEmptySubsequences: false)
            guard stepParts.count <= 2 else { throw ToolError.invalidCron(OmniL10n.locf("字段语法错误: %@", "\(part)")) }

            let step: Int
            if stepParts.count == 2 {
                guard let s = Int(stepParts[1]), s > 0 else {
                    throw ToolError.invalidCron(OmniL10n.locf("步长无效: %@", "\(part)"))
                }
                step = s
            } else {
                step = 1
            }

            let rangeToken = String(stepParts[0])
            if rangeToken == "*" {
                for v in stride(from: min, through: max, by: step) {
                    values.insert(v)
                }
            } else if rangeToken.contains("-") {
                let bounds = rangeToken.split(separator: "-", omittingEmptySubsequences: false)
                guard bounds.count == 2,
                      let start = Int(bounds[0]),
                      let end = Int(bounds[1]),
                      start >= min, end <= max, start <= end else {
                    throw ToolError.invalidCron(OmniL10n.locf("范围无效: %@", "\(part)"))
                }
                for v in stride(from: start, through: end, by: step) {
                    values.insert(v)
                }
            } else {
                guard let exact = Int(rangeToken), exact >= min, exact <= max else {
                    throw ToolError.invalidCron(OmniL10n.locf("数值越界: %@", "\(part)"))
                }
                if stepParts.count == 2 {
                    for v in stride(from: exact, through: max, by: step) {
                        values.insert(v)
                    }
                } else {
                    values.insert(exact)
                }
            }
        }
        guard !values.isEmpty else {
            throw ToolError.invalidCron(OmniL10n.locf("空字段: %@", "\(field)"))
        }
        return values
    }

    private static func buildCronSummary(fields: [String]) -> String {
        let minF = fields[0], hourF = fields[1], dayF = fields[2], monthF = fields[3], weekF = fields[4]
        var parts: [String] = []
        if monthF != "*" { parts.append(OmniL10n.locf("第 %@ 月", "\(monthF)")) }
        if dayF != "*" { parts.append(OmniL10n.locf("每月 %@ 日", "\(dayF)")) }
        if weekF != "*" { parts.append(OmniL10n.locf("周 %@", "\(weekF)")) }
        if hourF == "*" && minF.hasPrefix("*/") {
            parts.append(OmniL10n.locf("每隔 %@ 分钟", "\(minF.dropFirst(2))"))
        } else if hourF == "*" && minF == "*" {
            parts.append(OmniL10n.loc("每分钟"))
        } else if hourF.hasPrefix("*/") && minF == "0" {
            parts.append(OmniL10n.locf("每隔 %@ 小时整点", "\(hourF.dropFirst(2))"))
        } else {
            let hStr = hourF == "*" ? OmniL10n.loc("每小时") : OmniL10n.locf("%@ 点", "\(hourF)")
            let mStr = minF == "*" ? OmniL10n.loc("每分钟") : OmniL10n.locf("%@ 分", "\(minF)")
            parts.append("\(hStr) \(mStr)")
        }
        return parts.joined(separator: " · ") + OmniL10n.loc(" 执行")
    }

    // MARK: - Extended Utilities (HTML, Unicode, JSON Escape, HMAC, File Hash, NanoID, Claims, Regex Replace)

    public static func htmlEntityEncode(_ input: String) -> String {
        input
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&#39;")
    }

    public static func htmlEntityDecode(_ input: String) -> String {
        var result = input
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&nbsp;", with: " ")

        if let numRegex = try? NSRegularExpression(pattern: #"&#(?:([0-9]{1,7})|[xX]([0-9a-fA-F]{1,6}));"#) {
            let nsResult = result as NSString
            let matches = numRegex.matches(in: result, range: NSRange(location: 0, length: nsResult.length))
            for match in matches.reversed() {
                var codePoint: UInt32?
                let decRange = match.range(at: 1)
                let hexRange = match.range(at: 2)
                if decRange.location != NSNotFound {
                    codePoint = UInt32(nsResult.substring(with: decRange))
                } else if hexRange.location != NSNotFound {
                    codePoint = UInt32(nsResult.substring(with: hexRange), radix: 16)
                }
                if let cp = codePoint, let scalar = UnicodeScalar(cp),
                   let swiftRange = Range(match.range, in: result) {
                    result.replaceSubrange(swiftRange, with: String(scalar))
                }
            }
        }

        return result.replacingOccurrences(of: "&amp;", with: "&")
    }

    public static func unicodeEscape(_ input: String) -> String {
        var out = ""
        for scalar in input.unicodeScalars {
            if scalar.value >= 0x20 && scalar.value <= 0x7E {
                out.append(Character(scalar))
            } else if scalar.value <= 0xFFFF {
                out += String(format: "\\u%04X", scalar.value)
            } else {
                // UTF-16 surrogate pair
                let adjusted = scalar.value - 0x10000
                let lead = 0xD800 + (adjusted >> 10)
                let trail = 0xDC00 + (adjusted & 0x3FF)
                out += String(format: "\\u%04X\\u%04X", lead, trail)
            }
        }
        return out
    }

    public static func unicodeUnescape(_ input: String) -> String {
        let mutable = NSMutableString(string: input)
        CFStringTransform(mutable, nil, "Any-Hex/Java" as CFString, true)
        return mutable as String
    }

    public static func jsonEscape(_ input: String) -> String {
        guard let data = try? JSONEncoder().encode(input),
              let str = String(data: data, encoding: .utf8) else {
            return input
        }
        return str
    }

    public static func jsonUnescape(_ input: String) throws -> String {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let isQuoted = trimmed.count >= 2 && trimmed.hasPrefix("\"") && trimmed.hasSuffix("\"")
        let candidate = isQuoted ? trimmed : input
        if isQuoted {
            guard let data = candidate.data(using: .utf8) else {
                throw ToolError.invalidJSON(OmniL10n.loc("无法读取 UTF-8"))
            }
            do {
                return try JSONDecoder().decode(String.self, from: data)
            } catch {
                throw ToolError.invalidJSON(error.localizedDescription)
            }
        }
        guard let jsonEncoded = try? JSONEncoder().encode(candidate),
              let wrappedStr = String(data: jsonEncoded, encoding: .utf8) else {
            throw ToolError.invalidJSON(OmniL10n.loc("转义字符串解析失败"))
        }
        _ = wrappedStr
        // Unquoted escaped text such as line1\nline2 -> interpret JSON escape sequences
        let manualWrapped = "\"\(candidate.replacingOccurrences(of: "\"", with: "\\\""))\""
        guard let manualData = manualWrapped.data(using: .utf8) else {
            throw ToolError.invalidJSON(OmniL10n.loc("无法读取 UTF-8"))
        }
        do {
            return try JSONDecoder().decode(String.self, from: manualData)
        } catch {
            throw ToolError.invalidJSON(error.localizedDescription)
        }
    }

    public static func computeHMACSHA256(message: String, key: String) -> String {
        let symKey = SymmetricKey(data: Data(key.utf8))
        let auth = HMAC<SHA256>.authenticationCode(for: Data(message.utf8), using: symKey)
        return auth.map { String(format: "%02x", $0) }.joined()
    }

    public static func computeFileHashes(url: URL) throws -> HashDigests {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }

        var md5 = Insecure.MD5()
        var sha1 = Insecure.SHA1()
        var sha256 = SHA256()
        var sha512 = SHA512()

        let chunkSize = 1_048_576
        while true {
            let chunk = try handle.read(upToCount: chunkSize) ?? Data()
            if chunk.isEmpty { break }
            md5.update(data: chunk)
            sha1.update(data: chunk)
            sha256.update(data: chunk)
            sha512.update(data: chunk)
        }

        return HashDigests(
            md5: hexString(md5.finalize()),
            sha1: hexString(sha1.finalize()),
            sha256: hexString(sha256.finalize()),
            sha512: hexString(sha512.finalize())
        )
    }

    public static func generateNanoIDs(count: Int = 5, length: Int = 21) -> [String] {
        let alphabet = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZ_abcdefghijklmnopqrstuvwxyz-")
        let boundedCount = max(1, min(50, count))
        let boundedLen = max(6, min(64, length))
        return (0..<boundedCount).map { _ in
            String((0..<boundedLen).compactMap { _ in alphabet.randomElement() })
        }
    }

    public static func passwordStrengthScore(_ password: String) -> (score: Int, label: String) {
        var score = 0
        if password.count >= 8 { score += 1 }
        if password.count >= 14 { score += 1 }
        if password.contains(where: \.isUppercase) && password.contains(where: \.isLowercase) { score += 1 }
        if password.contains(where: \.isNumber) { score += 1 }
        if password.contains(where: { !$0.isLetter && !$0.isNumber }) { score += 1 }

        switch score {
        case 0...1: return (score, OmniL10n.loc("较弱"))
        case 2...3: return (score, OmniL10n.loc("中等"))
        case 4: return (score, OmniL10n.loc("强"))
        default: return (score, OmniL10n.loc("极强"))
        }
    }

    public static func regexReplace(
        pattern: String,
        text: String,
        replacement: String,
        caseInsensitive: Bool = false,
        multiline: Bool = false
    ) throws -> String {
        var options: NSRegularExpression.Options = []
        if caseInsensitive { options.insert(.caseInsensitive) }
        if multiline { options.insert(.anchorsMatchLines) }
        let regex: NSRegularExpression
        do {
            regex = try NSRegularExpression(pattern: pattern, options: options)
        } catch {
            throw ToolError.invalidRegex(error.localizedDescription)
        }
        let range = NSRange(location: 0, length: (text as NSString).length)
        return regex.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: replacement)
    }

    public static func relativeTimeDescription(from date: Date, now: Date = Date()) -> String {
        let delta = now.timeIntervalSince(date)
        let absDelta = abs(delta)
        let suffix = delta >= 0 ? OmniL10n.loc("前") : OmniL10n.loc("后")
        if absDelta < 60 { return OmniL10n.loc("刚刚") }
        if absDelta < 3600 { return OmniL10n.locf("%@ 分钟%@", "\(Int(absDelta / 60))", "\(suffix)") }
        if absDelta < 86400 { return OmniL10n.locf("%@ 小时%@", "\(Int(absDelta / 3600))", "\(suffix)") }
        return OmniL10n.locf("%@ 天%@", "\(Int(absDelta / 86400))", "\(suffix)")
    }

    public struct JWTClaimRow: Identifiable, Equatable, Sendable {
        public let id: String
        public let key: String
        public let value: String
        public let note: String?
    }

    public static func extractJWTClaims(_ token: String, timeZone: TimeZone = .current) -> [JWTClaimRow] {
        let parts = token.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3,
              let data = try? decodeBase64URLData(String(parts[1])),
              let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return []
        }

        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = timeZone
        df.dateFormat = "yyyy-MM-dd HH:mm:ss"

        let timeKeys = Set(["exp", "iat", "nbf", "auth_time"])
        return dict.keys.sorted().map { key in
            let raw = dict[key]!
            var note: String?
            if timeKeys.contains(key), let num = raw as? TimeInterval {
                note = df.string(from: Date(timeIntervalSince1970: num))
            }
            return JWTClaimRow(id: key, key: key, value: formatJSONScalarOrContainer(raw), note: note)
        }
    }

    private static func formatJSONScalarOrContainer(_ raw: Any) -> String {
        if raw is NSNull { return "null" }
        if let n = raw as? NSNumber {
            if CFGetTypeID(n) == CFBooleanGetTypeID() {
                return n.boolValue ? "true" : "false"
            }
            return n.stringValue
        }
        if let s = raw as? String { return s }
        if JSONSerialization.isValidJSONObject(raw),
           let data = try? JSONSerialization.data(withJSONObject: raw, options: [.sortedKeys]),
           let json = String(data: data, encoding: .utf8) {
            return json
        }
        return "\(raw)"
    }
}
