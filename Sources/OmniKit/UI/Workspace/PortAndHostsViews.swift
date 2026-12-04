import OmniKitCore
import SwiftUI

struct PortManagerView: View {
    @Environment(\.omniOpenTool) private var omniOpenTool
    let appState: AppState
    @State private var query = ""
    @State private var protocolFilter: ProtocolFilter = .all
    @State private var sortMode: PortSortMode = .port
    @State private var sortAscending = true
    @State private var inspectedPID: Int32?
    @State private var pendingKill: (entry: PortEntry, force: Bool)?
    @State private var lastConsumedInboxRev = 0

    enum ProtocolFilter: String, CaseIterable, Identifiable {
        case all = "全部"
        case tcp = "TCP"
        case udp = "UDP"
        var id: String { rawValue }
        var localizedTitle: String { self == .all ? OmniL10n.loc(rawValue) : rawValue }
    }

    enum PortSortMode: String, CaseIterable, Identifiable {
        case port = "端口"
        case process = "进程名"
        case pid = "PID"
        case cpu = "CPU"
        case memory = "内存"

        var id: String { rawValue }
        var localizedTitle: String { OmniL10n.loc(rawValue) }
        var defaultAscending: Bool {
            switch self {
            case .port, .process, .pid: return true
            case .cpu, .memory: return false
            }
        }
    }

    private struct InspectedPIDWrapper: Identifiable {
        let id: Int32
    }

    private var inspectedBinding: Binding<InspectedPIDWrapper?> {
        Binding(
            get: { inspectedPID.map { InspectedPIDWrapper(id: $0) } },
            set: { inspectedPID = $0?.id }
        )
    }

    private func consumeSharedInspectedPID() {
        if let pid = appState.inspectedProcessPID {
            inspectedPID = pid
            appState.inspectedProcessPID = nil
        }
    }

