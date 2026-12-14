import AppKit
import OmniKitCore
import SwiftUI

enum StandaloneToolID: Hashable, Sendable {
    case devJSON
    case devEncoder
    case devJWT
    case devTimestamp
    case devGenerator
    case devHash
    case devRegex
    case devDiff
    case devCron
    case devNumberBase
    case devFormatConvert
    case devQRCode
    case devColorLab
    case devTextInspector
    case devSubnet
    case devChmod
    case devSQL
    case devMockData
    case devJSONPath
    case devCertInspector

    case systemMonitor
    case trafficMonitor
    case packetCapture
    case portManager
    case hostsManager
    case clipboard
    case windowManager
    case colorPicker
    case keepAwake
    case imageOptimizer
    case snippets
    case appUninstaller
    case systemCleaner
    case tunnelManager
    case translator
    case rightClickHelper
    case screenshotHub
    case focusTimer
    case scratchpad
    case appUpdater
    case apiClient
    case pdfTools
    case batchRename
    case archivePeek
    case lanShare
    case localServices
    case screenRecorder
    case inputPeripherals
    case usbInspector
    case diskLens
    case privacyGuard
    case miniCalendar
    case aiAssistant
    case settings(Int)

    var title: String {
        switch self {
        case .devJSON: return OmniL10n.loc("JSON 格式化")
        case .devEncoder: return OmniL10n.loc("编码转换 (Base64 / URL / HTML / Unicode)")
        case .devJWT: return OmniL10n.loc("JWT 解码器")
        case .devTimestamp: return OmniL10n.loc("时间戳转换")
        case .devGenerator: return OmniL10n.loc("UUID / NanoID / 强密码")
        case .devHash: return OmniL10n.loc("Hash 摘要与 HMAC / 文件校验")
        case .devRegex: return OmniL10n.loc("正则表达式测试与替换")
        case .devDiff: return OmniL10n.loc("文本 Diff 对比")
        case .devCron: return OmniL10n.loc("Cron 表达式解析")
        case .devNumberBase: return OmniL10n.loc("进制转换 (2/8/10/16)")
        case .devFormatConvert: return OmniL10n.loc("格式转换 (JSON ↔ YAML ↔ Properties)")
        case .devQRCode: return OmniL10n.loc("二维码生成与离线识别")
        case .devColorLab: return OmniL10n.loc("调色板与色阶生成")
        case .devTextInspector: return OmniL10n.loc("文本统计与命名转换")
        case .devSubnet: return OmniL10n.loc("CIDR 子网计算器")
        case .devChmod: return OmniL10n.loc("Unix 权限计算器")
        case .devSQL: return OmniL10n.loc("SQL 格式化与压缩")
        case .devMockData: return OmniL10n.loc("测试假数据生成")
        case .devJSONPath: return OmniL10n.loc("JSONPath 查询提取")
        case .devCertInspector: return OmniL10n.loc("SSL / PEM 证书解析")
        case .systemMonitor: return OmniL10n.loc("系统监控")
        case .trafficMonitor: return OmniL10n.loc("流量监控与公网诊断")
        case .packetCapture: return OmniL10n.loc("简易抓包")
        case .portManager: return OmniL10n.loc("端口进程管理")
        case .hostsManager: return OmniL10n.loc("Hosts 配置切换")
        case .clipboard: return OmniL10n.loc("剪贴板历史")
        case .windowManager: return OmniL10n.loc("窗口分屏管理")
        case .colorPicker: return OmniL10n.loc("屏幕取色器")
        case .keepAwake: return OmniL10n.loc("防休眠咖啡")
        case .imageOptimizer: return OmniL10n.loc("图片压缩与转换")
        case .snippets: return OmniL10n.loc("常用代码片段")
        case .appUninstaller: return OmniL10n.loc("软件彻底卸载")
        case .systemCleaner: return OmniL10n.loc("系统缓存清理")
        case .tunnelManager: return OmniL10n.loc("内网穿透与 SSH 隧道")
        case .translator: return OmniL10n.loc("划词与截图翻译")
        case .rightClickHelper: return OmniL10n.loc("访达右键助手")
        case .screenshotHub: return OmniL10n.loc("截图贴图 & OCR")
        case .focusTimer: return OmniL10n.loc("番茄专注 & 计时器")
        case .scratchpad: return OmniL10n.loc("悬浮灵感便签")
        case .appUpdater: return OmniL10n.loc("应用与 Brew 更新")
        case .apiClient: return OmniL10n.loc("API 请求调试器")
        case .pdfTools: return OmniL10n.loc("PDF 工具箱")
        case .batchRename: return OmniL10n.loc("文件批量重命名")
        case .archivePeek: return OmniL10n.loc("压缩包速览")
        case .lanShare: return OmniL10n.loc("局域网扫码快传")
        case .localServices: return OmniL10n.loc("本地服务管理 (Brew / Docker)")
        case .screenRecorder: return OmniL10n.loc("区域录屏 (GIF / MP4)")
        case .inputPeripherals: return OmniL10n.loc("输入法 / 滚轮 / 缩写展开")
        case .usbInspector: return OmniL10n.loc("USB / 雷电线缆速率检测")
        case .diskLens: return OmniL10n.loc("磁盘空间透视分析")
        case .privacyGuard: return OmniL10n.loc("摄像头 / 麦克风隐私卫士")
        case .miniCalendar: return OmniL10n.loc("极简日历 & 会议提醒")
        case .aiAssistant: return OmniL10n.loc("AI 智能助手")
        case .settings: return OmniL10n.loc("OmniKit 设置")
        }
    }

