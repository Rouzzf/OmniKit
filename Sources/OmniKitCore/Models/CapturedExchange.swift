import Foundation

public struct HTTPHeaderField: Identifiable, Hashable, Codable, Sendable {
    public let id: UUID
    public let name: String
    public let value: String

    public init(id: UUID = UUID(), name: String, value: String) {
        self.id = id
        self.name = name
        self.value = value
    }
}

public struct CapturedExchange: Identifiable, Codable, Sendable, Equatable {
    public let id: UUID
    public let method: String
    public let scheme: String
    public let host: String
    public let port: Int
    public let path: String
    public let fullURL: String
    public var statusCode: Int?
    public var statusText: String?
    public let requestHeaders: [HTTPHeaderField]
    public let requestBody: Data
    public var responseHeaders: [HTTPHeaderField]
    public var responseBody: Data
    public var contentType: String?
    public var requestBytes: Int
    public var responseBytes: Int
    public var durationMs: Int
    public let startedAt: Date
    public let isTunnel: Bool
    public var errorMessage: String?

    public init(
        id: UUID = UUID(),
        method: String,
        scheme: String,
        host: String,
        port: Int,
        path: String,
        fullURL: String,
        statusCode: Int? = nil,
        statusText: String? = nil,
        requestHeaders: [HTTPHeaderField] = [],
        requestBody: Data = Data(),
        responseHeaders: [HTTPHeaderField] = [],
        responseBody: Data = Data(),
        contentType: String? = nil,
        requestBytes: Int = 0,
        responseBytes: Int = 0,
        durationMs: Int = 0,
        startedAt: Date = Date(),
        isTunnel: Bool = false,
        errorMessage: String? = nil
    ) {
        self.id = id
        self.method = method
        self.scheme = scheme
        self.host = host
        self.port = port
        self.path = path
        self.fullURL = fullURL
        self.statusCode = statusCode
        self.statusText = statusText
        self.requestHeaders = requestHeaders
        self.requestBody = requestBody
        self.responseHeaders = responseHeaders
        self.responseBody = responseBody
        self.contentType = contentType
        self.requestBytes = requestBytes
        self.responseBytes = responseBytes
        self.durationMs = durationMs
        self.startedAt = startedAt
        self.isTunnel = isTunnel
        self.errorMessage = errorMessage
    }

    public var isJSON: Bool {
        if let ct = contentType?.lowercased(), ct.contains("json") {
            return true
        }
        return Self.looksLikeJSON(responseBody)
    }

    public var isRequestJSON: Bool {
        if requestHeaders.contains(where: { $0.name.lowercased() == "content-type" && $0.value.lowercased().contains("json") }) {
            return true
        }
        return Self.looksLikeJSON(requestBody)
    }

    private static func looksLikeJSON(_ data: Data) -> Bool {
        for byte in data {
            switch byte {
            case 0x20, 0x09, 0x0A, 0x0D:
                continue
            case UInt8(ascii: "{"), UInt8(ascii: "["):
                return true
            default:
                return false
            }
        }
        return false
    }

    public var prettyRequestBody: String {
        Self.prettyPrintBody(requestBody)
    }

    public var prettyResponseBody: String {
        Self.prettyPrintBody(responseBody)
    }

    private static func prettyPrintBody(_ data: Data) -> String {
        guard !data.isEmpty else { return "" }
        guard let raw = String(data: data, encoding: .utf8) else {
            return OmniL10n.locf("<二进制数据 · %@ 字节>", "\(data.count)")
        }
        if let formatted = try? DevToolsEngine.formatJSON(raw, indentSpaces: 2, sortedKeys: true) {
            return formatted
        }
        return raw
    }

    public static func shellSingleQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    public var cURLCommand: String {
        if isTunnel {
            let formattedHost = host.contains(":") ? "[\(host)]" : host
            let urlStr = "https://\(formattedHost)\(port == 443 ? "" : ":\(port)")\(path)"
            return "curl -I \(Self.shellSingleQuote(urlStr))"
        }
        let isSimpleMethod = !method.isEmpty && method.unicodeScalars.allSatisfy {
            ($0.value >= 65 && $0.value <= 90) || ($0.value >= 97 && $0.value <= 122)
        }
        let formattedMethod = isSimpleMethod ? method : Self.shellSingleQuote(method)
        var lines: [String] = ["curl -X \(formattedMethod) \(Self.shellSingleQuote(fullURL))"]
        for header in requestHeaders {
            let lower = header.name.lowercased()
            if lower == "host" || lower == "content-length" || lower == "proxy-connection" {
                continue
            }
            lines.append("  -H \(Self.shellSingleQuote("\(header.name): \(header.value)"))")
        }
        if !requestBody.isEmpty, let bodyStr = String(data: requestBody, encoding: .utf8) {
            lines.append("  --data-raw \(Self.shellSingleQuote(bodyStr))")
        }
        return lines.joined(separator: " \\\n")
    }
}
