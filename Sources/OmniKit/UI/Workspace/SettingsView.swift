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
    private struct PendingExtensionInstall: Identifiable {
        let id = UUID()
        let folderURL: URL
        let preview: InstalledOmniExtension
        let tempRootToCleanup: URL?
    }

    @State private var inspectedExtension: InstalledOmniExtension?
    @State private var runExtensionTarget: InstalledOmniExtension?
    @State private var runExtensionArgInput = ""
    @State private var pendingUninstallExtension: InstalledOmniExtension?
    @State private var pendingInstallExtension: PendingExtensionInstall?
    @State private var lastPendingTempCleanup: URL?
    @State private var archiveImportGen: Int = 0
    @State private var showCreateExtensionSheet = false
    @State private var showCreateWorkflowSheet = false
    @State private var editingWorkflowID: UUID? = nil
    @State private var newWorkflowName = ""
    @State private var newWorkflowSteps: [PipelineStepKind] = [.readClipboard, .translateText, .copyToClipboard]
    @State private var newWorkflowTargetLang: TranslationLanguage? = nil
    @State private var showResetWorkflowsConfirm = false
    @State private var pendingDeleteWorkflow: WorkflowPipeline? = nil
    @State private var showCreateSceneSheet = false
    @State private var newSceneName = ""
    @State private var newSceneFocus: Int = 1 // 0=unchanged, 1=on, 2=off
    @State private var newSceneKeepAwake: Int = 0
    @State private var newSceneCollapseBar: Int = 1
    @State private var newSceneWorkspaceID: UUID? = nil
    @State private var newSceneWorkflowID: UUID? = nil
    @State private var pendingDeleteScene: WorkspaceScene? = nil
    @State private var pendingDeleteRule: AutomationRule? = nil
    @State private var showResetScenesConfirm = false
    @State private var showResetRulesConfirm = false
    @State private var showCreateRuleSheet = false
    @State private var newRuleName = ""
    @State private var newRuleTriggerIndex = 0
    @State private var newRuleActionIndex = 0
    @State private var newRuleActionBoolOn = true
    @State private var newRuleVolumeNeedle = ""
    @State private var newRuleTargetSceneID: UUID? = nil
    @State private var newRuleToastText = ""
    @State private var newRuleThreshold = 20
    @State private var newRuleHour = 9
    @State private var newRuleMinute = 0
    @State private var showAutomationLogs = false
    @State private var catalogCategory: String? = nil
    @State private var isImportingExtensionArchive = false
    @State private var showDiagnosticReviewSheet = false
    @State private var diagnosticNotesDraft = ""
    @State private var newExtID = ""
    @State private var newExtName = ""
    @State private var newExtTrigger = ""
    @State private var newExtOutputMode: ExtensionOutputMode = .list
    @State private var newExtUsePython = true

    @State private var moduleSearchQuery = ""
    @State private var shortcutSearchQuery = ""
    @State private var aiKeyDraft = ""

    private enum SettingsSection: Int, CaseIterable, Identifiable {
        case modules = 0
        case aiService = 1
        case menuBar = 2
        case shortcuts = 3
        case general = 4
        case permissions = 5
        case workflows = 6
        case extensions = 7

        var id: Int { rawValue }

        var title: String {
            switch self {
            case .modules: return OmniL10n.loc("模块开关")
            case .aiService: return OmniL10n.loc("AI 服务")
            case .menuBar: return OmniL10n.loc("菜单栏监控")
            case .shortcuts: return OmniL10n.loc("全局快捷键")
            case .general: return OmniL10n.loc("通用设置")
            case .permissions: return OmniL10n.loc("系统权限")
            case .workflows: return OmniL10n.loc("动作串联")
            case .extensions: return OmniL10n.loc("脚本与扩展")
            }
        }

        func localizedTitle(for lang: AppLanguage) -> String {
            guard OmniL10n.resolvedLanguage(for: lang) == .en else { return title }
            switch self {
            case .modules: return "Modules & Presets"
            case .aiService: return "AI & Models"
            case .menuBar: return "Menu Bar"
            case .shortcuts: return "Shortcuts"
            case .general: return "General & Sync"
            case .permissions: return "Permissions"
            case .workflows: return "Workflows"
            case .extensions: return "Extensions"
            }
        }

        var sfSymbol: String {
            switch self {
            case .modules: return "square.grid.2x2"
            case .aiService: return "sparkles"
            case .menuBar: return "menubar.rectangle"
            case .shortcuts: return "keyboard"
            case .general: return "slider.horizontal.3"
            case .permissions: return "lock.shield"
            case .workflows: return "arrow.triangle.branch"
            case .extensions: return "puzzlepiece.extension"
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
                    case .aiService: aiServiceTab
                    case .menuBar: menuBarTab
                    case .shortcuts: shortcutsTab
                    case .general: generalTab
                    case .permissions: permissionsTab
                    case .workflows: workflowsTab
                    case .extensions: extensionsTab
                    }
                }
                .padding(16)
            }
        }
        .onAppear {
            appState.permissionManager.refresh()
            launchAtLogin = (SMAppService.mainApp.status == .enabled)
            aiKeyDraft = appState.aiService.config.apiKey
        }
        .onChange(of: appState.aiService.config.provider) { _, _ in
            aiKeyDraft = appState.aiService.config.apiKey
        }
        .onChange(of: appState.aiService.config.apiKey) { _, newKey in
            if aiKeyDraft != newKey {
                aiKeyDraft = newKey
            }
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
            cleanupPendingTempRoot()
        }
        .sheet(item: $pendingInstallExtension, onDismiss: {
            cleanupPendingTempRoot()
        }) { pending in
            let ext = pending.preview
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Image(systemName: ext.manifest.sfSymbol ?? "puzzlepiece.extension.fill")
                        .font(.title3)
                        .foregroundStyle(.cyan)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(OmniL10n.locf("确认安装扩展「%@」？", lang: appState.appLanguage, ext.manifest.name))
                            .font(.system(size: 15, weight: .bold))
                        Text("v\(ext.manifest.version) · \(ext.manifest.author) · \(ext.manifest.entryScript)")
                            .font(OmniFont.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                Label(ext.manifest.permissionDisclosure, systemImage: "exclamationmark.shield.fill")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                if appState.installedExtensions.contains(where: { $0.id == ext.id }) {
                    Label(OmniL10n.loc("检测到同 ID 已安装扩展，继续安装将覆盖现有版本"), systemImage: "arrow.triangle.2.circlepath.circle.fill")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ScrollView {
                    Text(ext.scriptSourcePreview.isEmpty ? appState.t("(脚本为空)", "(Empty script)") : ext.scriptSourcePreview)
                        .font(.system(size: 11.5, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 8).fill(OmniPalette.subtleSurface(colorScheme)))
                }
                HStack {
                    Spacer()
                    OmniActionButton(title: appState.t("取消", "Cancel"), role: .secondary, height: 28) {
                        pendingInstallExtension = nil
                    }
                    OmniActionButton(title: OmniL10n.loc("确认安装并启用", lang: appState.appLanguage), systemImage: "checkmark.circle.fill", role: .primary, height: 28) {
                        let url = pending.folderURL
                        let tempRoot = pending.tempRootToCleanup
                        lastPendingTempCleanup = nil
                        pendingInstallExtension = nil
                        _ = appState.installExtension(from: url)
                        if let tempRoot {
                            try? FileManager.default.removeItem(at: tempRoot)
                        }
                    }
                }
            }
            .padding(16)
            .frame(width: 560, height: 420)
        }
        .sheet(isPresented: $showCreateWorkflowSheet) {
            createWorkflowSheet
        }
        .sheet(isPresented: $showDiagnosticReviewSheet) {
            diagnosticReviewSheet
        }
        .alert(OmniL10n.loc("确认恢复默认工作流？"), isPresented: $showResetWorkflowsConfirm) {
            Button(OmniL10n.loc("取消"), role: .cancel) {}
            Button(OmniL10n.loc("恢复默认"), role: .destructive) {
                appState.resetDefaultWorkflowPipelines()
            }
        } message: {
            Text(OmniL10n.loc("此操作将重置动作串联列表，自定义工作流将被移除。"))
        }
        .alert(
            OmniL10n.loc("确认删除此工作流？"),
            isPresented: Binding(
                get: { pendingDeleteWorkflow != nil },
                set: { if !$0 { pendingDeleteWorkflow = nil } }
            )
        ) {
            Button(OmniL10n.loc("取消"), role: .cancel) { pendingDeleteWorkflow = nil }
            Button(OmniL10n.loc("删除"), role: .destructive) {
                if let wf = pendingDeleteWorkflow {
                    appState.removeWorkflowPipeline(id: wf.id)
                    pendingDeleteWorkflow = nil
                }
            }
        } message: {
            Text(pendingDeleteWorkflow?.name ?? "")
        }
        .alert(
            OmniL10n.loc("确认卸载扩展？", lang: appState.appLanguage),
            isPresented: Binding(
                get: { pendingUninstallExtension != nil },
                set: { if !$0 { pendingUninstallExtension = nil } }
            )
        ) {
            Button(OmniL10n.loc("取消", lang: appState.appLanguage), role: .cancel) {
                pendingUninstallExtension = nil
            }
            Button(OmniL10n.loc("卸载", lang: appState.appLanguage), role: .destructive) {
                if let target = pendingUninstallExtension {
                    pendingUninstallExtension = nil
                    appState.uninstallExtension(id: target.id)
                }
            }
        } message: {
            if let target = pendingUninstallExtension {
                Text(OmniL10n.locf("将从本地移除扩展「%@」及其脚本文件。", lang: appState.appLanguage, target.manifest.name))
            }
        }
        .sheet(item: $inspectedExtension) { ext in
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Image(systemName: ext.manifest.sfSymbol ?? "puzzlepiece.extension.fill")
                        .font(.title3)
                        .foregroundStyle(.cyan)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(ext.manifest.name)
                            .font(.system(size: 15, weight: .bold))
                        Text("v\(ext.manifest.version) · \(ext.manifest.author) · \(ext.manifest.entryScript)")
                            .font(OmniFont.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    OmniActionButton(title: appState.t("关闭", "Close"), role: .secondary, height: 26) {
                        inspectedExtension = nil
                    }
                }
                Label(ext.manifest.permissionDisclosure, systemImage: "exclamationmark.shield")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                ScrollView {
                    Text(ext.scriptSourcePreview.isEmpty ? appState.t("(脚本为空)", "(Empty script)") : ext.scriptSourcePreview)
                        .font(.system(size: 11.5, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 8).fill(OmniPalette.subtleSurface(colorScheme)))
                }
            }
            .padding(16)
            .frame(width: 560, height: 380)
        }
        .sheet(isPresented: $showCreateExtensionSheet) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Image(systemName: "doc.badge.plus")
                        .font(.title3)
                        .foregroundStyle(.blue)
                    Text(OmniL10n.loc("新建社区扩展模板", lang: appState.appLanguage))
                        .font(.system(size: 15, weight: .bold))
                    Spacer()
                    OmniActionButton(title: appState.t("关闭", "Close"), role: .secondary, height: 24) {
                        showCreateExtensionSheet = false
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    OmniTextField(placeholder: OmniL10n.loc("扩展 ID（英文短横线，如 my-ext）", lang: appState.appLanguage), text: $newExtID)
                    OmniTextField(placeholder: OmniL10n.loc("扩展显示名称", lang: appState.appLanguage), text: $newExtName)
                    OmniTextField(placeholder: OmniL10n.loc("命令面板触发词（如 myext）", lang: appState.appLanguage), text: $newExtTrigger)
                    HStack(spacing: 12) {
                        Picker(OmniL10n.loc("输出模式", lang: appState.appLanguage), selection: $newExtOutputMode) {
                            Text(OmniL10n.loc("扩展列表 (List)")).tag(ExtensionOutputMode.list)
                            Text(OmniL10n.loc("悬浮预览窗 (Preview)")).tag(ExtensionOutputMode.preview)
                            Text(OmniL10n.loc("写入剪贴板 (Clipboard)")).tag(ExtensionOutputMode.clipboard)
                            Text(OmniL10n.loc("轻量提示 (Toast)")).tag(ExtensionOutputMode.toast)
                            Text(OmniL10n.loc("打开链接")).tag(ExtensionOutputMode.openURL)
                        }
                        .frame(width: 220)

                        Toggle("Python 3", isOn: $newExtUsePython)
                            .toggleStyle(.switch)
                    }
                }

                Spacer()

                HStack {
                    Spacer()
                    OmniActionButton(title: OmniL10n.loc("生成并在访达中打开", lang: appState.appLanguage), systemImage: "folder.badge.plus", role: .primary, height: 28) {
                        do {
                            let created = try ExtensionManifestEngine.createExtensionTemplate(
                                id: newExtID,
                                name: newExtName,
                                trigger: newExtTrigger,
                                outputMode: newExtOutputMode,
                                usePython: newExtUsePython,
                                in: appState.extensionsDirectory
                            )
                            appState.reloadExtensions()
                            showCreateExtensionSheet = false
                            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: created.scriptPath)])
                            ToastHUDController.shared.show(
                                message: OmniL10n.loc("已创建扩展模板", lang: appState.appLanguage) + " \(created.manifest.name)",
                                symbol: "checkmark.circle.fill",
                                accent: .green
                            )
                        } catch {
                            ToastHUDController.shared.show(message: error.localizedDescription, symbol: "exclamationmark.triangle", accent: .red)
                        }
                    }
                }
            }
            .padding(16)
            .frame(width: 480, height: 300)
        }
        .sheet(item: $runExtensionTarget) { ext in
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Image(systemName: ext.manifest.sfSymbol ?? "puzzlepiece.extension.fill")
                        .font(.title3)
                        .foregroundStyle(.cyan)
                    Text(ext.manifest.name)
                        .font(.system(size: 15, weight: .bold))
                    Spacer()
                    OmniActionButton(title: appState.t("关闭", "Close"), role: .secondary, height: 24) {
                        runExtensionTarget = nil
                    }
                }
                Text(ext.manifest.description)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                OmniTextField(
                    placeholder: ext.manifest.argument?.placeholder ?? OmniL10n.loc("输入扩展参数（可选）", lang: appState.appLanguage),
                    text: $runExtensionArgInput
                )
                HStack {
                    Spacer()
                    OmniActionButton(title: OmniL10n.loc("立即运行", lang: appState.appLanguage), systemImage: "play.fill", role: .primary, height: 28) {
                        let targetID = ext.id
                        let arg = runExtensionArgInput
                        runExtensionTarget = nil
                        appState.runExtension(id: targetID, argument: arg)
                    }
                }
            }
            .padding(16)
            .frame(width: 440, height: 200)
        }
    }

    private var modulesTab: some View {
        VStack(alignment: .leading, spacing: 12) {
            OmniCard(padding: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(appState.t("场景角色一键预设", "Role-Based Presets"))
                                .font(.system(size: 13.5, weight: .semibold))
                            Text(appState.t("按你的使用习惯一键配置模块开关、托盘 8 宫格快捷入口与菜单栏遥测指标",
                                            "Configure modules, popover bento grid, and menu bar sensors in one click"))
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if let active = appState.activeRolePreset {
                            OmniBadge(
                                text: appState.t("当前：", "Active: ") + OmniL10n.presetTitle(active, lang: appState.appLanguage),
                                color: Color(hex: active.accentHex),
                                showDot: true
                            )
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

            HStack(spacing: 10) {
                OmniSearchField(placeholder: OmniL10n.loc("筛选模块名称或功能说明…", lang: appState.appLanguage), text: $moduleSearchQuery)
                Text(appState.t("停用模块即时释放采样与快捷键", "Disabled modules release pollers & hotkeys"))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            let trimmedModQ = moduleSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let visibleModules = OmniModuleDescriptor.all.filter { mod in
                guard !trimmedModQ.isEmpty else { return true }
                return OmniL10n.moduleName(mod, lang: appState.appLanguage).lowercased().contains(trimmedModQ)
                    || OmniL10n.moduleSubtitle(mod, lang: appState.appLanguage).lowercased().contains(trimmedModQ)
                    || mod.name.lowercased().contains(trimmedModQ)
                    || mod.id.rawValue.lowercased().contains(trimmedModQ)
            }

            if visibleModules.isEmpty {
                OmniEmptyState(
                    icon: "square.grid.2x2",
                    title: OmniL10n.loc("没有匹配的模块", lang: appState.appLanguage),
                    subtitle: OmniL10n.loc("请尝试其他模块名或功能关键词", lang: appState.appLanguage)
                )
            } else {
                ForEach(visibleModules) { mod in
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
                            .tint(.green)
                        }
                    }
                }
            }
        }
    }

    private var aiServiceTab: some View {
        let ai = appState.aiService
        let moduleEnabled = appState.isEnabled(.aiAssistant)
        let badgeTuple: (String, Color) = {
            if !moduleEnabled {
                return (OmniL10n.loc("待配置 AI"), .orange)
            }
            switch ai.readiness {
            case .ready(let prov, let model):
                return ("\(prov.title) · \(model)", .green)
            case .probing:
                return (OmniL10n.loc("正在探测本机 AI 服务…"), .blue)
            case .missingAPIKey(let prov):
                return ("\(prov.title) · \(OmniL10n.loc("待配置 API Key"))", .orange)
            case .localOffline(let prov, _):
                return ("\(prov.title) · \(OmniL10n.loc("未启动"))", .orange)
            case .unconfigured:
                return (OmniL10n.loc("未配置（配好后全站工具自动激活 AI）"), .orange)
            }
        }()

        return VStack(alignment: .leading, spacing: 14) {
            OmniCard(padding: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(OmniL10n.loc("全局统一 AI 模型配置中心"))
                                .font(.system(size: 14, weight: .semibold))
                            Text(OmniL10n.loc("一次配置即可同时驱动 AI 助手、命令面板 (? / ai)、截图 OCR/识图、批量重命名、开发工具与翻译器 AI 引擎"))
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if !moduleEnabled {
                            OmniActionButton(title: OmniL10n.loc("点击启用"), systemImage: "power", role: .secondary, height: 24) {
                                appState.setModule(.aiAssistant, enabled: true)
                            }
                        }
                        OmniBadge(text: badgeTuple.0, color: badgeTuple.1, showDot: true)
                    }

                    Divider().opacity(0.45)

                    HStack(spacing: 6) {
                        ForEach(AIProviderPreset.allCases) { preset in
                            let selected = ai.config.provider == preset
                            Button {
                                ai.applyProviderPreset(preset)
                                aiKeyDraft = ai.config.apiKey
                            } label: {
                                Text(preset.title)
                                    .font(.system(size: 11.5, weight: selected ? .semibold : .medium))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(Capsule().fill(selected ? Color.accentColor : OmniPalette.subtleSurface(colorScheme)))
                                    .foregroundStyle(selected ? .white : .primary)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    HStack(spacing: 10) {
                        OmniTextField(
                            placeholder: "Base URL",
                            text: Binding(
                                get: { ai.config.baseURL },
                                set: { ai.config.baseURL = $0 }
                            )
                        )
                        OmniTextField(
                            placeholder: OmniL10n.loc("模型名 (如 qwen2.5:7b / gpt-4o-mini / deepseek-chat)"),
                            text: Binding(
                                get: { ai.config.model },
                                set: { ai.config.model = $0 }
                            )
                        )
                        .frame(width: 240)
                    }

                    HStack(spacing: 10) {
                        if ai.config.provider.requiresAPIKey {
                            SecureField(OmniL10n.loc("粘贴 API Key (sk-...) · 加密存入 macOS 钥匙串"), text: $aiKeyDraft)
                                .textFieldStyle(.roundedBorder)
                                .onChange(of: aiKeyDraft) { _, newVal in
                                    ai.config.apiKey = newVal
                                }
                                .onSubmit {
                                    ai.commitAPIKeyNow()
                                }
                        } else {
                            OmniActionButton(
                                title: ai.isProbingOllama ? OmniL10n.loc("探测中…") : OmniL10n.loc("探测本机模型"),
                                systemImage: "waveform.path.ecg",
                                role: .secondary,
                                height: 28
                            ) {
                                Task { _ = await ai.detectLocalModels() }
                            }
                            Spacer()
                        }

                        OmniActionButton(
                            title: ai.isTestingConnection ? OmniL10n.loc("测试中…") : OmniL10n.loc("测试连通性并保存"),
                            systemImage: "checkmark.seal.fill",
                            role: .primary,
                            height: 28
                        ) {
                            Task { await ai.testConnection(lang: appState.appLanguage) }
                        }

                        OmniActionButton(title: OmniL10n.loc("打开 AI 工作台"), systemImage: "sparkles", role: .secondary, height: 28) {
                            appState.openAIAssistant()
                        }
                    }

                    if let status = ai.connectionTestStatus, !status.isEmpty {
                        Text(status)
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }

                    if !ai.config.effectivelyRequiresAPIKey && !ai.detectedOllamaModels.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 6) {
                                Text(OmniL10n.loc("本机已发现模型:"))
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                ForEach(ai.detectedOllamaModels, id: \.self) { m in
                                    Button(m) {
                                        ai.config.model = m
                                    }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                }
                            }
                        }
                    }
                }
            }

            OmniCard(padding: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(OmniL10n.loc("推理参数与翻译器联动"))
                        .font(.system(size: 13.5, weight: .semibold))

                    HStack(spacing: 12) {
                        Text(OmniL10n.locf("默认温度 (Temperature): %@", String(format: "%.1f", ai.config.temperature)))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                        Slider(
                            value: Binding(
                                get: { ai.config.temperature },
                                set: { ai.config.temperature = $0 }
                            ),
                            in: 0.0...1.5,
                            step: 0.1
                        )
                        .frame(width: 160)
                    }

                    OmniTextField(
                        placeholder: OmniL10n.loc("自定义全局 System Prompt（留空则按具体场景自动匹配）"),
                        text: Binding(
                            get: { ai.config.customSystemPrompt },
                            set: { ai.config.customSystemPrompt = $0 }
                        )
                    )

                    Divider().opacity(0.45)

                    Toggle(OmniL10n.loc("划词与截图翻译器默认使用统一 AI 引擎（支持 Ollama 零密钥）"), isOn: Binding(
                        get: { appState.translationService.backendMode == .unifiedOmniAI },
                        set: { appState.translationService.backendMode = $0 ? .unifiedOmniAI : .freeEngines }
                    ))
                    Toggle(OmniL10n.loc("当 AI 翻译请求失败时，自动回退免费翻译引擎"), isOn: Binding(
                        get: { appState.translationService.fallbackToFreeOnAIError },
                        set: { appState.translationService.fallbackToFreeOnAIError = $0 }
                    ))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .onAppear {
            if !ai.config.effectivelyRequiresAPIKey && !ai.isEffectivelyReady && !ai.isProbingOllama {
                Task { _ = await ai.detectLocalModels(silent: true) }
            }
        }
    }

    private var menuBarTab: some View {
        VStack(alignment: .leading, spacing: 16) {
            OmniCard(padding: 14) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(appState.t("顶部菜单栏实时双行预览", "Live Menu Bar Preview"))
                            .font(.system(size: 13.5, weight: .semibold))
                        Text(appState.t("下方开关改动将实时同步到顶部状态栏，固定槽位宽度避免数值跳动",
                                        "Fixed-width dual-row slots prevent jitter as metrics update"))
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
                    Text(appState.t("菜单栏遥测读数开关（固定槽位宽度防抖动）", "Menu Bar Sensors"))
                        .font(.system(size: 13.5, weight: .semibold))
                    Toggle(appState.t("显示 CPU 使用率 (双行微排版)", "Show CPU Usage"), isOn: $appState.showCPUInMenuBar)
                    Toggle(appState.t("显示 GPU 使用率", "Show GPU Usage"), isOn: $appState.showGPUInMenuBar)
                    Toggle(appState.t("显示内存占用百分比", "Show Memory Pressure"), isOn: $appState.showMemoryInMenuBar)
                    Toggle(appState.t("显示实时网速 (↑上行 / ↓下行双行)", "Show Network Rate (↑/↓)"), isOn: $appState.showNetInMenuBar)
                    Toggle(appState.t("显示磁盘 I/O 速率 (R / W 双行)", "Show Disk I/O (R/W)"), isOn: $appState.showDiskIOInMenuBar)
                    Toggle(appState.t("显示电池电量与充电状态", "Show Battery & Charging"), isOn: $appState.showBatteryInMenuBar)
                    Toggle(OmniL10n.loc("显示实时整机功耗 (W)"), isOn: $appState.showPowerInMenuBar)
                    Toggle(appState.t("在菜单栏显示下一场会议倒计时（60 分钟内）", "Show Next Meeting Countdown (Within 60m)"), isOn: $appState.showNextMeetingInMenuBar)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            OmniCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text(appState.t("菜单栏图标折叠收纳 (Ice / Hidden Bar)", "Menu Bar Icon Collapse (Ice / Hidden Bar)"))
                        .font(.system(size: 13.5, weight: .semibold))
                    Toggle(appState.t("在顶部菜单栏启用图标折叠收纳栏 (< |)", "Enable Collapsible Menu Bar Section (< |)"), isOn: $appState.enableMenuBarCollapse)
                    Text(appState.t("开启后，按住 ⌘ 键拖动不常用的第三方菜单栏图标到「|」左侧，即可点击「<」一键折叠隐藏，拯救刘海屏空间。",
                                    "Hold ⌘ and drag third-party status icons to the left of '|', then click '<' to fold them away."))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    if appState.enableMenuBarCollapse {
                        Toggle(OmniL10n.loc("鼠标悬停「<」自动展开收纳的菜单栏图标"), isOn: $appState.enableMenuBarHoverExpand)
                        HStack(spacing: 10) {
                            OmniActionButton(title: appState.t("切换折叠/展开", "Toggle Collapse"), systemImage: "menubar.rectangle", role: .secondary, height: 26) {
                                appState.onToggleMenuBarCollapse?()
                            }
                            Text(appState.t("自动重新隐藏:", "Auto-Rehide:"))
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                            OmniSegmentedControl(
                                options: [(0, appState.t("关闭", "Off")), (8, appState.t("8 秒", "8s")), (15, appState.t("15 秒", "15s"))],
                                selection: $appState.menuBarAutoRehideSeconds
                            )
                        }
                        HStack(spacing: 10) {
                            Text(OmniL10n.loc("分隔符样式："))
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                            OmniSegmentedControl(
                                options: [
                                    ("|", "|"),
                                    ("•", "•"),
                                    ("·", "·"),
                                    ("none", OmniL10n.loc("隐藏"))
                                ],
                                selection: $appState.menuBarDividerStyle
                            )
                        }
                        Text(OmniL10n.loc("右键点击「<」图标可快速切换工作场景或打开菜单栏设置。"))
                            .font(.system(size: 11))
                            .foregroundStyle(.tertiary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            OmniCard {
                VStack(alignment: .leading, spacing: 8) {
                    Text(OmniL10n.loc("OmniNotch 灵动岛交互中枢"))
                        .font(.system(size: 13.5, weight: .semibold))
                    Toggle(OmniL10n.loc("启用顶部自适应灵动岛 / 药丸状态栏（悬停展开 & 拖入中转文件）"), isOn: $appState.enableOmniNotch)
                    Text(OmniL10n.loc("有刘海的 MacBook 贴合刘海展开，外接显示器自动切换为顶部居中灵动药丸；关闭时零后台监听与零内存占用。"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            OmniCard {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(OmniL10n.locf("托盘弹窗 8 宫格快捷入口定制（当前已选 %@/8）", "\(appState.popoverTileIDs.count)"))
                                .font(.system(size: 13.5, weight: .semibold))
                            Text(appState.t("勾选最常用的工具固定在托盘弹窗主面板上", "Pin your favorite quick actions to the menu bar popover"))
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        OmniActionButton(title: appState.t("恢复默认", "Reset"), role: .secondary, height: 24) {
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
                                    Text(OmniL10n.tileTitle(tile, lang: appState.appLanguage))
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
                        options: AppAppearanceMode.allCases.map { ($0, OmniL10n.appearanceTitle($0.rawValue, lang: appState.appLanguage)) },
                        selection: $appState.appearanceMode
                    )
                    HStack(spacing: 10) {
                        Text(OmniL10n.loc("界面语言", lang: appState.appLanguage))
                            .font(.system(size: 12.5, weight: .medium))
                            .foregroundStyle(.secondary)
                        Picker("", selection: $appState.appLanguage) {
                            ForEach(AppLanguage.allCases) { item in
                                Text(item.title).tag(item)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.menu)
                        .frame(width: 210)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            OmniCard {
                VStack(alignment: .leading, spacing: 12) {
                    Text(appState.t("系统集成与交互习惯", "System & Behavior"))
                        .font(.system(size: 13.5, weight: .semibold))

                    Toggle(appState.t("登录 macOS 时自动启动 OmniKit", "Launch OmniKit at login"), isOn: Binding(
                        get: { launchAtLogin },
                        set: { newVal in setLaunchAtLogin(enabled: newVal) }
                    ))

                    Toggle(appState.t("拖拽文件左右晃动鼠标时自动呼出文件中转站", "Shake mouse while dragging files to reveal Drop Shelf"), isOn: $appState.enableDropShelfShake)

                    Toggle(appState.t("小型转换面板（时间戳/进制/Cron/Hash）失去焦点时自动关闭", "Auto-close quick converter panels on blur"), isOn: $appState.autoCloseQuickPanelsOnBlur)

                    Toggle(appState.t("所有独立工具窗默认置顶浮窗显示", "Pin standalone tool windows by default"), isOn: $appState.defaultPanelsPinned)

                    Toggle(appState.t("选中文本后自动显示快捷「译」气泡", "Show quick Translate badge on text selection"), isOn: Binding(
                        get: { appState.translationService.enableSelectionBadge },
                        set: { appState.translationService.enableSelectionBadge = $0 }
                    ))

                    Toggle(appState.t("按住 Option 悬停取词即时翻译", "Option-hover instant translation"), isOn: Binding(
                        get: { appState.translationService.enableHoverTranslate },
                        set: { appState.translationService.enableHoverTranslate = $0 }
                    ))

                    Toggle(appState.t("不可划词 App 启用视觉 OCR 悬停兜底（需屏幕录制权限）", "Visual OCR fallback on non-selectable text (requires Screen Recording)"), isOn: Binding(
                        get: { appState.translationService.enableVisualOCRHover },
                        set: { appState.translationService.enableVisualOCRHover = $0 }
                    ))

                    Toggle(appState.t("在程序坞 (Dock) 中显示应用图标", "Show OmniKit icon in Dock"), isOn: $appState.showDockIcon)
                    Toggle(OmniL10n.loc("截图复制或保存后在屏幕右下角显示迷你快传悬浮卡"), isOn: $appState.showScreenshotQuickAccess)
                    Toggle(OmniL10n.loc("电池充电至 80% 时弹出护电池提醒"), isOn: $appState.batteryChargeAlertEnabled)

                    Divider().opacity(0.45)

                    HStack {
                        Text(appState.t("需要重新调整角色预设或查看入门引导？", "Want to re-run the role preset & permissions setup?"))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                        Spacer()
                        OmniActionButton(title: appState.t("重新打开欢迎引导", "Reopen Welcome Guide"), systemImage: "hand.wave.fill", role: .secondary, height: 26) {
                            appState.onShowOnboarding?()
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            OmniCard {
                VStack(alignment: .leading, spacing: 10) {
                    Text(appState.t("配置备份、云盘同步与换机迁移 (Schema v2)", "Backup, Folder Sync & Migration (Schema v2)"))
                        .font(.system(size: 13.5, weight: .semibold))
                    Text(appState.t("完整包含模块开关、菜单栏指标、自定义快捷键、文本缩写规则、Hosts 方案、代码片段、便签与右键菜单",
                                    "Includes modules, menu bar items, shortcuts, text snippets, Hosts profiles, notes & Finder actions"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)

                    HStack(spacing: 10) {
                        OmniActionButton(title: appState.t("导出配置备份…", "Export JSON…"), systemImage: "square.and.arrow.up", role: .primary, height: 28) {
                            exportConfigBackup()
                        }
                        OmniActionButton(title: appState.t("导入配置恢复…", "Import JSON…"), systemImage: "square.and.arrow.down", role: .secondary, height: 28) {
                            importConfigBackup()
                        }
                    }

                    Divider().opacity(0.45)

                    HStack(spacing: 8) {
                        Image(systemName: "icloud.fill")
                            .foregroundStyle(.cyan)
                        Text(appState.syncDirectoryPath.isEmpty
                             ? appState.t("未绑定 iCloud / 本地同步目录", "No iCloud / local sync folder bound")
                             : appState.syncDirectoryPath)
                            .font(.system(size: 11.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        OmniActionButton(title: appState.t("选择目录", "Choose Folder"), role: .secondary, height: 24) {
                            chooseSyncFolder()
                        }
                        OmniActionButton(title: appState.t("使用 iCloud", "Use iCloud"), role: .secondary, height: 24) {
                            appState.syncDirectoryPath = appState.resolvedDefaultICloudSyncURL().path
                        }
                    }

                    if !appState.syncDirectoryPath.isEmpty {
                        HStack(spacing: 8) {
                            OmniActionButton(title: appState.t("保存到同步目录", "Save to Sync Folder"), systemImage: "icloud.and.arrow.up", role: .secondary, height: 26) {
                                _ = appState.syncConfigToFolder()
                            }
                            OmniActionButton(title: appState.t("从同步目录恢复", "Restore from Sync Folder"), systemImage: "icloud.and.arrow.down", role: .secondary, height: 26) {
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
                        Text(appState.t("版本与开源更新检查", "Version & GitHub Updates"))
                            .font(.system(size: 13.5, weight: .semibold))
                        Spacer()
                        OmniBadge(text: "v\(OmniKitMetadata.version) · MIT", color: .blue)
                    }
                    HStack(spacing: 10) {
                        OmniActionButton(
                            title: appState.isCheckingUpdates ? appState.t("检查中…", "Checking…") : appState.t("检查 GitHub 新版本", "Check for Updates"),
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
                                if info.dmgDownloadURL != nil && info.checksumsURL != nil {
                                    OmniActionButton(
                                        title: appState.isDownloadingUpdate
                                            ? OmniL10n.loc("下载校验中…", lang: appState.appLanguage)
                                            : OmniL10n.locf("下载并校验 v%@", lang: appState.appLanguage, "\(info.latestVersion)"),
                                        systemImage: "arrow.down.circle.fill",
                                        role: .primary,
                                        height: 28
                                    ) {
                                        appState.downloadAndVerifyLatestDMG()
                                    }
                                    .disabled(appState.isDownloadingUpdate)
                                } else {
                                    OmniActionButton(title: OmniL10n.locf("下载 v%@", "\(info.latestVersion)"), systemImage: "arrow.down.circle.fill", role: .primary, height: 28) {
                                        NSWorkspace.shared.open(info.htmlURL)
                                    }
                                }
                            } else {
                                OmniBadge(text: OmniL10n.locf("已是最新 v%@", "\(info.currentVersion)"), color: .green, showDot: true)
                            }
                        } else if let err = appState.updateCheckError {
                            Text(err)
                                .font(.system(size: 11))
                                .foregroundStyle(.orange)
                                .lineLimit(1)
                        }
                    }
                    if let info = appState.latestUpdateInfo, info.isUpdateAvailable, !info.releaseNotes.isEmpty {
                        Text(info.releaseNotes)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            OmniCard {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Image(systemName: "moon.stars.fill")
                            .foregroundStyle(.indigo)
                        Text(OmniL10n.loc("专注模式偏好"))
                            .font(.system(size: 13.5, weight: .semibold))
                        Spacer()
                        OmniActionButton(
                            title: appState.focusModeService.isActive ? OmniL10n.loc("退出专注模式") : OmniL10n.loc("立即开启"),
                            role: appState.focusModeService.isActive ? .secondary : .primary,
                            height: 24
                        ) {
                            appState.toggleFocusMode()
                        }
                    }
                    Toggle(OmniL10n.loc("开启时隐藏 Finder 桌面图标"), isOn: Bindable(appState.focusModeService).hideDesktopIcons)
                        .font(.system(size: 12))
                    Toggle(OmniL10n.loc("联动收起顶部菜单栏折叠区（需已启用折叠功能）"), isOn: Bindable(appState.focusModeService).collapseMenuBar)
                        .font(.system(size: 12))
                    Toggle(OmniL10n.loc("开启翻译免打扰（暂停划词徽标与悬停翻译）"), isOn: Bindable(appState.focusModeService).pauseTranslationOverlays)
                        .font(.system(size: 12))
                    Toggle(OmniL10n.loc("自动开启 25 分钟番茄计时"), isOn: Bindable(appState.focusModeService).startFocusTimer)
                        .font(.system(size: 12))
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var extensionsTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            OmniCard {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(appState.t("社区扩展插件 (omnikit-extension.json)", "Community Extensions (omnikit-extension.json)"))
                            .font(.system(size: 13.5, weight: .semibold))
                        Spacer()
                        OmniBadge(
                            text: OmniL10n.locf("已安装 %@ 个扩展", "\(appState.installedExtensions.count)"),
                            color: .purple,
                            showDot: true
                        )
                    }
                    Text(appState.t("每个扩展均为独立文件夹，执行前可随时查看源码；可在 ⌥Space 中直接输入触发词 + 参数运行。",
                                    "Each extension lives in an inspectable folder; run with `trigger arg` inside ⌥Space."))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)

                    ForEach(appState.installedExtensions) { ext in
                        HStack(spacing: 8) {
                            Image(systemName: ext.manifest.sfSymbol ?? "puzzlepiece.extension.fill")
                                .font(.system(size: 13))
                                .foregroundStyle(.cyan)
                                .frame(width: 20)
                            VStack(alignment: .leading, spacing: 1.5) {
                                HStack(spacing: 6) {
                                    Text(ext.manifest.name)
                                        .font(.system(size: 12.5, weight: .semibold))
                                    if let trig = ext.manifest.trigger, !trig.isEmpty {
                                        ShortcutBadge(text: trig)
                                    }
                                    Text("v\(ext.manifest.version)")
                                        .font(.system(size: 10.5))
                                        .foregroundStyle(.tertiary)
                                }
                                Text(ext.manifest.description)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            OmniActionButton(title: appState.t("源码", "Source"), role: .secondary, height: 22) {
                                inspectedExtension = ext
                            }
                            Button {
                                exportExtensionPackage(ext)
                            } label: {
                                Image(systemName: "square.and.arrow.up")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .help(OmniL10n.loc("导出为单文件扩展包 (.omnikitext)"))
                            let isRunningExt = appState.runningExtensionIDs.contains(ext.id)
                            OmniActionButton(
                                title: isRunningExt ? appState.t("运行中…", "Running…") : appState.t("运行", "Run"),
                                role: .secondary,
                                height: 22
                            ) {
                                if ext.manifest.argument != nil {
                                    runExtensionArgInput = ""
                                    runExtensionTarget = ext
                                } else {
                                    appState.runExtension(id: ext.id)
                                }
                            }
                            .disabled(!ext.isEnabled || isRunningExt)
                            .opacity(ext.isEnabled && !isRunningExt ? 1.0 : 0.45)
                            .help(ext.isEnabled ? OmniL10n.loc("测试运行此扩展", lang: appState.appLanguage) : OmniL10n.loc("请先启用此扩展", lang: appState.appLanguage))
                            Toggle("", isOn: Binding(
                                get: { ext.isEnabled },
                                set: { _ in appState.toggleExtension(id: ext.id) }
                            ))
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.small)
                            Button {
                                pendingUninstallExtension = ext
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            .help(appState.t("卸载此扩展", "Uninstall extension"))
                        }
                        .padding(8)
                        .background(RoundedRectangle(cornerRadius: 8).fill(OmniPalette.subtleSurface(colorScheme)))
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 8) {
                            OmniActionButton(title: appState.t("安装扩展目录…", "Install Extension Folder…"), systemImage: "plus.circle", role: .primary, height: 26) {
                                installExtensionFolder()
                            }
                            OmniActionButton(
                                title: isImportingExtensionArchive ? OmniL10n.loc("正在解包…") : OmniL10n.loc("导入 .omnikitext…"),
                                systemImage: "doc.zipper",
                                role: .secondary,
                                height: 26
                            ) {
                                importExtensionArchive()
                            }
                            .disabled(isImportingExtensionArchive)
                            OmniActionButton(title: OmniL10n.loc("新建扩展模板…"), systemImage: "doc.badge.plus", role: .secondary, height: 26) {
                                newExtID = "my-custom-ext"
                                newExtName = "My Custom Extension"
                                newExtTrigger = "myext"
                                newExtOutputMode = .list
                                newExtUsePython = true
                                showCreateExtensionSheet = true
                            }
                        }
                        HStack(spacing: 8) {
                            OmniActionButton(title: appState.t("扩展目录", "Extensions Folder"), systemImage: "folder", role: .secondary, height: 26) {
                                try? FileManager.default.createDirectory(at: appState.extensionsDirectory, withIntermediateDirectories: true)
                                NSWorkspace.shared.activateFileViewerSelecting([appState.extensionsDirectory])
                            }
                            OmniActionButton(title: appState.t("重新扫描", "Rescan"), systemImage: "arrow.clockwise", role: .secondary, height: 26) {
                                appState.reloadExtensions()
                                ToastHUDController.shared.show(
                                    message: OmniL10n.locf("已加载 %@ 个扩展", "\(appState.installedExtensions.count)"),
                                    symbol: "puzzlepiece.extension.fill",
                                    accent: .purple
                                )
                            }
                            Spacer()
                        }
                    }

                    Divider().opacity(0.45)

                    HStack(spacing: 10) {
                        Text(OmniL10n.locf("自定义单文件脚本 (%@)", "\(appState.customScripts.count)"))
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                        OmniActionButton(title: appState.t("脚本目录", "Scripts Folder"), systemImage: "terminal", role: .secondary, height: 26) {
                            try? FileManager.default.createDirectory(at: appState.scriptsDirectory, withIntermediateDirectories: true)
                            NSWorkspace.shared.activateFileViewerSelecting([appState.scriptsDirectory])
                        }
                        OmniActionButton(title: appState.t("重扫脚本", "Rescan Scripts"), systemImage: "arrow.clockwise", role: .secondary, height: 26) {
                            appState.reloadCustomScripts()
                        }
                        Spacer()
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            // Community Extension Catalog Card
            OmniCard {
                let allListings = CommunityExtensionCatalogEngine.builtInCatalog
                let categories = Array(Set(allListings.map(\.category))).sorted()
                let shownListings = allListings.filter { catalogCategory == nil || $0.category == catalogCategory }

                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(OmniL10n.loc("社区扩展目录 (内置精选)"))
                            .font(.system(size: 13.5, weight: .semibold))
                        OmniBadge(text: OmniL10n.locf("%@ 个精选", "\(allListings.count)"), color: .indigo)
                        Spacer()
                    }
                    Text(OmniL10n.loc("安装前均会经过与本地扩展相同的权限声明与完整源码审查。"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)

                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            Button {
                                catalogCategory = nil
                            } label: {
                                OmniBadge(text: OmniL10n.loc("全部"), color: catalogCategory == nil ? .accentColor : .secondary)
                            }
                            .buttonStyle(.plain)

                            ForEach(categories, id: \.self) { cat in
                                Button {
                                    catalogCategory = cat
                                } label: {
                                    OmniBadge(
                                        text: CommunityExtensionCatalogEngine.localizedCategory(cat),
                                        color: catalogCategory == cat ? .accentColor : .secondary
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    ForEach(shownListings) { listing in
                        let isInstalled = appState.installedExtensions.contains(where: { $0.id == listing.id })
                        HStack(spacing: 10) {
                            Image(systemName: "puzzlepiece.extension.fill")
                                .foregroundStyle(isInstalled ? .green : .indigo)
                                .frame(width: 20)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(listing.name)
                                        .font(.system(size: 12.5, weight: .semibold))
                                    OmniBadge(text: "v\(listing.version)", color: .secondary)
                                    OmniBadge(text: CommunityExtensionCatalogEngine.localizedCategory(listing.category), color: .indigo)
                                    if !listing.permissions.isEmpty {
                                        OmniBadge(text: OmniL10n.locf("%@ 项权限", "\(listing.permissions.count)"), color: .orange)
                                    }
                                }
                                Text(listing.summary)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            if isInstalled {
                                OmniBadge(text: OmniL10n.loc("已安装"), color: .green, showDot: true)
                            } else {
                                OmniActionButton(title: OmniL10n.loc("审阅并安装"), systemImage: "shield.lefthalf.filled", role: .secondary, height: 24) {
                                    stageCatalogExtension(listing)
                                }
                            }
                        }
                        .padding(8)
                        .background(RoundedRectangle(cornerRadius: 8).fill(OmniPalette.subtleSurface(colorScheme)))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            // Project Context Quick Commands Card
            OmniCard {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(OmniL10n.loc("项目上下文快捷命令"))
                            .font(.system(size: 13.5, weight: .semibold))
                        OmniBadge(text: OmniL10n.locf("%@ 条命令", "\(appState.discoveredProjectCommands.count)"), color: .teal)
                        Spacer()
                        if !appState.pinnedProjectPaths.isEmpty {
                            OmniActionButton(title: OmniL10n.loc("重新扫描"), systemImage: "arrow.clockwise", role: .secondary, height: 24) {
                                appState.refreshProjectCommands()
                            }
                        }
                        OmniActionButton(title: OmniL10n.loc("添加项目目录"), systemImage: "folder.badge.plus", role: .primary, height: 24) {
                            let panel = NSOpenPanel()
                            panel.canChooseFiles = false
                            panel.canChooseDirectories = true
                            if panel.runModal() == .OK, let url = panel.url {
                                appState.addPinnedProjectFolder(url)
                            }
                        }
                    }
                    Text(OmniL10n.loc("自动识别 package.json / Makefile / Docker Compose / Package.swift / Cargo.toml，并在 ⌥Space 直接在终端运行。"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)

                    if appState.pinnedProjectPaths.isEmpty {
                        Text(OmniL10n.loc("尚未添加项目目录。"))
                            .font(.system(size: 11.5))
                            .foregroundStyle(.tertiary)
                    } else {
                        ForEach(appState.pinnedProjectPaths, id: \.self) { path in
                            let count = appState.discoveredProjectCommands.filter { $0.projectPath == path }.count
                            HStack(spacing: 8) {
                                Image(systemName: "folder.fill")
                                    .foregroundStyle(.teal)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(URL(fileURLWithPath: path).lastPathComponent)
                                        .font(.system(size: 12.5, weight: .semibold))
                                    Text(path)
                                        .font(.system(size: 10.5, design: .monospaced))
                                        .foregroundStyle(.tertiary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }
                                Spacer()
                                OmniBadge(text: OmniL10n.locf("%@ 条", "\(count)"), color: .teal)
                                Button {
                                    appState.removePinnedProjectFolder(path)
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)
                                        .frame(width: 24, height: 24)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .help(OmniL10n.loc("移除"))
                            }
                            .padding(8)
                            .background(RoundedRectangle(cornerRadius: 8).fill(OmniPalette.subtleSurface(colorScheme)))
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private var workflowsTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Workflows / Action Pipelines Card
            OmniCard {
                VStack(alignment: .leading, spacing: 10) {
                    if !appState.isAIReady {
                        Label(OmniL10n.loc("包含 AI 摘要/润色步骤的工作流需先在「AI 服务」中启用模型"), systemImage: "info.circle")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                    HStack {
                        Text(OmniL10n.loc("动作串联工作流 (Workflow Pipelines)"))
                            .font(.system(size: 13.5, weight: .semibold))
                        Spacer()
                        OmniActionButton(title: OmniL10n.loc("新建工作流"), systemImage: "plus", role: .primary, height: 24) {
                            editingWorkflowID = nil
                            newWorkflowName = ""
                            newWorkflowSteps = [.readClipboard, .translateText, .copyToClipboard]
                            newWorkflowTargetLang = nil
                            showCreateWorkflowSheet = true
                        }
                        OmniActionButton(title: OmniL10n.loc("恢复默认"), role: .secondary, height: 24) {
                            showResetWorkflowsConfirm = true
                        }
                    }
                    Text(OmniL10n.loc("将截图、OCR、翻译、AI 总结、剪贴板串联成一键工作流，并自动注册到 ⌥Space 命令面板。"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)

                    if appState.pipelineRunner.isRunning {
                        HStack(spacing: 8) {
                            ProgressView()
                                .controlSize(.small)
                            Text(OmniL10n.locf("正在执行「%@」：%@", appState.pipelineRunner.currentPipelineName ?? "", appState.pipelineRunner.currentStepTitle ?? ""))
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(.indigo)
                            Spacer()
                        }
                        .padding(8)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color.indigo.opacity(0.10)))
                    }

                    ForEach(appState.workflowPipelines) { wf in
                        HStack(spacing: 8) {
                            Image(systemName: wf.sfSymbol)
                                .foregroundStyle(.indigo)
                                .frame(width: 20)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(wf.name)
                                    .font(.system(size: 12.5, weight: .semibold))
                                Text(wf.steps.map(\.title).joined(separator: " → "))
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            OmniActionButton(title: OmniL10n.loc("运行"), systemImage: "play.fill", role: .secondary, height: 22) {
                                appState.runWorkflowPipeline(wf)
                            }
                            .disabled(appState.pipelineRunner.isRunning)
                            Button {
                                editingWorkflowID = wf.id
                                newWorkflowName = wf.name
                                newWorkflowSteps = wf.steps
                                newWorkflowTargetLang = wf.targetLanguage
                                showCreateWorkflowSheet = true
                            } label: {
                                Image(systemName: "pencil")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                            if !wf.isBuiltIn {
                                Button {
                                    pendingDeleteWorkflow = wf
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(8)
                        .background(RoundedRectangle(cornerRadius: 8).fill(OmniPalette.subtleSurface(colorScheme)))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            // Workspace Scenes Card
            OmniCard {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(OmniL10n.loc("工作场景模式 (Workspace Scenes)"))
                            .font(.system(size: 13.5, weight: .semibold))
                        Spacer()
                        OmniActionButton(title: OmniL10n.loc("重置默认"), systemImage: "arrow.counterclockwise", role: .secondary, height: 24) {
                            showResetScenesConfirm = true
                        }
                        OmniActionButton(title: OmniL10n.loc("新建场景"), systemImage: "plus", role: .primary, height: 24) {
                            newSceneName = ""
                            newSceneFocus = 1
                            newSceneKeepAwake = 0
                            newSceneCollapseBar = 1
                            newSceneWorkspaceID = nil
                            newSceneWorkflowID = nil
                            showCreateSceneSheet = true
                        }
                    }
                    Text(OmniL10n.loc("一键联动专注模式、保持唤醒、菜单栏折叠、窗口布局与工作流。"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)

                    ForEach(appState.automationService.scenes) { scene in
                        HStack(spacing: 8) {
                            Image(systemName: scene.sfSymbol)
                                .foregroundStyle(.teal)
                                .frame(width: 20)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(scene.name)
                                        .font(.system(size: 12.5, weight: .semibold))
                                    if appState.automationService.activeSceneID == scene.id {
                                        OmniBadge(text: OmniL10n.loc("当前"), color: .green, showDot: true)
                                    }
                                }
                                Text(sceneSummary(scene))
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            OmniActionButton(title: OmniL10n.loc("切换"), systemImage: "play.fill", role: .secondary, height: 22) {
                                appState.activateWorkspaceScene(scene)
                            }
                            if !scene.isBuiltIn {
                                Button {
                                    pendingDeleteScene = scene
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)
                                        .frame(width: 24, height: 24)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .help(OmniL10n.loc("删除"))
                            }
                        }
                        .padding(8)
                        .background(RoundedRectangle(cornerRadius: 8).fill(OmniPalette.subtleSurface(colorScheme)))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            // Event-Driven Automation Rules Card
            OmniCard {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(OmniL10n.loc("事件触发自动化 (Event Triggers)"))
                            .font(.system(size: 13.5, weight: .semibold))
                        Spacer()
                        OmniActionButton(title: OmniL10n.loc("重置默认"), systemImage: "arrow.counterclockwise", role: .secondary, height: 24) {
                            showResetRulesConfirm = true
                        }
                        OmniActionButton(title: OmniL10n.loc("新建规则"), systemImage: "plus", role: .primary, height: 24) {
                            newRuleName = ""
                            newRuleTriggerIndex = 0
                            newRuleActionIndex = 0
                            newRuleActionBoolOn = true
                            newRuleVolumeNeedle = ""
                            newRuleTargetSceneID = appState.automationService.scenes.first?.id
                            newRuleToastText = ""
                            newRuleThreshold = 20
                            newRuleHour = 9
                            newRuleMinute = 0
                            showCreateRuleSheet = true
                        }
                    }
                    Text(OmniL10n.loc("监听外接显示器、电源切换、低电量、挂载磁盘与定时事件，自动执行场景或提醒。"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)

                    ForEach(appState.automationService.rules) { rule in
                        HStack(spacing: 8) {
                            Toggle("", isOn: Binding(
                                get: { rule.isEnabled },
                                set: { _ in appState.automationService.toggleRule(id: rule.id) }
                            ))
                            .labelsHidden()
                            .toggleStyle(.switch)
                            .controlSize(.mini)

                            Image(systemName: rule.trigger.sfSymbol)
                                .foregroundStyle(rule.isEnabled ? .orange : .secondary)
                                .frame(width: 18)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(rule.name)
                                    .font(.system(size: 12.5, weight: .semibold))
                                Text("\(rule.trigger.title) → \(rule.action.title)")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            OmniActionButton(title: OmniL10n.loc("测试"), systemImage: "bolt.fill", role: .secondary, height: 22) {
                                appState.automationService.testExecuteRule(rule)
                            }
                            Button {
                                pendingDeleteRule = rule
                            } label: {
                                Image(systemName: "trash")
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 24, height: 24)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .help(OmniL10n.loc("删除"))
                        }
                        .padding(8)
                        .background(RoundedRectangle(cornerRadius: 8).fill(OmniPalette.subtleSurface(colorScheme)))
                    }

                    if !appState.automationService.recentLogs.isEmpty {
                        DisclosureGroup(isExpanded: $showAutomationLogs) {
                            VStack(alignment: .leading, spacing: 4) {
                                ForEach(appState.automationService.recentLogs.prefix(10)) { log in
                                    HStack {
                                        Text(log.ruleName)
                                            .font(.system(size: 11, weight: .medium))
                                        Text(log.detail)
                                            .font(.system(size: 10.5))
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                        Spacer()
                                        Text(log.timestamp, style: .time)
                                            .font(.system(size: 10, design: .monospaced))
                                            .foregroundStyle(.tertiary)
                                    }
                                }
                            }
                            .padding(.top, 4)
                        } label: {
                            Text(OmniL10n.loc("最近触发记录"))
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            // Apple Shortcuts / URL Scheme Card
            OmniCard {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text(OmniL10n.loc("快捷指令与 URL Scheme (omnikit://)"))
                            .font(.system(size: 13.5, weight: .semibold))
                        Spacer()
                        OmniActionButton(title: OmniL10n.loc("打开快捷指令"), systemImage: "arrow.up.forward.app", role: .secondary, height: 24) {
                            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.shortcuts") {
                                NSWorkspace.shared.openApplication(at: url, configuration: .init())
                            }
                        }
                    }
                    Text(OmniL10n.loc("复制以下链接填入系统「快捷指令」的「打开 URL」，即可串联 OmniKit 原生能力。"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)

                    let quickLinks: [(String, String)] = [
                        (OmniL10n.loc("区域截图"), OmniURLSchemeEngine.urlString(for: .capture(mode: "region"))),
                        (OmniL10n.loc("长截图"), OmniURLSchemeEngine.urlString(for: .capture(mode: "long"))),
                        (OmniL10n.loc("切换专注模式"), OmniURLSchemeEngine.urlString(for: .focus(state: "toggle"))),
                        (OmniL10n.loc("切换保持唤醒"), OmniURLSchemeEngine.urlString(for: .keepAwake(state: "toggle"))),
                        (OmniL10n.loc("切换菜单栏折叠"), OmniURLSchemeEngine.urlString(for: .menuBar(state: "toggle")))
                    ]
                    ForEach(quickLinks, id: \.1) { entry in
                        HStack(spacing: 8) {
                            Text(entry.0)
                                .font(.system(size: 12, weight: .medium))
                                .lineLimit(1)
                                .frame(minWidth: 150, maxWidth: 195, alignment: .leading)
                            Text(entry.1)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .textSelection(.enabled)
                            Spacer()
                            CopyActionButton(title: OmniL10n.loc("复制"), valueToCopy: entry.1)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(RoundedRectangle(cornerRadius: 6).fill(OmniPalette.subtleSurface(colorScheme)))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .sheet(isPresented: $showCreateSceneSheet) {
            VStack(alignment: .leading, spacing: 12) {
                Text(OmniL10n.loc("新建工作场景"))
                    .font(.system(size: 15, weight: .semibold))
                OmniTextField(placeholder: OmniL10n.loc("场景名称（如：写作模式）"), text: $newSceneName, monospaced: false)
                Picker(OmniL10n.loc("专注模式"), selection: $newSceneFocus) {
                    Text(OmniL10n.loc("不更改")).tag(0)
                    Text(OmniL10n.loc("开启")).tag(1)
                    Text(OmniL10n.loc("关闭")).tag(2)
                }
                .pickerStyle(.segmented)
                Picker(OmniL10n.loc("保持唤醒"), selection: $newSceneKeepAwake) {
                    Text(OmniL10n.loc("不更改")).tag(0)
                    Text(OmniL10n.loc("开启")).tag(1)
                    Text(OmniL10n.loc("关闭")).tag(2)
                }
                .pickerStyle(.segmented)
                Picker(OmniL10n.loc("菜单栏折叠区"), selection: $newSceneCollapseBar) {
                    Text(OmniL10n.loc("不更改")).tag(0)
                    Text(OmniL10n.loc("收起")).tag(1)
                    Text(OmniL10n.loc("展开")).tag(2)
                }
                .pickerStyle(.segmented)
                if !appState.windowWorkspaces.isEmpty {
                    Picker(OmniL10n.loc("窗口布局"), selection: $newSceneWorkspaceID) {
                        Text(OmniL10n.loc("不更改")).tag(UUID?.none)
                        ForEach(appState.windowWorkspaces) { ws in
                            Text(ws.name).tag(UUID?.some(ws.id))
                        }
                    }
                }
                if !appState.workflowPipelines.isEmpty {
                    Picker(OmniL10n.loc("附加工作流"), selection: $newSceneWorkflowID) {
                        Text(OmniL10n.loc("无")).tag(UUID?.none)
                        ForEach(appState.workflowPipelines) { wf in
                            Text(wf.name).tag(UUID?.some(wf.id))
                        }
                    }
                }
                HStack {
                    Spacer()
                    OmniActionButton(title: OmniL10n.loc("取消"), role: .secondary) { showCreateSceneSheet = false }
                    OmniActionButton(title: OmniL10n.loc("保存"), role: .primary) {
                        let name = newSceneName.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !name.isEmpty else { return }
                        let triState: (Int) -> Bool? = { $0 == 1 ? true : ($0 == 2 ? false : nil) }
                        appState.automationService.addScene(WorkspaceScene(
                            name: name,
                            sfSymbol: "sparkles.rectangle.stack",
                            windowWorkspaceID: newSceneWorkspaceID,
                            focusModeEnabled: triState(newSceneFocus),
                            keepAwakeEnabled: triState(newSceneKeepAwake),
                            menuBarCollapsed: triState(newSceneCollapseBar),
                            workflowPipelineID: newSceneWorkflowID,
                            isBuiltIn: false
                        ))
                        showCreateSceneSheet = false
                    }
                    .disabled(newSceneName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .padding(20)
            .frame(width: 440)
        }
        .sheet(isPresented: $showCreateRuleSheet) {
            VStack(alignment: .leading, spacing: 12) {
                Text(OmniL10n.loc("新建自动化规则"))
                    .font(.system(size: 15, weight: .semibold))
                OmniTextField(placeholder: OmniL10n.loc("规则名称"), text: $newRuleName, monospaced: false)
                Picker(OmniL10n.loc("触发条件"), selection: $newRuleTriggerIndex) {
                    Text(OmniL10n.loc("外接显示器连接")).tag(0)
                    Text(OmniL10n.loc("外接显示器断开")).tag(1)
                    Text(OmniL10n.loc("接入电源适配器")).tag(2)
                    Text(OmniL10n.loc("切换为电池供电")).tag(3)
                    Text(OmniL10n.loc("电量低于阈值")).tag(4)
                    Text(OmniL10n.loc("每天定时")).tag(5)
                    Text(OmniL10n.loc("挂载磁盘")).tag(6)
                }
                if newRuleTriggerIndex == 4 {
                    Stepper(OmniL10n.locf("电量阈值：%@%%", "\(newRuleThreshold)"), value: $newRuleThreshold, in: 5...50, step: 5)
                } else if newRuleTriggerIndex == 5 {
                    HStack {
                        Stepper(OmniL10n.locf("时：%02d", newRuleHour), value: $newRuleHour, in: 0...23)
                        Stepper(OmniL10n.locf("分：%02d", newRuleMinute), value: $newRuleMinute, in: 0...59, step: 5)
                    }
                } else if newRuleTriggerIndex == 6 {
                    OmniTextField(placeholder: OmniL10n.loc("卷名关键词（留空匹配任意磁盘）"), text: $newRuleVolumeNeedle, monospaced: false)
                }
                Picker(OmniL10n.loc("执行动作"), selection: $newRuleActionIndex) {
                    Text(OmniL10n.loc("切换工作场景")).tag(0)
                    Text(OmniL10n.loc("专注模式")).tag(1)
                    Text(OmniL10n.loc("保持唤醒")).tag(2)
                    Text(OmniL10n.loc("菜单栏折叠区")).tag(3)
                    Text(OmniL10n.loc("弹出提示")).tag(4)
                }
                if newRuleActionIndex == 0 {
                    Picker(OmniL10n.loc("目标场景"), selection: $newRuleTargetSceneID) {
                        ForEach(appState.automationService.scenes) { sc in
                            Text(sc.name).tag(UUID?.some(sc.id))
                        }
                    }
                } else if (1...3).contains(newRuleActionIndex) {
                    Picker(OmniL10n.loc("目标状态"), selection: $newRuleActionBoolOn) {
                        Text(OmniL10n.loc("开启")).tag(true)
                        Text(OmniL10n.loc("关闭")).tag(false)
                    }
                    .pickerStyle(.segmented)
                } else if newRuleActionIndex == 4 {
                    OmniTextField(placeholder: OmniL10n.loc("提示文案"), text: $newRuleToastText, monospaced: false)
                }
                HStack {
                    Spacer()
                    OmniActionButton(title: OmniL10n.loc("取消"), role: .secondary) { showCreateRuleSheet = false }
                    OmniActionButton(title: OmniL10n.loc("保存"), role: .primary) {
                        let name = newRuleName.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !name.isEmpty else { return }
                        let trigger: AutomationTriggerKind = {
                            switch newRuleTriggerIndex {
                            case 1: return .externalDisplayDisconnected
                            case 2: return .powerAdapterConnected
                            case 3: return .batteryPowerSwitched
                            case 4: return .batteryLow(threshold: newRuleThreshold)
                            case 5: return .dailyTime(hour: newRuleHour, minute: newRuleMinute)
                            case 6: return .volumeMounted(nameContains: newRuleVolumeNeedle.trimmingCharacters(in: .whitespacesAndNewlines))
                            default: return .externalDisplayConnected
                            }
                        }()
                        let action: AutomationActionKind = {
                            switch newRuleActionIndex {
                            case 1: return .setFocusMode(newRuleActionBoolOn)
                            case 2: return .setKeepAwake(newRuleActionBoolOn)
                            case 3: return .setMenuBarCollapsed(newRuleActionBoolOn)
                            case 4:
                                let msg = newRuleToastText.trimmingCharacters(in: .whitespacesAndNewlines)
                                return .showToast(msg.isEmpty ? name : msg)
                            default:
                                let sid = newRuleTargetSceneID ?? appState.automationService.scenes.first?.id ?? AutomationTriggerEngine.deepCodingSceneID
                                return .activateScene(sid)
                            }
                        }()
                        appState.automationService.addRule(AutomationRule(
                            name: name,
                            isEnabled: true,
                            trigger: trigger,
                            action: action
                        ))
                        showCreateRuleSheet = false
                    }
                    .disabled(newRuleName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .padding(20)
            .frame(width: 440)
        }
        .alert(
            OmniL10n.loc("确认删除此工作场景？"),
            isPresented: Binding(
                get: { pendingDeleteScene != nil },
                set: { if !$0 { pendingDeleteScene = nil } }
            ),
            presenting: pendingDeleteScene
        ) { sc in
            Button(OmniL10n.loc("取消"), role: .cancel) { pendingDeleteScene = nil }
            Button(OmniL10n.loc("删除"), role: .destructive) {
                appState.automationService.deleteScene(id: sc.id)
                pendingDeleteScene = nil
            }
        } message: { sc in
            Text(sc.name)
        }
        .alert(
            OmniL10n.loc("确认删除此自动化规则？"),
            isPresented: Binding(
                get: { pendingDeleteRule != nil },
                set: { if !$0 { pendingDeleteRule = nil } }
            ),
            presenting: pendingDeleteRule
        ) { rule in
            Button(OmniL10n.loc("取消"), role: .cancel) { pendingDeleteRule = nil }
            Button(OmniL10n.loc("删除"), role: .destructive) {
                appState.automationService.deleteRule(id: rule.id)
                pendingDeleteRule = nil
            }
        } message: { rule in
            Text(rule.name)
        }
        .alert(OmniL10n.loc("确认重置默认场景？"), isPresented: $showResetScenesConfirm) {
            Button(OmniL10n.loc("取消"), role: .cancel) {}
            Button(OmniL10n.loc("重置"), role: .destructive) {
                appState.automationService.resetScenes()
            }
        }
        .alert(OmniL10n.loc("确认重置默认规则？"), isPresented: $showResetRulesConfirm) {
            Button(OmniL10n.loc("取消"), role: .cancel) {}
            Button(OmniL10n.loc("重置"), role: .destructive) {
                appState.automationService.resetRules()
            }
        }
    }

    private func sceneSummary(_ scene: WorkspaceScene) -> String {
        var parts: [String] = []
        if let f = scene.focusModeEnabled {
            parts.append(f ? OmniL10n.loc("开启专注模式") : OmniL10n.loc("退出专注模式"))
        }
        if let a = scene.keepAwakeEnabled {
            parts.append(a ? OmniL10n.loc("开启保持唤醒") : OmniL10n.loc("关闭保持唤醒"))
        }
        if let c = scene.menuBarCollapsed {
            parts.append(c ? OmniL10n.loc("收起菜单栏折叠区") : OmniL10n.loc("展开菜单栏折叠区"))
        }
        if let wsID = scene.windowWorkspaceID,
           let ws = appState.windowWorkspaces.first(where: { $0.id == wsID }) {
            parts.append(ws.name)
        }
        if let wfID = scene.workflowPipelineID,
           let wf = appState.workflowPipelines.first(where: { $0.id == wfID }) {
            parts.append(wf.name)
        }
        return parts.isEmpty ? OmniL10n.loc("自定义联动") : parts.joined(separator: " · ")
    }

    private func cleanupPendingTempRoot() {
        if let tempRoot = lastPendingTempCleanup {
            lastPendingTempCleanup = nil
            try? FileManager.default.removeItem(at: tempRoot)
        }
    }

    private func stageCatalogExtension(_ listing: CommunityExtensionListing) {
        do {
            let staged = try CommunityExtensionCatalogEngine.stageForReview(listing)
            cleanupPendingTempRoot()
            lastPendingTempCleanup = staged.tempRoot
            archiveImportGen &+= 1
            pendingInstallExtension = PendingExtensionInstall(
                folderURL: staged.folderURL,
                preview: staged.preview,
                tempRootToCleanup: staged.tempRoot
            )
        } catch {
            ToastHUDController.shared.show(message: error.localizedDescription, symbol: "exclamationmark.triangle", accent: .red)
        }
    }

    private func installExtensionFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.prompt = appState.t("检查并安装扩展", "Review & Install")
        if panel.runModal() == .OK, let url = panel.url {
            do {
                let preview = try ExtensionManifestEngine.inspectExtensionFolder(at: url)
                cleanupPendingTempRoot()
                archiveImportGen &+= 1
                pendingInstallExtension = PendingExtensionInstall(folderURL: url, preview: preview, tempRootToCleanup: nil)
            } catch {
                ToastHUDController.shared.show(message: error.localizedDescription, symbol: "exclamationmark.triangle", accent: .red)
            }
        }
    }

    private func importExtensionArchive() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        var types: [UTType] = [.zip]
        if let omniExt = UTType(filenameExtension: "omnikitext") {
            types.insert(omniExt, at: 0)
        }
        panel.allowedContentTypes = types
        panel.prompt = appState.t("检查并安装扩展", "Review & Install")
        guard panel.runModal() == .OK, let url = panel.url else { return }

        archiveImportGen &+= 1
        let gen = archiveImportGen
        isImportingExtensionArchive = true
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let res = try ExtensionManifestEngine.inspectExtensionArchive(at: url)
                Task { @MainActor in
                    self.isImportingExtensionArchive = false
                    guard self.archiveImportGen == gen else {
                        try? FileManager.default.removeItem(at: res.tempRoot)
                        return
                    }
                    self.cleanupPendingTempRoot()
                    self.lastPendingTempCleanup = res.tempRoot
                    self.pendingInstallExtension = PendingExtensionInstall(
                        folderURL: res.extractedFolder,
                        preview: res.extensionInfo,
                        tempRootToCleanup: res.tempRoot
                    )
                }
            } catch {
                Task { @MainActor in
                    self.isImportingExtensionArchive = false
                    guard self.archiveImportGen == gen else { return }
                    ToastHUDController.shared.show(message: error.localizedDescription, symbol: "exclamationmark.triangle", accent: .red)
                }
            }
        }
    }

    private func exportExtensionPackage(_ ext: InstalledOmniExtension) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "\(ext.manifest.id).omnikitext"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let dest = panel.url else { return }
        let srcDir = URL(fileURLWithPath: ext.directoryPath)
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try ExtensionManifestEngine.exportExtensionArchive(
                    extensionDirectory: srcDir,
                    to: dest
                )
                Task { @MainActor in
                    ToastHUDController.shared.show(
                        message: OmniL10n.locf("已导出扩展包：%@", dest.lastPathComponent),
                        symbol: "square.and.arrow.up",
                        accent: .green
                    )
                }
            } catch {
                Task { @MainActor in
                    ToastHUDController.shared.show(message: error.localizedDescription, symbol: "exclamationmark.triangle.fill", accent: .red)
                }
            }
        }
    }

    private var createWorkflowSheet: some View {
        let currentOut = newWorkflowSteps.last?.outputKind ?? .none
        let compatibleNextSteps = PipelineStepKind.allCases.filter {
            newWorkflowSteps.isEmpty ? $0.inputKind == .none : $0.inputKind == currentOut
        }
        let validationError = WorkflowPipelineEngine.validate(steps: newWorkflowSteps)

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "arrow.triangle.branch")
                    .font(.title3)
                    .foregroundStyle(.indigo)
                Text(editingWorkflowID == nil ? OmniL10n.loc("新建动作串联工作流") : OmniL10n.loc("编辑动作串联工作流"))
                    .font(.system(size: 15, weight: .bold))
                Spacer()
                OmniActionButton(title: OmniL10n.loc("关闭"), role: .secondary, height: 24) {
                    showCreateWorkflowSheet = false
                }
            }

            OmniTextField(placeholder: OmniL10n.loc("工作流名称（如 截图翻译并复制）"), text: $newWorkflowName)

            VStack(alignment: .leading, spacing: 6) {
                Text(OmniL10n.loc("当前步骤链路："))
                    .font(.system(size: 12, weight: .semibold))
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        if newWorkflowSteps.isEmpty {
                            Text(OmniL10n.loc("请从下方选择一个触发步骤作为起点"))
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(Array(newWorkflowSteps.enumerated()), id: \.offset) { idx, step in
                                HStack(spacing: 4) {
                                    Label(step.title, systemImage: step.sfSymbol)
                                        .font(.system(size: 11.5, weight: .medium))
                                    Button {
                                        newWorkflowSteps.remove(at: idx)
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .font(.system(size: 11))
                                            .foregroundStyle(.secondary)
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 5)
                                .background(RoundedRectangle(cornerRadius: 7).fill(Color.indigo.opacity(0.14)))
                                if idx < newWorkflowSteps.count - 1 {
                                    Image(systemName: "arrow.right")
                                        .font(.system(size: 10))
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    .frame(minHeight: 30)
                }
                .fixedSize(horizontal: false, vertical: true)
            }

            if newWorkflowSteps.contains(.translateText) {
                HStack(spacing: 8) {
                    Text(OmniL10n.loc("翻译目标语言："))
                        .font(.system(size: 12, weight: .medium))
                    Picker("", selection: $newWorkflowTargetLang) {
                        Text(OmniL10n.loc("跟随翻译器默认设置")).tag(TranslationLanguage?.none)
                        ForEach(TranslationLanguage.allCases.filter { $0 != .auto }, id: \.self) { lang in
                            Text(lang.title).tag(TranslationLanguage?.some(lang))
                        }
                    }
                    .labelsHidden()
                    .frame(maxWidth: 220)
                }
            }

            Text(OmniL10n.loc("追加兼容步骤："))
                .font(.system(size: 12, weight: .semibold))
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 135), spacing: 8)], spacing: 8) {
                ForEach(compatibleNextSteps) { step in
                    OmniActionButton(title: step.title, systemImage: step.sfSymbol, role: .secondary, height: 26) {
                        newWorkflowSteps.append(step)
                    }
                }
            }

            if let validationError {
                Text(validationError)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.orange)
            }

            Spacer()

            HStack {
                Spacer()
                OmniActionButton(title: OmniL10n.loc("保存工作流"), systemImage: "checkmark.circle.fill", role: .primary, height: 28) {
                    let isEditingBuiltIn = editingWorkflowID.flatMap { eid in
                        appState.workflowPipelines.first(where: { $0.id == eid })?.isBuiltIn
                    } ?? false
                    let wf = WorkflowPipeline(
                        id: editingWorkflowID ?? UUID(),
                        name: newWorkflowName,
                        sfSymbol: newWorkflowSteps.first?.sfSymbol ?? "arrow.triangle.branch",
                        steps: newWorkflowSteps,
                        targetLanguage: newWorkflowSteps.contains(.translateText) ? newWorkflowTargetLang : nil,
                        isBuiltIn: isEditingBuiltIn
                    )
                    if appState.saveWorkflowPipeline(wf) {
                        showCreateWorkflowSheet = false
                        ToastHUDController.shared.show(message: OmniL10n.locf("已保存工作流：%@", wf.name), symbol: "checkmark.circle.fill", accent: .green)
                    }
                }
                .disabled(newWorkflowName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || validationError != nil)
            }
        }
        .padding(16)
        .frame(width: 580, height: 420)
    }

    private func chooseSyncFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = OmniL10n.loc("选择同步目录")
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
            ToastHUDController.shared.show(message: OmniL10n.locf("已导出配置备份到 %@", "\(url.lastPathComponent)"), symbol: "checkmark.circle.fill", accent: .green)
        } catch {
            ToastHUDController.shared.show(message: OmniL10n.locf("导出失败：%@", "\(error.localizedDescription)"), symbol: "exclamationmark.triangle", accent: .red)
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
            ToastHUDController.shared.show(message: OmniL10n.loc("已成功导入并恢复配置"), symbol: "checkmark.circle.fill", accent: .green)
        } catch {
            ToastHUDController.shared.show(message: OmniL10n.loc("导入失败：文件格式无效"), symbol: "exclamationmark.triangle", accent: .red)
        }
    }

    private var shortcutsTab: some View {
        let trimmedSQ = shortcutSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let visibleShortcuts = HotkeyAction.allCases.filter { action in
            trimmedSQ.isEmpty || action.title.lowercased().contains(trimmedSQ) || appState.hotkeyManager.displayLabel(for: action).lowercased().contains(trimmedSQ)
        }
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                OmniSearchField(placeholder: OmniL10n.loc("搜索快捷键动作名称或键位…", lang: appState.appLanguage), text: $shortcutSearchQuery)
                Text(appState.t("需含 ⌘ / ⌥ / ⌃", "⌘/⌥/⌃ required"))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                OmniActionButton(title: appState.t("恢复默认快捷键", "Reset All Shortcuts"), systemImage: "arrow.counterclockwise", role: .secondary, height: 26) {
                    stopRecording()
                    appState.hotkeyManager.resetAllToDefaults { appState.isEnabled($0) }
                    ToastHUDController.shared.show(message: OmniL10n.loc("已恢复全部默认快捷键"), symbol: "keyboard", accent: .blue)
                }
            }

            if visibleShortcuts.isEmpty {
                OmniEmptyState(
                    icon: "keyboard",
                    title: OmniL10n.loc("没有匹配的快捷键", lang: appState.appLanguage),
                    subtitle: OmniL10n.loc("请尝试搜索动作名称或修饰键符号", lang: appState.appLanguage)
                )
            } else {
                ForEach(visibleShortcuts, id: \.rawValue) { action in
                    let isRecording = recordingAction == action
                    let isHotkeyDisabled = appState.hotkeyManager.isDisabled(action)
                    OmniCard(padding: 11, highlightBorder: isRecording ? .accentColor : nil) {
                        HStack(spacing: 10) {
                            Text(action.title)
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(isHotkeyDisabled ? .secondary : .primary)
                            Spacer()
                            if let mod = action.requiredModule, !appState.isEnabled(mod) {
                                OmniBadge(text: appState.t("模块已停用", "Module Off"), color: .secondary)
                            } else if !isHotkeyDisabled && appState.hotkeyManager.failedActions.contains(action.rawValue) {
                                OmniBadge(text: appState.t("冲突", "Conflict"), color: .orange)
                            }
                            Button {
                                if isRecording {
                                    stopRecording()
                                } else {
                                    startRecording(for: action)
                                }
                            } label: {
                                if isRecording {
                                    OmniBadge(text: OmniL10n.loc("请按下新快捷键…"), color: .accentColor, showDot: true)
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
                            .help(isHotkeyDisabled ? OmniL10n.loc("已禁用此快捷键（不与 IDE/设计软件冲突）") : OmniL10n.loc("已启用此快捷键"))
                        }
                    }
                }
            }
        }
    }

    private var permissionsTab: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(appState.t("仅在使用截图/窗口分屏/日历等能力时才需对应系统权限：", "Permissions are only requested when using matching features:"))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                Spacer()
                OmniActionButton(title: appState.t("刷新权限状态", "Refresh"), systemImage: "arrow.clockwise", role: .secondary, height: 26) {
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
                            title: granted ? appState.t("打开系统设置", "Open Settings") : appState.t("请求授权", "Request Access"),
                            role: granted ? .secondary : .primary,
                            height: 28
                        ) {
                            if granted {
                                appState.permissionManager.openSystemSettings(for: perm)
                            } else {
                                appState.permissionManager.request(perm)
                            }
                        }
                    }
                }
            }

            OmniCard(padding: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 14) {
                        Image(systemName: "stethoscope")
                            .font(.title2)
                            .foregroundStyle(Color.accentColor)

                        VStack(alignment: .leading, spacing: 3) {
                            Text(appState.t("系统诊断与问题反馈", "Diagnostics & Bug Reports"))
                                .font(.system(size: 14, weight: .semibold))
                            Text(appState.t("一键生成自动脱敏的系统环境、权限状态与活跃模块报告，支持预览审查后再复制或导出",
                                            "Generate path- and secret-redacted environment & permission Markdown diagnostics with pre-export review"))
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        }

                        Spacer()
                    }

                    HStack(spacing: 8) {
                        Spacer()
                        OmniActionButton(title: appState.t("复制脱敏诊断报告", "Copy Sanitized Diagnostics"), systemImage: "doc.on.clipboard", role: .secondary, height: 28) {
                            copyDiagnosticsReport()
                        }
                        OmniActionButton(title: OmniL10n.loc("审查并导出诊断包…"), systemImage: "shield.lefthalf.filled", role: .primary, height: 28) {
                            diagnosticNotesDraft = ""
                            showDiagnosticReviewSheet = true
                        }
                    }
                }
            }
        }
    }

    private var diagnosticReviewSheet: some View {
        let previewText = appState.generateDiagnosticReport(extraNotes: diagnosticNotesDraft)
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "shield.lefthalf.filled")
                    .font(.title3)
                    .foregroundStyle(.green)
                VStack(alignment: .leading, spacing: 2) {
                    Text(OmniL10n.loc("脱敏诊断包预览与审查"))
                        .font(.system(size: 15, weight: .bold))
                    Text(OmniL10n.loc("已自动将主目录、API Key、Bearer Token 与密码信息脱敏为 ~ / [REDACTED]"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                OmniActionButton(title: OmniL10n.loc("关闭"), role: .secondary, height: 24) {
                    showDiagnosticReviewSheet = false
                }
            }

            OmniTextField(placeholder: OmniL10n.loc("补充复现步骤或备注（可选，导出前同样自动脱敏）"), text: $diagnosticNotesDraft)

            OmniCodeViewer(title: "OmniKit-Diagnostics-Sanitized.md", text: previewText, language: .plain)
                .frame(height: 250)

            HStack(spacing: 8) {
                Spacer()
                OmniActionButton(title: OmniL10n.loc("复制脱敏内容"), systemImage: "doc.on.clipboard", role: .secondary, height: 28) {
                    appState.clipboardService.copyPlainText(previewText, toastMessage: OmniL10n.loc("已复制脱敏诊断报告"))
                }
                OmniActionButton(title: OmniL10n.loc("导出文件…"), systemImage: "square.and.arrow.up", role: .primary, height: 28) {
                    saveSanitizedDiagnosticBundle(previewText)
                }
            }
        }
        .padding(16)
        .frame(width: 620, height: 440)
    }

    private func copyDiagnosticsReport() {
        let metrics = appState.metrics
        let osVersion = ProcessInfo.processInfo.operatingSystemVersionString
        let enabledList = OmniModuleDescriptor.all
            .filter { appState.isEnabled($0.id) }
            .map { $0.id.rawValue }
            .joined(separator: ", ")
        let permLines = SystemPermission.allCases.map { perm in
            let stateText = appState.permissionManager.isGranted(perm)
                ? OmniL10n.loc("已授权")
                : OmniL10n.loc("未授权")
            return "- \(perm.title): \(stateText)"
        }.joined(separator: "\n")

        let captureStatus = appState.packetCaptureService.isRunning
            ? OmniL10n.locf("运行中 (端口 %@)", "\(appState.packetCaptureService.port)")
            : OmniL10n.loc("未开启")

        let reportLines: [String] = [
            "# \(OmniL10n.loc("OmniKit 诊断报告"))",
            "- \(OmniL10n.loc("生成时间")): \(ISO8601DateFormatter().string(from: Date()))",
            "- \(OmniL10n.loc("macOS 版本")): \(osVersion)",
            "- \(OmniL10n.loc("机型 / 芯片")): \(metrics.modelIdentifier) / \(metrics.cpuBrand)",
            "- CPU / GPU / \(OmniL10n.loc("内存")) / \(OmniL10n.loc("磁盘")): \(String(format: "%.1f%%", metrics.cpuTotal * 100.0)) / \(String(format: "%.1f%%", metrics.gpuUtilizationPercent)) / \(SystemMetricsFormatter.formatBytes(metrics.memoryUsedBytes))/\(SystemMetricsFormatter.formatBytes(metrics.memoryTotalBytes)) / \(SystemMetricsFormatter.formatBytes(metrics.diskUsedBytes))/\(SystemMetricsFormatter.formatBytes(metrics.diskTotalBytes))",
            "- \(OmniL10n.loc("活跃内网穿透")): \(appState.tunnelService.activeTunnelCount)",
            "- \(OmniL10n.loc("抓包代理状态")): \(captureStatus)",
            "- \(OmniL10n.loc("已启用模块")): \(enabledList)",
            "",
            "## \(OmniL10n.loc("系统权限状态"))",
            permLines
        ]
        let report = DiagnosticBundleEngine.redactSensitiveText(reportLines.joined(separator: "\n"))
        appState.clipboardService.copyPlainText(report, toastMessage: OmniL10n.loc("已复制 Markdown 系统诊断报告"))
    }

    private func saveSanitizedDiagnosticBundle(_ report: String) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "OmniKit-Diagnostics-Sanitized.md"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try Data(report.utf8).write(to: url, options: .atomic)
            showDiagnosticReviewSheet = false
            NSWorkspace.shared.activateFileViewerSelecting([url])
            ToastHUDController.shared.show(
                message: OmniL10n.locf("已导出脱敏诊断包：%@", url.lastPathComponent),
                symbol: "shield.lefthalf.filled",
                accent: .green
            )
        } catch {
            ToastHUDController.shared.show(message: String(error.localizedDescription.prefix(80)), symbol: "exclamationmark.triangle.fill", accent: .red)
        }
    }

    private func setLaunchAtLogin(enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            let status = SMAppService.mainApp.status
            launchAtLogin = (status == .enabled)
            if enabled && status == .requiresApproval {
                ToastHUDController.shared.show(
                    message: OmniL10n.loc("请在「系统设置 → 登录项」中允许 OmniKit 开机自启"),
                    symbol: "exclamationmark.triangle",
                    accent: .orange
                )
                SMAppService.openSystemSettingsLoginItems()
            } else {
                ToastHUDController.shared.show(
                    message: (enabled && status == .enabled)
                        ? OmniL10n.loc("已启用开机自动启动")
                        : OmniL10n.loc("已关闭开机自动启动"),
                    symbol: "power.circle.fill",
                    accent: (enabled && status == .enabled) ? .green : .secondary
                )
            }
        } catch {
            launchAtLogin = (SMAppService.mainApp.status == .enabled)
            ToastHUDController.shared.show(
                message: OmniL10n.loc("将 OmniKit.app 拖入「应用程序」文件夹后即可注册开机自启"),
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
                    message: OmniL10n.locf("已更新「%@」为 %@", "\(action.title)", "\(combo.displayLabel)"),
                    symbol: "keyboard",
                    accent: .green
                )
                return nil
            }
            ToastHUDController.shared.show(
                message: OmniL10n.loc("快捷键必须包含 ⌘ / ⌥ / ⌃ 等修饰键，按 Esc 取消录制"),
                symbol: "keyboard",
                accent: .orange
            )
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
