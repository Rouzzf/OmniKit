import Darwin
import Foundation
import Network

public struct PublicIPInfo: Sendable, Equatable {
    public let ip: String
    public let country: String
    public let countryCode: String
    public let region: String
    public let city: String
    public let isp: String
    public let asn: String
    public let timezone: String
    public let latencyMs: Int
    public let fetchedAt: Date

    public init(
        ip: String,
        country: String = "",
        countryCode: String = "",
        region: String = "",
        city: String = "",
        isp: String = "",
        asn: String = "",
        timezone: String = "",
        latencyMs: Int = 0,
        fetchedAt: Date = Date()
    ) {
        self.ip = ip
        self.country = country
        self.countryCode = countryCode
        self.region = region
        self.city = city
        self.isp = isp
        self.asn = asn
        self.timezone = timezone
        self.latencyMs = latencyMs
        self.fetchedAt = fetchedAt
    }

    public var flagEmoji: String {
        let code = countryCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard code.count == 2,
              code.unicodeScalars.allSatisfy({ $0.value >= 65 && $0.value <= 90 }) else {
            return "🌐"
        }
        let base: UInt32 = 127397
        var scalars = String.UnicodeScalarView()
        for scalar in code.unicodeScalars {
            if let regional = UnicodeScalar(base + scalar.value) {
                scalars.append(regional)
            }
        }
        return scalars.count == 2 ? String(scalars) : "🌐"
    }

    public var hasGeoDetails: Bool {
        !country.isEmpty || !region.isEmpty || !city.isEmpty || !isp.isEmpty
    }

    private var deduplicatedGeoParts: [String] {
        var result: [String] = []
        for raw in [country, region, city] {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            if !result.contains(where: { $0.caseInsensitiveCompare(trimmed) == .orderedSame }) {
                result.append(trimmed)
            }
        }
        return result
    }

    public var locationDisplay: String {
        let parts = deduplicatedGeoParts
        if parts.isEmpty { return OmniL10n.loc("未知归属地") }
        return "\(flagEmoji) " + parts.joined(separator: " · ")
    }

    public var compactGeoSummary: String {
        var parts = deduplicatedGeoParts
        let trimmedISP = isp.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedASN = asn.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedISP.isEmpty {
            parts.append(trimmedISP)
        } else if !trimmedASN.isEmpty {
            parts.append(trimmedASN)
        }
        return parts.isEmpty ? OmniL10n.loc("未知归属地") : parts.joined(separator: " · ")
    }
}

public struct DNSLookupResult: Sendable, Equatable {
    public let host: String
    public let ipv4Addresses: [String]
    public let ipv6Addresses: [String]
    public let latencyMs: Int
    public let errorMessage: String?

    public init(
        host: String,
        ipv4Addresses: [String] = [],
        ipv6Addresses: [String] = [],
        latencyMs: Int = 0,
        errorMessage: String? = nil
    ) {
        self.host = host
        self.ipv4Addresses = ipv4Addresses
        self.ipv6Addresses = ipv6Addresses
        self.latencyMs = latencyMs
        self.errorMessage = errorMessage
    }
}

public struct TCPPingResult: Sendable, Equatable {
    public let host: String
    public let port: UInt16
    public let reachable: Bool
    public let latencyMs: Int
    public let errorMessage: String?

    public init(host: String, port: UInt16, reachable: Bool, latencyMs: Int, errorMessage: String? = nil) {
        self.host = host
        self.port = port
        self.reachable = reachable
        self.latencyMs = latencyMs
        self.errorMessage = errorMessage
    }
}

