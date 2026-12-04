import Foundation

public enum HTTPPacketParser {
    public struct ParsedRequestHead: Sendable, Equatable {
        public let method: String
        public let target: String
        public let httpVersion: String
        public let host: String
        public let port: Int
        public let path: String
        public let scheme: String
        public let headers: [HTTPHeaderField]
        public let isConnect: Bool
        public let headerEndIndex: Int
        public let contentLength: Int
        public let isChunked: Bool

        public var fullURL: String {
            let formattedHost = host.contains(":") ? "[\(host)]" : host
            if isConnect {
                return "https://\(formattedHost)\(port == 443 ? "" : ":\(port)")"
            }
            let defaultPort = (scheme == "https") ? 443 : 80
            let portSuffix = (port == defaultPort) ? "" : ":\(port)"
            return "\(scheme)://\(formattedHost)\(portSuffix)\(path)"
        }
    }

    public struct ParsedResponseHead: Sendable, Equatable {
        public let statusCode: Int
        public let statusText: String
        public let headers: [HTTPHeaderField]
        public let headerEndIndex: Int
        public let contentLength: Int?
        public let isChunked: Bool
        public let contentType: String?
    }

    public static func findHeaderSeparator(in rawData: Data) -> Range<Int>? {
        let data = Data(rawData)
        let crlf = Data([0x0D, 0x0A, 0x0D, 0x0A])
        let lf = Data([0x0A, 0x0A])
        let crlfRange = data.range(of: crlf)
        let lfRange = data.range(of: lf)
        switch (crlfRange, lfRange) {
        case let (c?, l?):
            return c.lowerBound <= l.lowerBound ? c : l
        case let (c?, nil):
            return c
        case let (nil, l?):
            return l
        case (nil, nil):
            return nil
        }
    }

    public static func parseRequestHead(_ rawData: Data) -> ParsedRequestHead? {
        let data = Data(rawData)
        guard let sep = findHeaderSeparator(in: data) else { return nil }
        let headData = data.subdata(in: 0..<sep.lowerBound)
        guard let headString = String(data: headData, encoding: .utf8) ?? String(data: headData, encoding: .isoLatin1) else {
            return nil
        }

        let lines = splitHeaderLines(headString)
        guard let requestLine = lines.first, !requestLine.isEmpty else { return nil }

        let parts = requestLine.split(separator: " ", maxSplits: 2).map(String.init)
        guard parts.count >= 2 else { return nil }

        let method = parts[0].uppercased()
        let target = parts[1]
        let version = parts.count >= 3 ? parts[2] : "HTTP/1.1"
        let isConnect = method == "CONNECT"

        var headers: [HTTPHeaderField] = []
        var hostHeaderValue: String?
        var contentLength = 0
        var isChunked = false

        for line in lines.dropFirst() where !line.isEmpty {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let name = String(line[..<colon]).trimmingCharacters(in: .whitespaces)
            let value = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            headers.append(HTTPHeaderField(name: name, value: value))

            let lower = name.lowercased()
            if lower == "host" {
                hostHeaderValue = value
            } else if lower == "content-length", let len = Int(value) {
                contentLength = max(0, len)
            } else if lower == "transfer-encoding", value.lowercased().contains("chunked") {
                isChunked = true
            }
        }

        var scheme = isConnect ? "https" : "http"
        var host = ""
        var port = isConnect ? 443 : 80
        var path = "/"

        if isConnect {
            guard let hp = splitHostAndPort(target, defaultPort: 443) else { return nil }
            host = hp.host
            port = hp.port
            path = "/"
        } else if let schemeRange = target.range(of: "://") {
            let parsedScheme = String(target[..<schemeRange.lowerBound]).lowercased()
            guard !parsedScheme.isEmpty else { return nil }
            scheme = parsedScheme
            let defaultPort = (scheme == "https") ? 443 : 80
            let afterScheme = target[schemeRange.upperBound...]
            let authorityEnd = afterScheme.firstIndex(where: { $0 == "/" || $0 == "?" || $0 == "#" }) ?? afterScheme.endIndex
            let authority = String(afterScheme[..<authorityEnd])
            let authorityHostPort = authority.split(separator: "@", maxSplits: 1).last.map(String.init) ?? authority
            guard let hp = splitHostAndPort(authorityHostPort, defaultPort: defaultPort) else { return nil }
            host = hp.host
            port = hp.port
            let rawPathAndQuery = afterScheme[authorityEnd...]
            if rawPathAndQuery.isEmpty {
                path = "/"
            } else if rawPathAndQuery.hasPrefix("/") {
                path = String(rawPathAndQuery.split(separator: "#", maxSplits: 1).first ?? "")
            } else {
                path = "/" + String(rawPathAndQuery.split(separator: "#", maxSplits: 1).first ?? "")
            }
        } else if let hostHeaderValue {
            guard let hp = splitHostAndPort(hostHeaderValue, defaultPort: 80) else { return nil }
            host = hp.host
            port = hp.port
            path = target.hasPrefix("/") ? target : "/\(target)"
        }

        guard !host.isEmpty, (1...65535).contains(port) else { return nil }

        return ParsedRequestHead(
            method: method,
            target: target,
            httpVersion: version,
            host: host,
            port: port,
            path: path,
            scheme: scheme,
            headers: headers,
            isConnect: isConnect,
            headerEndIndex: sep.upperBound,
            contentLength: contentLength,
            isChunked: isChunked
        )
    }

