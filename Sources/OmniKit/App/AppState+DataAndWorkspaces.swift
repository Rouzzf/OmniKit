import AppKit
import Foundation
import OmniKitCore
import SwiftUI

@MainActor
extension AppState {
    // MARK: - Hosts CRUD

    func addHostsProfile(name: String) {
        _ = hostsStore.addProfile(name: name)
        hostsProfiles = hostsStore.profiles
    }

    func updateHostsProfile(_ profile: HostsProfile) {
        hostsStore.updateProfile(profile)
        hostsProfiles = hostsStore.profiles
    }

    func toggleHostsProfile(id: UUID) {
        hostsStore.toggleProfile(id: id)
        hostsProfiles = hostsStore.profiles
    }

    func deleteHostsProfile(id: UUID) {
        hostsStore.deleteProfile(id: id)
        hostsProfiles = hostsStore.profiles
    }

    // MARK: - Snippets CRUD

    func addSnippet(title: String, keyword: String, category: String, content: String) {
        _ = snippetStore.add(title: title, keyword: keyword, category: category, content: content)
        snippets = snippetStore.snippets
    }

    func updateSnippet(_ item: SnippetItem) {
        snippetStore.update(item)
        snippets = snippetStore.snippets
    }

    func deleteSnippet(id: UUID) {
        snippetStore.delete(id: id)
        snippets = snippetStore.snippets
    }

    // MARK: - Right-Click Helper Config CRUD

    func updateRightClickConfig(_ config: RightClickHelperConfig) {
        rightClickConfig = config
        rightClickConfigStore.save(config)
    }

    func addRightClickApp(_ app: RightClickManagedApp) {
        var next = rightClickConfig
        if let existingIdx = next.apps.firstIndex(where: { $0.appPath == app.appPath }) {
            next.apps[existingIdx] = app
        } else {
            next.apps.append(app)
        }
        updateRightClickConfig(next)
    }

    func removeRightClickApp(id: UUID) {
        var next = rightClickConfig
        next.apps.removeAll { $0.id == id }
        updateRightClickConfig(next)
    }

    func moveRightClickApp(id: UUID, direction: Int) {
        var next = rightClickConfig
        guard let idx = next.apps.firstIndex(where: { $0.id == id }) else { return }
        let targetIdx = idx + direction
        guard targetIdx >= 0 && targetIdx < next.apps.count else { return }
        next.apps.swapAt(idx, targetIdx)
        updateRightClickConfig(next)
    }

    @discardableResult
    func rediscoverRightClickApps() -> Int {
        let merged = RightClickHelperEngine.rediscoverMerge(existing: rightClickConfig)
        if merged.addedCount > 0 {
            updateRightClickConfig(merged.config)
        }
        return merged.addedCount
    }

    func addCustomNewFileTemplate(_ template: CustomNewFileTemplate) {
        var next = rightClickConfig
        next.templates.append(template)
        updateRightClickConfig(next)
    }

    func removeCustomNewFileTemplate(id: String) {
        var next = rightClickConfig
        next.templates.removeAll { $0.id == id }
        updateRightClickConfig(next)
    }

    // MARK: - Scratchpad CRUD

    func updateScratchpadNote(_ note: ScratchpadNote) {
        scratchpadStore.update(note, immediate: false)
        scratchpadNotes = scratchpadStore.notes
    }

    func addScratchpadNote(title: String, content: String = "", accentHex: String = "#3B82F6") -> ScratchpadNote {
        let created = scratchpadStore.add(title: title, content: content, accentHex: accentHex)
        scratchpadNotes = scratchpadStore.notes
        return created
    }

    func deleteScratchpadNote(id: UUID) {
        scratchpadStore.delete(id: id)
        scratchpadNotes = scratchpadStore.notes
    }

    // MARK: - Drop Shelf

    func addDropShelfURLs(_ urls: [URL]) {
        for url in urls where !dropShelfURLs.contains(url) {
            dropShelfURLs.append(url)
        }
    }

