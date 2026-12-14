import AppKit
import Foundation
import Network
import Observation
import OmniKitCore

struct LANTransferLog: Identifiable, Sendable {
    enum Kind: String, Sendable {
        case receivedFile
        case receivedText
        case downloaded
    }

    let id = UUID()
    let timestamp = Date()
    let kind: Kind
    let summary: String
    let fileURL: URL?

    var localizedKind: String {
        switch kind {
        case .receivedFile: return OmniL10n.loc("收到文件")
        case .receivedText: return OmniL10n.loc("收到文本")
        case .downloaded: return OmniL10n.loc("对方下载")
        }
    }

    var isIncoming: Bool {
        kind == .receivedFile || kind == .receivedText
    }
}

@Observable
@MainActor
final class LANShareService {
    private(set) var isRunning: Bool = false
    var port: UInt16 = 18900
    var allowUpload: Bool = false
    var requirePIN: Bool = true
    var pinCode: String = String(format: "%04d", Int.random(in: 1000...9999))
    var sharedFiles: [URL] = []
    var sharedText: String = ""
    private(set) var localIPAddress: String = "127.0.0.1"
    private(set) var receivedLogs: [LANTransferLog] = []
    private(set) var lastError: String?

    @ObservationIgnored private var listener: NWListener?
    /// Browser session token issued as an HttpOnly cookie after a correct PIN,
    /// so the PIN itself never has to travel in URLs (history / logs / screenshots).
    @ObservationIgnored private var sessionToken = UUID().uuidString
    @ObservationIgnored private var failedPINAttempts = 0
    @ObservationIgnored private var pinLockoutUntil: Date?
    @ObservationIgnored private var fileIDMap: [URL: String] = [:]
    private let queue = DispatchQueue(label: "com.omnikit.lanshare", qos: .userInitiated)

    var downloadDirectory: URL {
        let dl = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads")
        return dl.appendingPathComponent("OmniKitShare", isDirectory: true)
    }

    var shareURL: String {
        // The PIN is never embedded in the URL: visitors type it once on the
        // PIN page and continue with a session cookie.
        "http://\(localIPAddress):\(port)/"
    }

    private func stableFileID(for url: URL) -> String {
        if let existing = fileIDMap[url] { return existing }
        let assigned = UUID().uuidString.lowercased()
        fileIDMap[url] = assigned
        return assigned
    }

