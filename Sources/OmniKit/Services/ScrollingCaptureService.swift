import AppKit
import CoreGraphics
import Foundation
import OmniKitCore
@preconcurrency import ScreenCaptureKit

/// Scrolling (long) screenshot: supports both auto-scroll and manual trackpad/wheel follow,
/// using sticky-safe row-profile stitching (`ScrollStitchEngine`).
@MainActor
final class ScrollingCaptureService: NSObject {
    var onFinish: ((CGImage, Bool) -> Void)?

    private var selectPanel: NSPanel?
    private var controlPanel: NSPanel?
    private var statusLabel: NSTextField?
    private var modeButton: NSButton?
    private var loopTask: Task<Void, Never>?
    private var escMonitor: Any?
    private var globalEscMonitor: Any?
    private var isActive = false
    private var isManualMode = false
    private var didMoveMouseInitially = false

    private var screen: NSScreen?
    private var regionPoints: CGRect = .zero // screen-local points, AppKit origin (bottom-left)
    private var previousExternalApp: NSRunningApplication?
    private var cachedFilter: SCContentFilter?
    private var currentEngine: ScrollStitchEngine?

    private static let maxFrames = 60
    private static let maxStitchedHeight = 24_000

    func start(permissionManager: PermissionManager) {
        guard !isActive else { return }
        guard verifyPermissions(permissionManager: permissionManager) else { return }

        if let front = NSWorkspace.shared.frontmostApplication,
           front.bundleIdentifier != Bundle.main.bundleIdentifier {
            previousExternalApp = front
        } else {
            previousExternalApp = nil
        }

        let mouse = NSEvent.mouseLocation
        guard let target = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main else { return }
        screen = target
        isActive = true
        isManualMode = false
        didMoveMouseInitially = false

        let panel = ScrollRegionSelectPanel(screen: target) { [weak self] rect in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.selectPanel = nil
                guard let rect, rect.width >= 40, rect.height >= 40 else {
                    self.isActive = false
                    self.previousExternalApp = nil
                    return
                }
                self.regionPoints = rect
                self.beginCaptureLoop()
            }
        }
        selectPanel = panel
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Starts long capture immediately on a pre-selected screen-local AppKit region (e.g. from Screenshot toolbar).
    func start(withRegion regionPoints: CGRect, on screen: NSScreen, permissionManager: PermissionManager) {
        guard !isActive else { return }
        guard regionPoints.width >= 40, regionPoints.height >= 40 else { return }
        guard verifyPermissions(permissionManager: permissionManager) else { return }

        if let front = NSWorkspace.shared.frontmostApplication,
           front.bundleIdentifier != Bundle.main.bundleIdentifier {
            previousExternalApp = front
        } else {
            previousExternalApp = nil
        }

        self.screen = screen
        self.regionPoints = regionPoints
        self.isActive = true
        self.isManualMode = false
        self.didMoveMouseInitially = false
        self.beginCaptureLoop()
    }

    private func verifyPermissions(permissionManager: PermissionManager) -> Bool {
        guard CGPreflightScreenCaptureAccess() else {
            ToastHUDController.shared.show(
                message: OmniL10n.loc("需要屏幕录制权限以进行长截图"),
                symbol: "camera.viewfinder",
                accent: .orange
            )
            permissionManager.request(.screenRecording)
            return false
        }
        guard AXIsProcessTrusted() else {
            ToastHUDController.shared.show(
                message: OmniL10n.loc("长截图需要「辅助功能」权限才能自动滚动页面"),
                symbol: "hand.raised.fill",
                accent: .orange
            )
            permissionManager.request(.accessibility)
            return false
        }
        return true
    }

    // MARK: - Capture loop

