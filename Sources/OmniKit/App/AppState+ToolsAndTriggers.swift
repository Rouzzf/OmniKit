import AppKit
import Foundation
import OmniKitCore

@MainActor
extension AppState {
    // MARK: - Hotkey & Tool Triggers

    func handleHotkey(_ action: HotkeyAction) {
        switch action {
        case .commandPalette:
            onToggleCommandPalette?()
        case .screenshotInteractive:
            triggerScreenshot(mode: .interactive)
        case .screenshotOCR:
            triggerScreenshot(mode: .ocrOnly)
        case .clipboardPicker:
            onToggleClipboardPicker?()
        case .colorPicker:
            triggerColorPicker()
        case .dropShelf:
            onToggleDropShelf?()
        case .trafficMonitor:
            openStandaloneTool(.trafficMonitor)
        case .packetCapture:
            openStandaloneTool(.packetCapture)
        case .translateSelection:
            onTriggerTranslateSelection?()
        case .screenshotTranslate:
            triggerScreenshot(mode: .ocrTranslate)
        case .rightClickMenu:
            onTriggerRightClickMenu?()
        case .tunnelManager:
            openStandaloneTool(.tunnelManager)
        case .scratchpad:
            openStandaloneTool(.scratchpad)
        case .focusTimer:
            openStandaloneTool(.focusTimer)
        case .screenRuler:
            onClosePopover?()
            onToggleScreenRuler?()
        case .windowSwitcher:
            onClosePopover?()
            onToggleWindowSwitcher?()
        case .shortcutCheatsheet:
            onClosePopover?()
            onToggleShortcutCheatsheet?()
        case .screenRecorder:
            if screenRecorderService.isRecording {
                screenRecorderService.stopRecording()
            } else {
                onClosePopover?()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
                    guard let self else { return }
                    self.screenshotService.startUnifiedRegionRecording(permissionManager: self.permissionManager)
                }
            }
        case .toggleKeystrokeHUD:
            onToggleKeystrokeHUD?()
        case .miniCalendar:
            openStandaloneTool(.miniCalendar)
        case .aiAssistant:
            openAIAssistant(openSetup: !isAIReady)
        case .scrollingCapture:
            triggerScrollingScreenshot()
        case .regionWatchTranslate:
            triggerRegionWatchTranslate()
        case .inPlaceTranslate:
            triggerInPlaceTranslation()
        case .windowLeftHalf:
            triggerWindowSnap(.leftHalf)
        case .windowRightHalf:
            triggerWindowSnap(.rightHalf)
        case .windowTopHalf:
            triggerWindowSnap(.topHalf)
        case .windowBottomHalf:
            triggerWindowSnap(.bottomHalf)
        case .windowMaximize:
            triggerWindowSnap(.maximize)
        case .windowCenter:
            triggerWindowSnap(.center)
        }
    }

    func presentTranslation(text: String, sourceLabel: String = OmniL10n.loc("划词")) {
        onClosePopover?()
        if let onPresentTranslationText {
            onPresentTranslationText(text, sourceLabel)
        } else {
            openStandaloneTool(.translator, initialInput: text)
        }
    }

    func togglePopoverTile(_ tile: PopoverTileID) {
        if let idx = popoverTileIDs.firstIndex(of: tile) {
            if popoverTileIDs.count > 1 {
                popoverTileIDs.remove(at: idx)
            }
        } else if popoverTileIDs.count < 8 {
            popoverTileIDs.append(tile)
        } else {
            ToastHUDController.shared.show(message: OmniL10n.loc("托盘快捷宫格最多保留 8 项，请先取消一项再添加"), symbol: "square.grid.2x2", accent: .orange)
        }
    }

    func recordRecentHubTool(_ id: String) {
        recentHubToolIDs.removeAll { $0 == id }
        recentHubToolIDs.insert(id, at: 0)
        if recentHubToolIDs.count > 8 {
            recentHubToolIDs = Array(recentHubToolIDs.prefix(8))
        }
    }

    func togglePinnedHubTool(_ id: String) {
        if let idx = pinnedHubToolIDs.firstIndex(of: id) {
            pinnedHubToolIDs.remove(at: idx)
        } else {
            pinnedHubToolIDs.append(id)
        }
    }

    func triggerPopoverTile(_ tile: PopoverTileID) {
        switch tile {
        case .screenshot: triggerScreenshot(mode: .interactive)
        case .screenshotOCR: triggerScreenshot(mode: .ocrOnly)
        case .screenshotTranslate: triggerScreenshot(mode: .ocrTranslate)
        case .translateSelection: onTriggerTranslateSelection?()
        case .tunnelManager: openStandaloneTool(.tunnelManager)
        case .rightClickMenu: onTriggerRightClickMenu?()
        case .colorPicker: triggerColorPicker()
        case .clipboard: onToggleClipboardPicker?()
        case .devJSON: openStandaloneTool(.devJSON)
        case .devTimestamp: openStandaloneTool(.devTimestamp)
        case .portManager: openStandaloneTool(.portManager)
        case .packetCapture: openStandaloneTool(.packetCapture)
        case .trafficMonitor: openStandaloneTool(.trafficMonitor)
        case .appUninstaller: openStandaloneTool(.appUninstaller)
        case .systemCleaner: openStandaloneTool(.systemCleaner)
        case .dropShelf: onToggleDropShelf?()
        case .focusTimer: openStandaloneTool(.focusTimer)
        case .scratchpad: openStandaloneTool(.scratchpad)
        case .appUpdater: openStandaloneTool(.appUpdater)
        case .screenRuler: onClosePopover?(); onToggleScreenRuler?()
        case .apiClient: openStandaloneTool(.apiClient)
        case .pdfTools: openStandaloneTool(.pdfTools)
        case .batchRename: openStandaloneTool(.batchRename)
        case .lanShare: openStandaloneTool(.lanShare)
        case .localServices: openStandaloneTool(.localServices)
        case .screenRecorder: openStandaloneTool(.screenRecorder)
        case .windowSwitcher: onClosePopover?(); onToggleWindowSwitcher?()
        case .shortcutCheatsheet: onClosePopover?(); onToggleShortcutCheatsheet?()
        case .inputPeripherals: openStandaloneTool(.inputPeripherals)
        case .usbInspector: openStandaloneTool(.usbInspector)
        case .diskLens: openStandaloneTool(.diskLens)
        case .miniCalendar: openStandaloneTool(.miniCalendar)
        case .aiAssistant: openAIAssistant(openSetup: !isAIReady)
        case .scrollingCapture: triggerScrollingScreenshot()
        case .regionWatchTranslate: triggerRegionWatchTranslate()
        }
    }

    func presentAIQuickHUD(action: AIQuickActionKind, prompt: String, cgImage: CGImage? = nil, anchorPoint: NSPoint = NSEvent.mouseLocation) {
        onClosePopover?()
        let ctrl = aiQuickHUDController ?? AIQuickHUDController(appState: self)
        aiQuickHUDController = ctrl
        ctrl.present(action: action, prompt: prompt, cgImage: cgImage, anchorPoint: anchorPoint)
    }

    func confirmAndQuit() {
        let hasLiveTask = screenRecorderService.isRecording
            || packetCaptureService.isRunning
            || tunnelService.activeTunnelCount > 0
            || lanShareService.isRunning
            || regionWatchTranslateService.isActive
        guard hasLiveTask else {
            NSApp.terminate(nil)
            return
        }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = OmniL10n.loc("当前有进行中的录屏、抓包、穿透或快传任务，确定退出 OmniKit？")
        alert.addButton(withTitle: OmniL10n.loc("退出"))
        alert.addButton(withTitle: OmniL10n.loc("取消"))
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            NSApp.terminate(nil)
        }
    }

    func openAIAssistant(
        action: AIQuickActionKind? = nil,
        initialInput: String? = nil,
        autoRun: Bool = false,
        openSetup: Bool = false
    ) {
        let hasSeedInput = initialInput.map { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } ?? false
        if hasSeedInput {
            aiService.cancelCurrentRun()
            aiService.archiveCurrentConversationIfNeeded()
        }
        if let action {
            aiService.selectedAction = action
        }
        if let initialInput {
            aiService.draftInput = initialInput
        }
        if openSetup {
            aiService.requestExpandSetup = true
        }
        openStandaloneTool(.aiAssistant, initialInput: nil)
        if autoRun {
            aiService.startRun(action: aiService.selectedAction, input: aiService.draftInput, lang: appLanguage, resetThread: hasSeedInput)
        }
    }

    func triggerOCRToAI() {
        guard isAIReady else {
            openAIAssistant(openSetup: true)
            return
        }
        triggerScreenshot(mode: .ocrToAI)
    }

    func triggerVisionToAI() {
        guard isAIReady else {
            openAIAssistant(openSetup: true)
            return
        }
        triggerScreenshot(mode: .visionToAI)
    }

    func askAIEnvironmentHandler() -> (@MainActor @Sendable (AIQuickActionKind, String) -> Void)? {
        guard isAIReady else { return nil }
        return { [weak self] action, input in
            self?.openAIAssistant(action: action, initialInput: input, autoRun: true)
        }
    }

    func shortcutLabel(for tile: PopoverTileID) -> String? {
        switch tile {
        case .screenshot: return hotkeyManager.activeDisplayLabel(for: .screenshotInteractive)
        case .screenshotOCR: return hotkeyManager.activeDisplayLabel(for: .screenshotOCR)
        case .screenshotTranslate: return hotkeyManager.activeDisplayLabel(for: .screenshotTranslate)
        case .translateSelection: return hotkeyManager.activeDisplayLabel(for: .translateSelection)
        case .tunnelManager: return hotkeyManager.activeDisplayLabel(for: .tunnelManager)
        case .rightClickMenu: return hotkeyManager.activeDisplayLabel(for: .rightClickMenu)
        case .colorPicker: return hotkeyManager.activeDisplayLabel(for: .colorPicker)
        case .clipboard: return hotkeyManager.activeDisplayLabel(for: .clipboardPicker)
        case .packetCapture: return hotkeyManager.activeDisplayLabel(for: .packetCapture)
        case .trafficMonitor: return hotkeyManager.activeDisplayLabel(for: .trafficMonitor)
        case .dropShelf: return hotkeyManager.activeDisplayLabel(for: .dropShelf)
        case .focusTimer: return hotkeyManager.activeDisplayLabel(for: .focusTimer)
        case .scratchpad: return hotkeyManager.activeDisplayLabel(for: .scratchpad)
        case .screenRuler: return hotkeyManager.activeDisplayLabel(for: .screenRuler)
        case .screenRecorder: return hotkeyManager.activeDisplayLabel(for: .screenRecorder)
        case .windowSwitcher: return hotkeyManager.activeDisplayLabel(for: .windowSwitcher)
        case .shortcutCheatsheet: return hotkeyManager.activeDisplayLabel(for: .shortcutCheatsheet)
        case .aiAssistant: return hotkeyManager.activeDisplayLabel(for: .aiAssistant)
        case .miniCalendar: return hotkeyManager.activeDisplayLabel(for: .miniCalendar)
        case .scrollingCapture: return hotkeyManager.activeDisplayLabel(for: .scrollingCapture)
        case .regionWatchTranslate: return hotkeyManager.activeDisplayLabel(for: .regionWatchTranslate)
        case .portManager: return t("快查", "Quick")
        default: return t("独立窗", "Window")
        }
    }

    func openStandaloneTool(_ tool: StandaloneToolID, initialInput: String? = nil) {
        onClosePopover?()
        onOpenStandaloneTool?(tool, initialInput)
    }

    func openWorkspace(destination: WorkspaceDestination) {
        onClosePopover?()
        switch destination {
        case .dashboard:
            selectedDestination = .dashboard
            onOpenWorkspace?()
        case .settings:
            openStandaloneTool(.settings(selectedSettingsTab))
        case .module(let id):
            if id == .aiAssistant {
                openAIAssistant(openSetup: !isAIReady)
            } else if let tool = StandaloneToolID.from(moduleID: id) {
                openStandaloneTool(tool)
            } else if id == .dropShelf {
                onToggleDropShelf?()
            }
        }
    }

    func openSettings(tab: Int = 0) {
        selectedSettingsTab = tab
        onClosePopover?()
        openStandaloneTool(.settings(tab))
    }

    func triggerScreenshot(mode: ScreenshotCaptureMode = .interactive, delaySeconds: Int = 0) {
        onClosePopover?()
        let delay = Double(max(0, delaySeconds)) + 0.12
        if delaySeconds > 0 {
            ToastHUDController.shared.show(
                message: OmniL10n.locf("将在 %@ 秒后冻结屏幕截图…", "\(delaySeconds)"),
                symbol: "timer",
                accent: .pink
            )
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self else { return }
            self.screenshotService.startCapture(mode: mode, permissionManager: self.permissionManager)
        }
    }

    func triggerRegionWatchTranslate() {
        onClosePopover?()
        if regionWatchTranslateService.isActive {
            regionWatchTranslateService.stop()
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
            guard let self else { return }
            self.screenshotService.startUnifiedRegionWatchTranslate(permissionManager: self.permissionManager)
        }
    }

    func triggerInPlaceTranslation() {
        onClosePopover?()
        let front = NSWorkspace.shared.frontmostApplication
        let targetApp = (front?.bundleIdentifier != Bundle.main.bundleIdentifier)
            ? front
            : windowManager.lastExternalApplication
        translationService.performInPlaceInputTranslation(
            targetApp: targetApp,
            clipboardMonitor: clipboardService
        )
    }

    func triggerScrollingScreenshot() {
        onClosePopover?()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
            guard let self else { return }
            self.screenshotService.startScrollingCapture(permissionManager: self.permissionManager)
        }
    }

    func triggerColorPicker() {
        onClosePopover?()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
            guard let self else { return }
            self.colorPickerService.pickColor(clipboard: self.clipboardService)
        }
    }

    func triggerWindowSnap(_ action: WindowSnapAction) {
        onClosePopover?()
        windowManager.snapFrontmostWindow(action, permissionManager: permissionManager)
    }

    func triggerWindowUndo() {
        onClosePopover?()
        windowManager.undoLastSnap(permissionManager: permissionManager)
    }
}
