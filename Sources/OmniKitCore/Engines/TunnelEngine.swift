import Foundation

public enum TunnelMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case remoteForward
    case localForward
    case dynamicSocks
    case cloudflareQuick

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .remoteForward: return OmniL10n.loc("内网穿透 (-R)")
        case .localForward: return OmniL10n.loc("远程端口映射 (-L)")
        case .dynamicSocks: return OmniL10n.loc("SOCKS5 代理 (-D)")
        case .cloudflareQuick: return OmniL10n.loc("Cloudflare 临时 HTTPS")
        }
    }

    public var shortBadge: String {
        switch self {
        case .remoteForward: return "SSH -R"
        case .localForward: return "SSH -L"
        case .dynamicSocks: return "SOCKS5"
        case .cloudflareQuick: return "CF Tunnel"
        }
    }

    public var description: String {
        switch self {
        case .remoteForward:
            return OmniL10n.loc("将本机本地服务端口映射暴露到你的公网服务器端口，用于外网回调、Webhook 与远程联调")
        case .localForward:
            return OmniL10n.loc("将公网/跳板机内网数据库、Redis 等服务安全映射到本地回环端口调试")
        case .dynamicSocks:
            return OmniL10n.loc("通过公网 SSH 跳板机在本地建立加密 SOCKS5 代理通道")
        case .cloudflareQuick:
            return OmniL10n.loc("免公网服务器，一键通过 cloudflared 生成临时公网 HTTPS 二级域名并转发到本地端口")
        }
    }

    public var sfSymbol: String {
        switch self {
        case .remoteForward: return "arrow.up.forward.app.fill"
        case .localForward: return "arrow.down.backward.square.fill"
        case .dynamicSocks: return "shield.lefthalf.filled"
        case .cloudflareQuick: return "cloud.bolt.fill"
        }
    }
}

public struct TunnelProfile: Identifiable, Codable, Sendable, Equatable, Hashable {
    public let id: UUID
    public var name: String
    public var mode: TunnelMode
    public var sshHost: String
    public var sshPort: Int
    public var sshUser: String
    public var identityFile: String
    public var localHost: String
    public var localPort: Int
    public var remoteBindAddress: String
    public var remotePort: Int
    public var autoReconnect: Bool
    public var extraSSHArgs: String

    public init(
        id: UUID = UUID(),
        name: String,
        mode: TunnelMode = .remoteForward,
        sshHost: String = "",
        sshPort: Int = 22,
        sshUser: String = "root",
        identityFile: String = "",
        localHost: String = "127.0.0.1",
        localPort: Int = 3000,
        remoteBindAddress: String = "0.0.0.0",
        remotePort: Int = 8080,
        autoReconnect: Bool = true,
        extraSSHArgs: String = ""
    ) {
        self.id = id
        self.name = name
        self.mode = mode
        self.sshHost = sshHost
        self.sshPort = sshPort
        self.sshUser = sshUser
        self.identityFile = identityFile
        self.localHost = localHost
        self.localPort = localPort
        self.remoteBindAddress = remoteBindAddress
        self.remotePort = remotePort
        self.autoReconnect = autoReconnect
        self.extraSSHArgs = extraSSHArgs
    }

    public var targetDestination: String {
        let host = sshHost.trimmingCharacters(in: .whitespacesAndNewlines)
        let user = sshUser.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.isSafeSSHToken(host) else { return "" }
        if user.isEmpty {
            return host
        }
        guard Self.isSafeSSHToken(user) else { return "" }
        return "\(user)@\(host)"
    }

    private static func isSafeSSHToken(_ token: String) -> Bool {
        guard !token.isEmpty, !token.hasPrefix("-") else { return false }
        return !token.unicodeScalars.contains { scalar in
            CharacterSet.whitespacesAndNewlines.contains(scalar) || CharacterSet.controlCharacters.contains(scalar)
        }
    }

