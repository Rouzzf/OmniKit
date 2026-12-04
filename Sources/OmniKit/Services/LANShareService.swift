import AppKit
import Foundation
import Network
import Observation
import OmniKitCore

struct LANTransferLog: Identifiable, Sendable {
    let id = UUID()
    let timestamp = Date()
    let kind: String // "收到文件" / "收到文本" / "已下载"
    let summary: String
    let fileURL: URL?

    var isIncoming: Bool {
        kind == "收到文件" || kind == "收到文本"
    }
}

@Observable
@MainActor
final class LANShareService {
    private(set) var isRunning: Bool = false
    var port: UInt16 = 18900
    var allowUpload: Bool = true
    var requirePIN: Bool = false
    var pinCode: String = String(format: "%04d", Int.random(in: 1000...9999))
    var sharedFiles: [URL] = []
    var sharedText: String = ""
    private(set) var localIPAddress: String = "127.0.0.1"
    private(set) var receivedLogs: [LANTransferLog] = []
    private(set) var lastError: String?

    @ObservationIgnored private var listener: NWListener?
    private let queue = DispatchQueue(label: "com.omnikit.lanshare", qos: .userInitiated)

    var downloadDirectory: URL {
        let dl = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads")
        return dl.appendingPathComponent("OmniKitShare", isDirectory: true)
    }

    var shareURL: String {
        let base = "http://\(localIPAddress):\(port)/"
        return requirePIN ? "\(base)?pin=\(pinCode)" : base
    }

    func addSharedFiles(_ urls: [URL]) {
        for url in urls where !sharedFiles.contains(url) {
            sharedFiles.append(url)
        }
    }

    func removeSharedFile(_ url: URL) {
        sharedFiles.removeAll { $0 == url }
    }

