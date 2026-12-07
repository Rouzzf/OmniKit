import AppKit
import ApplicationServices
import Foundation
import OmniKitCore

private final class WindowObserverBag {
    var observer: NSObjectProtocol?

    deinit {
        if let observer {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
    }
}

@MainActor
final class WindowManagerService {
    private(set) var lastExternalApplication: NSRunningApplication?
    private let observerBag = WindowObserverBag()
    private var axWarmupEnabled: Bool = false
    private var previousFramesByKey: [String: (frame: CGRect, pid: pid_t)] = [:]
    private var lastSnappedKey: String?

    init() {
        observerBag.observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else {
                return
            }
            Task { @MainActor [weak self] in
                guard let self else { return }
                if app.bundleIdentifier != Bundle.main.bundleIdentifier {
                    self.lastExternalApplication = app
                    if self.axWarmupEnabled && AXIsProcessTrusted() {
                        let pid = app.processIdentifier
                        DispatchQueue.global(qos: .utility).async {
                            let appEl = AXUIElementCreateApplication(pid)
                            AXUIElementSetAttributeValue(appEl, "AXManualAccessibility" as CFString, kCFBooleanTrue)
                        }
                    }
                }
            }
        }
    }

    func setAXWarmupEnabled(_ enabled: Bool) {
        axWarmupEnabled = enabled
    }

    func snapFrontmostWindow(_ action: WindowSnapAction, gap: CGFloat = 0, permissionManager: PermissionManager) {
        guard AXIsProcessTrusted() else {
            ToastHUDController.shared.show(
                message: OmniL10n.loc("需要辅助功能权限才能控制窗口"),
                symbol: "hand.raised.fill",
                accent: .orange
            )
            permissionManager.request(.accessibility)
            return
        }

        let screens = NSScreen.screens
        if (action == .nextDisplay || action == .previousDisplay) && screens.count <= 1 {
            ToastHUDController.shared.show(message: OmniL10n.loc("当前仅连接单个显示器"), symbol: "display", accent: .secondary)
            return
        }

        guard let targetApp = resolveTargetApplication() else {
            ToastHUDController.shared.show(message: OmniL10n.loc("未找到可调整的活动窗口"), symbol: "macwindow", accent: .secondary)
            return
        }

        let appElement = AXUIElementCreateApplication(targetApp.processIdentifier)
        var focusedValue: CFTypeRef?
        var err = AXUIElementCopyAttributeValue(appElement, kAXFocusedWindowAttribute as CFString, &focusedValue)
        if err != .success || focusedValue == nil {
            err = AXUIElementCopyAttributeValue(appElement, kAXMainWindowAttribute as CFString, &focusedValue)
        }
        guard err == .success, let windowCF = focusedValue else {
            ToastHUDController.shared.show(message: OmniL10n.loc("当前应用没有可调整的聚焦窗口"), symbol: "macwindow", accent: .secondary)
            return
        }
        let windowElement = windowCF as! AXUIElement

        if isWindowFullScreen(windowElement) {
            ToastHUDController.shared.show(message: OmniL10n.loc("全屏窗口不支持分屏，请先退出全屏"), symbol: "macwindow", accent: .orange)
            return
        }

        guard let primaryScreen = screens.first else { return }
        let primaryHeight = primaryScreen.frame.height

        let currentScreen: NSScreen
        let currentWindowSize: CGSize?
        let currentAXFrame = readWindowFrame(windowElement)
        if let currentAXFrame, currentAXFrame.size != .zero {
            let currentAppKitFrame = WindowSnapGeometry.fromAXCoordinates(
                axRect: currentAXFrame,
                primaryScreenHeight: primaryHeight
            )
            currentScreen = screenForWindow(appKitRect: currentAppKitFrame, screens: screens) ?? NSScreen.main ?? primaryScreen
            currentWindowSize = currentAppKitFrame.size
        } else {
            currentScreen = NSScreen.main ?? primaryScreen
            currentWindowSize = nil
        }

        if let currentAXFrame, currentAXFrame.size != .zero {
            recordUndoFrame(currentAXFrame, for: windowElement, pid: targetApp.processIdentifier)
        }

        let targetScreen: NSScreen
        switch action {
        case .nextDisplay where screens.count > 1:
            let idx = screens.firstIndex(of: currentScreen) ?? 0
            targetScreen = screens[(idx + 1) % screens.count]
        case .previousDisplay where screens.count > 1:
            let idx = screens.firstIndex(of: currentScreen) ?? 0
            targetScreen = screens[(idx - 1 + screens.count) % screens.count]
        default:
            targetScreen = currentScreen
        }

        let targetAppKitRect = WindowSnapGeometry.targetRect(
            for: action,
            in: targetScreen.visibleFrame,
            currentWindowSize: currentWindowSize,
            gap: gap
        )
        let targetAXRect = WindowSnapGeometry.toAXCoordinates(
            appKitRect: targetAppKitRect,
            primaryScreenHeight: primaryHeight
        )

        let applied = applyFrame(targetAXRect, to: windowElement, appElement: appElement)
        if applied {
            ToastHUDController.shared.show(message: action.title, symbol: action.sfSymbol, accent: .indigo)
        } else {
            ToastHUDController.shared.show(message: OmniL10n.loc("该窗口不支持或拒绝调整尺寸"), symbol: "exclamationmark.triangle", accent: .orange)
        }
    }