    private func sortedFilteredPorts(resourceByPID: [Int32: ProcessResourceSample]) -> [PortEntry] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = appState.listeningPorts.filter { entry in
            switch protocolFilter {
            case .all: break
            case .tcp: if entry.protocolName != "TCP" { return false }
            case .udp: if entry.protocolName != "UDP" { return false }
            }
            guard !q.isEmpty else { return true }
            return String(entry.port).contains(q)
                || entry.processName.lowercased().contains(q)
                || String(entry.pid).contains(q)
                || entry.address.lowercased().contains(q)
                || entry.protocolName.lowercased().contains(q)
        }
        let asc = sortAscending
        return filtered.sorted { a, b in
            switch sortMode {
            case .port:
                if a.port != b.port { return asc ? a.port < b.port : a.port > b.port }
            case .process:
                let cmp = a.processName.localizedCaseInsensitiveCompare(b.processName)
                if cmp != .orderedSame { return asc ? cmp == .orderedAscending : cmp == .orderedDescending }
            case .pid:
                if a.pid != b.pid { return asc ? a.pid < b.pid : a.pid > b.pid }
            case .cpu:
                let ac = resourceByPID[a.pid]?.cpuPercent ?? 0
                let bc = resourceByPID[b.pid]?.cpuPercent ?? 0
                if ac != bc { return asc ? ac < bc : ac > bc }
            case .memory:
                let am = resourceByPID[a.pid]?.memoryBytes ?? 0
                let bm = resourceByPID[b.pid]?.memoryBytes ?? 0
                if am != bm { return asc ? am < bm : am > bm }
            }
            if a.port != b.port { return a.port < b.port }
            return a.pid < b.pid
        }
    }

    var body: some View {
        let resourceByPID = Dictionary(appState.processCatalog.map { ($0.pid, $0) }, uniquingKeysWith: { first, _ in first })
        let filteredPorts = sortedFilteredPorts(resourceByPID: resourceByPID)

        VStack(spacing: 0) {
            HStack(spacing: 10) {
                OmniSearchField(placeholder: appState.t("按端口号 (如 3000)、进程名 (node/python) 或 PID 过滤…", "Filter by port (3000), process, or PID…"), text: $query)

                OmniSegmentedControl(
                    options: ProtocolFilter.allCases.map { ($0, $0.localizedTitle) },
                    selection: $protocolFilter
                )

                Menu {
                    ForEach(PortSortMode.allCases) { mode in
                        Button {
                            if sortMode == mode {
                                sortAscending.toggle()
                            } else {
                                sortMode = mode
                                sortAscending = mode.defaultAscending
                            }
                        } label: {
                            HStack {
                                Text(mode.localizedTitle)
                                if sortMode == mode {
                                    Image(systemName: sortAscending ? "chevron.up" : "chevron.down")
                                }
                            }
                        }
                    }
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.up.arrow.down")
                            .font(.system(size: 10.5))
                        Text(OmniL10n.locf("按 %@ 排序", sortMode.localizedTitle))
                        Image(systemName: sortAscending ? "chevron.up" : "chevron.down")
                            .font(.system(size: 8.5, weight: .bold))
                    }
                    .font(.system(size: 11.5, weight: .medium))
                    .padding(.horizontal, 9)
                    .frame(height: 28)
                    .background(RoundedRectangle(cornerRadius: 7).fill(Color.primary.opacity(0.06)))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()

                OmniBadge(text: OmniL10n.locf("%@ 个监听端口", "\(filteredPorts.count)"), color: .cyan)
                OmniActionButton(title: appState.isScanningPorts ? appState.t("扫描中…", "Scanning…") : appState.t("刷新", "Refresh"), systemImage: "arrow.clockwise", role: .secondary) {
                    appState.refreshProcessTopLists()
                    Task { await appState.refreshPorts() }
                }
                .disabled(appState.isScanningPorts)
                .keyboardShortcut("r", modifiers: .command)
            }
            .padding(16)

            Divider().opacity(0.5)

            if filteredPorts.isEmpty {
                OmniEmptyState(
                    icon: "network.slash",
                    title: appState.t("没有匹配的监听端口", "No Listening Ports Match"),
                    subtitle: appState.t("启动本地开发服务器后点击右上角「刷新扫描」即可发现占用进程", "Start a local server and click Refresh to inspect bound processes"),
                    actionTitle: appState.t("刷新扫描", "Refresh")
                ) {
                    Task { await appState.refreshPorts() }
                }
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(filteredPorts) { entry in
                            PortEntryRow(
                                entry: entry,
                                resource: resourceByPID[entry.pid],
                                onInspect: {
                                    inspectedPID = entry.pid
                                    Task { await appState.trafficService.refreshProcessesAndConnections() }
                                },
                                onCreateTunnel: entry.protocolName == "TCP" ? {
                                    omniOpenTool?(.tunnelManager, "\(entry.port)")
                                } : nil,
                                onOpenAPIClient: entry.protocolName == "TCP" ? {
                                    omniOpenTool?(.apiClient, entry.localURLString)
                                } : nil,
                                onKill: { force in
                                    pendingKill = (entry, force)
                                }
                            )
                        }
                    }
                    .padding(16)
                }
            }
        }
        .onAppear {
            consumeSharedInspectedPID()
            consumeInbox()
        }
        .onChange(of: appState.toolInboxRevision(for: .portManager)) { _, _ in
            consumeInbox()
        }
        .onChange(of: appState.inspectedProcessPID) { _, _ in
            consumeSharedInspectedPID()
        }
        .task {
            appState.refreshProcessTopLists()
            await appState.refreshPorts()
        }
        .sheet(item: inspectedBinding) { wrapper in
            ProcessDetailInspectorSheet(appState: appState, pid: wrapper.id) {
                inspectedPID = nil
            }
        }
        .alert(
            pendingKill?.force == true ? OmniL10n.loc("确认强杀端口进程？") : OmniL10n.loc("确认结束端口进程？"),
            isPresented: Binding(
                get: { pendingKill != nil },
                set: { if !$0 { pendingKill = nil } }
            )
        ) {
            Button(OmniL10n.loc("取消"), role: .cancel) { pendingKill = nil }
            Button(pendingKill?.force == true ? OmniL10n.loc("强杀进程") : OmniL10n.loc("结束进程"), role: .destructive) {
                if let target = pendingKill {
                    pendingKill = nil
                    Task { await appState.killPortProcess(target.entry, force: target.force) }
                }
            }
        } message: {
            if let target = pendingKill {
                Text(
                    target.force
                        ? OmniL10n.locf("将强制终止监听 :%@ 的进程「%@」(PID %@)。", "\(target.entry.port)", "\(target.entry.processName)", "\(target.entry.pid)")
                        : OmniL10n.locf("将终止监听 :%@ 的进程「%@」(PID %@)。", "\(target.entry.port)", "\(target.entry.processName)", "\(target.entry.pid)")
                )
            }
        }
    }
    private func consumeInbox() {
        let rev = appState.toolInboxRevision(for: .portManager)
        guard rev != lastConsumedInboxRev else { return }
        lastConsumedInboxRev = rev
        if let incoming = appState.latestToolInput(for: .portManager),
           !incoming.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            query = incoming.trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }
}

