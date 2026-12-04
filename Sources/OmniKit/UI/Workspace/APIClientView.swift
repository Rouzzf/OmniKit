import AppKit
import OmniKitCore
import SwiftUI

struct APIClientView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.omniOpenTool) private var omniOpenTool
    @Environment(\.omniAskAI) private var omniAskAI
    let appState: AppState

    private static let historyDefaultsKey = "omnikit.apiClient.history.v1"

    @State private var draft: HTTPRequestDraft
    @State private var response: HTTPClientResponse?
    @State private var isLoading = false
    @State private var activeRequestTask: Task<Void, Never>?
    @State private var lastConsumedInboxRev = 0
    @State private var requestTab = 0 // 0: Headers, 1: Body, 2: 生成代码
    @State private var responseTab = 0 // 0: 响应体, 1: 响应头
    @State private var codeLanguage: RequestCodeLanguage = .curl
    @State private var showCurlSheet = false
    @State private var curlImportText = ""
    @State private var history: [HTTPRequestDraft] = []

    init(appState: AppState, initialInput: String? = nil) {
        self.appState = appState
        var initial = HTTPRequestDraft(
            method: "POST",
            url: "https://httpbin.org/anything",
            headersText: "Accept: application/json\nContent-Type: application/json",
            body: "{\n  \"client\": \"OmniKit\",\n  \"scene\": \"api-debug\"\n}"
        )
        if let raw = initialInput?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty {
            if let parsed = HTTPClientEngine.parseCurlCommand(raw) {
                initial = parsed
            } else if raw.hasPrefix("http://") || raw.hasPrefix("https://") {
                initial = HTTPRequestDraft(method: "GET", url: raw)
            }
        }
        _draft = State(initialValue: initial)
    }

    var body: some View {
        VStack(spacing: 0) {
            // Top request bar
            VStack(spacing: 10) {
                HStack(spacing: 8) {
                    Picker("", selection: $draft.method) {
                        ForEach(["GET", "POST", "PUT", "PATCH", "DELETE", "HEAD"], id: \.self) { m in
                            Text(m).tag(m)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 96)

                    OmniTextField(placeholder: "https://api.example.com/v1/users", text: $draft.url)
                        .onSubmit { sendRequest() }

                    OmniActionButton(title: appState.t("导入 cURL", "Import cURL"), systemImage: "terminal", role: .secondary) {
                        curlImportText = NSPasteboard.general.string(forType: .string) ?? ""
                        showCurlSheet = true
                    }
                    .keyboardShortcut("k", modifiers: .command)

                    if isLoading {
                        OmniActionButton(title: OmniL10n.loc("取消"), systemImage: "stop.circle", role: .destructive) {
                            cancelActiveRequest()
                        }
                    }

                    OmniActionButton(
                        title: isLoading ? appState.t("发送中…", "Sending…") : appState.t("发送请求", "Send"),
                        systemImage: isLoading ? "hourglass" : "paperplane.fill",
                        role: .primary
                    ) {
                        sendRequest()
                    }
                    .disabled(isLoading || draft.url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .keyboardShortcut(.return, modifiers: .command)
                }

                if !history.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            Text(OmniL10n.loc("最近:"))
                                .font(OmniFont.caption)
                                .foregroundStyle(.tertiary)
                            ForEach(Array(history.enumerated()), id: \.offset) { _, item in
                                Button {
                                    draft = item
                                } label: {
                                    HStack(spacing: 4) {
                                        Text(item.method)
                                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                                            .foregroundStyle(methodColor(item.method))
                                        Text(item.url.replacingOccurrences(of: "https://", with: "").replacingOccurrences(of: "http://", with: ""))
                                            .font(.system(size: 11, design: .monospaced))
                                            .lineLimit(1)
                                            .frame(maxWidth: 180)
                                    }
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(Capsule().fill(OmniPalette.subtleSurface(colorScheme)))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .padding(14)
            .background(OmniPalette.subtleSurface(colorScheme))

            Divider().opacity(0.5)

            HSplitView {
                // Request Side
                VStack(spacing: 10) {
                    HStack(spacing: 8) {
                        OmniSegmentedControl(
                            options: [(0, "Headers"), (1, "Body"), (2, OmniL10n.loc("代码生成"))],
                            selection: $requestTab
                        )
                        Spacer()
                        if requestTab == 2 {
                            OmniSegmentedControl(
                                options: RequestCodeLanguage.allCases.map { ($0, $0.title) },
                                selection: $codeLanguage
                            )
                        }
                    }

                    switch requestTab {
                    case 0:
                        OmniCodeEditor(
                            title: OmniL10n.loc("Request Headers (每行 Key: Value)"),
                            text: $draft.headersText,
                            showPasteClear: false,
                            language: .http
                        )
                    case 1:
                        OmniCodeEditor(
                            title: "Request Body (JSON / Form / Text)",
                            text: $draft.body,
                            language: .json
                        )
                    default:
                        OmniCodeViewer(
                            title: OmniL10n.locf("导出 %@ 代码", "\(codeLanguage.title)"),
                            text: HTTPClientEngine.buildCodeSnippet(from: draft, language: codeLanguage),
                            language: .plain
                        )
                    }
                }
                .padding(14)
                .frame(minWidth: 260, maxWidth: .infinity, maxHeight: .infinity)

                // Response Side
                VStack(spacing: 10) {
                    HStack(spacing: 8) {
                        if let resp = response {
                            if let code = resp.statusCode {
                                OmniBadge(text: "\(code) \(resp.statusText)", color: statusColor(code), showDot: true)
                            } else {
                                OmniBadge(text: resp.statusText, color: .red, showDot: true)
                            }
                            OmniBadge(text: String(format: "%.0f ms", resp.durationMs), color: .cyan)
                            OmniBadge(text: SystemMetricsFormatter.formatBytes(UInt64(max(0, resp.responseSizeBytes))), color: .secondary)
                        } else {
                            Text(OmniL10n.loc("响应结果"))
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        if let resp = response {
                            Menu {
                                if resp.isJSON && !resp.body.isEmpty {
                                    Button(OmniL10n.loc("在 JSON 工具中格式化")) {
                                        omniOpenTool?(.devJSON, resp.body)
                                    }
                                    Button(OmniL10n.loc("在 JSONPath 查询结果中过滤")) {
                                        omniOpenTool?(.devJSONPath, resp.body)
                                    }
                                }
                                if let jwt = extractBearerJWT(from: draft.headersText) {
                                    Button(OmniL10n.loc("在 JWT 解析器中检查请求 Token")) {
                                        omniOpenTool?(.devJWT, jwt)
                                    }
                                }
                                if draft.url.lowercased().hasPrefix("https://") {
                                    Button(OmniL10n.loc("检查目标 HTTPS 证书")) {
                                        omniOpenTool?(.devCertInspector, draft.url)
                                    }
                                }
                            } label: {
                                Label(OmniL10n.loc("流转"), systemImage: "arrow.triangle.branch")
                                    .font(.system(size: 11.5, weight: .medium))
                                    .padding(.horizontal, 8)
                                    .frame(height: 24)
                                    .background(RoundedRectangle(cornerRadius: 6).fill(OmniPalette.subtleSurface(colorScheme)))
                            }
                            .menuStyle(.borderlessButton)
                            .fixedSize()

                            if appState.isAIReady {
                                OmniActionButton(title: OmniL10n.loc("AI 解读"), systemImage: "sparkles", role: .secondary, height: 24) {
                                    let status = resp.statusCode.map { "\($0) \(resp.statusText)" } ?? resp.statusText
                                    let respHeaders = resp.headers.prefix(15).map { "\($0.name): \($0.value)" }.joined(separator: "\n")
                                    let content = resp.errorMessage ?? String(resp.body.prefix(2400))
                                    let reqHeaders = draft.headersText.prefix(600)
                                    let reqBody = draft.body.isEmpty ? "" : "\nRequest Body:\n\(draft.body.prefix(600))"
                                    let prompt = "\(draft.method) \(draft.url)\nRequest Headers:\n\(reqHeaders)\(reqBody)\n\nStatus: \(status)\nResponse Headers:\n\(respHeaders)\n\nResponse Body:\n\(content)"
                                    let isErr = resp.errorMessage != nil || (resp.statusCode ?? 200) >= 400
                                    omniAskAI?(isErr ? .explainError : .ask, prompt)
                                }
                            }
                            OmniSegmentedControl(
                                options: [(0, OmniL10n.loc("响应体")), (1, OmniL10n.locf("响应头 (%@)", "\(resp.headers.count)"))],
                                selection: $responseTab
                            )
                        }
                    }

                    if let resp = response {
                        if let err = resp.errorMessage {
                            OmniCard(padding: 14) {
                                HStack(spacing: 10) {
                                    Image(systemName: "exclamationmark.triangle.fill")
                                        .foregroundStyle(.red)
                                    Text(err)
                                        .font(.system(size: 12.5))
                                        .textSelection(.enabled)
                                    Spacer()
                                }
                            }
                            Spacer()
                        } else if responseTab == 0 {
                            OmniCodeViewer(
                                title: resp.isJSON ? OmniL10n.loc("JSON 响应体 (已自动格式化)") : OmniL10n.loc("响应正文"),
                                text: resp.body,
                                language: resp.isJSON ? .json : .plain
                            )
                        } else {
                            ScrollView {
                                VStack(spacing: 6) {
                                    ForEach(resp.headers) { h in
                                        HStack(spacing: 8) {
                                            Text(h.name)
                                                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                                .foregroundStyle(.secondary)
                                                .frame(width: 170, alignment: .leading)
                                            Text(h.value)
                                                .font(.system(size: 12, design: .monospaced))
                                                .textSelection(.enabled)
                                            Spacer()
                                            CopyActionButton(title: OmniL10n.loc("复制"), valueToCopy: "\(h.name): \(h.value)", compact: true)
                                        }
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .background(RoundedRectangle(cornerRadius: 6).fill(OmniPalette.subtleSurface(colorScheme)))
                                    }
                                }
                            }
                        }
                    } else {
                        OmniEmptyState(
                            icon: "paperplane.circle",
                            title: OmniL10n.loc("就绪，等待发送请求"),
                            subtitle: OmniL10n.loc("支持导入 cURL、编辑参数重放、自动格式化 JSON 响应并生成 Swift / Python / JS / Go 代码")
                        )
                    }
                }
                .padding(14)
                .frame(minWidth: 260, maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onAppear {
            loadPersistedHistory()
            consumeInbox()
        }
        .onChange(of: appState.toolInboxRevision(for: .apiClient)) { _, _ in
            consumeInbox()
        }
        .onDisappear {
            cancelActiveRequest()
        }
        .sheet(isPresented: $showCurlSheet) {
            VStack(alignment: .leading, spacing: 12) {
                Text(OmniL10n.loc("粘贴 cURL 命令导入请求"))
                    .font(.system(size: 15, weight: .semibold))
                OmniCodeEditor(
                    title: OmniL10n.loc("支持 Chrome / Charles / 终端复制的多行 curl"),
                    text: $curlImportText,
                    language: .plain,
                    placeholder: "curl -X POST 'https://api.example.com' -H 'Content-Type: application/json' -d '{\"a\":1}'"
                )
                .frame(height: 180)
                HStack {
                    Spacer()
                    OmniActionButton(title: OmniL10n.loc("取消"), role: .secondary) { showCurlSheet = false }
                    OmniActionButton(title: OmniL10n.loc("解析并填入"), role: .primary) {
                        if let parsed = HTTPClientEngine.parseCurlCommand(curlImportText) {
                            draft = parsed
                            showCurlSheet = false
                        } else {
                            ToastHUDController.shared.show(message: OmniL10n.loc("未能识别有效的 cURL URL"), symbol: "exclamationmark.triangle", accent: .orange)
                        }
                    }
                }
            }
            .padding(18)
            .frame(width: 560)
        }
    }

    private func sendRequest() {
        cancelActiveRequest()
        let currentDraft = draft
        history.removeAll { $0 == currentDraft }
        history.insert(currentDraft, at: 0)
        if history.count > 25 { history = Array(history.prefix(25)) }
        persistHistory()

        isLoading = true
        activeRequestTask = Task {
            let result = await HTTPClientEngine.execute(currentDraft)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                self.response = result
                self.isLoading = false
                self.activeRequestTask = nil
            }
        }
    }

    private func cancelActiveRequest() {
        activeRequestTask?.cancel()
        activeRequestTask = nil
        isLoading = false
    }

    private func consumeInbox() {
        let rev = appState.toolInboxRevision(for: .apiClient)
        guard rev != lastConsumedInboxRev else { return }
        lastConsumedInboxRev = rev
        guard let raw = appState.latestToolInput(for: .apiClient)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
            !raw.isEmpty else { return }
        if let parsed = HTTPClientEngine.parseCurlCommand(raw) {
            draft = parsed
        } else if raw.hasPrefix("http://") || raw.hasPrefix("https://") {
            draft = HTTPRequestDraft(method: "GET", url: raw)
        }
    }

    private func loadPersistedHistory() {
        guard history.isEmpty,
              let data = UserDefaults.standard.data(forKey: Self.historyDefaultsKey),
              let saved = try? JSONDecoder().decode([HTTPRequestDraft].self, from: data) else {
            return
        }
        history = saved
    }

    private func persistHistory() {
        if let data = try? JSONEncoder().encode(history) {
            UserDefaults.standard.set(data, forKey: Self.historyDefaultsKey)
        }
    }

    private func extractBearerJWT(from headersText: String) -> String? {
        for line in headersText.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.lowercased().hasPrefix("authorization:"),
               let range = trimmed.range(of: "Bearer ", options: [.caseInsensitive]) {
                let candidate = String(trimmed[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
                if candidate.split(separator: ".").count == 3 {
                    return candidate
                }
            }
        }
        return nil
    }

    private func methodColor(_ m: String) -> Color {
        switch m.uppercased() {
        case "GET": return .blue
        case "POST": return .green
        case "PUT", "PATCH": return .orange
        case "DELETE": return .red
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