    func undoLastSnap(permissionManager: PermissionManager) {
        guard AXIsProcessTrusted() else {
            permissionManager.request(.accessibility)
            return
        }

        if let targetApp = resolveTargetApplication() {
            let appElement = AXUIElementCreateApplication(targetApp.processIdentifier)
            var focusedValue: CFTypeRef?
            var err = AXUIElementCopyAttributeValue(appElement, kAXFocusedWindowAttribute as CFString, &focusedValue)
            if err != .success || focusedValue == nil {
                err = AXUIElementCopyAttributeValue(appElement, kAXMainWindowAttribute as CFString, &focusedValue)
            }
            if err == .success, let windowCF = focusedValue {
                let win = windowCF as! AXUIElement
                let key = windowSnapshotKey(window: win, pid: targetApp.processIdentifier)
                if let saved = previousFramesByKey.removeValue(forKey: key),
                   applyFrame(saved.frame, to: win, appElement: appElement) {
                    if lastSnappedKey == key { lastSnappedKey = nil }
                    ToastHUDController.shared.show(message: OmniL10n.loc("已撤销窗口分屏"), symbol: "arrow.uturn.backward", accent: .indigo)
                    return
                }
            }
        }

        if let lastKey = lastSnappedKey,
           let saved = previousFramesByKey.removeValue(forKey: lastKey) {
            lastSnappedKey = nil
            let appElem = AXUIElementCreateApplication(saved.pid)
            var winRef: CFTypeRef?
            var err = AXUIElementCopyAttributeValue(appElem, kAXFocusedWindowAttribute as CFString, &winRef)
            if err != .success || winRef == nil {
                err = AXUIElementCopyAttributeValue(appElem, kAXMainWindowAttribute as CFString, &winRef)
            }
            if err == .success, let winCF = winRef,
               applyFrame(saved.frame, to: winCF as! AXUIElement, appElement: appElem) {
                ToastHUDController.shared.show(message: OmniL10n.loc("已撤销窗口分屏"), symbol: "arrow.uturn.backward", accent: .indigo)
                return
            }
        }

        ToastHUDController.shared.show(message: OmniL10n.loc("暂无可撤销的窗口布局"), symbol: "macwindow", accent: .secondary)
    }

    private func windowSnapshotKey(window: AXUIElement, pid: pid_t) -> String {
        var titleObj: CFTypeRef?
        if AXUIElementCopyAttributeValue(window, kAXTitleAttribute as CFString, &titleObj) == .success,
           let title = titleObj as? String, !title.isEmpty {
            return "\(pid):\(title)"
        }
        return "\(pid):\(CFHash(window))"
    }

    private func recordUndoFrame(_ axFrame: CGRect, for window: AXUIElement, pid: pid_t) {
        let key = windowSnapshotKey(window: window, pid: pid)
        if previousFramesByKey.count >= 20 {
            previousFramesByKey.removeAll()
        }
        previousFramesByKey[key] = (axFrame, pid)
        lastSnappedKey = key
    }

    private func isWindowFullScreen(_ window: AXUIElement) -> Bool {
        var fsRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(window, "AXFullScreen" as CFString, &fsRef) == .success,
           let flag = fsRef as? Bool {
            return flag
        }
        return false
    }

