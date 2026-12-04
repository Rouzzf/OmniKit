import Network
import OmniKitCore
import SwiftUI

struct PacketCaptureView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.omniOpenTool) private var omniOpenTool
    @Environment(\.omniAskAI) private var omniAskAI
    let appState: AppState

    @State private var query = ""
    @State private var filter: ExchangeFilter = .all
    @State private var selectedID: UUID?
    @State private var inspectorTab = 0 // 0: 概览, 1: 请求, 2: 响应

    @State private var showComposer = false
    @State private var composerMethod = "GET"
    @State private var composerURL = "http://omnikit.local/api/demo?env=dev&v=2"
    @State private var composerHeaders = "Accept: application/json\nContent-Type: application/json"
    @State private var composerBody = "{\n  \"message\": \"Hello from OmniKit Composer\"\n}"
    @State private var portText = "8888"

    enum ExchangeFilter: String, CaseIterable, Identifiable {
        case all = "全部"
        case httpOnly = "HTTP"
        case httpsTunnel = "HTTPS 隧道"
        case success = "2xx"
        case error = "4xx/5xx"
        case json = "JSON"

        var id: String { rawValue }
        var localizedTitle: String { OmniL10n.loc(rawValue) }
    }

    private var capture: PacketCaptureService {
        appState.packetCaptureService
    }

    private var filteredExchanges: [CapturedExchange] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return capture.exchanges.filter { ex in
            switch filter {
            case .all: break
            case .httpOnly: if ex.isTunnel { return false }
            case .httpsTunnel: if !ex.isTunnel { return false }
            case .success: if !(200...299).contains(ex.statusCode ?? 0) { return false }
            case .error: if (ex.statusCode ?? 0) < 400 { return false }
            case .json: if !ex.isJSON { return false }
            }

            if q.isEmpty { return true }
            return ex.host.lowercased().contains(q)
                || ex.path.lowercased().contains(q)
                || ex.method.lowercased().contains(q)
                || ex.fullURL.lowercased().contains(q)
                || (ex.statusCode.map { String($0).contains(q) } ?? false)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 10) {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) {
                        statusAndPortControls
                        primaryActionControls
                        Spacer(minLength: 4)
                        clearExchangesButton
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            statusAndPortControls
                            Spacer()
                            clearExchangesButton
                        }
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                primaryActionControls
                            }
                        }
                    }
                }

                if let err = capture.lastError {
                    HStack {
                        OmniBadge(text: err, color: .red)
                        Spacer()
                    }
                }

                HStack(spacing: 10) {
                    OmniSearchField(placeholder: OmniL10n.loc("过滤域名、路径、Method 或状态码…"), text: $query)
                        .frame(maxWidth: 320)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(ExchangeFilter.allCases) { item in
                                let selected = filter == item
                                Button {
                                    filter = item
                                } label: {
                                    Text(item.localizedTitle)
                                        .font(.system(size: 12, weight: selected ? .semibold : .medium))
                                        .padding(.horizontal, 10)
                                        .frame(height: 26)
                                        .background(Capsule().fill(selected ? Color.accentColor : OmniPalette.subtleSurface(colorScheme)))
                                        .overlay(Capsule().strokeBorder(selected ? Color.clear : OmniPalette.borderColor(colorScheme), lineWidth: 0.75))
                                        .foregroundStyle(selected ? .white : .primary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .padding(16)

            Divider().opacity(0.5)

            HSplitView {
                if filteredExchanges.isEmpty {
                    OmniEmptyState(
                        icon: "dot.radiowaves.left.and.right",
                        title: capture.isRunning ? appState.t("等待网络请求通过代理…", "Waiting for traffic…") : appState.t("抓包代理尚未启动", "Proxy Not Started"),
                        subtitle: appState.t("点击「测试」或「发包」立即体验，也可开启系统代理捕获流量", "Click Test or Compose to try immediately, or enable system proxy capture"),
                        actionTitle: capture.isRunning ? appState.t("发送测试请求", "Send Test Request") : appState.t("立即启动抓包", "Start Capture")
                    ) {
                        if capture.isRunning {
                            capture.sendDemoRequest()
                        } else {
                            capture.start()
                        }
                    }
                    .frame(minWidth: 280, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 3) {
                            ForEach(filteredExchanges) { ex in
                                ExchangeListRow(
                                    exchange: ex,
                                    isSelected: (selectedID ?? filteredExchanges.first?.id) == ex.id
                                )
                                .onTapGesture {
                                    selectedID = ex.id
                                }
                            }
                        }
                        .padding(10)
                    }
                    .frame(minWidth: 280, idealWidth: 360, maxHeight: .infinity)
                }

                if let current = filteredExchanges.first(where: { $0.id == selectedID }) ?? filteredExchanges.first {
                    inspectorView(for: current)
                        .frame(minWidth: 340, maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    OmniEmptyState(
                        icon: "doc.text.magnifyingglass",
                        title: appState.t("未选中请求", "No Request Selected"),
                        subtitle: appState.t("在左侧列表选择一条记录查看 Headers、Query 参数、JSON 响应与 cURL", "Select an exchange on the left to inspect headers, query params, JSON body, and cURL")
                    )
                    .frame(minWidth: 340, maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .onAppear {
            portText = "\(capture.port)"
        }
        .onChange(of: capture.port) { _, newPort in
            if portText != "\(newPort)" {
                portText = "\(newPort)"
            }
        }
        .sheet(isPresented: $showComposer) {
            composerSheet
        }
    }

    @ViewBuilder
    private var statusAndPortControls: some View {
        if capture.isRunning {
            OmniBadge(text: OmniL10n.locf("监听中 127.0.0.1:%@", "\(capture.port)"), color: .green, showDot: true)
        } else {
            OmniBadge(text: OmniL10n.locf("未启动 · 127.0.0.1:%@", "\(capture.port)"), color: .secondary)
        }

        HStack(spacing: 6) {
            Text(OmniL10n.loc("端口"))
                .font(OmniFont.secondary)
                .foregroundStyle(.secondary)
            OmniTextField(placeholder: "8888", text: $portText)
                .frame(width: 68)
                .disabled(capture.isRunning)
                .onChange(of: portText) { _, newVal in
                    if let p = Int(newVal.trimmingCharacters(in: .whitespaces)), (1...65535).contains(p) {
                        capture.port = UInt16(p)
                    }
                }
        }
    }

    @ViewBuilder
    private var primaryActionControls: some View {
        OmniActionButton(
            title: capture.isRunning ? OmniL10n.loc("停止抓包") : OmniL10n.loc("启动抓包"),
            systemImage: capture.isRunning ? "stop.fill" : "play.fill",
            role: .primary,
            tint: capture.isRunning ? .red : .orange
        ) {
            capture.toggle()
        }

        OmniActionButton(
            title: capture.systemProxyEnabled ? OmniL10n.loc("系统代理：已开启") : OmniL10n.loc("接管系统代理"),
            systemImage: capture.systemProxyEnabled ? "network.badge.shield.half.filled" : "network",
            role: .secondary
        ) {
            capture.setSystemProxy(enabled: !capture.systemProxyEnabled)
        }
        .disabled(!capture.isRunning && !capture.systemProxyEnabled)

        CopyActionButton(
            title: OmniL10n.loc("终端环境变量"),
            valueToCopy: capture.terminalExportCommand,
            toastMessage: OmniL10n.loc("已复制 export http_proxy 命令")
        )

        OmniActionButton(title: OmniL10n.loc("发包"), systemImage: "paperplane.fill", role: .secondary) {
            showComposer = true
        }

        OmniActionButton(title: OmniL10n.loc("测试"), systemImage: "bolt.fill", role: .secondary) {
            capture.sendDemoRequest()
        }
    }

    private var clearExchangesButton: some View {
        OmniActionButton(title: OmniL10n.locf("清空 (%@)", "\(capture.exchanges.count)"), role: .destructive) {
            capture.clearExchanges()
            selectedID = nil
        }
        .disabled(capture.exchanges.isEmpty)
        .keyboardShortcut("k", modifiers: .command)
    }

    private var composerSheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(OmniL10n.loc("自定义发包调试（通过代理捕获）"))
                .font(.system(size: 15, weight: .semibold))

            HStack(spacing: 8) {
                OmniSegmentedControl(
                    options: ["GET", "POST", "PUT", "DELETE", "PATCH"].map { ($0, $0) },
                    selection: $composerMethod
                )
                OmniTextField(placeholder: "http://...", text: $composerURL)
            }

            OmniCodeEditor(title: OmniL10n.loc("Headers (每行 Key: Value)"), text: $composerHeaders, showPasteClear: false, language: .http)
                .frame(height: 115)

            if composerMethod != "GET" && composerMethod != "DELETE" {
                OmniCodeEditor(title: "Request Body", text: $composerBody, language: .json)
                    .frame(height: 140)
            }

            HStack {
                Spacer()
                OmniActionButton(title: OmniL10n.loc("取消"), role: .secondary) { showComposer = false }
                OmniActionButton(title: OmniL10n.loc("发送请求"), systemImage: "paperplane.fill", role: .primary) {
                    sendComposedRequest()
                    showComposer = false
                }
            }
        }
        .padding(20)
        .frame(width: 580)
    }

    private func sendComposedRequest() {
        let trimmedRaw = composerURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalizedURL = trimmedRaw.contains("://") ? trimmedRaw : "http://\(trimmedRaw)"
        guard let url = URL(string: normalizedURL),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host,
              !host.isEmpty else {
            ToastHUDController.shared.show(message: OmniL10n.loc("请输入有效的 http:// 或 https:// URL"), symbol: "exclamationmark.triangle", accent: .orange)
            return
        }
        var headerFields: [HTTPHeaderField] = []
        for line in composerHeaders.components(separatedBy: .newlines) {
            if let colon = line.firstIndex(of: ":") {
                let k = String(line[..<colon]).trimmingCharacters(in: .whitespaces)
                let v = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
                if !k.isEmpty { headerFields.append(HTTPHeaderField(name: k, value: v)) }
            }
        }
        let bodyData = (composerMethod == "GET" || composerMethod == "DELETE") ? Data() : Data(composerBody.utf8)
        let basePath = url.path.isEmpty ? "/" : url.path
        let pathWithQuery = basePath + (url.query.map { "?\($0)" } ?? "")
        let ex = CapturedExchange(
            method: composerMethod,
            scheme: scheme,
            host: host,
            port: url.port ?? (scheme == "https" ? 443 : 80),
            path: pathWithQuery,
            fullURL: normalizedURL,
            requestHeaders: headerFields,
            requestBody: bodyData
        )
        capture.replayExchange(ex)
    }

    @ViewBuilder
    private func inspectorView(for ex: CapturedExchange) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                OmniBadge(text: ex.method, color: methodColor(ex.method))
                if let code = ex.statusCode {
                    OmniBadge(text: "\(code) \(ex.statusText ?? "")", color: statusColor(code))
                } else {
                    OmniBadge(text: OmniL10n.loc("处理中"), color: .secondary)
                }

                Text(ex.fullURL)
                    .font(OmniFont.mono)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)

                Spacer()

                if !ex.isTunnel {
                    OmniActionButton(title: OmniL10n.loc("重放"), systemImage: "arrow.clockwise", role: .secondary, height: 26) {
                        capture.replayExchange(ex)
                    }
                    OmniActionButton(title: OmniL10n.loc("编辑调试"), systemImage: "paperplane", role: .secondary, height: 26) {
                        omniOpenTool?(.apiClient, ex.cURLCommand)
                    }
                }

                Menu {
                    if ex.isJSON && !ex.prettyResponseBody.isEmpty {
                        Button(OmniL10n.loc("在 JSON 工具中格式化")) {
                            omniOpenTool?(.devJSON, ex.prettyResponseBody)
                        }
                        Button(OmniL10n.loc("在 JSONPath 中过滤")) {
                            omniOpenTool?(.devJSONPath, ex.prettyResponseBody)
                        }
                    }
                    if ex.scheme == "https" {
                        Button(OmniL10n.loc("检查目标 HTTPS 证书")) {
                            omniOpenTool?(.devCertInspector, "\(ex.host):\(ex.port)")
                        }
                    }
                } label: {
                    Label(OmniL10n.loc("流转"), systemImage: "arrow.triangle.branch")
                        .font(.system(size: 11.5, weight: .medium))
                        .padding(.horizontal, 8)
                        .frame(height: 26)
                        .background(RoundedRectangle(cornerRadius: 6).fill(OmniPalette.subtleSurface(colorScheme)))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()

                if appState.isAIReady {
                    OmniActionButton(title: OmniL10n.loc("AI 解读"), systemImage: "sparkles", role: .secondary, height: 26) {
                        let statusStr = ex.statusCode.map { "\($0) \(ex.statusText ?? "")" } ?? "pending"
                        let reqHdrs = ex.requestHeaders.prefix(12).map { "\($0.name): \($0.value)" }.joined(separator: "\n")
                        let reqBody = ex.prettyRequestBody.isEmpty ? "" : "\nRequest Body:\n\(String(ex.prettyRequestBody.prefix(800)))"
                        let respHdrs = ex.responseHeaders.prefix(12).map { "\($0.name): \($0.value)" }.joined(separator: "\n")
                        let bodySnippet = String(ex.prettyResponseBody.prefix(2000))
                        let prompt = "\(ex.method) \(ex.fullURL)\nRequest Headers:\n\(reqHdrs)\(reqBody)\n\nStatus: \(statusStr)\nResponse Headers:\n\(respHdrs)\n\nResponse Body:\n\(bodySnippet)"
                        let isErr = (ex.statusCode ?? 200) >= 400 || ex.errorMessage != nil
                        omniAskAI?(isErr ? .explainError : .ask, prompt)
                    }
                }

                CopyActionButton(title: OmniL10n.loc("复制 cURL"), valueToCopy: ex.cURLCommand, toastMessage: OmniL10n.loc("已复制 cURL 命令"), compact: false)
            }
            .padding(14)

            HStack {
                OmniSegmentedControl(
                    options: [
                        (0, OmniL10n.loc("概览")),
                        (1, OmniL10n.locf("请求 (%@)", "\(ex.requestHeaders.count)")),
                        (2, OmniL10n.locf("响应 (%@)", "\(ex.responseHeaders.count)"))
                    ],
                    selection: $inspectorTab
                )
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 10)

            Divider().opacity(0.5)

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    switch inspectorTab {
                    case 0:
                        overviewInspector(ex)
                    case 1:
                        let qItems = parsedQueryItems(from: ex.fullURL)
                        if !qItems.isEmpty {
                            headersTable(title: OmniL10n.loc("Query 参数"), headers: qItems)
                        }
                        headersTable(title: "Request Headers", headers: ex.requestHeaders)
                        if !ex.requestBody.isEmpty {
                            OmniCodeViewer(title: "Request Body", text: ex.prettyRequestBody, language: ex.isRequestJSON ? .json : .plain)
                                .frame(minHeight: 190)
                        }
                    default:
                        headersTable(title: "Response Headers", headers: ex.responseHeaders)
                        if ex.isTunnel {
                            OmniCard {
                                Label(OmniL10n.loc("HTTPS CONNECT 隧道流量采用端到端 TLS 加密转发，已统计双向传输字节数。"), systemImage: "lock.shield")
                                    .font(OmniFont.secondary)
                                    .foregroundStyle(.secondary)
                            }
                        } else if !ex.responseBody.isEmpty {
                            OmniCodeViewer(title: ex.isJSON ? OmniL10n.loc("Response Body (已自动格式化 JSON)") : "Response Body", text: ex.prettyResponseBody, language: ex.isJSON ? .json : .plain)
                                .frame(minHeight: 240)
                        }
                    }
                }
                .padding(14)
            }
        }
        .background(OmniPalette.subtleSurface(colorScheme))
    }

    private func parsedQueryItems(from rawURL: String) -> [HTTPHeaderField] {
        guard let comps = URLComponents(string: rawURL), let items = comps.queryItems else {
            return []
        }
        return items.map { HTTPHeaderField(name: $0.name, value: $0.value ?? "") }
    }

    private func overviewInspector(_ ex: CapturedExchange) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            OmniCard {
                VStack(alignment: .leading, spacing: 8) {
                    kvRow("URL", ex.fullURL)
                    Divider().opacity(0.4)
                    kvRow(OmniL10n.loc("主机 / 端口"), "\(ex.host):\(ex.port)")
                    Divider().opacity(0.4)
                    kvRow(OmniL10n.loc("耗时"), "\(ex.durationMs) ms")
                    Divider().opacity(0.4)
                    kvRow(OmniL10n.loc("请求大小"), SystemMetricsFormatter.formatBytes(UInt64(max(0, ex.requestBytes))))
                    Divider().opacity(0.4)
                    kvRow(OmniL10n.loc("响应大小"), SystemMetricsFormatter.formatBytes(UInt64(max(0, ex.responseBytes))))
                    if let ct = ex.contentType {
                        Divider().opacity(0.4)
                        kvRow("Content-Type", ct)
                    }
                    if let err = ex.errorMessage {
                        Divider().opacity(0.4)
                        kvRow(OmniL10n.loc("错误信息"), err)
                    }
                }
            }

            OmniCodeViewer(title: OmniL10n.loc("等效 cURL 命令"), text: ex.cURLCommand, showLineNumbers: false)
                .frame(minHeight: 110)
        }
    }

    private func headersTable(title: String, headers: [HTTPHeaderField]) -> some View {
        OmniCard(padding: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                    .font(OmniFont.secondaryMedium)
                    .foregroundStyle(.secondary)

                if headers.isEmpty {
                    Text(OmniL10n.loc("无内容"))
                        .font(OmniFont.secondary)
                        .foregroundStyle(.tertiary)
                } else {
                    ForEach(headers) { h in
                        HStack(alignment: .top, spacing: 8) {
                            Text(h.name)
                                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .frame(width: 150, alignment: .leading)
                            Text(h.value)
                                .font(.system(size: 12, design: .monospaced))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .padding(.vertical, 2)
                    }
                }
            }
        }
    }

    private func kvRow(_ key: String, _ val: String) -> some View {
        HStack(alignment: .top) {
            Text(key)
                .font(OmniFont.secondary)
                .foregroundStyle(.secondary)
                .frame(width: 100, alignment: .leading)
            Text(val)
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func methodColor(_ method: String) -> Color {
        switch method {
        case "GET": return .blue
        case "POST": return .green
        case "PUT", "PATCH": return .orange
        case "DELETE": return .red
        case "CONNECT": return .purple
        default: return .secondary
        }
    }

    private func statusColor(_ code: Int) -> Color {
        switch code {
        case 200..<300: return .green
        case 300..<400: return .blue
        case 400..<500: return .orange
        default: return .red
        }
    }
}

private struct ExchangeListRow: View {
    let exchange: CapturedExchange
    let isSelected: Bool
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 8) {
            Text(exchange.method)
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .foregroundStyle(exchange.isTunnel ? .purple : .blue)
                .frame(width: 60, alignment: .leading)

            if let code = exchange.statusCode {
                Text("\(code)")
                    .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                    .foregroundStyle((200...299).contains(code) ? .green : (code >= 400 ? .red : .orange))
                    .frame(width: 34, alignment: .leading)
            } else {
                Text("···")
                    .font(.system(size: 11.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .frame(width: 34, alignment: .leading)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(exchange.host)
                    .font(.system(size: 12.5, weight: .semibold))
                    .lineLimit(1)
                Text(exchange.isTunnel ? "HTTPS Tunnel (TLS)" : exchange.path)
                    .font(OmniFont.monoSmall)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 2) {
                Text("\(exchange.durationMs) ms")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                Text(SystemMetricsFormatter.formatBytes(UInt64(max(0, exchange.responseBytes))))
                    .font(OmniFont.caption)
                    .foregroundStyle(.tertiary)
                    .monospacedDigit()
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isSelected ? Color.accentColor.opacity(0.16) : (isHovered ? Color.primary.opacity(0.05) : Color.clear))
        )
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
    }
}
