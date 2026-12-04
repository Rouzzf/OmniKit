import AppKit
import OmniKitCore
import SwiftUI

struct TunnelManagerView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.omniOpenTool) private var omniOpenTool
    @Environment(\.omniAskAI) private var omniAskAI
    let appState: AppState

    @State private var selectedProfileID: UUID?
    @State private var query = ""
    @State private var draft = TunnelProfile(name: OmniL10n.loc("新建穿透"))
    @State private var isSyncedID: UUID?
    @State private var isSyncingDraft = false
    @State private var sshPortText = "22"
    @State private var localPortText = "3000"
    @State private var remotePortText = "8080"
    @State private var pendingDeleteProfile: TunnelProfile?
    @State private var hasCloudflared = true
    @State private var lastConsumedInboxRev = 0

    private var service: TunnelManagerService {
        appState.tunnelService
    }

    private var filteredProfiles: [TunnelProfile] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return service.profiles }
        return service.profiles.filter {
            $0.name.lowercased().contains(q)
                || $0.sshHost.lowercased().contains(q)
                || String($0.localPort).contains(q)
                || String($0.remotePort).contains(q)
        }
    }

    private var activeProfile: TunnelProfile? {
        filteredProfiles.first(where: { $0.id == selectedProfileID }) ?? filteredProfiles.first
    }

    var body: some View {
        VStack(spacing: 0) {
            // Top Action Bar
            HStack(spacing: 10) {
                OmniBadge(
                    text: service.activeTunnelCount > 0
                        ? OmniL10n.locf("%@ 条隧道运行中", "\(service.activeTunnelCount)")
                        : appState.t("全部未连接", "All Disconnected"),
                    color: service.activeTunnelCount > 0 ? .green : .secondary,
                    showDot: service.activeTunnelCount > 0
                )

                Spacer()

                OmniActionButton(title: appState.t("从 ~/.ssh/config 导入", "Import ~/.ssh/config"), systemImage: "square.and.arrow.down", role: .secondary) {
                    let count = service.importFromSSHConfig()
                    ToastHUDController.shared.show(
                        message: count > 0
                            ? OmniL10n.locf("已导入 %@ 个 SSH 主机配置", "\(count)")
                            : appState.t("未发现新的 ~/.ssh/config 主机", "No new hosts in ~/.ssh/config"),
                        symbol: "terminal",
                        accent: count > 0 ? .green : .secondary
                    )
                }

                OmniActionButton(title: appState.t("新建隧道", "New Tunnel"), systemImage: "plus", role: .primary) {
                    let newProfile = TunnelProfile(
                        name: OmniL10n.locf("新穿透方案 %@", "\(service.profiles.count + 1)"),
                        mode: .remoteForward,
                        localPort: appState.listeningPorts.first?.port ?? 3000,
                        remotePort: 8080
                    )
                    service.addProfile(newProfile)
                    selectProfile(newProfile)
                }

                if service.activeTunnelCount > 0 {
                    OmniActionButton(title: appState.t("全部停止", "Stop All"), systemImage: "stop.fill", role: .destructive) {
                        service.stopAll()
                    }
                }
            }
            .padding(16)

            Divider().opacity(0.5)

            HStack(spacing: 0) {
                // Left Sidebar
                VStack(spacing: 8) {
                    OmniSearchField(placeholder: appState.t("搜索隧道名、主机或端口…", "Search tunnels, hosts, or ports…"), text: $query)
                        .padding(.horizontal, 12)
                        .padding(.top, 12)

                    ScrollView {
                        LazyVStack(spacing: 4) {
                            ForEach(filteredProfiles) { profile in
                                TunnelSidebarRow(
                                    profile: profile,
                                    status: service.status(for: profile.id),
                                    isSelected: activeProfile?.id == profile.id
                                ) {
                                    selectProfile(profile)
                                }
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.bottom, 12)
                    }
                }
                .frame(width: 280)

                Divider().opacity(0.5)

                // Right Config & Live Inspector
                if let profile = activeProfile {
                    let status = service.status(for: profile.id)
                    let running = service.isRunning(profile.id)
                    let livePublicURL = service.cloudflareURLByID[profile.id] ?? draft.publicAccessURL

                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            // Hero Control Card
                            OmniCard(padding: 16, highlightBorder: running ? Color.green.opacity(0.45) : nil) {
                                VStack(alignment: .leading, spacing: 12) {
                                    HStack(spacing: 12) {
                                        ZStack {
                                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                                .fill((running ? Color.green : Color(hex: "#38BDF8")).opacity(0.16))
                                                .frame(width: 40, height: 40)
                                            Image(systemName: draft.mode.sfSymbol)
                                                .font(.system(size: 17, weight: .semibold))
                                                .foregroundStyle(running ? .green : Color(hex: "#38BDF8"))
                                        }

                                        VStack(alignment: .leading, spacing: 2.5) {
                                            HStack(spacing: 8) {
                                                Text(draft.name)
                                                    .font(.system(size: 16, weight: .bold))
                                                OmniBadge(text: draft.mode.shortBadge, color: .cyan)
                                                OmniBadge(
                                                    text: status.label,
                                                    color: statusBadgeColor(for: status),
                                                    showDot: running || statusBadgeColor(for: status) == .orange
                                                )
                                            }
                                            Text(draft.mode.description)
                                                .font(.system(size: 11.5))
                                                .foregroundStyle(.secondary)
                                                .lineLimit(2)
                                        }

                                        Spacer()

                                        OmniActionButton(
                                            title: running ? OmniL10n.loc("断开隧道") : OmniL10n.loc("启动穿透"),
                                            systemImage: running ? "stop.fill" : "play.fill",
                                            role: .primary,
                                            tint: running ? .red : .green
                                        ) {
                                            commitDraft()
                                            service.toggle(id: profile.id)
                                        }
                                    }

                                    if let livePublicURL {
                                        Divider().opacity(0.45)
                                        HStack(spacing: 10) {
                                            Text(OmniL10n.loc("公网/访问入口"))
                                                .font(OmniFont.secondaryMedium)
                                                .foregroundStyle(.secondary)
                                            Text(livePublicURL)
                                                .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                                                .foregroundStyle(.green)
                                                .textSelection(.enabled)
                                            Spacer()
                                            CopyActionButton(title: OmniL10n.loc("复制链接"), valueToCopy: livePublicURL, toastMessage: OmniL10n.locf("已复制 %@", "\(livePublicURL)"))
                                            OmniActionButton(title: OmniL10n.loc("二维码"), systemImage: "qrcode", role: .secondary, height: 26) {
                                                omniOpenTool?(.devQRCode, livePublicURL)
                                            }
                                            if livePublicURL.hasPrefix("http"), let url = URL(string: livePublicURL) {
                                                OmniActionButton(title: OmniL10n.loc("API 测试"), systemImage: "paperplane", role: .secondary, height: 26) {
                                                    omniOpenTool?(.apiClient, livePublicURL)
                                                }
                                                OmniActionButton(title: OmniL10n.loc("打开"), systemImage: "safari", role: .secondary, height: 26) {
                                                    NSWorkspace.shared.open(url)
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // Tunnel Mode & Ports Editor Card
                            OmniCard(padding: 16) {
                                VStack(alignment: .leading, spacing: 14) {
                                    HStack {
                                        Text(OmniL10n.loc("隧道配置"))
                                            .font(OmniFont.cardTitle)
                                        Spacer()
                                        OmniActionButton(title: OmniL10n.loc("删除此配置"), systemImage: "trash", role: .destructive, height: 26) {
                                            pendingDeleteProfile = profile
                                        }
                                    }

                                    OmniSegmentedControl(
                                        options: TunnelMode.allCases.map { ($0, $0.title) },
                                        selection: $draft.mode
                                    )
                                    .onChange(of: draft.mode) { _, _ in commitDraft() }

                                    HStack(spacing: 12) {
                                        labeledField(OmniL10n.loc("配置名称")) {
                                            OmniTextField(placeholder: OmniL10n.loc("例如：微信回调本地穿透"), text: $draft.name, monospaced: false)
                                                .onChange(of: draft.name) { _, _ in commitDraft() }
                                        }

                                        if draft.mode != .cloudflareQuick {
                                            labeledField(OmniL10n.loc("自动重连")) {
                                                OmniPillToggle(title: draft.autoReconnect ? OmniL10n.loc("断线 3s 自动重连") : OmniL10n.loc("关闭自动重连"), isOn: $draft.autoReconnect, systemImage: "arrow.triangle.2.circlepath")
                                                    .onChange(of: draft.autoReconnect) { _, _ in commitDraft() }
                                            }
                                        }
                                    }

                                    if draft.mode != .cloudflareQuick {
                                        HStack(spacing: 12) {
                                            labeledField(OmniL10n.loc("公网 SSH 主机 / 别名")) {
                                                OmniTextField(placeholder: OmniL10n.loc("例如：47.98.x.x 或 ssh config 别名"), text: $draft.sshHost)
                                                    .onChange(of: draft.sshHost) { _, _ in commitDraft() }
                                            }
                                            labeledField(OmniL10n.loc("SSH 端口"), width: 92) {
                                                OmniTextField(
                                                    placeholder: "22",
                                                    text: Binding(
                                                        get: { sshPortText },
                                                        set: { newVal in
                                                            sshPortText = newVal
                                                            if let v = Int(newVal.trimmingCharacters(in: .whitespaces)), (1...65535).contains(v) {
                                                                draft.sshPort = v
                                                                commitDraft()
                                                            }
                                                        }
                                                    )
                                                )
                                            }
                                            labeledField(OmniL10n.loc("SSH 用户"), width: 120) {
                                                OmniTextField(placeholder: "root", text: $draft.sshUser)
                                                    .onChange(of: draft.sshUser) { _, _ in commitDraft() }
                                            }
                                        }

                                        HStack(spacing: 12) {
                                            labeledField(OmniL10n.loc("私钥路径（可选，推荐免密公钥登录）")) {
                                                HStack(spacing: 8) {
                                                    OmniTextField(placeholder: OmniL10n.loc("~/.ssh/id_ed25519（留空默认读取 ssh-agent / ~/.ssh/config）"), text: $draft.identityFile)
                                                        .onChange(of: draft.identityFile) { _, _ in commitDraft() }
                                                    OmniActionButton(title: OmniL10n.loc("选择密钥"), systemImage: "key", role: .secondary) {
                                                        pickIdentityFile()
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    Divider().opacity(0.45)

                                    HStack(spacing: 12) {
                                        labeledField(OmniL10n.loc("本地目标地址"), width: 150) {
                                            OmniTextField(placeholder: "127.0.0.1", text: $draft.localHost)
                                                .onChange(of: draft.localHost) { _, _ in commitDraft() }
                                        }
                                        labeledField(OmniL10n.loc("本地服务端口"), width: 110) {
                                            OmniTextField(
                                                placeholder: "3000",
                                                text: Binding(
                                                    get: { localPortText },
                                                    set: { newVal in
                                                        localPortText = newVal
                                                        if let v = Int(newVal.trimmingCharacters(in: .whitespaces)), (1...65535).contains(v) {
                                                            draft.localPort = v
                                                            commitDraft()
                                                        }
                                                    }
                                                )
                                            )
                                        }

                                        if draft.mode == .remoteForward || draft.mode == .localForward {
                                            labeledField(draft.mode == .remoteForward ? OmniL10n.loc("公网绑定地址") : OmniL10n.loc("远端内网目标"), width: 140) {
                                                OmniTextField(placeholder: "0.0.0.0", text: $draft.remoteBindAddress)
                                                    .onChange(of: draft.remoteBindAddress) { _, _ in commitDraft() }
                                            }
                                            labeledField(draft.mode == .remoteForward ? OmniL10n.loc("公网暴露端口") : OmniL10n.loc("远端目标端口"), width: 110) {
                                                OmniTextField(
                                                    placeholder: "8080",
                                                    text: Binding(
                                                        get: { remotePortText },
                                                        set: { newVal in
                                                            remotePortText = newVal
                                                            if let v = Int(newVal.trimmingCharacters(in: .whitespaces)), (1...65535).contains(v) {
                                                                draft.remotePort = v
                                                                commitDraft()
                                                            }
                                                        }
                                                    )
                                                )
                                            }
                                        }
                                        Spacer()
                                    }

                                    // Active Local Ports Quick-Pick Bar
                                    if !appState.listeningPorts.isEmpty {
                                        VStack(alignment: .leading, spacing: 6) {
                                            Text(OmniL10n.loc("一键填入本机正在监听的开发端口："))
                                                .font(.system(size: 11, weight: .medium))
                                                .foregroundStyle(.secondary)
                                            ScrollView(.horizontal, showsIndicators: false) {
                                                HStack(spacing: 6) {
                                                    ForEach(appState.listeningPorts.filter { $0.protocolName == "TCP" }.prefix(12)) { entry in
                                                        let selected = draft.localPort == entry.port
                                                        Button {
                                                            draft.localPort = entry.port
                                                            localPortText = "\(entry.port)"
                                                            commitDraft()
                                                        } label: {
                                                            Text(":\(entry.port) \(entry.processName)")
                                                                .font(.system(size: 11, weight: selected ? .semibold : .medium, design: .monospaced))
                                                                .padding(.horizontal, 8)
                                                                .frame(height: 24)
                                                                .background(Capsule().fill(selected ? Color.accentColor : OmniPalette.subtleSurface(colorScheme)))
                                                                .foregroundStyle(selected ? .white : .primary)
                                                        }
                                                        .buttonStyle(.plain)
                                                    }
                                                }
                                            }
                                        }
                                    }

                                    if draft.mode == .remoteForward {
                                        HStack(spacing: 8) {
                                            Image(systemName: "info.circle.fill")
                                                .foregroundStyle(.blue)
                                            Text(OmniL10n.locf("公网服务器提示：若需从外网直接访问公网 IP:%@，请确保服务端 `/etc/ssh/sshd_config` 已启用 `GatewayPorts yes` 并开放安全组端口。", "\(draft.remotePort)"))
                                                .font(.system(size: 11))
                                                .foregroundStyle(.secondary)
                                        }
                                        .padding(10)
                                        .background(RoundedRectangle(cornerRadius: 8).fill(Color.blue.opacity(0.08)))
                                    } else if draft.mode == .cloudflareQuick && !hasCloudflared {
                                        HStack(spacing: 8) {
                                            Image(systemName: "exclamationmark.triangle.fill")
                                                .foregroundStyle(.orange)
                                            Text(OmniL10n.loc("本机尚未安装 `cloudflared`，可复制右侧命令安装后免服务器一键获取 HTTPS 公网域名："))
                                                .font(.system(size: 11))
                                                .foregroundStyle(.secondary)
                                            Spacer()
                                            CopyActionButton(title: OmniL10n.loc("复制 brew 安装命令"), valueToCopy: "brew install cloudflared", toastMessage: OmniL10n.loc("已复制安装命令"), compact: false)
                                        }
                                        .padding(10)
                                        .background(RoundedRectangle(cornerRadius: 8).fill(Color.orange.opacity(0.08)))
                                    }
                                }
                            }

                            // Equivalent CLI Preview + Live Output Logs
                            OmniCodeViewer(
                                title: OmniL10n.loc("等效 CLI 命令（可直接复制到终端运行）"),
                                text: draft.commandPreview,
                                language: .plain,
                                showLineNumbers: false
                            )
                            .frame(height: 82)

                            OmniCodeViewer(
                                title: OmniL10n.loc("实时隧道日志"),
                                text: service.logsByID[profile.id]?.isEmpty == false
                                    ? service.logsByID[profile.id]!
                                    : OmniL10n.loc("点击右上角「启动穿透」开始建立连接…"),
                                language: .plain
                            )
                            .frame(minHeight: 160)

                            if appState.isAIReady,
                               let rawLogs = service.logsByID[profile.id],
                               !rawLogs.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                HStack {
                                    Spacer()
                                    OmniActionButton(title: OmniL10n.loc("AI 诊断隧道日志"), systemImage: "sparkles", role: .secondary, height: 26) {
                                        omniAskAI?(
                                            .explainError,
                                            OmniL10n.locf("请分析以下内网穿透隧道配置与运行日志，排查无法连通、端口转发失败或认证问题：\n命令：%@\n日志：\n%@", draft.commandPreview, String(rawLogs.suffix(2400)))
                                        )
                                    }
                                }
                            }
                        }
                        .padding(16)
                    }
                    .onAppear { syncDraft(to: profile) }
                    .onChange(of: profile.id) { _, _ in syncDraft(to: profile) }
                } else {
                    OmniEmptyState(
                        icon: "point.3.filled.connected.trianglepath.dotted",
                        title: OmniL10n.loc("尚未配置穿透隧道"),
                        subtitle: OmniL10n.loc("点击右上角「新建隧道」或「从 ~/.ssh/config 导入」立即开始"),
                        actionTitle: OmniL10n.loc("新建隧道")
                    ) {
                        let item = TunnelProfile(name: OmniL10n.loc("我的穿透配置"))
                        service.addProfile(item)
                        selectProfile(item)
                    }
                }
            }
        }
        .task {
            if let first = service.profiles.first, selectedProfileID == nil {
                selectProfile(first)
            }
            consumeInbox()
            hasCloudflared = await Task.detached(priority: .userInitiated) {
                TunnelEngine.detectCloudflaredPath() != nil
            }.value
            await appState.refreshPorts()
        }
        .onChange(of: appState.toolInboxRevision(for: .tunnelManager)) { _, _ in
            consumeInbox()
        }
        .alert(OmniL10n.loc("确认删除隧道配置？"), isPresented: Binding(
            get: { pendingDeleteProfile != nil },
            set: { if !$0 { pendingDeleteProfile = nil } }
        ), presenting: pendingDeleteProfile) { target in
            Button(OmniL10n.loc("取消"), role: .cancel) { pendingDeleteProfile = nil }
            Button(OmniL10n.loc("删除"), role: .destructive) {
                service.deleteProfile(id: target.id)
                pendingDeleteProfile = nil
                if let first = service.profiles.first {
                    selectProfile(first)
                } else {
                    selectedProfileID = nil
                    isSyncedID = nil
                }
            }
        } message: { target in
            Text(OmniL10n.locf("将停止并移除内网穿透方案「%@」。", "\(target.name)"))
        }
    }

    private func statusBadgeColor(for status: TunnelRuntimeStatus) -> Color {
        switch status {
        case .stopped: return .secondary
        case .connecting: return .orange
        case .running: return .green
        case .error: return .red
        }
    }

    private func selectProfile(_ profile: TunnelProfile) {
        selectedProfileID = profile.id
        syncDraft(to: profile)
    }

    private func syncDraft(to profile: TunnelProfile) {
        if isSyncedID != profile.id {
            isSyncingDraft = true
            draft = profile
            sshPortText = "\(profile.sshPort)"
            localPortText = "\(profile.localPort)"
            remotePortText = "\(profile.remotePort)"
            isSyncedID = profile.id
            isSyncingDraft = false
        }
    }

    private func commitDraft() {
        guard !isSyncingDraft else { return }
        guard let existing = service.profiles.first(where: { $0.id == draft.id }), existing != draft else {
            return
        }
        service.updateProfile(draft)
    }

    private func consumeInbox() {
        let rev = appState.toolInboxRevision(for: .tunnelManager)
        guard rev != lastConsumedInboxRev else { return }
        lastConsumedInboxRev = rev
        guard let raw = appState.latestToolInput(for: .tunnelManager)?.trimmingCharacters(in: .whitespacesAndNewlines),
              let portVal = Int(raw),
              (1...65535).contains(portVal) else { return }
        if activeProfile == nil {
            let created = TunnelProfile(
                name: OmniL10n.locf("穿透 :%@", "\(portVal)"),
                mode: .remoteForward,
                localPort: portVal,
                remotePort: portVal
            )
            service.addProfile(created)
            selectProfile(created)
        } else {
            draft.localPort = portVal
            localPortText = "\(portVal)"
            commitDraft()
        }
    }

    private func pickIdentityFile() {
        let panel = NSOpenPanel()
        panel.directoryURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".ssh")
        panel.showsHiddenFiles = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            draft.identityFile = url.path
            commitDraft()
        }
    }

    private func labeledField<Content: View>(_ label: String, width: CGFloat? = nil, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(.secondary)
            content()
        }
        .frame(width: width, alignment: .leading)
    }
}

private struct TunnelSidebarRow: View {
    let profile: TunnelProfile
    let status: TunnelRuntimeStatus
    let isSelected: Bool
    let onTap: () -> Void
    @State private var isHovered = false

    private var statusColor: Color {
        switch status {
        case .stopped: return .secondary
        case .connecting: return .orange
        case .running: return .green
        case .error: return .red
        }
    }

    var body: some View {
        HStack(spacing: 10) {
            Circle()
                .fill(statusColor)
                .frame(width: 8, height: 8)

            VStack(alignment: .leading, spacing: 2) {
                Text(profile.name)
                    .font(.system(size: 12.5, weight: isSelected ? .semibold : .regular))
                    .lineLimit(1)
                let portInfo = profile.mode == .cloudflareQuick
                    ? "127.0.0.1:\(profile.localPort) → HTTPS"
                    : (profile.mode == .dynamicSocks ? "SOCKS5 :\(profile.localPort)" : ":\(profile.localPort) ↔ :\(profile.remotePort)")
                Text("\(profile.mode.shortBadge) · \(portInfo)")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                .fill(isSelected ? Color.accentColor.opacity(0.16) : (isHovered ? Color.primary.opacity(0.05) : Color.clear))
        )
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
        .onHover { isHovered = $0 }
    }
}
