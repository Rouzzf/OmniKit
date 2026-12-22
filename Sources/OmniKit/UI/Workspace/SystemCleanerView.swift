import AppKit
import OmniKitCore
import SwiftUI

struct SystemCleanerView: View {
    @Environment(\.omniOpenTool) private var omniOpenTool
    @Environment(\.omniAskAI) private var omniAskAI
    private enum CleanerTab: Int, CaseIterable {
        case systemCaches = 0
        case devRuntimes = 1
        case projectJunk = 2
        case largeFiles = 3
        case launchAgents = 4

        var title: String {
            switch self {
            case .systemCaches: return OmniL10n.loc("系统与缓存")
            case .devRuntimes: return OmniL10n.loc("多版本开发环境")
            case .projectJunk: return OmniL10n.loc("项目构建垃圾")
            case .largeFiles: return OmniL10n.loc("大文件清理")
            case .launchAgents: return OmniL10n.loc("自启项体检")
            }
        }
    }

    let appState: AppState

    @State private var activeTab: CleanerTab = .systemCaches

    // Tab 0: System & Package Caches
    @State private var categories: [CleanableCategory] = []
    @State private var expandedCategoryIDs: Set<String> = []
    @State private var showAllSubItemCategoryIDs: Set<String> = []
    @State private var isScanningCaches = false
    @State private var isCleaningCaches = false
    @State private var cacheScanGen = 0
    @State private var showCacheConfirm = false

    // Tab 1: Dev Multi-Version Runtimes
    @State private var runtimes: [DevRuntimeItem] = []
    @State private var selectedEcosystem: DevEcosystem? = nil
    @State private var isScanningRuntimes = false
    @State private var isCleaningRuntimes = false
    @State private var runtimeScanGen = 0
    @State private var showRuntimeConfirm = false
    @State private var pendingAdminJVMPaths: [String] = []
    @State private var showAdminJVMAlert = false

    // Tab 2: Project Junk
    @State private var projectRoots: [URL] = DevEnvironmentCleanerEngine.defaultProjectRoots()
    @State private var projectJunk: [ProjectJunkItem] = []
    @State private var isScanningJunk = false
    @State private var isCleaningJunk = false
    @State private var junkScanGen = 0
    @State private var showJunkConfirm = false

    // Tab 3: Large Files
    @State private var largeFileRoots: [URL] = DevEnvironmentCleanerEngine.defaultLargeFileRoots()
    @State private var largeFiles: [LargeFileItem] = []
    @State private var minLargeMB: Int = 100
    @State private var isScanningLarge = false
    @State private var isCleaningLarge = false
    @State private var largeScanGen = 0
    @State private var showLargeConfirm = false

    // Tab 4: LaunchAgents
    @State private var launchAgents: [LaunchAgentEntry] = []
    @State private var isScanningAgents = false
    @State private var agentScanGen: UInt64 = 0
    @State private var agentToTrash: LaunchAgentEntry? = nil

    private var selectedCacheBytes: UInt64 {
        categories.filter(\.isSelected).reduce(0) { acc, cat in
            if cat.subItems.isEmpty {
                return acc + cat.totalBytes
            }
            return acc + cat.subItems.filter(\.isSelected).reduce(0) { $0 + $1.sizeBytes }
        }
    }

    private var totalScannedCacheBytes: UInt64 {
        categories.reduce(0) { $0 + $1.totalBytes }
    }

    private var filteredRuntimes: [DevRuntimeItem] {
        guard let selectedEcosystem else { return runtimes }
        return runtimes.filter { $0.ecosystem == selectedEcosystem }
    }

    private var selectedRuntimeBytes: UInt64 {
        runtimes.filter(\.isSelected).reduce(0) { $0 + $1.sizeBytes }
    }

    private var selectedJunkBytes: UInt64 {
        projectJunk.filter(\.isSelected).reduce(0) { $0 + $1.sizeBytes }
    }