    var autosaveKey: String {
        switch self {
        case .devJSON: return "devJSON"
        case .devEncoder: return "devEncoder"
        case .devJWT: return "devJWT"
        case .devTimestamp: return "devTimestamp"
        case .devGenerator: return "devGenerator"
        case .devHash: return "devHash"
        case .devRegex: return "devRegex"
        case .devDiff: return "devDiff"
        case .devCron: return "devCron"
        case .devNumberBase: return "devNumberBase"
        case .devFormatConvert: return "devFormatConvert"
        case .devQRCode: return "devQRCode"
        case .devColorLab: return "devColorLab"
        case .devTextInspector: return "devTextInspector"
        case .devSubnet: return "devSubnet"
        case .devChmod: return "devChmod"
        case .devSQL: return "devSQL"
        case .devMockData: return "devMockData"
        case .devJSONPath: return "devJSONPath"
        case .devCertInspector: return "devCertInspector"
        case .systemMonitor: return "systemMonitor"
        case .trafficMonitor: return "trafficMonitor"
        case .packetCapture: return "packetCapture"
        case .portManager: return "portManager"
        case .hostsManager: return "hostsManager"
        case .clipboard: return "clipboard"
        case .windowManager: return "windowManager"
        case .colorPicker: return "colorPicker"
        case .keepAwake: return "keepAwake"
        case .imageOptimizer: return "imageOptimizer"
        case .snippets: return "snippets"
        case .appUninstaller: return "appUninstaller"
        case .systemCleaner: return "systemCleaner"
        case .tunnelManager: return "tunnelManager"
        case .translator: return "translator"
        case .rightClickHelper: return "rightClickHelper"
        case .screenshotHub: return "screenshotHub"
        case .focusTimer: return "focusTimer"
        case .scratchpad: return "scratchpad"
        case .appUpdater: return "appUpdater"
        case .apiClient: return "apiClient"
        case .pdfTools: return "pdfTools"
        case .batchRename: return "batchRename"
        case .archivePeek: return "archivePeek"
        case .lanShare: return "lanShare"
        case .localServices: return "localServices"
        case .screenRecorder: return "screenRecorder"
        case .inputPeripherals: return "inputPeripherals"
        case .usbInspector: return "usbInspector"
        case .diskLens: return "diskLens"
        case .privacyGuard: return "privacyGuard"
        case .miniCalendar: return "miniCalendar"
        case .aiAssistant: return "aiAssistant"
        case .settings: return "settings"
        }
    }