    func removeDropShelfURL(_ url: URL) {
        dropShelfURLs.removeAll { $0 == url }
    }

    func clearDropShelf() {
        dropShelfURLs.removeAll()
    }

    // MARK: - Window Workspace Presets

    func saveCurrentWindowWorkspace(name: String) {
        let entries = windowManager.captureCurrentWorkspaceEntries()
        guard !entries.isEmpty else {
            ToastHUDController.shared.show(message: OmniL10n.loc("未检测到可保存的外部应用窗口（需辅助功能权限）"), symbol: "macwindow", accent: .orange)
            return
        }
        _ = windowWorkspaceStore.savePreset(name: name, entries: entries)
        windowWorkspaces = windowWorkspaceStore.presets
        ToastHUDController.shared.show(message: OmniL10n.locf("已保存工作区「%@」（共 %@ 个窗口）", "\(name)", "\(entries.count)"), symbol: "checkmark.circle.fill", accent: .green)
    }

    func applyWindowWorkspace(_ preset: WindowWorkspacePreset) {
        onClosePopover?()
        let result = windowManager.applyWorkspace(preset, permissionManager: permissionManager)
        let msg: String
        if result.skippedApps.isEmpty {
            msg = OmniL10n.locf("已恢复工作区「%@」（对齐 %@ 个窗口）", "\(preset.name)", "\(result.restored)")
        } else {
            msg = OmniL10n.locf("已恢复工作区「%@」（对齐 %@ 个窗口 · %@ 个未运行已跳过）", "\(preset.name)", "\(result.restored)", "\(result.skippedApps.count)")
        }
        ToastHUDController.shared.show(message: msg, symbol: "macwindow.on.rectangle", accent: result.restored > 0 ? .indigo : .orange)
    }

    func deleteWindowWorkspace(id: UUID) {
        windowWorkspaceStore.delete(id: id)
        windowWorkspaces = windowWorkspaceStore.presets
    }

    // MARK: - Focus Mode, Workflows, Git Profiles & Diagnostics

    func toggleFocusMode() {
        focusModeService.toggle(appState: self)
    }

    func wireAutomationService() {
        automationService.onActivateScene = { [weak self] scene in
            self?.activateWorkspaceScene(scene)
        }
        automationService.onRunWorkflow = { [weak self] id in
            guard let self, let wf = self.workflowPipelines.first(where: { $0.id == id }) else { return }
            self.runWorkflowPipeline(wf)
        }
        automationService.onSetFocusMode = { [weak self] on in
            guard let self else { return }
            if on != self.focusModeService.isActive {
                self.focusModeService.toggle(appState: self)
            }
        }
        automationService.onSetKeepAwake = { [weak self] on in
            guard let self else { return }
            if on {
                self.keepAwake.activate(preset: .indefinite, showToast: false)
            } else {
                self.keepAwake.deactivate(showToast: false)
            }
        }
        automationService.onSetMenuBarCollapsed = { [weak self] collapsed in
            self?.onSetMenuBarCollapsed?(collapsed)
        }
        automationService.onOpenTool = { [weak self] name in
            guard let self else { return }
            if let mod = ModuleID(rawValue: name), let tool = StandaloneToolID.from(moduleID: mod) {
                self.openStandaloneTool(tool)
            }
        }
        automationService.onShowToast = { msg in
            ToastHUDController.shared.show(message: msg, symbol: "bolt.fill", accent: .indigo)
        }
    }

