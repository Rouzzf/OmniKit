import AppKit
import OmniKitCore
import SwiftUI

@MainActor
private final class StatusBarHostingView<Content: View>: NSHostingView<Content> {
    var onContentSizeChange: (() -> Void)?

    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }

    override func invalidateIntrinsicContentSize() {
        super.invalidateIntrinsicContentSize()
        onContentSizeChange?()
    }
}

@MainActor
final class MenuBarController: NSObject {
    private let statusItem: NSStatusItem
    private let popover: NSPopover
    private let appState: AppState
    private var hostingView: StatusBarHostingView<MenuBarStatusLabelView>?
    private var isLengthSyncScheduled = false

    // Menu bar icon collapse (Ice / Hidden Bar style)
    private var collapseToggleItem: NSStatusItem?
    private var collapseSpacerItem: NSStatusItem?
    private var collapseHoverTracker: CollapseHoverTrackerView?
    private let collapsedDefaultsKey = "omnikit.menuBarCollapsed"
    private var isMenuBarCollapsed = UserDefaults.standard.bool(forKey: "omnikit.menuBarCollapsed")
    private var autoRehideTimer: Timer?

    var statusButton: NSStatusBarButton? {
        statusItem.button
    }

    var debugPopover: NSPopover {
        popover
    }

    init(appState: AppState) {
        self.appState = appState
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.popover = NSPopover()
        super.init()

        setupStatusButton()
        setupPopover()
        syncMenuBarCollapse()
    }

    func syncMenuBarCollapse() {
        autoRehideTimer?.invalidate()
        autoRehideTimer = nil

        guard appState.enableMenuBarCollapse else {
            collapseHoverTracker?.removeFromSuperview()
            collapseHoverTracker = nil
            if let t = collapseToggleItem { NSStatusBar.system.removeStatusItem(t) }
            if let s = collapseSpacerItem { NSStatusBar.system.removeStatusItem(s) }
            collapseToggleItem = nil
            collapseSpacerItem = nil
            isMenuBarCollapsed = false
            return
        }

        if collapseToggleItem == nil {
            let toggle = NSStatusBar.system.statusItem(withLength: 24)
            toggle.button?.target = self
            toggle.button?.action = #selector(handleCollapseToggle)
            toggle.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
            collapseToggleItem = toggle
        }
        if collapseSpacerItem == nil {
            let spacer = NSStatusBar.system.statusItem(withLength: 14)
            spacer.button?.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
            spacer.button?.alphaValue = 0.55
            collapseSpacerItem = spacer
        }
        collapseSpacerItem?.button?.title = (appState.menuBarDividerStyle == "none") ? "" : appState.menuBarDividerStyle
        if appState.enableMenuBarHoverExpand, let btn = collapseToggleItem?.button {
            if collapseHoverTracker == nil {
                let tracker = CollapseHoverTrackerView(frame: btn.bounds)
                tracker.autoresizingMask = [.width, .height]
                tracker.onHoverEntered = { [weak self] in
                    guard let self, self.isMenuBarCollapsed else { return }
                    self.isMenuBarCollapsed = false
                    UserDefaults.standard.set(false, forKey: self.collapsedDefaultsKey)
                    self.applyCollapseState()
                    OmniHaptics.alignment()
                }
                btn.addSubview(tracker)
                collapseHoverTracker = tracker
            }
        } else {
            collapseHoverTracker?.removeFromSuperview()
            collapseHoverTracker = nil
        }
        applyCollapseState()
    }

    var isCollapsedForFocus: Bool { isMenuBarCollapsed }

    func setMenuBarCollapsed(_ collapsed: Bool) {
        guard appState.enableMenuBarCollapse else { return }
        isMenuBarCollapsed = collapsed
        UserDefaults.standard.set(collapsed, forKey: collapsedDefaultsKey)
        applyCollapseState()
    }

    func toggleMenuBarCollapse() {
        if !appState.enableMenuBarCollapse {
            appState.enableMenuBarCollapse = true
        }
        isMenuBarCollapsed.toggle()
        UserDefaults.standard.set(isMenuBarCollapsed, forKey: collapsedDefaultsKey)
        applyCollapseState()
    }

