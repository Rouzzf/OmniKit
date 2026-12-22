import AppKit
import OmniKitCore
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    fileprivate static var lastBadgeFailureHintAt: Date = .distantPast
    private var appState: AppState!
    private var menuBarController: MenuBarController!
    private var workspaceWindow: NSWindow?
    private var hubKeyMonitor: Any?
    private var commandPaletteController: CommandPaletteController?
    private var clipboardPickerController: ClipboardPickerController?
    private var dropShelfController: DropShelfController?
    private var translationHUDController: TranslationHUDController?
    private var finderQuickMenuController: FinderQuickMenuController?
    private var screenRulerController: ScreenRulerController?
    private var windowSwitcherController: WindowSwitcherController?
    private var shortcutCheatsheetController: ShortcutCheatsheetController?
    private var keystrokeHUDController: KeystrokeHUDController?
    private var onboardingWindowController: OnboardingWindowController?
    private var omniNotchController: OmniNotchController?
    private var standaloneToolManager: StandaloneToolManager?
    private var reopenObserver: NSObjectProtocol?
    private var pendingDeepLinks: [URL] = []
    private var isLaunchReady = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        appState = AppState(smokeTestMode: false)

        if appState.showDockIcon {
            NSApp.setActivationPolicy(.regular)
        } else {
            NSApp.setActivationPolicy(.accessory)
        }

        setupMainMenu()

        menuBarController = MenuBarController(appState: appState)
        commandPaletteController = CommandPaletteController(appState: appState)
        clipboardPickerController = ClipboardPickerController(appState: appState)
        dropShelfController = DropShelfController(appState: appState)
        translationHUDController = TranslationHUDController(appState: appState)
        finderQuickMenuController = FinderQuickMenuController(appState: appState)
        screenRulerController = ScreenRulerController()
        windowSwitcherController = WindowSwitcherController(appState: appState)
        shortcutCheatsheetController = ShortcutCheatsheetController(appState: appState)
        keystrokeHUDController = KeystrokeHUDController()
        onboardingWindowController = OnboardingWindowController(appState: appState)
        omniNotchController = OmniNotchController(appState: appState)
        appState.screenRecorderService.keystrokeHUDController = keystrokeHUDController
        standaloneToolManager = StandaloneToolManager(appState: appState)

        appState.onOpenWorkspace = { [weak self] in
            self?.showWorkspaceWindow()
        }
        appState.onOpenStandaloneTool = { [weak self] tool, initialInput in
            self?.standaloneToolManager?.open(tool: tool, initialInput: initialInput)
        }
        appState.onClosePopover = { [weak self] in
            self?.menuBarController.closePopover()
        }
        appState.onToggleCommandPalette = { [weak self] in
            self?.menuBarController.closePopover()
            self?.commandPaletteController?.toggle()
        }
        appState.onOpenCommandPaletteWithQuery = { [weak self] query in
            self?.menuBarController.closePopover()
            self?.commandPaletteController?.show(initialQuery: query)
        }
        appState.onToggleClipboardPicker = { [weak self] in
            self?.menuBarController.closePopover()
            self?.clipboardPickerController?.toggle()
        }
        appState.onToggleDropShelf = { [weak self] in
            self?.menuBarController.closePopover()
            self?.dropShelfController?.toggle()
        }
        appState.onShowDropShelf = { [weak self] in
            self?.menuBarController.closePopover()
            self?.dropShelfController?.show()
        }
        appState.onTriggerTranslateSelection = { [weak self] in
            self?.menuBarController.closePopover()
            self?.translationHUDController?.translateCurrentSelection()
        }
        appState.onPresentTranslationText = { [weak self] text, sourceLabel in
            self?.menuBarController.closePopover()
            self?.translationHUDController?.presentHUD(for: text, sourceLabel: sourceLabel)
        }
        appState.onTriggerRightClickMenu = { [weak self] in
            self?.menuBarController.closePopover()
            self?.finderQuickMenuController?.showAtMouseLocation()
        }
        appState.onToggleScreenRuler = { [weak self] in
            self?.menuBarController.closePopover()
            self?.screenRulerController?.toggle()
        }
        appState.onToggleWindowSwitcher = { [weak self] in
            self?.menuBarController.closePopover()
            self?.windowSwitcherController?.toggle()
        }
        appState.onToggleShortcutCheatsheet = { [weak self] in
            self?.menuBarController.closePopover()
            self?.shortcutCheatsheetController?.toggle()
        }
        appState.onToggleKeystrokeHUD = { [weak self] in
            self?.keystrokeHUDController?.toggle()
        }
        appState.onToggleMenuBarCollapse = { [weak self] in
            self?.menuBarController.toggleMenuBarCollapse()
        }
        appState.onMenuBarCollapseChanged = { [weak self] in
            self?.menuBarController.syncMenuBarCollapse()
        }
        appState.onSetMenuBarCollapsed = { [weak self] collapsed in
            self?.menuBarController.setMenuBarCollapsed(collapsed)
        }
        appState.isMenuBarCollapsedProvider = { [weak self] in
            self?.menuBarController.isCollapsedForFocus ?? false
        }
        appState.onOmniNotchChanged = { [weak self] _ in
            self?.omniNotchController?.syncEnabled()
        }
        appState.onPowerSleepChanged = { [weak self] sleeping in
            self?.omniNotchController?.setPausedForSleep(sleeping)
        }
        appState.onShowOnboarding = { [weak self] in
            self?.menuBarController.closePopover()
            self?.onboardingWindowController?.show()
        }
        appState.translationService.onSelectionBadgeReady = { [weak self] point, text in
            self?.translationHUDController?.showSelectionBadge(at: point, text: text)
        }
        appState.translationService.onSelectionBadgeFailed = {
            // Throttle: at most one permission hint every 60 seconds.
            let now = Date()
            if now.timeIntervalSince(AppDelegate.lastBadgeFailureHintAt) > 60 {
                AppDelegate.lastBadgeFailureHintAt = now
                ToastHUDController.shared.show(
                    message: OmniL10n.loc("划词翻译需要「辅助功能」权限：请在 OmniKit 设置 → 系统权限中开启"),
                    symbol: "hand.raised.fill",
                    accent: .orange
                )
            }
        }
        appState.translationService.onHoverTextReady = { [weak self] point, text, sourceLabel in
            self?.translationHUDController?.presentHUD(for: text, at: point, sourceLabel: sourceLabel)
        }
        appState.onAppearanceChanged = { [weak self] mode in
            self?.workspaceWindow?.appearance = mode.nsAppearance
            self?.standaloneToolManager?.syncAppearance(mode)
            self?.menuBarController.syncAppearance(mode)
            self?.onboardingWindowController?.syncAppearance(mode)
            self?.omniNotchController?.syncAppearance(mode)
        }
        appState.onLanguageChanged = { [weak self] _ in
            self?.setupMainMenu()
            self?.standaloneToolManager?.syncLanguage()
            self?.workspaceWindow?.title = "OmniKit — \(OmniL10n.loc("全部工具中心"))"
        }

        reopenObserver = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.omnikit.app.reopen"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.showWorkspaceWindow()
            }
        }

        if !appState.hasCompletedOnboarding {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                self?.onboardingWindowController?.show()
            }
        }

        isLaunchReady = true
        if !pendingDeepLinks.isEmpty {
            let queued = pendingDeepLinks
            pendingDeepLinks.removeAll()
            for url in queued {
                appState.handleDeepLink(url)
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let state = appState {
            state.focusModeService.shutdown(appState: state)
        }
        appState?.automationService.stop()
        appState?.aiService.commitAPIKeyNow()
        appState?.scratchpadStore.flushImmediately()
        appState?.focusTimerService.pause()
        appState?.lanShareService.stop()
        appState?.screenRecorderService.shutdown()
        appState?.inputPeripheralsService.shutdown()
        appState?.privacyGuardService.shutdown()
        appState?.meetingReminderService.shutdown()
        appState?.shutdownPowerObservers()
        if let reopenObserver {
            DistributedNotificationCenter.default().removeObserver(reopenObserver)
            self.reopenObserver = nil
        }
        keystrokeHUDController?.shutdown()
        omniNotchController?.shutdown()
        appState?.tunnelService.stopAll(waitForTermination: true)
        appState?.packetCaptureService.stopForTermination()
        appState?.keepAwake.deactivate(showToast: false)
        appState?.hotkeyManager.unregisterAll()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showWorkspaceWindow()
        return true
    }

    func showWorkspaceWindow() {
        if let window = workspaceWindow {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let rootView = MainWorkspaceView(appState: appState) { [weak self] in
            self?.workspaceWindow?.orderOut(nil)
        }
        let hostingController = NSHostingController(rootView: rootView)
        let window = StandaloneToolWindow(
            contentRect: NSRect(x: 0, y: 0, width: 960, height: 650),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        let toolbar = NSToolbar(identifier: "OmniKit.Toolbar.Hub")
        toolbar.showsBaselineSeparator = false
        window.toolbar = toolbar
        window.toolbarStyle = .unified
        window.title = OmniL10n.loc("OmniKit 工具中心")
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.hidesOnDeactivate = false
        window.minSize = NSSize(width: 760, height: 520)
        window.setFrameAutosaveName("OmniKit.Hub.v1")
        if !window.setFrameUsingName("OmniKit.Hub.v1") {
            window.center()
        }
        window.contentViewController = hostingController
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        workspaceWindow = window

        installHubKeyMonitor()
    }

    func windowWillClose(_ notification: Notification) {
        if (notification.object as? NSWindow) === workspaceWindow {
            workspaceWindow = nil
            if let hubKeyMonitor {
                NSEvent.removeMonitor(hubKeyMonitor)
                self.hubKeyMonitor = nil
            }
        }
    }

    private func installHubKeyMonitor() {
        if let hubKeyMonitor {
            NSEvent.removeMonitor(hubKeyMonitor)
        }
        hubKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let win = self.workspaceWindow, win.isVisible, event.window === win else {
                return event
            }
            if event.keyCode == 53 && win.attachedSheet == nil {
                if let textView = win.firstResponder as? NSTextView, textView.hasMarkedText() {
                    return event
                }
                if win.firstResponder is NSTextView || win.firstResponder is NSText {
                    win.makeFirstResponder(nil)
                    return nil
                }
                win.orderOut(nil)
                return nil
            }
            return event
        }
    }

    private func setupMainMenu() {
        let mainMenu = NSMenu()

        // App Menu
        let appMenuItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: OmniL10n.loc("关于 OmniKit"), action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        let settingsItem = NSMenuItem(title: OmniL10n.loc("设置…"), action: #selector(openSettingsMenu), keyEquivalent: ",")
        settingsItem.target = self
        appMenu.addItem(settingsItem)
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: OmniL10n.loc("隐藏 OmniKit"), action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: OmniL10n.loc("退出 OmniKit"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu
        mainMenu.addItem(appMenuItem)

        // Edit Menu (enables Cmd+C/V/X/A/Z in all NSTextView/TextField controls)
        let editMenuItem = NSMenuItem()
        let editMenu = NSMenu(title: OmniL10n.loc("编辑"))
        editMenu.addItem(withTitle: OmniL10n.loc("撤销"), action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: OmniL10n.loc("重做"), action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: OmniL10n.loc("剪切"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: OmniL10n.loc("拷贝"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: OmniL10n.loc("粘贴"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: OmniL10n.loc("全选"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editMenuItem.submenu = editMenu
        mainMenu.addItem(editMenuItem)

        // Window Menu
        let windowMenuItem = NSMenuItem()
        let windowMenu = NSMenu(title: OmniL10n.loc("窗口"))
        windowMenu.addItem(withTitle: OmniL10n.loc("关闭"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowMenu.addItem(withTitle: OmniL10n.loc("最小化"), action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        windowMenuItem.submenu = windowMenu
        mainMenu.addItem(windowMenuItem)

        NSApp.mainMenu = mainMenu
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard isLaunchReady, let appState else {
            pendingDeepLinks.append(contentsOf: urls)
            return
        }
        for url in urls {
            appState.handleDeepLink(url)
        }
    }

    @objc private func openSettingsMenu() {
        appState.openSettings(tab: 0)
    }
}