    var sfSymbol: String {
        switch self {
        case .devJSON: return "curlybraces"
        case .devEncoder: return "arrow.left.arrow.right.square"
        case .devJWT: return "key.viewfinder"
        case .devTimestamp: return "clock.arrow.2.circlepath"
        case .devGenerator: return "die.face.5"
        case .devHash: return "number.square"
        case .devRegex: return "asterisk.circle"
        case .devDiff: return "square.split.2x1"
        case .devCron: return "clock.badge.checkmark"
        case .devNumberBase: return "number"
        case .devFormatConvert: return "doc.text.magnifyingglass"
        case .devQRCode: return "qrcode"
        case .devColorLab: return "swatchpalette"
        case .devTextInspector: return "textformat.abc"
        case .devSubnet: return "network.badge.shield.half.filled"
        case .devChmod: return "lock.doc"
        case .devSQL: return "cylinder.split.1x2"
        case .devMockData: return "person.text.rectangle"
        case .devJSONPath: return "curlybraces.square"
        case .devCertInspector: return "lock.shield"
        case .systemMonitor: return "gauge.with.dots.needle.67percent"
        case .trafficMonitor: return "waveform.path.ecg.rectangle"
        case .packetCapture: return "dot.radiowaves.left.and.right"
        case .portManager: return "network"
        case .hostsManager: return "doc.text.fill"
        case .clipboard: return "clipboard"
        case .windowManager: return "macwindow.on.rectangle"
        case .colorPicker: return "eyedropper.halffull"
        case .keepAwake: return "cup.and.saucer.fill"
        case .imageOptimizer: return "photo.stack.fill"
        case .snippets: return "text.badge.star"
        case .appUninstaller: return "trash.square.fill"
        case .systemCleaner: return "paintbrush.pointed.fill"
        case .tunnelManager: return "point.3.filled.connected.trianglepath.dotted"
        case .translator: return "character.book.closed.fill"
        case .rightClickHelper: return "cursorarrow.click.2"
        case .screenshotHub: return "camera.viewfinder"
        case .focusTimer: return "timer"
        case .scratchpad: return "note.text"
        case .appUpdater: return "arrow.down.app.fill"
        case .apiClient: return "paperplane.circle.fill"
        case .pdfTools: return "doc.richtext.fill"
        case .batchRename: return "pencil.and.list.clipboard"
        case .archivePeek: return "doc.zipper"
        case .lanShare: return "qrcode.viewfinder"
        case .localServices: return "server.rack"
        case .screenRecorder: return "record.circle.fill"
        case .inputPeripherals: return "keyboard.badge.ellipsis"
        case .usbInspector: return "cable.connector"
        case .diskLens: return "chart.pie.fill"
        case .privacyGuard: return "eye.trianglebadge.exclamationmark"
        case .miniCalendar: return "calendar"
        case .aiAssistant: return "sparkles"
        case .settings: return "gearshape.fill"
        }
    }

    var accentColor: Color {
        switch self {
        case .devJSON, .devFormatConvert, .devTextInspector, .devJSONPath:
            return Color(hex: "#00C7BE")
        case .devJWT, .devHash, .devGenerator, .devChmod, .devCertInspector:
            return Color(hex: "#6366F1")
        case .devTimestamp, .devCron, .devNumberBase:
            return Color(hex: "#F59E0B")
        case .devSubnet, .devSQL, .devRegex, .devDiff:
            return Color(hex: "#06B6D4")
        case .devEncoder, .devQRCode, .devColorLab:
            return Color(hex: "#EC4899")
        case .devMockData:
            return Color(hex: "#10B981")
        case .systemMonitor: return Color(hex: "#0A84FF")
        case .trafficMonitor: return Color(hex: "#34C759")
        case .packetCapture: return Color(hex: "#FF6B35")
        case .portManager: return Color(hex: "#64D2FF")
        case .hostsManager: return Color(hex: "#BF5AF2")
        case .clipboard: return Color(hex: "#30D158")
        case .windowManager: return Color(hex: "#5E5CE6")
        case .colorPicker: return Color(hex: "#AF52DE")
        case .keepAwake: return Color(hex: "#FF9F0A")
        case .imageOptimizer: return Color(hex: "#32ADE6")
        case .snippets: return Color(hex: "#FFD60A")
        case .appUninstaller: return Color(hex: "#FF453A")
        case .systemCleaner: return Color(hex: "#30D158")
        case .tunnelManager: return Color(hex: "#06B6D4")
        case .translator: return Color(hex: "#6366F1")
        case .rightClickHelper: return Color(hex: "#F59E0B")
        case .screenshotHub: return Color(hex: "#FF375F")
        case .focusTimer: return Color(hex: "#F43F5E")
        case .scratchpad: return Color(hex: "#F59E0B")
        case .appUpdater: return Color(hex: "#10B981")
        case .apiClient: return Color(hex: "#3B82F6")
        case .pdfTools: return Color(hex: "#EF4444")
        case .batchRename: return Color(hex: "#8B5CF6")
        case .archivePeek: return Color(hex: "#6366F1")
        case .lanShare: return Color(hex: "#06B6D4")
        case .localServices: return Color(hex: "#10B981")
        case .screenRecorder: return Color(hex: "#EF4444")
        case .inputPeripherals: return Color(hex: "#6366F1")
        case .usbInspector: return Color(hex: "#06B6D4")
        case .diskLens: return Color(hex: "#F59E0B")
        case .privacyGuard: return Color(hex: "#EC4899")
        case .miniCalendar: return Color(hex: "#F43F5E")
        case .aiAssistant: return Color(hex: "#A855F7")
        case .settings: return .gray
        }
    }