    func addSharedFiles(_ urls: [URL]) {
        var skippedDirectory = false
        for url in urls {
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
                skippedDirectory = true
                continue
            }
            if !sharedFiles.contains(url) {
                _ = stableFileID(for: url)
                sharedFiles.append(url)
            }
        }
        if skippedDirectory {
            ToastHUDController.shared.show(
                message: OmniL10n.loc("暂不支持直接分享文件夹，请压缩为 ZIP 后再拖入"),
                symbol: "folder.badge.minus",
                accent: .orange
            )
        }
    }

    func removeSharedFile(_ url: URL) {
        sharedFiles.removeAll { $0 == url }
        fileIDMap.removeValue(forKey: url)
    }

    func regeneratePIN() {
        pinCode = String(format: "%04d", Int.random(in: 1000...9999))
        sessionToken = UUID().uuidString
        failedPINAttempts = 0
        pinLockoutUntil = nil
    }

    func refreshLocalIP() {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else {
            localIPAddress = "127.0.0.1"
            return
        }
        defer { freeifaddrs(ifaddr) }

        var en0IP: String?
        var otherEnIP: String?
        var ptr: UnsafeMutablePointer<ifaddrs>? = first
        while let addr = ptr {
            if let sa = addr.pointee.ifa_addr, sa.pointee.sa_family == UInt8(AF_INET) {
                let name = String(cString: addr.pointee.ifa_name)
                var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(sa, socklen_t(sa.pointee.sa_len), &hostname, socklen_t(hostname.count), nil, 0, NI_NUMERICHOST) == 0 {
                    let ip = String(cString: hostname)
                    if ip != "127.0.0.1" {
                        if name == "en0" {
                            en0IP = ip
                        } else if name.hasPrefix("en"), otherEnIP == nil {
                            otherEnIP = ip
                        }
                    }
                }
            }
            ptr = addr.pointee.ifa_next
        }
        localIPAddress = en0IP ?? otherEnIP ?? "127.0.0.1"
    }

    func start() {
        guard !isRunning, listener == nil else { return }
        lastError = nil
        refreshLocalIP()
        try? FileManager.default.createDirectory(at: downloadDirectory, withIntermediateDirectories: true)

        guard let nwPort = NWEndpoint.Port(rawValue: port) else {
            lastError = OmniL10n.locf("端口 %@ 无效", "\(port)")
            return
        }

        do {
            let newListener = try NWListener(using: .tcp, on: nwPort)
            newListener.stateUpdateHandler = { [weak self] state in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    switch state {
                    case .ready:
                        self.isRunning = true
                        self.lastError = nil
                    case .failed(let err):
                        self.isRunning = false
                        self.lastError = OmniL10n.locf("启动局域网服务失败：%@", "\(err.localizedDescription)")
                    case .cancelled:
                        self.isRunning = false
                    default:
                        break
                    }
                }
            }
            newListener.newConnectionHandler = { [weak self] conn in
                self?.handleConnection(conn)
            }
            newListener.start(queue: queue)
            self.listener = newListener
        } catch {
            lastError = OmniL10n.locf("无法监听端口 %@：%@", "\(port)", "\(error.localizedDescription)")
        }
    }

    @ObservationIgnored private let connectionBag = LANConnectionBag()

    func stop() {
        listener?.stateUpdateHandler = nil
        listener?.newConnectionHandler = nil
        listener?.cancel()
        listener = nil
        isRunning = false
        connectionBag.cancelAll()
    }

    func toggle() {
        if isRunning { stop() } else { start() }
    }

    // MARK: - Connection Handling

    private nonisolated func handleConnection(_ conn: NWConnection) {
        let key = ObjectIdentifier(conn)
        connectionBag.add(conn, key: key)
        conn.stateUpdateHandler = { [weak self, weak conn] state in
            guard let conn else { return }
            switch state {
            case .failed, .cancelled:
                conn.stateUpdateHandler = nil
                self?.connectionBag.remove(key: key)
            default:
                break
            }
        }
        conn.start(queue: queue)
        receiveCompleteHTTPRequest(conn: conn, buffer: Data())
    }

    private nonisolated func receiveCompleteHTTPRequest(conn: NWConnection, buffer: Data) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 262_144) { [weak self] chunk, _, isComplete, error in
            guard let self else {
                conn.cancel()
                return
            }
            var nextBuf = buffer
            if let chunk {
                nextBuf.append(chunk)
            }

            // Cap at 150 MB safety limit
            if nextBuf.count > 150 * 1024 * 1024 {
                let tooLarge = LANShareEngine.buildHTTPResponse(
                    status: 413,
                    statusText: "Payload Too Large",
                    contentType: "text/plain; charset=utf-8",
                    body: Data("File too large".utf8)
                )
                conn.send(content: tooLarge, completion: .contentProcessed { _ in conn.cancel() })
                return
            }

            if let headerEnd = nextBuf.range(of: Data("\r\n\r\n".utf8)),
               let headerStr = String(data: nextBuf[nextBuf.startIndex..<headerEnd.lowerBound], encoding: .utf8) {
                let contentLength = Self.extractContentLength(from: headerStr)
                let currentBodyCount = nextBuf.count - headerEnd.upperBound
                if currentBodyCount >= contentLength || isComplete || error != nil {
                    let finalData = nextBuf
                    Task { [weak self] in
                        guard let self else {
                            conn.cancel()
                            return
                        }
                        let plan = await self.handleHTTPRequestOffMain(finalData)
                        switch plan {
                        case .buffered(let responseData):
                            conn.send(content: responseData, completion: .contentProcessed { _ in conn.cancel() })
                        case .fileStream(let header, let fileURL):
                            Self.streamFileResponse(conn: conn, header: header, fileURL: fileURL)
                        }
                    }
                    return
                }
            } else if isComplete || error != nil {
                conn.cancel()
                return
            }

            self.receiveCompleteHTTPRequest(conn: conn, buffer: nextBuf)
        }
    }

    private nonisolated static func extractContentLength(from headersText: String) -> Int {
        for line in headersText.components(separatedBy: "\r\n") {
            if line.lowercased().hasPrefix("content-length:") {
                let val = line.dropFirst("content-length:".count).trimmingCharacters(in: .whitespaces)
                return Int(val) ?? 0
            }
        }
        return 0
    }

    private nonisolated static func isSameOriginPostAllowed(_ req: LANHTTPRequest) -> Bool {
        let hostHeader = (req.headers["host"] ?? "").split(separator: ":").first.map(String.init)?.lowercased() ?? ""
        if let origin = req.headers["origin"], !origin.isEmpty {
            guard origin != "null", let originHost = URL(string: origin)?.host?.lowercased(), !hostHeader.isEmpty else { return false }
            return originHost == hostHeader
        }
        if let referer = req.headers["referer"], !referer.isEmpty {
            guard let refHost = URL(string: referer)?.host?.lowercased(), !hostHeader.isEmpty else { return false }
            return refHost == hostHeader
        }
        return true
    }

    private enum LANHTTPResponsePlan: Sendable {
        case buffered(Data)
        case fileStream(header: Data, fileURL: URL)
    }

    private func handleHTTPRequestOffMain(_ raw: Data) async -> LANHTTPResponsePlan {
        let parsedReq: LANHTTPRequest? = await Task.detached(priority: .userInitiated) {
            LANShareEngine.parseHTTPRequest(raw)
        }.value
        guard let req = parsedReq else {
            return .buffered(LANShareEngine.buildHTTPResponse(status: 400, statusText: "Bad Request", contentType: "text/plain", body: Data("Bad Request".utf8)))
        }

        if requirePIN {
            if let lockout = pinLockoutUntil, lockout > Date() {
                return .buffered(LANShareEngine.buildHTTPResponse(status: 429, statusText: "Too Many Requests", contentType: "text/plain", body: Data("Too many incorrect PIN attempts. Please wait a minute and try again.".utf8)))
            }

            if req.method == "POST" && req.path == "/auth" {
                guard Self.isSameOriginPostAllowed(req) else {
                    return .buffered(LANShareEngine.buildHTTPResponse(status: 403, statusText: "Forbidden", contentType: "text/plain", body: Data("Forbidden origin".utf8)))
                }
                let fields = await Task.detached(priority: .userInitiated) {
                    LANShareEngine.parseFormURLEncoded(req.body)
                }.value
                let submittedPIN = fields["pin"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                if submittedPIN == pinCode {
                    failedPINAttempts = 0
                    return .buffered(LANShareEngine.buildHTTPResponse(
                        status: 303,
                        statusText: "See Other",
                        contentType: "text/plain; charset=utf-8",
                        extraHeaders: [
                            ("Location", "/"),
                            ("Set-Cookie", "omnikit_session=\(sessionToken); Path=/; HttpOnly; SameSite=Lax")
                        ],
                        body: Data()
                    ))
                } else {
                    if !submittedPIN.isEmpty {
                        failedPINAttempts += 1
                        if failedPINAttempts >= 8 {
                            failedPINAttempts = 0
                            pinLockoutUntil = Date().addingTimeInterval(60)
                        }
                    }
                    let html = LANShareEngine.renderPINPromptHTML(invalidAttempt: true)
                    return .buffered(LANShareEngine.buildHTTPResponse(status: 200, statusText: "OK", contentType: "text/html; charset=utf-8", body: Data(html.utf8)))
                }
            }

            let cookieHeader = req.headers["cookie"] ?? ""
            let hasSession = cookieHeader.split(separator: ";").contains {
                $0.trimmingCharacters(in: .whitespaces) == "omnikit_session=\(sessionToken)"
            }
            if !hasSession {
                if req.method == "POST" {
                    return .buffered(LANShareEngine.buildHTTPResponse(status: 401, statusText: "Unauthorized", contentType: "text/plain", body: Data("PIN authentication required".utf8)))
                }
                let html = LANShareEngine.renderPINPromptHTML(invalidAttempt: false)
                return .buffered(LANShareEngine.buildHTTPResponse(status: 200, statusText: "OK", contentType: "text/html; charset=utf-8", body: Data(html.utf8)))
            }
        } else if req.method == "POST" && req.path == "/auth" {
            return .buffered(LANShareEngine.buildHTTPResponse(status: 303, statusText: "See Other", contentType: "text/plain", extraHeaders: [("Location", "/")], body: Data()))
        }

        // Portal and download links never carry the PIN; the session cookie
        // issued via POST /auth authenticates subsequent requests.
        let pinParam = ""
        let filesSnapshot: [(id: String, url: URL)] = sharedFiles.map { (stableFileID(for: $0), $0) }
        let textSnapshot = sharedText
        let uploadAllowed = allowUpload
        let dlDir = downloadDirectory

        if req.method == "GET" && req.path == "/" {
            let entries = await Task.detached(priority: .userInitiated) {
                Self.fileEntrySummaries(filesSnapshot)
            }.value
            let html = LANShareEngine.renderMobilePortalHTML(
                sharedFiles: entries,
                sharedText: textSnapshot,
                allowUpload: uploadAllowed,
                pinQuery: pinParam
            )
            return .buffered(LANShareEngine.buildHTTPResponse(
                status: 200, statusText: "OK", contentType: "text/html; charset=utf-8",
                body: Data(html.utf8)
            ))
        }

        if req.method == "GET" && req.path.hasPrefix("/download/") {
            let idStr = String(req.path.dropFirst("/download/".count))
            guard let match = filesSnapshot.first(where: { $0.id == idStr }) else {
                return .buffered(LANShareEngine.buildHTTPResponse(status: 404, statusText: "Not Found", contentType: "text/plain", body: Data("Not Found".utf8)))
            }
            let fileURL = match.url
            let encodedName = fileURL.lastPathComponent.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? fileURL.lastPathComponent
            let mime = LANShareEngine.mimeType(forFileName: fileURL.lastPathComponent)
            let streamHeader: Data? = await Task.detached(priority: .userInitiated) {
                guard let attrs = try? FileManager.default.attributesOfItem(atPath: fileURL.path),
                      let fileSize = (attrs[.size] as? NSNumber)?.int64Value,
                      let probe = try? FileHandle(forReadingFrom: fileURL) else {
                    return nil
                }
                try? probe.close()
                return LANShareEngine.buildHTTPResponse(
                    status: 200,
                    statusText: "OK",
                    contentType: mime,
                    extraHeaders: [("Content-Disposition", "attachment; filename*=UTF-8''\(encodedName)")],
                    body: Data(),
                    contentLengthOverride: fileSize
                )
            }.value
            guard let streamHeader else {
                return .buffered(LANShareEngine.buildHTTPResponse(status: 500, statusText: "Read Error", contentType: "text/plain", body: Data("Read failed".utf8)))
            }
            receivedLogs.insert(LANTransferLog(kind: .downloaded, summary: fileURL.lastPathComponent, fileURL: fileURL), at: 0)
            return .fileStream(header: streamHeader, fileURL: fileURL)
        }

        if req.method == "POST" && req.path == "/upload" {
            guard uploadAllowed else {
                return .buffered(LANShareEngine.buildHTTPResponse(status: 403, statusText: "Forbidden", contentType: "text/plain", body: Data("Upload disabled".utf8)))
            }
            guard Self.isSameOriginPostAllowed(req) else {
                return .buffered(LANShareEngine.buildHTTPResponse(status: 403, statusText: "Forbidden", contentType: "text/plain", body: Data("Forbidden origin".utf8)))
            }
            let ctype = req.headers["content-type"] ?? ""
            let bodyData = req.body
            let savedTargets: [URL] = await Task.detached(priority: .userInitiated) {
                let uploaded = LANShareEngine.extractMultipartFiles(body: bodyData, contentType: ctype)
                try? FileManager.default.createDirectory(at: dlDir, withIntermediateDirectories: true)
                var saved: [URL] = []
                for file in uploaded {
                    let target = Self.uniqueDestinationSync(for: file.fileName, in: dlDir)
                    if (try? file.data.write(to: target, options: .atomic)) != nil {
                        saved.append(target)
                    }
                }
                return saved
            }.value

            for target in savedTargets {
                receivedLogs.insert(LANTransferLog(kind: .receivedFile, summary: target.lastPathComponent, fileURL: target), at: 0)
            }
            if !savedTargets.isEmpty {
                ToastHUDController.shared.show(
                    message: OmniL10n.locf("局域网收到 %@ 个文件：%@", "\(savedTargets.count)", "\(savedTargets[0].lastPathComponent)"),
                    symbol: "arrow.down.doc.fill",
                    accent: .green
                )
            }

            let savedNames = savedTargets.map(\.lastPathComponent)
            let entries = await Task.detached(priority: .userInitiated) {
                Self.fileEntrySummaries(filesSnapshot)
            }.value
            let flash = savedNames.isEmpty ? OmniL10n.loc("未检测到上传文件") : OmniL10n.locf("已成功发送到 Mac：%@", "\(savedNames.joined(separator: ", "))")
            let html = LANShareEngine.renderMobilePortalHTML(
                sharedFiles: entries,
                sharedText: textSnapshot,
                allowUpload: uploadAllowed,
                pinQuery: pinParam,
                flashMessage: flash
            )
            return .buffered(LANShareEngine.buildHTTPResponse(status: 200, statusText: "OK", contentType: "text/html; charset=utf-8", body: Data(html.utf8)))
        }

        if req.method == "POST" && req.path == "/text" {
            guard uploadAllowed else {
                return .buffered(LANShareEngine.buildHTTPResponse(status: 403, statusText: "Forbidden", contentType: "text/plain", body: Data("Upload disabled".utf8)))
            }
            guard Self.isSameOriginPostAllowed(req) else {
                return .buffered(LANShareEngine.buildHTTPResponse(status: 403, statusText: "Forbidden", contentType: "text/plain", body: Data("Forbidden origin".utf8)))
            }
            let fields = LANShareEngine.parseFormURLEncoded(req.body)
            let receivedText = fields["text"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !receivedText.isEmpty {
                let pb = NSPasteboard.general
                pb.clearContents()
                pb.setString(receivedText, forType: .string)
                receivedLogs.insert(LANTransferLog(kind: .receivedText, summary: receivedText, fileURL: nil), at: 0)
                ToastHUDController.shared.show(message: OmniL10n.loc("已接收局域网文本并写入 Mac 剪贴板"), symbol: "doc.on.clipboard.fill", accent: .cyan)
            }
            let entries = await Task.detached(priority: .userInitiated) {
                Self.fileEntrySummaries(filesSnapshot)
            }.value
            let html = LANShareEngine.renderMobilePortalHTML(
                sharedFiles: entries,
                sharedText: textSnapshot,
                allowUpload: uploadAllowed,
                pinQuery: pinParam,
                flashMessage: receivedText.isEmpty ? nil : OmniL10n.loc("文本已复制到 Mac 剪贴板")
            )
            return .buffered(LANShareEngine.buildHTTPResponse(status: 200, statusText: "OK", contentType: "text/html; charset=utf-8", body: Data(html.utf8)))
        }

        return .buffered(LANShareEngine.buildHTTPResponse(status: 404, statusText: "Not Found", contentType: "text/plain", body: Data("Not Found".utf8)))
    }

    private nonisolated static func streamFileResponse(conn: NWConnection, header: Data, fileURL: URL) {
        let streamQueue = DispatchQueue(label: "com.omnikit.lan.stream", qos: .userInitiated)
        let chunkSize = 256 * 1024
        conn.send(content: header, completion: .contentProcessed { headerErr in
            guard headerErr == nil else {
                conn.cancel()
                return
            }
            streamQueue.async {
                guard let handle = try? FileHandle(forReadingFrom: fileURL) else {
                    conn.cancel()
                    return
                }
                func sendNextChunk() {
                    let chunk = (try? handle.read(upToCount: chunkSize)) ?? Data()
                    guard !chunk.isEmpty else {
                        try? handle.close()
                        conn.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in
                            conn.cancel()
                        })
                        return
                    }
                    conn.send(content: chunk, completion: .contentProcessed { err in
                        if err != nil {
                            try? handle.close()
                            conn.cancel()
                            return
                        }
                        streamQueue.async {
                            sendNextChunk()
                        }
                    })
                }
                sendNextChunk()
            }
        })
    }

    private nonisolated static func fileEntrySummaries(_ files: [(id: String, url: URL)]) -> [(id: String, name: String, sizeLabel: String)] {
        files.map { entry in
            let attrs = try? FileManager.default.attributesOfItem(atPath: entry.url.path)
            let size = (attrs?[.size] as? NSNumber)?.uint64Value ?? 0
            return (id: entry.id, name: entry.url.lastPathComponent, sizeLabel: SystemMetricsFormatter.formatBytes(size))
        }
    }

    private nonisolated static func uniqueDestinationSync(for fileName: String, in directory: URL) -> URL {
        let fm = FileManager.default
        let baseURL = URL(fileURLWithPath: fileName)
        let stem = baseURL.deletingPathExtension().lastPathComponent
        let ext = baseURL.pathExtension
        var candidate = directory.appendingPathComponent(fileName)
        var counter = 2
        while fm.fileExists(atPath: candidate.path) {
            let suffixed = ext.isEmpty ? "\(stem)_\(counter)" : "\(stem)_\(counter).\(ext)"
            candidate = directory.appendingPathComponent(suffixed)
            counter += 1
        }
        return candidate
    }
}

private final class LANConnectionBag: @unchecked Sendable {
    private let lock = NSLock()
    private var connections: [ObjectIdentifier: NWConnection] = [:]

    func add(_ conn: NWConnection, key: ObjectIdentifier) {
        lock.lock()
        connections[key] = conn
        lock.unlock()
    }

    func remove(key: ObjectIdentifier) {
        lock.lock()
        connections.removeValue(forKey: key)
        lock.unlock()
    }

    func cancelAll() {
        lock.lock()
        let all = Array(connections.values)
        connections.removeAll()
        lock.unlock()
        for c in all {
            c.stateUpdateHandler = nil
            c.cancel()
        }
    }
}