public enum NetworkDiagnosticsEngine {
    private static let ephemeralSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 4.0
        config.timeoutIntervalForResource = 4.5
        return URLSession(configuration: config)
    }()

    private static let directSession: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.connectionProxyDictionary = [:]
        config.timeoutIntervalForRequest = 3.5
        config.timeoutIntervalForResource = 4.0
        return URLSession(configuration: config)
    }()

    public static func parsePublicIPJSON(_ data: Data, latencyMs: Int = 0, fetchedAt: Date = Date()) -> PublicIPInfo? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }

        if let ok = root["success"] as? Bool, !ok {
            return nil
        }
        if let status = (root["status"] as? String)?.lowercased(), status == "fail" {
            return nil
        }

        // Handle myip.ipip.net `{ "ret": "ok", "data": { "ip": "...", "location": ["中国", "广东", "深圳", "", "电信"] } }`
        if let dataObj = root["data"] as? [String: Any],
           let nestedIP = (dataObj["ip"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !nestedIP.isEmpty {
            let loc = (dataObj["location"] as? [String])?.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) } ?? []
            let country = loc.count > 0 ? loc[0] : ""
            let region = loc.count > 1 ? loc[1] : ""
            let city = loc.count > 2 ? loc[2] : ""
            let isp = loc.count > 4 ? loc[4] : (loc.count > 3 ? loc[3] : "")
            let code = (country == "中国") ? "CN" : ""
            return PublicIPInfo(
                ip: nestedIP,
                country: country,
                countryCode: code,
                region: region,
                city: city,
                isp: isp,
                latencyMs: latencyMs,
                fetchedAt: fetchedAt
            )
        }

        let ipRaw = (root["ip"] as? String)
            ?? (root["ipAddress"] as? String)
            ?? (root["query"] as? String)
            ?? ""
        let ip = ipRaw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !ip.isEmpty else {
            return nil
        }

        let connObj = root["connection"] as? [String: Any]
        let tzObj = root["timezone"] as? [String: Any]

        var countryCode = (root["country_code"] as? String)
            ?? (root["countryCode"] as? String)
            ?? (root["short_name"] as? String)
            ?? ""
        countryCode = countryCode.trimmingCharacters(in: .whitespacesAndNewlines)

        let rawCountryField = (root["country"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let rawCountryIsISOCode = (rawCountryField?.count == 2) && (rawCountryField?.allSatisfy(\.isASCII) ?? false)
        if countryCode.isEmpty, rawCountryIsISOCode, let c = rawCountryField {
            countryCode = c.uppercased()
        }

        var country = (root["country_name"] as? String)
            ?? (root["countryName"] as? String)
            ?? (rawCountryIsISOCode ? nil : rawCountryField)
            ?? ""
        country = country.trimmingCharacters(in: .whitespacesAndNewlines)

        if countryCode.count == 2,
           countryCode.allSatisfy(\.isASCII),
           (country.isEmpty || country.allSatisfy(\.isASCII)),
           let localized = Locale(identifier: "zh-Hans").localizedString(forRegionCode: countryCode.uppercased()),
           !localized.isEmpty {
            country = localized
        }

        let region = ((root["region"] as? String)
            ?? (root["regionName"] as? String)
            ?? (root["province"] as? String)
            ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        let city = ((root["city"] as? String)
            ?? (root["cityName"] as? String)
            ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        var asnStr = ""
        if let asnNum = connObj?["asn"] as? Int {
            asnStr = "AS\(asnNum)"
        } else if let asnRaw = connObj?["asn"] as? String, !asnRaw.isEmpty {
            asnStr = asnRaw.uppercased().hasPrefix("AS") ? asnRaw : "AS\(asnRaw)"
        } else if let asnNum = root["asn"] as? Int {
            asnStr = "AS\(asnNum)"
        } else if let asnRaw = root["asn"] as? String, !asnRaw.isEmpty {
            asnStr = asnRaw.uppercased().hasPrefix("AS") ? asnRaw : "AS\(asnRaw)"
        } else if let asStr = root["as"] as? String, !asStr.isEmpty {
            asnStr = String(asStr.split(separator: " ").first ?? Substring(asStr))
        }

        var isp = ((connObj?["isp"] as? String)
            ?? (connObj?["org"] as? String)
            ?? (root["isp"] as? String)
            ?? (root["organization"] as? String)
            ?? (root["asnOrganization"] as? String)
            ?? (root["org"] as? String)
            ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        // Split ipinfo.io `"org": "AS60068 Datacamp Limited"`
        if isp.uppercased().hasPrefix("AS"), let firstSpace = isp.firstIndex(of: " ") {
            let prefixToken = String(isp[..<firstSpace])
            let suffix = prefixToken.dropFirst(2)
            if !suffix.isEmpty && suffix.allSatisfy(\.isNumber) {
                if asnStr.isEmpty {
                    asnStr = prefixToken.uppercased()
                }
                isp = String(isp[isp.index(after: firstSpace)...]).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }

        var timezone = ""
        if let tzId = tzObj?["id"] as? String {
            timezone = tzId
        } else if let tzStr = root["timezone"] as? String {
            timezone = tzStr
        } else if let tzArr = root["timeZones"] as? [String], let firstTZ = tzArr.first {
            timezone = firstTZ
        }

        return PublicIPInfo(
            ip: ip,
            country: country,
            countryCode: countryCode.uppercased(),
            region: region,
            city: city,
            isp: isp,
            asn: asnStr,
            timezone: timezone.trimmingCharacters(in: .whitespacesAndNewlines),
            latencyMs: latencyMs,
            fetchedAt: fetchedAt
        )
    }

    public static func lookupIPGeolocation(ip rawIP: String) async -> PublicIPInfo? {
        let cleanIP = stripBracketsAndScope(rawIP)
        guard !cleanIP.isEmpty else { return nil }
        guard let encodedIP = cleanIP.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else {
            return nil
        }

        let endpoints = [
            "https://ipwho.is/\(encodedIP)?lang=zh-CN",
            "https://api.ip.sb/geoip/\(encodedIP)",
            "https://freeipapi.com/api/json/\(encodedIP)",
            "https://ipinfo.io/\(encodedIP)/json"
        ]

        let session = ephemeralSession

        for rawURL in endpoints {
            guard let url = URL(string: rawURL) else { continue }
            var req = URLRequest(url: url)
            req.setValue("OmniKit/1.0", forHTTPHeaderField: "User-Agent")
            let start = Date()
            do {
                let (data, resp) = try await session.data(for: req)
                guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                    continue
                }
                let ms = max(1, Int((Date().timeIntervalSince(start) * 1000).rounded()))
                if let parsed = parsePublicIPJSON(data, latencyMs: ms), parsed.hasGeoDetails {
                    return parsed
                }
            } catch {
                continue
            }
        }
        return nil
    }

    public static func fetchPublicIP() async -> PublicIPInfo? {
        let endpoints = [
            "https://ipwho.is/?lang=zh-CN",
            "https://api.ip.sb/geoip",
            "https://freeipapi.com/api/json",
            "https://ipinfo.io/json",
            "https://ipapi.co/json/",
            "https://api.ipify.org?format=json"
        ]

        let session = ephemeralSession

        for rawURL in endpoints {
            guard let url = URL(string: rawURL) else { continue }
            var req = URLRequest(url: url)
            req.setValue("OmniKit/1.0", forHTTPHeaderField: "User-Agent")
            let start = Date()
            do {
                let (data, resp) = try await session.data(for: req)
                guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                    continue
                }
                let ms = max(1, Int((Date().timeIntervalSince(start) * 1000).rounded()))
                if let parsed = parsePublicIPJSON(data, latencyMs: ms) {
                    if parsed.hasGeoDetails {
                        return parsed
                    }
                    if let enriched = await lookupIPGeolocation(ip: parsed.ip) {
                        return PublicIPInfo(
                            ip: parsed.ip,
                            country: enriched.country,
                            countryCode: enriched.countryCode,
                            region: enriched.region,
                            city: enriched.city,
                            isp: enriched.isp,
                            asn: enriched.asn,
                            timezone: enriched.timezone,
                            latencyMs: ms,
                            fetchedAt: parsed.fetchedAt
                        )
                    }
                    return parsed
                }
            } catch {
                continue
            }
        }
        return nil
    }

    public static func fetchDomesticDirectIP() async -> PublicIPInfo? {
        let endpoints = [
            "https://ip.useragentinfo.com/json",
            "https://myip.ipip.net/json"
        ]

        let session = directSession

        for rawURL in endpoints {
            guard let url = URL(string: rawURL) else { continue }
            var req = URLRequest(url: url)
            req.setValue("OmniKit/1.0", forHTTPHeaderField: "User-Agent")
            let start = Date()
            do {
                let (data, resp) = try await session.data(for: req)
                guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                    continue
                }
                let ms = max(1, Int((Date().timeIntervalSince(start) * 1000).rounded()))
                if let parsed = parsePublicIPJSON(data, latencyMs: ms) {
                    return parsed
                }
            } catch {
                continue
            }
        }
        return nil
    }

    public static func stripBracketsAndScope(_ rawIP: String) -> String {
        var ip = rawIP.trimmingCharacters(in: .whitespacesAndNewlines)
        if ip.hasPrefix("[") && ip.hasSuffix("]") && ip.count >= 2 {
            ip = String(ip.dropFirst().dropLast())
        }
        if let pct = ip.firstIndex(of: "%") {
            ip = String(ip[..<pct])
        }
        return ip
    }

    public static func classifyIP(_ rawIP: String) -> String? {
        let ip = stripBracketsAndScope(rawIP).lowercased()
        guard !ip.isEmpty else { return nil }

        if ip == "localhost" || ip == "::1" {
            return "🏠 本机回环"
        }

        // Known public DNS resolvers
        switch ip {
        case "1.1.1.1", "1.0.0.1", "2606:4700:4700::1111":
            return "☁️ Cloudflare DNS"
        case "8.8.8.8", "8.8.4.4", "2001:4860:4860::8888":
            return "🌐 Google DNS"
        case "223.5.5.5", "223.6.6.6":
            return "🇨🇳 阿里 DNS"
        case "119.29.29.29":
            return "🇨🇳 腾讯 DNSPod"
        case "114.114.114.114":
            return "🇨🇳 114 DNS"
        default:
            break
        }

        var v4 = in_addr()
        if inet_pton(AF_INET, ip, &v4) == 1 {
            let hostOrder = UInt32(bigEndian: v4.s_addr)
            let a = Int((hostOrder >> 24) & 0xFF)
            let b = Int((hostOrder >> 16) & 0xFF)
            let c = Int((hostOrder >> 8) & 0xFF)
            let d = Int(hostOrder & 0xFF)
            return classifyIPv4Octets(a, b, c, d)
        }

        var v6 = in6_addr()
        if inet_pton(AF_INET6, ip, &v6) == 1 {
            let bytes = withUnsafeBytes(of: v6) { Array($0) }
            // Loopback ::1
            if bytes.dropLast().allSatisfy({ $0 == 0 }) && bytes.last == 1 {
                return "🏠 本机回环"
            }
            // IPv4-mapped IPv6 ::ffff:a.b.c.d
            if bytes[0..<10].allSatisfy({ $0 == 0 }) && bytes[10] == 0xff && bytes[11] == 0xff {
                return classifyIPv4Octets(Int(bytes[12]), Int(bytes[13]), Int(bytes[14]), Int(bytes[15]))
            }
            // Link-local fe80::/10
            if bytes[0] == 0xfe && (bytes[1] & 0xc0) == 0x80 {
                return "🔗 链路本地"
            }
            // Unique local fc00::/7
            if (bytes[0] & 0xfe) == 0xfc {
                return "🏢 局域网内网"
            }
            // Multicast ff00::/8
            if bytes[0] == 0xff {
                return "📡 组播/广播"
            }
        }

        return nil
    }

    private static func classifyIPv4Octets(_ a: Int, _ b: Int, _ c: Int, _ d: Int) -> String? {
        if a == 127 {
            return "🏠 本机回环"
        }
        if a == 255 && b == 255 && c == 255 && d == 255 {
            return "📡 组播/广播"
        }
        if a == 198 && (b == 18 || b == 19) {
            return "🛡️ 虚拟隧道 (TUN)"
        }
        if a == 100 && (64...127).contains(b) {
            return "🛡️ 虚拟隧道 (TUN)"
        }
        if a == 10 || (a == 192 && b == 168) || (a == 172 && (16...31).contains(b)) {
            return "🏢 局域网内网"
        }
        if a == 169 && b == 254 {
            return "🔗 链路本地"
        }
        if (224...239).contains(a) {
            return "📡 组播/广播"
        }
        return nil
    }

    public static func readLocalNetworkTopology() -> (gateway: String?, dnsServers: [String]) {
        var dns: [String] = []
        if let resolv = try? String(contentsOfFile: "/etc/resolv.conf", encoding: .utf8) {
            for line in resolv.components(separatedBy: .newlines) {
                let parts = line.trimmingCharacters(in: .whitespaces).split(whereSeparator: { $0.isWhitespace })
                if parts.count >= 2 && parts[0] == "nameserver" {
                    let server = String(parts[1])
                    if !server.isEmpty && !dns.contains(server) {
                        dns.append(server)
                    }
                }
            }
        }
        if dns.isEmpty {
            let scutilOut = runUtility("/usr/sbin/scutil", arguments: ["--dns"])
            for line in scutilOut.components(separatedBy: .newlines) {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                if trimmed.hasPrefix("nameserver["), let colon = trimmed.firstIndex(of: ":") {
                    let server = trimmed[trimmed.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                    if !server.isEmpty && !dns.contains(server) {
                        dns.append(server)
                    }
                }
            }
        }

        var gateway: String?
        let routeOut = runUtility("/sbin/route", arguments: ["-n", "get", "default"])
        for line in routeOut.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("gateway:") {
                let gw = trimmed.dropFirst("gateway:".count).trimmingCharacters(in: .whitespaces)
                if !gw.isEmpty {
                    gateway = gw
                    break
                }
            }
        }

        return (gateway, dns)
    }

    private static func runUtility(_ path: String, arguments: [String]) -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        let stdout = Pipe()
        process.standardOutput = stdout
        process.standardError = FileHandle.nullDevice
        let timeoutItem = DispatchWorkItem { [weak process] in
            guard let process, process.isRunning else { return }
            process.terminate()
        }
        do {
            try process.run()
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 5.0, execute: timeoutItem)
            let data = stdout.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            timeoutItem.cancel()
            return String(decoding: data, as: UTF8.self)
        } catch {
            timeoutItem.cancel()
            return ""
        }
    }

    public static func dnsLookup(host: String) async -> DNSLookupResult {
        let trimmed = host.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanHost: String
        if trimmed.contains("://"), let urlHost = URL(string: trimmed)?.host, !urlHost.isEmpty {
            cleanHost = urlHost
        } else {
            let strippedScheme: String
            let lower = trimmed.lowercased()
            if lower.hasPrefix("https://") {
                strippedScheme = String(trimmed.dropFirst("https://".count))
            } else if lower.hasPrefix("http://") {
                strippedScheme = String(trimmed.dropFirst("http://".count))
            } else {
                strippedScheme = trimmed
            }
            let hostAndPort = strippedScheme.split(separator: "/", maxSplits: 1).first.map(String.init) ?? ""
            let withoutQuery = hostAndPort.split(separator: "?", maxSplits: 1).first.map(String.init) ?? ""
            cleanHost = NetworkConnectionEntry.splitEndpoint(withoutQuery).address
        }

        guard !cleanHost.isEmpty else {
            return DNSLookupResult(host: host, errorMessage: OmniL10n.loc("请输入有效域名"))
        }

        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let start = Date()
                var hints = addrinfo()
                hints.ai_family = AF_UNSPEC
                hints.ai_socktype = SOCK_STREAM

                var res: UnsafeMutablePointer<addrinfo>?
                let status = getaddrinfo(cleanHost, nil, &hints, &res)
                let ms = max(1, Int((Date().timeIntervalSince(start) * 1000).rounded()))

                guard status == 0, let first = res else {
                    let msg = String(cString: gai_strerror(status))
                    continuation.resume(returning: DNSLookupResult(host: cleanHost, latencyMs: ms, errorMessage: msg))
                    return
                }
                defer { freeaddrinfo(first) }

                var v4: [String] = []
                var v6: [String] = []
                var cursor: UnsafeMutablePointer<addrinfo>? = first

                while let info = cursor {
                    let addr = info.pointee
                    var buffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    if let sa = addr.ai_addr,
                       getnameinfo(sa, socklen_t(addr.ai_addrlen), &buffer, socklen_t(buffer.count), nil, 0, NI_NUMERICHOST) == 0 {
                        let ipStr = String(cString: buffer)
                        if addr.ai_family == AF_INET && !v4.contains(ipStr) {
                            v4.append(ipStr)
                        } else if addr.ai_family == AF_INET6 && !v6.contains(ipStr) {
                            v6.append(ipStr)
                        }
                    }
                    cursor = addr.ai_next
                }

                continuation.resume(returning: DNSLookupResult(
                    host: cleanHost,
                    ipv4Addresses: v4,
                    ipv6Addresses: v6,
                    latencyMs: ms
                ))
            }
        }
    }

    public static func tcpPing(host: String, port: UInt16) async -> TCPPingResult {
        let cleanHost = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanHost.isEmpty, port > 0 else {
            return TCPPingResult(host: host, port: port, reachable: false, latencyMs: 0, errorMessage: OmniL10n.loc("无效主机或端口"))
        }

        return await withCheckedContinuation { continuation in
            let queue = DispatchQueue(label: "com.omnikit.tcpping")
            let conn = NWConnection(
                host: NWEndpoint.Host(cleanHost),
                port: NWEndpoint.Port(rawValue: port) ?? 443,
                using: .tcp
            )
            let start = Date()
            final class OnceGate: @unchecked Sendable {
                private let lock = NSLock()
                private var fired = false
                func run(_ block: () -> Void) {
                    lock.lock()
                    defer { lock.unlock() }
                    guard !fired else { return }
                    fired = true
                    block()
                }
            }
            let gate = OnceGate()

            let timeoutWork = DispatchWorkItem {
                gate.run {
                    conn.cancel()
                    continuation.resume(returning: TCPPingResult(host: cleanHost, port: port, reachable: false, latencyMs: 3500, errorMessage: OmniL10n.loc("连接超时 (3.5s)")))
                }
            }

            conn.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    let ms = max(1, Int((Date().timeIntervalSince(start) * 1000).rounded()))
                    gate.run {
                        timeoutWork.cancel()
                        conn.cancel()
                        continuation.resume(returning: TCPPingResult(host: cleanHost, port: port, reachable: true, latencyMs: ms))
                    }
                case .waiting(let err), .failed(let err):
                    let ms = max(1, Int((Date().timeIntervalSince(start) * 1000).rounded()))
                    gate.run {
                        timeoutWork.cancel()
                        conn.cancel()
                        continuation.resume(returning: TCPPingResult(host: cleanHost, port: port, reachable: false, latencyMs: ms, errorMessage: err.localizedDescription))
                    }
                default:
                    break
                }
            }

            conn.start(queue: queue)
            queue.asyncAfter(deadline: .now() + 3.5, execute: timeoutWork)
        }
    }

    public static func multiTCPPing(
        host: String,
        port: UInt16,
        count: Int = 4
    ) async -> (reachableCount: Int, minMs: Int, avgMs: Int, maxMs: Int, lastError: String?) {
        let iterations = max(1, count)
        var samples: [Int] = []
        var lastError: String?

        for _ in 0..<iterations {
            let res = await tcpPing(host: host, port: port)
            if res.reachable {
                samples.append(res.latencyMs)
            } else {
                lastError = res.errorMessage
            }
        }

        guard let minMs = samples.min(), let maxMs = samples.max() else {
            return (0, 0, 0, 0, lastError)
        }
        let avgMs = Int((Double(samples.reduce(0, +)) / Double(samples.count)).rounded())
        return (samples.count, minMs, avgMs, maxMs, lastError)
    }
}