    var isCompactLookupTool: Bool {
        switch self {
        case .devTimestamp, .devNumberBase, .devCron, .devHash, .devGenerator, .devSubnet, .devChmod,
             .keepAwake, .windowManager, .screenshotHub:
            return true
        default:
            return false
        }
    }

    var preservesStateOnReopen: Bool {
        true
    }

    @MainActor
    func shouldAutoCloseOnBlur(appState: AppState) -> Bool {
        isCompactLookupTool && appState.autoCloseQuickPanelsOnBlur
    }

    var defaultSize: NSSize {
        switch self {
        case .devTimestamp, .devHash, .devCron, .devNumberBase, .devSubnet, .devChmod:
            return NSSize(width: 700, height: 540)
        case .keepAwake, .windowManager, .screenshotHub, .devQRCode:
            return NSSize(width: 720, height: 520)
        case .focusTimer:
            return NSSize(width: 740, height: 560)
        case .scratchpad:
            return NSSize(width: 760, height: 560)
        case .devJSON, .devEncoder, .devJWT, .devRegex, .devDiff, .devGenerator, .devFormatConvert, .devColorLab, .devTextInspector, .devSQL, .devMockData, .devJSONPath, .devCertInspector:
            return NSSize(width: 900, height: 620)
        case .packetCapture, .trafficMonitor, .systemMonitor, .appUninstaller, .tunnelManager, .apiClient:
            return NSSize(width: 1020, height: 680)
        case .aiAssistant:
            return NSSize(width: 980, height: 660)
        case .translator:
            return NSSize(width: 940, height: 620)
        case .systemCleaner, .hostsManager, .portManager, .clipboard, .snippets, .imageOptimizer, .colorPicker, .rightClickHelper, .appUpdater, .pdfTools, .batchRename, .archivePeek, .lanShare, .localServices, .screenRecorder, .inputPeripherals, .usbInspector, .diskLens, .privacyGuard, .miniCalendar, .settings:
            return NSSize(width: 880, height: 600)
        }
    }

    static func from(moduleID: ModuleID) -> StandaloneToolID? {
        switch moduleID {
        case .systemMonitor: return .systemMonitor
        case .trafficMonitor: return .trafficMonitor
        case .systemCleaner: return .systemCleaner
        case .keepAwake: return .keepAwake
        case .screenshot: return .screenshotHub
        case .colorPicker: return .colorPicker
        case .clipboard: return .clipboard
        case .windowManager: return .windowManager
        case .packetCapture: return .packetCapture
        case .portManager: return .portManager
        case .hostsManager: return .hostsManager
        case .devTools: return .devJSON
        case .dropShelf: return nil
        case .imageOptimizer: return .imageOptimizer
        case .snippets: return .snippets
        case .appUninstaller: return .appUninstaller
        case .tunnelManager: return .tunnelManager
        case .translator: return .translator
        case .rightClickHelper: return .rightClickHelper
        case .focusTimer: return .focusTimer
        case .scratchpad: return .scratchpad
        case .appUpdater: return .appUpdater
        case .apiClient: return .apiClient
        case .pdfTools: return .pdfTools
        case .batchRename: return .batchRename
        case .lanShare: return .lanShare
        case .localServices: return .localServices
        case .screenRecorder: return .screenRecorder
        case .inputPeripherals: return .inputPeripherals
        case .usbInspector: return .usbInspector
        case .diskLens: return .diskLens
        case .privacyGuard: return .privacyGuard
        case .miniCalendar: return .miniCalendar
        case .aiAssistant: return .aiAssistant
        }
    }
}

