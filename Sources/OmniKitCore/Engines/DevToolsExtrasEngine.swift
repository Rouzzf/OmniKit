import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum DevToolsExtrasEngine {
    // MARK: - 1. Number Base Converter

    public struct NumberBaseResult: Equatable, Sendable {
        public let binary: String
        public let octal: String
        public let decimal: String
        public let hex: String
        public let asciiPreview: String
    }

    public static func convertNumberBase(_ input: String, fromBase: Int) -> NumberBaseResult? {
        guard (2...36).contains(fromBase) else { return nil }
        var cleaned = input
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "_", with: "")
            .replacingOccurrences(of: " ", with: "")
        guard !cleaned.isEmpty else { return nil }

        if fromBase == 16 && (cleaned.hasPrefix("0x") || cleaned.hasPrefix("0X")) {
            cleaned = String(cleaned.dropFirst(2))
        } else if fromBase == 2 && (cleaned.hasPrefix("0b") || cleaned.hasPrefix("0B")) {
            cleaned = String(cleaned.dropFirst(2))
        } else if fromBase == 8 && (cleaned.hasPrefix("0o") || cleaned.hasPrefix("0O")) {
            cleaned = String(cleaned.dropFirst(2))
        }
        guard !cleaned.isEmpty else { return nil }

        if let signed = Int64(cleaned, radix: fromBase) {
            let uval = UInt64(bitPattern: signed)
            let ascii: String
            if signed >= 32 && signed <= 126, let scalar = UnicodeScalar(Int(signed)) {
                ascii = String(Character(scalar))
            } else {
                ascii = "—"
            }
            return NumberBaseResult(
                binary: String(uval, radix: 2),
                octal: String(uval, radix: 8),
                decimal: String(signed),
                hex: "0x" + String(uval, radix: 16, uppercase: true),
                asciiPreview: ascii
            )
        }

        if let uval = UInt64(cleaned, radix: fromBase) {
            let ascii: String
            if uval >= 32 && uval <= 126, let scalar = UnicodeScalar(UInt32(uval)) {
                ascii = String(Character(scalar))
            } else {
                ascii = "—"
            }
            return NumberBaseResult(
                binary: String(uval, radix: 2),
                octal: String(uval, radix: 8),
                decimal: String(uval),
                hex: "0x" + String(uval, radix: 16, uppercase: true),
                asciiPreview: ascii
            )
        }

        return nil
    }

    // MARK: - 2. Format Converter (JSON <-> YAML <-> Properties)

    public enum ConfigFormat: String, CaseIterable, Identifiable, Sendable {
        case json = "JSON"
        case yaml = "YAML"
        case properties = "Properties"
        public var id: String { rawValue }
    }

    public static func convertConfig(_ input: String, from source: ConfigFormat, to target: ConfigFormat) throws -> String {
        if source == target { return input }

        let object: Any
        switch source {
        case .json:
            guard let data = input.data(using: .utf8) else {
                throw DevToolsEngine.ToolError.invalidJSON(OmniL10n.loc("无法读取 UTF-8"))
            }
            object = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        case .yaml:
            object = parseYAMLObject(input)
        case .properties:
            object = parsePropertiesObject(input)
        }

        switch target {
        case .json:
            let data = try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys, .fragmentsAllowed])
            return String(data: data, encoding: .utf8) ?? "{}"
        case .yaml:
            return serializeYAML(object, indent: 0)
        case .properties:
            var lines: [String] = []
            flattenProperties(object, prefix: "", into: &lines)
            return lines.sorted().joined(separator: "\n")
        }
    }

    private static func normalizeNewlines(_ text: String) -> String {
        text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
    }

    private static func parsePropertiesObject(_ text: String) -> [String: Any] {
        var root: [String: Any] = [:]
        for line in normalizeNewlines(text).components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty, !trimmed.hasPrefix("#"), !trimmed.hasPrefix("!") else { continue }
            let eqIdx = trimmed.firstIndex(of: "=")
            let colonIdx = trimmed.firstIndex(of: ":")
            let sepIdx: String.Index?
            switch (eqIdx, colonIdx) {
            case let (e?, c?): sepIdx = min(e, c)
            case let (e?, nil): sepIdx = e
            case let (nil, c?): sepIdx = c
            case (nil, nil): sepIdx = nil
            }
            guard let eq = sepIdx else { continue }
            let key = String(trimmed[..<eq]).trimmingCharacters(in: .whitespaces)
            let rawVal = String(trimmed[trimmed.index(after: eq)...]).trimmingCharacters(in: .whitespaces)
            let val = parseScalar(rawVal)
            insertNested(keyPath: key.split(separator: ".").map(String.init), value: val, into: &root)
        }
        return root
    }

    private static func insertNested(keyPath: [String], value: Any, into dict: inout [String: Any]) {
        guard let first = keyPath.first else { return }
        if keyPath.count == 1 {
            dict[first] = value
        } else {
            var child = (dict[first] as? [String: Any]) ?? [:]
            insertNested(keyPath: Array(keyPath.dropFirst()), value: value, into: &child)
            dict[first] = child
        }
    }

    private static func flattenProperties(_ object: Any, prefix: String, into lines: inout [String]) {
        if let dict = object as? [String: Any] {
            for key in dict.keys.sorted() {
                let nextPrefix = prefix.isEmpty ? key : "\(prefix).\(key)"
                flattenProperties(dict[key]!, prefix: nextPrefix, into: &lines)
            }
        } else if let arr = object as? [Any] {
            for (idx, item) in arr.enumerated() {
                flattenProperties(item, prefix: "\(prefix)[\(idx)]", into: &lines)
            }
        } else {
            let formatted: String
            if object is NSNull {
                formatted = "null"
            } else if let n = object as? NSNumber {
                formatted = (CFGetTypeID(n) == CFBooleanGetTypeID()) ? (n.boolValue ? "true" : "false") : n.stringValue
            } else {
                formatted = "\(object)"
            }
            lines.append("\(prefix)=\(formatted)")
        }
    }

    private static func serializeYAML(_ object: Any, indent: Int) -> String {
        let pad = String(repeating: "  ", count: indent)
        if let dict = object as? [String: Any] {
            if dict.isEmpty { return "\(pad){}" }
            var out: [String] = []
            for key in dict.keys.sorted() {
                let val = dict[key]!
                if let subDict = val as? [String: Any] {
                    if subDict.isEmpty {
                        out.append("\(pad)\(key): {}")
                    } else {
                        out.append("\(pad)\(key):")
                        out.append(serializeYAML(subDict, indent: indent + 1))
                    }
                } else if let subArr = val as? [Any] {
                    if subArr.isEmpty {
                        out.append("\(pad)\(key): []")
                    } else {
                        out.append("\(pad)\(key):")
                        out.append(serializeYAML(subArr, indent: indent + 1))
                    }
                } else {
                    out.append("\(pad)\(key): \(yamlScalar(val))")
                }
            }
            return out.joined(separator: "\n")
        } else if let arr = object as? [Any] {
            if arr.isEmpty { return "\(pad)[]" }
            var out: [String] = []
            for item in arr {
                if let subDict = item as? [String: Any] {
                    if subDict.isEmpty {
                        out.append("\(pad)- {}")
                    } else {
                        out.append("\(pad)-")
                        out.append(serializeYAML(subDict, indent: indent + 1))
                    }
                } else if let subArr = item as? [Any] {
                    if subArr.isEmpty {
                        out.append("\(pad)- []")
                    } else {
                        out.append("\(pad)-")
                        out.append(serializeYAML(subArr, indent: indent + 1))
                    }
                } else {
                    out.append("\(pad)- \(yamlScalar(item))")
                }
            }
            return out.joined(separator: "\n")
        }
        return "\(pad)\(yamlScalar(object))"
    }

    private static func yamlScalar(_ value: Any) -> String {
        if value is NSNull { return "null" }
        if let n = value as? NSNumber {
            if CFGetTypeID(n) == CFBooleanGetTypeID() {
                return n.boolValue ? "true" : "false"
            }
            return n.stringValue
        }
        if let b = value as? Bool { return b ? "true" : "false" }
        let str = String(describing: value)
        let lower = str.lowercased()
        let isReservedLiteral = lower == "true" || lower == "false" || lower == "null" || lower == "~"
            || lower == "yes" || lower == "no" || Double(str) != nil
        if str.isEmpty
            || isReservedLiteral
            || str.contains(":")
            || str.contains("#")
            || str.contains("\n")
            || str.contains("\"")
            || str.contains("\\")
            || str.hasPrefix(" ")
            || str.hasSuffix(" ") {
            let escaped = str
                .replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\"", with: "\\\"")
                .replacingOccurrences(of: "\n", with: "\\n")
            return "\"\(escaped)\""
        }
        return str
    }

    private static func stripUnquotedYAMLComment(_ text: String) -> String {
        var inSingle = false
        var inDouble = false
        var escaped = false
        for idx in text.indices {
            let ch = text[idx]
            if escaped {
                escaped = false
                continue
            }
            if ch == "\\" && inDouble {
                escaped = true
                continue
            }
            if ch == "'" && !inDouble {
                inSingle.toggle()
            } else if ch == "\"" && !inSingle {
                inDouble.toggle()
            } else if ch == "#" && !inSingle && !inDouble {
                if idx == text.startIndex || text[text.index(before: idx)].isWhitespace {
                    return String(text[..<idx]).trimmingCharacters(in: .whitespaces)
                }
            }
        }
        return text.trimmingCharacters(in: .whitespaces)
    }

    private static func parseYAMLObject(_ yaml: String) -> Any {
        let rawLines = normalizeNewlines(yaml).components(separatedBy: "\n").compactMap { line -> (indent: Int, content: String)? in
            let cleaned = stripUnquotedYAMLComment(line)
            guard !cleaned.isEmpty else { return nil }
            let indent = line.prefix { $0 == " " }.count
            return (indent, cleaned)
        }
        var index = 0
        return parseYAMLBlock(lines: rawLines, index: &index, baseIndent: 0) ?? [:]
    }

    private static func parseYAMLBlock(lines: [(indent: Int, content: String)], index: inout Int, baseIndent: Int, depth: Int = 0) -> Any? {
        guard depth <= 128, index < lines.count else { return nil }
        if lines[index].content.hasPrefix("- ") || lines[index].content == "-" {
            var arr: [Any] = []
            let listIndent = lines[index].indent
            while index < lines.count && lines[index].indent == listIndent && (lines[index].content.hasPrefix("- ") || lines[index].content == "-") {
                let itemText = lines[index].content == "-" ? "" : String(lines[index].content.dropFirst(2)).trimmingCharacters(in: .whitespaces)
                index += 1
                if itemText.isEmpty, index < lines.count, lines[index].indent > listIndent {
                    if let nested = parseYAMLBlock(lines: lines, index: &index, baseIndent: lines[index].indent, depth: depth + 1) {
                        arr.append(nested)
                    }
                } else if !itemText.hasPrefix("\""), !itemText.hasPrefix("'"), let colonRange = itemText.range(of: ": ") ?? (itemText.hasSuffix(":") ? itemText.index(before: itemText.endIndex)..<itemText.endIndex : nil) {
                    var itemDict: [String: Any] = [:]
                    let k = String(itemText[..<colonRange.lowerBound]).trimmingCharacters(in: .whitespaces)
                    let v = String(itemText[colonRange.upperBound...]).trimmingCharacters(in: .whitespaces)
                    if v.isEmpty {
                        if index < lines.count && lines[index].indent > listIndent {
                            itemDict[k] = parseYAMLBlock(lines: lines, index: &index, baseIndent: lines[index].indent, depth: depth + 1) ?? [:]
                        } else {
                            itemDict[k] = NSNull()
                        }
                    } else {
                        itemDict[k] = parseScalar(v)
                    }
                    if index < lines.count && lines[index].indent > listIndent,
                       let extra = parseYAMLBlock(lines: lines, index: &index, baseIndent: lines[index].indent, depth: depth + 1) as? [String: Any] {
                        for (ek, ev) in extra {
                            itemDict[ek] = ev
                        }
                    }
                    arr.append(itemDict)
                } else if itemText == "{}" {
                    arr.append([String: Any]())
                } else if itemText == "[]" {
                    arr.append([Any]())
                } else {
                    arr.append(parseScalar(itemText))
                }
            }
            return arr
        }

        var dict: [String: Any] = [:]
        let mapIndent = lines[index].indent
        while index < lines.count && lines[index].indent >= mapIndent {
            if lines[index].indent > mapIndent { break }
            if lines[index].content.hasPrefix("- ") || lines[index].content == "-" { break }
            let line = lines[index].content
            guard let colon = line.firstIndex(of: ":") else {
                index += 1
                continue
            }
            let key = String(line[..<colon]).trimmingCharacters(in: .whitespaces)
            let rest = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            index += 1
            if rest.isEmpty {
                if index < lines.count && (lines[index].indent > mapIndent || (lines[index].indent == mapIndent && (lines[index].content.hasPrefix("- ") || lines[index].content == "-"))) {
                    dict[key] = parseYAMLBlock(lines: lines, index: &index, baseIndent: lines[index].indent, depth: depth + 1) ?? [:]
                } else {
                    dict[key] = NSNull()
                }
            } else if rest == "{}" {
                dict[key] = [String: Any]()
            } else if rest == "[]" {
                dict[key] = [Any]()
            } else {
                dict[key] = parseScalar(rest)
            }
        }
        return dict
    }

    private static func parseScalar(_ raw: String) -> Any {
        var s = raw.trimmingCharacters(in: .whitespaces)
        if (s.hasPrefix("\"") && s.hasSuffix("\"") && s.count >= 2) || (s.hasPrefix("'") && s.hasSuffix("'") && s.count >= 2) {
            s = String(s.dropFirst().dropLast())
            return s
        }
        if s == "true" { return true }
        if s == "false" { return false }
        if s == "null" || s == "~" { return NSNull() }
        if let i = Int(s) { return i }
        if let d = Double(s), d.isFinite { return d }
        return s
    }

    // MARK: - 3. Text Transform & Stats

    public struct TextStats: Equatable, Sendable {
        public let totalChars: Int
        public let nonWhitespaceChars: Int
        public let words: Int
        public let lines: Int
        public let cjkChars: Int
        public let utf8Bytes: Int
    }

    public enum TextCaseStyle: String, CaseIterable, Identifiable, Sendable {
        case camelCase = "camelCase"
        case pascalCase = "PascalCase"
        case snakeCase = "snake_case"
        case kebabCase = "kebab-case"
        case upperSnake = "UPPER_SNAKE"
        case titleCase = "Title Case"
        case upperCase = "UPPERCASE"
        case lowerCase = "lowercase"

        public var id: String { rawValue }
    }

    public static func analyzeText(_ text: String) -> TextStats {
        let total = text.count
        let nonWS = text.filter { !$0.isWhitespace && !$0.isNewline }.count
        let normalized = normalizeNewlines(text)
        let lines = normalized.isEmpty ? 0 : normalized.components(separatedBy: "\n").count
        let words = text.split { $0.isWhitespace || $0.isNewline }.count
        let cjk = text.unicodeScalars.filter { scalar in
            (0x4E00...0x9FFF).contains(scalar.value)
        }.count
        let bytes = text.utf8.count
        return TextStats(totalChars: total, nonWhitespaceChars: nonWS, words: words, lines: lines, cjkChars: cjk, utf8Bytes: bytes)
    }

    public static func transformCase(_ text: String, style: TextCaseStyle) -> String {
        switch style {
        case .upperCase: return text.uppercased()
        case .lowerCase: return text.lowercased()
        case .titleCase: return text.capitalized
        case .camelCase, .pascalCase, .snakeCase, .kebabCase, .upperSnake:
            let tokens = splitIdentifierWords(text)
            guard !tokens.isEmpty else { return text }
            switch style {
            case .camelCase:
                return tokens.enumerated().map { idx, w in idx == 0 ? w.lowercased() : w.capitalized }.joined()
            case .pascalCase:
                return tokens.map { $0.capitalized }.joined()
            case .snakeCase:
                return tokens.map { $0.lowercased() }.joined(separator: "_")
            case .kebabCase:
                return tokens.map { $0.lowercased() }.joined(separator: "-")
            case .upperSnake:
                return tokens.map { $0.uppercased() }.joined(separator: "_")
            default:
                return text
            }
        }
    }

    private static func splitIdentifierWords(_ text: String) -> [String] {
        let chars = Array(text)
        var spaced = ""
        for i in chars.indices {
            let ch = chars[i]
            if ch.isUppercase && i > 0 {
                let prev = chars[i - 1]
                let nextIsLower = (i + 1 < chars.count) && chars[i + 1].isLowercase
                if prev.isLowercase || prev.isNumber || (prev.isUppercase && nextIsLower) {
                    spaced.append(" ")
                }
            }
            if ch.isLetter || ch.isNumber {
                spaced.append(ch)
            } else {
                spaced.append(" ")
            }
        }
        return spaced.split(whereSeparator: \.isWhitespace).map(String.init)
    }

    public static func deduplicateLines(_ text: String) -> String {
        var seen = Set<String>()
        var result: [String] = []
        for line in normalizeNewlines(text).components(separatedBy: "\n") {
            if seen.insert(line).inserted {
                result.append(line)
            }
        }
        return result.joined(separator: "\n")
    }

    public static func sortLines(_ text: String, ascending: Bool = true) -> String {
        let lines = normalizeNewlines(text).components(separatedBy: "\n")
        let sorted = lines.sorted { ascending ? $0 < $1 : $0 > $1 }
        return sorted.joined(separator: "\n")
    }

    public static func removeEmptyLines(_ text: String) -> String {
        normalizeNewlines(text).components(separatedBy: "\n")
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            .joined(separator: "\n")
    }

    // MARK: - 4. Color Lab & Scale Generator

    public struct ColorScaleStep: Identifiable, Equatable, Sendable {
        public let id: Int
        public let weight: Int
        public let hex: String
    }

    public struct ColorLabInfo: Equatable, Sendable {
        public let hex: String
        public let rgb: String
        public let hsl: String
        public let swiftUI: String
        public let cssVar: String
        public let contrastWhite: Double
        public let contrastBlack: Double
        public let scales: [ColorScaleStep]
    }

    public static func inspectColor(hex: String) -> ColorLabInfo? {
        guard let normalized = ClipboardStore.normalizedHexColor(hex) else { return nil }
        let hexBody = String(normalized.dropFirst().prefix(6))
        guard let value = UInt64(hexBody, radix: 16) else { return nil }
        let r = Double((value >> 16) & 0xFF) / 255.0
        let g = Double((value >> 8) & 0xFF) / 255.0
        let b = Double(value & 0xFF) / 255.0

        let ri = Int((r * 255).rounded())
        let gi = Int((g * 255).rounded())
        let bi = Int((b * 255).rounded())

        let maxV = max(r, g, b)
        let minV = min(r, g, b)
        let l = (maxV + minV) / 2.0
        var h = 0.0, s = 0.0
        if maxV != minV {
            let d = maxV - minV
            s = l > 0.5 ? d / (2.0 - maxV - minV) : d / (maxV + minV)
            if maxV == r { h = (g - b) / d + (g < b ? 6 : 0) }
            else if maxV == g { h = (b - r) / d + 2 }
            else { h = (r - g) / d + 4 }
            h /= 6.0
        }

        func linear(_ c: Double) -> Double {
            c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        let lum = 0.2126 * linear(r) + 0.7152 * linear(g) + 0.0722 * linear(b)
        let cWhite = (1.0 + 0.05) / (lum + 0.05)
        let cBlack = (lum + 0.05) / 0.05

        // Generate 9 tonal shades 100..900
        let weights = [100, 200, 300, 400, 500, 600, 700, 800, 900]
        let scales: [ColorScaleStep] = weights.map { w in
            let factor = Double(w - 500) / 450.0
            let nr: Double, ng: Double, nb: Double
            if factor < 0 {
                // Mix toward white
                let mix = abs(factor) * 0.85
                nr = r + (1.0 - r) * mix
                ng = g + (1.0 - g) * mix
                nb = b + (1.0 - b) * mix
            } else {
                // Mix toward black
                let mix = factor * 0.75
                nr = r * (1.0 - mix)
                ng = g * (1.0 - mix)
                nb = b * (1.0 - mix)
            }
            let stepHex = String(
                format: "#%02X%02X%02X",
                Int((nr * 255).rounded()),
                Int((ng * 255).rounded()),
                Int((nb * 255).rounded())
            )
            return ColorScaleStep(id: w, weight: w, hex: stepHex)
        }

        return ColorLabInfo(
            hex: "#" + hexBody,
            rgb: "rgb(\(ri), \(gi), \(bi))",
            hsl: "hsl(\(Int((h * 360).rounded())), \(Int((s * 100).rounded()))%, \(Int((l * 100).rounded()))%)",
            swiftUI: String(format: "Color(red: %.3f, green: %.3f, blue: %.3f)", r, g, b),
            cssVar: "--accent-color: #\(hexBody);",
            contrastWhite: cWhite,
            contrastBlack: cBlack,
            scales: scales
        )
    }

    // MARK: - 5. QR Code Engine

    public static func generateQRCode(text: String, pixelSize: Int = 512) -> CGImage? {
        guard !text.isEmpty,
              let data = text.data(using: .utf8) else {
            return nil
        }
        if let filter = CIFilter(name: "CIQRCodeGenerator") {
            filter.setValue(data, forKey: "inputMessage")
            filter.setValue("M", forKey: "inputCorrectionLevel")
            if let output = filter.outputImage {
                let scale = CGFloat(pixelSize) / max(1, output.extent.width)
                let scaled = output.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
                let rect = scaled.extent.integral
                if let cgImage = CIContext(options: nil).createCGImage(scaled, from: rect)
                    ?? CIContext(options: [.useSoftwareRenderer: true]).createCGImage(scaled, from: rect) {
                    return cgImage
                }
            }
        }

        return renderPureQRCode(data: data, pixelSize: pixelSize)
    }

    /// ISO/IEC 18004 Byte-mode Version 1–6 (EC Level M) CoreGraphics fallback when CIContext rendering is unavailable.
    private static func renderPureQRCode(data: Data, pixelSize: Int) -> CGImage? {
        struct QRVersionSpec {
            let version: Int
            let size: Int
            let maxBytes: Int
            let totalDataCW: Int
            let blocks: Int
            let ecPerBlock: Int
            let alignCoord: Int?
        }

        let specs: [QRVersionSpec] = [
            .init(version: 1, size: 21, maxBytes: 14, totalDataCW: 16, blocks: 1, ecPerBlock: 10, alignCoord: nil),
            .init(version: 2, size: 25, maxBytes: 26, totalDataCW: 28, blocks: 1, ecPerBlock: 16, alignCoord: 18),
            .init(version: 3, size: 29, maxBytes: 42, totalDataCW: 44, blocks: 1, ecPerBlock: 26, alignCoord: 22),
            .init(version: 4, size: 33, maxBytes: 62, totalDataCW: 64, blocks: 2, ecPerBlock: 18, alignCoord: 26),
            .init(version: 5, size: 37, maxBytes: 84, totalDataCW: 86, blocks: 2, ecPerBlock: 24, alignCoord: 30),
            .init(version: 6, size: 41, maxBytes: 106, totalDataCW: 108, blocks: 4, ecPerBlock: 16, alignCoord: 34)
        ]

        guard let spec = specs.first(where: { data.count <= $0.maxBytes }) else { return nil }

        var bits: [UInt8] = []
        func appendBits(_ value: Int, count: Int) {
            for shift in stride(from: count - 1, through: 0, by: -1) {
                bits.append(UInt8((value >> shift) & 1))
            }
        }
        appendBits(0b0100, count: 4)
        appendBits(data.count, count: 8)
        for byte in data { appendBits(Int(byte), count: 8) }

        let totalDataBits = spec.totalDataCW * 8
        let terminator = min(4, totalDataBits - bits.count)
        for _ in 0..<terminator { bits.append(0) }
        while bits.count % 8 != 0 { bits.append(0) }
        var padIndex = 0
        while bits.count < totalDataBits {
            appendBits(padIndex % 2 == 0 ? 0xEC : 0x11, count: 8)
            padIndex += 1
        }

        var dataCW: [UInt8] = []
        for i in stride(from: 0, to: totalDataBits, by: 8) {
            var byte: UInt8 = 0
            for j in 0..<8 { byte = (byte << 1) | bits[i + j] }
            dataCW.append(byte)
        }

        var gfExp = [UInt8](repeating: 0, count: 512)
        var gfLog = [Int](repeating: 0, count: 256)
        var x = 1
        for i in 0..<255 {
            gfExp[i] = UInt8(x)
            gfLog[x] = i
            x <<= 1
            if x >= 256 { x ^= 0x11D }
        }
        for i in 255..<512 { gfExp[i] = gfExp[i - 255] }

        func gfMul(_ a: UInt8, _ b: UInt8) -> UInt8 {
            if a == 0 || b == 0 { return 0 }
            return gfExp[gfLog[Int(a)] + gfLog[Int(b)]]
        }

        var gen: [UInt8] = [1]
        for i in 0..<spec.ecPerBlock {
            let factor: [UInt8] = [1, gfExp[i]]
            var prod = [UInt8](repeating: 0, count: gen.count + 1)
            for (gi, gv) in gen.enumerated() {
                for (fi, fv) in factor.enumerated() {
                    prod[gi + fi] ^= gfMul(gv, fv)
                }
            }
            gen = prod
        }

        func computeEC(for block: [UInt8]) -> [UInt8] {
            var msg = block + [UInt8](repeating: 0, count: spec.ecPerBlock)
            for i in 0..<block.count {
                let coef = msg[i]
                if coef != 0 {
                    for j in 1..<gen.count {
                        msg[i + j] ^= gfMul(gen[j], coef)
                    }
                }
            }
            return Array(msg[block.count...])
        }

        let blockSize = spec.totalDataCW / spec.blocks
        let dataBlocks = (0..<spec.blocks).map { b in
            Array(dataCW[(b * blockSize)..<((b + 1) * blockSize)])
        }
        let ecBlocks = dataBlocks.map { computeEC(for: $0) }

        var finalCW: [UInt8] = []
        for i in 0..<blockSize {
            for b in 0..<spec.blocks { finalCW.append(dataBlocks[b][i]) }
        }
        for i in 0..<spec.ecPerBlock {
            for b in 0..<spec.blocks { finalCW.append(ecBlocks[b][i]) }
        }

        let n = spec.size
        var isFunction = [[Bool]](repeating: [Bool](repeating: false, count: n), count: n)
        var modules = [[Bool]](repeating: [Bool](repeating: false, count: n), count: n)

        func setFunction(_ r: Int, _ c: Int, _ dark: Bool) {
            guard r >= 0, r < n, c >= 0, c < n else { return }
            modules[r][c] = dark
            isFunction[r][c] = true
        }

        func drawFinder(topRow: Int, leftCol: Int) {
            for dr in -1...7 {
                for dc in -1...7 {
                    let r = topRow + dr, c = leftCol + dc
                    guard r >= 0, r < n, c >= 0, c < n else { continue }
                    let dark = (dr >= 0 && dr <= 6 && dc >= 0 && dc <= 6) &&
                        (dr == 0 || dr == 6 || dc == 0 || dc == 6 || (dr >= 2 && dr <= 4 && dc >= 2 && dc <= 4))
                    setFunction(r, c, dark)
                }
            }
        }
        drawFinder(topRow: 0, leftCol: 0)
        drawFinder(topRow: 0, leftCol: n - 7)
        drawFinder(topRow: n - 7, leftCol: 0)

        if let align = spec.alignCoord {
            for dr in -2...2 {
                for dc in -2...2 {
                    setFunction(align + dr, align + dc, max(abs(dr), abs(dc)) != 1)
                }
            }
        }

        for i in 8..<(n - 8) {
            setFunction(6, i, i % 2 == 0)
            setFunction(i, 6, i % 2 == 0)
        }
        setFunction(4 * spec.version + 9, 8, true)

        for i in 0...8 {
            if !isFunction[8][i] { isFunction[8][i] = true }
            if !isFunction[i][8] { isFunction[i][8] = true }
        }
        for i in (n - 8)..<n { isFunction[8][i] = true }
        for i in (n - 7)..<n { isFunction[i][8] = true }

        var bitIdx = 0
        var col = n - 1
        var upward = true
        while col > 0 {
            if col == 6 { col -= 1 }
            let rows = upward ? Array((0..<n).reversed()) : Array(0..<n)
            for row in rows {
                for cOffset in 0...1 {
                    let c = col - cOffset
                    if !isFunction[row][c] {
                        var bit = false
                        if bitIdx < finalCW.count * 8 {
                            let byte = finalCW[bitIdx / 8]
                            bit = ((byte >> (7 - (bitIdx % 8))) & 1) == 1
                        }
                        bitIdx += 1
                        let mask = (row + c) % 2 == 0
                        modules[row][c] = bit != mask
                    }
                }
            }
            upward.toggle()
            col -= 2
        }

        var formatRem = 0b00_000 << 10
        for i in stride(from: 14, through: 10, by: -1) {
            if ((formatRem >> i) & 1) != 0 {
                formatRem ^= (0x537 << (i - 10))
            }
        }
        let formatBits = ((0b00_000 << 10) | formatRem) ^ 0x5412
        for i in 0..<15 {
            let dark = ((formatBits >> i) & 1) == 1
            if i < 6 { setFunction(i, 8, dark) }
            else if i < 8 { setFunction(i + 1, 8, dark) }
            else { setFunction(n - 15 + i, 8, dark) }

            if i < 8 { setFunction(8, n - 1 - i, dark) }
            else if i < 9 { setFunction(8, 7, dark) }
            else { setFunction(8, 14 - i, dark) }
        }

        let quiet = 4
        let totalModules = n + quiet * 2
        let modulePx = max(2, pixelSize / totalModules)
        let imgSize = totalModules * modulePx
        let cs = CGColorSpaceCreateDeviceRGB()
        guard let cgCtx = CGContext(
            data: nil,
            width: imgSize,
            height: imgSize,
            bitsPerComponent: 8,
            bytesPerRow: imgSize * 4,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        cgCtx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        cgCtx.fill(CGRect(x: 0, y: 0, width: imgSize, height: imgSize))
        cgCtx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
        for r in 0..<n {
            for c in 0..<n where modules[r][c] {
                let xPx = (c + quiet) * modulePx
                let yPx = (totalModules - 1 - (r + quiet)) * modulePx
                cgCtx.fill(CGRect(x: xPx, y: yPx, width: modulePx, height: modulePx))
            }
        }
        return cgCtx.makeImage()
    }

    public static func decodeQRCode(from imageURL: URL) -> [String] {
        guard let source = CGImageSourceCreateWithURL(imageURL as CFURL, nil),
              let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            return []
        }
        let ciImage = CIImage(cgImage: cgImage)
        let context = CIContext()
        let detector = CIDetector(
            ofType: CIDetectorTypeQRCode,
            context: context,
            options: [CIDetectorAccuracy: CIDetectorAccuracyHigh]
        )
        let features = detector?.features(in: ciImage) as? [CIQRCodeFeature] ?? []
        return features.compactMap(\.messageString)
    }

    // MARK: - 7. CIDR / IPv4 Subnet Calculator

    public struct SubnetInfo: Equatable, Sendable {
        public let cidr: String
        public let ipAddress: String
        public let prefixLength: Int
        public let networkAddress: String
        public let broadcastAddress: String
        public let netmask: String
        public let wildcardMask: String
        public let firstHost: String
        public let lastHost: String
        public let totalAddresses: UInt64
        public let usableHosts: UInt64
        public let ipClass: String
        public let isPrivate: Bool
        public let binaryIP: String
        public let binaryMask: String
    }

    public static func calculateIPv4Subnet(_ input: String) -> SubnetInfo? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        func parseIPv4UInt32(_ str: String) -> UInt32? {
            let parts = str.split(separator: ".", omittingEmptySubsequences: false)
            guard parts.count == 4 else { return nil }
            var val: UInt32 = 0
            for p in parts {
                guard let octet = UInt8(p) else { return nil }
                val = (val << 8) | UInt32(octet)
            }
            return val
        }

        func formatIPv4(_ v: UInt32) -> String {
            "\((v >> 24) & 0xFF).\((v >> 16) & 0xFF).\((v >> 8) & 0xFF).\(v & 0xFF)"
        }

        func formatBinary(_ v: UInt32) -> String {
            [24, 16, 8, 0].map { shift in
                let byte = (v >> shift) & 0xFF
                let bin = String(byte, radix: 2)
                return String(repeating: "0", count: max(0, 8 - bin.count)) + bin
            }.joined(separator: ".")
        }

        let ipStr: String
        let prefix: Int

        if trimmed.contains("/") {
            let comps = trimmed.split(separator: "/", maxSplits: 1).map { String($0).trimmingCharacters(in: .whitespaces) }
            guard comps.count == 2 else { return nil }
            ipStr = comps[0]
            if let p = Int(comps[1]), (0...32).contains(p) {
                prefix = p
            } else if let maskVal = parseIPv4UInt32(comps[1]) {
                let inverted = ~maskVal
                guard (inverted & (inverted &+ 1)) == 0 else { return nil }
                prefix = maskVal.nonzeroBitCount
            } else {
                return nil
            }
        } else {
            let wsComps = trimmed.components(separatedBy: .whitespaces).filter { !$0.isEmpty }
            if wsComps.count == 2, let maskVal = parseIPv4UInt32(wsComps[1]) {
                let inverted = ~maskVal
                guard (inverted & (inverted &+ 1)) == 0 else { return nil }
                ipStr = wsComps[0]
                prefix = maskVal.nonzeroBitCount
            } else {
                ipStr = trimmed
                prefix = 24
            }
        }

        guard let ipVal = parseIPv4UInt32(ipStr) else { return nil }
        let maskVal: UInt32 = prefix == 0 ? 0 : (0xFFFF_FFFF << (32 - prefix))
        let wildcardVal = ~maskVal
        let networkVal = ipVal & maskVal
        let broadcastVal = networkVal | wildcardVal
        let totalAddrs: UInt64 = UInt64(1) << UInt64(32 - prefix)

        let firstHostVal: UInt32
        let lastHostVal: UInt32
        let usable: UInt64
        if prefix == 32 {
            firstHostVal = networkVal
            lastHostVal = networkVal
            usable = 1
        } else if prefix == 31 {
            firstHostVal = networkVal
            lastHostVal = broadcastVal
            usable = 2
        } else {
            firstHostVal = networkVal &+ 1
            lastHostVal = broadcastVal &- 1
            usable = totalAddrs >= 2 ? totalAddrs - 2 : 0
        }

        let firstOctet = (ipVal >> 24) & 0xFF
        let secondOctet = (ipVal >> 16) & 0xFF
        let ipClass: String
        if firstOctet < 128 { ipClass = OmniL10n.loc("A 类") }
        else if firstOctet < 192 { ipClass = OmniL10n.loc("B 类") }
        else if firstOctet < 224 { ipClass = OmniL10n.loc("C 类") }
        else if firstOctet < 240 { ipClass = OmniL10n.loc("D 类 (组播)") }
        else { ipClass = OmniL10n.loc("E 类 (保留)") }

        let isPrivate = firstOctet == 10
            || (firstOctet == 172 && (16...31).contains(secondOctet))
            || (firstOctet == 192 && secondOctet == 168)
            || (firstOctet == 100 && (64...127).contains(secondOctet))
            || firstOctet == 127

        return SubnetInfo(
            cidr: "\(formatIPv4(networkVal))/\(prefix)",
            ipAddress: formatIPv4(ipVal),
            prefixLength: prefix,
            networkAddress: formatIPv4(networkVal),
            broadcastAddress: formatIPv4(broadcastVal),
            netmask: formatIPv4(maskVal),
            wildcardMask: formatIPv4(wildcardVal),
            firstHost: formatIPv4(firstHostVal),
            lastHost: formatIPv4(lastHostVal),
            totalAddresses: totalAddrs,
            usableHosts: usable,
            ipClass: ipClass,
            isPrivate: isPrivate,
            binaryIP: formatBinary(ipVal),
            binaryMask: formatBinary(maskVal)
        )
    }

    // MARK: - 8. Unix Chmod Permissions Calculator

    public struct ChmodPermissions: Equatable, Sendable {
        public var ownerRead: Bool
        public var ownerWrite: Bool
        public var ownerExecute: Bool
        public var groupRead: Bool
        public var groupWrite: Bool
        public var groupExecute: Bool
        public var otherRead: Bool
        public var otherWrite: Bool
        public var otherExecute: Bool
        public var setUID: Bool
        public var setGID: Bool
        public var sticky: Bool

        public init(
            ownerRead: Bool = true,
            ownerWrite: Bool = true,
            ownerExecute: Bool = true,
            groupRead: Bool = true,
            groupWrite: Bool = false,
            groupExecute: Bool = true,
            otherRead: Bool = true,
            otherWrite: Bool = false,
            otherExecute: Bool = true,
            setUID: Bool = false,
            setGID: Bool = false,
            sticky: Bool = false
        ) {
            self.ownerRead = ownerRead
            self.ownerWrite = ownerWrite
            self.ownerExecute = ownerExecute
            self.groupRead = groupRead
            self.groupWrite = groupWrite
            self.groupExecute = groupExecute
            self.otherRead = otherRead
            self.otherWrite = otherWrite
            self.otherExecute = otherExecute
            self.setUID = setUID
            self.setGID = setGID
            self.sticky = sticky
        }

        public var specialDigit: Int {
            (setUID ? 4 : 0) + (setGID ? 2 : 0) + (sticky ? 1 : 0)
        }

        public var ownerDigit: Int {
            (ownerRead ? 4 : 0) + (ownerWrite ? 2 : 0) + (ownerExecute ? 1 : 0)
        }

        public var groupDigit: Int {
            (groupRead ? 4 : 0) + (groupWrite ? 2 : 0) + (groupExecute ? 1 : 0)
        }

        public var otherDigit: Int {
            (otherRead ? 4 : 0) + (otherWrite ? 2 : 0) + (otherExecute ? 1 : 0)
        }

        public var octal3: String {
            "\(ownerDigit)\(groupDigit)\(otherDigit)"
        }

        public var octal4: String {
            "\(specialDigit)\(ownerDigit)\(groupDigit)\(otherDigit)"
        }

        public var effectiveOctal: String {
            specialDigit > 0 ? octal4 : octal3
        }

        public var symbolic: String {
            let uX = setUID ? (ownerExecute ? "s" : "S") : (ownerExecute ? "x" : "-")
            let gX = setGID ? (groupExecute ? "s" : "S") : (groupExecute ? "x" : "-")
            let oX = sticky ? (otherExecute ? "t" : "T") : (otherExecute ? "x" : "-")
            return "-"
                + (ownerRead ? "r" : "-") + (ownerWrite ? "w" : "-") + uX
                + (groupRead ? "r" : "-") + (groupWrite ? "w" : "-") + gX
                + (otherRead ? "r" : "-") + (otherWrite ? "w" : "-") + oX
        }

        public func command(for path: String = "script.sh") -> String {
            let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
            let safeTarget = trimmed.isEmpty ? "file" : trimmed
            return "chmod \(effectiveOctal) \(safeTarget)"
        }
    }

    public static func parseChmodOctal(_ raw: String) -> ChmodPermissions? {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard cleaned.count == 3 || cleaned.count == 4 else { return nil }
        guard cleaned.allSatisfy({ $0 >= "0" && $0 <= "7" }) else { return nil }

        let digits = cleaned.compactMap { Int(String($0)) }
        let s = digits.count == 4 ? digits[0] : 0
        let u = digits.count == 4 ? digits[1] : digits[0]
        let g = digits.count == 4 ? digits[2] : digits[1]
        let o = digits.count == 4 ? digits[3] : digits[2]

        return ChmodPermissions(
            ownerRead: (u & 4) != 0,
            ownerWrite: (u & 2) != 0,
            ownerExecute: (u & 1) != 0,
            groupRead: (g & 4) != 0,
            groupWrite: (g & 2) != 0,
            groupExecute: (g & 1) != 0,
            otherRead: (o & 4) != 0,
            otherWrite: (o & 2) != 0,
            otherExecute: (o & 1) != 0,
            setUID: (s & 4) != 0,
            setGID: (s & 2) != 0,
            sticky: (s & 1) != 0
        )
    }

    // MARK: - 9. SQL Formatter & Minifier

    private enum SQLToken {
        case word(String)
        case stringOrQuoted(String)
        case comment(String)
        case symbol(Character)
    }

    private static func tokenizeSQL(_ sql: String) -> [SQLToken] {
        var tokens: [SQLToken] = []
        let chars = Array(sql)
        var i = 0

        while i < chars.count {
            let c = chars[i]
            if c.isWhitespace {
                i += 1
                continue
            }

            // Line comment --
            if c == "-" && i + 1 < chars.count && chars[i + 1] == "-" {
                let start = i
                i += 2
                while i < chars.count && chars[i] != "\n" && chars[i] != "\r" {
                    i += 1
                }
                tokens.append(.comment(String(chars[start..<i])))
                continue
            }

            // Block comment /* ... */
            if c == "/" && i + 1 < chars.count && chars[i + 1] == "*" {
                let start = i
                i += 2
                while i + 1 < chars.count && !(chars[i] == "*" && chars[i + 1] == "/") {
                    i += 1
                }
                if i + 1 < chars.count { i += 2 } else { i = chars.count }
                tokens.append(.comment(String(chars[start..<i])))
                continue
            }

            // Quoted string / identifier ('...', "...", `...`)
            if c == "'" || c == "\"" || c == "`" {
                let quote = c
                let start = i
                i += 1
                while i < chars.count {
                    if chars[i] == "\\" && i + 1 < chars.count {
                        i += 2
                    } else if chars[i] == quote {
                        if i + 1 < chars.count && chars[i + 1] == quote {
                            i += 2
                        } else {
                            i += 1
                            break
                        }
                    } else {
                        i += 1
                    }
                }
                tokens.append(.stringOrQuoted(String(chars[start..<i])))
                continue
            }

            // Word / number / qualified identifier token
            if c.isLetter || c.isNumber || c == "_" || c == "$" {
                let start = i
                while i < chars.count && (chars[i].isLetter || chars[i].isNumber || chars[i] == "_" || chars[i] == "$") {
                    i += 1
                }
                tokens.append(.word(String(chars[start..<i])))
                continue
            }

            tokens.append(.symbol(c))
            i += 1
        }
        return tokens
    }

    public static func formatSQL(_ sql: String, uppercaseKeywords: Bool = true) -> String {
        let tokens = tokenizeSQL(sql)
        guard !tokens.isEmpty else { return "" }

        let sqlKeywords: Set<String> = [
            "SELECT", "DISTINCT", "FROM", "WHERE", "AND", "OR", "NOT", "IN", "IS", "NULL", "AS",
            "JOIN", "INNER", "LEFT", "RIGHT", "FULL", "OUTER", "CROSS", "ON", "USING",
            "GROUP", "BY", "HAVING", "ORDER", "ASC", "DESC", "LIMIT", "OFFSET",
            "INSERT", "INTO", "VALUES", "UPDATE", "SET", "DELETE",
            "CREATE", "TABLE", "INDEX", "VIEW", "DROP", "ALTER", "ADD",
            "UNION", "ALL", "CASE", "WHEN", "THEN", "ELSE", "END", "EXISTS", "BETWEEN", "LIKE"
        ]
        let majorClauses: Set<String> = [
            "SELECT", "FROM", "WHERE", "HAVING", "VALUES", "SET", "LIMIT", "OFFSET", "UNION"
        ]
        let twoWordClauses: Set<String> = [
            "LEFT JOIN", "RIGHT JOIN", "INNER JOIN", "FULL JOIN", "CROSS JOIN",
            "GROUP BY", "ORDER BY", "INSERT INTO", "DELETE FROM", "UNION ALL", "LEFT OUTER", "RIGHT OUTER"
        ]

        var out = ""
        var prevWasOpenParen = false
        var prevNeedsNoLeadingSpace = true
        let indent = 0
        var i = 0

        func newline() {
            out += "\n" + String(repeating: "  ", count: max(0, indent))
            prevNeedsNoLeadingSpace = true
            prevWasOpenParen = false
        }

        while i < tokens.count {
            let tok = tokens[i]
            switch tok {
            case .comment(let commentText):
                if !out.isEmpty && !prevNeedsNoLeadingSpace {
                    out += " "
                }
                out += commentText
                if commentText.hasPrefix("--") {
                    newline()
                } else {
                    prevNeedsNoLeadingSpace = false
                }
                i += 1

            case .stringOrQuoted(let lit):
                if !out.isEmpty && !prevNeedsNoLeadingSpace && !prevWasOpenParen {
                    out += " "
                }
                out += lit
                prevNeedsNoLeadingSpace = false
                prevWasOpenParen = false
                i += 1

            case .symbol(let sym):
                switch sym {
                case ";":
                    out += ";"
                    if i + 1 < tokens.count {
                        out += "\n\n"
                        prevNeedsNoLeadingSpace = true
                    }
                    prevWasOpenParen = false
                case ",":
                    out += ","
                    newline()
                case "(":
                    if !out.isEmpty && !prevNeedsNoLeadingSpace && !prevWasOpenParen {
                        out += " "
                    }
                    out += "("
                    prevWasOpenParen = true
                    prevNeedsNoLeadingSpace = true
                case ")":
                    out += ")"
                    prevWasOpenParen = false
                    prevNeedsNoLeadingSpace = false
                case ".":
                    out += "."
                    prevNeedsNoLeadingSpace = true
                    prevWasOpenParen = false
                default:
                    if !out.isEmpty && !prevNeedsNoLeadingSpace && !prevWasOpenParen {
                        out += " "
                    }
                    out += String(sym)
                    prevNeedsNoLeadingSpace = false
                    prevWasOpenParen = false
                }
                i += 1

            case .word(let word):
                let upper = word.uppercased()
                let nextUpper: String? = (i + 1 < tokens.count) ? {
                    if case .word(let w) = tokens[i + 1] { return w.uppercased() }
                    return nil
                }() : nil

                if let nextU = nextUpper, twoWordClauses.contains("\(upper) \(nextU)") {
                    if !out.isEmpty && !out.hasSuffix("\n") {
                        newline()
                    }
                    out += uppercaseKeywords ? "\(upper) \(nextU)" : "\(word) \( { if case .word(let w) = tokens[i + 1] { return w }; return nextU }() )"
                    prevNeedsNoLeadingSpace = false
                    prevWasOpenParen = false
                    i += 2
                    continue
                }

                if majorClauses.contains(upper) || upper == "JOIN" {
                    if !out.isEmpty && !out.hasSuffix("\n") {
                        newline()
                    }
                } else if upper == "AND" || upper == "OR" {
                    if !out.isEmpty && !out.hasSuffix("\n") {
                        out += "\n  " + String(repeating: "  ", count: max(0, indent))
                        prevNeedsNoLeadingSpace = true
                    }
                }

                if !out.isEmpty && !prevNeedsNoLeadingSpace && !prevWasOpenParen {
                    out += " "
                }
                out += (uppercaseKeywords && sqlKeywords.contains(upper)) ? upper : word
                prevNeedsNoLeadingSpace = false
                prevWasOpenParen = false
                i += 1
            }
        }

        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public static func minifySQL(_ sql: String) -> String {
        let tokens = tokenizeSQL(sql)
        guard !tokens.isEmpty else { return "" }

        var out = ""
        var prevNoSpace = true
        for tok in tokens {
            switch tok {
            case .comment(let c):
                if !c.hasPrefix("--") {
                    if !prevNoSpace { out += " " }
                    out += c
                    prevNoSpace = false
                }
            case .stringOrQuoted(let s):
                if !prevNoSpace { out += " " }
                out += s
                prevNoSpace = false
            case .word(let w):
                if !prevNoSpace { out += " " }
                out += w
                prevNoSpace = false
            case .symbol(let sym):
                if sym == "." || sym == "," || sym == ";" || sym == ")" {
                    out += String(sym)
                    prevNoSpace = sym == "." || sym == "("
                } else if sym == "(" {
                    out += "("
                    prevNoSpace = true
                } else {
                    if !prevNoSpace { out += " " }
                    out += String(sym)
                    prevNoSpace = false
                }
            }
        }
        return out.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - 19. JSONPath Query Evaluator

    public struct JSONPathResult: Sendable, Equatable {
        public let matchesCount: Int
        public let formattedJSON: String

        public init(matchesCount: Int, formattedJSON: String) {
            self.matchesCount = matchesCount
            self.formattedJSON = formattedJSON
        }
    }

    private enum JSONPathToken {
        case root
        case childKey(String)
        case recursiveKey(String)
        case wildcard
        case index(Int)
        case slice(start: Int?, end: Int?)
        case filter(key: String, op: String, literal: String)
    }

    public static func evaluateJSONPath(json: String, path: String) throws -> JSONPathResult {
        let root = try DevToolsEngine.parseExactJSON(json)
        let tokens = try tokenizeJSONPath(path)
        var current: [DevToolsEngine.ExactJSONValue] = [root]

        for token in tokens {
            switch token {
            case .root:
                continue
            case .childKey(let key):
                current = current.compactMap { val in
                    if case .object(let pairs) = val {
                        return pairs.first(where: { $0.0 == key })?.1
                    }
                    return nil
                }
            case .recursiveKey(let key):
                var collected: [DevToolsEngine.ExactJSONValue] = []
                for val in current {
                    collectRecursiveKey(val, targetKey: key, into: &collected)
                }
                current = collected
            case .wildcard:
                var expanded: [DevToolsEngine.ExactJSONValue] = []
                for val in current {
                    switch val {
                    case .array(let arr): expanded.append(contentsOf: arr)
                    case .object(let pairs): expanded.append(contentsOf: pairs.map(\.1))
                    default: break
                    }
                }
                current = expanded
            case .index(let idx):
                var matched: [DevToolsEngine.ExactJSONValue] = []
                for val in current {
                    if case .array(let arr) = val {
                        let resolved = idx < 0 ? arr.count + idx : idx
                        if arr.indices.contains(resolved) {
                            matched.append(arr[resolved])
                        }
                    }
                }
                current = matched
            case .slice(let start, let end):
                var sliced: [DevToolsEngine.ExactJSONValue] = []
                for val in current {
                    if case .array(let arr) = val {
                        let s = max(0, start.map { $0 < 0 ? arr.count + $0 : $0 } ?? 0)
                        let e = min(arr.count, end.map { $0 < 0 ? arr.count + $0 : $0 } ?? arr.count)
                        if s < e {
                            sliced.append(contentsOf: arr[s..<e])
                        }
                    }
                }
                current = sliced
            case .filter(let key, let op, let literal):
                var filtered: [DevToolsEngine.ExactJSONValue] = []
                for val in current {
                    if case .array(let arr) = val {
                        for elem in arr {
                            if case .object(let pairs) = elem,
                               let fieldVal = pairs.first(where: { $0.0 == key })?.1,
                               matchesFilter(fieldVal, op: op, literal: literal) {
                                filtered.append(elem)
                            }
                        }
                    }
                }
                current = filtered
            }
        }

        let rendered: String
        if current.isEmpty {
            rendered = "[]"
        } else if current.count == 1 {
            rendered = renderExactValuePretty(current[0], indentLevel: 0)
        } else {
            rendered = renderExactValuePretty(.array(current), indentLevel: 0)
        }
        return JSONPathResult(matchesCount: current.count, formattedJSON: rendered)
    }

    private static func tokenizeJSONPath(_ raw: String) throws -> [JSONPathToken] {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw DevToolsEngine.ToolError.invalidJSON(OmniL10n.loc("JSONPath 表达式不能为空"))
        }
        var tokens: [JSONPathToken] = []
        let chars = Array(trimmed)
        var i = 0

        if chars[i] == "$" {
            tokens.append(.root)
            i += 1
        } else if chars[i] != "." && chars[i] != "[" {
            // Treat bare key as root-relative
            var key = ""
            while i < chars.count && chars[i] != "." && chars[i] != "[" {
                key.append(chars[i])
                i += 1
            }
            if !key.isEmpty { tokens.append(.childKey(key)) }
        }

        while i < chars.count {
            if chars[i] == "." {
                if i + 1 < chars.count && chars[i + 1] == "." {
                    i += 2
                    if i < chars.count && chars[i] == "*" {
                        tokens.append(.wildcard)
                        i += 1
                    } else {
                        var key = ""
                        while i < chars.count && chars[i] != "." && chars[i] != "[" {
                            key.append(chars[i])
                            i += 1
                        }
                        if !key.isEmpty { tokens.append(.recursiveKey(key)) }
                    }
                } else {
                    i += 1
                    if i < chars.count && chars[i] == "*" {
                        tokens.append(.wildcard)
                        i += 1
                    } else {
                        var key = ""
                        while i < chars.count && chars[i] != "." && chars[i] != "[" {
                            key.append(chars[i])
                            i += 1
                        }
                        if !key.isEmpty { tokens.append(.childKey(key)) }
                    }
                }
            } else if chars[i] == "[" {
                i += 1
                var inner = ""
                var inQuote: Character?
                while i < chars.count {
                    let ch = chars[i]
                    if let q = inQuote {
                        inner.append(ch)
                        if ch == q { inQuote = nil }
                    } else {
                        if ch == "'" || ch == "\"" {
                            inQuote = ch
                            inner.append(ch)
                        } else if ch == "]" {
                            i += 1
                            break
                        } else {
                            inner.append(ch)
                        }
                    }
                    i += 1
                }
                let expr = inner.trimmingCharacters(in: .whitespacesAndNewlines)
                if expr == "*" {
                    tokens.append(.wildcard)
                } else if (expr.hasPrefix("'") && expr.hasSuffix("'")) || (expr.hasPrefix("\"") && expr.hasSuffix("\"")) {
                    tokens.append(.childKey(String(expr.dropFirst().dropLast())))
                } else if expr.hasPrefix("?(") && expr.hasSuffix(")") {
                    let body = String(expr.dropFirst(2).dropLast()).trimmingCharacters(in: .whitespaces)
                    if let parsedFilter = parseJSONPathFilter(body) {
                        tokens.append(parsedFilter)
                    } else {
                        throw DevToolsEngine.ToolError.invalidJSON(OmniL10n.locf("无法解析过滤条件：%@", "\(expr)"))
                    }
                } else if expr.contains(":") {
                    let parts = expr.split(separator: ":", omittingEmptySubsequences: false).map {
                        $0.trimmingCharacters(in: .whitespaces)
                    }
                    let start = parts.indices.contains(0) ? Int(parts[0]) : nil
                    let end = parts.indices.contains(1) ? Int(parts[1]) : nil
                    tokens.append(.slice(start: start, end: end))
                } else if let idx = Int(expr) {
                    tokens.append(.index(idx))
                } else if !expr.isEmpty {
                    tokens.append(.childKey(expr))
                }
            } else {
                i += 1
            }
        }
        return tokens
    }

    private static func parseJSONPathFilter(_ expr: String) -> JSONPathToken? {
        for op in ["==", "!=", ">=", "<=", ">", "<"] {
            if let range = expr.range(of: op) {
                let lhs = String(expr[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
                let rhs = String(expr[range.upperBound...]).trimmingCharacters(in: .whitespaces)
                let key = lhs.hasPrefix("@.") ? String(lhs.dropFirst(2)) : lhs
                let cleanLit = rhs.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
                guard !key.isEmpty else { return nil }
                return .filter(key: key, op: op, literal: cleanLit)
            }
        }
        return nil
    }

    private static func collectRecursiveKey(
        _ val: DevToolsEngine.ExactJSONValue,
        targetKey: String,
        into output: inout [DevToolsEngine.ExactJSONValue]
    ) {
        switch val {
        case .object(let pairs):
            for (k, v) in pairs {
                if k == targetKey { output.append(v) }
                collectRecursiveKey(v, targetKey: targetKey, into: &output)
            }
        case .array(let items):
            for item in items {
                collectRecursiveKey(item, targetKey: targetKey, into: &output)
            }
        default:
            break
        }
    }

    private static func matchesFilter(_ value: DevToolsEngine.ExactJSONValue, op: String, literal: String) -> Bool {
        switch value {
        case .number(let numStr):
            guard let lhs = Double(numStr), let rhs = Double(literal) else { return false }
            switch op {
            case "==": return lhs == rhs
            case "!=": return lhs != rhs
            case ">": return lhs > rhs
            case "<": return lhs < rhs
            case ">=": return lhs >= rhs
            case "<=": return lhs <= rhs
            default: return false
            }
        case .string(let str):
            switch op {
            case "==": return str == literal
            case "!=": return str != literal
            default: return false
            }
        case .bool(let b):
            let lhs = b ? "true" : "false"
            return op == "==" ? (lhs == literal.lowercased()) : (op == "!=" && lhs != literal.lowercased())
        case .null:
            return op == "==" ? (literal == "null") : (op == "!=" && literal != "null")
        default:
            return false
        }
    }

    private static func renderExactValuePretty(_ value: DevToolsEngine.ExactJSONValue, indentLevel: Int) -> String {
        let indent = String(repeating: "  ", count: indentLevel)
        let childIndent = String(repeating: "  ", count: indentLevel + 1)
        switch value {
        case .null: return "null"
        case .bool(let b): return b ? "true" : "false"
        case .number(let n): return n
        case .string(let s):
            let escaped = s.replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\"", with: "\\\"")
                .replacingOccurrences(of: "\n", with: "\\n")
            return "\"\(escaped)\""
        case .array(let arr):
            if arr.isEmpty { return "[]" }
            let rows = arr.map { childIndent + renderExactValuePretty($0, indentLevel: indentLevel + 1) }
            return "[\n" + rows.joined(separator: ",\n") + "\n" + indent + "]"
        case .object(let pairs):
            if pairs.isEmpty { return "{}" }
            let rows = pairs.map { key, v in
                let escapedK = key.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
                return "\(childIndent)\"\(escapedK)\": \(renderExactValuePretty(v, indentLevel: indentLevel + 1))"
            }
            return "{\n" + rows.joined(separator: ",\n") + "\n" + indent + "}"
        }
    }

    // MARK: - 20. X.509 / PEM Certificate Inspector

    public struct CertificateSummary: Sendable, Equatable {
        public let subject: String
        public let issuer: String
        public let notBefore: String
        public let notAfter: String
        public let daysRemaining: Int?
        public let isExpired: Bool
        public let sha256Fingerprint: String
        public let sanDomains: [String]
        public let rawText: String

        public init(
            subject: String,
            issuer: String,
            notBefore: String,
            notAfter: String,
            daysRemaining: Int?,
            isExpired: Bool,
            sha256Fingerprint: String,
            sanDomains: [String],
            rawText: String
        ) {
            self.subject = subject
            self.issuer = issuer
            self.notBefore = notBefore
            self.notAfter = notAfter
            self.daysRemaining = daysRemaining
            self.isExpired = isExpired
            self.sha256Fingerprint = sha256Fingerprint
            self.sanDomains = sanDomains
            self.rawText = rawText
        }
    }

    public static func parseCertificateOpenSSLOutput(_ output: String, now: Date = Date()) -> CertificateSummary {
        var subject = "—"
        var issuer = "—"
        var notBefore = "—"
        var notAfter = "—"
        var sha256 = "—"
        var sanDomains: [String] = []

        for rawLine in output.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("subject=") {
                subject = String(line.dropFirst("subject=".count)).trimmingCharacters(in: .whitespaces)
            } else if line.hasPrefix("issuer=") {
                issuer = String(line.dropFirst("issuer=".count)).trimmingCharacters(in: .whitespaces)
            } else if line.hasPrefix("notBefore=") {
                notBefore = String(line.dropFirst("notBefore=".count)).trimmingCharacters(in: .whitespaces)
            } else if line.hasPrefix("notAfter=") {
                notAfter = String(line.dropFirst("notAfter=".count)).trimmingCharacters(in: .whitespaces)
            } else if line.uppercased().contains("FINGERPRINT=") {
                if let eq = line.firstIndex(of: "=") {
                    sha256 = String(line[line.index(after: eq)...]).trimmingCharacters(in: .whitespaces)
                }
            } else if line.contains("DNS:") {
                for part in line.split(separator: ",") {
                    let trimmedPart = part.trimmingCharacters(in: .whitespaces)
                    if trimmedPart.hasPrefix("DNS:") {
                        sanDomains.append(String(trimmedPart.dropFirst(4)))
                    }
                }
            }
        }

        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = TimeZone(secondsFromGMT: 0)
        df.dateFormat = "MMM d HH:mm:ss yyyy zzz"

        var daysRemaining: Int?
        var isExpired = false
        let normalizedNotAfter = notAfter.replacingOccurrences(of: "  ", with: " ")
        if let expDate = df.date(from: normalizedNotAfter) ?? df.date(from: notAfter) {
            let diff = expDate.timeIntervalSince(now)
            daysRemaining = Int(floor(diff / 86400.0))
            isExpired = diff < 0
        }

        return CertificateSummary(
            subject: subject,
            issuer: issuer,
            notBefore: notBefore,
            notAfter: notAfter,
            daysRemaining: daysRemaining,
            isExpired: isExpired,
            sha256Fingerprint: sha256,
            sanDomains: sanDomains,
            rawText: output
        )
    }

    public static func inspectPEMCertificate(_ pem: String) throws -> CertificateSummary {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/openssl")
        proc.arguments = ["x509", "-noout", "-subject", "-issuer", "-dates", "-fingerprint", "-sha256", "-ext", "subjectAltName"]

        let inPipe = Pipe()
        let outPipe = Pipe()
        proc.standardInput = inPipe
        proc.standardOutput = outPipe
        proc.standardError = outPipe

        try proc.run()
        let payload = Data(pem.utf8)
        let writeGroup = DispatchGroup()
        writeGroup.enter()
        DispatchQueue.global(qos: .utility).async {
            try? inPipe.fileHandleForWriting.write(contentsOf: payload)
            try? inPipe.fileHandleForWriting.close()
            writeGroup.leave()
        }

        let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
        writeGroup.wait()
        proc.waitUntilExit()
        let outText = String(data: outData, encoding: .utf8) ?? ""
        guard proc.terminationStatus == 0 else {
            throw DevToolsEngine.ToolError.certificateInspectionFailed(OmniL10n.locf("无法解析 PEM 证书：%@", "\(outText.trimmingCharacters(in: .whitespacesAndNewlines))"))
        }
        return parseCertificateOpenSSLOutput(outText)
    }

    public static func parseCertificateTarget(_ raw: String, defaultPort: Int = 443) -> (host: String, port: Int)? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("-"),
              trimmed.rangeOfCharacter(from: .whitespacesAndNewlines) == nil else { return nil }
        let candidate = trimmed.contains("://") ? trimmed : "https://\(trimmed)"
        if let comps = URLComponents(string: candidate), let host = comps.host, !host.isEmpty, !host.hasPrefix("-") {
            let port = comps.port ?? defaultPort
            return (host, port)
        }
        let stripped = trimmed
            .replacingOccurrences(of: "https://", with: "")
            .replacingOccurrences(of: "http://", with: "")
            .split(separator: "/").first.map(String.init) ?? trimmed
        guard !stripped.isEmpty, !stripped.hasPrefix("-") else { return nil }
        let parts = stripped.split(separator: ":", maxSplits: 1).map(String.init)
        if parts.count == 2, let p = Int(parts[1]), (1...65535).contains(p), !parts[0].isEmpty, !parts[0].hasPrefix("-") {
            return (parts[0], p)
        }
        return (stripped, defaultPort)
    }

    public static func formatConnectTarget(host: String, port: Int) -> String {
        if host.contains(":") && !host.hasPrefix("[") {
            return "[\(host)]:\(port)"
        }
        return "\(host):\(port)"
    }

    public static func inspectRemoteHostCertificate(host: String, port: Int = 443) throws -> CertificateSummary {
        guard let resolved = parseCertificateTarget(host, defaultPort: port) else {
            throw DevToolsEngine.ToolError.certificateInspectionFailed(OmniL10n.loc("请输入有效域名或 https:// 地址"))
        }
        let cleanHost = resolved.host
        let cleanPort = resolved.port
        let connectArg = formatConnectTarget(host: cleanHost, port: cleanPort)

        let sClient = Process()
        sClient.executableURL = URL(fileURLWithPath: "/usr/bin/openssl")
        sClient.arguments = ["s_client", "-servername", cleanHost, "-connect", connectArg]

        let x509 = Process()
        x509.executableURL = URL(fileURLWithPath: "/usr/bin/openssl")
        x509.arguments = ["x509", "-noout", "-subject", "-issuer", "-dates", "-fingerprint", "-sha256", "-ext", "subjectAltName"]

        let inPipe = Pipe()
        let midPipe = Pipe()
        let outPipe = Pipe()
        sClient.standardInput = inPipe
        sClient.standardOutput = midPipe
        sClient.standardError = FileHandle.nullDevice

        x509.standardInput = midPipe
        x509.standardOutput = outPipe
        x509.standardError = outPipe

        try x509.run()
        do {
            try sClient.run()
        } catch {
            if x509.isRunning { x509.terminate() }
            try? midPipe.fileHandleForWriting.close()
            try? outPipe.fileHandleForReading.close()
            x509.waitUntilExit()
            throw error
        }
        try? inPipe.fileHandleForWriting.close()

        // Drain x509 output concurrently to prevent 64 KB pipe buffer deadlock.
        let outLock = NSLock()
        var outData = Data()
        let readGroup = DispatchGroup()
        readGroup.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            let handle = outPipe.fileHandleForReading
            var buf = Data()
            let cap = 2 * 1024 * 1024
            while buf.count < cap {
                let chunk = handle.readData(ofLength: min(65_536, cap - buf.count))
                if chunk.isEmpty { break }
                buf.append(chunk)
            }
            outLock.lock()
            outData = buf
            outLock.unlock()
            readGroup.leave()
        }

        let deadline = Date().addingTimeInterval(6.0)
        while sClient.isRunning && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.05)
        }
        if sClient.isRunning { sClient.terminate() }
        sClient.waitUntilExit()
        try? midPipe.fileHandleForWriting.close()

        let x509Deadline = Date().addingTimeInterval(4.0)
        while x509.isRunning && Date() < x509Deadline {
            Thread.sleep(forTimeInterval: 0.05)
        }
        if x509.isRunning {
            x509.terminate()
            try? outPipe.fileHandleForReading.close()
        }
        _ = readGroup.wait(timeout: .now() + 1.0)
        x509.waitUntilExit()

        outLock.lock()
        let outText = String(data: outData, encoding: .utf8) ?? ""
        outLock.unlock()

        guard x509.terminationStatus == 0 else {
            throw DevToolsEngine.ToolError.certificateInspectionFailed(OmniL10n.locf("获取 %@:%@ 证书失败：%@", "\(cleanHost)", "\(cleanPort)", "\(outText.trimmingCharacters(in: .whitespacesAndNewlines))"))
        }
        return parseCertificateOpenSSLOutput(outText)
    }
}
