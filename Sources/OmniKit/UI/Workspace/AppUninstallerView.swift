import AppKit
import OmniKitCore
import SwiftUI

struct AppUninstallerView: View {
    @Environment(\.omniAskAI) private var omniAskAI
    @Environment(\.omniOpenTool) private var omniOpenTool
    let appState: AppState

    private enum Mode: Int {
        case installed = 0
        case orphans = 1
    }

    @State private var mode: Mode = .installed
    @State private var apps: [InstalledAppInfo] = []
    @State private var selectedAppID: String?
    @State private var associatedFiles: [AssociatedAppFile] = []
    @State private var orphanedLeftovers: [OrphanedLeftoverItem] = []
    @State private var query = ""
    @State private var orphanQuery = ""
    @State private var sortBySize = false
    @State private var orphanSortBySize = true
    @State private var isScanningApps = false
    @State private var isScanningFiles = false
    @State private var isScanningOrphans = false
    @State private var isMutating = false
    @State private var scanGeneration = 0
    @State private var runningRefreshToken = 0
    @State private var showRunningQuitPrompt = false
    @State private var showConfirmAlert = false
    @State private var showResetConfirmAlert = false
    @State private var showOrphanConfirmAlert = false
    @State private var pendingPrivilegedPaths: [String] = []
    @State private var showAdminPrompt = false

