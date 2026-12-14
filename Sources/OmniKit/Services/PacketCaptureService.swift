import Foundation
import Network
import Observation
import OmniKitCore

@Observable
@MainActor
final class PacketCaptureService {
    private(set) var isRunning: Bool = false
    var port: UInt16 = 8888
    private(set) var systemProxyEnabled: Bool = false
    private(set) var activeNetworkService: String?
    private(set) var exchanges: [CapturedExchange] = []
    private(set) var lastError: String?

    private var listener: NWListener?
    private var isStarting: Bool = false
    private let proxyQueue = DispatchQueue(label: "com.omnikit.packetcapture", qos: .userInitiated)
    private let sessionStore = ProxySessionStore()
    private let maxExchanges = 500
    private nonisolated static let managedProxyKey = "omnikit.systemProxyManagedByApp"
    private nonisolated static let managedProxyServiceKey = "omnikit.systemProxyManagedService"

    func cleanupOrphanedSystemProxyIfNeeded() {
        guard UserDefaults.standard.bool(forKey: Self.managedProxyKey) else { return }
        let savedService = UserDefaults.standard.string(forKey: Self.managedProxyServiceKey)
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let serviceName = savedService ?? Self.detectPrimaryNetworkService() ?? "Wi-Fi"
            let webOff = Self.runNetworkSetup(["-setwebproxystate", serviceName, "off"])
            let secOff = Self.runNetworkSetup(["-setsecurewebproxystate", serviceName, "off"])
            if webOff && secOff {
                UserDefaults.standard.set(false, forKey: Self.managedProxyKey)
                UserDefaults.standard.removeObject(forKey: Self.managedProxyServiceKey)
            }
            Task { @MainActor [weak self] in
                self?.activeNetworkService = serviceName
                if webOff && secOff {
                    self?.systemProxyEnabled = false
                }
            }
        }
    }

    var terminalExportCommand: String {
        "export http_proxy=http://127.0.0.1:\(port) https_proxy=http://127.0.0.1:\(port)"
    }

    func toggle() {
        if isRunning {
            stop()
        } else {
            start()
        }
    }

    func start() {
        guard !isRunning, !isStarting, listener == nil else { return }
        lastError = nil
        isStarting = true

        do {
            let nwPort = NWEndpoint.Port(rawValue: port) ?? 8888
            let params = NWParameters.tcp
            params.allowLocalEndpointReuse = true
            params.requiredLocalEndpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: nwPort)
            let newListener = try NWListener(using: params)

            newListener.stateUpdateHandler = { [weak self] state in
                Task { @MainActor [weak self] in
                    guard let self, self.listener === newListener else { return }
                    switch state {
                    case .ready:
                        self.isStarting = false
                        self.isRunning = true
                        self.lastError = nil
                        ToastHUDController.shared.show(
                            message: OmniL10n.locf("抓包代理已监听 127.0.0.1:%@", "\(self.port)"),
                            symbol: "dot.radiowaves.left.and.right",
                            accent: .orange
                        )
                    case .failed(let error):
                        self.isStarting = false
                        self.isRunning = false
                        self.lastError = error.localizedDescription
                        self.listener?.cancel()
                        self.listener = nil
                    case .cancelled:
                        self.isStarting = false
                        self.isRunning = false
                    default:
                        break
                    }
                }
            }

            newListener.newConnectionHandler = { [weak self] connection in
                guard let self else {
                    connection.cancel()
                    return
                }
                let sessionID = UUID()
                let session = ProxyRelaySession(
                    exchangeID: sessionID,
                    clientConnection: connection,
                    queue: self.proxyQueue,
                    onRecord: { [weak self] exchange in
                        Task { @MainActor [weak self] in
                            self?.upsertExchange(exchange)
                        }
                    },
                    onClose: { [weak self] id in
                        self?.sessionStore.remove(id: id)
                    }
                )
                self.sessionStore.insert(id: sessionID, session: session)
                session.start()
            }

            listener = newListener
            newListener.start(queue: proxyQueue)
        } catch {
            isStarting = false
            lastError = OmniL10n.locf("无法启动代理端口 %@：%@", "\(port)", "\(error.localizedDescription)")
            isRunning = false
        }
    }

    func stop() {
        if systemProxyEnabled {
            setSystemProxy(enabled: false, silent: true)
        }
        listener?.cancel()
        listener = nil
        isStarting = false
        isRunning = false
        sessionStore.cancelAll()
    }

    func stopForTermination() {
        listener?.cancel()
        listener = nil
        isStarting = false
        isRunning = false
        sessionStore.cancelAll()

        let managed = UserDefaults.standard.bool(forKey: Self.managedProxyKey)
        guard systemProxyEnabled || managed else { return }
        let serviceName = activeNetworkService
            ?? UserDefaults.standard.string(forKey: Self.managedProxyServiceKey)
            ?? Self.detectPrimaryNetworkService()
            ?? "Wi-Fi"
        let webOff = Self.runNetworkSetup(["-setwebproxystate", serviceName, "off"])
        let secOff = Self.runNetworkSetup(["-setsecurewebproxystate", serviceName, "off"])
        systemProxyEnabled = false
        if webOff && secOff {
            UserDefaults.standard.set(false, forKey: Self.managedProxyKey)
            UserDefaults.standard.removeObject(forKey: Self.managedProxyServiceKey)
        }
    }

    func clearExchanges() {
        exchanges.removeAll()
    }

    func sendDemoRequest() {
        if !isRunning {
            start()
        }

        let currentPort = port
        proxyQueue.asyncAfter(deadline: .now() + 0.15) {
            let endpointHost = NWEndpoint.Host("127.0.0.1")
            let endpointPort = NWEndpoint.Port(rawValue: currentPort) ?? 8888
            let conn = NWConnection(host: endpointHost, port: endpointPort, using: .tcp)
            conn.stateUpdateHandler = { [weak conn] state in
                guard let conn else { return }
                switch state {
                case .ready:
                    let payload = """
                    {"app":"OmniKit","feature":"PacketCapture","timestamp":\(Int(Date().timeIntervalSince1970)),"tags":["macOS","Swift","Proxy"]}
                    """
                    let req = [
                        "POST http://omnikit.local/api/demo?source=omnikit HTTP/1.1",
                        "Host: omnikit.local",
                        "User-Agent: OmniKit/1.0",
                        "Content-Type: application/json",
                        "Content-Length: \(payload.utf8.count)",
                        "Connection: close",
                        "",
                        payload
                    ].joined(separator: "\r\n")
                    conn.send(content: Data(req.utf8), completion: .contentProcessed { [weak conn] err in
                        guard let conn else { return }
                        if err != nil {
                            conn.stateUpdateHandler = nil
                            conn.cancel()
                            return
                        }
                        conn.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak conn] _, _, _, _ in
                            conn?.stateUpdateHandler = nil
                            conn?.cancel()
                        }
                    })
                case .failed, .cancelled:
                    conn.stateUpdateHandler = nil
                    conn.cancel()
                default:
                    break
                }
            }
            conn.start(queue: DispatchQueue.global(qos: .utility))
        }
    }

    func replayExchange(_ exchange: CapturedExchange) {
        guard !exchange.isTunnel else {
            ToastHUDController.shared.show(message: OmniL10n.loc("HTTPS 隧道连接不支持直接明文重放"), symbol: "lock.fill", accent: .orange)
            return
        }
        if !isRunning {
            start()
        }

        let currentPort = port
        let method = exchange.method
        let fullURL = exchange.fullURL
        let hostHeader = (exchange.port == 80 || exchange.port == 443) ? exchange.host : "\(exchange.host):\(exchange.port)"
        let headers = exchange.requestHeaders
        let body = exchange.requestBody

        proxyQueue.asyncAfter(deadline: .now() + 0.12) {
            let conn = NWConnection(
                host: NWEndpoint.Host("127.0.0.1"),
                port: NWEndpoint.Port(rawValue: currentPort) ?? 8888,
                using: .tcp
            )
            conn.stateUpdateHandler = { [weak conn] state in
                guard let conn else { return }
                switch state {
                case .ready:
                    var lines = ["\(method) \(fullURL) HTTP/1.1"]
                    var hasHost = false
                    for h in headers {
                        let lower = h.name.lowercased()
                        if lower == "connection" || lower == "proxy-connection" || lower == "content-length" {
                            continue
                        }
                        if lower == "host" { hasHost = true }
                        lines.append("\(h.name): \(h.value)")
                    }
                    if !hasHost { lines.append("Host: \(hostHeader)") }
                    if !body.isEmpty { lines.append("Content-Length: \(body.count)") }
                    lines.append("Connection: close")

                    var packet = Data((lines.joined(separator: "\r\n") + "\r\n\r\n").utf8)
                    packet.append(body)

                    func drainReplayResponse() {
                        conn.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak conn] _, _, isComplete, err in
                            if isComplete || err != nil {
                                conn?.stateUpdateHandler = nil
                                conn?.cancel()
                            } else {
                                drainReplayResponse()
                            }
                        }
                    }

                    conn.send(content: packet, completion: .contentProcessed { [weak conn] err in
                        guard let conn else { return }
                        if err != nil {
                            conn.stateUpdateHandler = nil
                            conn.cancel()
                        } else {
                            drainReplayResponse()
                        }
                    })
                case .failed, .cancelled:
                    conn.stateUpdateHandler = nil
                    conn.cancel()
                default:
                    break
                }
            }
            conn.start(queue: DispatchQueue.global(qos: .utility))
        }

        ToastHUDController.shared.show(message: OmniL10n.locf("已重放 %@ %@", "\(exchange.method)", "\(exchange.path)"), symbol: "arrow.clockwise", accent: .blue)
    }

    func setSystemProxy(enabled: Bool, silent: Bool = false) {
        let currentPort = Int(port)
        let savedService = activeNetworkService ?? UserDefaults.standard.string(forKey: Self.managedProxyServiceKey)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let serviceName = (!enabled ? savedService : nil) ?? Self.detectPrimaryNetworkService() ?? "Wi-Fi"
            let ok: Bool
            if enabled {
                let webOk = Self.runNetworkSetup(["-setwebproxy", serviceName, "127.0.0.1", "\(currentPort)"])
                let secOk = Self.runNetworkSetup(["-setsecurewebproxy", serviceName, "127.0.0.1", "\(currentPort)"])
                let webOn = Self.runNetworkSetup(["-setwebproxystate", serviceName, "on"])
                let secOn = Self.runNetworkSetup(["-setsecurewebproxystate", serviceName, "on"])
                let allOk = webOk && secOk && webOn && secOn
                if !allOk {
                    _ = Self.runNetworkSetup(["-setwebproxystate", serviceName, "off"])
                    _ = Self.runNetworkSetup(["-setsecurewebproxystate", serviceName, "off"])
                }
                ok = allOk
            } else {
                let webOff = Self.runNetworkSetup(["-setwebproxystate", serviceName, "off"])
                let secOff = Self.runNetworkSetup(["-setsecurewebproxystate", serviceName, "off"])
                ok = webOff && secOff
            }

            Task { @MainActor [weak self] in
                guard let self else { return }
                self.activeNetworkService = serviceName
                if ok {
                    self.systemProxyEnabled = enabled
                    UserDefaults.standard.set(enabled, forKey: Self.managedProxyKey)
                    if enabled {
                        UserDefaults.standard.set(serviceName, forKey: Self.managedProxyServiceKey)
                    } else {
                        UserDefaults.standard.removeObject(forKey: Self.managedProxyServiceKey)
                    }
                    if !silent {
                        ToastHUDController.shared.show(
                            message: enabled ? OmniL10n.locf("已开启系统代理 (%@)", "\(serviceName)") : OmniL10n.locf("已关闭系统代理 (%@)", "\(serviceName)"),
                            symbol: enabled ? "network.badge.shield.half.filled" : "network.slash",
                            accent: enabled ? .green : .secondary
                        )
                    }
                } else if !silent {
                    self.lastError = OmniL10n.loc("设置系统代理失败（需要网络配置权限或未检测到可用服务）")
                    ToastHUDController.shared.show(message: OmniL10n.loc("设置系统代理失败，请使用终端代理命令"), symbol: "exclamationmark.triangle", accent: .orange)
                }
            }
        }
    }

    private func upsertExchange(_ exchange: CapturedExchange) {
        if let idx = exchanges.firstIndex(where: { $0.id == exchange.id }) {
            exchanges[idx] = exchange
        } else {
            exchanges.insert(exchange, at: 0)
            if exchanges.count > maxExchanges {
                exchanges.removeLast(exchanges.count - maxExchanges)
            }
        }
    }

    private nonisolated static func detectPrimaryNetworkService() -> String? {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/sbin/networksetup")
        proc.arguments = ["-listallnetworkservices"]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice
        guard (try? proc.run()) != nil else { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        proc.waitUntilExit()
        let lines = (String(data: data, encoding: .utf8) ?? "")
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix("An asterisk") && !$0.hasPrefix("*") }

        if let wifi = lines.first(where: { $0.localizedCaseInsensitiveContains("Wi-Fi") }) {
            return wifi
        }
        return lines.first
    }

    private nonisolated static func runNetworkSetup(_ args: [String]) -> Bool {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/sbin/networksetup")
        proc.arguments = args
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice
        guard (try? proc.run()) != nil else { return false }
        proc.waitUntilExit()
        return proc.terminationStatus == 0
    }
}

