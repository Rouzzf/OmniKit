import AppKit
import OmniKitCore
import SwiftUI

struct DiskLensView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.omniAskAI) private var omniAskAI
    @Environment(\.omniOpenTool) private var omniOpenTool
    let appState: AppState

    @State private var currentRootURL: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads")
    @State private var rootNode: DiskTreeNode?
    @State private var navigationStack: [DiskTreeNode] = []
    @State private var isScanning = false
    @State private var scanGeneration = 0
    @State private var pendingTrashNode: DiskTreeNode?

    private let paletteHexes = ["#3B82F6", "#10B981", "#F59E0B", "#EC4899", "#8B5CF6", "#06B6D4", "#64748B"]

    private var activeNode: DiskTreeNode? {
        navigationStack.last ?? rootNode
    }

    var body: some View {
        VStack(spacing: 0) {
            // Top Controls
            HStack(spacing: 8) {
                presetButton(appState.t("下载目录", "Downloads"), url: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads"))
                presetButton(appState.t("文稿", "Documents"), url: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Documents"))
                presetButton(appState.t("资源库", "Library"), url: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library"))
                presetButton(appState.t("主目录 ~", "Home ~"), url: FileManager.default.homeDirectoryForCurrentUser)

                OmniActionButton(title: appState.t("选择任意目录…", "Choose Folder…"), systemImage: "folder.badge.plus", role: .secondary, height: 26) {
                    let panel = NSOpenPanel()
                    panel.canChooseFiles = false
                    panel.canChooseDirectories = true
                    if panel.runModal() == .OK, let url = panel.url {
                        scan(url: url)
                    }
                }

                Spacer()

                OmniActionButton(
                    title: isScanning ? OmniL10n.loc("分析磁盘树中…") : OmniL10n.loc("重新扫描"),
                    systemImage: "arrow.clockwise",
                    role: .primary,
                    height: 26
                ) {
                    rescanCurrentFolder()
                }
                .disabled(isScanning)
            }
            .padding(14)
            .background(OmniPalette.subtleSurface(colorScheme))

            Divider().opacity(0.5)

            if let node = activeNode {
                VStack(alignment: .leading, spacing: 12) {
                    // Breadcrumbs & Total Summary
                    HStack(spacing: 8) {
                        if navigationStack.count > 1 {
                            Button {
                                navigationStack.removeLast()
                            } label: {
                                Label(OmniL10n.loc("返回上级"), systemImage: "chevron.left")
                                    .font(.system(size: 12, weight: .semibold))
                            }
                            .buttonStyle(.bordered)
                        }

                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 4) {
                                ForEach(Array(navigationStack.enumerated()), id: \.offset) { idx, seg in
                                    if idx > 0 {
                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 9.5, weight: .semibold))
                                            .foregroundStyle(.tertiary)
                                    }
                                    Button {
                                        navigationStack = Array(navigationStack.prefix(idx + 1))
                                    } label: {
                                        Text(seg.name.isEmpty ? seg.url.path : seg.name)
                                            .font(.system(size: 11.5, weight: idx == navigationStack.count - 1 ? .semibold : .medium, design: .monospaced))
                                            .foregroundStyle(idx == navigationStack.count - 1 ? Color.primary : Color.accentColor)
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(RoundedRectangle(cornerRadius: 5).fill(OmniPalette.subtleSurface(colorScheme)))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }

                        Spacer()

                        OmniBadge(
                            text: OmniL10n.locf("总计 %@ · %@ 项", "\(SystemMetricsFormatter.formatBytes(node.sizeBytes))", "\(node.itemCount)"),
                            color: .cyan,
                            showDot: true
                        )
                    }

                    // Stacked Storage Bar
                    if node.sizeBytes > 0 && !node.children.isEmpty {
                        GeometryReader { geo in
                            HStack(spacing: 2) {
                                ForEach(Array(node.children.prefix(7).enumerated()), id: \.element.id) { idx, child in
                                    let ratio = CGFloat(child.sizeBytes) / CGFloat(max(1, node.sizeBytes))
                                    let w = max(6, geo.size.width * ratio - 2)
                                    RoundedRectangle(cornerRadius: 4)
                                        .fill(Color(hex: paletteHexes[idx % paletteHexes.count]))
                                        .frame(width: w, height: 14)
                                        .help("\(child.name): \(SystemMetricsFormatter.formatBytes(child.sizeBytes))")
                                }
                                Spacer(minLength: 0)
                            }
                        }
                        .frame(height: 16)
                    }

                    // Children drill-down list
                    if node.children.isEmpty {
                        OmniEmptyState(
                            icon: "folder.badge.questionmark",
                            title: isScanning ? OmniL10n.loc("正在扫描目录…") : OmniL10n.loc("目录为空或受系统权限保护"),
                            subtitle: OmniL10n.loc("可选择任意有权限的项目目录，或在「系统设置 → 隐私与安全性」授予磁盘访问权限")
                        )
                    } else {
                        ScrollView {
                            LazyVStack(spacing: 6) {
                                ForEach(Array(node.children.enumerated()), id: \.element.id) { idx, child in
                                    let pct = node.sizeBytes > 0 ? Double(child.sizeBytes) / Double(node.sizeBytes) : 0
                                    let barColor = Color(hex: paletteHexes[idx % paletteHexes.count])
                                    HStack(spacing: 10) {
                                        Button {
                                            if child.isDirectory {
                                                drillInto(child)
                                            } else {
                                                NSWorkspace.shared.open(child.url)
                                            }
                                        } label: {
                                            HStack(spacing: 10) {
                                                Image(systemName: child.isDirectory ? "folder.fill" : "doc.fill")
                                                    .foregroundStyle(child.isDirectory ? barColor : .secondary)
                                                    .frame(width: 18)

                                                VStack(alignment: .leading, spacing: 3) {
                                                    Text(child.name)
                                                        .font(.system(size: 12.5, weight: .medium))
                                                        .foregroundStyle(.primary)
                                                        .lineLimit(1)
                                                    GeometryReader { g in
                                                        ZStack(alignment: .leading) {
                                                            RoundedRectangle(cornerRadius: 2).fill(Color.primary.opacity(0.08))
                                                            RoundedRectangle(cornerRadius: 2)
                                                                .fill(barColor.opacity(0.85))
                                                                .frame(width: max(3, g.size.width * pct))
                                                        }
                                                    }
                                                    .frame(height: 4)
                                                }
                                            }
                                            .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)

                                        Text(String(format: "%.1f%%", pct * 100))
                                            .font(.system(size: 11, design: .monospaced))
                                            .foregroundStyle(.secondary)
                                            .frame(width: 48, alignment: .trailing)

                                        Text(SystemMetricsFormatter.formatBytes(child.sizeBytes))
                                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                            .frame(width: 82, alignment: .trailing)

                                        if child.isDirectory {
                                            OmniActionButton(title: OmniL10n.loc("下钻"), role: .secondary, height: 22) {
                                                drillInto(child)
                                            }
                                        }

                                        if child.name.lowercased().hasSuffix(".app") {
                                            OmniActionButton(title: OmniL10n.loc("卸载"), role: .secondary, height: 22) {
                                                omniOpenTool?(.appUninstaller, nil)
                                            }
                                        } else if isLikelyCleanablePath(child.url) {
                                            OmniActionButton(title: OmniL10n.loc("清理"), role: .secondary, height: 22) {
                                                omniOpenTool?(.systemCleaner, nil)
                                            }
                                        }

                                        if appState.isAIReady {
                                            Button {
                                                omniAskAI?(
                                                    .ask,
                                                    OmniL10n.locf("请评估以下 macOS 路径是否可以安全删除（给出用途、删除后果和建议）：\n路径：%@\n占用空间：%@", child.url.path, SystemMetricsFormatter.formatBytes(child.sizeBytes))
                                                )
                                            } label: {
                                                Image(systemName: "sparkles")
                                                    .foregroundStyle(Color.accentColor)
                                            }
                                            .buttonStyle(.plain)
                                            .help(OmniL10n.loc("AI 安全评估"))
                                        }

                                        Menu {
                                            Button(OmniL10n.loc("打开 / 预览"), systemImage: "eye") {
                                                NSWorkspace.shared.open(child.url)
                                            }
                                            Button(OmniL10n.loc("在访达中显示"), systemImage: "folder") {
                                                NSWorkspace.shared.activateFileViewerSelecting([child.url])
                                            }
                                            Divider()
                                            Button(OmniL10n.loc("加入文件中转站"), systemImage: "tray.and.arrow.down") {
                                                appState.addDropShelfURLs([child.url])
                                                ToastHUDController.shared.show(message: OmniL10n.loc("已加入文件中转站"), symbol: "tray.and.arrow.down.fill", accent: .cyan)
                                            }
                                            Button(OmniL10n.loc("发送到局域网快传"), systemImage: "wifi.router") {
                                                appState.lanShareService.addSharedFiles([child.url])
                                                omniOpenTool?(.lanShare, nil)
                                            }
                                            if !child.isDirectory {
                                                Button(OmniL10n.loc("发送到批量重命名"), systemImage: "pencil.and.list.clipboard") {
                                                    appState.pendingBatchRenameURLs.append(child.url)
                                                    omniOpenTool?(.batchRename, nil)
                                                }
                                            }
                                        } label: {
                                            Image(systemName: "ellipsis.circle")
                                                .foregroundStyle(.secondary)
                                        }
                                        .menuStyle(.borderlessButton)
                                        .fixedSize()

                                        Button {
                                            pendingTrashNode = child
                                        } label: {
                                            Image(systemName: "trash")
                                                .foregroundStyle(.red)
                                        }
                                        .buttonStyle(.plain)
                                        .help(OmniL10n.loc("移至废纸篓"))
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 7)
                                    .background(RoundedRectangle(cornerRadius: 8).fill(OmniPalette.subtleSurface(colorScheme)))
                                }
                            }
                        }
                    }
                }
                .padding(16)
            } else {
                OmniEmptyState(
                    icon: "chart.pie.fill",
                    title: isScanning ? OmniL10n.loc("正在扫描目录占用…") : OmniL10n.loc("选择目录开始透视磁盘空间"),
                    subtitle: OmniL10n.loc("支持任意深层子文件夹下钻排行，快速定位隐藏的大体积文件与目录")
                )
            }
        }
        .onAppear {
            if rootNode == nil {
                scan(url: currentRootURL)
            }
        }
        .alert(
            OmniL10n.locf("确认将「%@」移至废纸篓？", "\(pendingTrashNode?.name ?? "")"),
            isPresented: Binding(
                get: { pendingTrashNode != nil },
                set: { if !$0 { pendingTrashNode = nil } }
            )
        ) {
            Button(OmniL10n.loc("取消"), role: .cancel) { pendingTrashNode = nil }
            Button(OmniL10n.loc("移至废纸篓"), role: .destructive) {
                if let target = pendingTrashNode {
                    pendingTrashNode = nil
                    let currentFolderURL = activeNode?.url ?? currentRootURL
                    isScanning = true
                    scanGeneration &+= 1
                    let gen = scanGeneration
                    DispatchQueue.global(qos: .userInitiated).async {
                        do {
                            try FileManager.default.trashItem(at: target.url, resultingItemURL: nil)
                            let refreshed = DiskLensEngine.scanDirectory(currentFolderURL, maxDepth: 2, maxChildrenPerLevel: 80)
                            Task { @MainActor in
                                guard self.scanGeneration == gen else { return }
                                if self.navigationStack.count > 1 {
                                    self.navigationStack[self.navigationStack.count - 1] = refreshed
                                } else {
                                    self.rootNode = refreshed
                                    self.navigationStack = [refreshed]
                                }
                                self.isScanning = false
                                ToastHUDController.shared.show(message: OmniL10n.locf("已移至废纸篓：%@", "\(target.name)"), symbol: "trash", accent: .orange)
                            }
                        } catch {
                            Task { @MainActor in
                                guard self.scanGeneration == gen else { return }
                                self.isScanning = false
                                ToastHUDController.shared.show(message: OmniL10n.locf("删除失败：%@", "\(error.localizedDescription)"), symbol: "exclamationmark.triangle", accent: .red)
                            }
                        }
                    }
                }
            }
        } message: {
            Text(OmniL10n.loc("文件将被安全移入系统废纸篓，可在废纸篓中还原。"))
        }
    }

    private func isLikelyCleanablePath(_ url: URL) -> Bool {
        let lower = url.path.lowercased()
        return lower.contains("/caches")
            || lower.contains("deriveddata")
            || lower.contains("node_modules")
            || lower.contains(".trash")
            || lower.contains("/logs")
    }

    private func presetButton(_ title: String, url: URL) -> some View {
        let active = currentRootURL == url
        return Button(title) {
            scan(url: url)
        }
        .buttonStyle(.bordered)
        .tint(active ? .accentColor : .secondary)
        .font(.system(size: 11.5, weight: active ? .semibold : .regular))
    }

    private func scan(url: URL) {
        currentRootURL = url
        isScanning = true
        scanGeneration &+= 1
        let gen = scanGeneration
        DispatchQueue.global(qos: .userInitiated).async {
            let tree = DiskLensEngine.scanDirectory(url, maxDepth: 2, maxChildrenPerLevel: 80)
            Task { @MainActor in
                guard self.scanGeneration == gen else { return }
                self.rootNode = tree
                self.navigationStack = [tree]
                self.isScanning = false
            }
        }
    }

    private func rescanCurrentFolder() {
        let targetURL = activeNode?.url ?? currentRootURL
        isScanning = true
        scanGeneration &+= 1
        let gen = scanGeneration
        DispatchQueue.global(qos: .userInitiated).async {
            let tree = DiskLensEngine.scanDirectory(targetURL, maxDepth: 2, maxChildrenPerLevel: 80)
            Task { @MainActor in
                guard self.scanGeneration == gen else { return }
                if self.navigationStack.count > 1 {
                    self.navigationStack[self.navigationStack.count - 1] = tree
                } else {
                    self.rootNode = tree
                    self.navigationStack = [tree]
                }
                self.isScanning = false
            }
        }
    }

    private func drillInto(_ child: DiskTreeNode) {
        if !child.children.isEmpty {
            navigationStack.append(child)
        } else {
            isScanning = true
            scanGeneration &+= 1
            let gen = scanGeneration
            DispatchQueue.global(qos: .userInitiated).async {
                let sub = DiskLensEngine.scanDirectory(child.url, maxDepth: 2, maxChildrenPerLevel: 80)
                Task { @MainActor in
                    guard self.scanGeneration == gen else { return }
                    self.navigationStack.append(sub)
                    self.isScanning = false
                }
            }
        }
    }
}