    private func resolveTargetApplication() -> NSRunningApplication? {
        if let front = NSWorkspace.shared.frontmostApplication,
           !front.isTerminated,
           front.bundleIdentifier != Bundle.main.bundleIdentifier {
            return front
        }
        if let last = lastExternalApplication, !last.isTerminated {
            return last
        }
        return nil
    }

    private func screenForWindow(appKitRect: CGRect, screens: [NSScreen]) -> NSScreen? {
        let center = CGPoint(x: appKitRect.midX, y: appKitRect.midY)
        if let match = screens.first(where: { $0.frame.contains(center) }) {
            return match
        }
        return screens.max { a, b in
            a.frame.intersection(appKitRect).area < b.frame.intersection(appKitRect).area
        }
    }

    private func readWindowFrame(_ window: AXUIElement) -> CGRect? {
        var posRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(window, kAXPositionAttribute as CFString, &posRef) == .success,
              AXUIElementCopyAttributeValue(window, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let posVal = posRef,
              let sizeVal = sizeRef else {
            return nil
        }

        var origin = CGPoint.zero
        var size = CGSize.zero
        AXValueGetValue(posVal as! AXValue, .cgPoint, &origin)
        AXValueGetValue(sizeVal as! AXValue, .cgSize, &size)
        return CGRect(origin: origin, size: size)
    }

    private func applyFrame(_ rect: CGRect, to window: AXUIElement, appElement: AXUIElement) -> Bool {
        var enhancedRef: CFTypeRef?
        var disabledEnhanced = false
        if AXUIElementCopyAttributeValue(appElement, "AXEnhancedUserInterface" as CFString, &enhancedRef) == .success,
           (enhancedRef as? Bool) == true {
            AXUIElementSetAttributeValue(appElement, "AXEnhancedUserInterface" as CFString, kCFBooleanFalse)
            disabledEnhanced = true
        }
        defer {
            if disabledEnhanced {
                AXUIElementSetAttributeValue(appElement, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
            }
        }

        var size = rect.size
        var origin = rect.origin
        var posErr: AXError = .failure
        var sizeErr: AXError = .failure
        if let sizeVal = AXValueCreate(.cgSize, &size) {
            sizeErr = AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, sizeVal)
        }
        if let posVal = AXValueCreate(.cgPoint, &origin) {
            posErr = AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, posVal)
        }
        if let sizeVal = AXValueCreate(.cgSize, &size) {
            let finalSizeErr = AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, sizeVal)
            if finalSizeErr == .success { sizeErr = .success }
        }
        return posErr == .success || sizeErr == .success
    }

    // MARK: - Drag-to-edge snapping

    /// User-level opt-in for drag-to-edge snapping (disabled by default so it won't conflict with macOS Sequoia tiling).
    static var dragSnapUserEnabled: Bool {
        get { UserDefaults.standard.object(forKey: "omnikit.windowManager.dragSnap") as? Bool ?? false }
        set { UserDefaults.standard.set(newValue, forKey: "omnikit.windowManager.dragSnap") }
    }

    private var dragSnapMonitors: [Any] = []
    private var dragSnapPermissionManager: PermissionManager?
    private var dragCandidateWindow: AXUIElement?
    private var dragCandidateApp: AXUIElement?
    private var dragCandidatePID: pid_t = 0
    private var dragStartFrame: CGRect?
    private var dragCurrentZone: WindowSnapAction?
    private var dragPreviewWindow: NSWindow?

    func setDragSnapEnabled(_ enabled: Bool, permissionManager: PermissionManager) {
        dragSnapPermissionManager = permissionManager
        if enabled {
            guard dragSnapMonitors.isEmpty else { return }
            let down = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { [weak self] _ in
                Task { @MainActor [weak self] in self?.dragSnapMouseDown() }
            }
            let dragged = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDragged) { [weak self] _ in
                Task { @MainActor [weak self] in self?.dragSnapMouseDragged() }
            }
            let up = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { [weak self] _ in
                Task { @MainActor [weak self] in self?.dragSnapMouseUp() }
            }
            dragSnapMonitors = [down, dragged, up].compactMap { $0 }
        } else {
            for monitor in dragSnapMonitors { NSEvent.removeMonitor(monitor) }
            dragSnapMonitors.removeAll()
            hideDragPreview()
            dragCandidateWindow = nil
            dragCandidateApp = nil
            dragCurrentZone = nil
        }
    }

    private func dragSnapMouseDown() {
        dragCandidateWindow = nil
        dragCandidateApp = nil
        dragCandidatePID = 0
        dragCurrentZone = nil
        guard AXIsProcessTrusted(), let primary = NSScreen.screens.first else { return }

        let mouse = NSEvent.mouseLocation
        let axPoint = CGPoint(x: mouse.x, y: primary.frame.height - mouse.y)

        // Hit-test directly under cursor first so unfocused background windows can also be dragged & snapped.
        var resolvedWindow: AXUIElement?
        var resolvedPID: pid_t = 0
        let systemWide = AXUIElementCreateSystemWide()
        var hitRef: AXUIElement?
        if AXUIElementCopyElementAtPosition(systemWide, Float(mouse.x), Float(axPoint.y), &hitRef) == .success,
           let hit = hitRef {
            var hitPID: pid_t = 0
            if AXUIElementGetPid(hit, &hitPID) == .success,
               hitPID > 0,
               hitPID != ProcessInfo.processInfo.processIdentifier {
                var winRef: CFTypeRef?
                if AXUIElementCopyAttributeValue(hit, kAXWindowAttribute as CFString, &winRef) == .success,
                   let winCF = winRef {
                    resolvedWindow = (winCF as! AXUIElement)
                    resolvedPID = hitPID
                } else {
                    var roleRef: CFTypeRef?
                    if AXUIElementCopyAttributeValue(hit, kAXRoleAttribute as CFString, &roleRef) == .success,
                       (roleRef as? String) == kAXWindowRole {
                        resolvedWindow = hit
                        resolvedPID = hitPID
                    }
                }
            }
        }

        if resolvedWindow == nil,
           let front = NSWorkspace.shared.frontmostApplication,
           front.bundleIdentifier != Bundle.main.bundleIdentifier {
            let appEl = AXUIElementCreateApplication(front.processIdentifier)
            var focusedValue: CFTypeRef?
            if AXUIElementCopyAttributeValue(appEl, kAXFocusedWindowAttribute as CFString, &focusedValue) == .success,
               let windowCF = focusedValue {
                resolvedWindow = (windowCF as! AXUIElement)
                resolvedPID = front.processIdentifier
            }
        }

        guard let windowElement = resolvedWindow, resolvedPID > 0 else { return }
        guard !isWindowFullScreen(windowElement),
              let frame = readWindowFrame(windowElement) else { return }

        // Hit-test the top 52pt titlebar/unified toolbar zone in AX coordinates.
        let titlebar = CGRect(x: frame.minX, y: frame.minY, width: frame.width, height: 52)
        guard titlebar.contains(axPoint) else { return }
        dragCandidateWindow = windowElement
        dragCandidateApp = AXUIElementCreateApplication(resolvedPID)
        dragCandidatePID = resolvedPID
        dragStartFrame = frame
    }

    private func dragZone(forMouse mouse: NSPoint) -> (action: WindowSnapAction, screen: NSScreen)? {
        let screens = NSScreen.screens
        guard let screen = screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main else { return nil }
        let vf = screen.visibleFrame
        let sf = screen.frame

        let hasLeftNeighbor = screens.contains {
            $0 !== screen
                && abs($0.frame.maxX - sf.minX) <= 4
                && min($0.frame.maxY, sf.maxY) > max($0.frame.minY, sf.minY) + 8
        }
        let hasRightNeighbor = screens.contains {
            $0 !== screen
                && abs($0.frame.minX - sf.maxX) <= 4
                && min($0.frame.maxY, sf.maxY) > max($0.frame.minY, sf.minY) + 8
        }
        let hasTopNeighbor = screens.contains {
            $0 !== screen
                && abs($0.frame.minY - sf.maxY) <= 4
                && min($0.frame.maxX, sf.maxX) > max($0.frame.minX, sf.minX) + 8
        }

        let edge: CGFloat = 10
        let corner: CGFloat = 34
        let atLeft = !hasLeftNeighbor && mouse.x <= vf.minX + edge
        let atRight = !hasRightNeighbor && mouse.x >= vf.maxX - edge
        let atTop = !hasTopNeighbor && mouse.y >= vf.maxY - edge
        let atBottom = mouse.y <= vf.minY + edge
        let nearLeftCorner = !hasLeftNeighbor && mouse.x <= vf.minX + corner
        let nearRightCorner = !hasRightNeighbor && mouse.x >= vf.maxX - corner
        let nearTop = mouse.y >= vf.maxY - corner
        let nearBottom = mouse.y <= vf.minY + corner

        if (atTop && nearLeftCorner) || (atLeft && nearTop) { return (.topLeft, screen) }
        if (atTop && nearRightCorner) || (atRight && nearTop) { return (.topRight, screen) }
        if (atBottom && nearLeftCorner) || (atLeft && nearBottom) { return (.bottomLeft, screen) }
        if (atBottom && nearRightCorner) || (atRight && nearBottom) { return (.bottomRight, screen) }
        if atTop { return (.maximize, screen) }
        if atLeft { return (.leftHalf, screen) }
        if atRight { return (.rightHalf, screen) }
        return nil
    }

    private func dragSnapMouseDragged() {
        guard let windowElement = dragCandidateWindow else { return }
        if let start = dragStartFrame, let now = readWindowFrame(windowElement),
           abs(now.minX - start.minX) < 2, abs(now.minY - start.minY) < 2,
           abs(now.width - start.width) < 2, abs(now.height - start.height) < 2 {
            dragCurrentZone = nil
            hideDragPreview()
            return
        }
        let mouse = NSEvent.mouseLocation
        guard let (action, screen) = dragZone(forMouse: mouse) else {
            dragCurrentZone = nil
            hideDragPreview()
            return
        }
        dragCurrentZone = action
        let target = WindowSnapGeometry.targetRect(for: action, in: screen.visibleFrame, currentWindowSize: nil, gap: 0)
        showDragPreview(rect: target)
    }

    private func dragSnapMouseUp() {
        defer {
            dragCandidateWindow = nil
            dragCandidateApp = nil
            dragCandidatePID = 0
            dragCurrentZone = nil
            dragStartFrame = nil
            hideDragPreview()
        }
        guard let action = dragCurrentZone,
              let windowElement = dragCandidateWindow,
              let appElement = dragCandidateApp,
              let primary = NSScreen.screens.first else { return }
        // Only snap when the window itself actually moved during the drag.
        // Drags that leave the frame untouched (e.g. pulling a browser tab out
        // of the tab strip, reordering tabs) must not resize the window.
        if let start = dragStartFrame, let now = readWindowFrame(windowElement),
           abs(now.minX - start.minX) < 2, abs(now.minY - start.minY) < 2,
           abs(now.width - start.width) < 2, abs(now.height - start.height) < 2 {
            return
        }
        let mouse = NSEvent.mouseLocation
        guard let (_, screen) = dragZone(forMouse: mouse) else { return }
        if let startFrame = dragStartFrame, dragCandidatePID > 0 {
            recordUndoFrame(startFrame, for: windowElement, pid: dragCandidatePID)
        }
        let targetAppKit = WindowSnapGeometry.targetRect(for: action, in: screen.visibleFrame, currentWindowSize: nil, gap: 0)
        let targetAX = WindowSnapGeometry.toAXCoordinates(appKitRect: targetAppKit, primaryScreenHeight: primary.frame.height)
        // The drop may land a few ms before the app finishes its own drag; apply slightly after.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            _ = self?.applyFrame(targetAX, to: windowElement, appElement: appElement)
        }
    }

    private func showDragPreview(rect: CGRect) {
        let window: NSWindow
        if let existing = dragPreviewWindow {
            window = existing
        } else {
            let created = NSWindow(contentRect: rect, styleMask: .borderless, backing: .buffered, defer: false)
            created.isOpaque = false
            created.backgroundColor = .clear
            created.level = .statusBar
            created.ignoresMouseEvents = true
            created.hasShadow = false
            created.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            let view = NSView(frame: NSRect(origin: .zero, size: rect.size))
            view.wantsLayer = true
            view.layer?.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(0.22).cgColor
            view.layer?.borderColor = NSColor.controlAccentColor.cgColor
            view.layer?.borderWidth = 2
            view.layer?.cornerRadius = 10
            created.contentView = view
            dragPreviewWindow = created
            window = created
        }
        window.setFrame(rect, display: true)
        if let view = window.contentView {
            view.frame = NSRect(origin: .zero, size: rect.size)
        }
        window.orderFrontRegardless()
    }

    private func hideDragPreview() {
        dragPreviewWindow?.orderOut(nil)
    }

    func captureCurrentWorkspaceEntries() -> [WindowLayoutEntry] {
        let screens = NSScreen.screens
        guard let fallbackScreen = NSScreen.main ?? screens.first else { return [] }
        let primaryHeight = screens.first?.frame.height ?? fallbackScreen.frame.height
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let list = WindowSwitcherEngine.enumerateWindows(excludingPID: ownPID)

        var seenBundles: Set<String> = []
        var entries: [WindowLayoutEntry] = []

        for item in list where item.isOnScreen {
            guard let running = NSRunningApplication(processIdentifier: item.pid),
                  let bundleID = running.bundleIdentifier,
                  !seenBundles.contains(bundleID) else { continue }

            let appElem = AXUIElementCreateApplication(item.pid)
            var focusedRef: CFTypeRef?
            var err = AXUIElementCopyAttributeValue(appElem, kAXFocusedWindowAttribute as CFString, &focusedRef)
            if err != .success || focusedRef == nil {
                err = AXUIElementCopyAttributeValue(appElem, kAXMainWindowAttribute as CFString, &focusedRef)
            }
            guard err == .success, let winCF = focusedRef,
                  let axFrame = readWindowFrame(winCF as! AXUIElement),
                  axFrame.width >= 100, axFrame.height >= 80 else {
                continue
            }

            let appKitRect = WindowSnapGeometry.fromAXCoordinates(axRect: axFrame, primaryScreenHeight: primaryHeight)
            let targetScreen = screenForWindow(appKitRect: appKitRect, screens: screens) ?? fallbackScreen
            let vf = targetScreen.visibleFrame
            let displayID = (targetScreen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
            let relX = max(0, min(1, Double((appKitRect.minX - vf.minX) / max(1, vf.width))))
            let relY = max(0, min(1, Double((appKitRect.minY - vf.minY) / max(1, vf.height))))
            let relW = max(0.1, min(1, Double(appKitRect.width / max(1, vf.width))))
            let relH = max(0.1, min(1, Double(appKitRect.height / max(1, vf.height))))

            seenBundles.insert(bundleID)
            entries.append(WindowLayoutEntry(
                bundleID: bundleID,
                appName: item.appName,
                relX: relX,
                relY: relY,
                relWidth: relW,
                relHeight: relH,
                displayID: displayID
            ))
        }
        return entries
    }

    @discardableResult
    func applyWorkspace(_ preset: WindowWorkspacePreset, permissionManager: PermissionManager) -> Int {
        guard AXIsProcessTrusted() else {
            ToastHUDController.shared.show(message: OmniL10n.loc("需要辅助功能权限才能恢复窗口布局"), symbol: "hand.raised.fill", accent: .orange)
            permissionManager.request(.accessibility)
            return 0
        }
        let screens = NSScreen.screens
        guard let fallbackScreen = NSScreen.main ?? screens.first else { return 0 }
        let primaryHeight = screens.first?.frame.height ?? fallbackScreen.frame.height
        var restored = 0

        for entry in preset.entries {
            let matches = NSRunningApplication.runningApplications(withBundleIdentifier: entry.bundleID)
            guard let app = matches.first else { continue }
            app.activate(options: [])
            let appElem = AXUIElementCreateApplication(app.processIdentifier)
            var winRef: CFTypeRef?
            var err = AXUIElementCopyAttributeValue(appElem, kAXFocusedWindowAttribute as CFString, &winRef)
            if err != .success || winRef == nil {
                err = AXUIElementCopyAttributeValue(appElem, kAXMainWindowAttribute as CFString, &winRef)
            }
            guard err == .success, let winCF = winRef else { continue }

            let targetScreen: NSScreen = {
                if let targetID = entry.displayID,
                   let matched = screens.first(where: {
                       ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == targetID
                   }) {
                    return matched
                }
                return fallbackScreen
            }()
            let vf = targetScreen.visibleFrame

            let targetAppKitRect = CGRect(
                x: vf.minX + CGFloat(entry.relX) * vf.width,
                y: vf.minY + CGFloat(entry.relY) * vf.height,
                width: CGFloat(entry.relWidth) * vf.width,
                height: CGFloat(entry.relHeight) * vf.height
            )
            let axRect = WindowSnapGeometry.toAXCoordinates(appKitRect: targetAppKitRect, primaryScreenHeight: primaryHeight)
            if applyFrame(axRect, to: winCF as! AXUIElement, appElement: appElem) {
                restored += 1
            }
        }
        return restored
    }
}

private extension CGRect {
    var area: CGFloat {
        isNull ? 0 : width * height
    }
}