    public static func parseResponseHead(_ rawData: Data) -> ParsedResponseHead? {
        let data = Data(rawData)
        guard let sep = findHeaderSeparator(in: data) else { return nil }
        let headData = data.subdata(in: 0..<sep.lowerBound)
        guard let headString = String(data: headData, encoding: .utf8) ?? String(data: headData, encoding: .isoLatin1) else {
            return nil
        }

        let lines = splitHeaderLines(headString)
        guard let statusLine = lines.first, statusLine.hasPrefix("HTTP/") else { return nil }

        let parts = statusLine.split(separator: " ", maxSplits: 2).map(String.init)
        guard parts.count >= 2, let statusCode = Int(parts[1]) else { return nil }
        let statusText = parts.count >= 3 ? parts[2] : ""

        var headers: [HTTPHeaderField] = []
        var contentLength: Int?
        var isChunked = false
        var contentType: String?

        for line in lines.dropFirst() where !line.isEmpty {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let name = String(line[..<colon]).trimmingCharacters(in: .whitespaces)
            let value = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            headers.append(HTTPHeaderField(name: name, value: value))

            let lower = name.lowercased()
            if lower == "content-length", let len = Int(value) {
                contentLength = max(0, len)
            } else if lower == "transfer-encoding", value.lowercased().contains("chunked") {
                isChunked = true
            } else if lower == "content-type" {
                contentType = value
            }
        }

        return ParsedResponseHead(
            statusCode: statusCode,
            statusText: statusText,
            headers: headers,
            headerEndIndex: sep.upperBound,
            contentLength: contentLength,
            isChunked: isChunked,
            contentType: contentType
        )
    }

    public static func decodeChunkedBody(_ rawData: Data) -> Data {
        let data = Data(rawData)
        var result = Data()
        var offset = 0
        let lf = Data([0x0A])

        while offset < data.count {
            guard let lineEnd = data.range(of: lf, in: offset..<data.count) else {
                result.append(data.subdata(in: offset..<data.count))
                break
            }
            var sizeEnd = lineEnd.lowerBound
            if sizeEnd > offset && data[sizeEnd - 1] == 0x0D {
                sizeEnd -= 1
            }
            let sizeLineData = data.subdata(in: offset..<sizeEnd)
            let sizeLine = (String(data: sizeLineData, encoding: .ascii) ?? "")
                .split(separator: ";")
                .first
                .map { String($0).trimmingCharacters(in: .whitespaces) } ?? ""
            if sizeLine.hasPrefix("-") {
                return result
            }
            guard let chunkSize = Int(sizeLine, radix: 16), chunkSize >= 0 else {
                result.append(data.subdata(in: offset..<data.count))
                break
            }
            if chunkSize == 0 {
                break
            }
            let chunkStart = lineEnd.upperBound
            let (rawChunkEnd, overflow) = chunkStart.addingReportingOverflow(chunkSize)
            let chunkEnd = overflow ? data.count : min(data.count, rawChunkEnd)
            if chunkStart < chunkEnd {
                result.append(data.subdata(in: chunkStart..<chunkEnd))
            }
            var nextOffset = chunkEnd
            if nextOffset + 1 < data.count && data[nextOffset] == 0x0D && data[nextOffset + 1] == 0x0A {
                nextOffset += 2
            } else if nextOffset < data.count && data[nextOffset] == 0x0A {
                nextOffset += 1
            }
            offset = nextOffset
        }

        return result
    }

    public static func buildUpstreamRequestData(head: ParsedRequestHead, body: Data) -> Data {
        var lines: [String] = ["\(head.method) \(head.path) HTTP/1.1"]
        var hasHost = false
        for h in head.headers {
            let lower = h.name.lowercased()
            if lower == "proxy-connection" || lower == "connection" || lower == "accept-encoding" {
                continue
            }
            if head.isChunked && (lower == "transfer-encoding" || lower == "content-length") {
                continue
            }
            if lower == "host" { hasHost = true }
            lines.append("\(h.name): \(h.value)")
        }
        if head.isChunked {
            lines.append("Content-Length: \(body.count)")
        }
        if !hasHost {
            let formattedHost = head.host.contains(":") ? "[\(head.host)]" : head.host
            let defaultPort = (head.scheme == "https") ? 443 : 80
            let hostValue = (head.port == defaultPort) ? formattedHost : "\(formattedHost):\(head.port)"
            lines.append("Host: \(hostValue)")
        }
        lines.append("Accept-Encoding: identity")
        lines.append("Connection: close")

        let headerBlock = lines.joined(separator: "\r\n") + "\r\n\r\n"
        var out = Data(headerBlock.utf8)
        out.append(body)
        return out
    }

    private static func splitHeaderLines(_ headString: String) -> [String] {
        headString
            .replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n")
    }

    private static func splitHostAndPort(_ rawToken: String, defaultPort: Int) -> (host: String, port: Int)? {
        let token = rawToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else { return nil }
        if token.hasPrefix("[") {
            guard let closeIdx = token.firstIndex(of: "]") else { return nil }
            let host = String(token[token.index(after: token.startIndex)..<closeIdx])
            guard !host.isEmpty else { return nil }
            let rest = token[token.index(after: closeIdx)...]
            if rest.isEmpty {
                return (host, defaultPort)
            }
            guard rest.hasPrefix(":"),
                  let parsedPort = Int(rest.dropFirst()),
                  (1...65535).contains(parsedPort) else {
                return nil
            }
            return (host, parsedPort)
        }
        if let firstColon = token.firstIndex(of: ":"),
           let lastColon = token.lastIndex(of: ":") {
            if firstColon != lastColon {
                // Bare IPv6 literal without brackets
                return (token, defaultPort)
            }
            let portSubstring = token[token.index(after: lastColon)...]
            guard let parsedPort = Int(portSubstring),
                  (1...65535).contains(parsedPort) else {
                return nil
            }
            let host = String(token[..<lastColon])
            return host.isEmpty ? nil : (host, parsedPort)
        }
        return (token, defaultPort)
    }
}
