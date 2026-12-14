import AppKit
import OmniKitCore
import SwiftUI

struct LocalServicesView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.omniOpenTool) private var omniOpenTool
    @Environment(\.omniAskAI) private var omniAskAI
    let appState: AppState

    private enum HubSection: Int, CaseIterable {
        case services = 0
        case brew = 1
        case docker = 2
        case devEnv = 3

        var title: String {
            switch self {
            case .services: return OmniL10n.loc("后台服务")
            case .brew: return OmniL10n.loc("Brew 包管理")
            case .docker: return OmniL10n.loc("Docker 资源")
            case .devEnv: return OmniL10n.loc("开发环境")
            }
        }
    }

    private enum BrewFilter: Int, CaseIterable {
        case all = 0
        case leaves = 1
        case casks = 2
        case outdated = 3

        var title: String {
            switch self {
            case .all: return OmniL10n.loc("全部")
            case .leaves: return OmniL10n.loc("顶层手装")
            case .casks: return "Cask"
            case .outdated: return OmniL10n.loc("可更新")
            }
        }
    }

    @State private var activeSection: HubSection = .services

    init(appState: AppState) {
        self.appState = appState
        let initial = appState.requestedLocalServicesSection.flatMap(HubSection.init(rawValue:)) ?? .services
        self._activeSection = State(initialValue: initial)
    }

    // Section 0: Services (brew services + docker ps)
    @State private var services: [LocalManagedService] = []
    @State private var dockerStats: [String: LocalServicesEngine.DockerContainerStat] = [:]
    @State private var hasBrew = false
    @State private var hasDocker = false
    @State private var isLoading = false
    @State private var providerFilter = 0 // 0: 全部, 1: Homebrew, 2: Docker
    @State private var query = ""
    @State private var busyServiceIDs: Set<String> = []
    @State private var logTargetService: LocalManagedService?
    @State private var serviceLogs = ""
    @State private var isLoadingLogs = false

    // Section 1: Full Homebrew Manager
    @State private var brewPackages: [BrewPackageItem] = []
    @State private var isLoadingBrew = false
    @State private var brewFilter: BrewFilter = .leaves
    @State private var brewQuery = ""
    @State private var busyBrewID: String?
    @State private var isRunningBrewMaintenance = false
    @State private var brewUninstallTarget: BrewPackageItem? = nil
    @State private var commandOutputTitle = ""
    @State private var commandOutputBody = ""
    @State private var showCommandOutputSheet = false

    // Section 2: Docker Images & Volumes
    @State private var dockerImages: [LocalServicesEngine.DockerImageItem] = []
    @State private var dockerVolumes: [LocalServicesEngine.DockerVolumeItem] = []
    @State private var isLoadingDockerRes = false
    @State private var showDockerPruneConfirm = false
    @State private var dockerDeleteTarget: (isImage: Bool, id: String, label: String)? = nil

    // Section 3: Developer Environment Hub
    @State private var devEnvSnapshot: DevEnvironmentSnapshot?
    @State private var isLoadingDevEnv = false
    @State private var devEnvReloadGen = 0
    @State private var switchingToolchainID: String? = nil
    @State private var isApplyingGitProfile = false
    @State private var showAllPathIssues = false
    @State private var pendingDeleteGitProfile: GitIdentityProfile? = nil
    @State private var newGitProfileName = ""
    @State private var newGitUserName = ""
    @State private var newGitEmail = ""

    private var filteredServices: [LocalManagedService] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return services.filter { svc in
            if providerFilter == 1 && svc.provider != .homebrew { return false }
            if providerFilter == 2 && svc.provider != .docker { return false }
            if q.isEmpty { return true }
            return svc.name.lowercased().contains(q)
                || svc.detail.lowercased().contains(q)
                || svc.ports.lowercased().contains(q)
        }
    }

    private var filteredBrewPackages: [BrewPackageItem] {
        let q = brewQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return brewPackages.filter { pkg in
            switch brewFilter {
            case .all: break
            case .leaves:
                if !pkg.isLeaf || pkg.isCask { return false }
            case .casks:
                if !pkg.isCask { return false }
            case .outdated:
                if !pkg.isOutdated { return false }
            }
            if q.isEmpty { return true }
            return pkg.name.lowercased().contains(q)
                || pkg.fullName.lowercased().contains(q)
                || pkg.desc.lowercased().contains(q)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                OmniSegmentedControl(
                    options: HubSection.allCases.map { ($0, $0.title) },
                    selection: $activeSection
                )

                Spacer()

                if activeSection != .devEnv || hasBrew || hasDocker {
                    OmniBadge(text: hasBrew ? appState.t("Brew 就绪", "Brew Ready") : appState.t("未装 Brew", "No Brew"), color: hasBrew ? .green : .secondary)
                    OmniBadge(text: hasDocker ? appState.t("Docker 就绪", "Docker Ready") : appState.t("未装 Docker", "No Docker"), color: hasDocker ? .cyan : .secondary)
                }

                OmniActionButton(
                    title: activeIsLoading ? appState.t("扫描中…", "Scanning…") : appState.t("刷新状态", "Refresh"),
                    systemImage: "arrow.clockwise",
                    role: .primary
                ) {
                    reloadCurrentSection()
                }
                .disabled(activeIsLoading)
                .keyboardShortcut("r", modifiers: .command)
            }
            .padding(14)
            .background(OmniPalette.subtleSurface(colorScheme))

            Divider().opacity(0.5)

            switch activeSection {
            case .services: servicesBody
            case .brew: brewManagerBody
            case .docker: dockerResourcesBody
            case .devEnv: devEnvBody
            }
        }
        .onAppear {
            if let req = appState.requestedLocalServicesSection, let sec = HubSection(rawValue: req) {
                activeSection = sec
                appState.requestedLocalServicesSection = nil
            }
            if activeSection == .services && services.isEmpty {
                reloadServices()
            } else if activeSection == .devEnv && devEnvSnapshot == nil {
                reloadDevEnv()
            }
        }
        .onChange(of: appState.requestedLocalServicesSection) { _, req in
            if let req, let sec = HubSection(rawValue: req) {
                activeSection = sec
                appState.requestedLocalServicesSection = nil
            }
        }
        .onChange(of: activeSection) { _, next in
            if next == .services && services.isEmpty && !isLoading {
                reloadServices()
            } else if next == .brew && brewPackages.isEmpty && !isLoadingBrew {
                reloadBrewPackages()
            } else if next == .docker && dockerImages.isEmpty && dockerVolumes.isEmpty && !isLoadingDockerRes {
                reloadDockerResources()
            } else if next == .devEnv && devEnvSnapshot == nil && !isLoadingDevEnv {
                reloadDevEnv()
            }
        }
        .sheet(item: $logTargetService) { svc in
            logViewerSheet(for: svc)
        }
        .sheet(isPresented: $showCommandOutputSheet) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(commandOutputTitle)
                        .font(.system(size: 15, weight: .bold))
                    Spacer()
                    CopyActionButton(title: OmniL10n.loc("复制"), valueToCopy: commandOutputBody)
                    OmniActionButton(title: OmniL10n.loc("关闭"), role: .primary, height: 26) {
                        showCommandOutputSheet = false
                    }
                }
                OmniCodeViewer(title: commandOutputTitle, text: commandOutputBody, language: .plain)
            }
            .padding(16)
            .frame(width: 680, height: 440)
        }
        .alert(OmniL10n.loc("确认卸载 Homebrew 软件包？"), isPresented: Binding(
            get: { brewUninstallTarget != nil },
            set: { if !$0 { brewUninstallTarget = nil } }
        )) {
            Button(OmniL10n.loc("确认卸载"), role: .destructive) {
                if let pkg = brewUninstallTarget {
                    performBrewUninstall(pkg)
                }
                brewUninstallTarget = nil
            }
            Button(OmniL10n.loc("取消"), role: .cancel) { brewUninstallTarget = nil }
        } message: {
            Text(brewUninstallTarget?.fullName ?? "")
        }
        .alert(OmniL10n.loc("确认执行 Docker System Prune？"), isPresented: $showDockerPruneConfirm) {
            Button(OmniL10n.loc("清理未使用资源"), role: .destructive) {
                runDockerPrune()
            }
            Button(OmniL10n.loc("取消"), role: .cancel) {}
        } message: {
            Text(OmniL10n.loc("将清理所有已停止的容器、未被引用的网络、悬空镜像与构建缓存"))
        }
        .alert(OmniL10n.loc("确认删除 Docker 资源？"), isPresented: Binding(
            get: { dockerDeleteTarget != nil },
            set: { if !$0 { dockerDeleteTarget = nil } }
        )) {
            Button(OmniL10n.loc("删除"), role: .destructive) {
                if let target = dockerDeleteTarget {
                    performDockerDelete(isImage: target.isImage, id: target.id)
                }
                dockerDeleteTarget = nil
            }
            Button(OmniL10n.loc("取消"), role: .cancel) { dockerDeleteTarget = nil }
        } message: {
            Text(dockerDeleteTarget?.label ?? "")
        }
        .alert(
            OmniL10n.loc("确认删除此 Git 身份预设？"),
            isPresented: Binding(
                get: { pendingDeleteGitProfile != nil },
                set: { if !$0 { pendingDeleteGitProfile = nil } }
            )
        ) {
            Button(OmniL10n.loc("取消"), role: .cancel) { pendingDeleteGitProfile = nil }
            Button(OmniL10n.loc("删除"), role: .destructive) {
                if let target = pendingDeleteGitProfile {
                    appState.removeGitIdentityProfile(id: target.id)
                    pendingDeleteGitProfile = nil
                }
            }
        } message: {
            Text(pendingDeleteGitProfile.map { "\($0.name) · \($0.userName) <\($0.userEmail)>" } ?? "")
        }
    }

    private var activeIsLoading: Bool {
        switch activeSection {
        case .services: return isLoading
        case .brew: return isLoadingBrew
        case .docker: return isLoadingDockerRes
        case .devEnv: return isLoadingDevEnv
        }
    }

    // MARK: - Section 0: Services

    private var servicesBody: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                OmniSegmentedControl(
                    options: [
                        (0, OmniL10n.locf("全部 (%@)", "\(services.count)")),
                        (1, "Homebrew"),
                        (2, appState.t("Docker 容器", "Docker"))
                    ],
                    selection: $providerFilter
                )
                OmniSearchField(placeholder: appState.t("筛选服务名、镜像或端口…", "Filter services, images, or ports…"), text: $query)
                    .frame(maxWidth: 280)
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            Divider().opacity(0.4)

            if filteredServices.isEmpty {
                OmniEmptyState(
                    icon: "server.rack",
                    title: services.isEmpty ? OmniL10n.loc("暂未发现本地后台服务或容器") : OmniL10n.loc("无匹配服务"),
                    subtitle: OmniL10n.loc("自动探测本机 `brew services`（MySQL / Redis / Postgres / Nginx）与 Docker / OrbStack / Podman 容器，支持一键启停与终端接入")
                )
            } else {
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(filteredServices) { svc in
                            serviceRowCard(svc)
                        }
                    }
                    .padding(14)
                }
            }
        }
    }

    private func serviceRowCard(_ svc: LocalManagedService) -> some View {
        let shortID = svc.provider == .docker ? String(svc.id.dropFirst("docker:".count).prefix(12)) : ""
        let stat = shortID.isEmpty ? nil : dockerStats[shortID]
        return OmniCard(padding: 12) {
            HStack(spacing: 12) {
                Circle()
                    .fill(svc.isRunning ? Color.green : Color.secondary.opacity(0.45))
                    .frame(width: 9, height: 9)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(svc.name)
                            .font(.system(size: 13.5, weight: .semibold))
                        OmniBadge(
                            text: svc.provider.rawValue,
                            color: svc.provider == .homebrew ? .orange : .cyan
                        )
                        OmniBadge(
                            text: svc.status,
                            color: svc.isRunning ? .green : .secondary
                        )
                        if let stat {
                            OmniBadge(text: "CPU \(stat.cpuPercent) · \(stat.memUsage)", color: .blue)
                        }
                    }
                    HStack(spacing: 10) {
                        if !svc.detail.isEmpty {
                            Text(svc.detail)
                                .font(OmniFont.caption)
                                .foregroundStyle(.secondary)
                        }
                        if !svc.ports.isEmpty {
                            Text(svc.ports)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.cyan)
                        }
                    }
                }

                Spacer()

                if svc.provider == .docker && svc.isRunning {
                    OmniActionButton(title: "Shell", systemImage: "terminal", role: .secondary, height: 26) {
                        openDockerShell(containerName: svc.name)
                    }
                }

                if let hostPort = firstExposedPort(from: svc.ports) {
                    OmniActionButton(title: ":\(hostPort)", systemImage: "network", role: .secondary, height: 26) {
                        omniOpenTool?(.portManager, "\(hostPort)")
                    }
                    OmniActionButton(title: "API", systemImage: "paperplane", role: .secondary, height: 26) {
                        omniOpenTool?(.apiClient, "http://127.0.0.1:\(hostPort)")
                    }
                }

                OmniActionButton(title: OmniL10n.loc("日志"), systemImage: "doc.plaintext", role: .secondary, height: 26) {
                    openLogs(for: svc)
                }

                let isBusy = busyServiceIDs.contains(svc.id)
                if svc.isRunning {
                    OmniActionButton(title: isBusy ? "…" : OmniL10n.loc("重启"), role: .secondary, height: 26) {
                        perform(svc, action: "restart")
                    }
                    .disabled(isBusy)

                    OmniActionButton(title: OmniL10n.loc("停止"), role: .destructive, height: 26) {
                        perform(svc, action: "stop")
                    }
                    .disabled(isBusy)
                } else {
                    OmniActionButton(title: isBusy ? OmniL10n.loc("启动中…") : OmniL10n.loc("启动"), systemImage: "play.fill", role: .primary, height: 26) {
                        perform(svc, action: "start")
                    }
                    .disabled(isBusy)
                }
            }
        }
    }

    // MARK: - Section 1: Homebrew Manager

    private var brewManagerBody: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                OmniSegmentedControl(
                    options: BrewFilter.allCases.map { ($0, $0.title) },
                    selection: $brewFilter
                )
                OmniSearchField(placeholder: OmniL10n.loc("搜索 Formula / Cask 名称或说明…"), text: $brewQuery)
                    .frame(maxWidth: 240)
                Spacer()
                let brewActionLocked = !hasBrew || isLoadingBrew || isRunningBrewMaintenance || busyBrewID != nil
                let outdatedCount = brewPackages.filter(\.isOutdated).count
                if outdatedCount > 0 {
                    OmniActionButton(
                        title: OmniL10n.locf("全部更新 (%@)", "\(outdatedCount)"),
                        systemImage: "arrow.up.circle.fill",
                        role: .primary,
                        height: 26
                    ) {
                        runBrewMaintenance { await BrewManagerEngine.upgradeAllOutdated() }
                    }
                    .disabled(brewActionLocked)
                }
                OmniActionButton(title: "Doctor", systemImage: "stethoscope", role: .secondary, height: 26) {
                    runBrewReport(title: "brew doctor") { await BrewManagerEngine.runDoctor() }
                }
                .disabled(brewActionLocked)
                OmniActionButton(title: "Cleanup", systemImage: "bubbles.and.sparkles", role: .secondary, height: 26) {
                    runBrewMaintenance { await BrewManagerEngine.runCleanup(dryRun: false) }
                }
                .disabled(brewActionLocked)
                OmniActionButton(title: OmniL10n.loc("导出 Brewfile"), systemImage: "square.and.arrow.up", role: .secondary, height: 26) {
                    exportBrewfilePanel()
                }
                .disabled(brewActionLocked)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            Divider().opacity(0.4)

            if isLoadingBrew && brewPackages.isEmpty {
                ProgressView(OmniL10n.loc("正在读取 Homebrew 已安装列表…"))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if filteredBrewPackages.isEmpty {
                OmniEmptyState(
                    icon: "mug.fill",
                    title: hasBrew ? OmniL10n.loc("当前筛选条件下无软件包") : OmniL10n.loc("未检测到 Homebrew"),
                    subtitle: OmniL10n.loc("可在此查看手动安装的顶层工具、桌面 Cask、版本锁定状态，并一键执行升级、清理与 Brewfile 导出")
                )
            } else {
                ScrollView {
                    LazyVStack(spacing: 8) {
                        ForEach(filteredBrewPackages) { pkg in
                            OmniCard(padding: 11) {
                                HStack(spacing: 12) {
                                    Image(systemName: pkg.isCask ? "macwindow" : "shippingbox.fill")
                                        .font(.system(size: 14))
                                        .foregroundStyle(pkg.isCask ? .blue : .orange)
                                        .frame(width: 22)

                                    VStack(alignment: .leading, spacing: 3) {
                                        HStack(spacing: 6) {
                                            Text(pkg.fullName)
                                                .font(.system(size: 13, weight: .semibold))
                                            OmniBadge(text: pkg.version, color: .secondary)
                                            if pkg.isOutdated, let latest = pkg.latestVersion {
                                                OmniBadge(text: "→ \(latest)", color: .green)
                                            }
                                            if pkg.isPinned {
                                                OmniBadge(text: OmniL10n.loc("已锁定"), color: .orange)
                                            }
                                            if pkg.isLeaf && !pkg.isCask {
                                                OmniBadge(text: "Leaf", color: .indigo)
                                            }
                                        }
                                        if !pkg.desc.isEmpty {
                                            Text(pkg.desc)
                                                .font(.system(size: 11.5))
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                        }
                                    }

                                    Spacer()

                                    let isBusy = busyBrewID == pkg.id
                                    let anyBrewBusy = isBusy || busyBrewID != nil || isRunningBrewMaintenance
                                    if pkg.isOutdated {
                                        OmniActionButton(title: isBusy ? "…" : OmniL10n.loc("更新"), systemImage: "arrow.up.circle", role: .primary, height: 24) {
                                            performBrewAction(pkg) { await BrewManagerEngine.upgrade(item: pkg) }
                                        }
                                        .disabled(anyBrewBusy)
                                    }
                                    if !pkg.isCask {
                                        OmniActionButton(title: pkg.isPinned ? OmniL10n.loc("解锁") : OmniL10n.loc("锁定"), systemImage: pkg.isPinned ? "pin.slash" : "pin", role: .secondary, height: 24) {
                                            performBrewAction(pkg) { await BrewManagerEngine.togglePin(item: pkg) }
                                        }
                                        .disabled(anyBrewBusy)
                                    }
                                    OmniActionButton(title: OmniL10n.loc("卸载"), role: .destructive, height: 24) {
                                        brewUninstallTarget = pkg
                                    }
                                    .disabled(anyBrewBusy)
                                }
                            }
                        }
                    }
                    .padding(14)
                }
            }
        }
    }

    // MARK: - Section 2: Docker Images & Volumes

    private var dockerResourcesBody: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                OmniBadge(text: OmniL10n.locf("镜像 %@ 个", "\(dockerImages.count)"), color: .cyan)
                OmniBadge(text: OmniL10n.locf("数据卷 %@ 个", "\(dockerVolumes.count)"), color: .indigo)
                Spacer()
                OmniActionButton(
                    title: OmniL10n.loc("System Prune 清理悬空资源"),
                    systemImage: "trash.slash",
                    role: .destructive,
                    height: 26
                ) {
                    showDockerPruneConfirm = true
                }
                .disabled(!hasDocker || isLoadingDockerRes)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            Divider().opacity(0.4)

            if isLoadingDockerRes && dockerImages.isEmpty && dockerVolumes.isEmpty {
                ProgressView(OmniL10n.loc("正在读取 Docker 镜像与卷…"))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if dockerImages.isEmpty && dockerVolumes.isEmpty {
                OmniEmptyState(
                    icon: "shippingbox.circle",
                    title: hasDocker ? OmniL10n.loc("暂无本地 Docker 镜像或数据卷") : OmniL10n.loc("未检测到 Docker / OrbStack / Podman"),
                    subtitle: OmniL10n.loc("查看并清理不再需要的本地容器镜像、悬空构建层与持久化数据卷")
                )
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if !dockerImages.isEmpty {
                            Text(OmniL10n.loc("容器镜像 (Images)"))
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.secondary)
                            ForEach(dockerImages) { img in
                                OmniCard(padding: 10) {
                                    HStack(spacing: 10) {
                                        Image(systemName: "cube.box.fill")
                                            .foregroundStyle(img.isDangling ? .orange : .cyan)
                                        VStack(alignment: .leading, spacing: 2) {
                                            HStack(spacing: 6) {
                                                Text("\(img.repository):\(img.tag)")
                                                    .font(.system(size: 12.5, weight: .semibold))
                                                OmniBadge(text: img.size, color: .blue)
                                                if img.isDangling {
                                                    OmniBadge(text: OmniL10n.loc("悬空镜像"), color: .orange)
                                                }
                                            }
                                            Text("\(img.imageID) · \(img.createdSince)")
                                                .font(.system(size: 11, design: .monospaced))
                                                .foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        OmniActionButton(title: OmniL10n.loc("删除"), role: .destructive, height: 24) {
                                            dockerDeleteTarget = (true, img.removalTarget, "\(img.repository):\(img.tag)")
                                        }
                                    }
                                }
                            }
                        }

                        if !dockerVolumes.isEmpty {
                            Text(OmniL10n.loc("持久化卷 (Volumes)"))
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.secondary)
                                .padding(.top, 4)
                            ForEach(dockerVolumes) { vol in
                                OmniCard(padding: 10) {
                                    HStack(spacing: 10) {
                                        Image(systemName: "internaldrive.fill")
                                            .foregroundStyle(.indigo)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(vol.name)
                                                .font(.system(size: 12.5, weight: .semibold))
                                                .lineLimit(1)
                                            OmniBadge(text: vol.driver, color: .secondary)
                                        }
                                        Spacer()
                                        OmniActionButton(title: OmniL10n.loc("删除"), role: .destructive, height: 24) {
                                            dockerDeleteTarget = (false, vol.name, vol.name)
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .padding(14)
                }
            }
        }
    }

    // MARK: - Section 3: Developer Environment Hub

    private var devEnvBody: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if isLoadingDevEnv && devEnvSnapshot == nil {
                    ProgressView(OmniL10n.loc("正在扫描本地开发工具链、PATH 与 Git/SSH 环境…"))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 40)
                } else if let snap = devEnvSnapshot {
                    // Toolchains & Version Switcher
                    OmniCard {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Label(OmniL10n.loc("语言版本与工具链管理"), systemImage: "wrench.and.screwdriver.fill")
                                    .font(.system(size: 13.5, weight: .semibold))
                                Spacer()
                                OmniBadge(text: OmniL10n.locf("%@ 个已检测", "\(snap.toolchains.count)"), color: .indigo)
                            }
                            if snap.toolchains.isEmpty {
                                Text(OmniL10n.loc("未检测到 nvm / pyenv / rbenv / rustup / JDK / Go 等本地多版本目录"))
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                            } else {
                                ForEach(snap.toolchains) { tc in
                                    HStack(spacing: 10) {
                                        Image(systemName: tc.ecosystem.sfSymbol)
                                            .foregroundStyle(Color(hex: tc.ecosystem.accentHex))
                                            .frame(width: 20)
                                        VStack(alignment: .leading, spacing: 2) {
                                            HStack(spacing: 6) {
                                                Text("\(tc.ecosystem.rawValue) (\(tc.managerName))")
                                                    .font(.system(size: 12.5, weight: .semibold))
                                                if let active = tc.activeVersion {
                                                    OmniBadge(text: active, color: .green)
                                                }
                                            }
                                            let versionSummary = tc.installedVersions.prefix(4).joined(separator: ", ") + (tc.installedVersions.count > 4 ? "…" : "")
                                            Text(OmniL10n.locf("已装 %@ 个版本: %@", "\(tc.installedVersions.count)", versionSummary))
                                                .font(.system(size: 11))
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                        }
                                        Spacer()
                                        if tc.canSwitchDefault && !tc.installedVersions.isEmpty {
                                            let isSwitching = switchingToolchainID == tc.id
                                            Menu {
                                                ForEach(tc.installedVersions, id: \.self) { ver in
                                                    Button {
                                                        guard ver != tc.activeVersion else { return }
                                                        switchToolchainVersion(tc, version: ver)
                                                    } label: {
                                                        if ver == tc.activeVersion {
                                                            Label(ver, systemImage: "checkmark")
                                                        } else {
                                                            Text(ver)
                                                        }
                                                    }
                                                }
                                            } label: {
                                                Label(
                                                    isSwitching ? OmniL10n.loc("切换中…") : OmniL10n.loc("切换默认版本"),
                                                    systemImage: "arrow.left.arrow.right"
                                                )
                                                .font(.system(size: 11.5, weight: .medium))
                                                .padding(.horizontal, 9)
                                                .padding(.vertical, 5)
                                                .background(RoundedRectangle(cornerRadius: 7).fill(Color.accentColor.opacity(0.14)))
                                            }
                                            .menuStyle(.borderlessButton)
                                            .fixedSize()
                                            .disabled(switchingToolchainID != nil)
                                        } else if let hint = tc.switchHint, !hint.isEmpty {
                                            CopyActionButton(title: tc.ecosystem == .java ? "JAVA_HOME" : OmniL10n.loc("复制路径/提示"), valueToCopy: hint)
                                        }
                                    }
                                    .padding(.vertical, 4)
                                }
                            }
                        }
                    }

                    // PATH Health Doctor
                    OmniCard {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Label(OmniL10n.loc("PATH 环境变量体检"), systemImage: "stethoscope")
                                    .font(.system(size: 13.5, weight: .semibold))
                                Spacer()
                                if !snap.pathEntries.isEmpty {
                                    CopyActionButton(title: OmniL10n.loc("复制 PATH"), valueToCopy: snap.pathEntries.joined(separator: ":"))
                                }
                                OmniBadge(
                                    text: snap.pathIssues.isEmpty
                                        ? OmniL10n.loc("健康无冲突")
                                        : OmniL10n.locf("%@ 项异常", "\(snap.pathIssues.count)"),
                                    color: snap.pathIssues.isEmpty ? .green : .orange,
                                    showDot: true
                                )
                            }
                            if snap.pathIssues.isEmpty {
                                Text(OmniL10n.locf("已扫描 %@ 条 PATH 路径，未发现重复、失效目录或同名二进制遮蔽冲突。", "\(snap.pathEntries.count)"))
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.secondary)
                            } else {
                                let visibleIssues = showAllPathIssues ? snap.pathIssues : Array(snap.pathIssues.prefix(8))
                                ForEach(visibleIssues) { issue in
                                    HStack(spacing: 8) {
                                        OmniBadge(text: issue.kind.title, color: issue.kind == .shadowed ? .orange : .yellow)
                                        Text(issue.entry)
                                            .font(.system(size: 11.5, design: .monospaced))
                                            .lineLimit(1)
                                        Text(issue.detail)
                                            .font(.system(size: 11))
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                            .help(issue.detail)
                                        Spacer()
                                    }
                                }
                                if snap.pathIssues.count > 8 {
                                    Button {
                                        showAllPathIssues.toggle()
                                    } label: {
                                        Text(showAllPathIssues
                                            ? OmniL10n.loc("收起部分异常")
                                            : OmniL10n.locf("展开其余 %@ 项异常", "\(snap.pathIssues.count - 8)"))
                                            .font(.system(size: 11, weight: .medium))
                                            .foregroundStyle(Color.accentColor)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }

                    // Git Multi-Identity Switcher
                    OmniCard {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Label(OmniL10n.loc("Git 多身份切换"), systemImage: "person.2.badge.key.fill")
                                    .font(.system(size: 13.5, weight: .semibold))
                                Spacer()
                                if !snap.activeGitName.isEmpty || !snap.activeGitEmail.isEmpty {
                                    OmniBadge(text: "\(snap.activeGitName) <\(snap.activeGitEmail)>", color: .blue)
                                    if !snap.activeGitName.isEmpty && !snap.activeGitEmail.isEmpty
                                        && !appState.gitProfiles.contains(where: { $0.userName == snap.activeGitName && $0.userEmail == snap.activeGitEmail }) {
                                        OmniActionButton(title: OmniL10n.loc("保存当前身份"), systemImage: "bookmark.fill", role: .secondary, height: 22) {
                                            if appState.saveGitIdentityProfile(name: snap.activeGitName, userName: snap.activeGitName, userEmail: snap.activeGitEmail) {
                                                ToastHUDController.shared.show(
                                                    message: OmniL10n.locf("已保存 Git 身份：%@", snap.activeGitName),
                                                    symbol: "checkmark.circle.fill",
                                                    accent: .green
                                                )
                                            }
                                        }
                                    }
                                }
                            }

                            HStack(spacing: 8) {
                                OmniTextField(placeholder: OmniL10n.loc("身份名称（如 公司 / 个人）"), text: $newGitProfileName)
                                OmniTextField(placeholder: "user.name", text: $newGitUserName)
                                OmniTextField(placeholder: "user.email", text: $newGitEmail)
                                OmniActionButton(title: OmniL10n.loc("保存"), systemImage: "plus", role: .primary, height: 28) {
                                    let savedName = newGitProfileName.trimmingCharacters(in: .whitespacesAndNewlines)
                                    if appState.saveGitIdentityProfile(name: newGitProfileName, userName: newGitUserName, userEmail: newGitEmail) {
                                        newGitProfileName = ""
                                        newGitUserName = ""
                                        newGitEmail = ""
                                        ToastHUDController.shared.show(
                                            message: OmniL10n.locf("已保存 Git 身份：%@", savedName),
                                            symbol: "checkmark.circle.fill",
                                            accent: .green
                                        )
                                    }
                                }
                                .disabled(newGitProfileName.trimmingCharacters(in: .whitespaces).isEmpty
                                    || newGitUserName.trimmingCharacters(in: .whitespaces).isEmpty
                                    || newGitEmail.trimmingCharacters(in: .whitespaces).isEmpty)
                            }

                            ForEach(appState.gitProfiles) { prof in
                                let isActive = (prof.userName == snap.activeGitName && prof.userEmail == snap.activeGitEmail)
                                HStack(spacing: 8) {
                                    Text(prof.name)
                                        .font(.system(size: 12.5, weight: .semibold))
                                    Text("\(prof.userName) <\(prof.userEmail)>")
                                        .font(.system(size: 11.5, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    if isActive {
                                        OmniBadge(text: OmniL10n.loc("当前使用"), color: .green, showDot: true)
                                    } else {
                                        OmniActionButton(title: isApplyingGitProfile ? OmniL10n.loc("切换中…") : OmniL10n.loc("切换"), role: .secondary, height: 24) {
                                            applyGitProfile(prof)
                                        }
                                        .disabled(isApplyingGitProfile)
                                    }
                                    Button {
                                        pendingDeleteGitProfile = prof
                                    } label: {
                                        Image(systemName: "trash")
                                            .font(.system(size: 11))
                                            .foregroundStyle(.tertiary)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }

                    // SSH Hosts Quick Connect
                    OmniCard {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Label(OmniL10n.loc("SSH Config 主机快捷直连"), systemImage: "terminal.fill")
                                    .font(.system(size: 13.5, weight: .semibold))
                                Spacer()
                                OmniBadge(text: "\(snap.sshHosts.count)", color: .cyan)
                            }
                            if snap.sshHosts.isEmpty {
                                Text(OmniL10n.loc("未在 ~/.ssh/config 中发现具名 Host 别名"))
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.secondary)
                            } else {
                                LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), spacing: 8)], spacing: 8) {
                                    ForEach(snap.sshHosts, id: \.self) { alias in
                                        HStack(spacing: 6) {
                                            Image(systemName: "server.rack")
                                                .font(.system(size: 11))
                                                .foregroundStyle(.cyan)
                                            Text(alias)
                                                .font(.system(size: 12, design: .monospaced))
                                                .lineLimit(1)
                                            Spacer()
                                            OmniActionButton(title: OmniL10n.loc("连接"), systemImage: "terminal", role: .secondary, height: 22) {
                                                if let cmd = DevEnvironmentManagerEngine.sshTerminalCommand(forAlias: alias) {
                                                    openTerminalCommand(cmd)
                                                } else {
                                                    ToastHUDController.shared.show(
                                                        message: OmniL10n.loc("不支持直接启动包含特殊字符或通配符的 SSH 别名"),
                                                        symbol: "exclamationmark.triangle",
                                                        accent: .orange
                                                    )
                                                }
                                            }
                                        }
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .background(RoundedRectangle(cornerRadius: 8).fill(OmniPalette.subtleSurface(colorScheme)))
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .padding(14)
        }
    }

    // MARK: - Sheets & Helpers

    private func logViewerSheet(for svc: LocalManagedService) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Text(OmniL10n.locf("%@ 服务日志", svc.name))
                    .font(.system(size: 15, weight: .bold))
                OmniBadge(text: svc.provider.rawValue, color: svc.provider == .homebrew ? .orange : .cyan)
                Spacer()
                if appState.isAIReady && !serviceLogs.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    OmniActionButton(title: OmniL10n.loc("AI 诊断日志"), systemImage: "sparkles", role: .secondary, height: 26) {
                        let sample = String(serviceLogs.suffix(3000))
                        omniAskAI?(.explainError, OmniL10n.locf("请分析以下本地 %@ 服务「%@」的最近日志输出，排查错误、警告或启动失败原因：\n%@", svc.provider.rawValue, svc.name, sample))
                    }
                }
                OmniActionButton(title: isLoadingLogs ? OmniL10n.loc("读取中…") : OmniL10n.loc("刷新"), systemImage: "arrow.clockwise", role: .secondary, height: 26) {
                    openLogs(for: svc)
                }
                .disabled(isLoadingLogs)
                OmniActionButton(title: OmniL10n.loc("关闭"), role: .primary, height: 26) {
                    logTargetService = nil
                }
            }

            if isLoadingLogs {
                ProgressView(OmniL10n.loc("正在读取服务日志…"))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                OmniCodeViewer(title: svc.name, text: serviceLogs, language: .plain)
            }
        }
        .padding(16)
        .frame(width: 720, height: 480)
    }

    private func openLogs(for service: LocalManagedService) {
        logTargetService = service
        isLoadingLogs = true
        serviceLogs = ""
        DispatchQueue.global(qos: .userInitiated).async {
            let text = LocalServicesEngine.fetchServiceLogs(service, tailLines: 140)
            Task { @MainActor in
                if self.logTargetService?.id == service.id {
                    self.serviceLogs = text
                    self.isLoadingLogs = false
                }
            }
        }
    }

    private func openDockerShell(containerName: String) {
        guard let cmd = LocalServicesEngine.shellCommand(forContainerName: containerName) else { return }
        openTerminalCommand(cmd)
    }

    private func openTerminalCommand(_ cmd: String) {
        let script = "on run argv\nset cmd to item 1 of argv\ntell application \"Terminal\"\nactivate\ndo script cmd\nend tell\nend run"
        DispatchQueue.global(qos: .userInitiated).async {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            proc.arguments = ["-e", script, "--", cmd]
            proc.standardInput = FileHandle.nullDevice
            proc.standardOutput = FileHandle.nullDevice
            proc.standardError = FileHandle.nullDevice
            var ok = false
            if (try? proc.run()) != nil {
                proc.waitUntilExit()
                ok = (proc.terminationStatus == 0)
            }
            if !ok {
                Task { @MainActor in
                    self.appState.clipboardService.copyPlainText(
                        cmd,
                        toastMessage: OmniL10n.loc("打开终端失败（请检查「系统设置 → 隐私与安全性 → 自动化」权限），已复制命令到剪贴板")
                    )
                }
            }
        }
    }

    private func firstExposedPort(from rawPorts: String) -> Int? {
        let trimmed = rawPorts.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        for token in trimmed.components(separatedBy: CharacterSet(charactersIn: ", ")) {
            if let colon = token.lastIndex(of: ":") {
                let afterColon = token[token.index(after: colon)...]
                let digits = afterColon.prefix { $0.isNumber }
                if let port = Int(digits), (1...65535).contains(port) {
                    return port
                }
            }
        }
        return nil
    }

    private func reloadCurrentSection() {
        switch activeSection {
        case .services: reloadServices()
        case .brew: reloadBrewPackages()
        case .docker: reloadDockerResources()
        case .devEnv: reloadDevEnv()
        }
    }

    private func reloadDevEnv() {
        devEnvReloadGen &+= 1
        let gen = devEnvReloadGen
        isLoadingDevEnv = true
        DispatchQueue.global(qos: .userInitiated).async {
            let snap = DevEnvironmentManagerEngine.captureSnapshot()
            let brewAvail = ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"].contains { FileManager.default.isExecutableFile(atPath: $0) }
            let dockerAvail = ["/opt/homebrew/bin/docker", "/usr/local/bin/docker", "/Applications/Docker.app"].contains { FileManager.default.fileExists(atPath: $0) }
            Task { @MainActor in
                guard self.devEnvReloadGen == gen else { return }
                self.hasBrew = brewAvail
                self.hasDocker = dockerAvail
                self.devEnvSnapshot = snap
                self.isLoadingDevEnv = false
            }
        }
    }

    private func switchToolchainVersion(_ tc: DevToolchainInfo, version: String) {
        guard switchingToolchainID == nil else { return }
        switchingToolchainID = tc.id
        DispatchQueue.global(qos: .userInitiated).async {
            let res = DevEnvironmentManagerEngine.switchDefaultVersion(managerName: tc.managerName, version: version)
            Task { @MainActor in
                self.switchingToolchainID = nil
                let msg = (res.ok && tc.managerName.lowercased() != "rustup")
                    ? "\(res.message) · \(OmniL10n.loc("新终端窗口生效"))"
                    : res.message
                ToastHUDController.shared.show(
                    message: msg,
                    symbol: res.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill",
                    accent: res.ok ? .green : .red
                )
                self.reloadDevEnv()
            }
        }
    }

    private func applyGitProfile(_ prof: GitIdentityProfile) {
        guard !isApplyingGitProfile else { return }
        isApplyingGitProfile = true
        DispatchQueue.global(qos: .userInitiated).async {
            let res = DevEnvironmentManagerEngine.applyGitIdentity(
                name: prof.userName,
                email: prof.userEmail,
                signingKey: prof.signingKey
            )
            Task { @MainActor in
                self.isApplyingGitProfile = false
                ToastHUDController.shared.show(
                    message: res.message,
                    symbol: res.ok ? "person.badge.shield.checkmark.fill" : "exclamationmark.triangle.fill",
                    accent: res.ok ? .green : .red
                )
                self.reloadDevEnv()
            }
        }
    }

    private func reloadServices() {
        isLoading = true
        DispatchQueue.global(qos: .userInitiated).async {
            let res = LocalServicesEngine.refreshAllServices()
            let stats = res.hasDocker ? LocalServicesEngine.fetchDockerStats() : [:]
            Task { @MainActor in
                self.services = res.services
                self.hasBrew = res.hasBrew
                self.hasDocker = res.hasDocker
                self.dockerStats = stats
                self.isLoading = false
            }
        }
    }

    private func reloadBrewPackages() {
        isLoadingBrew = true
        Task {
            let snap = await BrewManagerEngine.loadInstalled()
            self.brewPackages = snap.packages
            self.hasBrew = snap.brewAvailable
            self.isLoadingBrew = false
            if let err = snap.errorMessage, !err.isEmpty {
                ToastHUDController.shared.show(message: err, symbol: "exclamationmark.triangle.fill", accent: .orange)
            }
        }
    }

    private func performBrewAction(_ pkg: BrewPackageItem, op: @escaping () async -> (ok: Bool, output: String)) {
        guard busyBrewID == nil, !isRunningBrewMaintenance else { return }
        busyBrewID = pkg.id
        Task {
            let res = await op()
            self.busyBrewID = nil
            ToastHUDController.shared.show(
                message: res.ok ? OmniL10n.locf("已完成：%@", pkg.fullName) : String(res.output.prefix(80)),
                symbol: res.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill",
                accent: res.ok ? .green : .red
            )
            self.reloadBrewPackages()
        }
    }

    private func performBrewUninstall(_ pkg: BrewPackageItem) {
        performBrewAction(pkg) { await BrewManagerEngine.uninstall(item: pkg) }
    }

    private func runBrewMaintenance(_ op: @escaping () async -> (ok: Bool, output: String)) {
        guard busyBrewID == nil, !isRunningBrewMaintenance else { return }
        isRunningBrewMaintenance = true
        Task {
            let res = await op()
            self.isRunningBrewMaintenance = false
            ToastHUDController.shared.show(
                message: res.ok ? OmniL10n.loc("Homebrew 维护操作已完成") : String(res.output.prefix(80)),
                symbol: res.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill",
                accent: res.ok ? .green : .red
            )
            self.reloadBrewPackages()
        }
    }

    private func runBrewReport(title: String, _ op: @escaping () async -> (ok: Bool, output: String)) {
        guard busyBrewID == nil, !isRunningBrewMaintenance else { return }
        isRunningBrewMaintenance = true
        Task {
            let res = await op()
            self.isRunningBrewMaintenance = false
            self.commandOutputTitle = title
            self.commandOutputBody = res.output
            self.showCommandOutputSheet = true
        }
    }

    private func exportBrewfilePanel() {
        guard busyBrewID == nil, !isRunningBrewMaintenance else { return }
        isRunningBrewMaintenance = true
        Task {
            let res = await BrewManagerEngine.exportBrewfile()
            self.isRunningBrewMaintenance = false
            guard res.ok else {
                ToastHUDController.shared.show(message: String(res.content.prefix(80)), symbol: "exclamationmark.triangle.fill", accent: .red)
                return
            }
            let panel = NSSavePanel()
            panel.nameFieldStringValue = "Brewfile"
            panel.canCreateDirectories = true
            if panel.runModal() == .OK, let url = panel.url {
                do {
                    try Data(res.content.utf8).write(to: url, options: .atomic)
                    ToastHUDController.shared.show(message: OmniL10n.locf("已导出 Brewfile 至 %@", url.lastPathComponent), symbol: "square.and.arrow.down", accent: .green)
                } catch {
                    ToastHUDController.shared.show(message: String(error.localizedDescription.prefix(80)), symbol: "exclamationmark.triangle.fill", accent: .red)
                }
            }
        }
    }

    private func reloadDockerResources() {
        isLoadingDockerRes = true
        DispatchQueue.global(qos: .userInitiated).async {
            let hasD = LocalServicesEngine.discoverDockerExecutable() != nil
            let imgs = hasD ? LocalServicesEngine.fetchDockerImages() : []
            let vols = hasD ? LocalServicesEngine.fetchDockerVolumes() : []
            Task { @MainActor in
                self.hasDocker = hasD
                self.dockerImages = imgs
                self.dockerVolumes = vols
                self.isLoadingDockerRes = false
            }
        }
    }

    private func runDockerPrune() {
        isLoadingDockerRes = true
        DispatchQueue.global(qos: .userInitiated).async {
            let res = LocalServicesEngine.pruneDockerSystem()
            Task { @MainActor in
                ToastHUDController.shared.show(
                    message: res.ok ? OmniL10n.loc("Docker 悬空资源清理完成") : String(res.message.prefix(80)),
                    symbol: res.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill",
                    accent: res.ok ? .green : .red
                )
                self.reloadDockerResources()
            }
        }
    }

    private func performDockerDelete(isImage: Bool, id: String) {
        isLoadingDockerRes = true
        DispatchQueue.global(qos: .userInitiated).async {
            let res = isImage
                ? LocalServicesEngine.removeDockerImage(imageRefOrID: id)
                : LocalServicesEngine.removeDockerVolume(name: id)
            Task { @MainActor in
                ToastHUDController.shared.show(
                    message: res.ok ? OmniL10n.loc("已删除 Docker 资源") : String(res.message.prefix(80)),
                    symbol: res.ok ? "trash.fill" : "exclamationmark.triangle.fill",
                    accent: res.ok ? .green : .red
                )
                self.reloadDockerResources()
            }
        }
    }

    private func perform(_ service: LocalManagedService, action: String) {
        guard !busyServiceIDs.contains(service.id) else { return }
        busyServiceIDs.insert(service.id)
        DispatchQueue.global(qos: .userInitiated).async {
            let res = LocalServicesEngine.controlService(service, action: action)
            let refreshed = LocalServicesEngine.refreshAllServices()
            let stats = refreshed.hasDocker ? LocalServicesEngine.fetchDockerStats() : [:]
            Task { @MainActor in
                self.busyServiceIDs.remove(service.id)
                self.services = refreshed.services
                self.dockerStats = stats
                ToastHUDController.shared.show(
                    message: res.ok ? OmniL10n.locf("%@ 已执行 %@", "\(service.name)", "\(action)") : OmniL10n.locf("操作失败：%@", "\(res.message.prefix(60))"),
                    symbol: res.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill",
                    accent: res.ok ? .green : .red
                )
            }
        }
    }
}