public actor GeoIPCache {
    public static let shared = GeoIPCache()

    private var cache: [String: PublicIPInfo] = [:]
    private var insertionOrder: [String] = []
    private var inFlight: [String: Task<PublicIPInfo?, Never>] = [:]
    private var negativeCache: [String: Date] = [:]
    private let negativeTTL: TimeInterval = 300
    private let maxEntries = 300

    public init() {}

    public func cachedLabel(for rawIP: String) -> String? {
        let ip = NetworkDiagnosticsEngine.stripBracketsAndScope(rawIP)
        guard !ip.isEmpty else { return nil }
        if let local = NetworkDiagnosticsEngine.classifyIP(ip) {
            return local
        }
        guard let info = cache[ip] else { return nil }
        return "\(info.flagEmoji) \(info.compactGeoSummary)"
    }

    public func resolveLabel(for rawIP: String) async -> String {
        let ip = NetworkDiagnosticsEngine.stripBracketsAndScope(rawIP)
        guard !ip.isEmpty else { return "—" }
        if let local = NetworkDiagnosticsEngine.classifyIP(ip) {
            return local
        }
        if let info = cache[ip] {
            return "\(info.flagEmoji) \(info.compactGeoSummary)"
        }
        if let failedAt = negativeCache[ip], Date().timeIntervalSince(failedAt) < negativeTTL {
            return "🌐 公网外连"
        }
        if let existingTask = inFlight[ip] {
            if let resolved = await existingTask.value, resolved.hasGeoDetails {
                return "\(resolved.flagEmoji) \(resolved.compactGeoSummary)"
            }
            return "🌐 公网外连"
        }

        let task = Task<PublicIPInfo?, Never> {
            await NetworkDiagnosticsEngine.lookupIPGeolocation(ip: ip)
        }
        inFlight[ip] = task
        let resolved = await task.value
        inFlight.removeValue(forKey: ip)

        if let resolved, resolved.hasGeoDetails {
            negativeCache.removeValue(forKey: ip)
            store(resolved, for: ip)
            return "\(resolved.flagEmoji) \(resolved.compactGeoSummary)"
        }
        negativeCache[ip] = Date()
        pruneNegativeCache(now: Date())
        return "🌐 公网外连"
    }

    private func pruneNegativeCache(now: Date) {
        negativeCache = negativeCache.filter { now.timeIntervalSince($0.value) < negativeTTL }
        if negativeCache.count > maxEntries {
            let excess = negativeCache.count - maxEntries
            for (ip, _) in negativeCache.sorted(by: { $0.value < $1.value }).prefix(excess) {
                negativeCache.removeValue(forKey: ip)
            }
        }
    }

    private func store(_ info: PublicIPInfo, for ip: String) {
        if cache[ip] == nil {
            insertionOrder.append(ip)
            if insertionOrder.count > maxEntries, let oldest = insertionOrder.first {
                insertionOrder.removeFirst()
                cache.removeValue(forKey: oldest)
            }
        }
        cache[ip] = info
    }
}