    func activateWorkspaceScene(_ scene: WorkspaceScene) {
        onClosePopover?()
        automationService.activeSceneID = scene.id
        if let wsID = scene.windowWorkspaceID,
           let preset = windowWorkspaces.first(where: { $0.id == wsID }) {
            _ = windowManager.applyWorkspace(preset, permissionManager: permissionManager)
        }
        if let focusOn = scene.focusModeEnabled, focusOn != focusModeService.isActive {
            focusModeService.toggle(appState: self)
        }
        if let awakeOn = scene.keepAwakeEnabled {
            if awakeOn {
                keepAwake.activate(preset: .indefinite, showToast: false)
            } else {
                keepAwake.deactivate(showToast: false)
            }
        }
        if let collapsed = scene.menuBarCollapsed {
            onSetMenuBarCollapsed?(collapsed)
        }
        if let gitID = scene.gitProfileID,
           let profile = gitProfiles.first(where: { $0.id == gitID }) {
            Task.detached(priority: .userInitiated) {
                let (ok, message) = DevEnvironmentManagerEngine.applyGitIdentity(
                    name: profile.userName,
                    email: profile.userEmail,
                    signingKey: profile.signingKey
                )
                if !ok {
                    await MainActor.run {
                        ToastHUDController.shared.show(
                            message: message,
                            symbol: "exclamationmark.triangle",
                            accent: .orange
                        )
                    }
                }
            }
        }
        if let aiID = scene.aiProfileID,
           let profile = aiService.savedProfiles.first(where: { $0.id == aiID }) {
            aiService.activateSavedProfile(profile)
        }
        ToastHUDController.shared.show(
            message: OmniL10n.locf("已切换至场景「%@」", scene.name),
            symbol: scene.sfSymbol,
            accent: .indigo
        )
        if let wfID = scene.workflowPipelineID,
           let wf = workflowPipelines.first(where: { $0.id == wfID }) {
            runWorkflowPipeline(wf)
        }
    }