private struct PortEntryRow: View {
    let entry: PortEntry
    let resource: ProcessResourceSample?
    let onInspect: () -> Void
    var onCreateTunnel: (() -> Void)? = nil
    var onOpenAPIClient: (() -> Void)? = nil
    let onKill: (Bool) -> Void
    @State private var isHovered = false

    var body: some View {
        OmniCard(padding: 12, cornerRadius: 11, highlightBorder: isHovered ? Color.cyan.opacity(0.45) : nil) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(":\(entry.port)")
                        .font(.system(size: 15, weight: .bold, design: .monospaced))
                        .foregroundStyle(.cyan)
                    HStack(spacing: 4) {
                        OmniBadge(text: entry.protocolName, color: entry.protocolName == "TCP" ? .blue : .orange)
                        OmniBadge(text: entry.ipVersion, color: .secondary)
                    }
                }
                .frame(width: 96, alignment: .leading)

                ProcessIconView(pid: entry.pid, size: 24)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(entry.processName)
                            .font(.system(size: 13.5, weight: .semibold))
                        if let resource {
                            OmniBadge(
                                text: String(format: "CPU %.1f%% · %@", resource.cpuPercent, SystemMetricsFormatter.formatBytes(resource.memoryBytes)),
                                color: .purple
                            )
                        }
                    }
                    Text(OmniL10n.locf("PID %@ · 用户 %@ · %@", "\(entry.pid)", "\(entry.user)", "\(entry.address)"))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                OmniActionButton(title: OmniL10n.loc("进程详情"), systemImage: "info.circle", role: .secondary, height: 26, action: onInspect)

                if let onCreateTunnel {
                    OmniActionButton(title: OmniL10n.loc("穿透"), systemImage: "point.3.filled.connected.trianglepath.dotted", role: .secondary, height: 26, action: onCreateTunnel)
                }

                if let onOpenAPIClient {
                    OmniActionButton(title: "API", systemImage: "paperplane", role: .secondary, height: 26, action: onOpenAPIClient)
                }

                if entry.protocolName == "TCP" {
                    OmniActionButton(title: OmniL10n.loc("打开"), systemImage: "safari", role: .secondary, height: 26) {
                        if let url = URL(string: entry.localURLString) {
                            NSWorkspace.shared.open(url)
                        }
                    }

                    CopyActionButton(title: "URL", valueToCopy: entry.localURLString, toastMessage: OmniL10n.locf("已复制 %@", "\(entry.localURLString)"))
                }

                if entry.pid != ProcessInfo.processInfo.processIdentifier {
                    OmniActionButton(title: "Kill", role: .secondary, height: 26) {
                        onKill(false)
                    }

                    OmniActionButton(title: OmniL10n.loc("强杀"), role: .destructive, height: 26) {
                        onKill(true)
                    }
                }
            }
        }
        .onHover { isHovered = $0 }
    }
}

struct HostsManagerView: View {
    @Environment(\.omniAskAI) private var omniAskAI
    let appState: AppState
    @State private var selectedProfileID: UUID?
    @State private var showNewProfileSheet = false
    @State private var newProfileName = ""
    @State private var isApplying = false
    @State private var baseSystemHosts = ""
    @State private var pendingDeleteProfile: HostsProfile?
    @State private var profileDraftText = ""
    @State private var syncedProfileID: UUID?

    private var selectedProfile: HostsProfile? {
        appState.hostsProfiles.first { $0.id == selectedProfileID } ?? appState.hostsProfiles.first
    }

    private var effectiveProfilesForPreview: [HostsProfile] {
        appState.hostsProfiles.map { p in
            guard p.id == syncedProfileID else { return p }
            var copy = p
            copy.content = profileDraftText
            return copy
        }
    }

    private var composedHostsPreviewText: String {
        HostsStore.composeHostsContent(baseSystemHosts: baseSystemHosts, profiles: effectiveProfilesForPreview)
    }

