import AppKit
import OmniKitCore
import SwiftUI
import UniformTypeIdentifiers

struct RightClickHelperView: View {
    @Environment(\.colorScheme) private var colorScheme
    let appState: AppState

    @State private var tab = 0 // 0: 应用管理, 1: 新建模板, 2: 原生右键同步与开关
    @State private var installedIDs: Set<String> = []
    @State private var showHiddenFiles = UserDefaults(suiteName: "com.apple.finder")?.bool(forKey: "AppleShowAllFiles") ?? false
    @State private var showUninstallAllConfirm = false
    @State private var showRestartFinderConfirm = false

    // Add App Picker Sheet State
    @State private var showAppPickerSheet = false
    @State private var scannedApps: [DiscoveredApp] = []
    @State private var appPickerQuery = ""

    // Add / Edit Template Sheet State
    @State private var showNewTemplateSheet = false
    @State private var editingTemplateID: String? = nil
    @State private var tmplTitle = ""
    @State private var tmplExt = "yaml"
    @State private var tmplStem = "config"
    @State private var tmplContent = ""
    @State private var tmplExec = false

    private var generatedActions: [FinderQuickAction] {
        RightClickHelperEngine.generateQuickActions(from: appState.rightClickConfig)
    }

    private var activeInstalledAppCount: Int {
        appState.rightClickConfig.apps.filter { $0.isEnabled && $0.isInstalledOnDisk }.count
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                heroHeaderCard

                HStack {
                    OmniSegmentedControl(
                        options: [
                            (0, OmniL10n.locf("应用管理 (%@)", "\(appState.rightClickConfig.apps.count)")),
                            (1, OmniL10n.locf("新建文件模板 (%@)", "\(appState.rightClickConfig.templates.count)")),
                            (2, OmniL10n.locf("访达原生右键 (%@/%@)", "\(installedIDs.count)", "\(generatedActions.count)"))
                        ],
                        selection: $tab
                    )
                    Spacer()
                }

                switch tab {
                case 0: appsManagementPane
                case 1: templatesManagementPane
                default: finderServicesSyncPane
                }
            }
            .padding(16)
        }
        .onAppear {
            refreshInstallStates()
            showHiddenFiles = UserDefaults(suiteName: "com.apple.finder")?.bool(forKey: "AppleShowAllFiles") ?? false
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            refreshInstallStates()
            showHiddenFiles = UserDefaults(suiteName: "com.apple.finder")?.bool(forKey: "AppleShowAllFiles") ?? false
        }
        .sheet(isPresented: $showAppPickerSheet) {
            appPickerSheetView
        }
        .sheet(isPresented: $showNewTemplateSheet) {
            newTemplateSheetView
        }
        .alert(OmniL10n.loc("确认卸载全部右键操作？"), isPresented: $showUninstallAllConfirm) {
            Button(OmniL10n.loc("取消"), role: .cancel) {}
            Button(OmniL10n.loc("全部卸载"), role: .destructive) {
                uninstallAll()
            }
        } message: {
            Text(OmniL10n.loc("将移除 ~/Library/Services 下所有由 OmniKit 创建的访达快速操作。"))
        }
        .alert(OmniL10n.loc("确认重启访达 (Finder)？"), isPresented: $showRestartFinderConfirm) {
            Button(OmniL10n.loc("取消"), role: .cancel) {}
            Button(OmniL10n.loc("立即重启"), role: .destructive) {
                restartFinder()
            }
        } message: {
            Text(OmniL10n.loc("Finder 窗口将会短暂关闭并重新打开，请确认当前没有正在进行的文件拷贝。"))
        }
    }

    // MARK: - Hero Header

    private var heroHeaderCard: some View {
        OmniCard(padding: 16) {
            HStack(spacing: 14) {
                ZStack {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(Color(hex: "#F59E0B").opacity(0.16))
                        .frame(width: 44, height: 44)
                    Image(systemName: "cursorarrow.click.badge.clock")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(Color(hex: "#F59E0B"))
                }

                VStack(alignment: .leading, spacing: 5) {
                    Text(OmniL10n.loc("访达右键与超级菜单自定义"))
                        .font(.system(size: 16, weight: .bold))
                    HStack(spacing: 6) {
                        OmniBadge(
                            text: OmniL10n.locf("%@ 个已启用本机应用", "\(activeInstalledAppCount)"),
                            color: .blue,
                            showDot: true
                        )
                        OmniBadge(
                            text: OmniL10n.locf("已同步 %@/%@ 项右键", "\(installedIDs.count)", "\(generatedActions.count)"),
                            color: installedIDs.count == generatedActions.count && !generatedActions.isEmpty ? .green : .orange,
                            showDot: true
                        )
                    }
                    Text(OmniL10n.locf("自动识别本机已装应用（只展示真实存在的应用），支持自由配置「选中文件在哪里打开」「当前位置打开应用」「当前位置进入终端」；修改后可立即用于 %@ 超级菜单，也可一键同步到访达原生右键。", "\(appState.hotkeyManager.activeDisplayLabel(for: .rightClickMenu) ?? OmniL10n.loc("右键"))"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }

                Spacer()

                VStack(alignment: .trailing, spacing: 8) {
                    HStack(spacing: 8) {
                        let menuBtnTitle = appState.hotkeyManager.activeDisplayLabel(for: .rightClickMenu).map {
                            OmniL10n.locf("呼出超级菜单 (%@)", "\($0)")
                        } ?? OmniL10n.loc("呼出超级菜单")
                        OmniActionButton(title: menuBtnTitle, systemImage: "cursorarrow.rays", role: .secondary, height: 28) {
                            appState.onTriggerRightClickMenu?()
                        }
                        OmniActionButton(title: OmniL10n.loc("一键同步到访达右键"), systemImage: "arrow.triangle.2.circlepath.circle.fill", role: .primary, height: 28) {
                            syncWorkflowsToFinder()
                        }
                    }
                }
            }
        }
    }

    // MARK: - Tab 0: Apps Management

    private var appsManagementPane: some View {
        VStack(alignment: .leading, spacing: 12) {
            OmniCard(padding: 13) {
                HStack(spacing: 10) {
                    OmniActionButton(title: OmniL10n.loc("从本机应用添加"), systemImage: "plus.app.fill", role: .primary, height: 28) {
                        openAppPicker()
                    }
                    OmniActionButton(title: OmniL10n.loc("手动选择 .app…"), systemImage: "folder.badge.plus", role: .secondary, height: 28) {
                        browseCustomAppBundle()
                    }
                    OmniActionButton(title: OmniL10n.loc("自动识别本机应用"), systemImage: "magnifyingglass.circle.fill", role: .secondary, height: 28) {
                        let added = appState.rediscoverRightClickApps()
                        ToastHUDController.shared.show(
                            message: added > 0 ? OmniL10n.locf("新识别并添加了 %@ 个本机应用", "\(added)") : OmniL10n.loc("本机常见编辑器与终端已全部在列表中"),
                            symbol: "magnifyingglass.circle.fill",
                            accent: .blue
                        )
                    }

                    Spacer()

                    Text(OmniL10n.locf("共 %@ 项 · 修改即时生效于超级菜单", "\(appState.rightClickConfig.apps.count)"))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }

            if appState.rightClickConfig.apps.isEmpty {
                OmniEmptyState(
                    icon: "app.dashed",
                    title: OmniL10n.loc("尚未配置右键打开应用"),
                    subtitle: OmniL10n.loc("点击「从本机应用添加」或「自动识别本机应用」添加 Sublime Text、VS Code、终端等常用工具"),
                    actionTitle: OmniL10n.loc("从本机应用添加")
                ) {
                    openAppPicker()
                }
            } else {
                VStack(spacing: 8) {
                    ForEach(Array(appState.rightClickConfig.apps.enumerated()), id: \.element.id) { idx, app in
                        managedAppRow(app, index: idx, total: appState.rightClickConfig.apps.count)
                    }
                }
            }
        }
    }

    private func managedAppRow(_ app: RightClickManagedApp, index: Int, total: Int) -> some View {
        let installed = app.isInstalledOnDisk
        return OmniCard(padding: 13, highlightBorder: !installed ? Color.red.opacity(0.35) : (app.isEnabled ? Color.blue.opacity(0.22) : nil)) {
            HStack(spacing: 12) {
                FileIconView(path: app.appPath, size: 32)
                    .opacity(installed ? 1.0 : 0.45)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(app.appName)
                            .font(.system(size: 13.5, weight: .semibold))
                        if !installed {
                            OmniBadge(text: OmniL10n.loc("本机未找到"), color: .red)
                        }
                    }
                    Text(app.appPath)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Spacer()

                // 3 Independent Action Modes
                HStack(spacing: 6) {
                    modeTogglePill(
                        title: OmniL10n.loc("选中文件打开"),
                        systemImage: "doc.viewfinder",
                        isOn: app.enableOpenSelectedFiles,
                        tint: .blue
                    ) {
                        var copy = app
                        copy.enableOpenSelectedFiles.toggle()
                        updateApp(copy)
                    }

                    modeTogglePill(
                        title: OmniL10n.loc("当前位置打开"),
                        systemImage: "folder.badge.gearshape",
                        isOn: app.enableOpenCurrentDirectory,
                        tint: .indigo
                    ) {
                        var copy = app
                        copy.enableOpenCurrentDirectory.toggle()
                        updateApp(copy)
                    }

                    modeTogglePill(
                        title: OmniL10n.loc("当前位置进入终端"),
                        systemImage: "apple.terminal",
                        isOn: app.enableEnterTerminal,
                        tint: .green
                    ) {
                        var copy = app
                        copy.enableEnterTerminal.toggle()
                        updateApp(copy)
                    }
                }

                Toggle("", isOn: Binding(
                    get: { app.isEnabled },
                    set: { val in
                        var copy = app
                        copy.isEnabled = val
                        updateApp(copy)
                    }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)

                HStack(spacing: 2) {
                    Button {
                        appState.moveRightClickApp(id: app.id, direction: -1)
                    } label: {
                        Image(systemName: "chevron.up")
                            .font(.system(size: 10.5, weight: .semibold))
                            .frame(width: 22, height: 22)
                            .background(RoundedRectangle(cornerRadius: 5).fill(OmniPalette.subtleSurface(colorScheme)))
                    }
                    .buttonStyle(.plain)
                    .disabled(index == 0)
                    .opacity(index == 0 ? 0.35 : 1)

                    Button {
                        appState.moveRightClickApp(id: app.id, direction: 1)
                    } label: {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 10.5, weight: .semibold))
                            .frame(width: 22, height: 22)
                            .background(RoundedRectangle(cornerRadius: 5).fill(OmniPalette.subtleSurface(colorScheme)))
                    }
                    .buttonStyle(.plain)
                    .disabled(index >= total - 1)
                    .opacity(index >= total - 1 ? 0.35 : 1)
                }

                Button {
                    appState.removeRightClickApp(id: app.id)
                    ToastHUDController.shared.show(message: OmniL10n.locf("已移除「%@」", "\(app.appName)"), symbol: "trash", accent: .secondary)
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 12))
                        .foregroundStyle(.red)
                        .frame(width: 26, height: 26)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Color.red.opacity(0.10)))
                }
                .buttonStyle(.plain)
                .help(OmniL10n.loc("移除此应用"))
            }
        }
    }

    private func modeTogglePill(
        title: String,
        systemImage: String,
        isOn: Bool,
        tint: Color,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: systemImage)
                    .font(.system(size: 10, weight: .semibold))
                Text(title)
                    .font(.system(size: 11, weight: isOn ? .semibold : .medium))
            }
            .padding(.horizontal, 8.5)
            .frame(height: 25)
            .background(Capsule().fill(isOn ? tint.opacity(0.18) : OmniPalette.subtleSurface(colorScheme)))
            .overlay(Capsule().strokeBorder(isOn ? tint.opacity(0.50) : OmniPalette.borderColor(colorScheme), lineWidth: 0.75))
            .foregroundStyle(isOn ? tint : .secondary)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Tab 1: Templates Management

    private var templatesManagementPane: some View {
        VStack(alignment: .leading, spacing: 12) {
            OmniCard(padding: 13) {
                HStack(spacing: 10) {
                    OmniActionButton(title: OmniL10n.loc("新增新建文件模板"), systemImage: "doc.badge.plus", role: .primary, height: 28) {
                        editingTemplateID = nil
                        tmplTitle = ""
                        tmplExt = "yaml"
                        tmplStem = "config"
                        tmplContent = ""
                        tmplExec = false
                        showNewTemplateSheet = true
                    }
                    Spacer()
                    Text(OmniL10n.loc("自定义常用文件扩展名与初始内容，支持在当前访达目录一键新建"))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
            }

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                ForEach(appState.rightClickConfig.templates) { tmpl in
                    OmniCard(padding: 13, highlightBorder: tmpl.isEnabled ? Color.blue.opacity(0.25) : nil) {
                        HStack(spacing: 10) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(Color.blue.opacity(0.14))
                                    .frame(width: 34, height: 34)
                                Image(systemName: tmpl.sfSymbol)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(.blue)
                            }

                            VStack(alignment: .leading, spacing: 3) {
                                HStack(spacing: 6) {
                                    Text(tmpl.title)
                                        .font(OmniFont.cardTitle)
                                        .lineLimit(1)
                                    OmniBadge(text: ".\(tmpl.fileExtension)", color: .cyan)
                                    if tmpl.isExecutable {
                                        OmniBadge(text: "+x", color: .orange)
                                    }
                                }
                                Text(OmniL10n.locf("默认文件名：%@.%@", "\(tmpl.stem)", "\(tmpl.fileExtension)"))
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(.secondary)
                            }

                            Spacer()

                            Toggle("", isOn: Binding(
                                get: { tmpl.isEnabled },
                                set: { val in
                                    var next = appState.rightClickConfig
                                    if let i = next.templates.firstIndex(where: { $0.id == tmpl.id }) {
                                        next.templates[i].isEnabled = val
                                        appState.updateRightClickConfig(next)
                                    }
                                }
                            ))
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)

                            Button {
                                editingTemplateID = tmpl.id
                                tmplTitle = tmpl.title
                                tmplExt = tmpl.fileExtension
                                tmplStem = tmpl.stem
                                tmplContent = tmpl.defaultContent
                                tmplExec = tmpl.isExecutable
                                showNewTemplateSheet = true
                            } label: {
                                Image(systemName: "pencil")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 24, height: 24)
                                    .background(RoundedRectangle(cornerRadius: 6).fill(OmniPalette.subtleSurface(colorScheme)))
                            }
                            .buttonStyle(.plain)

                            Button {
                                appState.removeCustomNewFileTemplate(id: tmpl.id)
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.red)
                                    .frame(width: 24, height: 24)
                                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.red.opacity(0.10)))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    // MARK: - Tab 2: Native Finder Services Sync & Utilities

    private var finderServicesSyncPane: some View {
        VStack(alignment: .leading, spacing: 12) {
            OmniCard(padding: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        Label(OmniL10n.loc("访达常用开关与实用项"), systemImage: "folder.fill")
                            .font(OmniFont.cardTitle)
                            .foregroundStyle(.blue)

                        Spacer()

                        OmniActionButton(title: OmniL10n.loc("刷新系统服务缓存"), role: .secondary, height: 26) {
                            RightClickHelperEngine.refreshServicesRegistry()
                            refreshInstallStates()
                            ToastHUDController.shared.show(message: OmniL10n.loc("已刷新 macOS 右键快速操作注册表"), symbol: "arrow.clockwise", accent: .blue)
                        }
                        if !installedIDs.isEmpty {
                            OmniActionButton(title: OmniL10n.loc("全部卸载"), role: .destructive, height: 26) {
                                showUninstallAllConfirm = true
                            }
                        }
                        OmniActionButton(title: OmniL10n.loc("打开 ~/Library/Services"), systemImage: "folder", role: .secondary, height: 26) {
                            try? FileManager.default.createDirectory(at: RightClickHelperEngine.userServicesDirectory, withIntermediateDirectories: true)
                            NSWorkspace.shared.activateFileViewerSelecting([RightClickHelperEngine.userServicesDirectory])
                        }
                        OmniActionButton(title: OmniL10n.loc("重启访达"), systemImage: "arrow.triangle.2.circlepath", role: .secondary, height: 26) {
                            showRestartFinderConfirm = true
                        }
                    }

                    FlowLayout(spacing: 8) {
                        OmniPillToggle(
                            title: OmniL10n.loc("显示所有隐藏文件 (.*)"),
                            isOn: Binding(
                                get: { showHiddenFiles },
                                set: { toggleHiddenFiles($0) }
                            ),
                            systemImage: "eye"
                        )
                        OmniPillToggle(
                            title: OmniL10n.loc("复制完整路径"),
                            isOn: utilityBinding(\.copyPosixPath),
                            systemImage: "doc.on.doc"
                        )
                        OmniPillToggle(
                            title: OmniL10n.loc("复制转义 Shell 路径"),
                            isOn: utilityBinding(\.copyEscapedPath),
                            systemImage: "chevron.forward.square"
                        )
                        OmniPillToggle(
                            title: OmniL10n.loc("计算 SHA256 校验值"),
                            isOn: utilityBinding(\.fileSHA256),
                            systemImage: "number.square"
                        )
                        OmniPillToggle(
                            title: OmniL10n.loc("发送到文件中转站（超级菜单）"),
                            isOn: utilityBinding(\.sendToDropShelf),
                            systemImage: "tray.and.arrow.down"
                        )
                        OmniPillToggle(
                            title: OmniL10n.loc("隐藏文件快捷键（超级菜单）"),
                            isOn: utilityBinding(\.toggleHiddenFiles),
                            systemImage: "eye"
                        )
                    }
                }
            }

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                ForEach(generatedActions) { action in
                    let isInstalled = installedIDs.contains(action.id)
                    OmniCard(padding: 13, highlightBorder: isInstalled ? Color.green.opacity(0.35) : nil) {
                        HStack(spacing: 12) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .fill(Color(hex: action.accentHex).opacity(0.16))
                                    .frame(width: 36, height: 36)
                                Image(systemName: action.sfSymbol)
                                    .font(.system(size: 15.5, weight: .semibold))
                                    .foregroundStyle(Color(hex: action.accentHex))
                            }

                            VStack(alignment: .leading, spacing: 2.5) {
                                HStack(spacing: 6) {
                                    Text(OmniL10n.loc(action.name))
                                        .font(OmniFont.cardTitle)
                                        .lineLimit(1)
                                    if isInstalled {
                                        OmniBadge(text: OmniL10n.loc("已安装"), color: .green, showDot: true)
                                    }
                                }
                                Text(OmniL10n.loc(action.subtitle))
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }

                            Spacer()

                            OmniActionButton(
                                title: isInstalled ? OmniL10n.loc("卸载") : OmniL10n.loc("安装"),
                                role: isInstalled ? .destructive : .primary,
                                height: 28
                            ) {
                                toggleInstall(action, currentlyInstalled: isInstalled)
                            }
                        }
                    }
                }
            }
        }
    }

    // MARK: - Sheets

    private var filteredScannedApps: [DiscoveredApp] {
        let q = appPickerQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return scannedApps }
        return FuzzySearch.filterAndRank(scannedApps, query: q) {
            [$0.displayName, $0.bundleName, $0.keywords.joined(separator: " "), $0.path]
        }
    }

    private var appPickerSheetView: some View {
        let configuredPaths = Set(appState.rightClickConfig.apps.map(\.appPath))
        return VStack(spacing: 0) {
            HStack {
                Text(OmniL10n.loc("选择本机已安装应用添加到右键菜单"))
                    .font(.system(size: 15, weight: .bold))
                Spacer()
                OmniActionButton(title: OmniL10n.loc("手动浏览 .app…"), systemImage: "folder", role: .secondary, height: 26) {
                    showAppPickerSheet = false
                    browseCustomAppBundle()
                }
                OmniActionButton(title: OmniL10n.loc("完成"), role: .primary, height: 26) {
                    showAppPickerSheet = false
                }
            }
            .padding(16)

            OmniSearchField(placeholder: OmniL10n.loc("搜索应用名称或拼音（如 Sublime / Xcode / Chrome / Warp）…"), text: $appPickerQuery)
                .padding(.horizontal, 16)
                .padding(.bottom, 10)

            Divider().opacity(0.5)

            ScrollView {
                LazyVStack(spacing: 6) {
                    ForEach(filteredScannedApps) { app in
                        let alreadyAdded = configuredPaths.contains(app.path)
                        HStack(spacing: 12) {
                            FileIconView(path: app.path, size: 28)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(app.displayName)
                                    .font(.system(size: 13, weight: .semibold))
                                Text(app.path)
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            if alreadyAdded {
                                OmniBadge(text: OmniL10n.loc("已添加"), color: .green, showDot: true)
                            } else {
                                OmniActionButton(title: OmniL10n.loc("添加（打开选中/目录）"), role: .primary, height: 25) {
                                    addManagedApp(app, isTerminal: false)
                                }
                                OmniActionButton(title: OmniL10n.loc("按终端添加"), role: .secondary, height: 25) {
                                    addManagedApp(app, isTerminal: true)
                                }
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 8).fill(OmniPalette.subtleSurface(colorScheme)))
                    }
                }
                .padding(16)
            }
        }
        .frame(width: 640, height: 480)
    }

    private var newTemplateSheetView: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(editingTemplateID == nil ? OmniL10n.loc("新增访达新建文件模板") : OmniL10n.loc("编辑访达新建文件模板"))
                .font(.system(size: 15, weight: .bold))

            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(OmniL10n.loc("菜单名称")).font(.system(size: 11)).foregroundStyle(.secondary)
                    OmniTextField(placeholder: OmniL10n.loc("例如：新建 YAML 配置 (.yaml)"), text: $tmplTitle, monospaced: false)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(OmniL10n.loc("扩展名")).font(.system(size: 11)).foregroundStyle(.secondary)
                    OmniTextField(placeholder: "yaml", text: $tmplExt)
                        .frame(width: 90)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(OmniL10n.loc("默认文件名")).font(.system(size: 11)).foregroundStyle(.secondary)
                    OmniTextField(placeholder: "config", text: $tmplStem)
                        .frame(width: 120)
                }
            }

            Toggle(OmniL10n.loc("新建后自动赋予可执行权限 (chmod +x)"), isOn: $tmplExec)
                .font(.system(size: 12))

            Text(OmniL10n.loc("初始文件内容")).font(.system(size: 11)).foregroundStyle(.secondary)
            OmniCodeEditor(title: OmniL10n.loc("内容"), text: $tmplContent, showPasteClear: false, language: .plain)
                .frame(height: 150)

            HStack {
                Spacer()
                OmniActionButton(title: OmniL10n.loc("取消"), role: .secondary) { showNewTemplateSheet = false }
                OmniActionButton(title: OmniL10n.loc("保存模板"), role: .primary) {
                    let cleanTitle = tmplTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                    let cleanExt = tmplExt.trimmingCharacters(in: CharacterSet(charactersIn: ". "))
                    let cleanStem = tmplStem.trimmingCharacters(in: .whitespacesAndNewlines)
                    let finalTitle = cleanTitle.isEmpty ? OmniL10n.locf("新建 .%@", "\(cleanExt.isEmpty ? "txt" : cleanExt)") : cleanTitle
                    if let editID = editingTemplateID {
                        var next = appState.rightClickConfig
                        if let i = next.templates.firstIndex(where: { $0.id == editID }) {
                            next.templates[i].title = finalTitle
                            next.templates[i].stem = cleanStem.isEmpty ? "Untitled" : cleanStem
                            next.templates[i].fileExtension = cleanExt
                            next.templates[i].defaultContent = tmplContent
                            next.templates[i].isExecutable = tmplExec
                            next.templates[i].sfSymbol = tmplExec ? "terminal" : "doc.text"
                            appState.updateRightClickConfig(next)
                        }
                    } else {
                        let newTmpl = CustomNewFileTemplate(
                            title: finalTitle,
                            stem: cleanStem.isEmpty ? "Untitled" : cleanStem,
                            fileExtension: cleanExt,
                            defaultContent: tmplContent,
                            isExecutable: tmplExec,
                            isEnabled: true,
                            sfSymbol: tmplExec ? "terminal" : "doc.text"
                        )
                        appState.addCustomNewFileTemplate(newTmpl)
                    }
                    editingTemplateID = nil
                    showNewTemplateSheet = false
                    ToastHUDController.shared.show(message: OmniL10n.locf("已保存模板「%@」", "\(finalTitle)"), symbol: "checkmark.circle.fill", accent: .green)
                }
            }
        }
        .padding(18)
        .frame(width: 520)
    }

    // MARK: - Helpers

    private func updateApp(_ updated: RightClickManagedApp) {
        var next = appState.rightClickConfig
        if let idx = next.apps.firstIndex(where: { $0.id == updated.id }) {
            next.apps[idx] = updated
            appState.updateRightClickConfig(next)
        }
    }

    private func utilityBinding(_ keyPath: WritableKeyPath<RightClickUtilityToggles, Bool>) -> Binding<Bool> {
        Binding(
            get: { appState.rightClickConfig.utilities[keyPath: keyPath] },
            set: { val in
                var next = appState.rightClickConfig
                next.utilities[keyPath: keyPath] = val
                appState.updateRightClickConfig(next)
            }
        )
    }

    private func openAppPicker() {
        appPickerQuery = ""
        showAppPickerSheet = true
        DispatchQueue.global(qos: .userInitiated).async {
            let apps = LocalSearchEngine.scanInstalledApplications()
            Task { @MainActor in
                scannedApps = apps
            }
        }
    }

    private func addManagedApp(_ app: DiscoveredApp, isTerminal: Bool) {
        let managed = RightClickManagedApp(
            appName: app.displayName,
            appPath: app.path,
            bundleIdentifier: app.bundleIdentifier,
            enableOpenSelectedFiles: !isTerminal,
            enableOpenCurrentDirectory: !isTerminal,
            enableEnterTerminal: isTerminal,
            isEnabled: true
        )
        appState.addRightClickApp(managed)
        ToastHUDController.shared.show(message: OmniL10n.locf("已添加「%@」", "\(app.displayName)"), symbol: "checkmark.circle.fill", accent: .green)
    }

    private func browseCustomAppBundle() {
        let panel = NSOpenPanel()
        panel.title = OmniL10n.loc("选择要添加到右键助手的应用程序")
        panel.allowedContentTypes = [.applicationBundle]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        guard panel.runModal() == .OK, let url = panel.url else { return }

        let name = FileManager.default.displayName(atPath: url.path)
            .replacingOccurrences(of: ".app", with: "", options: [.caseInsensitive, .anchored, .backwards])
        let info = NSDictionary(contentsOf: url.appendingPathComponent("Contents/Info.plist")) as? [String: Any]
        let bundleID = (info?["CFBundleIdentifier"] as? String) ?? ""
        let lower = name.lowercased()
        let looksTerminal = lower.contains("term") || lower.contains("warp") || lower.contains("kitty") || lower.contains("alacritty") || lower.contains("ghostty")

        appState.addRightClickApp(RightClickManagedApp(
            appName: name,
            appPath: url.standardizedFileURL.path,
            bundleIdentifier: bundleID,
            enableOpenSelectedFiles: !looksTerminal,
            enableOpenCurrentDirectory: !looksTerminal,
            enableEnterTerminal: looksTerminal,
            isEnabled: true
        ))
        ToastHUDController.shared.show(message: OmniL10n.locf("已添加「%@」", "\(name)"), symbol: "checkmark.circle.fill", accent: .green)
    }

    private func refreshInstallStates() {
        installedIDs = Set(generatedActions.filter { RightClickHelperEngine.isInstalled($0) }.map(\.id))
    }

    private func toggleInstall(_ action: FinderQuickAction, currentlyInstalled: Bool) {
        do {
            if currentlyInstalled {
                try RightClickHelperEngine.uninstallAction(action)
                ToastHUDController.shared.show(message: OmniL10n.locf("已移除右键项「%@」", "\(action.name)"), symbol: "trash", accent: .secondary)
            } else {
                try RightClickHelperEngine.installAction(action)
                ToastHUDController.shared.show(message: OmniL10n.locf("已安装「%@」到访达快速操作", "\(action.name)"), symbol: "checkmark.circle.fill", accent: .green)
            }
            RightClickHelperEngine.refreshServicesRegistry()
            refreshInstallStates()
        } catch {
            ToastHUDController.shared.show(message: OmniL10n.locf("操作失败：%@", "\(error.localizedDescription)"), symbol: "exclamationmark.triangle.fill", accent: .red)
        }
    }

    private func syncWorkflowsToFinder() {
        let config = appState.rightClickConfig
        DispatchQueue.global(qos: .userInitiated).async {
            let result = RightClickHelperEngine.syncInstalledWorkflows(for: config)
            RightClickHelperEngine.refreshServicesRegistry()
            Task { @MainActor in
                refreshInstallStates()
                ToastHUDController.shared.show(
                    message: OmniL10n.locf("已同步安装 %@ 项、清理 %@ 项旧操作", "\(result.installed)", "\(result.removed)") + (result.failed > 0 ? OmniL10n.locf("（%@ 项失败）", "\(result.failed)") : ""),
                    symbol: result.failed > 0 ? "exclamationmark.triangle.fill" : "checkmark.seal.fill",
                    accent: result.failed > 0 ? .orange : .green
                )
            }
        }
    }

    private func uninstallAll() {
        let actionsSnapshot = generatedActions
        DispatchQueue.global(qos: .userInitiated).async {
            var success = 0
            var failed = 0
            for action in actionsSnapshot {
                do {
                    try RightClickHelperEngine.uninstallAction(action)
                    success += 1
                } catch {
                    failed += 1
                }
            }
            // Also clean up any orphan OmniKit workflows in ~/Library/Services
            let emptyConfig = RightClickHelperConfig(apps: [], templates: [], utilities: RightClickUtilityToggles(copyPosixPath: false, copyEscapedPath: false, fileSHA256: false, sendToDropShelf: false, toggleHiddenFiles: false))
            let swept = RightClickHelperEngine.syncInstalledWorkflows(for: emptyConfig)
            let totalRemoved = success + swept.removed
            RightClickHelperEngine.refreshServicesRegistry()
            Task { @MainActor in
                refreshInstallStates()
                ToastHUDController.shared.show(
                    message: failed == 0 ? OmniL10n.locf("已清理所有 %@ 项 OmniKit 访达右键项", "\(totalRemoved)") : OmniL10n.locf("已卸载 %@ 项，%@ 项卸载失败", "\(totalRemoved)", "\(failed)"),
                    symbol: failed == 0 ? "trash" : "exclamationmark.triangle.fill",
                    accent: failed == 0 ? .secondary : .orange
                )
            }
        }
    }

    private func toggleHiddenFiles(_ show: Bool) {
        showHiddenFiles = show
        DispatchQueue.global(qos: .userInitiated).async {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
            p.arguments = ["write", "com.apple.finder", "AppleShowAllFiles", "-bool", show ? "YES" : "NO"]
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
            do {
                try p.run()
                p.waitUntilExit()
                guard p.terminationStatus == 0 else { return }
                Task { @MainActor in
                    showRestartFinderConfirm = true
                }
            } catch {
                // ignore launch failure cleanly
            }
        }
    }

    private func restartFinder() {
        DispatchQueue.global(qos: .userInitiated).async {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
            p.arguments = ["Finder"]
            p.standardOutput = FileHandle.nullDevice
            p.standardError = FileHandle.nullDevice
            do {
                try p.run()
                p.waitUntilExit()
            } catch {
                // ignore launch failure cleanly
            }
        }
    }
}
