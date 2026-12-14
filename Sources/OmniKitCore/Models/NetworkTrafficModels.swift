import Foundation

public enum InterfaceKind: String, Codable, Sendable {
    case wifi
    case ethernet
    case vpn
    case loopback
    case other

    public var label: String {
        switch self {
        case .wifi: return OmniL10n.loc("Wi-Fi / 无线")
        case .ethernet: return OmniL10n.loc("有线以太网")
        case .vpn: return OmniL10n.loc("VPN / 隧道")
        case .loopback: return OmniL10n.loc("本地回环")
        case .other: return OmniL10n.loc("虚拟 / 其他")
        }
    }

    public var sfSymbol: String {
        switch self {
        case .wifi: return "wifi"
        case .ethernet: return "cable.connector"
        case .vpn: return "lock.shield"
        case .loopback: return "arrow.triangle.2.circlepath"
        case .other: return "network"
        }
    }
}

public struct InterfaceTrafficInfo: Identifiable, Sendable, Equatable {
    public let id: String
    public let name: String
    public let kind: InterfaceKind
    public let ipv4: String?
    public let ipv6: String?
    public let downloadBps: Double
    public let uploadBps: Double
    public let sessionReceivedBytes: UInt64
    public let sessionSentBytes: UInt64
    public let isUp: Bool

    public init(
        name: String,
        kind: InterfaceKind,
        ipv4: String? = nil,
        ipv6: String? = nil,
        downloadBps: Double = 0,
        uploadBps: Double = 0,
        sessionReceivedBytes: UInt64 = 0,
        sessionSentBytes: UInt64 = 0,
        isUp: Bool = true
    ) {
        self.id = name
        self.name = name
        self.kind = kind
        self.ipv4 = ipv4
        self.ipv6 = ipv6
        self.downloadBps = downloadBps
        self.uploadBps = uploadBps
        self.sessionReceivedBytes = sessionReceivedBytes
        self.sessionSentBytes = sessionSentBytes
        self.isUp = isUp
    }
}

public struct ProcessTrafficInfo: Identifiable, Sendable, Equatable {
    public let id: String
    public let pid: Int32
    public let processName: String
    public let downloadBps: Double
    public let uploadBps: Double
    public let totalBytesIn: UInt64
    public let totalBytesOut: UInt64
    public let connectionCount: Int
    public let listeningPorts: [Int]
    public let protocols: [String]
    public let remoteEndpointsPreview: [String]

    public init(
        pid: Int32,
        processName: String,
        downloadBps: Double = 0,
        uploadBps: Double = 0,
        totalBytesIn: UInt64 = 0,
        totalBytesOut: UInt64 = 0,
        connectionCount: Int = 0,
        listeningPorts: [Int] = [],
        protocols: [String] = [],
        remoteEndpointsPreview: [String] = []
    ) {
        self.id = "\(pid)-\(processName)"
        self.pid = pid
        self.processName = processName
        self.downloadBps = downloadBps
        self.uploadBps = uploadBps
        self.totalBytesIn = totalBytesIn
        self.totalBytesOut = totalBytesOut
        self.connectionCount = connectionCount
        self.listeningPorts = listeningPorts
        self.protocols = protocols
        self.remoteEndpointsPreview = remoteEndpointsPreview
    }

    public var totalCombinedBytes: UInt64 {
        totalBytesIn + totalBytesOut
    }
}

public enum ConnectionRouteKind: String, Codable, Sendable, Equatable {
    case publicNet
    case proxied
    case tunnel
    case lan
    case loopback
    case unknown

    public static func infer(from badge: String, remoteIP: String = "") -> ConnectionRouteKind {
        if badge.hasPrefix("代理 ->") || badge.contains("本地代理") {
            return .proxied
        }
        if badge.contains("TUN") || badge.contains("虚拟隧道") {
            return .tunnel
        }
        if badge.contains("回环") || badge.hasPrefix("本地服务 ->") {
            return .loopback
        }
        if badge.contains("局域网") || badge.contains("内网") || badge.contains("私有") {
            return .lan
        }
        if badge.contains("公网") {
            return .publicNet
        }
        if remoteIP == "127.0.0.1" || remoteIP == "::1" || remoteIP == "localhost" {
            return .loopback
        }
        return badge.isEmpty ? .publicNet : .unknown
    }
}

public struct NetworkConnectionEntry: Identifiable, Sendable, Equatable {
    public let id: String
    public let pid: Int32
    public let processName: String
    public let protocolName: String
    public let ipVersion: String
    public let localEndpoint: String
    public let remoteEndpoint: String
    public let localAddress: String
    public let localPort: Int
    public let remoteAddress: String
    public let remotePort: Int
    public let state: String
    public let serviceHint: String
    public let routeBadge: String
    public let routeKind: ConnectionRouteKind