    private var duplicateDomainConflicts: [(domain: String, sources: [String])] {
        var map: [String: [String]] = [:]
        for profile in effectiveProfilesForPreview where profile.isEnabled {
            for rawLine in profile.content.components(separatedBy: .newlines) {
                let line = rawLine.split(separator: "#", maxSplits: 1).first.map(String.init)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                guard !line.isEmpty else { continue }
                let cols = line.split(whereSeparator: \.isWhitespace).map(String.init)
                guard cols.count >= 2 else { continue }
                for domain in cols.dropFirst() {
                    let key = domain.lowercased()
                    if map[key]?.contains(profile.name) != true {
                        map[key, default: []].append(profile.name)
                    } else if map[key] != nil {
                        map[key]?.append(profile.name)
                    }
                }
            }
        }
        return map.compactMap { domain, sources in
            sources.count > 1 ? (domain: domain, sources: sources) : nil
        }.sorted { $0.domain < $1.domain }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                OmniBadge(text: OmniL10n.locf("%@ 套环境方案", "\(appState.hostsProfiles.count)"), color: .purple)
                if !duplicateDomainConflicts.isEmpty {
                    let conflictPreview = duplicateDomainConflicts.prefix(3).map(\.domain).joined(separator: ", ")
                    OmniBadge(
                        text: OmniL10n.locf("发现 %@ 个域名冲突", "\(duplicateDomainConflicts.count)"),
                        color: .orange,
                        showDot: true
                    )
                    .help(conflictPreview)
                }
                Spacer()
                if appState.isAIReady {
                    OmniActionButton(title: OmniL10n.loc("AI 规则审查"), systemImage: "sparkles", role: .secondary) {
                        let conflictsText = duplicateDomainConflicts.prefix(8).map { "\($0.domain) -> \($0.sources.joined(separator: ", "))" }.joined(separator: "\n")
                        let prompt = OmniL10n.locf("请审查以下 macOS /etc/hosts 合成配置与冲突检测结果，指出潜在域名覆盖、回环地址或语法问题：\n冲突域名：\n%@\n\n合成预览：\n%@", conflictsText.isEmpty ? "None" : conflictsText, String(composedHostsPreviewText.prefix(2500)))
                        omniAskAI?(.reviewCode, prompt)
                    }
                }
                OmniActionButton(title: OmniL10n.loc("新建方案"), systemImage: "plus", role: .secondary) {
                    newProfileName = ""
                    showNewProfileSheet = true
                }

                OmniActionButton(title: isApplying ? OmniL10n.loc("应用中…") : OmniL10n.loc("应用到系统 Hosts"), systemImage: "checkmark.shield", role: .primary) {
                    applyToSystem()
                }
                .disabled(isApplying)
                .keyboardShortcut("s", modifiers: .command)
            }
            .padding(16)

            Divider().opacity(0.5)

