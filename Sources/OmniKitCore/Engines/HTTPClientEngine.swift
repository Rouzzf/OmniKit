import Foundation

public struct HTTPKeyValue: Identifiable, Codable, Sendable, Equatable {
    public let id: UUID
    public let name: String
    public let value: String

    public init(id: UUID = UUID(), name: String, value: String) {
        self.id = id
        self.name = name
        self.value = value
    }
}

public struct HTTPRequestDraft: Codable, Sendable, Equatable {
    public var method: String
    public var url: String
    public var headersText: String
    public var body: String

    public init(
        method: String = "GET",
        url: String = "https://httpbin.org/get",
        headersText: String = "Accept: application/json\nUser-Agent: OmniKit/1.0",
        body: String = ""
    ) {
        self.method = method
        self.url = url
        self.headersText = headersText
        self.body = body
    }
}

public struct HTTPClientResponse: Sendable, Equatable {
    public let statusCode: Int?
    public let statusText: String
    public let durationMs: Double
    public let responseSizeBytes: Int
    public let headers: [HTTPKeyValue]
    public let body: String
    public let isJSON: Bool
    public let errorMessage: String?

    public init(
        statusCode: Int?,
        statusText: String,
        durationMs: Double,
        responseSizeBytes: Int,
        headers: [HTTPKeyValue],
        body: String,
        isJSON: Bool,
        errorMessage: String?
    ) {
        self.statusCode = statusCode
        self.statusText = statusText
        self.durationMs = durationMs
        self.responseSizeBytes = responseSizeBytes
        self.headers = headers
        self.body = body
        self.isJSON = isJSON
        self.errorMessage = errorMessage
    }
}

public enum RequestCodeLanguage: String, CaseIterable, Identifiable, Sendable {
    case curl
    case swift
    case python
    case javascript
    case go

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .curl: return "cURL"
        case .swift: return "Swift"
        case .python: return "Python"
        case .javascript: return "JS fetch"
        case .go: return "Go"
        }
    }
}

