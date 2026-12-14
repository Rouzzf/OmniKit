import AppKit
import CoreGraphics
import Foundation
import Observation
@preconcurrency import ScreenCaptureKit
import SwiftUI
import OmniKitCore

@Observable
@MainActor
private final class ScrollCaptureHUDState {
    var frameCount: Int = 0
    var heightPoints: Int = 0
    var isManualMode: Bool = true
    var statusNote: String = OmniL10n.loc("请在选区框内滑动页面，完成后按 ↩")
    var liveThumbnail: NSImage?
}

/// Serial off-main stitch coordinator so 24,000px frame stitching never stalls @MainActor.
private final class ScrollStitchCoordinator: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.omnikit.scrollstitch", qos: .userInitiated)
    private var engine: ScrollStitchEngine?
    private let maxHeight: Int

    init(maxHeight: Int) {
        self.maxHeight = maxHeight
    }

    func append(frame: CGImage) async -> (frameCount: Int, pixelHeight: Int, deltaAdded: Int, thumbnail: NSImage?) {
        await withCheckedContinuation { continuation in
            queue.async {
                let delta: Int
                if let eng = self.engine {
                    delta = eng.append(frame: frame)
                } else {
                    self.engine = ScrollStitchEngine(firstFrame: frame, maxHeight: self.maxHeight)
                    delta = 1
                }
                guard let eng = self.engine else {
                    continuation.resume(returning: (0, 0, 0, nil))
                    return
                }
                let thumb: NSImage? = (delta > 0 || eng.frameCount <= 1) ? Self.makePreviewThumbnail(from: eng) : nil
                continuation.resume(returning: (eng.frameCount, eng.height, delta, thumb))
            }
        }
    }

    func finishImage() async -> (image: CGImage?, frameCount: Int) {
        await withCheckedContinuation { continuation in
            queue.async {
                let count = self.engine?.frameCount ?? 0
                let img = self.engine?.makeImage()
                continuation.resume(returning: (img, count))
            }
        }
    }

    private static func makePreviewThumbnail(from engine: ScrollStitchEngine) -> NSImage? {
        guard let full = engine.makeImage() else { return nil }
        let maxW = 92
        let ratio = CGFloat(maxW) / CGFloat(max(1, full.width))
        let w = max(24, maxW)
        let h = max(24, min(320, Int((CGFloat(full.height) * ratio).rounded())))
        let img = NSImage(size: NSSize(width: w, height: h))
        img.lockFocus()
        NSGraphicsContext.current?.imageInterpolation = .high
        NSImage(cgImage: full, size: NSSize(width: full.width, height: full.height))
            .draw(in: NSRect(x: 0, y: 0, width: w, height: h))
        img.unlockFocus()
        return img
    }
}

private final class ScrollMonitorBag {
    var localKeyMonitor: Any?
    var globalKeyMonitor: Any?

    func removeAll() {
        if let localKeyMonitor { NSEvent.removeMonitor(localKeyMonitor) }
        localKeyMonitor = nil
        if let globalKeyMonitor { NSEvent.removeMonitor(globalKeyMonitor) }
        globalKeyMonitor = nil
    }

    deinit {
        removeAll()
    }
}

/// Scrolling (long) screenshot: defaults to manual trackpad/wheel scrolling (no Accessibility required)
/// with a visible click-through capture frame, live side stitching preview, and optional Auto-Scroll.
@MainActor
final class ScrollingCaptureService: NSObject {
    var onFinish: ((CGImage, Bool) -> Void)?

    private var selectPanel: NSPanel?
    private var borderPanel: ScrollCaptureBorderPanel?
    private var hudPanel: NSPanel?
    private var hudState = ScrollCaptureHUDState()
    private var loopTask: Task<Void, Never>?
    @ObservationIgnored private let monitorBag = ScrollMonitorBag()
    private var isActive = false
    private var isFinishing = false
    private var isManualMode = true
    private var didMoveMouseInitially = false