final class StandaloneToolWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

@MainActor
final class StandaloneToolManager {
    private let appState: AppState
    private var activeControllers: [StandaloneToolID: StandaloneToolPanelController] = [:]

    init(appState: AppState) {
        self.appState = appState
    }

    func open(tool: StandaloneToolID, initialInput: String? = nil) {
        if let settingsTab = settingsTabIfSettings(tool) {
            appState.selectedSettingsTab = settingsTab
        }

        let storageKey = normalizedStorageKey(for: tool)
        if let initialInput {
            appState.deliverToolInput(initialInput, to: storageKey)
        } else {
            appState.clearToolInput(for: storageKey)
        }

        if let existing = activeControllers[storageKey] {
            if tool.preservesStateOnReopen || initialInput == nil {
                existing.bringToFront()
                return
            }
            existing.closeImmediately()
            activeControllers.removeValue(forKey: storageKey)
        }

        let controller = StandaloneToolPanelController(
            tool: tool,
            initialInput: initialInput,
            appState: appState,
            initiallyPinned: appState.defaultPanelsPinned,
            onClosed: { [weak self] _ in
                self?.activeControllers.removeValue(forKey: storageKey)
            }
        )
        activeControllers[storageKey] = controller
        controller.show()
    }

    func syncAppearance(_ mode: AppAppearanceMode) {
        let appearance = mode.nsAppearance
        for controller in activeControllers.values {
            controller.updateAppearance(appearance)
        }
    }

    func syncLanguage() {
        for controller in activeControllers.values {
            controller.updateTitleForLanguage()
        }
    }

    private func normalizedStorageKey(for tool: StandaloneToolID) -> StandaloneToolID {
        if case .settings = tool { return .settings(0) }
        return tool
    }

    private func settingsTabIfSettings(_ tool: StandaloneToolID) -> Int? {
        if case .settings(let tab) = tool { return tab }
        return nil
    }
}

@Observable
@MainActor
final class StandaloneChromeState {
    var isPinned: Bool
    init(isPinned: Bool = false) {
        self.isPinned = isPinned
    }
}

@MainActor
private final class StandaloneToolPanelController: NSObject, NSWindowDelegate {
    private let tool: StandaloneToolID
    private let initialInput: String?
    private let appState: AppState
    private let onClosed: (StandaloneToolID) -> Void

    private let chromeState: StandaloneChromeState
    private var window: StandaloneToolWindow?
    private var keyMonitor: Any?
    private var didNotifyClose = false

    init(
        tool: StandaloneToolID,
        initialInput: String?,
        appState: AppState,
        initiallyPinned: Bool,
        onClosed: @escaping (StandaloneToolID) -> Void
    ) {
        self.tool = tool
        self.initialInput = initialInput
        self.appState = appState
        self.chromeState = StandaloneChromeState(isPinned: initiallyPinned)
        self.onClosed = onClosed
        super.init()
    }