    private var selectedLargeBytes: UInt64 {
        largeFiles.filter(\.isSelected).reduce(0) { $0 + $1.sizeBytes }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                OmniSegmentedControl(
                    options: CleanerTab.allCases.map { ($0, $0.title) },
                    selection: $activeTab
                )
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            Divider().opacity(0.5)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    switch activeTab {
                    case .systemCaches: systemCachesContent
                    case .devRuntimes: devRuntimesContent
                    case .projectJunk: projectJunkContent
                    case .largeFiles: largeFilesContent
                    case .launchAgents: launchAgentsContent
                    }
                }
                .padding(16)
            }
        }
        .task {
            if categories.isEmpty { scanCachesNow() }
        }
        .onChange(of: activeTab) { _, tab in
            switch tab {
            case .systemCaches:
                if categories.isEmpty && !isScanningCaches { scanCachesNow() }
            case .devRuntimes:
                if runtimes.isEmpty && !isScanningRuntimes { scanRuntimesNow() }
            case .projectJunk:
                if projectJunk.isEmpty && !isScanningJunk { scanJunkNow() }
            case .largeFiles:
                if largeFiles.isEmpty && !isScanningLarge { scanLargeFilesNow() }
            case .launchAgents:
                if launchAgents.isEmpty && !isScanningAgents { scanLaunchAgentsNow() }
            }
        }
        .alert(appState.t("确认清理所选缓存？", "Clean Selected Caches?"), isPresented: $showCacheConfirm) {
            Button(appState.t("取消", "Cancel"), role: .cancel) {}
            Button(appState.t("永久清理", "Clean Permanently"), role: .destructive) { runCacheClean() }
        } message: {
            let hasRisk = categories.contains { $0.isSelected && ($0.safetyLevel == .caution || $0.safetyLevel == .irreversible) }
            Text(hasRisk
                ? OmniL10n.locf("⚠️ 所选包含需谨慎或不可逆分类（如废纸篓/系统数据），将直接永久清理不可恢复！预计释放 %@。", "\(SystemMetricsFormatter.formatBytes(selectedCacheBytes))")
                : OmniL10n.locf("将直接清理所选安全缓存条目（正在被占用或受保护文件自动跳过），预计释放 %@。", "\(SystemMetricsFormatter.formatBytes(selectedCacheBytes))"))
        }
        .alert(appState.t("确认移除选中的多版本环境？", "Remove Selected Runtimes?"), isPresented: $showRuntimeConfirm) {
            Button(appState.t("取消", "Cancel"), role: .cancel) {}
            Button(appState.t("移至废纸篓", "Move to Trash"), role: .destructive) { runRuntimeClean() }
        } message: {
            let count = runtimes.filter(\.isSelected).count
            Text(OmniL10n.locf("将把勾选的 %@ 个版本目录移至废纸篓，预计释放 %@。当前标有「当前默认」的环境建议谨慎保留。", "\(count)", "\(SystemMetricsFormatter.formatBytes(selectedRuntimeBytes))"))
        }
        .alert(appState.t("确认清理项目构建产物？", "Remove Project Artifacts?"), isPresented: $showJunkConfirm) {
            Button(appState.t("取消", "Cancel"), role: .cancel) {}
            Button(appState.t("移至废纸篓", "Move to Trash"), role: .destructive) { runJunkClean() }
        } message: {
            let count = projectJunk.filter(\.isSelected).count
            Text(OmniL10n.locf("将把勾选的 %@ 个 node_modules / target / .build 等构建目录移至废纸篓（释放 %@），后续可随时重新 install/build。", "\(count)", "\(SystemMetricsFormatter.formatBytes(selectedJunkBytes))"))
        }
        .alert(appState.t("确认清理选中的大文件？", "Remove Selected Large Files?"), isPresented: $showLargeConfirm) {
            Button(appState.t("取消", "Cancel"), role: .cancel) {}
            Button(appState.t("移至废纸篓", "Move to Trash"), role: .destructive) { runLargeClean() }
        } message: {
            let count = largeFiles.filter(\.isSelected).count
            Text(OmniL10n.locf("将把勾选的 %@ 个大文件移至废纸篓，预计释放 %@。", "\(count)", "\(SystemMetricsFormatter.formatBytes(selectedLargeBytes))"))
        }
        .alert(appState.t("需要管理员权限移除 /Library 系统 JDK", "Admin Required for /Library JDK"), isPresented: $showAdminJVMAlert) {
            Button(appState.t("跳过系统目录", "Skip"), role: .cancel) { pendingAdminJVMPaths = [] }
            Button(appState.t("授权移除", "Authorize & Delete"), role: .destructive) {
                let paths = pendingAdminJVMPaths
                pendingAdminJVMPaths = []
                Task {
                    let ok = await AppUninstallerEngine.removePrivilegedPaths(paths)
                    ToastHUDController.shared.show(
                        message: ok ? appState.t("已移除系统 JDK", "System JDK removed") : appState.t("未获得管理员授权", "Authorization denied"),
                        symbol: ok ? "checkmark.shield.fill" : "exclamationmark.triangle",
                        accent: ok ? .green : .orange
                    )
                    scanRuntimesNow()
                }
            }
        } message: {
            Text(OmniL10n.locf("有 %@ 个系统级 JDK 位于 /Library/Java/JavaVirtualMachines，需要管理员授权后方可移除。", "\(pendingAdminJVMPaths.count)"))
        }
    }

    // MARK: - Tab 0: System & Package Caches

    @ViewBuilder
    private var systemCachesContent: some View {
        HStack(spacing: 8) {
            OmniBadge(text: OmniL10n.locf("%@ 项分类（含浏览器与 13 种包管理缓存）", "\(categories.count)"), color: .green, showDot: true)
                .fixedSize()
            Spacer(minLength: 4)
            let actionsRow = HStack(spacing: 6) {
                if appState.isAIReady && !categories.isEmpty {
                    OmniActionButton(title: OmniL10n.loc("AI 清理方案"), systemImage: "sparkles", role: .secondary, height: 26) {
                        let summary = categories.filter { $0.totalBytes > 0 }.map {
                            "- \(OmniL10n.loc($0.name)) [\(OmniL10n.loc($0.safetyTag))]: \(SystemMetricsFormatter.formatBytes($0.totalBytes))"
                        }.joined(separator: "\n")
                        omniAskAI?(.summarize, OmniL10n.locf("请分析以下 macOS 扫描到的缓存与空间分类，给出推荐优先安全清理的顺序与注意事项：\n%@", summary))
                    }
                    .fixedSize()
                }
                OmniActionButton(title: OmniL10n.loc("仅选安全项"), role: .secondary, height: 26) {
                    setSafeCategoriesSelected()
                }
                .fixedSize()
                OmniActionButton(title: OmniL10n.loc("全选"), role: .secondary, height: 26) {
                    setAllCategoriesSelected(true)
                }
                .fixedSize()
                OmniActionButton(title: OmniL10n.loc("全不选"), role: .secondary, height: 26) {
                    setAllCategoriesSelected(false)
                }
                .fixedSize()
                OmniActionButton(title: isScanningCaches ? OmniL10n.loc("扫描中…") : OmniL10n.loc("重新扫描"), systemImage: "arrow.clockwise", role: .secondary, height: 26) {
                    scanCachesNow()
                }
                .disabled(isScanningCaches)
                .fixedSize()
            }
            ViewThatFits(in: .horizontal) {
                actionsRow
                ScrollView(.horizontal, showsIndicators: false) {
                    actionsRow
                }
            }
        }

        OmniCard(padding: 18) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(OmniL10n.loc("当前选中可释放空间"))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                        Text(SystemMetricsFormatter.formatBytes(selectedCacheBytes))
                            .font(.system(size: 28, weight: .bold, design: .rounded))
                            .foregroundStyle(.green)
                            .monospacedDigit()
                    }
                    Spacer()
                    let hasRiskySelection = categories.contains {
                        $0.isSelected && ($0.safetyLevel == .caution || $0.safetyLevel == .irreversible)
                    }
                    OmniActionButton(
                        title: isCleaningCaches
                            ? OmniL10n.loc("清理中…")
                            : (hasRiskySelection ? OmniL10n.loc("谨慎清理选中项") : OmniL10n.loc("安全清理选中项")),
                        systemImage: hasRiskySelection ? "exclamationmark.triangle.fill" : "trash.fill",
                        role: hasRiskySelection ? .destructive : .primary
                    ) {
                        showCacheConfirm = true
                    }
                    .disabled(isScanningCaches || isCleaningCaches || selectedCacheBytes == 0)
                }

                if totalScannedCacheBytes > 0 {
                    OmniStackedBar(
                        segments: categories.map { cat in
                            OmniStackedSegment(
                                label: cat.name,
                                value: Double(cat.totalBytes),
                                color: Color(hex: cat.accentHex)
                            )
                        },
                        height: 10
                    )
                }
            }
        }

        if isScanningCaches && categories.isEmpty {
            ProgressView(OmniL10n.loc("正在计算缓存目录大小…"))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 40)
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 340, maximum: 520), spacing: 12)], spacing: 12) {
                ForEach($categories) { $cat in
                    let isExpanded = expandedCategoryIDs.contains(cat.id)
                    let showAllSubs = showAllSubItemCategoryIDs.contains(cat.id)
                    let visibleSubs = Array(cat.subItems.prefix(showAllSubs ? cat.subItems.count : 15))
                    let parentToggle = Binding<Bool>(
                        get: { cat.isSelected },
                        set: { newVal in
                            cat.isSelected = newVal
                            for subIdx in cat.subItems.indices {
                                cat.subItems[subIdx].isSelected = newVal
                            }
                        }
                    )
                    OmniCard(padding: 14) {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 12) {
                                Toggle("", isOn: parentToggle)
                                    .labelsHidden()
                                    .toggleStyle(.checkbox)

                                ZStack {
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(Color(hex: cat.accentHex).opacity(0.16))
                                        .frame(width: 38, height: 38)
                                    Image(systemName: cat.sfSymbol)
                                        .font(.system(size: 16, weight: .semibold))
                                        .foregroundStyle(Color(hex: cat.accentHex))
                                }

                                VStack(alignment: .leading, spacing: 2.5) {
                                    HStack(spacing: 6) {
                                        Text(OmniL10n.loc(cat.name))
                                            .font(.system(size: 14, weight: .semibold))
                                        OmniBadge(
                                            text: OmniL10n.loc(cat.safetyTag),
                                            color: Self.safetyColor(for: cat.safetyLevel)
                                        )
                                    }
                                    Text(OmniL10n.loc(cat.subtitle))
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                    Text(OmniL10n.locf("%@ 个条目", "\(cat.itemCount)"))
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(.tertiary)
                                        .monospacedDigit()
                                }

                                Spacer()

                                VStack(alignment: .trailing, spacing: 5) {
                                    Text(SystemMetricsFormatter.formatBytes(cat.totalBytes))
                                        .font(.system(size: 14.5, weight: .bold, design: .rounded))
                                        .monospacedDigit()

                                    HStack(spacing: 8) {
                                        if !cat.subItems.isEmpty {
                                            Button(isExpanded ? OmniL10n.loc("收起明细") : OmniL10n.loc("展开明细")) {
                                                if isExpanded {
                                                    expandedCategoryIDs.remove(cat.id)
                                                } else {
                                                    expandedCategoryIDs.insert(cat.id)
                                                }
                                            }
                                            .buttonStyle(.plain)
                                            .font(.system(size: 11))
                                            .foregroundStyle(Color.accentColor)
                                        }
                                        if let firstExisting = cat.paths.first(where: { FileManager.default.fileExists(atPath: $0.path) }) {
                                            Button(OmniL10n.loc("访达")) {
                                                NSWorkspace.shared.activateFileViewerSelecting([firstExisting])
                                            }
                                            .buttonStyle(.plain)
                                            .font(.system(size: 11))
                                            .foregroundStyle(.secondary)
                                        }
                                    }
                                }
                            }

                            if isExpanded && !cat.subItems.isEmpty {
                                Divider().opacity(0.4)
                                VStack(alignment: .leading, spacing: 4) {
                                    ForEach(visibleSubs) { sub in
                                        let subToggle = Binding<Bool>(
                                            get: { sub.isSelected },
                                            set: { newVal in
                                                if let idx = cat.subItems.firstIndex(where: { $0.id == sub.id }) {
                                                    cat.subItems[idx].isSelected = newVal
                                                    cat.isSelected = cat.subItems.contains(where: \.isSelected)
                                                }
                                            }
                                        )
                                        HStack(spacing: 8) {
                                            Toggle("", isOn: subToggle)
                                                .labelsHidden()
                                                .toggleStyle(.checkbox)
                                            Text(sub.name)
                                                .font(.system(size: 11.5))
                                                .lineLimit(1)
                                            Spacer()
                                            Text(SystemMetricsFormatter.formatBytes(sub.sizeBytes))
                                                .font(.system(size: 11, design: .monospaced))
                                                .foregroundStyle(.secondary)
                                        }
                                    }

                                    if cat.subItems.count > 15 {
                                        Button(showAllSubs ? OmniL10n.loc("仅显示前 15 项") : OmniL10n.locf("展开其余 %@ 项（共 %@ 项）", "\(cat.subItems.count - 15)", "\(cat.subItems.count)")) {
                                            if showAllSubs {
                                                showAllSubItemCategoryIDs.remove(cat.id)
                                            } else {
                                                showAllSubItemCategoryIDs.insert(cat.id)
                                            }
                                        }
                                        .buttonStyle(.plain)
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundStyle(Color.accentColor)
                                        .padding(.top, 2)
                                    }
                                }
                                .padding(.leading, 18)
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Tab 1: Dev Multi-Version Runtimes

    @ViewBuilder
    private var devRuntimesContent: some View {
        OmniCard(padding: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(OmniL10n.loc("已勾选多版本环境可释放空间"))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    Text(SystemMetricsFormatter.formatBytes(selectedRuntimeBytes))
                        .font(.system(size: 26, weight: .bold, design: .rounded))
                        .foregroundStyle(.orange)
                        .monospacedDigit()
                    Text(OmniL10n.loc("自动识别 nvm / fnm / Volta / mise / asdf / pyenv / uv / Conda / SDKMAN / JVM / Go / Rust / rbenv / Android NDK / Xcode 模拟器 / Brew 旧版"))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                OmniActionButton(title: isScanningRuntimes ? OmniL10n.loc("扫描中…") : OmniL10n.loc("重新扫描"), systemImage: "arrow.clockwise", role: .secondary) {
                    scanRuntimesNow()
                }
                .disabled(isScanningRuntimes)

                OmniActionButton(title: isCleaningRuntimes ? OmniL10n.loc("清理中…") : OmniL10n.loc("移至废纸篓"), systemImage: "trash.fill", role: .destructive) {
                    showRuntimeConfirm = true
                }
                .disabled(isScanningRuntimes || isCleaningRuntimes || runtimes.allSatisfy { !$0.isSelected })
            }
        }

        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                Button {
                    selectedEcosystem = nil
                } label: {
                    OmniBadge(text: OmniL10n.locf("全部 (%@)", "\(runtimes.count)"), color: selectedEcosystem == nil ? .accentColor : .secondary)
                }
                .buttonStyle(.plain)

                ForEach(DevEcosystem.allCases) { eco in
                    let count = runtimes.filter { $0.ecosystem == eco }.count
                    if count > 0 {
                        Button {
                            selectedEcosystem = eco
                        } label: {
                            OmniBadge(
                                text: "\(eco.rawValue) (\(count))",
                                color: selectedEcosystem == eco ? Color(hex: eco.accentHex) : .secondary
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }

        if isScanningRuntimes {
            ProgressView(OmniL10n.loc("正在扫描多版本开发环境、SDK 与模拟器…"))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 40)
        } else if filteredRuntimes.isEmpty {
            OmniEmptyState(
                icon: "cpu",
                title: OmniL10n.loc("未检测到冗余多版本环境"),
                subtitle: OmniL10n.loc("已支持扫描 nvm、pyenv、SDKMAN、rustup、Android NDK、Xcode 模拟器、Homebrew 多版本等")
            )
        } else {
            LazyVStack(spacing: 6) {
                ForEach(filteredRuntimes) { item in
                    runtimeRow(item)
                }
            }
        }
    }

    private func runtimeRow(_ item: DevRuntimeItem) -> some View {
        let binding = Binding<Bool>(
            get: { runtimes.first(where: { $0.id == item.id })?.isSelected ?? false },
            set: { newVal in
                if let idx = runtimes.firstIndex(where: { $0.id == item.id }) {
                    runtimes[idx].isSelected = newVal
                }
            }
        )
        return OmniCard(padding: 11, cornerRadius: 10) {
            HStack(spacing: 10) {
                Toggle("", isOn: binding)
                    .labelsHidden()
                    .toggleStyle(.checkbox)

                Image(systemName: item.ecosystem.sfSymbol)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color(hex: item.ecosystem.accentHex))
                    .frame(width: 24)

                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(item.displayName)
                            .font(.system(size: 13, weight: .semibold))
                        OmniBadge(text: item.manager, color: Color(hex: item.ecosystem.accentHex))
                        if item.isActiveOrDefault {
                            OmniBadge(text: OmniL10n.loc("当前默认"), color: .green, showDot: true)
                        }
                        if item.requiresAdmin {
                            OmniBadge(text: OmniL10n.loc("需管理员"), color: .orange)
                        }
                    }
                    Text(item.path.path)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Spacer()

                Text(SystemMetricsFormatter.formatBytes(item.sizeBytes))
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .monospacedDigit()

                if !item.uninstallHint.isEmpty {
                    CopyActionButton(title: OmniL10n.loc("命令"), valueToCopy: item.uninstallHint, toastMessage: OmniL10n.locf("已复制卸载命令：%@", "\(item.uninstallHint)"))
                }
                if appState.isAIReady {
                    Button {
                        omniAskAI?(
                            .ask,
                            OmniL10n.locf("请评估以下本地多版本开发环境是否可以安全卸载，或用哪条工具链命令卸载最干净：\n工具：%@ (%@)\n路径：%@\n占用：%@", item.displayName, item.manager, item.path.path, SystemMetricsFormatter.formatBytes(item.sizeBytes))
                        )
                    } label: {
                        Image(systemName: "sparkles")
                            .font(.system(size: 12))
                            .foregroundStyle(Color.accentColor)
                    }
                    .buttonStyle(.plain)
                    .help(OmniL10n.loc("AI 评估是否可安全删除"))
                }
                Button {
                    NSWorkspace.shared.activateFileViewerSelecting([item.path])
                } label: {
                    Image(systemName: "folder")
                        .font(.system(size: 12))
                }
                .buttonStyle(.plain)
                .help(OmniL10n.loc("在访达显示"))
            }
        }
    }

    // MARK: - Tab 2: Project Build Junk

    @ViewBuilder
    private var projectJunkContent: some View {
        OmniCard(padding: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(OmniL10n.loc("已勾选构建产物可释放空间"))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    Text(SystemMetricsFormatter.formatBytes(selectedJunkBytes))
                        .font(.system(size: 26, weight: .bold, design: .rounded))
                        .foregroundStyle(.blue)
                        .monospacedDigit()
                    Text(OmniL10n.locf("扫描目录：%@（支持 node_modules / target / .build / Pods / .venv / .next）", "\(projectRoots.map(\.lastPathComponent).joined(separator: "、"))"))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                Spacer()
                OmniActionButton(title: OmniL10n.loc("添加扫描目录"), systemImage: "folder.badge.plus", role: .secondary) {
                    pickFolder { url in
                        if !projectRoots.contains(url) { projectRoots.append(url) }
                        scanJunkNow()
                    }
                }
                OmniActionButton(title: isScanningJunk ? OmniL10n.loc("扫描中…") : OmniL10n.loc("重新扫描"), systemImage: "arrow.clockwise", role: .secondary) {
                    scanJunkNow()
                }
                .disabled(isScanningJunk)

                OmniActionButton(title: isCleaningJunk ? OmniL10n.loc("清理中…") : OmniL10n.loc("移至废纸篓"), systemImage: "trash.fill", role: .destructive) {
                    showJunkConfirm = true
                }
                .disabled(isScanningJunk || isCleaningJunk || projectJunk.allSatisfy { !$0.isSelected })
            }
        }

        if isScanningJunk {
            ProgressView(OmniL10n.loc("正在递归扫描本地项目构建目录（node_modules / target / .build / Pods）…"))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 40)
        } else if projectJunk.isEmpty {
            OmniEmptyState(
                icon: "folder.badge.minus",
                title: OmniL10n.loc("未发现可清理的构建目录"),
                subtitle: OmniL10n.loc("可点击右上角「添加扫描目录」指定你的代码工作区文件夹")
            )
        } else {
            HStack(spacing: 8) {
                Text(OmniL10n.locf("发现 %@ 个构建目录", "\(projectJunk.count)"))
                    .font(OmniFont.secondaryMedium)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 8)
                ViewThatFits(in: .horizontal) {
                    projectJunkHeaderButtons
                    ScrollView(.horizontal, showsIndicators: false) {
                        projectJunkHeaderButtons
                    }
                }
            }
            LazyVStack(spacing: 6) {
                ForEach($projectJunk) { $item in
                    OmniCard(padding: 11, cornerRadius: 10) {
                        HStack(spacing: 10) {
                            Toggle("", isOn: $item.isSelected)
                                .labelsHidden()
                                .toggleStyle(.checkbox)

                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(item.projectName)
                                        .font(.system(size: 13, weight: .semibold))
                                        .lineLimit(1)
                                        .truncationMode(.tail)
                                    OmniBadge(text: item.artifactKind, color: .blue)
                                    OmniBadge(
                                        text: item.daysSinceModified == 0 ? OmniL10n.loc("今天修改") : OmniL10n.locf("%@ 天前", "\(item.daysSinceModified)"),
                                        color: item.daysSinceModified >= 30 ? .orange : .secondary
                                    )
                                    if let gitDays = item.gitDaysSinceCommit {
                                        OmniBadge(
                                            text: gitDays == 0 ? OmniL10n.loc("Git 今日提交") : OmniL10n.locf("Git %@ 天未提交", "\(gitDays)"),
                                            color: gitDays >= 30 ? .red : .green
                                        )
                                    }
                                }
                                Text(item.path.path)
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(.tertiary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            Spacer()
                            Text(SystemMetricsFormatter.formatBytes(item.sizeBytes))
                                .font(.system(size: 13, weight: .bold, design: .rounded))
                                .monospacedDigit()
                            if appState.isAIReady {
                                Button {
                                    omniAskAI?(
                                        .ask,
                                        OmniL10n.locf("请评估以下项目构建目录是否可以安全清理：\n项目：%@ (%@)\n路径：%@\n占用：%@", item.projectName, item.artifactKind, item.path.path, SystemMetricsFormatter.formatBytes(item.sizeBytes))
                                    )
                                } label: {
                                    Image(systemName: "sparkles")
                                        .foregroundStyle(Color.accentColor)
                                }
                                .buttonStyle(.plain)
                                .help(OmniL10n.loc("AI 评估是否可安全删除"))
                            }
                            Button {
                                NSWorkspace.shared.activateFileViewerSelecting([item.path])
                            } label: {
                                Image(systemName: "folder")
                            }
                            .buttonStyle(.plain)
                            .help(OmniL10n.loc("在访达显示"))
                        }
                    }
                }
            }
        }
    }

    private var projectJunkHeaderButtons: some View {
        HStack(spacing: 6) {
            OmniActionButton(title: OmniL10n.loc("勾选僵尸项目 (Git ≥30天)"), systemImage: "exclamationmark.triangle", role: .secondary, height: 24) {
                for i in projectJunk.indices {
                    projectJunk[i].isSelected = projectJunk[i].isZombieProject
                }
            }
            .fixedSize()
            OmniActionButton(title: OmniL10n.loc("勾选 >30 天未改"), role: .secondary, height: 24) {
                for i in projectJunk.indices {
                    projectJunk[i].isSelected = projectJunk[i].daysSinceModified >= 30
                }
            }
            .fixedSize()
            OmniActionButton(title: OmniL10n.loc("磁盘透视"), systemImage: "internaldrive", role: .secondary, height: 24) {
                omniOpenTool?(.diskLens, nil)
            }
            .fixedSize()
        }
    }

    // MARK: - Tab 3: Large Files

    @ViewBuilder
    private var largeFilesContent: some View {
        OmniCard(padding: 16) {
            HStack {
                VStack(alignment: .leading, spacing: 3) {
                    Text(OmniL10n.loc("已勾选大文件可释放空间"))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    Text(SystemMetricsFormatter.formatBytes(selectedLargeBytes))
                        .font(.system(size: 26, weight: .bold, design: .rounded))
                        .foregroundStyle(.purple)
                        .monospacedDigit()
                    Text(OmniL10n.locf("扫描目录：%@（当前阈值 ≥ %@ MB）", "\(largeFileRoots.map(\.lastPathComponent).joined(separator: "、"))", "\(minLargeMB)"))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)

                let largeActionsRow = HStack(spacing: 6) {
                    OmniSegmentedControl(
                        options: [(50, "≥50M"), (100, "≥100M"), (500, "≥500M")],
                        selection: $minLargeMB
                    )
                    .fixedSize()
                    .onChange(of: minLargeMB) { _, _ in scanLargeFilesNow() }

                    OmniActionButton(title: OmniL10n.loc("选文件夹"), systemImage: "folder.badge.plus", role: .secondary) {
                        pickFolder { url in
                            if !largeFileRoots.contains(url) { largeFileRoots.append(url) }
                            scanLargeFilesNow()
                        }
                    }
                    .fixedSize()

                    OmniActionButton(title: OmniL10n.loc("磁盘透视"), systemImage: "internaldrive", role: .secondary) {
                        omniOpenTool?(.diskLens, nil)
                    }
                    .fixedSize()

                    OmniActionButton(title: isScanningLarge ? OmniL10n.loc("扫描中…") : OmniL10n.loc("重新扫描"), systemImage: "arrow.clockwise", role: .secondary) {
                        scanLargeFilesNow()
                    }
                    .disabled(isScanningLarge)
                    .fixedSize()

                    OmniActionButton(title: isCleaningLarge ? OmniL10n.loc("清理中…") : OmniL10n.loc("移至废纸篓"), systemImage: "trash.fill", role: .destructive) {
                        showLargeConfirm = true
                    }
                    .disabled(isScanningLarge || isCleaningLarge || largeFiles.allSatisfy { !$0.isSelected })
                    .fixedSize()
                }
                ViewThatFits(in: .horizontal) {
                    largeActionsRow
                    ScrollView(.horizontal, showsIndicators: false) {
                        largeActionsRow
                    }
                }
            }
        }

        if isScanningLarge {
            ProgressView(OmniL10n.locf("正在定位大于 %@ MB 的安装包、镜像与归档大文件…", "\(minLargeMB)"))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 40)
        } else if largeFiles.isEmpty {
            OmniEmptyState(
                icon: "doc.zipper",
                title: OmniL10n.locf("未发现大于 %@ MB 的大文件", "\(minLargeMB)"),
                subtitle: OmniL10n.loc("下载、桌面和文稿目录都很清爽")
            )
        } else {
            LazyVStack(spacing: 6) {
                ForEach($largeFiles) { $item in
                    OmniCard(padding: 11, cornerRadius: 10) {
                        HStack(spacing: 10) {
                            Toggle("", isOn: $item.isSelected)
                                .labelsHidden()
                                .toggleStyle(.checkbox)

                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(item.name)
                                        .font(.system(size: 13, weight: .semibold))
                                        .lineLimit(1)
                                    if !item.fileExtension.isEmpty {
                                        OmniBadge(text: item.fileExtension, color: .purple)
                                    }
                                    Text(item.modifiedAt.formatted(date: .abbreviated, time: .omitted))
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(.tertiary)
                                }
                                Text(item.path.path)
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(.tertiary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            Spacer()
                            Text(SystemMetricsFormatter.formatBytes(item.sizeBytes))
                                .font(.system(size: 13, weight: .bold, design: .rounded))
                                .monospacedDigit()
                            if appState.isAIReady {
                                Button {
                                    omniAskAI?(
                                        .ask,
                                        OmniL10n.locf("请评估以下 macOS 大文件是否可以安全清理（识别它的常见来源及删除影响）：\n文件：%@\n路径：%@\n大小：%@", item.name, item.path.path, SystemMetricsFormatter.formatBytes(item.sizeBytes))
                                    )
                                } label: {
                                    Image(systemName: "sparkles")
                                        .foregroundStyle(Color.accentColor)
                                }
                                .buttonStyle(.plain)
                                .help(OmniL10n.loc("AI 评估是否可安全删除"))
                            }
                            Button {
                                NSWorkspace.shared.activateFileViewerSelecting([item.path])
                            } label: {
                                Image(systemName: "folder")
                            }
                            .buttonStyle(.plain)
                            .help(OmniL10n.loc("在访达显示"))
                        }
                    }
                }
            }
        }
    }

    // MARK: - Actions

    private func setAllCategoriesSelected(_ selected: Bool) {
        for i in categories.indices {
            categories[i].isSelected = selected
            for j in categories[i].subItems.indices {
                categories[i].subItems[j].isSelected = selected
            }
        }
    }

    private func setSafeCategoriesSelected() {
        for i in categories.indices {
            let safe = categories[i].safetyLevel == .safe
            categories[i].isSelected = safe
            for j in categories[i].subItems.indices {
                categories[i].subItems[j].isSelected = safe
            }
        }
    }

    private func scanCachesNow() {
        isScanningCaches = true
        cacheScanGen &+= 1
        let gen = cacheScanGen
        DispatchQueue.global(qos: .userInitiated).async {
            let scanned = SystemCleanerEngine.scanCategories()
            Task { @MainActor in
                guard self.cacheScanGen == gen else { return }
                self.categories = scanned
                self.isScanningCaches = false
            }
        }
    }

    private func runCacheClean() {
        guard !isCleaningCaches else { return }
        isCleaningCaches = true
        let snapshot = categories
        DispatchQueue.global(qos: .userInitiated).async {
            let res = SystemCleanerEngine.cleanCategories(snapshot)
            Task { @MainActor in
                self.isCleaningCaches = false
                if res.skippedItems == 0 {
                    ToastHUDController.shared.show(
                        message: OmniL10n.locf("清理完成：已清理 %@ 项，释放 %@", "\(res.removedItems)", "\(SystemMetricsFormatter.formatBytes(res.freedBytes))"),
                        symbol: "checkmark.circle.fill",
                        accent: .green
                    )
                } else {
                    ToastHUDController.shared.show(
                        message: OmniL10n.locf("已释放 %@，跳过 %@ 项占用/受保护文件", "\(SystemMetricsFormatter.formatBytes(res.freedBytes))", "\(res.skippedItems)"),
                        symbol: "exclamationmark.triangle.fill",
                        accent: .orange
                    )
                }
                self.scanCachesNow()
            }
        }
    }

    private func scanRuntimesNow() {
        isScanningRuntimes = true
        runtimeScanGen &+= 1
        let gen = runtimeScanGen
        DispatchQueue.global(qos: .userInitiated).async {
            let items = DevEnvironmentCleanerEngine.scanDevRuntimes()
            Task { @MainActor in
                guard self.runtimeScanGen == gen else { return }
                self.runtimes = items
                if let eco = self.selectedEcosystem, !items.contains(where: { $0.ecosystem == eco }) {
                    self.selectedEcosystem = nil
                }
                self.isScanningRuntimes = false
            }
        }
    }

    private func runRuntimeClean() {
        guard !isCleaningRuntimes else { return }
        isCleaningRuntimes = true
        let targets = runtimes.filter(\.isSelected).map(\.path)
        DispatchQueue.global(qos: .userInitiated).async {
            let res = DevEnvironmentCleanerEngine.trashItems(urls: targets)
            Task { @MainActor in
                self.isCleaningRuntimes = false
                let adminPaths = res.failedPaths.filter { $0.hasPrefix("/Library/") }
                if !adminPaths.isEmpty {
                    self.pendingAdminJVMPaths = adminPaths
                    self.showAdminJVMAlert = true
                }
                if res.failedPaths.isEmpty {
                    ToastHUDController.shared.show(
                        message: OmniL10n.locf("已移至废纸篓 %@ 个环境，释放 %@", "\(res.trashedCount)", "\(SystemMetricsFormatter.formatBytes(res.freedBytes))"),
                        symbol: "trash.fill",
                        accent: .green
                    )
                } else {
                    ToastHUDController.shared.show(
                        message: OmniL10n.locf("已移至废纸篓 %@ 个（释放 %@），%@ 项失败或需权限", "\(res.trashedCount)", "\(SystemMetricsFormatter.formatBytes(res.freedBytes))", "\(res.failedPaths.count)"),
                        symbol: "exclamationmark.triangle.fill",
                        accent: res.trashedCount == 0 ? .red : .orange
                    )
                }
                self.scanRuntimesNow()
            }
        }
    }

    private func scanJunkNow() {
        isScanningJunk = true
        junkScanGen &+= 1
        let gen = junkScanGen
        let roots = projectRoots
        DispatchQueue.global(qos: .userInitiated).async {
            let items = DevEnvironmentCleanerEngine.scanProjectJunk(in: roots)
            Task { @MainActor in
                guard self.junkScanGen == gen else { return }
                self.projectJunk = items
                self.isScanningJunk = false
            }
        }
    }

    private func runJunkClean() {
        guard !isCleaningJunk else { return }
        isCleaningJunk = true
        let targets = projectJunk.filter(\.isSelected).map(\.path)
        DispatchQueue.global(qos: .userInitiated).async {
            let res = DevEnvironmentCleanerEngine.trashItems(urls: targets)
            Task { @MainActor in
                self.isCleaningJunk = false
                if res.failedPaths.isEmpty {
                    ToastHUDController.shared.show(
                        message: OmniL10n.locf("已清理 %@ 个构建目录，释放 %@", "\(res.trashedCount)", "\(SystemMetricsFormatter.formatBytes(res.freedBytes))"),
                        symbol: "checkmark.circle.fill",
                        accent: .green
                    )
                } else {
                    ToastHUDController.shared.show(
                        message: OmniL10n.locf("已清理 %@ 个（释放 %@），%@ 项失败", "\(res.trashedCount)", "\(SystemMetricsFormatter.formatBytes(res.freedBytes))", "\(res.failedPaths.count)"),
                        symbol: "exclamationmark.triangle.fill",
                        accent: res.trashedCount == 0 ? .red : .orange
                    )
                }
                self.scanJunkNow()
            }
        }
    }

    private func scanLargeFilesNow() {
        isScanningLarge = true
        largeScanGen &+= 1
        let gen = largeScanGen
        let roots = largeFileRoots
        let minBytes = UInt64(minLargeMB) * 1024 * 1024
        DispatchQueue.global(qos: .userInitiated).async {
            let items = DevEnvironmentCleanerEngine.scanLargeFiles(in: roots, minBytes: minBytes)
            Task { @MainActor in
                guard self.largeScanGen == gen else { return }
                self.largeFiles = items
                self.isScanningLarge = false
            }
        }
    }

    private func runLargeClean() {
        guard !isCleaningLarge else { return }
        isCleaningLarge = true
        let targets = largeFiles.filter(\.isSelected).map(\.path)
        DispatchQueue.global(qos: .userInitiated).async {
            let res = DevEnvironmentCleanerEngine.trashItems(urls: targets)
            Task { @MainActor in
                self.isCleaningLarge = false
                if res.failedPaths.isEmpty {
                    ToastHUDController.shared.show(
                        message: OmniL10n.locf("已移至废纸篓 %@ 个大文件，释放 %@", "\(res.trashedCount)", "\(SystemMetricsFormatter.formatBytes(res.freedBytes))"),
                        symbol: "trash.fill",
                        accent: .green
                    )
                } else {
                    ToastHUDController.shared.show(
                        message: OmniL10n.locf("已移至废纸篓 %@ 个（释放 %@），%@ 项失败", "\(res.trashedCount)", "\(SystemMetricsFormatter.formatBytes(res.freedBytes))", "\(res.failedPaths.count)"),
                        symbol: "exclamationmark.triangle.fill",
                        accent: res.trashedCount == 0 ? .red : .orange
                    )
                }
                self.scanLargeFilesNow()
            }
        }
    }

    private static func safetyColor(for level: CleanerSafetyLevel) -> Color {
        switch level {
        case .safe: return .green
        case .caution: return .orange
        case .irreversible: return .red
        }
    }

    private func pickFolder(_ onPicked: @escaping (URL) -> Void) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            onPicked(url)
        }
    }

    // MARK: - Tab 4: LaunchAgents Inspector

    private var launchAgentsContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            OmniCard(padding: 12) {
                HStack(spacing: 10) {
                    Image(systemName: "bolt.shield.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(.indigo)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(OmniL10n.loc("第三方开机自启项体检 (LaunchAgents)"))
                            .font(.system(size: 13.5, weight: .semibold))
                        Text(OmniL10n.loc("扫描用户与全局目录的第三方后台常驻代理，标记「幽灵残留项」（可执行文件已丢失），仅允许清理当前用户项"))
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    OmniActionButton(
                        title: isScanningAgents ? OmniL10n.loc("扫描中…") : OmniL10n.loc("重新扫描"),
                        systemImage: "arrow.clockwise",
                        role: .primary,
                        height: 28
                    ) {
                        scanLaunchAgentsNow()
                    }
                    .disabled(isScanningAgents)
                }
            }

            if isScanningAgents && launchAgents.isEmpty {
                ProgressView(OmniL10n.loc("扫描中…"))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 36)
            } else if launchAgents.isEmpty {
                OmniEmptyState(
                    icon: "checkmark.shield",
                    title: OmniL10n.loc("未发现第三方 LaunchAgent"),
                    subtitle: OmniL10n.loc("点击右上角重新扫描以检查 ~/Library/LaunchAgents 与 /Library/LaunchAgents")
                )
            } else {
                ForEach(launchAgents) { entry in
                    OmniCard(padding: 10, cornerRadius: 9, highlightBorder: entry.isOrphaned ? Color.orange.opacity(0.6) : nil) {
                        HStack(spacing: 10) {
                            Image(systemName: entry.isOrphaned ? "exclamationmark.triangle.fill" : "gearshape.2.fill")
                                .foregroundStyle(entry.isOrphaned ? .orange : .secondary)
                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(entry.label)
                                        .font(.system(size: 12.5, weight: .semibold))
                                        .lineLimit(1)
                                    OmniBadge(
                                        text: entry.scope == .user ? OmniL10n.loc("用户目录") : OmniL10n.loc("系统全局"),
                                        color: entry.scope == .user ? .blue : .secondary
                                    )
                                    if entry.isOrphaned {
                                        OmniBadge(text: OmniL10n.loc("幽灵残留"), color: .orange)
                                    } else if entry.runAtLoad && !entry.isDisabled {
                                        OmniBadge(text: OmniL10n.loc("开机启动"), color: .green)
                                    }
                                }
                                if let exec = entry.executablePath {
                                    Text(exec)
                                        .font(.system(size: 10.5, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }
                            }
                            Spacer()
                            OmniActionButton(title: OmniL10n.loc("定位"), systemImage: "folder", role: .secondary, height: 24) {
                                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: entry.plistPath)])
                            }
                            if entry.scope == .user {
                                OmniActionButton(title: OmniL10n.loc("移除"), systemImage: "trash", role: .destructive, height: 24) {
                                    agentToTrash = entry
                                }
                            }
                        }
                    }
                }
            }
        }
        .onAppear {
            if launchAgents.isEmpty && !isScanningAgents {
                scanLaunchAgentsNow()
            }
        }
        .alert(OmniL10n.loc("确认移除自启项？"), isPresented: Binding(
            get: { agentToTrash != nil },
            set: { if !$0 { agentToTrash = nil } }
        )) {
            Button(OmniL10n.loc("移至废纸篓"), role: .destructive) {
                if let target = agentToTrash {
                    agentToTrash = nil
                    isScanningAgents = true
                    DispatchQueue.global(qos: .userInitiated).async {
                        let ok = LaunchAgentInspectorEngine.trashUserAgent(target)
                        Task { @MainActor in
                            ToastHUDController.shared.show(
                                message: ok ? OmniL10n.locf("已卸载并移至废纸篓：%@", target.label) : OmniL10n.loc("移除自启项失败"),
                                symbol: ok ? "trash.fill" : "exclamationmark.triangle.fill",
                                accent: ok ? .green : .red
                            )
                            scanLaunchAgentsNow()
                        }
                    }
                }
            }
            Button(OmniL10n.loc("取消"), role: .cancel) {
                agentToTrash = nil
            }
        } message: {
            Text(agentToTrash?.plistPath ?? "")
        }
    }

    private func scanLaunchAgentsNow() {
        agentScanGen &+= 1
        let gen = agentScanGen
        isScanningAgents = true
        DispatchQueue.global(qos: .userInitiated).async {
            let items = LaunchAgentInspectorEngine.scanLaunchAgents()
            Task { @MainActor in
                guard self.agentScanGen == gen else { return }
                self.launchAgents = items
                self.isScanningAgents = false
            }
        }
    }
}