    private func beginCaptureLoop() {
        guard let screen else { finish(cancelled: true); return }
        showControlBar(on: screen)
        installEscMonitor()
        loopTask = Task { @MainActor [weak self] in
            guard let self else { return }
            if let prev = self.previousExternalApp, !prev.isTerminated {
                prev.activate(options: [])
                try? await Task.sleep(for: .milliseconds(120))
            }
            guard self.isActive else { return }
            if !self.isManualMode {
                self.moveCursorOnceToRegion()
            }

            do {
                try await self.prepareCaptureFilter(on: screen)
            } catch {
                self.finish(cancelled: false, engine: nil)
                return
            }

            var engine: ScrollStitchEngine?
            var noProgressStreak = 0
            var didFallbackToManual = false

            while self.isActive, (engine?.frameCount ?? 0) < Self.maxFrames {
                do {
                    guard let frame = try await self.captureRegionFrame() else { break }
                    if let eng = engine {
                        let added = eng.append(frame: frame)
                        if added == 0 {
                            noProgressStreak += 1
                            if !self.isManualMode && noProgressStreak >= 3 {
                                if eng.frameCount <= 1 && !didFallbackToManual {
                                    didFallbackToManual = true
                                    self.isManualMode = true
                                    self.refreshModeButton()
                                    self.statusLabel?.stringValue = OmniL10n.loc("自动滚动无响应，请手动滚轮滚动后点「完成」")
                                    noProgressStreak = 0
                                } else if eng.frameCount > 1 {
                                    break
                                }
                            }
                        } else {
                            noProgressStreak = 0
                            self.updateStatus(
                                frames: eng.frameCount,
                                heightPoints: eng.height / max(1, Int(screen.backingScaleFactor))
                            )
                        }
                        if eng.height >= Self.maxStitchedHeight { break }
                    } else {
                        engine = ScrollStitchEngine(firstFrame: frame, maxHeight: Self.maxStitchedHeight)
                        self.currentEngine = engine
                        if let eng = engine {
                            self.updateStatus(
                                frames: eng.frameCount,
                                heightPoints: eng.height / max(1, Int(screen.backingScaleFactor))
                            )
                        }
                    }
                } catch {
                    break
                }

                if (engine?.frameCount ?? 0) >= Self.maxFrames { break }

                if self.isManualMode {
                    try? await Task.sleep(for: .milliseconds(220))
                } else {
                    self.postScrollDown()
                    try? await Task.sleep(for: .milliseconds(480))
                }
            }

            if self.isActive {
                self.finish(cancelled: false, engine: engine)
            }
        }
    }