/// Lightweight HTTP request client, cURL parser, and multi-language snippet generator.
public enum HTTPClientEngine {
    public static func parseHeaders(from text: String) -> [HTTPKeyValue] {
        var result: [HTTPKeyValue] = []
        for rawLine in text.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, let colon = line.firstIndex(of: ":") else { continue }
            let name = String(line[..<colon]).trimmingCharacters(in: .whitespaces)
            let value = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            if !name.isEmpty {
                result.append(HTTPKeyValue(name: name, value: value))
            }
        }
        return result
    }

    public static func parseCurlCommand(_ raw: String) -> HTTPRequestDraft? {
        let joined = raw.replacingOccurrences(of: "\\\r\n", with: " ")
            .replacingOccurrences(of: "\\\n", with: " ")
        let tokens = tokenizeShellArgs(joined)
        guard !tokens.isEmpty else { return nil }

        var startIndex = 0
        if tokens[0].lowercased() == "curl" || tokens[0].lowercased().hasSuffix("/curl") {
            startIndex = 1
        }

        var method: String?
        var url: String?
        var headerLines: [String] = []
        var bodyParts: [String] = []

        var i = startIndex
        while i < tokens.count {
            let tok = tokens[i]
            switch tok {
            case "-X", "--request":
                if i + 1 < tokens.count {
                    method = tokens[i + 1].uppercased()
                    i += 1
                }
            case "-H", "--header":
                if i + 1 < tokens.count {
                    headerLines.append(tokens[i + 1])
                    i += 1
                }
            case "-d", "--data", "--data-raw", "--data-binary", "--data-urlencode":
                if i + 1 < tokens.count {
                    bodyParts.append(tokens[i + 1])
                    i += 1
                }
            case "--url":
                if i + 1 < tokens.count {
                    url = tokens[i + 1]
                    i += 1
                }
            case "-u", "--user":
                if i + 1 < tokens.count {
                    let basic = Data(tokens[i + 1].utf8).base64EncodedString()
                    headerLines.append("Authorization: Basic \(basic)")
                    i += 1
                }
            case "-A", "--user-agent":
                if i + 1 < tokens.count {
                    headerLines.append("User-Agent: \(tokens[i + 1])")
                    i += 1
                }
            default:
                if !tok.hasPrefix("-") && (tok.hasPrefix("http://") || tok.hasPrefix("https://") || url == nil) {
                    if tok.contains(".") || tok.contains("localhost") || tok.contains("://") {
                        url = tok
                    }
                }
            }
            i += 1
        }

        guard let resolvedURL = url, !resolvedURL.isEmpty else { return nil }
        let combinedBody = bodyParts.joined(separator: "&")
        let resolvedMethod = method ?? (combinedBody.isEmpty ? "GET" : "POST")
        return HTTPRequestDraft(
            method: resolvedMethod,
            url: resolvedURL,
            headersText: headerLines.joined(separator: "\n"),
            body: combinedBody
        )
    }

    public static func buildCodeSnippet(from draft: HTTPRequestDraft, language: RequestCodeLanguage) -> String {
        let method = draft.method.uppercased()
        let url = draft.url.trimmingCharacters(in: .whitespacesAndNewlines)
        let headers = parseHeaders(from: draft.headersText)
        let hasBody = method != "GET" && method != "HEAD" && !draft.body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        switch language {
        case .curl:
            var parts = ["curl -X \(method) \"\(escapeDoubleQuoted(url))\""]
            for h in headers {
                parts.append("  -H \"\(escapeDoubleQuoted(h.name)): \(escapeDoubleQuoted(h.value))\"")
            }
            if hasBody {
                parts.append("  -d '\(draft.body.replacingOccurrences(of: "'", with: "'\\''"))'")
            }
            return parts.joined(separator: " \\\n")

        case .swift:
            var lines: [String] = [
                "import Foundation",
                "",
                "guard let url = URL(string: \"\(escapeDoubleQuoted(url))\") else { fatalError(\"Invalid URL\") }",
                "var request = URLRequest(url: url)",
                "request.httpMethod = \"\(method)\""
            ]
            for h in headers {
                lines.append("request.setValue(\"\(escapeDoubleQuoted(h.value))\", forHTTPHeaderField: \"\(escapeDoubleQuoted(h.name))\")")
            }
            if hasBody {
                lines.append("let payload = \"\"\"\n\(draft.body)\n\"\"\"")
                lines.append("request.httpBody = Data(payload.utf8)")
            }
            lines.append("let (data, response) = try await URLSession.shared.data(for: request)")
            lines.append("print((response as? HTTPURLResponse)?.statusCode ?? 0, String(data: data, encoding: .utf8) ?? \"\")")
            return lines.joined(separator: "\n")

        case .python:
            var lines: [String] = [
                "import requests",
                "",
                "url = \"\(escapeDoubleQuoted(url))\""
            ]
            if !headers.isEmpty {
                lines.append("headers = {")
                for h in headers {
                    lines.append("    \"\(escapeDoubleQuoted(h.name))\": \"\(escapeDoubleQuoted(h.value))\",")
                }
                lines.append("}")
            } else {
                lines.append("headers = {}")
            }
            if hasBody {
                lines.append("data = \"\"\"\(draft.body)\"\"\"")
                lines.append("resp = requests.request(\"\(method)\", url, headers=headers, data=data.encode(\"utf-8\"))")
            } else {
                lines.append("resp = requests.request(\"\(method)\", url, headers=headers)")
            }
            lines.append("print(resp.status_code)")
            lines.append("print(resp.text)")
            return lines.joined(separator: "\n")

        case .javascript:
            var lines: [String] = [
                "const response = await fetch(\"\(escapeDoubleQuoted(url))\", {",
                "  method: \"\(method)\","
            ]
            if !headers.isEmpty {
                lines.append("  headers: {")
                for h in headers {
                    lines.append("    \"\(escapeDoubleQuoted(h.name))\": \"\(escapeDoubleQuoted(h.value))\",")
                }
                lines.append("  },")
            }
            if hasBody {
                lines.append("  body: \(jsStringLiteral(draft.body)),")
            }
            lines.append("});")
            lines.append("const text = await response.text();")
            lines.append("console.log(response.status, text);")
            return lines.joined(separator: "\n")

        case .go:
            var lines: [String] = [
                "package main",
                "",
                "import (",
                "\t\"fmt\"",
                "\t\"io\"",
                "\t\"net/http\""
            ]
            if hasBody {
                lines.append("\t\"strings\"")
            }
            lines.append(")")
            lines.append("")
            lines.append("func main() {")
            if hasBody {
                lines.append("\tbodyReader := strings.NewReader(\(jsStringLiteral(draft.body)))")
                lines.append("\treq, _ := http.NewRequest(\"\(method)\", \"\(escapeDoubleQuoted(url))\", bodyReader)")
            } else {
                lines.append("\treq, _ := http.NewRequest(\"\(method)\", \"\(escapeDoubleQuoted(url))\", nil)")
            }
            for h in headers {
                lines.append("\treq.Header.Set(\"\(escapeDoubleQuoted(h.name))\", \"\(escapeDoubleQuoted(h.value))\")")
            }
            lines.append("\tresp, err := http.DefaultClient.Do(req)")
            lines.append("\tif err != nil { panic(err) }")
            lines.append("\tdefer resp.Body.Close()")
            lines.append("\tdata, _ := io.ReadAll(resp.Body)")
            lines.append("\tfmt.Println(resp.StatusCode, string(data))")
            lines.append("}")
            return lines.joined(separator: "\n")
        }
    }

    public static func execute(_ draft: HTTPRequestDraft, timeoutSeconds: TimeInterval = 20) async -> HTTPClientResponse {
        let trimmed = draft.url.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = trimmed.contains("://") ? trimmed : "https://\(trimmed)"
        guard let url = URL(string: normalized),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            return HTTPClientResponse(
                statusCode: nil,
                statusText: OmniL10n.loc("URL 无效"),
                durationMs: 0,
                responseSizeBytes: 0,
                headers: [],
                body: "",
                isJSON: false,
                errorMessage: OmniL10n.loc("请输入合法的 http:// 或 https:// 请求地址")
            )
        }

        var request = URLRequest(url: url, timeoutInterval: timeoutSeconds)
        request.httpMethod = draft.method.uppercased()
        for h in parseHeaders(from: draft.headersText) {
            request.setValue(h.value, forHTTPHeaderField: h.name)
        }
        if request.httpMethod != "GET" && request.httpMethod != "HEAD" && !draft.body.isEmpty {
            request.httpBody = Data(draft.body.utf8)
        }

        let start = CFAbsoluteTimeGetCurrent()
        do {
            let (data, urlResponse) = try await URLSession.shared.data(for: request)
            let elapsedMs = (CFAbsoluteTimeGetCurrent() - start) * 1000.0
            let http = urlResponse as? HTTPURLResponse
            let statusCode = http?.statusCode
            let statusText = statusCode.map { HTTPURLResponse.localizedString(forStatusCode: $0) } ?? "OK"

            var respHeaders: [HTTPKeyValue] = []
            if let allHeaders = http?.allHeaderFields {
                for (k, v) in allHeaders {
                    respHeaders.append(HTTPKeyValue(name: String(describing: k), value: String(describing: v)))
                }
                respHeaders.sort { $0.name.lowercased() < $1.name.lowercased() }
            }

            let rawText = String(data: data, encoding: .utf8) ?? "<Binary Data \(data.count) bytes>"
            var displayBody = rawText
            var isJSON = false
            let trimmedBody = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmedBody.hasPrefix("{") || trimmedBody.hasPrefix("[") {
                if let pretty = try? DevToolsEngine.formatJSON(rawText, indentSpaces: 2, sortedKeys: false) {
                    displayBody = pretty
                    isJSON = true
                }
            }

            return HTTPClientResponse(
                statusCode: statusCode,
                statusText: statusText,
                durationMs: elapsedMs,
                responseSizeBytes: data.count,
                headers: respHeaders,
                body: displayBody,
                isJSON: isJSON,
                errorMessage: nil
            )
        } catch {
            let elapsedMs = (CFAbsoluteTimeGetCurrent() - start) * 1000.0
            return HTTPClientResponse(
                statusCode: nil,
                statusText: OmniL10n.loc("请求失败"),
                durationMs: elapsedMs,
                responseSizeBytes: 0,
                headers: [],
                body: "",
                isJSON: false,
                errorMessage: error.localizedDescription
            )
        }
    }

    // MARK: - Helpers

    private static func tokenizeShellArgs(_ input: String) -> [String] {
        var tokens: [String] = []
        var current = ""
        var inSingleQuote = false
        var inDoubleQuote = false
        var escaping = false

        for ch in input {
            if escaping {
                current.append(ch)
                escaping = false
                continue
            }
            if ch == "\\" && !inSingleQuote {
                escaping = true
                continue
            }
            if ch == "'" && !inDoubleQuote {
                inSingleQuote.toggle()
                continue
            }
            if ch == "\"" && !inSingleQuote {
                inDoubleQuote.toggle()
                continue
            }
            if !inSingleQuote && !inDoubleQuote && (ch.isWhitespace || ch.isNewline) {
                if !current.isEmpty {
                    tokens.append(current)
                    current = ""
                }
                continue
            }
            current.append(ch)
        }
        if !current.isEmpty {
            tokens.append(current)
        }
        return tokens
    }

    private static func escapeDoubleQuoted(_ text: String) -> String {
        text.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }

    private static func jsStringLiteral(_ text: String) -> String {
        let escaped = text
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\r", with: "\\r")
            .replacingOccurrences(of: "\t", with: "\\t")
        return "\"\(escaped)\""
    }
}