    @objc private func handleCollapseToggle() {
        if let event = NSApp.currentEvent,
           (event.type == .rightMouseUp || event.modifierFlags.contains(.control)),
           let button = collapseToggleItem?.button {
            showCollapseContextMenu(from: button)
            return
        }
        isMenuBarCollapsed.toggle()
        UserDefaults.standard.set(isMenuBarCollapsed, forKey: collapsedDefaultsKey)
        applyCollapseState()
    }

    private func showCollapseContextMenu(from button: NSStatusBarButton) {
        let menu = NSMenu()
        let toggleTitle = isMenuBarCollapsed ? OmniL10n.loc("展开菜单栏图标") : OmniL10n.loc("收纳菜单栏图标")
        let toggleItem = NSMenuItem(title: toggleTitle, action: #selector(toggleCollapseFromMenu), keyEquivalent: "")
        toggleItem.target = self
        menu.addItem(toggleItem)

        let scenes = appState.automationService.scenes
        if !scenes.isEmpty {
            menu.addItem(.separator())
            let header = NSMenuItem(title: OmniL10n.loc("工作场景"), action: nil, keyEquivalent: "")
            header.isEnabled = false
            menu.addItem(header)
            for scene in scenes {
                let item = NSMenuItem(title: scene.name, action: #selector(activateSceneFromMenu(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = scene.id
                if appState.automationService.activeSceneID == scene.id {
                    item.state = .on
                }
                menu.addItem(item)
            }
        }

        menu.addItem(.separator())
        let prefsItem = NSMenuItem(title: OmniL10n.loc("菜单栏设置…"), action: #selector(openMenuBarSettingsFromMenu), keyEquivalent: "")
        prefsItem.target = self
        menu.addItem(prefsItem)

        collapseToggleItem?.menu = menu
        button.performClick(nil)
        collapseToggleItem?.menu = nil
    }

    @objc private func toggleCollapseFromMenu() {
        isMenuBarCollapsed.toggle()
        UserDefaults.standard.set(isMenuBarCollapsed, forKey: collapsedDefaultsKey)
        applyCollapseState()
    }

    @objc private func activateSceneFromMenu(_ sender: NSMenuItem) {
        guard let sceneID = sender.representedObject as? UUID,
              let scene = appState.automationService.scenes.first(where: { $0.id == sceneID }) else {
            return
        }
        appState.activateWorkspaceScene(scene)
    }

    @objc private func openMenuBarSettingsFromMenu() {
        appState.openSettings(tab: 2)
    }

    private func applyCollapseState() {
        autoRehideTimer?.invalidate()
        autoRehideTimer = nil

        if isMenuBarCollapsed {
            collapseSpacerItem?.length = 10_000
            collapseSpacerItem?.button?.title = ""
            collapseToggleItem?.button?.image = NSImage(systemSymbolName: "chevron.left", accessibilityDescription: OmniL10n.loc("展开菜单栏图标"))
        } else {
            collapseSpacerItem?.length = 14
            collapseSpacerItem?.button?.title = appState.menuBarDividerStyle == "none" ? "" : appState.menuBarDividerStyle
            collapseToggleItem?.button?.image = NSImage(systemSymbolName: "chevron.right", accessibilityDescription: OmniL10n.loc("收纳菜单栏图标"))
            let delay = appState.menuBarAutoRehideSeconds
            if delay > 0 {
                autoRehideTimer = Timer.scheduledTimer(withTimeInterval: TimeInterval(delay), repeats: false) { [weak self] _ in
                    Task { @MainActor [weak self] in
                        guard let self, self.appState.enableMenuBarCollapse, !self.isMenuBarCollapsed else { return }
                        if let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main,
                           NSEvent.mouseLocation.y >= screen.visibleFrame.maxY - 6 {
                            self.applyCollapseState()
                            return
                        }
                        self.isMenuBarCollapsed = true
                        UserDefaults.standard.set(true, forKey: self.collapsedDefaultsKey)
                        self.applyCollapseState()
                    }
                }
            }
        }
    }

    private func setupStatusButton() {
        guard let button = statusItem.button else { return }

        let labelView = MenuBarStatusLabelView(appState: appState)
        let hosting = StatusBarHostingView(rootView: labelView)
        hosting.autoresizingMask = [.width, .height]
        hosting.onContentSizeChange = { [weak self] in
            self?.scheduleStatusItemLengthSync()
        }
        button.addSubview(hosting)
        hostingView = hosting

        scheduleStatusItemLengthSync()

        button.target = self
        button.action = #selector(handleStatusBarClick(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }

    func scheduleStatusItemLengthSync() {
        guard !isLengthSyncScheduled else { return }
        isLengthSyncScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.isLengthSyncScheduled = false
            self.syncStatusItemLength()
        }
    }

    func syncStatusItemLength() {
        guard let button = statusItem.button, let hosting = hostingView else { return }

        let fitting = hosting.fittingSize
        let targetWidth = max(28, ceil(fitting.width))
        if abs(statusItem.length - targetWidth) > 0.5 {
            statusItem.length = targetWidth
            button.window?.layoutIfNeeded()
        }
        let targetHeight = button.bounds.height > 0 ? button.bounds.height : 22
        let desiredFrame = NSRect(x: 0, y: 0, width: targetWidth, height: targetHeight)
        if hosting.frame != desiredFrame {
            hosting.frame = desiredFrame
        }
    }

    private func setupPopover() {
        popover.behavior = .transient
        popover.animates = true
        let hostingController = NSHostingController(
            rootView: MenuBarPopoverView(appState: appState)
        )
        hostingController.sizingOptions = [.preferredContentSize]
        popover.contentViewController = hostingController
    }

    @objc private func handleStatusBarClick(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else {
            togglePopover(sender)
            return
        }
        if event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            if popover.isShown {
                closePopover()
            }
            showContextMenu(relativeTo: sender)
        } else {
            togglePopover(sender)
        }
    }

    func togglePopover(_ sender: AnyObject? = nil) {
        if popover.isShown {
            closePopover()
        } else if let button = statusItem.button {
            popover.appearance = appState.appearanceMode.nsAppearance
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
            appState.refreshProcessTopLists()
            Task {
                if appState.isEnabled(.trafficMonitor) {
                    await appState.trafficService.refreshProcessesAndConnections()
                }
                await appState.refreshPorts()
            }
        }
    }

    func closePopover() {
        popover.performClose(nil)
    }

    func syncAppearance(_ mode: AppAppearanceMode) {
        popover.appearance = mode.nsAppearance
    }

    private func titled(_ base: String, shortcut action: HotkeyAction) -> String {
        if let label = appState.hotkeyManager.activeDisplayLabel(for: action) {
            return "\(base) (\(label))"
        }
        return base
    }

    private func showContextMenu(relativeTo button: NSStatusBarButton) {
        let lang = appState.appLanguage
        let menu = NSMenu()
        let workspaceItem = NSMenuItem(title: OmniL10n.tr("全部工具中心", "All Tools Hub", lang: lang), action: #selector(openWorkspaceAction), keyEquivalent: "")
        workspaceItem.target = self
        menu.addItem(workspaceItem)

        let paletteItem = NSMenuItem(
            title: titled(OmniL10n.tr("智能命令面板", "Command Palette", lang: lang), shortcut: .commandPalette),
            action: #selector(openPaletteAction),
            keyEquivalent: ""
        )
        paletteItem.target = self
        menu.addItem(paletteItem)

        if appState.isEnabled(.aiAssistant) {
            let aiLabel = appState.isAIReady
                ? titled(OmniL10n.tr("AI 智能助手", "AI Assistant", lang: lang), shortcut: .aiAssistant)
                : OmniL10n.loc("配置 AI 智能助手…")
            let aiItem = NSMenuItem(title: aiLabel, action: #selector(openAIAssistantAction), keyEquivalent: "")
            aiItem.target = self
            menu.addItem(aiItem)
        }

        if appState.screenRecorderService.isRecording {
            menu.addItem(.separator())
            let stopRecItem = NSMenuItem(
                title: OmniL10n.locf("停止录屏并导出 (%@)", lang: lang, "\(SystemMetricsFormatter.formatCountdown(appState.screenRecorderService.elapsedSeconds))"),
                action: #selector(stopRecordingAction),
                keyEquivalent: ""
            )
            stopRecItem.target = self
            menu.addItem(stopRecItem)
        }

        if appState.regionWatchTranslateService.isActive {
            menu.addItem(.separator())
            let stopWatchItem = NSMenuItem(
                title: OmniL10n.loc("停止区域持续翻译"),
                action: #selector(stopRegionWatchAction),
                keyEquivalent: ""
            )
            stopWatchItem.target = self
            menu.addItem(stopWatchItem)
        }

        menu.addItem(.separator())

        if appState.isEnabled(.screenshot) {
            let scrollItem = NSMenuItem(
                title: titled(OmniL10n.tr("滚动长截图", "Long Capture", lang: lang), shortcut: .scrollingCapture),
                action: #selector(openScrollingCaptureAction),
                keyEquivalent: ""
            )
            scrollItem.target = self
            menu.addItem(scrollItem)
        }

        if appState.isEnabled(.trafficMonitor) {
            let trafficItem = NSMenuItem(title: titled(OmniL10n.tr("流量监控", "Traffic Monitor", lang: lang), shortcut: .trafficMonitor), action: #selector(openTrafficAction), keyEquivalent: "")
            trafficItem.target = self
            menu.addItem(trafficItem)
        }

        if appState.isEnabled(.packetCapture) {
            let captureTitle = appState.packetCaptureService.isRunning
                ? OmniL10n.tr("简易抓包 (运行中)", "Packet Proxy (Running)", lang: lang)
                : titled(OmniL10n.tr("简易抓包", "Packet Proxy", lang: lang), shortcut: .packetCapture)
            let captureItem = NSMenuItem(title: captureTitle, action: #selector(openCaptureAction), keyEquivalent: "")
            captureItem.target = self
            menu.addItem(captureItem)
        }

        if appState.isEnabled(.tunnelManager) {
            let tunnelCount = appState.tunnelService.activeTunnelCount
            let tunnelTitle = tunnelCount > 0
                ? OmniL10n.locf("内网穿透 (已连接 %@ 条)", lang: lang, "\(tunnelCount)")
                : titled(OmniL10n.tr("内网穿透", "SSH Tunnels", lang: lang), shortcut: .tunnelManager)
            let tunnelItem = NSMenuItem(title: tunnelTitle, action: #selector(openTunnelAction), keyEquivalent: "")
            tunnelItem.target = self
            menu.addItem(tunnelItem)
        }

        if appState.isEnabled(.translator) {
            let translateItem = NSMenuItem(title: titled(OmniL10n.tr("划词翻译", "Quick Translate", lang: lang), shortcut: .translateSelection), action: #selector(openTranslateAction), keyEquivalent: "")
            translateItem.target = self
            menu.addItem(translateItem)

            let screenshotTranslateItem = NSMenuItem(title: titled(OmniL10n.tr("一步截图直译", "Snap Translate", lang: lang), shortcut: .screenshotTranslate), action: #selector(openScreenshotTranslateAction), keyEquivalent: "")
            screenshotTranslateItem.target = self
            menu.addItem(screenshotTranslateItem)

            let regionWatchTitle = appState.regionWatchTranslateService.isActive
                ? OmniL10n.loc("停止区域持续翻译")
                : titled(OmniL10n.loc("区域持续翻译"), shortcut: .regionWatchTranslate)
            let regionWatchItem = NSMenuItem(title: regionWatchTitle, action: #selector(toggleRegionWatchAction), keyEquivalent: "")
            regionWatchItem.target = self
            menu.addItem(regionWatchItem)
        }

        if appState.isEnabled(.rightClickHelper) {
            let finderMenuItem = NSMenuItem(title: titled(OmniL10n.tr("访达超级菜单", "Finder Action Menu", lang: lang), shortcut: .rightClickMenu), action: #selector(openFinderMenuAction), keyEquivalent: "")
            finderMenuItem.target = self
            menu.addItem(finderMenuItem)
        }

        let rulerMenuItem = NSMenuItem(title: titled(OmniL10n.tr("屏幕像素标尺", "Screen Ruler", lang: lang), shortcut: .screenRuler), action: #selector(openScreenRulerAction), keyEquivalent: "")
        rulerMenuItem.target = self
        menu.addItem(rulerMenuItem)

        if appState.isEnabled(.screenRecorder) {
            let recorderMenuItem = NSMenuItem(title: titled(OmniL10n.tr("区域录屏转 GIF/MP4", "Screen Recorder", lang: lang), shortcut: .screenRecorder), action: #selector(openRecorderAction), keyEquivalent: "")
            recorderMenuItem.target = self
            menu.addItem(recorderMenuItem)
        }

        if appState.isEnabled(.miniCalendar) {
            let calItem = NSMenuItem(title: titled(OmniL10n.tr("极简日历 & 会议", "Mini Calendar & Meet", lang: lang), shortcut: .miniCalendar), action: #selector(openMiniCalendarAction), keyEquivalent: "")
            calItem.target = self
            menu.addItem(calItem)
        }

        if appState.isEnabled(.privacyGuard) {
            let guardActive = appState.privacyGuardService.isMicActive || appState.privacyGuardService.isCameraActive
            let guardTitle = guardActive
                ? OmniL10n.tr("隐私卫士 (硬件调用中!)", "Privacy Guard (Mic/Cam Active!)", lang: lang)
                : OmniL10n.tr("摄像头/麦克风隐私卫士", "Mic & Cam Privacy Guard", lang: lang)
            let guardItem = NSMenuItem(title: guardTitle, action: #selector(openPrivacyGuardAction), keyEquivalent: "")
            guardItem.target = self
            menu.addItem(guardItem)
        }

        if appState.isEnabled(.inputPeripherals) {
            let inputItem = NSMenuItem(title: OmniL10n.tr("输入法 / 鼠标 / 缩写展开", "Input & Text Expander", lang: lang), action: #selector(openInputPeripheralsAction), keyEquivalent: "")
            inputItem.target = self
            menu.addItem(inputItem)
        }

        let switcherMenuItem = NSMenuItem(title: titled(OmniL10n.tr("窗口级切换器", "Window Switcher", lang: lang), shortcut: .windowSwitcher), action: #selector(openWindowSwitcherAction), keyEquivalent: "")
        switcherMenuItem.target = self
        menu.addItem(switcherMenuItem)

        let cheatsheetMenuItem = NSMenuItem(title: titled(OmniL10n.tr("当前 App 快捷键", "App Shortcuts", lang: lang), shortcut: .shortcutCheatsheet), action: #selector(openCheatsheetAction), keyEquivalent: "")
        cheatsheetMenuItem.target = self
        menu.addItem(cheatsheetMenuItem)

        menu.addItem(.separator())

        if appState.isEnabled(.focusTimer) {
            let focusTitle = appState.focusTimerService.isRunning
                ? OmniL10n.locf("番茄专注 (进行中 %@)", lang: lang, "\(appState.focusTimerService.menuBarLabel)")
                : titled(OmniL10n.tr("番茄专注", "Focus Timer", lang: lang), shortcut: .focusTimer)
            let focusItem = NSMenuItem(title: focusTitle, action: #selector(openFocusAction), keyEquivalent: "")
            focusItem.target = self
            menu.addItem(focusItem)
        }

        if appState.isEnabled(.scratchpad) {
            let scratchItem = NSMenuItem(title: titled(OmniL10n.tr("悬浮灵感便签", "Scratchpad Notes", lang: lang), shortcut: .scratchpad), action: #selector(openScratchpadAction), keyEquivalent: "")
            scratchItem.target = self
            menu.addItem(scratchItem)
        }

        if appState.isEnabled(.appUpdater) {
            let updaterItem = NSMenuItem(title: OmniL10n.tr("应用与 Brew 更新", "App & Brew Updater", lang: lang), action: #selector(openUpdaterAction), keyEquivalent: "")
            updaterItem.target = self
            menu.addItem(updaterItem)
        }

        menu.addItem(.separator())

        let onboardingItem = NSMenuItem(title: OmniL10n.tr("欢迎引导 / 角色切换…", "Welcome & Presets…", lang: lang), action: #selector(openOnboardingAction), keyEquivalent: "")
        onboardingItem.target = self
        menu.addItem(onboardingItem)

        let settingsItem = NSMenuItem(title: OmniL10n.tr("设置…", "Settings…", lang: lang), action: #selector(openSettingsAction), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: OmniL10n.tr("退出 OmniKit", "Quit OmniKit", lang: lang), action: #selector(quitAppAction), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
        button.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func openWorkspaceAction() {
        appState.openWorkspace(destination: .dashboard)
    }

    @objc private func openPaletteAction() {
        appState.onToggleCommandPalette?()
    }

    @objc private func openTrafficAction() {
        appState.openStandaloneTool(.trafficMonitor)
    }

    @objc private func openCaptureAction() {
        appState.openStandaloneTool(.packetCapture)
    }

    @objc private func openTunnelAction() {
        appState.openStandaloneTool(.tunnelManager)
    }

    @objc private func openTranslateAction() {
        appState.onTriggerTranslateSelection?()
    }

    @objc private func openScreenshotTranslateAction() {
        appState.triggerScreenshot(mode: .ocrTranslate)
    }

    @objc private func openFinderMenuAction() {
        appState.onTriggerRightClickMenu?()
    }

    @objc private func openScreenRulerAction() {
        appState.onToggleScreenRuler?()
    }

    @objc private func openRecorderAction() {
        appState.openStandaloneTool(.screenRecorder)
    }

    @objc private func openWindowSwitcherAction() {
        appState.onToggleWindowSwitcher?()
    }

    @objc private func openCheatsheetAction() {
        appState.onToggleShortcutCheatsheet?()
    }

    @objc private func openFocusAction() {
        appState.openStandaloneTool(.focusTimer)
    }

    @objc private func openScratchpadAction() {
        appState.openStandaloneTool(.scratchpad)
    }

    @objc private func openUpdaterAction() {
        appState.openStandaloneTool(.appUpdater)
    }

    @objc private func openSettingsAction() {
        appState.openSettings(tab: 0)
    }

    @objc private func stopRecordingAction() {
        appState.screenRecorderService.stopRecording()
    }

    @objc private func stopRegionWatchAction() {
        appState.regionWatchTranslateService.stop()
    }

    @objc private func toggleRegionWatchAction() {
        if appState.regionWatchTranslateService.isActive {
            appState.regionWatchTranslateService.stop()
        } else {
            appState.triggerRegionWatchTranslate()
        }
    }

    @objc private func openScrollingCaptureAction() {
        appState.triggerScrollingScreenshot()
    }

    @objc private func openMiniCalendarAction() {
        appState.openStandaloneTool(.miniCalendar)
    }

    @objc private func openAIAssistantAction() {
        appState.openAIAssistant(openSetup: !appState.isAIReady)
    }

    @objc private func openPrivacyGuardAction() {
        appState.openStandaloneTool(.privacyGuard)
    }

    @objc private func openInputPeripheralsAction() {
        appState.openStandaloneTool(.inputPeripherals)
    }

    @objc private func quitAppAction() {
        appState.confirmAndQuit()
    }

    @objc private func openOnboardingAction() {
        appState.onShowOnboarding?()
    }
}

struct MenuBarStatusLabelView: View {
    let appState: AppState

    var body: some View {
        HStack(spacing: 7) {
            ZStack(alignment: .topTrailing) {
                Image(systemName: appState.keepAwake.isActive ? "cup.and.saucer.fill" : "square.grid.2x2.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(appState.keepAwake.isActive ? Color.orange : Color.primary)

                if appState.isEnabled(.privacyGuard)
                    && (appState.privacyGuardService.isMicActive || appState.privacyGuardService.isCameraActive) {
                    Circle()
                        .fill(appState.privacyGuardService.isCameraActive ? Color.red : Color.orange)
                        .frame(width: 6, height: 6)
                        .offset(x: 2.5, y: -2)
                } else if appState.packetCaptureService.isRunning {
                    Circle()
                        .fill(Color.green)
                        .frame(width: 5.5, height: 5.5)
                        .offset(x: 2.5, y: -1.5)
                }
                if appState.tunnelService.activeTunnelCount > 0 {
                    Circle()
                        .fill(Color.cyan)
                        .frame(width: 5.5, height: 5.5)
                        .offset(x: 2.5, y: 2.5)
                }
            }
            .frame(width: 15, height: 15)

            if appState.screenRecorderService.isRecording {
                sensorColumn(
                    label: "REC",
                    value: SystemMetricsFormatter.formatCountdown(appState.screenRecorderService.elapsedSeconds),
                    width: 36,
                    valueColor: .red
                )
            }

            if appState.showNextMeetingInMenuBar,
               appState.isEnabled(.miniCalendar),
               let meetLabel = appState.meetingReminderService.menuBarShortLabel {
                Text(meetLabel)
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(.pink)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1.5)
                    .background(Capsule().fill(Color.pink.opacity(0.16)))
            }

            if appState.isEnabled(.systemMonitor) {
                if appState.showCPUInMenuBar {
                    sensorColumn(
                        label: "CPU",
                        value: SystemMetricsFormatter.formatPercent(appState.metrics.cpuTotal),
                        width: 32
                    )
                }
                if appState.showGPUInMenuBar {
                    sensorColumn(
                        label: "GPU",
                        value: String(format: "%.0f%%", appState.metrics.gpuUtilizationPercent),
                        width: 32
                    )
                }
                if appState.showMemoryInMenuBar {
                    sensorColumn(
                        label: "RAM",
                        value: SystemMetricsFormatter.formatPercent(appState.metrics.memoryPressureRatio),
                        width: 32
                    )
                }
                if appState.showNetInMenuBar {
                    rateColumn(
                        topPrefix: "↑",
                        topValue: SystemMetricsFormatter.formatCompactRate(appState.metrics.netUploadBps),
                        bottomPrefix: "↓",
                        bottomValue: SystemMetricsFormatter.formatCompactRate(appState.metrics.netDownloadBps),
                        width: 46
                    )
                }
                if appState.showDiskIOInMenuBar {
                    rateColumn(
                        topPrefix: "R",
                        topValue: SystemMetricsFormatter.formatCompactRate(appState.metrics.diskReadBps),
                        bottomPrefix: "W",
                        bottomValue: SystemMetricsFormatter.formatCompactRate(appState.metrics.diskWriteBps),
                        width: 48
                    )
                }
                if appState.showBatteryInMenuBar && appState.metrics.hasBattery {
                    sensorColumn(
                        label: appState.metrics.isCharging ? "⚡BAT" : "BAT",
                        value: String(format: "%.0f%%", appState.metrics.batteryPercent),
                        width: 34,
                        valueColor: appState.metrics.isCharging ? .green : .primary
                    )
                }
                if appState.showPowerInMenuBar,
                   let sysW = appState.metrics.systemPowerWatts ?? appState.metrics.batteryPowerWatts {
                    sensorColumn(
                        label: "PWR",
                        value: String(format: "%.1fW", sysW),
                        width: 42,
                        valueColor: sysW >= 35 ? .orange : .primary
                    )
                }
            }

            if appState.isEnabled(.focusTimer) && appState.focusTimerService.isRunning {
                sensorColumn(
                    label: appState.focusTimerService.preset.isBreak ? "REST" : "FOCUS",
                    value: appState.focusTimerService.menuBarLabel,
                    width: 40,
                    valueColor: appState.focusTimerService.preset.isBreak ? .green : .pink
                )
            }
        }
        .padding(.horizontal, 6)
        .frame(height: 22)
        .fixedSize()
    }

    private func sensorColumn(label: String, value: String, width: CGFloat = 32, valueColor: Color = .primary) -> some View {
        VStack(alignment: .center, spacing: -1) {
            Text(label)
                .font(.system(size: 7.5, weight: .bold))
                .tracking(0.3)
                .foregroundStyle(Color.primary.opacity(0.68))
            Text(value)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(valueColor)
                .monospacedDigit()
                .contentTransition(.numericText())
        }
        .frame(width: width, alignment: .center)
    }

    private func rateColumn(topPrefix: String, topValue: String, bottomPrefix: String, bottomValue: String, width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: -1) {
            HStack(spacing: 2) {
                Text(topPrefix)
                    .font(.system(size: 8.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Color.primary.opacity(0.65))
                    .frame(width: 9, alignment: .center)
                Text(topValue)
                    .font(.system(size: 8.5, weight: .medium))
                    .foregroundStyle(Color.primary.opacity(0.78))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .lineLimit(1)
            }
            HStack(spacing: 2) {
                Text(bottomPrefix)
                    .font(.system(size: 8.5, weight: .bold, design: .monospaced))
                    .foregroundStyle(Color.primary.opacity(0.85))
                    .frame(width: 9, alignment: .center)
                Text(bottomValue)
                    .font(.system(size: 8.5, weight: .semibold))
                    .foregroundStyle(Color.primary)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .lineLimit(1)
            }
        }
        .frame(minWidth: width, alignment: .leading)
    }
}

@MainActor
private final class CollapseHoverTrackerView: NSView {
    var onHoverEntered: (() -> Void)?
    private var trackingAreaRef: NSTrackingArea?

    override func hitTest(_ point: NSPoint) -> NSView? {
        // Let clicks pass straight through to NSStatusBarButton
        nil
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingAreaRef {
            removeTrackingArea(trackingAreaRef)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingAreaRef = area
    }

    override func mouseEntered(with event: NSEvent) {
        onHoverEntered?()
    }
}