    public init(
        pid: Int32,
        processName: String,
        protocolName: String = "TCP",
        ipVersion: String? = nil,
        localEndpoint: String,
        remoteEndpoint: String,
        localAddress: String? = nil,
        localPort: Int? = nil,
        remoteAddress: String? = nil,
        remotePort: Int? = nil,
        state: String = "ESTABLISHED",
        serviceHint: String? = nil,
        routeBadge: String = "",
        routeKind: ConnectionRouteKind? = nil
    ) {
        let parsedLocal = Self.splitEndpoint(localEndpoint)
        let parsedRemote = Self.splitEndpoint(remoteEndpoint)
        let resolvedLocalAddr = localAddress ?? parsedLocal.address
        let resolvedLocalPort = localPort ?? parsedLocal.port
        let resolvedRemoteAddr = remoteAddress ?? parsedRemote.address
        let resolvedRemotePort = remotePort ?? parsedRemote.port
        let inferredVersion = ipVersion ?? ((resolvedRemoteAddr.contains(":") || resolvedLocalAddr.contains(":")) ? "IPv6" : "IPv4")

        self.id = "\(pid)-\(protocolName)-\(localEndpoint)-\(remoteEndpoint)-\(state)"
        self.pid = pid
        self.processName = processName
        self.protocolName = protocolName
        self.ipVersion = inferredVersion
        self.localEndpoint = localEndpoint
        self.remoteEndpoint = remoteEndpoint
        self.localAddress = resolvedLocalAddr
        self.localPort = resolvedLocalPort
        self.remoteAddress = resolvedRemoteAddr
        self.remotePort = resolvedRemotePort
        self.state = state
        self.serviceHint = serviceHint ?? Self.inferServiceHint(port: resolvedRemotePort, protocolName: protocolName)
        self.routeBadge = routeBadge
        self.routeKind = routeKind ?? ConnectionRouteKind.infer(from: routeBadge, remoteIP: resolvedRemoteAddr)
    }

    public func localizedRouteBadge(lang: AppLanguage? = nil) -> String {
        Self.localizeRouteLabel(routeBadge, lang: lang)
    }

    public static func localizeRouteLabel(_ raw: String, lang: AppLanguage? = nil) -> String {
        if raw.isEmpty {
            return OmniL10n.loc("🌐 公网外连", lang: lang)
        }
        if raw.hasPrefix("代理 -> ") {
            let suffix = String(raw.dropFirst("代理 -> ".count))
            return "\(OmniL10n.loc("代理", lang: lang)) -> \(suffix)"
        }
        if raw.hasPrefix("本地服务 -> ") {
            let suffix = String(raw.dropFirst("本地服务 -> ".count))
            return "\(OmniL10n.loc("本地服务", lang: lang)) -> \(suffix)"
        }
        if raw.hasPrefix("🛡️ 本地代理 (") {
            let suffix = String(raw.dropFirst("🛡️ 本地代理 (".count))
            return "🛡️ \(OmniL10n.loc("本地代理", lang: lang)) (\(suffix)"
        }
        return OmniL10n.loc(raw, lang: lang)
    }

    public static func splitEndpoint(_ endpoint: String) -> (address: String, port: Int) {
        let trimmed = endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return ("", 0) }
        if trimmed.hasPrefix("["), let closeIdx = trimmed.firstIndex(of: "]") {
            let addr = String(trimmed[trimmed.index(after: trimmed.startIndex)..<closeIdx])
            let after = trimmed[trimmed.index(after: closeIdx)...]
            if after.hasPrefix(":"), let port = Int(after.dropFirst()), (1...65535).contains(port) {
                return (addr, port)
            }
            return (addr, 0)
        }
        if let firstColon = trimmed.firstIndex(of: ":"),
           let lastColon = trimmed.lastIndex(of: ":") {
            if firstColon == lastColon {
                let portStr = trimmed[trimmed.index(after: lastColon)...]
                if let port = Int(portStr), (1...65535).contains(port) {
                    let rawAddr = String(trimmed[..<lastColon])
                    return (rawAddr, port)
                }
            } else if let lastDot = trimmed.lastIndex(of: "."), lastDot > lastColon {
                let portStr = trimmed[trimmed.index(after: lastDot)...]
                if let port = Int(portStr), (1...65535).contains(port) {
                    let rawAddr = String(trimmed[..<lastDot])
                    return (rawAddr, port)
                }
            }
        }
        return (trimmed, 0)
    }

    public static func inferServiceHint(port: Int, protocolName: String) -> String {
        switch port {
        case 443: return "HTTPS"
        case 80: return "HTTP"
        case 22: return "SSH"
        case 53: return "DNS"
        case 853: return "DoT"
        case 3306: return "MySQL"
        case 5432: return "PostgreSQL"
        case 6379: return "Redis"
        case 27017: return "MongoDB"
        case 7890, 7897, 6152, 6153, 1080, 1086, 1087: return OmniL10n.loc("本地代理")
        case 8888: return OmniL10n.loc("OmniKit 抓包")
        default: return protocolName
        }
    }
}