    private static func formatHostForAddressSpec(_ host: String) -> String {
        if host.contains(":") && !(host.hasPrefix("[") && host.hasSuffix("]")) {
            return "[\(host)]"
        }
        return host
    }

    public static func tokenizeShellArgs(_ raw: String) -> [String] {
        var tokens: [String] = []
        var current = ""
        var inSingle = false
        var inDouble = false
        var escaped = false
        var hasToken = false

        for ch in raw {
            if escaped {
                current.append(ch)
                escaped = false
                hasToken = true
                continue
            }
            if ch == "\\" && !inSingle {
                escaped = true
                hasToken = true
                continue
            }
            if ch == "'" && !inDouble {
                inSingle.toggle()
                hasToken = true
                continue
            }
            if ch == "\"" && !inSingle {
                inDouble.toggle()
                hasToken = true
                continue
            }
            if ch.isWhitespace && !inSingle && !inDouble {
                if hasToken {
                    tokens.append(current)
                    current = ""
                    hasToken = false
                }
            } else {
                current.append(ch)
                hasToken = true
            }
        }
        if hasToken {
            tokens.append(current)
        }
        return tokens
    }

    private static func shellQuoteIfNeeded(_ arg: String) -> String {
        let safeSet = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_@%+=:,./-")
        if !arg.isEmpty && arg.unicodeScalars.allSatisfy({ safeSet.contains($0) }) {
            return arg
        }
        return "'" + arg.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    public func buildSSHArguments() -> [String] {
        var args: [String] = [
            "-N",
            "-o", "ExitOnForwardFailure=yes",
            "-o", "ServerAliveInterval=15",
            "-o", "ServerAliveCountMax=3",
            "-o", "StrictHostKeyChecking=accept-new",
            "-o", "BatchMode=yes"
        ]

        if sshPort > 0 && sshPort != 22 {
            args += ["-p", "\(sshPort)"]
        }

        let trimmedKey = identityFile.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedKey.isEmpty {
            let expanded = (trimmedKey as NSString).expandingTildeInPath
            args += ["-i", expanded]
        }

        let rawLocal = localHost.trimmingCharacters(in: .whitespacesAndNewlines)
        let lHost = Self.formatHostForAddressSpec(rawLocal.isEmpty ? "127.0.0.1" : rawLocal)
        let rawRemote = remoteBindAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        let rBind = Self.formatHostForAddressSpec(rawRemote.isEmpty ? "0.0.0.0" : rawRemote)

        switch mode {
        case .remoteForward:
            args += ["-R", "\(rBind):\(remotePort):\(lHost):\(localPort)"]
        case .localForward:
            let remoteTarget = Self.formatHostForAddressSpec(rawRemote.isEmpty ? "127.0.0.1" : rawRemote)
            args += ["-L", "\(lHost):\(localPort):\(remoteTarget):\(remotePort)"]
        case .dynamicSocks:
            args += ["-D", "\(lHost):\(localPort)"]
        case .cloudflareQuick:
            break
        }

        let extras = Self.tokenizeShellArgs(extraSSHArgs)
        args.append(contentsOf: extras)

        let dest = targetDestination
        guard !dest.isEmpty else { return [] }
        args.append("--")
        args.append(dest)
        return args
    }

    public func buildCloudflaredArguments() -> [String] {
        let rawLocal = localHost.trimmingCharacters(in: .whitespacesAndNewlines)
        let lHost = Self.formatHostForAddressSpec(rawLocal.isEmpty ? "127.0.0.1" : rawLocal)
        return ["tunnel", "--url", "http://\(lHost):\(localPort)"]
    }

    public var commandPreview: String {
        if mode == .cloudflareQuick {
            return "cloudflared " + buildCloudflaredArguments().map(Self.shellQuoteIfNeeded).joined(separator: " ")
        }
        return "ssh " + buildSSHArguments().map(Self.shellQuoteIfNeeded).joined(separator: " ")
    }

    public var publicAccessURL: String? {
        let trimmedLocal = localHost.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveLocal = Self.formatHostForAddressSpec(trimmedLocal.isEmpty ? "127.0.0.1" : trimmedLocal)
        switch mode {
        case .remoteForward:
            let host = sshHost.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !host.isEmpty else { return nil }
            let scheme = remotePort == 443 ? "https" : "http"
            return "\(scheme)://\(Self.formatHostForAddressSpec(host)):\(remotePort)"
        case .localForward:
            return "http://\(effectiveLocal):\(localPort)"
        case .dynamicSocks:
            return "socks5://\(effectiveLocal):\(localPort)"
        case .cloudflareQuick:
            return nil
        }
    }
}

public enum TunnelEngine {
    public static func extractCloudflareURL(from text: String) -> String? {
        guard let regex = try? NSRegularExpression(pattern: #"https://[a-zA-Z0-9-]+\.trycloudflare\.com"#) else {
            return nil
        }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, range: range),
              let swiftRange = Range(match.range, in: text) else {
            return nil
        }
        return String(text[swiftRange])
    }

