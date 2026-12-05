import AppKit
import CoreGraphics
import Foundation
import OmniKitCore
@preconcurrency import ScreenCaptureKit

/// Scrolling (long) screenshot: the user框选s a region, the service auto-scrolls it,
/// captures successive frames and stitches them by row-signature overlap detection.
/// The user can finish early or cancel from the floating control bar (or Esc).
@MainActor
final class ScrollingCaptureService: NSObject {
    var onFinish: ((CGImage) -> Void)?

    private var selectPanel: NSPanel?
    private var controlPanel: NSPanel?
    private var statusLabel: NSTextField?
    private var loopTask: Task<Void, Never>?
    private var escMonitor: Any?
    private var globalEscMonitor: Any?
    private var isActive = false
    private var firstFrameHeight = 0
    private var scrollNeverProgressed = false

    private var screen: NSScreen?
    private var regionPoints: CGRect = .zero // screen-local points, AppKit origin (bottom-left)

    private static let maxFrames = 60
    private static let maxStitchedHeight = 24_000

    func start(permissionManager: PermissionManager) {
        guard !isActive else { return }
        guard CGPreflightScreenCaptureAccess() else {
            ToastHUDController.shared.show(
                message: OmniL10n.loc("需要屏幕录制权限以进行长截图"),
                symbol: "camera.viewfinder",
                accent: .orange
            )
            permissionManager.request(.screenRecording)
            return
        }
        guard AXIsProcessTrusted() else {
            ToastHUDController.shared.show(
                message: OmniL10n.loc("长截图需要「辅助功能」权限才能自动滚动页面"),
                symbol: "hand.raised.fill",
                accent: .orange
            )
            permissionManager.request(.accessibility)
            return
        }
        let mouse = NSEvent.mouseLocation
        guard let target = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main else { return }
        screen = target
        isActive = true

        let panel = ScrollRegionSelectPanel(screen: target) { [weak self] rect in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.selectPanel = nil
                guard let rect, rect.width >= 40, rect.height >= 40 else {
                    self.isActive = false
                    return
                }
                self.regionPoints = rect
                self.beginAutoScroll()
            }
        }
        selectPanel = panel
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    // MARK: - Auto scroll loop

    private func beginAutoScroll() {
        guard let screen else { finish(cancelled: true); return }
        showControlBar(on: screen)
        installEscMonitor()
        loopTask = Task { @MainActor [weak self] in
            guard let self else { return }
            var accumulator: StitchAccumulator?
            var noProgressStreak = 0
            var frameIndex = 0
            while self.isActive, frameIndex < Self.maxFrames {
                do {
                    guard let frame = try await self.captureRegionFrame() else { break }
                    if let acc = accumulator {
                        let added = acc.append(frame: frame)
                        if added == 0 {
                            noProgressStreak += 1
                            if noProgressStreak >= 2 {
                                self.scrollNeverProgressed = acc.height <= self.firstFrameHeight
                                break
                            }
                        } else {
                            noProgressStreak = 0
                        }
                        if acc.height >= Self.maxStitchedHeight { break }
                    } else {
                        accumulator = StitchAccumulator(firstFrame: frame)
                        self.currentAccumulator = accumulator
                        self.firstFrameHeight = accumulator?.height ?? 0
                    }
                    frameIndex += 1
                    self.updateStatus(frames: frameIndex, heightPoints: (accumulator?.height ?? 0) / max(1, Int(screen.backingScaleFactor)))
                } catch {
                    break
                }
                if frameIndex >= Self.maxFrames { break }
                self.postScrollDown()
                try? await Task.sleep(for: .milliseconds(480))
            }
            if self.isActive {
                self.finish(cancelled: false, accumulator: accumulator)
            }
        }
    }

    private func captureRegionFrame() async throws -> CGImage? {
        guard let screen else { return nil }
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let screenNumber = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
        guard let display = content.displays.first(where: { $0.displayID == screenNumber }) ?? content.displays.first else {
            return nil
        }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let ownWindows = content.windows.filter { $0.owningApplication?.processID == ownPID }
        let filter = SCContentFilter(display: display, excludingWindows: ownWindows)
        let config = SCStreamConfiguration()
        config.width = Int(screen.frame.width * screen.backingScaleFactor)
        config.height = Int(screen.frame.height * screen.backingScaleFactor)
        config.showsCursor = false
        let full = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        let scale = screen.backingScaleFactor
        let pixelRect = CGRect(
            x: regionPoints.minX * scale,
            y: (screen.frame.height - regionPoints.maxY) * scale,
            width: regionPoints.width * scale,
            height: regionPoints.height * scale
        ).integral
        return full.cropping(to: pixelRect)
    }

    private func postScrollDown() {
        guard let screen else { return }
        let primaryHeight = NSScreen.screens.first?.frame.height ?? screen.frame.height
        let centerAppKit = NSPoint(x: screen.frame.minX + regionPoints.midX, y: screen.frame.minY + regionPoints.midY)
        let quartzPoint = CGPoint(x: centerAppKit.x, y: primaryHeight - centerAppKit.y)
        let source = CGEventSource(stateID: .hidSystemState)
        // Move the cursor over the region first so the scroll targets the right view.
        CGEvent(mouseEventSource: source, mouseType: .mouseMoved, mouseCursorPosition: quartzPoint, mouseButton: .left)?.post(tap: .cghidEventTap)
        if let event = CGEvent(scrollWheelEvent2Source: source, units: .line, wheelCount: 1, wheel1: -6, wheel2: 0, wheel3: 0) {
            event.location = quartzPoint
            event.post(tap: .cghidEventTap)
        }
    }

    // MARK: - Finish / cancel

    @objc private func finishButtonTapped() {
        finish(cancelled: false, accumulator: currentAccumulator)
    }