    private var filteredApps: [InstalledAppInfo] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let base = q.isEmpty ? apps : apps.filter {
            $0.name.lowercased().contains(q)
                || ($0.bundleIdentifier?.lowercased().contains(q) ?? false)
        }
        return sortBySize ? base.sorted { $0.bundleSizeBytes > $1.bundleSizeBytes } : base
    }

    private func runningInstance(for app: InstalledAppInfo) -> NSRunningApplication? {
        _ = runningRefreshToken
        guard let bid = app.bundleIdentifier, !bid.isEmpty else { return nil }
        return NSWorkspace.shared.runningApplications.first(where: { $0.bundleIdentifier == bid && !$0.isTerminated })
    }

    private var selectedApp: InstalledAppInfo? {
        filteredApps.first(where: { $0.id == selectedAppID }) ?? filteredApps.first
    }

    private var totalSelectedLeftoversBytes: UInt64 {
        associatedFiles.filter(\.isSelected).reduce(0) { $0 + $1.sizeBytes }
    }

    private var totalSelectedReclaimBytes: UInt64 {
        (selectedApp?.bundleSizeBytes ?? 0) + totalSelectedLeftoversBytes
    }

    private var totalSelectedOrphanBytes: UInt64 {
        orphanedLeftovers.filter(\.isSelected).reduce(0) { $0 + $1.sizeBytes }
    }

    private var filteredOrphans: [OrphanedLeftoverItem] {
        let q = orphanQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let base = q.isEmpty ? orphanedLeftovers : orphanedLeftovers.filter {
            $0.name.lowercased().contains(q)
                || $0.url.path.lowercased().contains(q)
                || $0.category.lowercased().contains(q)
        }
        return orphanSortBySize
            ? base.sorted { $0.sizeBytes > $1.sizeBytes }
            : base.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private func isSelfBundle(_ app: InstalledAppInfo) -> Bool {
        if let myID = Bundle.main.bundleIdentifier, let appID = app.bundleIdentifier, !myID.isEmpty, myID == appID {
            return true
        }
        return app.appURL.standardizedFileURL == Bundle.main.bundleURL.standardizedFileURL
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                OmniSegmentedControl(
                    options: [(.installed, OmniL10n.loc("已安装应用")), (.orphans, OmniL10n.loc("已卸载残留"))],
                    selection: $mode
                )

                if mode == .installed {
                    OmniBadge(text: OmniL10n.locf("已安装 %@ 个应用", "\(apps.count)"), color: .secondary)

                    OmniSegmentedControl(
                        options: [(false, OmniL10n.loc("按名称")), (true, OmniL10n.loc("按体积"))],
                        selection: $sortBySize
                    )

                    Spacer()
                    OmniActionButton(title: isScanningApps ? OmniL10n.loc("扫描中…") : OmniL10n.loc("重新扫描应用"), systemImage: "arrow.clockwise", role: .secondary) {
                        scanApps()
                    }
                    .disabled(isScanningApps)
                } else {
                    OmniBadge(text: OmniL10n.locf("发现 %@ 项孤立残留", "\(orphanedLeftovers.count)"), color: .orange, showDot: !orphanedLeftovers.isEmpty)
                    Spacer()
                    OmniActionButton(title: isScanningOrphans ? appState.t("扫描中…", "Scanning…") : appState.t("扫描孤立残留", "Scan Orphans"), systemImage: "magnifyingglass", role: .secondary) {
                        scanOrphans()
                    }
                    .disabled(isScanningOrphans)
                }
            }
            .padding(16)

            Divider().opacity(0.5)

            if mode == .installed {
                installedAppsSplitView
            } else {
                orphanedLeftoversView
            }
        }
        .task {
            if apps.isEmpty { scanApps() }
        }
        .onChange(of: mode) { _, newMode in
            if newMode == .orphans && orphanedLeftovers.isEmpty && !isScanningOrphans {
                scanOrphans()
            }
        }
        .onChange(of: selectedApp?.id) { _, _ in
            if let app = selectedApp {
                if selectedAppID != app.id {
                    selectApp(app)
                }
            } else {
                selectedAppID = nil
                associatedFiles = []
            }
        }
        .alert(appState.t("应用正在运行，是否先退出后卸载？", "App is Running — Quit Before Uninstall?"), isPresented: $showRunningQuitPrompt, presenting: selectedApp) { app in
            Button(appState.t("取消", "Cancel"), role: .cancel) {}
            Button(appState.t("退出进程并继续", "Quit & Continue"), role: .destructive) {
                if let running = runningInstance(for: app) {
                    if !running.terminate() {
                        _ = running.forceTerminate()
                    }
                    runningRefreshToken &+= 1
                }
                showConfirmAlert = true
            }
        } message: { app in
            Text(OmniL10n.locf("「%@」正在后台或前台运行，先退出进程可避免关联文件被占用而清理失败。", "\(app.name)"))
        }
        .alert(appState.t("确认移至废纸篓？", "Move to Trash?"), isPresented: $showConfirmAlert, presenting: selectedApp) { app in
            Button(appState.t("取消", "Cancel"), role: .cancel) {}
            Button(appState.t("移至废纸篓", "Move to Trash"), role: .destructive) {
                performUninstall(app)
            }
        } message: { app in
            let selectedCount = associatedFiles.filter(\.isSelected).count
            Text(OmniL10n.locf("将先退出关联 LaunchAgent，再把「%@」及勾选的 %@ 项关联文件移至废纸篓，共释放 %@。", "\(app.name)", "\(selectedCount)", "\(SystemMetricsFormatter.formatBytes(totalSelectedReclaimBytes))"))
        }
        .alert(appState.t("仅重置应用配置与缓存？", "Reset App Data Only?"), isPresented: $showResetConfirmAlert, presenting: selectedApp) { app in
            Button(appState.t("取消", "Cancel"), role: .cancel) {}
            Button(appState.t("仅清理残留保留本体", "Clean Data Only"), role: .destructive) {
                performResetAppData(app)
            }
        } message: { app in
            let selectedCount = associatedFiles.filter(\.isSelected).count
            Text(OmniL10n.locf("保留「%@.app」本体，仅将勾选的 %@ 项偏好、缓存与沙盒数据移入废纸篓（释放 %@）。", "\(app.name)", "\(selectedCount)", "\(SystemMetricsFormatter.formatBytes(totalSelectedLeftoversBytes))"))
        }
        .alert(appState.t("确认清理已卸载软件残留？", "Clean Orphaned Leftovers?"), isPresented: $showOrphanConfirmAlert) {
            Button(appState.t("取消", "Cancel"), role: .cancel) {}
            Button(appState.t("移至废纸篓", "Move to Trash"), role: .destructive) {
                performCleanOrphans()
            }
        } message: {
            let count = orphanedLeftovers.filter(\.isSelected).count
            Text(OmniL10n.locf("将把勾选的 %@ 项孤立残留文件移至废纸篓，共释放 %@。", "\(count)", "\(SystemMetricsFormatter.formatBytes(totalSelectedOrphanBytes))"))
        }
        .alert(appState.t("需要管理员权限移除系统级文件", "Admin Required for /Library Files"), isPresented: $showAdminPrompt) {
            Button(appState.t("跳过系统目录", "Skip"), role: .cancel) {
                pendingPrivilegedPaths = []
            }
            Button(appState.t("授权并彻底清除", "Authorize & Delete"), role: .destructive) {
                let paths = pendingPrivilegedPaths
                pendingPrivilegedPaths = []
                Task {
                    let ok = await AppUninstallerEngine.removePrivilegedPaths(paths)
                    ToastHUDController.shared.show(
                        message: ok
                            ? OmniL10n.locf("已彻底移除 %@ 项系统级残留", "\(paths.count)")
                            : appState.t("未获取管理员授权，已跳过系统级目录", "Authorization denied; skipped system paths"),
                        symbol: ok ? "checkmark.shield.fill" : "exclamationmark.triangle",
                        accent: ok ? .green : .orange
                    )
                    if let current = selectedApp {
                        selectApp(current)
                    }
                }
            }
        } message: {
            Text(OmniL10n.locf("有 %@ 项位于 /Library 系统目录下，需要 macOS 管理员授权才能删除。", "\(pendingPrivilegedPaths.count)"))
        }
    }

    private var installedAppsSplitView: some View {
        HStack(spacing: 0) {
            // Left: Installed Apps
            VStack(spacing: 8) {
                OmniSearchField(placeholder: appState.t("搜索应用名称或 Bundle ID…", "Search app name or Bundle ID…"), text: $query)
                    .padding(.horizontal, 12)
                    .padding(.top, 12)

                if isScanningApps && apps.isEmpty {
                    VStack(spacing: 10) {
                        ProgressView()
                        Text(OmniL10n.loc("正在扫描已安装应用…"))
                            .font(OmniFont.secondary)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if filteredApps.isEmpty {
                    OmniEmptyState(icon: "app.dashed", title: OmniL10n.loc("未找到匹配的应用"), subtitle: OmniL10n.loc("尝试清除搜索关键词或重新扫描"))
                } else {
                    ScrollView {
                        LazyVStack(spacing: 3) {
                            ForEach(filteredApps) { app in
                                AppListRow(
                                    app: app,
                                    isSelected: selectedApp?.id == app.id
                                ) {
                                    selectApp(app)
                                }
                            }
                        }
                        .padding(.horizontal, 10)
                        .padding(.bottom, 12)
                    }
                }
            }
            .frame(width: 295)

            Divider().opacity(0.5)

            // Right: App Details + Associated Files
            if let app = selectedApp {
                VStack(alignment: .leading, spacing: 14) {
                    OmniCard(padding: 16) {
                        HStack(spacing: 14) {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: app.appURL.path))
                                .resizable()
                                .frame(width: 54, height: 54)

                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 8) {
                                    Text(app.name)
                                        .font(.system(size: 17, weight: .bold))
                                    OmniBadge(text: "v\(app.version)", color: .secondary)
                                    if let running = runningInstance(for: app) {
                                        Button {
                                            appState.inspectedProcessPID = running.processIdentifier
                                            omniOpenTool?(.systemMonitor, nil)
                                        } label: {
                                            OmniBadge(text: OmniL10n.loc("运行中"), color: .green, showDot: true)
                                        }
                                        .buttonStyle(.plain)
                                        .help(OmniL10n.loc("点击在进程监控中查看详情"))
                                    }
                                    if isSelfBundle(app) {
                                        OmniBadge(text: OmniL10n.loc("当前应用"), color: .blue)
                                    }
                                }
                                Text(app.bundleIdentifier ?? app.appURL.path)
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                Text(OmniL10n.locf("应用本体：%@ · 预计共释放 %@", "\(SystemMetricsFormatter.formatBytes(app.bundleSizeBytes))", "\(SystemMetricsFormatter.formatBytes(totalSelectedReclaimBytes))"))
                                    .font(.system(size: 12, weight: .medium))
                                    .foregroundStyle(.red)
                                    .monospacedDigit()
                            }

                            Spacer()

                            if let running = runningInstance(for: app) {
                                OmniActionButton(title: OmniL10n.loc("退出进程"), systemImage: "power", role: .destructive, height: 26) {
                                    if !running.terminate() {
                                        _ = running.forceTerminate()
                                    }
                                    runningRefreshToken &+= 1
                                    Task { @MainActor in
                                        try? await Task.sleep(for: .milliseconds(350))
                                        runningRefreshToken &+= 1
                                    }
                                    ToastHUDController.shared.show(message: OmniL10n.locf("已请求退出 %@", "\(app.name)"), symbol: "power", accent: .orange)
                                }
                            }

                            OmniActionButton(title: OmniL10n.loc("在访达显示"), systemImage: "folder", role: .secondary, height: 26) {
                                NSWorkspace.shared.activateFileViewerSelecting([app.appURL])
                            }
                        }
                    }

                    HStack {
                        Text(OmniL10n.locf("深度扫描关联文件（16 个用户目录 + 隐藏配置 + 系统 /Library：%@ 项）", "\(associatedFiles.count)"))
                            .font(.system(size: 13, weight: .semibold))
                        Spacer()
                        if !associatedFiles.isEmpty {
                            Button(OmniL10n.loc("全选")) {
                                for i in associatedFiles.indices { associatedFiles[i].isSelected = true }
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 11.5))
                            .foregroundStyle(Color.accentColor)

                            Button(OmniL10n.loc("全不选")) {
                                for i in associatedFiles.indices { associatedFiles[i].isSelected = false }
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                        }
                    }

                    if isScanningFiles {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text(OmniL10n.loc("正在深度检索 ~/Library、~/.config 与 /Library 关联残留…"))
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else if associatedFiles.isEmpty {
                        OmniEmptyState(
                            icon: "checkmark.seal",
                            title: OmniL10n.loc("未发现关联残留文件"),
                            subtitle: OmniL10n.loc("可直接将应用本体移至废纸篓")
                        )
                    } else {
                        ScrollView {
                            LazyVStack(spacing: 6) {
                                ForEach($associatedFiles) { $file in
                                    OmniCard(padding: 10, cornerRadius: 10) {
                                        HStack(spacing: 10) {
                                            Toggle("", isOn: $file.isSelected)
                                                .labelsHidden()
                                                .toggleStyle(.checkbox)

                                            VStack(alignment: .leading, spacing: 2) {
                                                HStack(spacing: 6) {
                                                    Text(file.url.lastPathComponent)
                                                        .font(.system(size: 12.5, weight: .medium))
                                                        .lineLimit(1)
                                                    OmniBadge(text: file.category, color: .blue)
                                                    if file.requiresAdmin {
                                                        OmniBadge(text: OmniL10n.loc("需管理员"), color: .orange)
                                                    }
                                                }
                                                Text(file.url.path)
                                                    .font(.system(size: 10.5, design: .monospaced))
                                                    .foregroundStyle(.tertiary)
                                                    .lineLimit(1)
                                                    .truncationMode(.middle)
                                            }

                                            Spacer()

                                            Text(SystemMetricsFormatter.formatBytes(file.sizeBytes))
                                                .font(.system(size: 12, weight: .semibold))
                                                .monospacedDigit()
                                                .foregroundStyle(.secondary)

                                            Button {
                                                NSWorkspace.shared.activateFileViewerSelecting([file.url])
                                            } label: {
                                                Image(systemName: "folder")
                                                    .font(.system(size: 11.5))
                                            }
                                            .buttonStyle(.plain)
                                            .help(OmniL10n.loc("在访达中查看"))
                                        }
                                    }
                                }
                            }
                        }
                    }

                    HStack(spacing: 10) {
                        if !associatedFiles.isEmpty {
                            OmniActionButton(
                                title: OmniL10n.loc("仅重置数据（保留应用）"),
                                systemImage: "arrow.counterclockwise",
                                role: .secondary
                            ) {
                                showResetConfirmAlert = true
                            }
                            .disabled(isMutating || isSelfBundle(app) || (totalSelectedLeftoversBytes == 0 && associatedFiles.allSatisfy { !$0.isSelected }))
                        }
                        Spacer()
                        OmniActionButton(
                            title: isMutating
                                ? OmniL10n.loc("处理中…")
                                : OmniL10n.locf("移至废纸篓彻底卸载（释放 %@）", "\(SystemMetricsFormatter.formatBytes(totalSelectedReclaimBytes))"),
                            systemImage: "trash.fill",
                            role: .destructive
                        ) {
                            if runningInstance(for: app) != nil {
                                showRunningQuitPrompt = true
                            } else {
                                showConfirmAlert = true
                            }
                        }
                        .disabled(isMutating || isSelfBundle(app))
                        .help(isSelfBundle(app) ? OmniL10n.loc("不可卸载当前正在运行的 OmniKit 本身") : "")
                    }
                }
                .padding(16)
                .frame(minWidth: 380)
            } else {
                OmniEmptyState(icon: "trash.square", title: OmniL10n.loc("选择要卸载的应用"), subtitle: OmniL10n.loc("从左侧列表选择任意软件即可自动深度扫描全部残留"))
            }
        }
    }

    private var orphanedLeftoversView: some View {
        VStack(spacing: 0) {
            if isScanningOrphans {
                VStack(spacing: 10) {
                    ProgressView()
                    Text(OmniL10n.loc("正在交叉比对已安装应用与 ~/Library，定位“已删 App 但还在占用磁盘”的孤立目录…"))
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if orphanedLeftovers.isEmpty {
                OmniEmptyState(
                    icon: "checkmark.shield",
                    title: OmniL10n.loc("未发现孤立残留目录"),
                    subtitle: OmniL10n.loc("已卸载应用在 ~/Library 中的残留目录很干净")
                )
            } else {
                VStack(spacing: 12) {
                    OmniCard(padding: 12) {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(OmniL10n.locf("已勾选释放空间：%@", "\(SystemMetricsFormatter.formatBytes(totalSelectedOrphanBytes))"))
                                    .font(.system(size: 14, weight: .bold))
                                    .foregroundStyle(.orange)
                                    .monospacedDigit()
                                Text(OmniL10n.loc("以下目录未匹配当前已安装 App（已排除 Apple 与常见共享框架目录），默认不勾选，请确认后清理"))
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if appState.isAIReady {
                                OmniActionButton(title: OmniL10n.loc("AI 识别孤立残留"), systemImage: "sparkles", role: .secondary) {
                                    let sample = filteredOrphans.prefix(25).map {
                                        "- \($0.name) [\($0.category)] (\(SystemMetricsFormatter.formatBytes($0.sizeBytes))) -> \($0.url.path)"
                                    }.joined(separator: "\n")
                                    omniAskAI?(.ask, OmniL10n.locf("请分析以下 macOS ~/Library 中的疑似孤立残留目录，逐条指出它们分别属于哪个软件，以及哪些可以安全删除、哪些可能是系统/共享组件需保留：\n%@", sample))
                                }
                            }
                            OmniActionButton(title: isMutating ? OmniL10n.loc("清理中…") : OmniL10n.loc("清理选中残留"), systemImage: "trash.fill", role: .destructive) {
                                showOrphanConfirmAlert = true
                            }
                            .disabled(isMutating || orphanedLeftovers.allSatisfy { !$0.isSelected })
                        }
                    }

                    HStack(spacing: 10) {
                        OmniSearchField(placeholder: OmniL10n.loc("搜索残留目录名称、分类或路径…"), text: $orphanQuery)
                        OmniSegmentedControl(
                            options: [(true, OmniL10n.loc("按体积")), (false, OmniL10n.loc("按名称"))],
                            selection: $orphanSortBySize
                        )
                        Button(OmniL10n.loc("全选")) {
                            let visibleIDs = Set(filteredOrphans.map(\.id))
                            for i in orphanedLeftovers.indices where visibleIDs.contains(orphanedLeftovers[i].id) {
                                orphanedLeftovers[i].isSelected = true
                            }
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 11.5))
                        .foregroundStyle(Color.accentColor)

                        Button(OmniL10n.loc("全不选")) {
                            let visibleIDs = Set(filteredOrphans.map(\.id))
                            for i in orphanedLeftovers.indices where visibleIDs.contains(orphanedLeftovers[i].id) {
                                orphanedLeftovers[i].isSelected = false
                            }
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    }

                    ScrollView {
                        LazyVStack(spacing: 6) {
                            ForEach(filteredOrphans) { item in
                                let itemBinding = Binding<Bool>(
                                    get: { orphanedLeftovers.first(where: { $0.id == item.id })?.isSelected ?? false },
                                    set: { newVal in
                                        if let idx = orphanedLeftovers.firstIndex(where: { $0.id == item.id }) {
                                            orphanedLeftovers[idx].isSelected = newVal
                                        }
                                    }
                                )
                                OmniCard(padding: 10, cornerRadius: 10) {
                                    HStack(spacing: 10) {
                                        Toggle("", isOn: itemBinding)
                                            .labelsHidden()
                                            .toggleStyle(.checkbox)

                                        VStack(alignment: .leading, spacing: 2) {
                                            HStack(spacing: 6) {
                                                Text(item.name)
                                                    .font(.system(size: 12.5, weight: .semibold))
                                                    .lineLimit(1)
                                                OmniBadge(text: item.category, color: .orange)
                                            }
                                            Text(item.url.path)
                                                .font(.system(size: 10.5, design: .monospaced))
                                                .foregroundStyle(.tertiary)
                                                .lineLimit(1)
                                                .truncationMode(.middle)
                                        }

                                        Spacer()

                                        Text(SystemMetricsFormatter.formatBytes(item.sizeBytes))
                                            .font(.system(size: 12, weight: .bold))
                                            .monospacedDigit()
                                            .foregroundStyle(.secondary)

                                        Button {
                                            NSWorkspace.shared.activateFileViewerSelecting([item.url])
                                        } label: {
                                            Image(systemName: "folder")
                                                .font(.system(size: 11.5))
                                        }
                                        .buttonStyle(.plain)
                                        .help(OmniL10n.loc("在访达中查看"))
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(16)
            }
        }
    }

    private func scanApps() {
        isScanningApps = true
        scanGeneration &+= 1
        let gen = scanGeneration
        DispatchQueue.global(qos: .userInitiated).async {
            // Phase 1: Instant listing (<50ms) so UI populates immediately
            let fastApps = AppUninstallerEngine.scanInstalledApps(computeSizes: false)
            Task { @MainActor in
                guard self.scanGeneration == gen else { return }
                self.apps = fastApps
                self.isScanningApps = false
                if let current = self.selectedApp {
                    if self.selectedAppID != current.id || (self.associatedFiles.isEmpty && !self.isScanningFiles) {
                        self.selectApp(current)
                    }
                } else if let first = self.filteredApps.first {
                    self.selectApp(first)
                }
            }

            // Phase 2: Compute actual .app bundle sizes in background
            var sizedApps = fastApps
            for idx in sizedApps.indices {
                let item = sizedApps[idx]
                let size = AppUninstallerEngine.directorySize(at: item.appURL)
                sizedApps[idx] = InstalledAppInfo(
                    name: item.name,
                    bundleIdentifier: item.bundleIdentifier,
                    version: item.version,
                    appURL: item.appURL,
                    bundleSizeBytes: size
                )
            }
            let completedApps = sizedApps
            Task { @MainActor in
                guard self.scanGeneration == gen else { return }
                self.apps = completedApps
            }
        }
    }

    private func selectApp(_ app: InstalledAppInfo) {
        selectedAppID = app.id
        isScanningFiles = true
        associatedFiles = []
        DispatchQueue.global(qos: .userInitiated).async {
            let files = AppUninstallerEngine.findAssociatedFiles(for: app)
            Task { @MainActor in
                if self.selectedAppID == app.id {
                    self.associatedFiles = files
                    self.isScanningFiles = false
                }
            }
        }
    }

    private func scanOrphans() {
        isScanningOrphans = true
        let snapshotApps = apps
        DispatchQueue.global(qos: .userInitiated).async {
            let installed = snapshotApps.isEmpty ? AppUninstallerEngine.scanInstalledApps() : snapshotApps
            let orphans = AppUninstallerEngine.scanOrphanedLeftovers(installedApps: installed)
            Task { @MainActor in
                self.orphanedLeftovers = orphans
                self.isScanningOrphans = false
            }
        }
    }

    private func performUninstall(_ app: InstalledAppInfo) {
        guard !isMutating, !isSelfBundle(app) else { return }
        isMutating = true
        let targets = associatedFiles.filter(\.isSelected).map(\.url)
        DispatchQueue.global(qos: .userInitiated).async {
            let result = AppUninstallerEngine.uninstallToTrash(appURL: app.appURL, selectedFiles: targets)
            Task { @MainActor in
                self.isMutating = false
                let privileged = result.failedPaths.filter { $0.hasPrefix("/Library/") }
                if result.failedPaths.isEmpty {
                    ToastHUDController.shared.show(
                        message: OmniL10n.locf("已彻底卸载 %@，释放 %@", "\(app.name)", "\(SystemMetricsFormatter.formatBytes(result.freedBytes))"),
                        symbol: "trash.fill",
                        accent: .green
                    )
                } else if !privileged.isEmpty {
                    self.pendingPrivilegedPaths = privileged
                    self.showAdminPrompt = true
                } else {
                    ToastHUDController.shared.show(
                        message: OmniL10n.locf("已移入废纸篓 %@ 项，%@ 项被占用跳过", "\(result.trashedCount)", "\(result.failedPaths.count)"),
                        symbol: "exclamationmark.triangle.fill",
                        accent: .orange
                    )
                }
                self.selectedAppID = nil
                self.scanApps()
            }
        }
    }

    private func performResetAppData(_ app: InstalledAppInfo) {
        guard !isMutating, !isSelfBundle(app) else { return }
        isMutating = true
        let targets = associatedFiles.filter(\.isSelected).map(\.url)
        DispatchQueue.global(qos: .userInitiated).async {
            let result = AppUninstallerEngine.resetAppData(selectedFiles: targets)
            Task { @MainActor in
                self.isMutating = false
                if result.failedPaths.isEmpty {
                    ToastHUDController.shared.show(
                        message: OmniL10n.locf("已重置 %@ 数据（清理 %@ 项，释放 %@）", "\(app.name)", "\(result.trashedCount)", "\(SystemMetricsFormatter.formatBytes(result.freedBytes))"),
                        symbol: "arrow.counterclockwise",
                        accent: .green
                    )
                } else {
                    ToastHUDController.shared.show(
                        message: OmniL10n.locf("已清理 %@ 项（释放 %@），%@ 项失败或受保护", "\(result.trashedCount)", "\(SystemMetricsFormatter.formatBytes(result.freedBytes))", "\(result.failedPaths.count)"),
                        symbol: "exclamationmark.triangle.fill",
                        accent: .orange
                    )
                }
                self.selectApp(app)
            }
        }
    }

    private func performCleanOrphans() {
        guard !isMutating else { return }
        isMutating = true
        let targets = orphanedLeftovers.filter(\.isSelected).map(\.url)
        DispatchQueue.global(qos: .userInitiated).async {
            let res = AppUninstallerEngine.trashFilesOnly(targets)
            Task { @MainActor in
                self.isMutating = false
                if res.failedPaths.isEmpty {
                    ToastHUDController.shared.show(
                        message: OmniL10n.locf("已清理 %@ 项孤立残留，释放 %@", "\(res.trashedCount)", "\(SystemMetricsFormatter.formatBytes(res.freedBytes))"),
                        symbol: "checkmark.circle.fill",
                        accent: .green
                    )
                } else {
                    ToastHUDController.shared.show(
                        message: OmniL10n.locf("已清理 %@ 项（释放 %@），%@ 项失败", "\(res.trashedCount)", "\(SystemMetricsFormatter.formatBytes(res.freedBytes))", "\(res.failedPaths.count)"),
                        symbol: "exclamationmark.triangle.fill",
                        accent: .orange
                    )
                }
                self.scanOrphans()
            }
        }
    }
}

private struct AppListRow: View {
    let app: InstalledAppInfo
    let isSelected: Bool
    let onTap: () -> Void
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: app.appURL.path))
                .resizable()
                .frame(width: 28, height: 28)

            VStack(alignment: .leading, spacing: 1.5) {
                Text(app.name)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                    .lineLimit(1)
                Text("v\(app.version)")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Text(app.bundleSizeBytes > 0 ? SystemMetricsFormatter.formatBytes(app.bundleSizeBytes) : OmniL10n.loc("计算中…"))
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                .fill(isSelected ? Color.accentColor.opacity(0.16) : (isHovered ? Color.primary.opacity(0.05) : Color.clear))
        )
        .contentShape(Rectangle())
        .onTapGesture(perform: onTap)
        .onHover { isHovered = $0 }
    }
}