    func handleDeepLink(_ url: URL) {
        guard let action = OmniURLSchemeEngine.parse(url) else {
            ToastHUDController.shared.show(
                message: OmniL10n.loc("无法识别的 omnikit:// 链接指令"),
                symbol: "link.badge.plus",
                accent: .orange
            )
            return
        }
        switch action {
        case .capture(let mode):
            switch mode {
            case "long": triggerScrollingScreenshot()
            case "ocr": triggerScreenshot(mode: .ocrOnly)
            case "translate": triggerScreenshot(mode: .ocrTranslate)
            default: triggerScreenshot(mode: .interactive)
            }
        case .translate(let text):
            if let text, !text.isEmpty {
                presentTranslation(text: String(text.prefix(8_000)), sourceLabel: "URL")
            } else {
                onTriggerTranslateSelection?()
            }
        case .focus(let state):
            switch state {
            case "on":
                if !focusModeService.isActive { focusModeService.toggle(appState: self) }
            case "off":
                if focusModeService.isActive { focusModeService.toggle(appState: self) }
            default:
                focusModeService.toggle(appState: self)
            }
        case .keepAwake(let state):
            switch state {
            case "on": keepAwake.activate(preset: .indefinite, showToast: true)
            case "off": keepAwake.deactivate(showToast: true)
            default: keepAwake.toggle(preset: .hour1)
            }
        case .workflow(let id, let name):
            if let id, let wf = workflowPipelines.first(where: { $0.id == id }) {
                runWorkflowPipeline(wf)
            } else if let name, let wf = workflowPipelines.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
                runWorkflowPipeline(wf)
            }
        case .scene(let id, let name):
            if let id, let sc = automationService.scenes.first(where: { $0.id == id }) {
                activateWorkspaceScene(sc)
            } else if let name, let sc = automationService.scenes.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) {
                activateWorkspaceScene(sc)
            }
        case .tool(let name, let input):
            if name.lowercased() == "settings" {
                openSettings(tab: Int(input ?? "0") ?? 0)
            } else if let mod = ModuleID(rawValue: name), let tool = StandaloneToolID.from(moduleID: mod) {
                openStandaloneTool(tool, initialInput: input)
            } else {
                openWorkspace(destination: .dashboard)
            }
        case .palette(let query):
            if let query, !query.isEmpty {
                onOpenCommandPaletteWithQuery?(query)
            } else {
                onToggleCommandPalette?()
            }
        case .menuBar(let state):
            switch state {
            case "collapse": onSetMenuBarCollapsed?(true)
            case "expand": onSetMenuBarCollapsed?(false)
            default: onToggleMenuBarCollapse?()
            }
        }
    }

    func runWorkflowPipeline(_ pipeline: WorkflowPipeline) {
        pipelineRunner.run(pipeline, appState: self)
    }

    @discardableResult
    func saveWorkflowPipeline(_ pipeline: WorkflowPipeline) -> Bool {
        let ok = pipelineStore.addOrUpdate(pipeline)
        workflowPipelines = pipelineStore.pipelines
        return ok
    }

    func removeWorkflowPipeline(id: UUID) {
        pipelineStore.remove(id: id)
        workflowPipelines = pipelineStore.pipelines
    }

    func resetDefaultWorkflowPipelines() {
        pipelineStore.resetDefaults()
        workflowPipelines = pipelineStore.pipelines
    }

    @discardableResult
    func saveGitIdentityProfile(name: String, userName: String, userEmail: String, signingKey: String? = nil) -> Bool {
        let created = gitIdentityStore.addOrUpdate(name: name, userName: userName, userEmail: userEmail, signingKey: signingKey)
        gitProfiles = gitIdentityStore.profiles
        return created != nil
    }

    func removeGitIdentityProfile(id: UUID) {
        gitIdentityStore.remove(id: id)
        gitProfiles = gitIdentityStore.profiles
    }

    // MARK: - Project Context Quick Commands

    func addPinnedProjectFolder(_ url: URL) {
        let path = url.path
        guard !pinnedProjectPaths.contains(path) else { return }
        pinnedProjectPaths.append(path)
        refreshProjectCommands()
    }

    func removePinnedProjectFolder(_ path: String) {
        pinnedProjectPaths.removeAll { $0 == path }
        refreshProjectCommands()
    }

    func refreshProjectCommands() {
        let paths = pinnedProjectPaths
        Task.detached(priority: .utility) { [weak self] in
            var found: [ProjectQuickCommand] = []
            for p in paths {
                let url = URL(fileURLWithPath: p, isDirectory: true)
                found.append(contentsOf: ProjectContextEngine.discoverCommands(in: url))
            }
            let snapshot = found
            await MainActor.run { [weak self] in
                self?.discoveredProjectCommands = snapshot
            }
        }
    }

    func runProjectCommandInTerminal(_ cmd: ProjectQuickCommand) {
        if ProjectContextEngine.containsControlCharacters(cmd.projectPath)
            || ProjectContextEngine.containsControlCharacters(cmd.shellCommand) {
            ToastHUDController.shared.show(
                message: OmniL10n.loc("无法启动终端执行命令"),
                symbol: "exclamationmark.triangle",
                accent: .orange
            )
            return
        }
        onClosePopover?()
        let fullShell = "cd \(ProjectContextEngine.shellQuoted(cmd.projectPath)) && \(cmd.shellCommand)"
        let script = "on run argv\ntell application \"Terminal\"\ndo script (item 1 of argv)\nactivate\nend tell\nend run"
        DispatchQueue.global(qos: .userInitiated).async {
            let res = SafeProcessRunner.run(executable: "/usr/bin/osascript", arguments: ["-e", script, "--", fullShell], timeoutSeconds: 8, maxOutputBytes: 8192)
            Task { @MainActor in
                if res.exitCode == 0 {
                    ToastHUDController.shared.show(message: OmniL10n.locf("已在终端运行：%@", cmd.title), symbol: "terminal.fill", accent: .green)
                } else {
                    ToastHUDController.shared.show(message: OmniL10n.loc("无法启动终端执行命令"), symbol: "exclamationmark.triangle", accent: .orange)
                }
            }
        }
    }

    func generateDiagnosticReport(extraNotes: String = "") -> String {
        let arch: String = {
            #if arch(arm64)
            return "arm64"
            #elseif arch(x86_64)
            return "x86_64"
            #else
            return "unknown"
            #endif
        }()
        let aiCategory: String = {
            guard isEnabled(.aiAssistant) else { return "Disabled" }
            if aiService.config.provider == .ollama || aiService.config.provider == .lmStudio || aiService.config.isLocalEndpoint {
                return "Local / LAN Endpoint"
            }
            return "Remote / Cloud HTTPS Endpoint"
        }()
        let permList = SystemPermission.allCases.map { perm in
            (title: perm.title, granted: permissionManager.isGranted(perm))
        }
        let ctx = DiagnosticReportContext(
            appVersion: OmniKitMetadata.version,
            buildNumber: OmniKitMetadata.buildNumber,
            osVersion: ProcessInfo.processInfo.operatingSystemVersionString,
            architecture: arch,
            enabledModuleCount: enabledModules.count,
            totalModuleCount: ModuleID.allCases.count,
            permissionSummary: permList,
            aiEndpointCategory: aiCategory,
            installedExtensionCount: installedExtensions.count,
            workflowPipelineCount: workflowPipelines.count
        )
        return DiagnosticBundleEngine.generateSanitizedReport(ctx, extraNotes: extraNotes)
    }

    // MARK: - Role Presets & Sleep-Aware Power Management

    func applyRolePreset(_ kind: RolePresetKind) {
        let spec = RolePresetEngine.spec(for: kind)
        isApplyingPreset = true
        activeRolePreset = kind
        enabledModules = spec.enabledModules
        isApplyingPreset = false
        popoverTileIDs = spec.popoverTiles
        showCPUInMenuBar = spec.showCPU
        showGPUInMenuBar = spec.showGPU
        showMemoryInMenuBar = spec.showMemory
        showNetInMenuBar = spec.showNet
        showBatteryInMenuBar = spec.showBattery
        ToastHUDController.shared.show(
            message: OmniL10n.locf("已应用「%@」预设（已启用 %@ 个模块）", "\(OmniL10n.presetTitle(kind, lang: appLanguage))", "\(spec.enabledModules.count)"),
            symbol: kind.sfSymbol,
            accent: Color(hex: kind.accentHex)
        )
    }

    func installSleepWakeObservers() {
        shutdownPowerObservers()
        let nc = NSWorkspace.shared.notificationCenter
        let sleepNames: [NSNotification.Name] = [NSWorkspace.screensDidSleepNotification, NSWorkspace.willSleepNotification]
        let wakeNames: [NSNotification.Name] = [NSWorkspace.screensDidWakeNotification, NSWorkspace.didWakeNotification]

        for name in sleepNames {
            let obs = nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.pauseBackgroundTelemetryForSleep()
                }
            }
            sleepObservers.append(obs)
        }
        for name in wakeNames {
            let obs = nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.resumeBackgroundTelemetryAfterWake()
                }
            }
            sleepObservers.append(obs)
        }
    }

    func shutdownPowerObservers() {
        let nc = NSWorkspace.shared.notificationCenter
        for obs in sleepObservers {
            nc.removeObserver(obs)
        }
        sleepObservers.removeAll()
    }

    func pauseBackgroundTelemetryForSleep() {
        guard !isPowerPaused else { return }
        isPowerPaused = true
        stopMonitorTimer()
        trafficService.stopPolling()
        privacyGuardService.pauseForSleep()
        clipboardService.stopMonitoring()
        meetingReminderService.pauseForSleep()
        automationService.pauseForSleep()
        windowManager.setDragSnapEnabled(false, permissionManager: permissionManager)
        regionWatchTranslateService.stop()
        onPowerSleepChanged?(true)
    }

    func resumeBackgroundTelemetryAfterWake() {
        guard isPowerPaused else { return }
        isPowerPaused = false
        syncServicesWithModules()
        privacyGuardService.resumeFromSleep()
        meetingReminderService.resumeFromSleep()
        automationService.resumeAfterWake()
        onPowerSleepChanged?(false)
    }
}