    @objc private func cancelButtonTapped() {
        finish(cancelled: true)
    }

    private var currentAccumulator: StitchAccumulator?

    private func finish(cancelled: Bool, accumulator: StitchAccumulator? = nil) {
        let acc = accumulator ?? currentAccumulator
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
        currentAccumulator = nil
        guard !cancelled, let acc, let image = acc.makeImage() else {
            if !cancelled {
                ToastHUDController.shared.show(message: OmniL10n.loc("长截图拼接失败"), symbol: "exclamationmark.triangle", accent: .red)
            }
            return
        }
        if scrollNeverProgressed {
            scrollNeverProgressed = false
            ToastHUDController.shared.show(message: OmniL10n.loc("页面没有滚动（该应用可能不支持自动滚动），已保存当前画面"), symbol: "arrow.down.doc", accent: .orange)
        }
        onFinish?(image)
    }

    // MARK: - Control bar UI

    private func showControlBar(on screen: NSScreen) {
        let width: CGFloat = 300
        let height: CGFloat = 44
        var originX = screen.frame.minX + regionPoints.midX - width / 2
        originX = max(screen.frame.minX + 8, min(originX, screen.frame.maxX - width - 8))
        var originY = screen.frame.minY + regionPoints.minY - height - 10
        if originY < screen.visibleFrame.minY + 4 {
            originY = screen.frame.minY + regionPoints.maxY + 10
        }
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
        label.frame = NSRect(x: 12, y: 12, width: 150, height: 20)
        container.addSubview(label)
        statusLabel = label

        let finishButton = NSButton(title: OmniL10n.loc("完成"), target: self, action: #selector(finishButtonTapped))
        finishButton.bezelStyle = .rounded
        finishButton.controlSize = .small
        finishButton.frame = NSRect(x: width - 132, y: 8, width: 60, height: 28)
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

    private func updateStatus(frames: Int, heightPoints: Int) {
        statusLabel?.stringValue = OmniL10n.locf("已拼接 %d 帧 · 高约 %d pt", frames, heightPoints)
    }

    private func installEscMonitor() {
        escMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 {
                Task { @MainActor [weak self] in self?.finish(cancelled: true) }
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

// MARK: - Row-signature stitcher

/// Accumulates RGBA frames vertically, detecting the overlap between the accumulated
/// image's tail rows and the next frame's head rows via per-row FNV hashes.
private final class StitchAccumulator {
    let width: Int
    private(set) var height: Int = 0
    private var bytes: [UInt8] = []
    private var rowHashes: [UInt64] = []
    private var lastFrameHashes: [UInt64] = []

    init?(firstFrame: CGImage) {
        guard let raster = Self.rasterize(firstFrame) else { return nil }
        width = raster.width
        bytes = raster.bytes
        rowHashes = raster.rowHashes
        height = raster.height
        lastFrameHashes = raster.rowHashes
    }

    /// Returns the number of new rows appended (0 when the frame did not advance).
    @discardableResult
    func append(frame: CGImage) -> Int {
        guard frame.width == width, let raster = Self.rasterize(frame) else { return 0 }
        if raster.rowHashes == lastFrameHashes { return 0 }
        lastFrameHashes = raster.rowHashes

        let maxOverlap = min(height, raster.height)
        var overlap = 0
        // Require a solid anchor so coincidental matches on blank rows don't collapse content.
        let minAnchor = min(6, maxOverlap)
        outer: for candidate in stride(from: maxOverlap, through: minAnchor, by: -1) {
            for i in 0..<candidate {
                if rowHashes[height - candidate + i] != raster.rowHashes[i] { continue outer }
            }
            overlap = candidate
            break
        }
        let newRows = raster.height - overlap
        guard newRows > 0 else { return 0 }
        let rowBytes = width * 4
        bytes.append(contentsOf: raster.bytes[(overlap * rowBytes)...])
        rowHashes.append(contentsOf: raster.rowHashes[overlap...])
        height += newRows
        return newRows
    }

    func makeImage() -> CGImage? {
        let rowBytes = width * 4
        var copy = bytes
        return copy.withUnsafeMutableBytes { raw -> CGImage? in
            guard let base = raw.baseAddress,
                  let ctx = CGContext(
                    data: base,
                    width: width,
                    height: height,
                    bitsPerComponent: 8,
                    bytesPerRow: rowBytes,
                    space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  ) else { return nil }
            return ctx.makeImage()
        }
    }

    private static func rasterize(_ image: CGImage) -> (width: Int, height: Int, bytes: [UInt8], rowHashes: [UInt64])? {
        let width = image.width
        let height = image.height
        guard width > 0, height > 0 else { return nil }
        let rowBytes = width * 4
        var bytes = [UInt8](repeating: 0, count: rowBytes * height)
        let ok = bytes.withUnsafeMutableBytes { raw -> Bool in
            guard let base = raw.baseAddress,
                  let ctx = CGContext(
                    data: base,
                    width: width,
                    height: height,
                    bitsPerComponent: 8,
                    bytesPerRow: rowBytes,
                    space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  ) else { return false }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard ok else { return nil }
        var hashes: [UInt64] = []
        hashes.reserveCapacity(height)
        for row in 0..<height {
            var hash: UInt64 = 0xcbf29ce484222325
            let rowStart = row * rowBytes
            var x = 0
            while x < width {
                let offset = rowStart + x * 4
                hash ^= UInt64(bytes[offset])
                hash = hash &* 0x100000001b3
                hash ^= UInt64(bytes[offset + 1])
                hash = hash &* 0x100000001b3
                hash ^= UInt64(bytes[offset + 2])
                hash = hash &* 0x100000001b3
                x += 7
            }
            hashes.append(hash)
        }
        return (width, height, bytes, hashes)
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