private final class ProxySessionStore: @unchecked Sendable {
    private let lock = NSLock()
    private var sessions: [UUID: ProxyRelaySession] = [:]

    func insert(id: UUID, session: ProxyRelaySession) {
        lock.lock()
        sessions[id] = session
        lock.unlock()
    }

    func remove(id: UUID) {
        lock.lock()
        sessions.removeValue(forKey: id)
        lock.unlock()
    }

    func cancelAll() {
        lock.lock()
        let active = Array(sessions.values)
        sessions.removeAll()
        lock.unlock()
        for session in active {
            session.closeAll()
        }
    }
}

private final class ProxyRelaySession: @unchecked Sendable {
    private let exchangeID: UUID
    private let clientConnection: NWConnection
    private let queue: DispatchQueue
    private let onRecord: @Sendable (CapturedExchange) -> Void
    private let onClose: @Sendable (UUID) -> Void

    private var requestBuffer = Data()
    private var responseBuffer = Data()
    private var responseTotalBytes: Int = 0
    private let maxCapturedBodyBytes = 2 * 1024 * 1024
    private let maxBufferedHeadBytes = 64 * 1024 + 2 * 1024 * 1024
    private var upstreamConnection: NWConnection?
    private let startedAt = Date()
    private var closed = false

    init(
        exchangeID: UUID,
        clientConnection: NWConnection,
        queue: DispatchQueue,
        onRecord: @escaping @Sendable (CapturedExchange) -> Void,
        onClose: @escaping @Sendable (UUID) -> Void
    ) {
        self.exchangeID = exchangeID
        self.clientConnection = clientConnection
        self.queue = queue
        self.onRecord = onRecord
        self.onClose = onClose
    }