    func regeneratePIN() {
        pinCode = String(format: "%04d", Int.random(in: 1000...9999))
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
        guard !isRunning else { return }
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

    func stop() {
        listener?.cancel()
        listener = nil
        isRunning = false
    }

    func toggle() {
        if isRunning { stop() } else { start() }
    }

    // MARK: - Connection Handling

    private nonisolated func handleConnection(_ conn: NWConnection) {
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
                    Task { @MainActor [weak self] in
                        guard let self else {
                            conn.cancel()
                            return
                        }
                        let responseData = self.routeHTTPRequest(finalData)
                        conn.send(content: responseData, completion: .contentProcessed { _ in conn.cancel() })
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

    private func routeHTTPRequest(_ raw: Data) -> Data {
        guard let req = LANShareEngine.parseHTTPRequest(raw) else {
            return LANShareEngine.buildHTTPResponse(status: 400, statusText: "Bad Request", contentType: "text/plain", body: Data("Bad Request".utf8))
        }

        let providedPIN = req.queryItems["pin"] ?? ""
        if requirePIN && providedPIN != pinCode {
            let html = LANShareEngine.renderPINPromptHTML(invalidAttempt: !providedPIN.isEmpty)
            return LANShareEngine.buildHTTPResponse(status: 200, statusText: "OK", contentType: "text/html; charset=utf-8", body: Data(html.utf8))
        }

        let pinParam = requirePIN ? pinCode : ""

        if req.method == "GET" && req.path == "/" {
            let entries: [(id: String, name: String, sizeLabel: String)] = sharedFiles.enumerated().map { idx, url in
                let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
                let size = (attrs?[.size] as? NSNumber)?.uint64Value ?? 0
                return (id: "\(idx)", name: url.lastPathComponent, sizeLabel: SystemMetricsFormatter.formatBytes(size))
            }
            let html = LANShareEngine.renderMobilePortalHTML(
                sharedFiles: entries,
                sharedText: sharedText,
                allowUpload: allowUpload,
                pinQuery: pinParam
            )
            return LANShareEngine.buildHTTPResponse(status: 200, statusText: "OK", contentType: "text/html; charset=utf-8", body: Data(html.utf8))
        }

        if req.method == "GET" && req.path.hasPrefix("/download/") {
            let idStr = String(req.path.dropFirst("/download/".count))
            guard let idx = Int(idStr), sharedFiles.indices.contains(idx) else {
                return LANShareEngine.buildHTTPResponse(status: 404, statusText: "Not Found", contentType: "text/plain", body: Data("Not Found".utf8))
            }
            let fileURL = sharedFiles[idx]
            guard let fileData = try? Data(contentsOf: fileURL) else {
                return LANShareEngine.buildHTTPResponse(status: 500, statusText: "Read Error", contentType: "text/plain", body: Data("Read failed".utf8))
            }
            receivedLogs.insert(LANTransferLog(kind: OmniL10n.loc("对方下载"), summary: fileURL.lastPathComponent, fileURL: fileURL), at: 0)
            let encodedName = fileURL.lastPathComponent.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? fileURL.lastPathComponent
            return LANShareEngine.buildHTTPResponse(
                status: 200,
                statusText: "OK",
                contentType: LANShareEngine.mimeType(forFileName: fileURL.lastPathComponent),
                extraHeaders: [("Content-Disposition", "attachment; filename*=UTF-8''\(encodedName)")],
                body: fileData
            )
        }

        if req.method == "POST" && req.path == "/upload" {
            guard allowUpload else {
                return LANShareEngine.buildHTTPResponse(status: 403, statusText: "Forbidden", contentType: "text/plain", body: Data("Upload disabled".utf8))
            }
            let ctype = req.headers["content-type"] ?? ""
            let uploaded = LANShareEngine.extractMultipartFiles(body: req.body, contentType: ctype)
            try? FileManager.default.createDirectory(at: downloadDirectory, withIntermediateDirectories: true)

            var savedNames: [String] = []
            for file in uploaded {
                let target = uniqueDestination(for: file.fileName, in: downloadDirectory)
                if (try? file.data.write(to: target, options: .atomic)) != nil {
                    savedNames.append(target.lastPathComponent)
                    receivedLogs.insert(LANTransferLog(kind: OmniL10n.loc("收到文件"), summary: target.lastPathComponent, fileURL: target), at: 0)
                }
            }
            if !savedNames.isEmpty {
                ToastHUDController.shared.show(
                    message: OmniL10n.locf("局域网收到 %@ 个文件：%@", "\(savedNames.count)", "\(savedNames[0])"),
                    symbol: "arrow.down.doc.fill",
                    accent: .green
                )
            }

            let entries = sharedFiles.enumerated().map { idx, url in
                let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
                let size = (attrs?[.size] as? NSNumber)?.uint64Value ?? 0
                return (id: "\(idx)", name: url.lastPathComponent, sizeLabel: SystemMetricsFormatter.formatBytes(size))
            }
            let flash = savedNames.isEmpty ? OmniL10n.loc("未检测到上传文件") : OmniL10n.locf("已成功发送到 Mac：%@", "\(savedNames.joined(separator: ", "))")
            let html = LANShareEngine.renderMobilePortalHTML(
                sharedFiles: entries,
                sharedText: sharedText,
                allowUpload: allowUpload,
                pinQuery: pinParam,
                flashMessage: flash
            )
            return LANShareEngine.buildHTTPResponse(status: 200, statusText: "OK", contentType: "text/html; charset=utf-8", body: Data(html.utf8))
        }

        if req.method == "POST" && req.path == "/text" {
            let fields = LANShareEngine.parseFormURLEncoded(req.body)
            let receivedText = fields["text"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !receivedText.isEmpty {
                let pb = NSPasteboard.general
                pb.clearContents()
                pb.setString(receivedText, forType: .string)
                receivedLogs.insert(LANTransferLog(kind: OmniL10n.loc("收到文本"), summary: receivedText, fileURL: nil), at: 0)
                ToastHUDController.shared.show(message: OmniL10n.loc("已接收局域网文本并写入 Mac 剪贴板"), symbol: "doc.on.clipboard.fill", accent: .cyan)
            }
            let entries = sharedFiles.enumerated().map { idx, url in
                let attrs = try? FileManager.default.attributesOfItem(atPath: url.path)
                let size = (attrs?[.size] as? NSNumber)?.uint64Value ?? 0
                return (id: "\(idx)", name: url.lastPathComponent, sizeLabel: SystemMetricsFormatter.formatBytes(size))
            }
            let html = LANShareEngine.renderMobilePortalHTML(
                sharedFiles: entries,
                sharedText: sharedText,
                allowUpload: allowUpload,
                pinQuery: pinParam,
                flashMessage: receivedText.isEmpty ? nil : OmniL10n.loc("文本已复制到 Mac 剪贴板")
            )
            return LANShareEngine.buildHTTPResponse(status: 200, statusText: "OK", contentType: "text/html; charset=utf-8", body: Data(html.utf8))
        }

        return LANShareEngine.buildHTTPResponse(status: 404, statusText: "Not Found", contentType: "text/plain", body: Data("Not Found".utf8))
    }

    private func uniqueDestination(for fileName: String, in directory: URL) -> URL {
        let fm = FileManager.default
        let candidate = directory.appendingPathComponent(fileName)
        if !fm.fileExists(atPath: candidate.path) {
            return candidate
        }
        let stem = candidate.deletingPathExtension().lastPathComponent
        let ext = candidate.pathExtension
        var n = 2
        while true {
            let name = ext.isEmpty ? "\(stem)_\(n)" : "\(stem)_\(n).\(ext)"
            let next = directory.appendingPathComponent(name)
            if !fm.fileExists(atPath: next.path) { return next }
            n += 1
        }
    }
}