    private var screen: NSScreen?
    private var regionPoints: CGRect = .zero // screen-local points, AppKit origin (bottom-left)
    private var previousExternalApp: NSRunningApplication?
    private var cachedFilter: SCContentFilter?
    private var coordinator: ScrollStitchCoordinator?
    private weak var permissionManagerRef: PermissionManager?

    private static let maxFrames = 60
    private static let maxStitchedHeight = 24_000

    func start(permissionManager: PermissionManager) {
        guard !isActive else { return }
        guard verifyScreenRecording(permissionManager: permissionManager) else { return }
        permissionManagerRef = permissionManager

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
        isFinishing = false
        isManualMode = true
        didMoveMouseInitially = false

        let panel = ScrollRegionSelectPanel(screen: target) { [weak self] rect in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.selectPanel = nil
                guard self.isActive, let rect, rect.width >= 40, rect.height >= 40 else {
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

    /// Starts long capture immediately on a pre-selected screen-local AppKit region (e.g. from Unified Capture Stage).
    func start(withRegion regionPoints: CGRect, on screen: NSScreen, permissionManager: PermissionManager) {
        guard !isActive else { return }
        guard regionPoints.width >= 40, regionPoints.height >= 40 else { return }
        guard verifyScreenRecording(permissionManager: permissionManager) else { return }
        permissionManagerRef = permissionManager

        if let front = NSWorkspace.shared.frontmostApplication,
           front.bundleIdentifier != Bundle.main.bundleIdentifier {
            previousExternalApp = front
        } else {
            previousExternalApp = nil
        }

        self.screen = screen
        self.regionPoints = regionPoints
        self.isActive = true
        self.isFinishing = false
        self.isManualMode = true
        self.didMoveMouseInitially = false
        self.beginCaptureLoop()
    }

    func cancelIfSelecting() {
        guard isActive else { return }
        selectPanel?.orderOut(nil)
        selectPanel = nil
        finish(cancelled: true)
    }

    private func verifyScreenRecording(permissionManager: PermissionManager) -> Bool {
        guard CGPreflightScreenCaptureAccess() else {
            ToastHUDController.shared.show(
                message: OmniL10n.loc("需要屏幕录制权限以进行长截图"),
                symbol: "camera.viewfinder",
                accent: .orange
            )
            permissionManager.request(.screenRecording)
            return false
        }
        return true
    }

    // MARK: - Capture loop

    private func beginCaptureLoop() {
        guard let screen else { finish(cancelled: true); return }
        hudState = ScrollCaptureHUDState()
        hudState.isManualMode = isManualMode
        hudState.statusNote = isManualMode
            ? OmniL10n.loc("请在选区框内滑动页面，完成后按 ↩")
            : OmniL10n.loc("自动滚动采集中… (↩ 完成 · Esc 取消)")

        let coord = ScrollStitchCoordinator(maxHeight: Self.maxStitchedHeight)
        self.coordinator = coord

        showBorderAndHUD(on: screen)
        installKeyMonitors()

        loopTask = Task { @MainActor [weak self] in
            guard let self else { return }
            if let prev = self.previousExternalApp, !prev.isTerminated {
                prev.activate(options: [])
                try? await Task.sleep(for: .milliseconds(120))
            }
            guard self.isActive && !Task.isCancelled else { return }

            do {
                try await self.prepareCaptureFilter(on: screen)
            } catch {
                self.finish(cancelled: false)
                return
            }

            var noProgressStreak = 0
            var didFallbackToManual = false
            var currentFrameCount = 0

            while self.isActive && !Task.isCancelled && currentFrameCount < Self.maxFrames {
                do {
                    guard let frame = try await self.captureRegionFrame() else { break }
                    guard self.isActive && !Task.isCancelled else { break }

                    let step = await coord.append(frame: frame)
                    guard self.isActive && !Task.isCancelled else { break }

                    currentFrameCount = step.frameCount
                    self.hudState.frameCount = step.frameCount
                    let scale = max(1, Int(screen.backingScaleFactor))
                    self.hudState.heightPoints = step.pixelHeight / scale
                    if let thumb = step.thumbnail {
                        self.hudState.liveThumbnail = thumb
                    }

                    if step.deltaAdded == 0 {
                        noProgressStreak += 1
                        if !self.isManualMode && noProgressStreak >= 3 {
                            if step.frameCount <= 1 && !didFallbackToManual {
                                didFallbackToManual = true
                                self.isManualMode = true
                                self.hudState.isManualMode = true
                                self.hudState.statusNote = OmniL10n.loc("自动滚动无响应，请手动滑动页面后点「完成」")
                                noProgressStreak = 0
                            } else if step.frameCount > 1 {
                                break
                            }
                        }
                    } else if step.deltaAdded > 0 {
                        noProgressStreak = 0
                    }
                    if step.pixelHeight >= Self.maxStitchedHeight { break }
                } catch {
                    break
                }

                guard self.isActive && !Task.isCancelled && currentFrameCount < Self.maxFrames else { break }

                if self.isManualMode {
                    try? await Task.sleep(for: .milliseconds(190))
                } else {
                    self.postScrollDown()
                    try? await Task.sleep(for: .milliseconds(460))
                }
            }

            if self.isActive && !Task.isCancelled {
                self.finish(cancelled: false)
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
        guard isActive, let screen else { return }
        if let barFrame = hudPanel?.frame.insetBy(dx: -12, dy: -12),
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

    private func toggleAutoScrollMode(toAuto: Bool) {
        if toAuto {
            guard AXIsProcessTrusted() else {
                ToastHUDController.shared.show(
                    message: OmniL10n.loc("「自动滚动」需要辅助功能权限，当前保持手动滑动模式"),
                    symbol: "hand.raised.fill",
                    accent: .orange
                )
                permissionManagerRef?.request(.accessibility)
                hudState.isManualMode = true
                return
            }
            isManualMode = false
            hudState.isManualMode = false
            hudState.statusNote = OmniL10n.loc("自动滚动采集中… (↩ 完成 · Esc 取消)")
            didMoveMouseInitially = false
            moveCursorOnceToRegion()
        } else {
            isManualMode = true
            hudState.isManualMode = true
            hudState.statusNote = OmniL10n.loc("请在选区框内滑动页面，完成后按 ↩")
        }
    }

    private func finish(cancelled: Bool) {
        guard !isFinishing else { return }
        isFinishing = true
        isActive = false
        loopTask?.cancel()
        loopTask = nil

        monitorBag.removeAll()

        borderPanel?.orderOut(nil)
        borderPanel = nil
        hudPanel?.orderOut(nil)
        hudPanel = nil
        cachedFilter = nil
        previousExternalApp = nil

        let activeCoord = coordinator
        coordinator = nil

        guard !cancelled, let activeCoord else {
            isFinishing = false
            return
        }

        Task { @MainActor [weak self] in
            let result = await activeCoord.finishImage()
            guard let self else { return }
            self.isFinishing = false
            guard let image = result.image else {
                ToastHUDController.shared.show(message: OmniL10n.loc("长截图拼接失败"), symbol: "exclamationmark.triangle", accent: .red)
                return
            }
            let wasSingleFrameStatic = result.frameCount <= 1
            self.onFinish?(image, wasSingleFrameStatic)
        }
    }

    // MARK: - Visible Capture Frame + SwiftUI HUD

    private func showBorderAndHUD(on screen: NSScreen) {
        borderPanel?.orderOut(nil)
        let border = ScrollCaptureBorderPanel(regionLocalRect: regionPoints, screen: screen)
        border.orderFrontRegardless()
        borderPanel = border

        hudPanel?.orderOut(nil)
        let vis = screen.visibleFrame
        let hudW: CGFloat = 340
        let hudH: CGFloat = 172

        // Prefer placing the HUD + Live Side Preview beside the capture frame so the user never obscures scrolling content.
        let rightSpace = vis.maxX - (screen.frame.minX + regionPoints.maxX)
        let leftSpace = (screen.frame.minX + regionPoints.minX) - vis.minX
        let originX: CGFloat
        var originY: CGFloat
        if rightSpace >= hudW + 14 {
            originX = screen.frame.minX + regionPoints.maxX + 10
            originY = max(vis.minY + 8, min(vis.maxY - hudH - 8, screen.frame.minY + regionPoints.maxY - hudH))
        } else if leftSpace >= hudW + 14 {
            originX = screen.frame.minX + regionPoints.minX - hudW - 10
            originY = max(vis.minY + 8, min(vis.maxY - hudH - 8, screen.frame.minY + regionPoints.maxY - hudH))
        } else {
            originX = max(vis.minX + 8, min(vis.maxX - hudW - 8, screen.frame.minX + regionPoints.midX - hudW / 2))
            originY = screen.frame.minY + regionPoints.minY - hudH - 10
            if originY < vis.minY + 8 {
                originY = min(vis.maxY - hudH - 8, screen.frame.minY + regionPoints.maxY + 10)
            }
        }

        let panel = NSPanel(
            contentRect: NSRect(x: originX, y: originY, width: hudW, height: hudH),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .statusBar
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        panel.appearance = NSApp.appearance

        let view = ScrollCaptureLiveHUDView(
            state: hudState,
            onToggleMode: { [weak self] toAuto in
                self?.toggleAutoScrollMode(toAuto: toAuto)
            },
            onFinish: { [weak self] in
                self?.finish(cancelled: false)
            },
            onCancel: { [weak self] in
                self?.finish(cancelled: true)
            }
        )
        panel.contentViewController = NSHostingController(rootView: view)
        panel.orderFrontRegardless()
        hudPanel = panel
    }

    private func installKeyMonitors() {
        monitorBag.removeAll()
        monitorBag.localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.isActive else { return event }
            let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
            guard mods.isEmpty else { return event }
            if let win = event.window {
                if win.attachedSheet != nil { return event }
                if let textInput = win.firstResponder as? NSTextInputClient, textInput.hasMarkedText() {
                    return event
                }
                if win !== self.hudPanel && (win.firstResponder is NSTextView || win.firstResponder is NSText) {
                    return event
                }
            }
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
        monitorBag.globalKeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 {
                Task { @MainActor [weak self] in self?.finish(cancelled: true) }
            } else if event.keyCode == 36 || event.keyCode == 76 {
                Task { @MainActor [weak self] in self?.finish(cancelled: false) }
            }
        }
    }
}

private final class ScrollCaptureBorderPanel: NSPanel {
    init(regionLocalRect: CGRect, screen: NSScreen) {
        let outset: CGFloat = 3
        let panelRect = NSRect(
            x: screen.frame.minX + regionLocalRect.minX - outset,
            y: screen.frame.minY + regionLocalRect.minY - outset,
            width: regionLocalRect.width + outset * 2,
            height: regionLocalRect.height + outset * 2
        )
        super.init(contentRect: panelRect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .statusBar
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        isReleasedWhenClosed = false

        let view = NSView(frame: NSRect(origin: .zero, size: panelRect.size))
        view.wantsLayer = true
        let shape = CAShapeLayer()
        shape.frame = view.bounds
        shape.fillColor = NSColor.clear.cgColor
        shape.strokeColor = NSColor.controlAccentColor.withAlphaComponent(0.92).cgColor
        shape.lineWidth = 2.0
        shape.lineDashPattern = [7, 5]
        shape.path = CGPath(roundedRect: view.bounds.insetBy(dx: 1.5, dy: 1.5), cornerWidth: 5, cornerHeight: 5, transform: nil)
        view.layer?.addSublayer(shape)
        contentView = view
    }
}

private struct ScrollCaptureLiveHUDView: View {
    @Environment(\.colorScheme) private var colorScheme
    let state: ScrollCaptureHUDState
    let onToggleMode: (Bool) -> Void
    let onFinish: () -> Void
    let onCancel: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            // Live Growing Stitch Preview Strip
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(colorScheme == .dark ? Color.black.opacity(0.45) : Color.black.opacity(0.08))
                if let thumb = state.liveThumbnail {
                    ScrollView(.vertical, showsIndicators: false) {
                        Image(nsImage: thumb)
                            .resizable()
                            .interpolation(.high)
                            .aspectRatio(contentMode: .fit)
                            .frame(width: 78)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .padding(3)
                } else {
                    VStack(spacing: 4) {
                        Image(systemName: "rectangle.expand.vertical")
                            .font(.system(size: 16))
                            .foregroundStyle(.secondary)
                        Text(OmniL10n.loc("预览"))
                            .font(.system(size: 9.5))
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .frame(width: 84, height: 148)

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(Color.pink)
                        .frame(width: 7, height: 7)
                    Text(OmniL10n.loc("长截图拼接中"))
                        .font(.system(size: 12.5, weight: .semibold))
                    Spacer()
                }

                HStack(spacing: 6) {
                    OmniBadge(text: OmniL10n.locf("%@ 帧", "\(state.frameCount)"), color: .pink)
                    OmniBadge(text: "\(state.heightPoints) pt", color: .blue)
                }

                Text(state.statusNote)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)

                HStack(spacing: 5) {
                    modeButton(title: OmniL10n.loc("手滑"), active: state.isManualMode) {
                        onToggleMode(false)
                    }
                    modeButton(title: OmniL10n.loc("自动滚"), active: !state.isManualMode) {
                        onToggleMode(true)
                    }
                }

                Spacer(minLength: 0)

                HStack(spacing: 6) {
                    Button(action: onCancel) {
                        Text(OmniL10n.loc("取消 (Esc)"))
                            .font(.system(size: 11, weight: .medium))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 5)
                            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.primary.opacity(0.08)))
                    }
                    .buttonStyle(OmniInteractiveButtonStyle())

                    Spacer()

                    Button(action: onFinish) {
                        Label(OmniL10n.loc("完成 (↩)"), systemImage: "checkmark")
                            .font(.system(size: 11, weight: .semibold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 5)
                            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.accentColor))
                            .foregroundStyle(.white)
                    }
                    .buttonStyle(OmniInteractiveButtonStyle())
                }
            }
        }
        .padding(11)
        .frame(width: 340, height: 172)
        .omniGlassSurface(RoundedRectangle(cornerRadius: 14, style: .continuous), material: .regularMaterial)
    }

    private func modeButton(title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10.5, weight: active ? .semibold : .medium))
                .padding(.horizontal, 9)
                .padding(.vertical, 3.5)
                .background(
                    Capsule()
                        .fill(active ? Color.accentColor.opacity(0.88) : Color.primary.opacity(0.08))
                )
                .foregroundStyle(active ? .white : .primary)
        }
        .buttonStyle(OmniInteractiveButtonStyle())
    }
}

// MARK: - Region selection panel (retained for direct service calls)

final class ScrollRegionSelectPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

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
}

private final class ScrollRegionCanvasView: NSView {
    var onComplete: ((CGRect?) -> Void)?
    private let tipText: String
    private var startPt: NSPoint?
    private var currentPt: NSPoint?

    init(frame: NSRect, tipText: String?) {
        self.tipText = tipText ?? OmniL10n.loc("拖拽框选长截图区域（Esc / 右键取消）")
        super.init(frame: frame)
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
        let pt = convert(event.locationInWindow, from: nil)
        startPt = pt
        currentPt = pt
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
        if event.keyCode == 53 {
            onComplete?(nil)
        }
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
            ctx.setStrokeColor(NSColor.controlAccentColor.cgColor)
            ctx.setLineWidth(2)
            ctx.stroke(rect)
        }

        let tip = tipText as NSString
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13, weight: .semibold),
            .foregroundColor: NSColor.white
        ]
        let sz = tip.size(withAttributes: attrs)
        tip.draw(at: NSPoint(x: bounds.midX - sz.width / 2, y: 42), withAttributes: attrs)
    }
}