    func show() {
        let size = tool.defaultSize
        let w = StandaloneToolWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        let toolbar = NSToolbar(identifier: "OmniKit.Toolbar.\(tool.autosaveKey)")
        toolbar.showsBaselineSeparator = false
        w.toolbar = toolbar
        w.toolbarStyle = .unified
        w.title = tool.title
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        w.isMovableByWindowBackground = true
        w.hidesOnDeactivate = false
        w.minSize = NSSize(width: 560, height: 420)
        w.isReleasedWhenClosed = false
        w.appearance = appState.appearanceMode.nsAppearance
        w.delegate = self
        applyWindowLevelAndCollectionBehavior(to: w)

        let capturedTool = tool
        let capturedInitialInput = initialInput
        let capturedAppState = appState
        let contentView = StandaloneToolChromeView(
            tool: capturedTool,
            chromeState: chromeState,
            appState: capturedAppState,
            onTogglePin: { [weak self] in self?.togglePin() }
        ) {
            StandaloneToolBodyFactory.makeBody(tool: capturedTool, initialInput: capturedInitialInput, appState: capturedAppState)
        }

        w.contentViewController = NSHostingController(rootView: contentView)

        let autosaveName = "OmniKit.Panel.v2.\(tool.autosaveKey)"
        let restored = w.setFrameUsingName(autosaveName)
        let isVisibleOnAnyScreen = restored && NSScreen.screens.contains { $0.visibleFrame.intersects(w.frame) }
        if !isVisibleOnAnyScreen {
            if let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main {
                let vf = screen.visibleFrame
                let x = vf.midX - size.width / 2
                let y = vf.midY - size.height / 2
                w.setFrame(NSRect(x: x, y: y, width: size.width, height: size.height), display: true)
            } else {
                w.center()
            }
        }
        w.setFrameAutosaveName(autosaveName)

        window = w
        installKeyMonitor()
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
    }

    func updateAppearance(_ appearance: NSAppearance?) {
        window?.appearance = appearance
    }

    func updateTitleForLanguage() {
        window?.title = tool.title
    }

    private func applyWindowLevelAndCollectionBehavior(to targetWindow: NSWindow) {
        if chromeState.isPinned {
            targetWindow.level = .floating
            targetWindow.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        } else {
            targetWindow.level = .normal
            targetWindow.collectionBehavior = [.fullScreenAuxiliary]
        }
    }

    func bringToFront() {
        guard let window else { return }
        window.appearance = appState.appearanceMode.nsAppearance
        if window.isMiniaturized {
            window.deminiaturize(nil)
        }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func togglePin() {
        chromeState.isPinned.toggle()
        if let window {
            applyWindowLevelAndCollectionBehavior(to: window)
        }
        ToastHUDController.shared.show(
            message: chromeState.isPinned ? OmniL10n.loc("已置顶浮窗（切换应用不消失，始终位于最前）") : OmniL10n.loc("已取消置顶"),
            symbol: chromeState.isPinned ? "pin.fill" : "pin.slash",
            accent: chromeState.isPinned ? .orange : .secondary
        )
    }

    func closeImmediately() {
        removeKeyMonitor()
        window?.delegate = nil
        window?.orderOut(nil)
        window?.close()
        window?.contentViewController = nil
        window = nil
        if !didNotifyClose {
            didNotifyClose = true
            onClosed(tool)
        }
    }

    func windowDidResignKey(_ notification: Notification) {
        guard !chromeState.isPinned else { return }
        guard tool.shouldAutoCloseOnBlur(appState: appState) else { return }
        guard NSApp.modalWindow == nil, window?.attachedSheet == nil else { return }
        Task { @MainActor [weak self] in
            guard let self, !self.chromeState.isPinned else { return }
            guard NSApp.modalWindow == nil, self.window?.attachedSheet == nil else { return }
            if self.window?.isKeyWindow == false {
                self.closeImmediately()
            }
        }
    }

    func windowWillClose(_ notification: Notification) {
        removeKeyMonitor()
        window?.delegate = nil
        window?.contentViewController = nil
        window = nil
        if !didNotifyClose {
            didNotifyClose = true
            onClosed(tool)
        }
    }

    private func installKeyMonitor() {
        removeKeyMonitor()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let window = self.window, event.window === window else { return event }
            if window.attachedSheet != nil { return event }
            if self.appState.isRecordingHotkey { return event }

            if let textInput = window.firstResponder as? NSTextInputClient, textInput.hasMarkedText() {
                return event
            }

            if event.keyCode == 53 {
                if self.tool == .aiAssistant && self.appState.aiService.isRunning {
                    self.appState.aiService.cancelCurrentRun()
                    return nil
                }
                if let tv = window.firstResponder as? NSTextView,
                   (tv.delegate is NSSearchField) || (tv.superview?.className.contains("Find") == true) || (tv.superview?.superview?.className.contains("Find") == true) {
                    return event
                }
                if let responder = window.firstResponder,
                   responder !== window,
                   responder is NSTextView || responder is NSText || responder is NSControl {
                    window.makeFirstResponder(nil)
                    return nil
                }
                if !self.chromeState.isPinned {
                    self.closeImmediately()
                    return nil
                }
            }
            if event.modifierFlags.contains(.command),
               event.charactersIgnoringModifiers?.lowercased() == "w" {
                self.closeImmediately()
                return nil
            }
            return event
        }
    }