    func start() {
        clientConnection.stateUpdateHandler = { [weak self] state in
            if case .failed = state {
                self?.closeAll()
            }
        }
        clientConnection.start(queue: queue)
        receiveInitialRequest()
    }

    private func receiveInitialRequest() {
        clientConnection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            guard let self, !self.closed else { return }
            if let data, !data.isEmpty, self.requestBuffer.count < self.maxBufferedHeadBytes {
                let room = self.maxBufferedHeadBytes - self.requestBuffer.count
                self.requestBuffer.append(data.prefix(room))
            }

            if let head = HTTPPacketParser.parseRequestHead(self.requestBuffer) {
                let currentBodyCount = max(0, self.requestBuffer.count - head.headerEndIndex)
                let chunkComplete: Bool
                if head.isChunked {
                    let trailer = Data([0x30, 0x0D, 0x0A, 0x0D, 0x0A]) // "0\r\n\r\n"
                    chunkComplete = self.requestBuffer.range(of: trailer, in: head.headerEndIndex..<self.requestBuffer.count) != nil
                } else {
                    chunkComplete = false
                }
                if head.isConnect || chunkComplete || (!head.isChunked && currentBodyCount >= head.contentLength) || isComplete || self.requestBuffer.count >= self.maxBufferedHeadBytes {
                    let rawBody = currentBodyCount > 0
                        ? self.requestBuffer.subdata(in: head.headerEndIndex..<self.requestBuffer.count)
                        : Data()
                    let decodedBody = head.isChunked ? HTTPPacketParser.decodeChunkedBody(rawBody) : rawBody
                    self.dispatchParsedRequest(head: head, body: decodedBody)
                    return
                }
            }

            if isComplete || error != nil {
                self.closeAll()
            } else {
                self.receiveInitialRequest()
            }
        }
    }

    private func dispatchParsedRequest(head: HTTPPacketParser.ParsedRequestHead, body: Data) {
        guard (1...65535).contains(head.port), NWEndpoint.Port(rawValue: UInt16(head.port)) != nil else {
            let badRequest = Data("HTTP/1.1 400 Bad Request\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".utf8)
            clientConnection.send(content: badRequest, completion: .contentProcessed { [weak self] _ in
                self?.closeAll()
            })
            return
        }
        if head.isConnect {
            handleTunnelConnect(head: head)
        } else if head.host == "omnikit.local" {
            handleBuiltInDemoEndpoint(head: head, body: body)
        } else {
            handlePlainHTTPForward(head: head, body: body)
        }
    }

    private func handleBuiltInDemoEndpoint(head: HTTPPacketParser.ParsedRequestHead, body: Data) {
        let reqEcho = String(data: body, encoding: .utf8) ?? ""
        let jsonObject: [String: Any] = [
            "ok": true,
            "service": "OmniKit Built-in Proxy Echo",
            "method": head.method,
            "path": head.path,
            "receivedAt": ISO8601DateFormatter().string(from: Date()),
            "requestBodyEcho": reqEcho
        ]
        let responseBody = (try? JSONSerialization.data(withJSONObject: jsonObject, options: [.prettyPrinted, .sortedKeys])) ?? Data("{\"ok\":true}".utf8)
        let responseHeadStr = [
            "HTTP/1.1 200 OK",
            "Content-Type: application/json; charset=utf-8",
            "Content-Length: \(responseBody.count)",
            "X-OmniKit-Proxy: 1.0",
            "Connection: close",
            "",
            ""
        ].joined(separator: "\r\n")
        var fullResp = Data(responseHeadStr.utf8)
        fullResp.append(responseBody)

        let duration = max(1, Int((Date().timeIntervalSince(startedAt) * 1000).rounded()))
        let exchange = CapturedExchange(
            id: exchangeID,
            method: head.method,
            scheme: head.scheme,
            host: head.host,
            port: head.port,
            path: head.path,
            fullURL: head.fullURL,
            statusCode: 200,
            statusText: "OK",
            requestHeaders: head.headers,
            requestBody: body,
            responseHeaders: [
                HTTPHeaderField(name: "Content-Type", value: "application/json; charset=utf-8"),
                HTTPHeaderField(name: "Content-Length", value: "\(responseBody.count)"),
                HTTPHeaderField(name: "X-OmniKit-Proxy", value: "1.0")
            ],
            responseBody: responseBody,
            contentType: "application/json; charset=utf-8",
            requestBytes: requestBuffer.count,
            responseBytes: fullResp.count,
            durationMs: duration,
            startedAt: startedAt,
            isTunnel: false
        )
        onRecord(exchange)

        clientConnection.send(content: fullResp, completion: .contentProcessed { [weak self] _ in
            self?.closeAll()
        })
    }

    private func handlePlainHTTPForward(head: HTTPPacketParser.ParsedRequestHead, body: Data) {
        let initialExchange = CapturedExchange(
            id: exchangeID,
            method: head.method,
            scheme: head.scheme,
            host: head.host,
            port: head.port,
            path: head.path,
            fullURL: head.fullURL,
            requestHeaders: head.headers,
            requestBody: body,
            requestBytes: requestBuffer.count,
            startedAt: startedAt,
            isTunnel: false
        )
        onRecord(initialExchange)

        guard let nwPort = NWEndpoint.Port(rawValue: UInt16(head.port)) else {
            closeAll()
            return
        }
        let upstream = NWConnection(
            host: NWEndpoint.Host(head.host),
            port: nwPort,
            using: .tcp
        )
        self.upstreamConnection = upstream

        let upstreamPayload = HTTPPacketParser.buildUpstreamRequestData(head: head, body: body)

        upstream.stateUpdateHandler = { [weak self, weak upstream] state in
            guard let self, let upstream, !self.closed else { return }
            switch state {
            case .ready:
                upstream.send(content: upstreamPayload, completion: .contentProcessed { [weak self, weak upstream] err in
                    guard let self, let upstream else { return }
                    if let err {
                        self.finishPlainHTTP(initial: initialExchange, errorMessage: err.localizedDescription)
                    } else {
                        self.readUpstreamHTTPResponse(initial: initialExchange, upstream: upstream)
                    }
                })
            case .failed(let err), .waiting(let err):
                let badGateway = Data("HTTP/1.1 502 Bad Gateway\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".utf8)
                self.clientConnection.send(content: badGateway, completion: .contentProcessed { [weak self] _ in
                    self?.finishPlainHTTP(initial: initialExchange, errorMessage: err.localizedDescription)
                })
            default:
                break
            }
        }
        upstream.start(queue: queue)
    }

    private func readUpstreamHTTPResponse(initial: CapturedExchange, upstream: NWConnection) {
        upstream.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            guard let self, !self.closed else { return }
            let finishNow = isComplete || error != nil
            if let data, !data.isEmpty {
                self.responseTotalBytes += data.count
                if self.responseBuffer.count < self.maxCapturedBodyBytes {
                    let room = self.maxCapturedBodyBytes - self.responseBuffer.count
                    self.responseBuffer.append(data.prefix(room))
                }
                self.clientConnection.send(content: data, completion: .contentProcessed { [weak self] _ in
                    guard let self, !self.closed else { return }
                    if finishNow {
                        self.finishPlainHTTP(initial: initial, errorMessage: error?.localizedDescription)
                    }
                })
                if !finishNow {
                    self.readUpstreamHTTPResponse(initial: initial, upstream: upstream)
                }
            } else if finishNow {
                self.finishPlainHTTP(initial: initial, errorMessage: error?.localizedDescription)
            } else {
                self.readUpstreamHTTPResponse(initial: initial, upstream: upstream)
            }
        }
    }

    private func finishPlainHTTP(initial: CapturedExchange, errorMessage: String?) {
        var finalExchange = initial
        finalExchange.durationMs = max(1, Int((Date().timeIntervalSince(startedAt) * 1000).rounded()))
        finalExchange.responseBytes = responseTotalBytes
        finalExchange.errorMessage = errorMessage

        if let parsedResp = HTTPPacketParser.parseResponseHead(responseBuffer) {
            finalExchange.statusCode = parsedResp.statusCode
            finalExchange.statusText = parsedResp.statusText
            finalExchange.responseHeaders = parsedResp.headers
            finalExchange.contentType = parsedResp.contentType
            let rawBody = responseBuffer.count > parsedResp.headerEndIndex
                ? responseBuffer.subdata(in: parsedResp.headerEndIndex..<responseBuffer.count)
                : Data()
            finalExchange.responseBody = parsedResp.isChunked
                ? HTTPPacketParser.decodeChunkedBody(rawBody)
                : rawBody
        }

        onRecord(finalExchange)
        closeAll()
    }

    private func handleTunnelConnect(head: HTTPPacketParser.ParsedRequestHead) {
        var tunnelExchange = CapturedExchange(
            id: exchangeID,
            method: "CONNECT",
            scheme: "https",
            host: head.host,
            port: head.port,
            path: "/",
            fullURL: head.fullURL,
            statusCode: nil,
            statusText: OmniL10n.loc("隧道建立中"),
            requestHeaders: head.headers,
            contentType: "TLS Tunnel",
            requestBytes: requestBuffer.count,
            startedAt: startedAt,
            isTunnel: true
        )
        onRecord(tunnelExchange)

        guard let nwPort = NWEndpoint.Port(rawValue: UInt16(head.port)) else {
            closeAll()
            return
        }
        let upstream = NWConnection(
            host: NWEndpoint.Host(head.host),
            port: nwPort,
            using: .tcp
        )
        self.upstreamConnection = upstream

        upstream.stateUpdateHandler = { [weak self, weak upstream] state in
            guard let self, let upstream, !self.closed else { return }
            switch state {
            case .ready:
                let established = Data("HTTP/1.1 200 Connection Established\r\n\r\n".utf8)
                self.clientConnection.send(content: established, completion: .contentProcessed { [weak self, weak upstream] err in
                    guard let self, let upstream, err == nil else {
                        self?.closeAll()
                        return
                    }
                    tunnelExchange.statusCode = 200
                    tunnelExchange.statusText = "Tunnel Established"
                    tunnelExchange.durationMs = max(1, Int((Date().timeIntervalSince(self.startedAt) * 1000).rounded()))
                    self.onRecord(tunnelExchange)
                    self.relayBidirectional(exchange: tunnelExchange, upstream: upstream)
                })
            case .failed(let err), .waiting(let err):
                tunnelExchange.statusCode = 502
                tunnelExchange.statusText = "Bad Gateway"
                tunnelExchange.errorMessage = err.localizedDescription
                self.onRecord(tunnelExchange)
                self.closeAll()
            default:
                break
            }
        }
        upstream.start(queue: queue)
    }

    private func relayBidirectional(exchange: CapturedExchange, upstream: NWConnection) {
        var current = exchange
        var clientHalfClosed = false
        var upstreamHalfClosed = false
        var lastReportTime = Date.distantPast

        func reportIfNeeded(force: Bool = false) {
            let now = Date()
            if force || now.timeIntervalSince(lastReportTime) >= 0.25 {
                lastReportTime = now
                current.durationMs = max(1, Int((now.timeIntervalSince(startedAt) * 1000).rounded()))
                onRecord(current)
            }
        }

        func pumpClientToUpstream() {
            clientConnection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
                guard let self, !self.closed else { return }
                if let data, !data.isEmpty {
                    current.requestBytes += data.count
                    reportIfNeeded()
                    upstream.send(content: data, completion: .contentProcessed { [weak self] sendErr in
                        guard let self, !self.closed else { return }
                        if sendErr != nil || error != nil {
                            reportIfNeeded(force: true)
                            self.closeAll()
                        } else if isComplete {
                            clientHalfClosed = true
                            upstream.send(content: nil, contentContext: .defaultMessage, isComplete: true, completion: .contentProcessed { _ in
                                if upstreamHalfClosed {
                                    reportIfNeeded(force: true)
                                    self.closeAll()
                                }
                            })
                        } else {
                            pumpClientToUpstream()
                        }
                    })
                } else if error != nil {
                    reportIfNeeded(force: true)
                    self.closeAll()
                } else {
                    clientHalfClosed = true
                    upstream.send(content: nil, contentContext: .defaultMessage, isComplete: true, completion: .contentProcessed { _ in
                        if upstreamHalfClosed {
                            reportIfNeeded(force: true)
                            self.closeAll()
                        }
                    })
                }
            }
        }

        func pumpUpstreamToClient() {
            upstream.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
                guard let self, !self.closed else { return }
                if let data, !data.isEmpty {
                    current.responseBytes += data.count
                    reportIfNeeded()
                    self.clientConnection.send(content: data, completion: .contentProcessed { [weak self] sendErr in
                        guard let self, !self.closed else { return }
                        if sendErr != nil || error != nil {
                            reportIfNeeded(force: true)
                            self.closeAll()
                        } else if isComplete {
                            upstreamHalfClosed = true
                            self.clientConnection.send(content: nil, contentContext: .defaultMessage, isComplete: true, completion: .contentProcessed { _ in
                                if clientHalfClosed {
                                    reportIfNeeded(force: true)
                                    self.closeAll()
                                }
                            })
                        } else {
                            pumpUpstreamToClient()
                        }
                    })
                } else if error != nil {
                    reportIfNeeded(force: true)
                    self.closeAll()
                } else {
                    upstreamHalfClosed = true
                    self.clientConnection.send(content: nil, contentContext: .defaultMessage, isComplete: true, completion: .contentProcessed { _ in
                        if clientHalfClosed {
                            reportIfNeeded(force: true)
                            self.closeAll()
                        }
                    })
                }
            }
        }

        pumpClientToUpstream()
        pumpUpstreamToClient()
    }

    func closeAll() {
        queue.async { [self] in
            guard !self.closed else { return }
            self.closed = true
            self.clientConnection.stateUpdateHandler = nil
            self.clientConnection.cancel()
            self.upstreamConnection?.stateUpdateHandler = nil
            self.upstreamConnection?.cancel()
            self.upstreamConnection = nil
            self.onClose(self.exchangeID)
        }
    }
}