    public static func parseSSHConfigHosts(from content: String) -> [String] {
        var hosts: [String] = []
        let normalized = content.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        for rawLine in normalized.components(separatedBy: "\n") {
            let strippedComment = rawLine.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? ""
            let trimmed = strippedComment.trimmingCharacters(in: .whitespacesAndNewlines)
            let lower = trimmed.lowercased()
            let remainder: Substring
            if lower.hasPrefix("host ") || lower.hasPrefix("host\t") {
                remainder = trimmed.dropFirst(4)
            } else if lower.hasPrefix("host=") || lower.hasPrefix("host =") {
                if let eq = trimmed.firstIndex(of: "=") {
                    remainder = trimmed[trimmed.index(after: eq)...]
                } else {
                    continue
                }
            } else {
                continue
            }
            let tokens = remainder
                .split(whereSeparator: { $0.isWhitespace })
                .map(String.init)
                .filter { $0 != "=" }
            for token in tokens {
                if token.contains("*") || token.contains("?") || token.hasPrefix("!") { continue }
                if !hosts.contains(token) {
                    hosts.append(token)
                }
            }
        }
        return hosts
    }

    public static func detectCloudflaredPath() -> String? {
        let candidates = [
            "/opt/homebrew/bin/cloudflared",
            "/usr/local/bin/cloudflared",
            "/usr/bin/cloudflared"
        ]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    public static func defaultSSHConfigHosts(homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser) -> [String] {
        let configURL = homeDirectory.appendingPathComponent(".ssh/config")
        guard let text = try? String(contentsOf: configURL, encoding: .utf8) else { return [] }
        return parseSSHConfigHosts(from: text)
    }

    public static var sampleProfiles: [TunnelProfile] {
        [
            TunnelProfile(
                name: OmniL10n.loc("本地后端接口穿透 (Webhook)"),
                mode: .remoteForward,
                sshHost: "your-vps.example.com",
                sshPort: 22,
                sshUser: "root",
                localHost: "127.0.0.1",
                localPort: 8080,
                remoteBindAddress: "0.0.0.0",
                remotePort: 9000
            ),
            TunnelProfile(
                name: OmniL10n.loc("Cloudflare 免服务器临时 HTTPS"),
                mode: .cloudflareQuick,
                localHost: "127.0.0.1",
                localPort: 3000
            ),
            TunnelProfile(
                name: OmniL10n.loc("线上数据库端口映射 (-L)"),
                mode: .localForward,
                sshHost: "bastion.example.com",
                sshPort: 22,
                sshUser: "ubuntu",
                localHost: "127.0.0.1",
                localPort: 13306,
                remoteBindAddress: "127.0.0.1",
                remotePort: 3306
            )
        ]
    }
}