    private func removeKeyMonitor() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
    }
}

enum StandaloneToolBodyFactory {
    @ViewBuilder @MainActor
    static func makeBody(tool: StandaloneToolID, initialInput: String?, appState: AppState) -> some View {
        switch tool {
        case .devJSON:
            JSONToolPane(initialInput: initialInput, appState: appState).padding(16)
        case .devEncoder:
            EncoderToolPane(initialInput: initialInput, appState: appState).padding(16)
        case .devJWT:
            JWTToolPane(initialInput: initialInput, appState: appState).padding(16)
        case .devTimestamp:
            ScrollView { TimestampToolPane(initialInput: initialInput, appState: appState).padding(16) }
        case .devGenerator:
            ScrollView { GeneratorToolPane().padding(16) }
        case .devHash:
            ScrollView { HashToolPane(initialInput: initialInput, appState: appState).padding(16) }
        case .devRegex:
            RegexToolPane(initialInput: initialInput, appState: appState).padding(16)
        case .devDiff:
            DiffToolPane(initialInput: initialInput, appState: appState).padding(16)
        case .devCron:
            ScrollView { CronToolPane(initialInput: initialInput, appState: appState).padding(16) }
        case .devNumberBase:
            ScrollView { NumberBaseToolPane(initialInput: initialInput, appState: appState).padding(16) }
        case .devFormatConvert:
            FormatConvertToolPane(initialInput: initialInput, appState: appState).padding(16)
        case .devQRCode:
            ScrollView { QRCodeToolPane(initialInput: initialInput, appState: appState).padding(16) }
        case .devColorLab:
            ScrollView { ColorLabToolPane(initialInput: initialInput, appState: appState).padding(16) }
        case .devTextInspector:
            TextInspectorToolPane(initialInput: initialInput, appState: appState).padding(16)
        case .devSubnet:
            ScrollView { SubnetToolPane(initialInput: initialInput, appState: appState).padding(16) }
        case .devChmod:
            ScrollView { ChmodToolPane().padding(16) }
        case .devSQL:
            SQLToolPane(initialInput: initialInput, appState: appState).padding(16)
        case .devMockData:
            MockDataToolPane().padding(16)
        case .devJSONPath:
            JSONPathToolPane(initialInput: initialInput, appState: appState).padding(16)
        case .devCertInspector:
            CertInspectorToolPane(initialInput: initialInput, appState: appState).padding(16)
        case .systemMonitor:
            SystemMonitorView(appState: appState)
        case .trafficMonitor:
            TrafficMonitorView(appState: appState)
        case .packetCapture:
            PacketCaptureView(appState: appState)
        case .portManager:
            PortManagerView(appState: appState)
        case .hostsManager:
            HostsManagerView(appState: appState)
        case .clipboard:
            ClipboardHistoryView(appState: appState)
        case .windowManager:
            WindowManagerView(appState: appState)
        case .colorPicker:
            ColorPickerView(appState: appState)
        case .keepAwake:
            KeepAwakeView(appState: appState)
        case .imageOptimizer:
            ImageOptimizerView(appState: appState)
        case .snippets:
            SnippetsView(appState: appState)
        case .appUninstaller:
            AppUninstallerView(appState: appState)
        case .systemCleaner:
            SystemCleanerView(appState: appState)
        case .tunnelManager:
            TunnelManagerView(appState: appState)
        case .translator:
            TranslatorView(appState: appState, initialInput: initialInput)
        case .rightClickHelper:
            RightClickHelperView(appState: appState)
        case .screenshotHub:
            ScreenshotHubView(appState: appState)
        case .focusTimer:
            FocusTimerView(appState: appState)
        case .scratchpad:
            ScratchpadView(appState: appState)
        case .appUpdater:
            AppUpdaterView(appState: appState)
        case .apiClient:
            APIClientView(appState: appState, initialInput: initialInput)
        case .pdfTools:
            PDFToolsView(appState: appState)
        case .batchRename:
            BatchRenameView(appState: appState)
        case .archivePeek:
            DropShelfWorkspaceView(appState: appState, initialTab: 1)
        case .lanShare:
            LANShareView(appState: appState)
        case .localServices:
            LocalServicesView(appState: appState)
        case .screenRecorder:
            ScreenRecorderView(appState: appState)
        case .inputPeripherals:
            InputPeripheralsView(appState: appState)
        case .usbInspector:
            USBInspectorView(appState: appState)
        case .diskLens:
            DiskLensView(appState: appState)
        case .privacyGuard:
            PrivacyGuardView(appState: appState)
        case .miniCalendar:
            MiniCalendarView(appState: appState)
        case .aiAssistant:
            AIAssistantView(appState: appState, initialInput: initialInput)
        case .settings:
            SettingsView(appState: appState)
        }
    }
}