    private func prepareCaptureFilter(on screen: NSScreen) async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let screenNumber = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
        guard let display = content.displays.first(where: { $0.displayID == screenNumber }) ?? content.displays.first else {
            throw NSError(domain: "OmniKit.ScrollCapture", code: -1)
        }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let ownWindows = content.windows.filter { $0.owningApplication?.processID == ownPID }
        cachedFilter = SCContentFilter(display: display, excludingWindows: ownWindows)
    }

    private func captureRegionFrame() async throws -> CGImage? {
        guard let screen, let filter = cachedFilter else { return nil }
        let scale = screen.backingScaleFactor
        let config = SCStreamConfiguration()
        config.sourceRect = CGRect(
            x: regionPoints.minX,
            y: screen.frame.height - regionPoints.maxY,
            width: regionPoints.width,
            height: regionPoints.height
        )
        config.width = max(1, Int(regionPoints.width * scale))
        config.height = max(1, Int(regionPoints.height * scale))
        config.showsCursor = false
        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }

    private func moveCursorOnceToRegion() {
        guard !didMoveMouseInitially, let screen else { return }
        didMoveMouseInitially = true
        let primaryHeight = NSScreen.screens.first?.frame.height ?? screen.frame.height
        let centerAppKit = NSPoint(x: screen.frame.minX + regionPoints.midX, y: screen.frame.minY + regionPoints.midY)
        let quartzPoint = CGPoint(x: centerAppKit.x, y: primaryHeight - centerAppKit.y)
        let source = CGEventSource(stateID: .hidSystemState)
        CGEvent(mouseEventSource: source, mouseType: .mouseMoved, mouseCursorPosition: quartzPoint, mouseButton: .left)?.post(tap: .cghidEventTap)
    }

    private func postScrollDown() {
        guard let screen else { return }
        // Do not hijack scroll/pointer while the user hovers near the floating control bar.
        if let barFrame = controlPanel?.frame.insetBy(dx: -12, dy: -12),
           barFrame.contains(NSEvent.mouseLocation) {
            return
        }
        let primaryHeight = NSScreen.screens.first?.frame.height ?? screen.frame.height
        let centerAppKit = NSPoint(x: screen.frame.minX + regionPoints.midX, y: screen.frame.minY + regionPoints.midY)
        let quartzPoint = CGPoint(x: centerAppKit.x, y: primaryHeight - centerAppKit.y)
        let lines = Int32(-max(3, min(8, Int(regionPoints.height / 90))))
        let source = CGEventSource(stateID: .hidSystemState)
        if let event = CGEvent(scrollWheelEvent2Source: source, units: .line, wheelCount: 1, wheel1: lines, wheel2: 0, wheel3: 0) {
            event.location = quartzPoint
            event.post(tap: .cghidEventTap)
        }
    }

    // MARK: - Finish / cancel / mode toggle

    @objc private func toggleModeButtonTapped() {
        isManualMode.toggle()
        refreshModeButton()
        if !isManualMode {
            didMoveMouseInitially = false
            moveCursorOnceToRegion()
        }
        if let eng = currentEngine, let screen {
            updateStatus(frames: eng.frameCount, heightPoints: eng.height / max(1, Int(screen.backingScaleFactor)))
        }
    }

    @objc private func finishButtonTapped() {
        finish(cancelled: false, engine: currentEngine)
    }

    @objc private func cancelButtonTapped() {
        finish(cancelled: true)
    }

    private func finish(cancelled: Bool, engine: ScrollStitchEngine? = nil) {
        let eng = engine ?? currentEngine
        isActive = false
        loopTask?.cancel()
        loopTask = nil
        if let escMonitor { NSEvent.removeMonitor(escMonitor) }
        escMonitor = nil
        if let globalEscMonitor { NSEvent.removeMonitor(globalEscMonitor) }
        globalEscMonitor = nil
        controlPanel?.orderOut(nil)
        controlPanel = nil
        statusLabel = nil
        modeButton = nil
        currentEngine = nil
        cachedFilter = nil
        previousExternalApp = nil

        guard !cancelled, let eng, let image = eng.makeImage() else {
            if !cancelled {
                ToastHUDController.shared.show(message: OmniL10n.loc("长截图拼接失败"), symbol: "exclamationmark.triangle", accent: .red)
            }
            return
        }
        let wasSingleFrameStatic = eng.frameCount <= 1
        onFinish?(image, wasSingleFrameStatic)
    }

    // MARK: - Control bar UI

    private func showControlBar(on screen: NSScreen) {
        let width: CGFloat = 416
        let height: CGFloat = 44
        let vis = screen.visibleFrame
        var originX = screen.frame.minX + regionPoints.midX - width / 2
        originX = max(vis.minX + 8, min(originX, vis.maxX - width - 8))
        var originY = screen.frame.minY + regionPoints.minY - height - 10
        if originY < vis.minY + 8 {
            originY = screen.frame.minY + regionPoints.maxY + 10
        }
        originY = max(vis.minY + 8, min(originY, vis.maxY - height - 8))

        let panel = NSPanel(
            contentRect: NSRect(x: originX, y: originY, width: width, height: height),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .statusBar
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let container = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        container.material = .hudWindow
        container.state = .active
        container.wantsLayer = true
        container.layer?.cornerRadius = 10
        container.layer?.masksToBounds = true

        let label = NSTextField(labelWithString: OmniL10n.loc("长截图拼接中…"))
        label.font = .systemFont(ofSize: 12, weight: .medium)
        label.textColor = .labelColor
        label.lineBreakMode = .byTruncatingTail
        label.frame = NSRect(x: 12, y: 12, width: 196, height: 20)
        container.addSubview(label)
        statusLabel = label

        let modeBtn = NSButton(title: OmniL10n.loc("自动滚"), target: self, action: #selector(toggleModeButtonTapped))
        modeBtn.bezelStyle = .rounded
        modeBtn.controlSize = .small
        modeBtn.frame = NSRect(x: width - 204, y: 8, width: 70, height: 28)
        container.addSubview(modeBtn)
        modeButton = modeBtn
        refreshModeButton()

        let finishButton = NSButton(title: OmniL10n.loc("完成"), target: self, action: #selector(finishButtonTapped))
        finishButton.bezelStyle = .rounded
        finishButton.controlSize = .small
        finishButton.frame = NSRect(x: width - 130, y: 8, width: 60, height: 28)
        container.addSubview(finishButton)

        let cancelButton = NSButton(title: OmniL10n.loc("取消"), target: self, action: #selector(cancelButtonTapped))
        cancelButton.bezelStyle = .rounded
        cancelButton.controlSize = .small
        cancelButton.frame = NSRect(x: width - 66, y: 8, width: 56, height: 28)
        container.addSubview(cancelButton)

        panel.contentView = container
        controlPanel = panel
        panel.orderFrontRegardless()
    }

    private func refreshModeButton() {
        modeButton?.title = isManualMode ? OmniL10n.loc("手动滚") : OmniL10n.loc("自动滚")
    }

    private func updateStatus(frames: Int, heightPoints: Int) {
        statusLabel?.stringValue = OmniL10n.locf("已拼接 %d 帧 · 高约 %d pt", frames, heightPoints)
    }

    private func installEscMonitor() {
        escMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 {
                Task { @MainActor [weak self] in self?.finish(cancelled: true) }
                return nil
            }
            if event.keyCode == 36 || event.keyCode == 76 {
                Task { @MainActor [weak self] in self?.finish(cancelled: false) }
                return nil
            }
            return event
        }
        // The target app is frontmost while auto-scrolling, so Esc must also be
        // observed globally (requires the Accessibility permission checked at start).
        globalEscMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 {
                Task { @MainActor [weak self] in self?.finish(cancelled: true) }
            }
        }
    }
}

// MARK: - Region selection panel (shared with the region-watch translator)

final class ScrollRegionSelectPanel: NSPanel {
    init(screen: NSScreen, tipText: String? = nil, completion: @escaping (CGRect?) -> Void) {
        super.init(
            contentRect: screen.frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        level = .screenSaver
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isReleasedWhenClosed = false

        let selector = ScrollRegionCanvasView(frame: NSRect(origin: .zero, size: screen.frame.size), tipText: tipText)
        selector.onComplete = { [weak self] rect in
            self?.orderOut(nil)
            completion(rect)
        }
        contentView = selector
        makeFirstResponder(selector)
    }

    override var canBecomeKey: Bool { true }
}

final class ScrollRegionCanvasView: NSView {
    var onComplete: ((CGRect?) -> Void)?
    private let tipText: String
    private var startPt: NSPoint?
    private var currentPt: NSPoint?

    init(frame frameRect: NSRect, tipText: String? = nil) {
        self.tipText = tipText ?? OmniL10n.loc("拖拽框选长截图区域（将自动向下滚动拼接，Esc / 右键取消）")
        super.init(frame: frameRect)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var acceptsFirstResponder: Bool { true }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .crosshair)
    }

    override func mouseDown(with event: NSEvent) {
        startPt = convert(event.locationInWindow, from: nil)
        currentPt = startPt
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        currentPt = convert(event.locationInWindow, from: nil)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        currentPt = convert(event.locationInWindow, from: nil)
        if let s = startPt, let e = currentPt {
            let rect = NSRect(x: min(s.x, e.x), y: min(s.y, e.y), width: abs(e.x - s.x), height: abs(e.y - s.y))
            onComplete?(rect)
        } else {
            onComplete?(nil)
        }
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { onComplete?(nil) }
    }

    override func rightMouseDown(with event: NSEvent) {
        onComplete?(nil)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.setFillColor(NSColor.black.withAlphaComponent(0.28).cgColor)
        ctx.fill(bounds)
        if let s = startPt, let e = currentPt {
            let rect = NSRect(x: min(s.x, e.x), y: min(s.y, e.y), width: abs(e.x - s.x), height: abs(e.y - s.y))
            ctx.clear(rect)
            ctx.setStrokeColor(NSColor.systemPink.cgColor)
            ctx.setLineWidth(2)
            ctx.stroke(rect)
        }
        let tip = tipText as NSString
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13, weight: .medium),
            .foregroundColor: NSColor.white,
        ]
        tip.draw(at: NSPoint(x: 18, y: bounds.height - 34), withAttributes: attrs)
    }
}