            HStack(spacing: 0) {
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(appState.hostsProfiles) { profile in
                            let selected = (selectedProfile?.id == profile.id)
                            HStack(spacing: 8) {
                                Toggle("", isOn: Binding(
                                    get: { profile.isEnabled },
                                    set: { _ in appState.toggleHostsProfile(id: profile.id) }
                                ))
                                .labelsHidden()
                                .toggleStyle(.switch)
                                .controlSize(.mini)

                                Text(profile.name)
                                    .font(.system(size: 13, weight: selected ? .semibold : .regular))
                                    .lineLimit(1)

                                Spacer()
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(selected ? Color.accentColor.opacity(0.15) : Color.clear)
                            )
                            .contentShape(Rectangle())
                            .onTapGesture {
                                flushPendingDraft()
                                selectedProfileID = profile.id
                                syncDraftIfNeeded()
                            }
                        }
                    }
                    .padding(12)
                }
                .frame(width: 240)

                Divider().opacity(0.5)

                if let profile = selectedProfile {
                    VStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(OmniL10n.locf("编辑方案：%@", "\(profile.name)"))
                                    .font(OmniFont.cardTitle)
                                Spacer()
                                OmniActionButton(title: OmniL10n.loc("删除方案"), systemImage: "trash", role: .destructive, height: 26) {
                                    pendingDeleteProfile = profile
                                }
                            }

                            OmniCodeEditor(
                                title: OmniL10n.loc("规则条目"),
                                text: $profileDraftText,
                                showPasteClear: false,
                                language: .properties
                            )
                        }

                        OmniCodeViewer(title: OmniL10n.loc("最终合成预览 (/etc/hosts)"), text: composedHostsPreviewText, language: .properties)
                    }
                    .padding(16)
                } else {
                    OmniEmptyState(icon: "server.rack", title: OmniL10n.loc("暂无 Hosts 方案"), subtitle: OmniL10n.loc("点击右上角「新建方案」开始配置"))
                }
            }
        }
        .onAppear {
            syncDraftIfNeeded()
        }
        .onChange(of: selectedProfile?.id) { _, _ in
            syncDraftIfNeeded()
        }
        .onDisappear {
            flushPendingDraft()
        }
        .task(id: "\(syncedProfileID?.uuidString ?? "")\0\(profileDraftText)") {
            guard let pid = syncedProfileID else { return }
            let draftCopy = profileDraftText
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            if var current = appState.hostsProfiles.first(where: { $0.id == pid }),
               current.content != draftCopy {
                current.content = draftCopy
                appState.updateHostsProfile(current)
            }
        }
        .task {
            baseSystemHosts = await Task.detached(priority: .userInitiated) {
                HostsStore.readSystemHosts()
            }.value
        }
        .alert(OmniL10n.loc("确认删除 Hosts 方案？"), isPresented: Binding(
            get: { pendingDeleteProfile != nil },
            set: { if !$0 { pendingDeleteProfile = nil } }
        ), presenting: pendingDeleteProfile) { item in
            Button(OmniL10n.loc("取消"), role: .cancel) { pendingDeleteProfile = nil }
            Button(OmniL10n.loc("删除"), role: .destructive) {
                appState.deleteHostsProfile(id: item.id)
                selectedProfileID = appState.hostsProfiles.first?.id
                pendingDeleteProfile = nil
            }
        } message: { item in
            Text(OmniL10n.locf("将删除方案「%@」（需再次点击「应用到系统 Hosts」才会更新 /etc/hosts）。", "\(item.name)"))
        }
        .sheet(isPresented: $showNewProfileSheet) {
            VStack(alignment: .leading, spacing: 14) {
                Text(OmniL10n.loc("新建 Hosts 环境方案"))
                    .font(.system(size: 15, weight: .semibold))
                OmniTextField(placeholder: OmniL10n.loc("例如：Staging 测试环境"), text: $newProfileName, monospaced: false)
                HStack {
                    Spacer()
                    OmniActionButton(title: OmniL10n.loc("取消"), role: .secondary) { showNewProfileSheet = false }
                    OmniActionButton(title: OmniL10n.loc("创建"), role: .primary) {
                        let name = newProfileName.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !name.isEmpty {
                            appState.addHostsProfile(name: name)
                            selectedProfileID = appState.hostsProfiles.last?.id
                        }
                        showNewProfileSheet = false
                    }
                }
            }
            .padding(20)
            .frame(width: 340)
        }
    }

    private func syncDraftIfNeeded() {
        guard let p = selectedProfile else {
            syncedProfileID = nil
            profileDraftText = ""
            return
        }
        if syncedProfileID != p.id {
            syncedProfileID = p.id
            profileDraftText = p.content
        }
    }

    private func flushPendingDraft() {
        guard let pid = syncedProfileID,
              var current = appState.hostsProfiles.first(where: { $0.id == pid }),
              current.content != profileDraftText else { return }
        current.content = profileDraftText
        appState.updateHostsProfile(current)
    }

    private func applyToSystem() {
        flushPendingDraft()
        isApplying = true
        let profilesSnapshot = appState.hostsProfiles
        Task {
            defer { isApplying = false }
            do {
                let freshBase = try await Task.detached(priority: .userInitiated) {
                    try HostsStore.readSystemHostsStrict()
                }.value
                baseSystemHosts = freshBase
                let content = HostsStore.composeHostsContent(baseSystemHosts: freshBase, profiles: profilesSnapshot)
                try await HostsStore.applyToSystemHosts(content)
                ToastHUDController.shared.show(message: OmniL10n.loc("已更新 /etc/hosts 并刷新 DNS 缓存"), symbol: "checkmark.shield.fill", accent: .green)
            } catch {
                ToastHUDController.shared.show(message: error.localizedDescription, symbol: "exclamationmark.triangle.fill", accent: .orange)
            }
        }
    }
}
