import AppKit
import OmniKitCore
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Bindable var appState: AppState
    @State private var recordingAction: HotkeyAction?
    @State private var recordingWindow: NSWindow?
    @State private var recorderMonitor: Any?
    @State private var launchAtLogin: Bool = (SMAppService.mainApp.status == .enabled)

    private enum SettingsSection: Int, CaseIterable, Identifiable {
        case modules = 0
        case menuBar = 1
        case shortcuts = 2
        case general = 3
        case permissions = 4

        var id: Int { rawValue }

        var title: String {
            switch self {
            case .modules: return "模块开关"
            case .menuBar: return "菜单栏监控"
            case .shortcuts: return "全局快捷键"
            case .general: return "交互与外观"
            case .permissions: return "系统权限"
            }
        }

        func localizedTitle(for lang: AppLanguage) -> String {
            guard OmniL10n.resolvedLanguage(for: lang) == .en else { return title }
            switch self {
            case .modules: return "Modules & Presets"
            case .menuBar: return "Menu Bar"
            case .shortcuts: return "Shortcuts"
            case .general: return "General & Sync"
            case .permissions: return "Permissions"
            }
        }

        var sfSymbol: String {
            switch self {
            case .modules: return "square.grid.2x2"
            case .menuBar: return "menubar.rectangle"
            case .shortcuts: return "keyboard"
            case .general: return "slider.horizontal.3"
            case .permissions: return "lock.shield"
            }
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            // Modern macOS Sidebar
            VStack(alignment: .leading, spacing: 4) {
                ForEach(SettingsSection.allCases) { sec in
                    let selected = appState.selectedSettingsTab == sec.rawValue
                    Button {
                        if sec != .shortcuts { stopRecording() }
                        appState.selectedSettingsTab = sec.rawValue
                    } label: {
                        HStack(spacing: 9) {
                            Image(systemName: sec.sfSymbol)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(selected ? Color.accentColor : .secondary)
                                .frame(width: 18)
                            Text(sec.localizedTitle(for: appState.appLanguage))
                                .font(.system(size: 13, weight: selected ? .semibold : .regular))
                                .foregroundStyle(.primary)
                            Spacer()
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(selected ? Color.accentColor.opacity(0.15) : Color.clear)
                        )
                    }
                    .buttonStyle(.plain)
                }

                Spacer()

                Text("OmniKit v\(OmniKitMetadata.version)")
                    .font(OmniFont.caption)
                    .foregroundStyle(.tertiary)
                    .padding(.horizontal, 10)
                    .padding(.bottom, 8)
            }
            .padding(12)
            .frame(width: 184)
            .background(OmniPalette.subtleSurface(colorScheme))

            Divider().opacity(0.5)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    switch SettingsSection(rawValue: appState.selectedSettingsTab) ?? .modules {
                    case .modules: modulesTab
                    case .menuBar: menuBarTab
                    case .shortcuts: shortcutsTab
                    case .general: generalTab
                    case .permissions: permissionsTab
                    }
                }
                .padding(16)
            }
        }
        .onAppear {
            appState.permissionManager.refresh()
            launchAtLogin = (SMAppService.mainApp.status == .enabled)
        }
        .onChange(of: appState.selectedSettingsTab) { _, newTab in
            if newTab != SettingsSection.shortcuts.rawValue {
                stopRecording()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            appState.permissionManager.refresh()
            launchAtLogin = (SMAppService.mainApp.status == .enabled)
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didResignKeyNotification)) { note in
            if let win = note.object as? NSWindow, win === recordingWindow {
                stopRecording()
            }
        }
        .onDisappear {
            stopRecording()
        }
    }

    private var modulesTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            OmniCard(padding: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("场景角色一键预设")
                                .font(.system(size: 13.5, weight: .semibold))
                            Text("按你的使用习惯一键配置模块开关、托盘 8 宫格快捷入口与菜单栏遥测指标")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if let active = appState.activeRolePreset {
                            OmniBadge(text: "当前：\(active.title)", color: Color(hex: active.accentHex), showDot: true)
                        }
                    }

                    HStack(spacing: 8) {
                        ForEach(RolePresetKind.allCases) { kind in
                            let spec = RolePresetEngine.spec(for: kind)
                            let selected = appState.activeRolePreset == kind
                            Button {
                                appState.applyRolePreset(kind)
                            } label: {
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack(spacing: 5) {
                                        Image(systemName: kind.sfSymbol)
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundStyle(Color(hex: kind.accentHex))
                                        Text(OmniL10n.presetTitle(kind, lang: appState.appLanguage))
                                            .font(.system(size: 12.5, weight: .semibold))
                                    }
                                    Text("\(spec.enabledModules.count) " + OmniL10n.tr("个模块", "modules", lang: appState.appLanguage))
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(.secondary)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(10)
                                .background(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .fill(selected ? Color(hex: kind.accentHex).opacity(0.16) : Color.primary.opacity(0.04))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .strokeBorder(selected ? Color(hex: kind.accentHex) : Color.clear, lineWidth: 1.25)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }

            Text("按需精细微调模块开关（停用模块的后台采样与快捷键立即释放；息屏睡眠时自动暂停轮询省电）")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)

            ForEach(OmniModuleDescriptor.all) { mod in
                OmniCard(padding: 12) {
                    HStack(spacing: 12) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                                .fill(Color(hex: mod.accentHex).opacity(0.15))
                                .frame(width: 34, height: 34)
                            Image(systemName: mod.sfSymbol)
                                .font(.system(size: 14.5, weight: .semibold))
                                .foregroundStyle(Color(hex: mod.accentHex))
                        }

                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(OmniL10n.moduleName(mod, lang: appState.appLanguage))
                                    .font(.system(size: 13.5, weight: .semibold))
                                if let shortcut = appState.shortcutLabel(for: mod) {
                                    ShortcutBadge(text: shortcut)
                                }
                            }
                            Text(OmniL10n.moduleSubtitle(mod, lang: appState.appLanguage))
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        Toggle("", isOn: Binding(
                            get: { appState.isEnabled(mod.id) },
                            set: { appState.setModule(mod.id, enabled: $0) }
                        ))
                        .labelsHidden()
                        .toggleStyle(.switch)
                    }
                }
            }
        }
    }

    private var menuBarTab: some View {
        VStack(alignment: .leading, spacing: 16) {
            OmniCard(padding: 14) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("顶部菜单栏实时双行预览")
                            .font(.system(size: 13.5, weight: .semibold))
                        Text("下方开关改动将实时同步到顶部状态栏，固定槽位宽度避免数值跳动")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }

                    Spacer(minLength: 12)

                    MenuBarStatusLabelView(appState: appState)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.08)))
                }
            }

            OmniCard {
                VStack(alignment: .leading, spacing: 11) {
                    Text("菜单栏遥测读数开关（固定槽位宽度防抖动）")
                        .font(.system(size: 13.5, weight: .semibold))
                    Toggle("显示 CPU 使用率 (双行微排版)", isOn: $appState.showCPUInMenuBar)
                    Toggle("显示 GPU 使用率", isOn: $appState.showGPUInMenuBar)
                    Toggle("显示内存占用百分比", isOn: $appState.showMemoryInMenuBar)
                    Toggle("显示实时网速 (↑上行 / ↓下行双行)", isOn: $appState.showNetInMenuBar)
                    Toggle("显示磁盘 I/O 速率 (R / W 双行)", isOn: $appState.showDiskIOInMenuBar)
                    Toggle("显示电池电量与充电状态", isOn: $appState.showBatteryInMenuBar)
                    Toggle("在菜单栏显示下一场会议倒计时（60 分钟内）", isOn: $appState.showNextMeetingInMenuBar)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            OmniCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text("菜单栏图标折叠收纳 (Ice / Hidden Bar)")
                        .font(.system(size: 13.5, weight: .semibold))
                    Toggle("在顶部菜单栏启用图标折叠收纳栏 (< |)", isOn: $appState.enableMenuBarCollapse)
                    Text("开启后，按住 ⌘ 键拖动不常用的第三方菜单栏图标到「|」左侧，即可点击「<」一键折叠隐藏，拯救刘海屏空间。")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    if appState.enableMenuBarCollapse {
                        HStack(spacing: 10) {
                            OmniActionButton(title: "切换折叠/展开", systemImage: "menubar.rectangle", role: .secondary, height: 26) {
                                appState.onToggleMenuBarCollapse?()
                            }
                            Text("自动重新隐藏:")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                            OmniSegmentedControl(
                                options: [(0, "关闭"), (8, "8 秒"), (15, "15 秒")],
                                selection: $appState.menuBarAutoRehideSeconds
                            )
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            OmniCard {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("托盘弹窗 8 宫格快捷入口定制（当前已选 \(appState.popoverTileIDs.count)/8）")
                                .font(.system(size: 13.5, weight: .semibold))
                            Text("勾选最常用的工具固定在托盘弹窗主面板上")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        OmniActionButton(title: "恢复默认", role: .secondary, height: 24) {
                            appState.popoverTileIDs = PopoverTileID.defaultEight
                        }
                    }

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 120, maximum: 150), spacing: 8)], spacing: 8) {
                        ForEach(PopoverTileID.allCases) { tile in
                            let selected = appState.popoverTileIDs.contains(tile)
                            Button {
                                appState.togglePopoverTile(tile)
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: tile.sfSymbol)
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(Color(hex: tile.accentHex))
                                    Text(tile.title)
                                        .font(.system(size: 12, weight: selected ? .semibold : .regular))
                                    Spacer(minLength: 0)
                                    if selected {
                                        Image(systemName: "checkmark.circle.fill")
                                            .font(.system(size: 11))
                                            .foregroundStyle(Color.accentColor)
                                    }
                                }
                                .padding(.horizontal, 9)
                                .frame(height: 30)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(selected ? Color.accentColor.opacity(0.14) : Color.primary.opacity(0.05))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .strokeBorder(selected ? Color.accentColor.opacity(0.45) : Color.clear, lineWidth: 0.9)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private var generalTab: some View {
        VStack(alignment: .leading, spacing: 16) {
            OmniCard {
                VStack(alignment: .leading, spacing: 12) {
                    Text(OmniL10n.tr("外观主题与界面语言", "Appearance & Language", lang: appState.appLanguage))
                        .font(OmniFont.cardTitle)
                    OmniSegmentedControl(
                        options: AppAppearanceMode.allCases.map { ($0, $0.title) },
                        selection: $appState.appearanceMode
                    )
                    OmniSegmentedControl(
                        options: AppLanguage.allCases.map { ($0, $0.title) },
                        selection: $appState.appLanguage
                    )
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            OmniCard {
                VStack(alignment: .leading, spacing: 12) {
                    Text("系统集成与交互习惯")
                        .font(.system(size: 13.5, weight: .semibold))

                    Toggle("登录 macOS 时自动启动 OmniKit", isOn: Binding(
                        get: { launchAtLogin },
                        set: { newVal in setLaunchAtLogin(enabled: newVal) }
                    ))

                    Toggle("拖拽文件左右晃动鼠标时自动呼出文件中转站", isOn: $appState.enableDropShelfShake)

                    Toggle("小型转换面板（时间戳/进制/Cron/Hash）失去焦点时自动关闭", isOn: $appState.autoCloseQuickPanelsOnBlur)

                    Toggle("所有独立工具窗默认置顶浮窗显示", isOn: $appState.defaultPanelsPinned)

                    Toggle("选中文本后自动显示快捷「译」气泡", isOn: Binding(
                        get: { appState.translationService.enableSelectionBadge },
                        set: { appState.translationService.enableSelectionBadge = $0 }
                    ))

                    Toggle("按住 Option 悬停取词即时翻译", isOn: Binding(
                        get: { appState.translationService.enableHoverTranslate },
                        set: { appState.translationService.enableHoverTranslate = $0 }
                    ))

                    Toggle("不可划词 App 启用视觉 OCR 悬停兜底（需屏幕录制权限）", isOn: Binding(
                        get: { appState.translationService.enableVisualOCRHover },
                        set: { appState.translationService.enableVisualOCRHover = $0 }
                    ))

                    Toggle("在程序坞 (Dock) 中显示应用图标", isOn: $appState.showDockIcon)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            OmniCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text("配置备份、云盘同步与换机迁移 (Schema v2)")
                        .font(.system(size: 13.5, weight: .semibold))
                    Text("完整包含模块开关、菜单栏指标、自定义快捷键、文本缩写规则、Hosts 方案、代码片段、便签与右键菜单")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)

                    HStack(spacing: 10) {
                        OmniActionButton(title: "导出配置备份…", systemImage: "square.and.arrow.up", role: .primary, height: 28) {
                            exportConfigBackup()
                        }
                        OmniActionButton(title: "导入配置恢复…", systemImage: "square.and.arrow.down", role: .secondary, height: 28) {
                            importConfigBackup()
                        }
                    }

                    Divider().opacity(0.45)

                    HStack(spacing: 8) {
                        Image(systemName: "icloud.fill")
                            .foregroundStyle(.cyan)
                        Text(appState.syncDirectoryPath.isEmpty
                             ? "未绑定 iCloud / 本地同步目录"
                             : appState.syncDirectoryPath)
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        OmniActionButton(title: "选择目录", role: .secondary, height: 24) {
                            chooseSyncFolder()
                        }
                        OmniActionButton(title: "使用 iCloud", role: .secondary, height: 24) {
                            appState.syncDirectoryPath = appState.resolvedDefaultICloudSyncURL().path
                        }
                    }

                    if !appState.syncDirectoryPath.isEmpty {
                        HStack(spacing: 8) {
                            OmniActionButton(title: "保存到同步目录", systemImage: "icloud.and.arrow.up", role: .secondary, height: 26) {
                                _ = appState.syncConfigToFolder()
                            }
                            OmniActionButton(title: "从同步目录恢复", systemImage: "icloud.and.arrow.down", role: .secondary, height: 26) {
                                _ = appState.pullConfigFromFolder()
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            OmniCard {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("版本与开源更新检查")
                            .font(.system(size: 13.5, weight: .semibold))
                        Spacer()
                        OmniBadge(text: "v\(OmniKitMetadata.version) · MIT", color: .blue)
                    }
                    HStack(spacing: 10) {
                        OmniActionButton(
                            title: appState.isCheckingUpdates ? "检查中…" : "检查 GitHub 新版本",
                            systemImage: "arrow.triangle.2.circlepath",
                            role: .secondary,
                            height: 28
                        ) {
                            appState.checkForUpdates()
                        }
                        if let webURL = OmniKitMetadata.releasesWebURL() {
                            OmniActionButton(title: "GitHub Releases", systemImage: "safari", role: .secondary, height: 28) {
                                NSWorkspace.shared.open(webURL)
                            }
                        }
                        if let info = appState.latestUpdateInfo {
                            if info.isUpdateAvailable {
                                OmniActionButton(title: "下载 v\(info.latestVersion)", systemImage: "arrow.down.circle.fill", role: .primary, height: 28) {
                                    NSWorkspace.shared.open(info.dmgDownloadURL ?? info.htmlURL)
                                }
                            } else {
                                OmniBadge(text: "已是最新 v\(info.currentVersion)", color: .green, showDot: true)
                            }
                        } else if let err = appState.updateCheckError {
                            Text(err)
                                .font(.system(size: 11))
                                .foregroundStyle(.orange)
                                .lineLimit(1)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            OmniCard {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("自定义脚本指令扩展 (⌥Space)")
                            .font(.system(size: 13.5, weight: .semibold))
                        Spacer()
                        OmniBadge(text: "已加载 \(appState.customScripts.count) 个脚本", color: .cyan, showDot: true)
                    }
                    Text("将 .sh / .zsh / .py / .rb 脚本放入 Scripts 目录，支持通过 # @title: 注解自动注册到命令面板")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)

                    HStack(spacing: 10) {
                        OmniActionButton(title: "打开脚本目录", systemImage: "folder", role: .secondary, height: 28) {
                            try? FileManager.default.createDirectory(at: appState.scriptsDirectory, withIntermediateDirectories: true)
                            NSWorkspace.shared.activateFileViewerSelecting([appState.scriptsDirectory])
                        }
                        OmniActionButton(title: "重新扫描脚本", systemImage: "arrow.clockwise", role: .secondary, height: 28) {
                            appState.reloadCustomScripts()
                            ToastHUDController.shared.show(
                                message: "已扫描加载 \(appState.customScripts.count) 个自定义脚本",
                                symbol: "terminal",
                                accent: .green
                            )
                        }
                        Spacer()
                        OmniActionButton(title: "重新打开欢迎引导", systemImage: "sparkles", role: .secondary, height: 28) {
                            appState.onShowOnboarding?()
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func chooseSyncFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = "选择同步目录"
        if panel.runModal() == .OK, let url = panel.url {
            appState.syncDirectoryPath = url.path
        }
    }

    private func exportConfigBackup() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "OmniKit-Config-Backup.json"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let backup = appState.buildConfigBackup()
            let data = try ConfigBackupEngine.encode(backup)
            try data.write(to: url, options: .atomic)
            ToastHUDController.shared.show(message: "已导出配置备份到 \(url.lastPathComponent)", symbol: "checkmark.circle.fill", accent: .green)
        } catch {
            ToastHUDController.shared.show(message: "导出失败：\(error.localizedDescription)", symbol: "exclamationmark.triangle", accent: .red)
        }
    }

    private func importConfigBackup() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try Data(contentsOf: url)
            let backup = try ConfigBackupEngine.decode(data)
            appState.applyConfigBackup(backup)
            ToastHUDController.shared.show(message: "已成功导入并恢复配置", symbol: "checkmark.circle.fill", accent: .green)
        } catch {
            ToastHUDController.shared.show(message: "导入失败：文件格式无效", symbol: "exclamationmark.triangle", accent: .red)
        }
    }

    private var shortcutsTab: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("点击快捷键徽章后按下新组合键（必须包含 ⌘ / ⌥ / ⌃），按 Esc 取消录制")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                Spacer()
                OmniActionButton(title: "恢复默认快捷键", systemImage: "arrow.counterclockwise", role: .secondary, height: 26) {
                    stopRecording()
                    appState.hotkeyManager.resetAllToDefaults { appState.isEnabled($0) }
                    ToastHUDController.shared.show(message: "已恢复全部默认快捷键", symbol: "keyboard", accent: .blue)
                }
            }

            ForEach(HotkeyAction.allCases, id: \.rawValue) { action in
                let isRecording = recordingAction == action
                let isHotkeyDisabled = appState.hotkeyManager.isDisabled(action)
                OmniCard(padding: 11, highlightBorder: isRecording ? .accentColor : nil) {
                    HStack(spacing: 10) {
                        Text(action.title)
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(isHotkeyDisabled ? .secondary : .primary)
                        Spacer()
                        if let mod = action.requiredModule, !appState.isEnabled(mod) {
                            OmniBadge(text: "模块已停用", color: .secondary)
                        }
                        Button {
                            if isRecording {
                                stopRecording()
                            } else {
                                startRecording(for: action)
                            }
                        } label: {
                            if isRecording {
                                OmniBadge(text: "请按下新快捷键…", color: .accentColor, showDot: true)
                            } else {
                                ShortcutBadge(text: appState.hotkeyManager.displayLabel(for: action))
                                    .opacity(isHotkeyDisabled ? 0.45 : 1.0)
                            }
                        }
                        .buttonStyle(.plain)

                        Toggle("", isOn: Binding(
                            get: { !isHotkeyDisabled },
                            set: { enabled in
                                appState.hotkeyManager.setDisabled(!enabled, for: action) { appState.isEnabled($0) }
                            }
                        ))
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .controlSize(.small)
                        .help(isHotkeyDisabled ? "已禁用此快捷键（不与 IDE/设计软件冲突）" : "已启用此快捷键")
                    }
                }
            }
        }
    }

    private var permissionsTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("仅在使用截图/窗口分屏/自动粘贴时才需要以下 macOS 系统授权：")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                Spacer()
                OmniActionButton(title: "刷新权限状态", systemImage: "arrow.clockwise", role: .secondary, height: 26) {
                    appState.permissionManager.refresh()
                }
            }

            ForEach(SystemPermission.allCases, id: \.self) { perm in
                let granted = appState.permissionManager.isGranted(perm)
                OmniCard(padding: 14) {
                    HStack(spacing: 14) {
                        Image(systemName: granted ? "checkmark.shield.fill" : "exclamationmark.shield.fill")
                            .font(.title2)
                            .foregroundStyle(granted ? .green : .orange)

                        VStack(alignment: .leading, spacing: 3) {
                            HStack {
                                Text(OmniL10n.permissionTitle(perm, lang: appState.appLanguage))
                                    .font(.system(size: 14, weight: .semibold))
                                OmniBadge(
                                    text: granted ? OmniL10n.tr("已授权", "Granted", lang: appState.appLanguage) : OmniL10n.tr("未授权", "Not Granted", lang: appState.appLanguage),
                                    color: granted ? .green : .orange,
                                    showDot: true
                                )
                            }
                            Text(OmniL10n.permissionReason(perm, lang: appState.appLanguage))
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        OmniActionButton(
                            title: granted ? "打开系统设置" : "请求授权",
                            role: granted ? .secondary : .primary,
                            height: 28
                        ) {
                            appState.permissionManager.request(perm)
                        }
                    }
                }
            }

            OmniCard(padding: 14) {
                HStack(spacing: 14) {
                    Image(systemName: "stethoscope")
                        .font(.title2)
                        .foregroundStyle(Color.accentColor)

                    VStack(alignment: .leading, spacing: 3) {
                        Text("系统诊断与问题反馈")
                            .font(.system(size: 14, weight: .semibold))
                        Text("一键复制当前系统版本、硬件遥测、权限状态与活跃模块清单，方便测试排查或提交 Issue")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    OmniActionButton(title: "复制诊断报告", systemImage: "doc.on.clipboard", role: .secondary, height: 28) {
                        copyDiagnosticsReport()
                    }
                }
            }
        }
    }

    private func copyDiagnosticsReport() {
        let metrics = appState.metrics
        let osVersion = ProcessInfo.processInfo.operatingSystemVersionString
        let enabledList = OmniModuleDescriptor.all
            .filter { appState.isEnabled($0.id) }
            .map { $0.id.rawValue }
            .joined(separator: ", ")
        let permLines = SystemPermission.allCases.map { perm in
            "- \(perm.title): \(appState.permissionManager.isGranted(perm) ? "已授权" : "未授权")"
        }.joined(separator: "\n")

        let report = """
        # OmniKit 诊断报告
        - 生成时间: \(ISO8601DateFormatter().string(from: Date()))
        - macOS 版本: \(osVersion)
        - 机型 / 芯片: \(metrics.modelIdentifier) / \(metrics.cpuBrand)
        - CPU / GPU / 内存 / 磁盘: \(String(format: "%.1f%%", metrics.cpuTotal)) / \(String(format: "%.1f%%", metrics.gpuUtilizationPercent)) / \(SystemMetricsFormatter.formatBytes(metrics.memoryUsedBytes))/\(SystemMetricsFormatter.formatBytes(metrics.memoryTotalBytes)) / \(SystemMetricsFormatter.formatBytes(metrics.diskUsedBytes))/\(SystemMetricsFormatter.formatBytes(metrics.diskTotalBytes))
        - 主网卡 / 内网 IP: \(metrics.primaryInterface) (\(metrics.localIPAddress))
        - 活跃内网穿透: \(appState.tunnelService.activeTunnelCount) 条
        - 抓包代理状态: \(appState.packetCaptureService.isRunning ? "运行中 (端口 \(appState.packetCaptureService.port))" : "未开启")
        - 已启用模块: \(enabledList)

        ## 系统权限状态
        \(permLines)
        """
        appState.clipboardService.copyPlainText(report, toastMessage: "已复制 Markdown 系统诊断报告")
    }

    private func setLaunchAtLogin(enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            launchAtLogin = (SMAppService.mainApp.status == .enabled) || enabled
            ToastHUDController.shared.show(
                message: enabled ? "已启用开机自动启动" : "已关闭开机自动启动",
                symbol: "power.circle.fill",
                accent: enabled ? .green : .secondary
            )
        } catch {
            launchAtLogin = (SMAppService.mainApp.status == .enabled)
            ToastHUDController.shared.show(
                message: "将 OmniKit.app 拖入「应用程序」文件夹后即可注册开机自启",
                symbol: "exclamationmark.triangle",
                accent: .orange
            )
        }
    }

    private func startRecording(for action: HotkeyAction) {
        stopRecording()
        recordingAction = action
        let targetWindow = NSApp.keyWindow
        recordingWindow = targetWindow
        appState.isRecordingHotkey = true
        recorderMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if let targetWindow, event.window !== targetWindow {
                return event
            }
            if event.keyCode == 53 {
                stopRecording()
                return nil
            }
            if let combo = HotkeyCombo.fromNSEvent(event) {
                if let err = appState.hotkeyManager.setCustomCombo(combo, for: action, isModuleEnabled: { appState.isEnabled($0) }) {
                    stopRecording()
                    ToastHUDController.shared.show(
                        message: err,
                        symbol: "exclamationmark.triangle.fill",
                        accent: .red
                    )
                    return nil
                }
                stopRecording()
                ToastHUDController.shared.show(
                    message: "已更新「\(action.title)」为 \(combo.displayLabel)",
                    symbol: "keyboard",
                    accent: .green
                )
                return nil
            }
            return nil
        }
    }

    private func stopRecording() {
        recordingAction = nil
        recordingWindow = nil
        appState.isRecordingHotkey = false
        if let recorderMonitor {
            NSEvent.removeMonitor(recorderMonitor)
            self.recorderMonitor = nil
        }
    }
}