struct StandaloneToolChromeView<BodyContent: View>: View {
    @Environment(\.colorScheme) private var colorScheme
    let tool: StandaloneToolID
    @Bindable var chromeState: StandaloneChromeState
    let appState: AppState
    let onTogglePin: () -> Void
    @ViewBuilder let bodyContent: () -> BodyContent

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Spacer().frame(width: 76)

                ZStack {
                    RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                        .fill(tool.accentColor.opacity(0.16))
                        .frame(width: 24, height: 24)
                    Image(systemName: tool.sfSymbol)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(tool.accentColor)
                }

                Text(tool.title)
                    .font(.system(size: 13.5, weight: .semibold))

                Spacer()

                if chromeState.isPinned {
                    OmniBadge(text: appState.t("已置顶", "Pinned"), color: .orange, showDot: true)
                } else {
                    Text(tool.shouldAutoCloseOnBlur(appState: appState)
                         ? appState.t("Esc / 失焦关闭", "Esc / Blur Close")
                         : appState.t("Esc / ⌘W 关闭", "Esc / ⌘W Close"))
                        .font(OmniFont.caption)
                        .foregroundStyle(.tertiary)
                }

                Button(action: onTogglePin) {
                    HStack(spacing: 4.5) {
                        Image(systemName: chromeState.isPinned ? "pin.fill" : "pin")
                            .font(.system(size: 11, weight: .semibold))
                        Text(chromeState.isPinned ? appState.t("取消置顶", "Unpin") : appState.t("置顶", "Pin"))
                            .font(.system(size: 11.5, weight: .medium))
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 26)
                    .background(
                        Capsule()
                            .fill(chromeState.isPinned ? Color.orange.opacity(0.20) : OmniPalette.subtleSurface(colorScheme))
                    )
                    .overlay(
                        Capsule()
                            .strokeBorder(chromeState.isPinned ? Color.orange.opacity(0.45) : OmniPalette.borderColor(colorScheme), lineWidth: 0.75)
                    )
                    .foregroundStyle(chromeState.isPinned ? .orange : .secondary)
                }
                .buttonStyle(.plain)
                .help(appState.t("将此窗口置顶显示，切换应用时不消失", "Keep this window floating on top of other apps"))
            }
            .padding(.horizontal, 14)
            .frame(height: 52)
            .background(.ultraThinMaterial)

            Divider().opacity(0.55)

            bodyContent()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(OmniPalette.windowBackground(colorScheme))
        }
        .ignoresSafeArea(.container, edges: .top)
        .preferredColorScheme(appState.appearanceMode.colorScheme)
        .environment(\.omniLanguage, appState.appLanguage)
        .environment(\.omniAskAI, appState.askAIEnvironmentHandler())
        .environment(\.omniOpenTool, { tool, payload in
            appState.openStandaloneTool(tool, initialInput: payload)
        })
    }
}
