import AppKit
import OmniKitCore
import SwiftUI
import Vision

enum AnnotationTool: String, CaseIterable {
    case none
    case rectangle
    case ellipse
    case arrow
    case pen
    case highlighter
    case stepStamp
    case mosaic
    case redactRect
    case text
}

struct DrawnAnnotation {
    let tool: AnnotationTool
    let color: NSColor
    let lineWidth: CGFloat
    var startPoint: CGPoint
    var endPoint: CGPoint
    var pathPoints: [CGPoint] = []
    var redactRects: [CGRect] = []
    var text: String = ""
    var stepNumber: Int = 1
}

@MainActor
final class ScreenshotOverlayWindow {
    private let capturedImage: CGImage
    private let screen: NSScreen
    private let mode: ScreenshotCaptureMode
    private let windowRects: [CGRect]
    private let isAIReady: Bool
    private let onCopy: (CGImage) -> Void
    private let onSave: (CGImage) -> Void
    private let onPin: (CGImage, NSRect) -> Void
    private let onOCR: (CGImage) -> Void
    private let onTranslate: (CGImage) -> Void
    private let onScrollCapture: ((CGRect, NSScreen) -> Void)?
    private let onRecordRegion: ((CGRect, NSScreen) -> Void)?
    private let onWatchTranslate: ((CGRect, NSScreen) -> Void)?
    private let onBeautify: ((CGImage) -> Void)?
    private let onVisionAI: ((CGImage) -> Void)?
    private let onOCRAI: ((CGImage, AIQuickActionKind) -> Void)?
    private let onCopyColorHex: (String) -> Void
    private let onCancel: () -> Void

    private var window: OverlayPanel?
    private var canvasView: ScreenshotCanvasView?

    init(
        capturedImage: CGImage,
        screen: NSScreen,
        mode: ScreenshotCaptureMode,
        windowRects: [CGRect],
        isAIReady: Bool = false,
        onCopy: @escaping (CGImage) -> Void,
        onSave: @escaping (CGImage) -> Void,
        onPin: @escaping (CGImage, NSRect) -> Void,
        onOCR: @escaping (CGImage) -> Void,
        onTranslate: @escaping (CGImage) -> Void,
        onScrollCapture: ((CGRect, NSScreen) -> Void)? = nil,
        onRecordRegion: ((CGRect, NSScreen) -> Void)? = nil,
        onWatchTranslate: ((CGRect, NSScreen) -> Void)? = nil,
        onBeautify: ((CGImage) -> Void)? = nil,
        onVisionAI: ((CGImage) -> Void)? = nil,
        onOCRAI: ((CGImage, AIQuickActionKind) -> Void)? = nil,
        onCopyColorHex: @escaping (String) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.capturedImage = capturedImage
        self.screen = screen
        self.mode = mode
        self.windowRects = windowRects
        self.isAIReady = isAIReady
        self.onCopy = onCopy
        self.onSave = onSave
        self.onPin = onPin
        self.onOCR = onOCR
        self.onTranslate = onTranslate
        self.onScrollCapture = onScrollCapture
        self.onRecordRegion = onRecordRegion
        self.onWatchTranslate = onWatchTranslate
        self.onBeautify = onBeautify
        self.onVisionAI = onVisionAI
        self.onOCRAI = onOCRAI
        self.onCopyColorHex = onCopyColorHex
        self.onCancel = onCancel
    }

    func showOverlay() {
        let panel = OverlayPanel(
            contentRect: screen.frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.level = .screenSaver
        panel.setFrame(screen.frame, display: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.acceptsMouseMovedEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let canvas = ScreenshotCanvasView(
            frame: NSRect(origin: .zero, size: screen.frame.size),
            capturedImage: capturedImage,
            screenFrame: screen.frame,
            mode: mode,
            windowRects: windowRects,
            isAIReady: isAIReady,
            onCopy: { [weak self] img in
                self?.closeOverlay()
                self?.onCopy(img)
            },
            onSave: { [weak self] img in
                self?.closeOverlay()
                self?.onSave(img)
            },
            onPin: { [weak self] img, rect in
                self?.closeOverlay()
                self?.onPin(img, rect)
            },
            onOCR: { [weak self] img in
                self?.closeOverlay()
                self?.onOCR(img)
            },
            onTranslate: { [weak self] img in
                self?.closeOverlay()
                self?.onTranslate(img)
            },
            onScrollCapture: onScrollCapture.map { cb in
                { [weak self] regionPoints in
                    guard let self else { return }
                    self.closeOverlay()
                    cb(regionPoints, self.screen)
                }
            },
            onRecordRegion: onRecordRegion.map { cb in
                { [weak self] regionPoints in
                    guard let self else { return }
                    self.closeOverlay()
                    cb(regionPoints, self.screen)
                }
            },
            onWatchTranslate: onWatchTranslate.map { cb in
                { [weak self] regionPoints in
                    guard let self else { return }
                    self.closeOverlay()
                    cb(regionPoints, self.screen)
                }
            },
            onBeautify: onBeautify.map { cb in
                { [weak self] img in
                    self?.closeOverlay()
                    cb(img)
                }
            },
            onVisionAI: onVisionAI.map { cb in
                { [weak self] img in
                    self?.closeOverlay()
                    cb(img)
                }
            },
            onOCRAI: onOCRAI.map { cb in
                { [weak self] img, action in
                    self?.closeOverlay()
                    cb(img, action)
                }
            },
            onCopyColorHex: { [weak self] hex in
                self?.closeOverlay()
                self?.onCopyColorHex(hex)
            },
            onCancel: { [weak self] in
                self?.closeOverlay()
                self?.onCancel()
            }
        )

        panel.contentView = canvas
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(canvas)
        NSApp.activate(ignoringOtherApps: true)

        self.window = panel
        self.canvasView = canvas
    }

    func closeOverlay() {
        canvasView?.cancelAutoRedact()
        window?.orderOut(nil)
        window = nil
        canvasView = nil
    }
}

private final class OverlayPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }

    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
        frameRect
    }
}

@MainActor
private final class ScreenshotCanvasView: NSView, NSTextFieldDelegate {
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    private let capturedImage: CGImage
    private let nsImage: NSImage
    private let screenFrame: CGRect
    private let initialMode: ScreenshotCaptureMode
    private var activeMode: ScreenshotCaptureMode
    private let windowRects: [CGRect]
    private let isAIReady: Bool
    private let onCopy: (CGImage) -> Void
    private let onSave: (CGImage) -> Void
    private let onPin: (CGImage, NSRect) -> Void
    private let onOCR: (CGImage) -> Void
    private let onTranslate: (CGImage) -> Void
    private let onScrollCapture: ((CGRect) -> Void)?
    private let onRecordRegion: ((CGRect) -> Void)?
    private let onWatchTranslate: ((CGRect) -> Void)?
    private let onBeautify: ((CGImage) -> Void)?
    private let onVisionAI: ((CGImage) -> Void)?
    private let onOCRAI: ((CGImage, AIQuickActionKind) -> Void)?
    private let onCopyColorHex: (String) -> Void
    private let onCancel: () -> Void

    private lazy var bitmapRep: NSBitmapImageRep = NSBitmapImageRep(cgImage: capturedImage)
    private lazy var pixelatedCGImage: CGImage? = {
        let scale = max(1.0, CGFloat(capturedImage.width) / max(1.0, bounds.width))
        let divisor = max(20, Int((16.0 * scale).rounded()))
        return Self.makePixelatedImage(from: capturedImage, blockDivisor: divisor)
    }()
    private var autoRedactTask: Task<Void, Never>?
    private var autoRedactGeneration: Int = 0

    private var cursorPoint: CGPoint?
    private var hoveredWindowRect: CGRect?
    private var selectionRect: CGRect?
    private var dragStart: CGPoint?
    private var dragMode: DragMode = .none
    private var initialRectAtDrag: CGRect = .zero

    private var activeTool: AnnotationTool = .none
    private var activeColor: NSColor = NSColor(srgbRed: 1.0, green: 0.23, blue: 0.19, alpha: 1.0)
    private var activeStrokeWidth: CGFloat = 3.5
    private var annotations: [DrawnAnnotation] = []
    private var redoStack: [DrawnAnnotation] = []
    private var activeAnnotation: DrawnAnnotation?

    private var inlineTextField: NSTextField?
    private var inlineTextPoint: CGPoint = .zero

    private var toolbarHost: NSHostingView<ScreenshotToolbarView>?
    private var modeSwitcherHost: NSHostingView<CaptureModeSwitcherView>?
    private let toolbarState = ScreenshotToolbarState()

    private var showsModeSwitcher: Bool {
        switch initialMode {
        case .interactive, .scrollCapture, .recordRegion, .watchTranslate:
            return true
        default:
            return false
        }
    }

    private enum DragMode {
        case none
        case creatingSelection
        case movingSelection
        case resizing(handle: ResizeHandle)
        case drawingAnnotation
    }

    private enum ResizeHandle: CaseIterable {
        case topLeft, top, topRight, right, bottomRight, bottom, bottomLeft, left
    }

    init(
        frame: NSRect,
        capturedImage: CGImage,
        screenFrame: CGRect,
        mode: ScreenshotCaptureMode,
        windowRects: [CGRect],
        isAIReady: Bool,
        onCopy: @escaping (CGImage) -> Void,
        onSave: @escaping (CGImage) -> Void,
        onPin: @escaping (CGImage, NSRect) -> Void,
        onOCR: @escaping (CGImage) -> Void,
        onTranslate: @escaping (CGImage) -> Void,
        onScrollCapture: ((CGRect) -> Void)?,
        onRecordRegion: ((CGRect) -> Void)?,
        onWatchTranslate: ((CGRect) -> Void)?,
        onBeautify: ((CGImage) -> Void)?,
        onVisionAI: ((CGImage) -> Void)?,
        onOCRAI: ((CGImage, AIQuickActionKind) -> Void)?,
        onCopyColorHex: @escaping (String) -> Void,
        onCancel: @escaping () -> Void
    ) {
        self.capturedImage = capturedImage
        self.nsImage = NSImage(cgImage: capturedImage, size: frame.size)
        self.screenFrame = screenFrame
        self.initialMode = mode
        self.activeMode = mode
        self.windowRects = windowRects
        self.isAIReady = isAIReady
        self.onCopy = onCopy
        self.onSave = onSave
        self.onPin = onPin
        self.onOCR = onOCR
        self.onTranslate = onTranslate
        self.onScrollCapture = onScrollCapture
        self.onRecordRegion = onRecordRegion
        self.onWatchTranslate = onWatchTranslate
        self.onBeautify = onBeautify
        self.onVisionAI = onVisionAI
        self.onOCRAI = onOCRAI
        self.onCopyColorHex = onCopyColorHex
        self.onCancel = onCancel
        super.init(frame: frame)

        toolbarState.isAIReady = isAIReady
        toolbarState.activeMode = mode
        toolbarState.hasScrollCapture = onScrollCapture != nil
        toolbarState.hasRecordRegion = onRecordRegion != nil
        toolbarState.hasWatchTranslate = onWatchTranslate != nil
        setupToolbar()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private static func makeCompatibleBitmapContext(
        width: Int,
        height: Int,
        preferredColorSpace: CGColorSpace?
    ) -> CGContext? {
        let fallbackSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let candidates = [preferredColorSpace, fallbackSpace]
        for case let space? in candidates {
            if let ctx = CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) {
                return ctx
            }
        }
        return nil
    }

    private static func makePixelatedImage(from source: CGImage, blockDivisor: Int) -> CGImage? {
        let smallW = max(24, source.width / blockDivisor)
        let smallH = max(24, source.height / blockDivisor)
        guard let ctx = makeCompatibleBitmapContext(
            width: smallW,
            height: smallH,
            preferredColorSpace: source.colorSpace
        ) else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(source, in: CGRect(x: 0, y: 0, width: smallW, height: smallH))
        return ctx.makeImage()
    }

    private func setupToolbar() {
        toolbarState.onSelectMode = { [weak self] newMode in
            guard let self else { return }
            self.commitInlineTextIfNeeded()
            self.activeMode = newMode
            self.toolbarState.activeMode = newMode
            if newMode != .interactive {
                self.activeTool = .none
                self.toolbarState.activeTool = .none
            }
            self.repositionToolbar()
            self.needsDisplay = true
            self.window?.makeFirstResponder(self)
        }
        toolbarState.onSelectTool = { [weak self] tool in
            guard let self else { return }
            self.commitInlineTextIfNeeded()
            self.activeTool = tool
            self.toolbarState.activeTool = tool
            self.repositionToolbar()
            self.window?.makeFirstResponder(self)
        }
        toolbarState.onSelectColor = { [weak self] color in
            guard let self else { return }
            self.activeColor = color
            self.toolbarState.activeColor = color
            self.inlineTextField?.textColor = color
            if self.inlineTextField == nil {
                self.window?.makeFirstResponder(self)
            }
        }
        toolbarState.onSelectWidth = { [weak self] width in
            guard let self else { return }
            self.activeStrokeWidth = width
            self.toolbarState.strokeWidth = width
            if self.inlineTextField == nil {
                self.window?.makeFirstResponder(self)
            }
        }
        toolbarState.onUndo = { [weak self] in
            guard let self else { return }
            self.undoAnnotation()
            if self.inlineTextField == nil {
                self.window?.makeFirstResponder(self)
            }
        }
        toolbarState.onRedo = { [weak self] in
            guard let self else { return }
            self.redoAnnotation()
            if self.inlineTextField == nil {
                self.window?.makeFirstResponder(self)
            }
        }
        toolbarState.onResetSelection = { [weak self] in
            guard let self else { return }
            self.resetSelectionToHover()
            self.window?.makeFirstResponder(self)
        }
        toolbarState.onCopy = { [weak self] in
            self?.commitInlineTextIfNeeded()
            self?.commitPrimaryAction()
        }
        toolbarState.onSave = { [weak self] in
            self?.commitInlineTextIfNeeded()
            self?.commitSave()
        }
        toolbarState.onPin = { [weak self] in
            self?.commitInlineTextIfNeeded()
            self?.commitPin()
        }
        toolbarState.onOCR = { [weak self] in
            self?.commitInlineTextIfNeeded()
            self?.commitOCR()
        }
        toolbarState.onTranslate = { [weak self] in
            self?.commitInlineTextIfNeeded()
            self?.commitTranslate()
        }
        toolbarState.onScrollCapture = { [weak self] in
            self?.commitInlineTextIfNeeded()
            self?.commitScrollCapture()
        }
        toolbarState.onRecordRegion = { [weak self] in
            self?.commitInlineTextIfNeeded()
            self?.commitRecordRegion()
        }
        toolbarState.onWatchTranslate = { [weak self] in
            self?.commitInlineTextIfNeeded()
            self?.commitWatchTranslate()
        }
        toolbarState.onAutoRedact = { [weak self] in
            self?.commitInlineTextIfNeeded()
            self?.performSmartAutoRedact()
            self?.window?.makeFirstResponder(self)
        }
        toolbarState.onBeautify = { [weak self] in
            self?.commitInlineTextIfNeeded()
            self?.commitBeautify()
        }
        toolbarState.onVisionAI = { [weak self] in
            self?.commitInlineTextIfNeeded()
            self?.commitVisionAI()
        }
        toolbarState.onOCRAI = { [weak self] action in
            self?.commitInlineTextIfNeeded()
            self?.commitOCRAI(action: action)
        }
        toolbarState.onCancel = { [weak self] in
            self?.onCancel()
        }

        let hosting = NSHostingView(rootView: ScreenshotToolbarView(state: toolbarState))
        hosting.isHidden = true
        addSubview(hosting)
        toolbarHost = hosting

        if showsModeSwitcher {
            let switcher = NSHostingView(rootView: CaptureModeSwitcherView(state: toolbarState))
            switcher.layoutSubtreeIfNeeded()
            let size = switcher.fittingSize
            let sx = max(12, (bounds.width - size.width) / 2)
            let sy = max(12, bounds.height - size.height - 26)
            switcher.frame = NSRect(origin: CGPoint(x: sx, y: sy), size: size)
            addSubview(switcher)
            modeSwitcherHost = switcher
        }
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .crosshair)
    }

    override func mouseMoved(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        cursorPoint = pt
        if selectionRect == nil {
            hoveredWindowRect = windowRects.first(where: { $0.contains(pt) })
        }
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)

        nsImage.draw(in: bounds)

        NSColor.black.withAlphaComponent(0.45).setFill()
        if let sel = normalizedSelection {
            let fullPath = NSBezierPath(rect: bounds)
            let holePath = NSBezierPath(rect: sel)
            fullPath.append(holePath.reversed)
            fullPath.fill()

            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(rect: sel).addClip()
            for item in annotations {
                drawAnnotation(item)
            }
            if let current = activeAnnotation {
                drawAnnotation(current)
            }
            NSGraphicsContext.restoreGraphicsState()

            NSColor.white.setStroke()
            let border = NSBezierPath(rect: sel.insetBy(dx: -0.5, dy: -0.5))
            border.lineWidth = 1.5
            border.stroke()

            for handleRect in handleRects(for: sel) {
                NSColor.white.setFill()
                NSBezierPath(ovalIn: handleRect).fill()
                NSColor.black.withAlphaComponent(0.4).setStroke()
                NSBezierPath(ovalIn: handleRect).stroke()
            }

            let sizeHint: String?
            switch activeMode {
            case .interactive where activeTool == .none:
                sizeHint = OmniL10n.loc(" · 双击复制")
            case .scrollCapture:
                sizeHint = OmniL10n.loc(" · ↩ 开始长截图")
            case .recordRegion:
                sizeHint = OmniL10n.loc(" · ↩ 开始录屏")
            case .watchTranslate:
                sizeHint = OmniL10n.loc(" · ↩ 持续翻译")
            default:
                sizeHint = nil
            }
            drawSizeBadge(for: sel, hintSuffix: sizeHint)
        } else if let winRect = hoveredWindowRect {
            let fullPath = NSBezierPath(rect: bounds)
            let holePath = NSBezierPath(rect: winRect)
            fullPath.append(holePath.reversed)
            fullPath.fill()

            NSColor.controlAccentColor.setStroke()
            let border = NSBezierPath(rect: winRect.insetBy(dx: 0.5, dy: 0.5))
            border.lineWidth = 2.0
            border.stroke()

            drawSizeBadge(for: winRect, hintSuffix: OmniL10n.loc(" · 单击截取窗口 / 拖拽框选"))
        } else {
            NSBezierPath(rect: bounds).fill()
            drawPromptBanner()
        }

        // Magnifier loupe while selecting or hovering before selection
        let shouldShowLoupe: Bool = {
            if let sel = normalizedSelection {
                if case .creatingSelection = dragMode { return true }
                if case .resizing = dragMode { return true }
                return sel.width < 2
            }
            return true
        }()
        if shouldShowLoupe, let pt = cursorPoint {
            drawMagnifierLoupe(at: pt)
        }
    }

    private var normalizedSelection: CGRect? {
        guard let r = selectionRect, r.width >= 2, r.height >= 2 else { return nil }
        return r.standardized
    }

    private func handlePoints(for sel: CGRect) -> [(ResizeHandle, CGPoint)] {
        [
            (.topLeft, CGPoint(x: sel.minX, y: sel.minY)),
            (.top, CGPoint(x: sel.midX, y: sel.minY)),
            (.topRight, CGPoint(x: sel.maxX, y: sel.minY)),
            (.right, CGPoint(x: sel.maxX, y: sel.midY)),
            (.bottomRight, CGPoint(x: sel.maxX, y: sel.maxY)),
            (.bottom, CGPoint(x: sel.midX, y: sel.maxY)),
            (.bottomLeft, CGPoint(x: sel.minX, y: sel.maxY)),
            (.left, CGPoint(x: sel.minX, y: sel.midY))
        ]
    }

    private func handleRects(for sel: CGRect) -> [CGRect] {
        let size: CGFloat = 7.5
        return handlePoints(for: sel).map {
            CGRect(x: $0.1.x - size / 2, y: $0.1.y - size / 2, width: size, height: size)
        }
    }

    private func hitTestHandle(_ point: CGPoint, in sel: CGRect) -> ResizeHandle? {
        for (handle, center) in handlePoints(for: sel) {
            let rect = CGRect(x: center.x - 8, y: center.y - 8, width: 16, height: 16)
            if rect.contains(point) { return handle }
        }
        return nil
    }

    private func drawPromptBanner() {
        let text: String
        switch activeMode {
        case .ocrOnly:
            text = OmniL10n.loc("拖拽框选或单击窗口识别文字 · 按 ESC 取消")
        case .ocrTranslate:
            text = OmniL10n.loc("拖拽框选区域或单击窗口截图直译 · 按 ESC 取消")
        case .ocrToAI:
            text = OmniL10n.loc("拖拽框选区域识别文字并发送给 AI · 按 ESC 取消")
        case .visionToAI:
            text = OmniL10n.loc("拖拽框选区域直接发图给多模态 AI 分析 · 按 ESC 取消")
        case .pipelineRegion:
            text = OmniL10n.loc("拖拽框选区域或单击窗口以继续动作链 · 按 ESC 取消")
        case .scrollCapture:
            text = OmniL10n.loc("拖拽框选长截图区域 · 选定后支持手动滚屏或自动滚屏 · 按 ESC 取消")
        case .recordRegion:
            text = OmniL10n.loc("拖拽框选区域开始录制 · 可微调选区后按 ↩ · 按 ESC 取消")
        case .watchTranslate:
            text = OmniL10n.loc("拖拽框选字幕或文本区域开始实时翻译 · 按 ESC 取消")
        case .interactive:
            text = OmniL10n.loc("拖拽框选区域或单击高亮窗口 · 按 C 取色 · ESC 取消")
        }
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13.5, weight: .medium),
            .foregroundColor: NSColor.white
        ]
        let attrStr = NSAttributedString(string: text, attributes: attrs)
        let strSize = attrStr.size()
        let boxRect = CGRect(
            x: bounds.midX - strSize.width / 2 - 16,
            y: 44,
            width: strSize.width + 32,
            height: strSize.height + 16
        )
        NSColor.black.withAlphaComponent(0.72).setFill()
        NSBezierPath(roundedRect: boxRect, xRadius: 10, yRadius: 10).fill()
        attrStr.draw(at: CGPoint(x: boxRect.minX + 16, y: boxRect.minY + 8))
    }

    private func drawSizeBadge(for sel: CGRect, hintSuffix: String? = nil) {
        let scaleX = CGFloat(capturedImage.width) / bounds.width
        let scaleY = CGFloat(capturedImage.height) / bounds.height
        let pxW = Int((sel.width * scaleX).rounded())
        let pxH = Int((sel.height * scaleY).rounded())
        let label = "\(pxW) × \(pxH)" + (hintSuffix ?? "")
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 11.5, weight: .semibold),
            .foregroundColor: NSColor.white
        ]
        let attrStr = NSAttributedString(string: label, attributes: attrs)
        let size = attrStr.size()
        let pillY = sel.minY >= 30 ? sel.minY - 27 : sel.minY + 8
        let pillX = min(max(8, sel.minX), max(8, bounds.width - size.width - 22))
        let pill = CGRect(x: pillX, y: pillY, width: size.width + 14, height: size.height + 6)
        NSColor.black.withAlphaComponent(0.76).setFill()
        NSBezierPath(roundedRect: pill, xRadius: 6, yRadius: 6).fill()
        attrStr.draw(at: CGPoint(x: pill.minX + 7, y: pill.minY + 3))
    }

    private func sampledPixelHex(at point: CGPoint) -> (pxX: Int, pxY: Int, hex: String) {
        let scaleX = CGFloat(capturedImage.width) / bounds.width
        let scaleY = CGFloat(capturedImage.height) / bounds.height
        let pxX = max(0, min(capturedImage.width - 1, Int((point.x * scaleX).rounded())))
        let pxY = max(0, min(capturedImage.height - 1, Int((point.y * scaleY).rounded())))

        if let color = bitmapRep.colorAt(x: pxX, y: pxY)?.usingColorSpace(.sRGB) {
            let r = Int((color.redComponent * 255).rounded())
            let g = Int((color.greenComponent * 255).rounded())
            let b = Int((color.blueComponent * 255).rounded())
            return (pxX, pxY, String(format: "#%02X%02X%02X", r, g, b))
        }
        return (pxX, pxY, "#000000")
    }

    private func drawMagnifierLoupe(at pt: CGPoint) {
        let loupeSize: CGFloat = 104
        let footerH: CGFloat = 24
        let totalW = loupeSize
        let totalH = loupeSize + footerH
        var lx = pt.x + 22
        var ly = pt.y + 22
        if lx + totalW > bounds.width - 12 { lx = pt.x - totalW - 22 }
        if ly + totalH > bounds.height - 12 { ly = pt.y - totalH - 22 }

        let info = sampledPixelHex(at: pt)
        let patchRadius = 7
        let cropRect = CGRect(
            x: max(0, min(capturedImage.width - 15, info.pxX - patchRadius)),
            y: max(0, min(capturedImage.height - 15, info.pxY - patchRadius)),
            width: 15,
            height: 15
        )
        guard let patch = capturedImage.cropping(to: cropRect),
              let cgCtx = NSGraphicsContext.current?.cgContext else { return }

        let outerRect = CGRect(x: lx, y: ly, width: totalW, height: totalH)
        let previewRect = CGRect(x: lx, y: ly, width: loupeSize, height: loupeSize)

        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(roundedRect: outerRect, xRadius: 10, yRadius: 10).addClip()

        cgCtx.saveGState()
        cgCtx.interpolationQuality = .none
        // Unflip vertically inside flipped NSView when calling cgCtx.draw(patch)
        cgCtx.translateBy(x: previewRect.minX, y: previewRect.maxY)
        cgCtx.scaleBy(x: 1, y: -1)
        cgCtx.draw(patch, in: CGRect(x: 0, y: 0, width: loupeSize, height: loupeSize))
        cgCtx.restoreGState()

        // Crosshair over center pixel
        let centerPixelSize = loupeSize / 15.0
        let cx = previewRect.midX - centerPixelSize / 2
        let cy = previewRect.midY - centerPixelSize / 2
        NSColor.controlAccentColor.setStroke()
        let pixelBox = NSBezierPath(rect: CGRect(x: cx, y: cy, width: centerPixelSize, height: centerPixelSize))
        pixelBox.lineWidth = 1.5
        pixelBox.stroke()

        // Footer bar with pixel coords + HEX
        NSColor.black.withAlphaComponent(0.84).setFill()
        NSBezierPath(rect: CGRect(x: lx, y: ly + loupeSize, width: totalW, height: footerH)).fill()
        let label = "\(info.pxX),\(info.pxY) \(info.hex)"
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 10, weight: .semibold),
            .foregroundColor: NSColor.white
        ]
        let str = NSAttributedString(string: label, attributes: attrs)
        let sz = str.size()
        str.draw(at: CGPoint(x: lx + (totalW - sz.width) / 2, y: ly + loupeSize + (footerH - sz.height) / 2))

        NSGraphicsContext.restoreGraphicsState()

        NSColor.white.withAlphaComponent(0.85).setStroke()
        let ring = NSBezierPath(roundedRect: outerRect, xRadius: 10, yRadius: 10)
        ring.lineWidth = 1.2
        ring.stroke()
    }

    // MARK: - Mouse Events

    override func mouseDown(with event: NSEvent) {
        if inlineTextField != nil {
            commitInlineTextIfNeeded()
            return
        }

        let pt = convert(event.locationInWindow, from: nil)
        cursorPoint = pt
        dragStart = pt

        if let sel = normalizedSelection {
            if event.clickCount == 2 && activeTool == .none && sel.contains(pt) {
                commitPrimaryAction()
                return
            }

            if activeTool != .none && sel.contains(pt) {
                if activeTool == .text {
                    beginInlineTextInput(at: pt)
                    dragMode = .none
                    return
                }
                if activeTool == .stepStamp {
                    let nextNumber = annotations.filter { $0.tool == .stepStamp }.count + 1
                    let stamp = DrawnAnnotation(
                        tool: .stepStamp,
                        color: activeColor,
                        lineWidth: activeStrokeWidth,
                        startPoint: pt,
                        endPoint: pt,
                        stepNumber: nextNumber
                    )
                    annotations.append(stamp)
                    redoStack.removeAll()
                    toolbarState.canUndo = true
                    toolbarState.canRedo = false
                    dragMode = .none
                    needsDisplay = true
                    return
                }
                dragMode = .drawingAnnotation
                let width: CGFloat
                switch activeTool {
                case .mosaic: width = 16
                case .highlighter: width = activeStrokeWidth * 5.0
                default: width = activeStrokeWidth
                }
                activeAnnotation = DrawnAnnotation(
                    tool: activeTool,
                    color: activeColor,
                    lineWidth: width,
                    startPoint: pt,
                    endPoint: pt,
                    pathPoints: [pt]
                )
                return
            }

            if let handle = hitTestHandle(pt, in: sel) {
                cancelAutoRedact()
                dragMode = .resizing(handle: handle)
                initialRectAtDrag = sel
                toolbarHost?.isHidden = true
                return
            }

            if sel.contains(pt) && activeTool == .none {
                cancelAutoRedact()
                dragMode = .movingSelection
                initialRectAtDrag = sel
                toolbarHost?.isHidden = true
                return
            }
        }

        // Protect completed annotations from accidental outside misclicks (press R or Undo to re-crop)
        if !annotations.isEmpty {
            return
        }

        cancelAutoRedact()
        annotations.removeAll()
        redoStack.removeAll()
        toolbarState.canUndo = false
        toolbarState.canRedo = false
        activeTool = .none
        toolbarState.activeTool = .none
        selectionRect = CGRect(origin: pt, size: .zero)
        dragMode = .creatingSelection
        toolbarHost?.isHidden = true
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        let rawPt = convert(event.locationInWindow, from: nil)
        let pt = CGPoint(
            x: max(0, min(bounds.width, rawPt.x)),
            y: max(0, min(bounds.height, rawPt.y))
        )
        cursorPoint = pt
        guard let start = dragStart else { return }
        let clampedStart = CGPoint(
            x: max(0, min(bounds.width, start.x)),
            y: max(0, min(bounds.height, start.y))
        )

        switch dragMode {
        case .creatingSelection:
            selectionRect = CGRect(
                x: min(clampedStart.x, pt.x),
                y: min(clampedStart.y, pt.y),
                width: abs(pt.x - clampedStart.x),
                height: abs(pt.y - clampedStart.y)
            )
        case .movingSelection:
            let dx = pt.x - start.x
            let dy = pt.y - start.y
            var moved = initialRectAtDrag.offsetBy(dx: dx, dy: dy)
            moved.origin.x = max(0, min(bounds.width - moved.width, moved.origin.x))
            moved.origin.y = max(0, min(bounds.height - moved.height, moved.origin.y))
            selectionRect = moved
        case .resizing(let handle):
            var r = initialRectAtDrag
            let minX = r.minX, maxX = r.maxX, minY = r.minY, maxY = r.maxY
            switch handle {
            case .topLeft:
                r = CGRect(x: min(pt.x, maxX - 10), y: min(pt.y, maxY - 10), width: max(10, maxX - min(pt.x, maxX - 10)), height: max(10, maxY - min(pt.y, maxY - 10)))
            case .top:
                r = CGRect(x: minX, y: min(pt.y, maxY - 10), width: r.width, height: max(10, maxY - min(pt.y, maxY - 10)))
            case .topRight:
                r = CGRect(x: minX, y: min(pt.y, maxY - 10), width: max(10, pt.x - minX), height: max(10, maxY - min(pt.y, maxY - 10)))
            case .right:
                r = CGRect(x: minX, y: minY, width: max(10, pt.x - minX), height: r.height)
            case .bottomRight:
                r = CGRect(x: minX, y: minY, width: max(10, pt.x - minX), height: max(10, pt.y - minY))
            case .bottom:
                r = CGRect(x: minX, y: minY, width: r.width, height: max(10, pt.y - minY))
            case .bottomLeft:
                r = CGRect(x: min(pt.x, maxX - 10), y: minY, width: max(10, maxX - min(pt.x, maxX - 10)), height: max(10, pt.y - minY))
            case .left:
                r = CGRect(x: min(pt.x, maxX - 10), y: minY, width: max(10, maxX - min(pt.x, maxX - 10)), height: r.height)
            }
            selectionRect = r
        case .drawingAnnotation:
            activeAnnotation?.endPoint = pt
            if activeAnnotation?.tool == .pen || activeAnnotation?.tool == .highlighter || activeAnnotation?.tool == .mosaic {
                activeAnnotation?.pathPoints.append(pt)
            }
        case .none:
            break
        }

        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        switch dragMode {
        case .drawingAnnotation:
            if let item = activeAnnotation {
                annotations.append(item)
                redoStack.removeAll()
                toolbarState.canUndo = !annotations.isEmpty
                toolbarState.canRedo = false
                activeAnnotation = nil
            }
        case .creatingSelection:
            if let start = dragStart, hypot(pt.x - start.x, pt.y - start.y) < 5 {
                if let winRect = hoveredWindowRect {
                    selectionRect = winRect
                } else {
                    selectionRect = nil
                }
            }
            if activeMode == .pipelineRegion {
                if let sel = normalizedSelection, sel.width >= 10, sel.height >= 10 {
                    dragMode = .none
                    commitCopy()
                } else {
                    selectionRect = nil
                    dragMode = .none
                    toolbarHost?.isHidden = true
                    needsDisplay = true
                }
                return
            } else if (activeMode == .ocrOnly || activeMode == .ocrToAI || activeMode == .visionToAI), let sel = normalizedSelection, sel.width >= 10, sel.height >= 10 {
                dragMode = .none
                commitOCR()
                return
            } else if activeMode == .ocrTranslate, let sel = normalizedSelection, sel.width >= 10, sel.height >= 10 {
                dragMode = .none
                commitTranslate()
                return
            }
        case .movingSelection, .resizing:
            if activeMode == .pipelineRegion {
                if let sel = normalizedSelection, sel.width >= 10, sel.height >= 10 {
                    dragMode = .none
                    commitCopy()
                } else {
                    selectionRect = nil
                    dragMode = .none
                    toolbarHost?.isHidden = true
                    needsDisplay = true
                }
                return
            } else if (activeMode == .ocrOnly || activeMode == .ocrToAI || activeMode == .visionToAI), let sel = normalizedSelection, sel.width >= 10, sel.height >= 10 {
                dragMode = .none
                commitOCR()
                return
            } else if activeMode == .ocrTranslate, let sel = normalizedSelection, sel.width >= 10, sel.height >= 10 {
                dragMode = .none
                commitTranslate()
                return
            }
        case .none:
            break
        }

        dragMode = .none
        repositionToolbar()
        needsDisplay = true
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if inlineTextField != nil {
            return super.performKeyEquivalent(with: event)
        }
        let cmd = event.modifierFlags.contains(.command)
        let shift = event.modifierFlags.contains(.shift)
        let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""
        if cmd && shift && chars == "z" && activeMode != .pipelineRegion {
            redoAnnotation()
            return true
        }
        if cmd && chars == "z" && activeMode != .pipelineRegion {
            undoAnnotation()
            return true
        }
        if cmd && chars == "s" && activeMode == .interactive {
            commitSave()
            return true
        }
        if cmd && chars == "c" && normalizedSelection != nil && activeMode == .interactive {
            commitCopy()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override func keyDown(with event: NSEvent) {
        if inlineTextField != nil {
            super.keyDown(with: event)
            return
        }
        if event.keyCode == 53 { // Esc
            onCancel()
            return
        }
        if event.keyCode == 36 || event.keyCode == 76 { // Enter
            if selectionRect == nil, let hoveredWindowRect {
                selectionRect = hoveredWindowRect
            }
            commitPrimaryAction()
            return
        }
        let cmd = event.modifierFlags.contains(.command)
        let shift = event.modifierFlags.contains(.shift)
        let opt = event.modifierFlags.contains(.option)
        let ctrl = event.modifierFlags.contains(.control)
        let plainKey = !cmd && !opt && !ctrl
        let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""
        if cmd && shift && chars == "z" && activeMode == .interactive {
            redoAnnotation()
        } else if cmd && chars == "z" && activeMode == .interactive {
            undoAnnotation()
        } else if cmd && chars == "s" && activeMode == .interactive {
            commitSave()
        } else if cmd && chars == "c" && normalizedSelection != nil && activeMode == .interactive {
            commitCopy()
        } else if plainKey && chars == "r" && activeMode != .pipelineRegion {
            resetSelectionToHover()
        } else if activeMode == .pipelineRegion {
            return
        } else if plainKey && chars == "p" {
            commitPin()
        } else if plainKey && chars == "o" {
            commitOCR()
        } else if plainKey && chars == "t" {
            commitTranslate()
        } else if plainKey && chars == "l" && normalizedSelection != nil {
            commitScrollCapture()
        } else if plainKey && chars == "m" && normalizedSelection != nil && activeMode == .interactive {
            performSmartAutoRedact()
        } else if plainKey && chars == "b" && normalizedSelection != nil {
            commitBeautify()
        } else if plainKey && chars == "a" && isAIReady && normalizedSelection != nil {
            commitVisionAI()
        } else if plainKey && chars == "c" && selectionRect == nil, let pt = cursorPoint {
            let info = sampledPixelHex(at: pt)
            onCopyColorHex(info.hex)
        }
    }

    private func resetSelectionToHover() {
        cancelAutoRedact()
        annotations.removeAll()
        redoStack.removeAll()
        toolbarState.canUndo = false
        toolbarState.canRedo = false
        activeTool = .none
        toolbarState.activeTool = .none
        selectionRect = nil
        toolbarHost?.isHidden = true
        needsDisplay = true
    }

    private func undoAnnotation() {
        guard let last = annotations.popLast() else { return }
        redoStack.append(last)
        toolbarState.canUndo = !annotations.isEmpty
        toolbarState.canRedo = !redoStack.isEmpty
        needsDisplay = true
    }

    private func redoAnnotation() {
        guard let item = redoStack.popLast() else { return }
        annotations.append(item)
        toolbarState.canUndo = !annotations.isEmpty
        toolbarState.canRedo = !redoStack.isEmpty
        needsDisplay = true
    }

    // MARK: - Inline Text Annotation (No NSAlert)

    private func beginInlineTextInput(at point: CGPoint) {
        commitInlineTextIfNeeded()
        inlineTextPoint = point

        let fieldWidth = max(140, min(320, (normalizedSelection?.maxX ?? bounds.width) - point.x - 10))
        let tf = NSTextField(frame: NSRect(x: point.x - 4, y: point.y - 12, width: fieldWidth, height: 30))
        tf.placeholderString = OmniL10n.loc("输入文字，按 ↩ 完成")
        tf.font = NSFont.systemFont(ofSize: 18, weight: .bold)
        tf.textColor = activeColor
        tf.isBordered = false
        tf.drawsBackground = true
        tf.backgroundColor = NSColor.black.withAlphaComponent(0.58)
        tf.focusRingType = .none
        tf.wantsLayer = true
        tf.layer?.cornerRadius = 6
        tf.layer?.borderWidth = 1
        tf.layer?.borderColor = activeColor.withAlphaComponent(0.75).cgColor
        tf.delegate = self

        addSubview(tf)
        inlineTextField = tf
        window?.makeFirstResponder(tf)
    }

    private func commitInlineTextIfNeeded() {
        guard let tf = inlineTextField else { return }
        inlineTextField = nil
        tf.delegate = nil
        let value = tf.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        tf.removeFromSuperview()
        window?.makeFirstResponder(self)

        if !value.isEmpty {
            var item = DrawnAnnotation(
                tool: .text,
                color: activeColor,
                lineWidth: 18,
                startPoint: inlineTextPoint,
                endPoint: inlineTextPoint
            )
            item.text = value
            annotations.append(item)
            redoStack.removeAll()
            toolbarState.canUndo = true
            toolbarState.canRedo = false
            needsDisplay = true
        }
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        if commandSelector == #selector(NSResponder.insertNewline(_:)) {
            commitInlineTextIfNeeded()
            return true
        }
        if commandSelector == #selector(NSResponder.cancelOperation(_:)) {
            if let tf = inlineTextField {
                inlineTextField = nil
                tf.delegate = nil
                tf.removeFromSuperview()
            }
            window?.makeFirstResponder(self)
            return true
        }
        return false
    }

    func controlTextDidEndEditing(_ obj: Notification) {
        commitInlineTextIfNeeded()
    }

    private func repositionToolbar() {
        guard let toolbarHost, let sel = normalizedSelection else {
            toolbarHost?.isHidden = true
            return
        }
        toolbarState.compactLabels = false
        toolbarHost.layoutSubtreeIfNeeded()
        var size = toolbarHost.fittingSize
        if size.width > bounds.width - 24 {
            toolbarState.compactLabels = true
            toolbarHost.layoutSubtreeIfNeeded()
            size = toolbarHost.fittingSize
        }
        let maxBottomY: CGFloat = {
            if let switcher = modeSwitcherHost, !switcher.isHidden {
                return switcher.frame.minY - 12
            }
            return bounds.height - 12
        }()
        var x = sel.maxX - size.width
        x = max(12, min(bounds.width - size.width - 12, x))
        var y = sel.maxY + 10
        if y + size.height > maxBottomY {
            let aboveY = sel.minY - size.height - 10
            if aboveY >= 12 {
                y = aboveY
            } else {
                y = max(12, maxBottomY - size.height)
            }
        }
        toolbarHost.frame = NSRect(origin: CGPoint(x: x, y: y), size: size)
        toolbarHost.isHidden = false
    }

    // MARK: - Annotation Drawing

    private func drawAnnotation(_ item: DrawnAnnotation) {
        switch item.tool {
        case .none:
            break
        case .rectangle:
            let r = CGRect(
                x: min(item.startPoint.x, item.endPoint.x),
                y: min(item.startPoint.y, item.endPoint.y),
                width: abs(item.endPoint.x - item.startPoint.x),
                height: abs(item.endPoint.y - item.startPoint.y)
            )
            item.color.setStroke()
            let path = NSBezierPath(rect: r)
            path.lineWidth = item.lineWidth
            path.stroke()
        case .ellipse:
            let r = CGRect(
                x: min(item.startPoint.x, item.endPoint.x),
                y: min(item.startPoint.y, item.endPoint.y),
                width: abs(item.endPoint.x - item.startPoint.x),
                height: abs(item.endPoint.y - item.startPoint.y)
            )
            item.color.setStroke()
            let path = NSBezierPath(ovalIn: r)
            path.lineWidth = item.lineWidth
            path.stroke()
        case .arrow:
            drawArrow(from: item.startPoint, to: item.endPoint, color: item.color, lineWidth: item.lineWidth)
        case .pen:
            guard item.pathPoints.count >= 2 else { return }
            item.color.setStroke()
            let path = NSBezierPath()
            path.lineWidth = item.lineWidth
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            path.move(to: item.pathPoints[0])
            for pt in item.pathPoints.dropFirst() { path.line(to: pt) }
            path.stroke()
        case .highlighter:
            guard item.pathPoints.count >= 2 else { return }
            item.color.withAlphaComponent(0.38).setStroke()
            let path = NSBezierPath()
            path.lineWidth = item.lineWidth
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            path.move(to: item.pathPoints[0])
            for pt in item.pathPoints.dropFirst() { path.line(to: pt) }
            path.stroke()
        case .stepStamp:
            let diameter: CGFloat = 26
            let circleRect = CGRect(
                x: item.startPoint.x - diameter / 2,
                y: item.startPoint.y - diameter / 2,
                width: diameter,
                height: diameter
            )
            item.color.setFill()
            NSBezierPath(ovalIn: circleRect).fill()
            NSColor.white.setStroke()
            let ring = NSBezierPath(ovalIn: circleRect)
            ring.lineWidth = 1.5
            ring.stroke()

            let label = "\(item.stepNumber)"
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 13, weight: .bold),
                .foregroundColor: NSColor.white
            ]
            let attrStr = NSAttributedString(string: label, attributes: attrs)
            let sz = attrStr.size()
            attrStr.draw(at: CGPoint(x: circleRect.midX - sz.width / 2, y: circleRect.midY - sz.height / 2))
        case .mosaic:
            drawMosaicBlocks(points: item.pathPoints)
        case .redactRect:
            drawRedactionRects(item.redactRects)
        case .text:
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 18, weight: .bold),
                .foregroundColor: item.color
            ]
            NSAttributedString(string: item.text, attributes: attrs).draw(at: item.startPoint)
        }
    }

    private func drawArrow(from start: CGPoint, to end: CGPoint, color: NSColor, lineWidth: CGFloat) {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let length = hypot(dx, dy)
        guard length > 4 else { return }

        color.setStroke()
        color.setFill()

        let shaft = NSBezierPath()
        shaft.lineWidth = lineWidth
        shaft.lineCapStyle = .round
        shaft.move(to: start)
        shaft.line(to: end)
        shaft.stroke()

        let angle = atan2(dy, dx)
        let headLen: CGFloat = 14 + lineWidth
        let spread: CGFloat = .pi / 6
        let p1 = CGPoint(x: end.x - headLen * cos(angle - spread), y: end.y - headLen * sin(angle - spread))
        let p2 = CGPoint(x: end.x - headLen * cos(angle + spread), y: end.y - headLen * sin(angle + spread))

        let head = NSBezierPath()
        head.move(to: end)
        head.line(to: p1)
        head.line(to: p2)
        head.close()
        head.fill()
    }

    private func drawMosaicBlocks(points: [CGPoint]) {
        guard let pixelImg = pixelatedCGImage, let cgCtx = NSGraphicsContext.current?.cgContext else {
            return
        }
        let blockSize: CGFloat = 12
        var visited = Set<String>()
        let clipPath = NSBezierPath()
        for pt in points {
            let gx = floor(pt.x / blockSize) * blockSize
            let gy = floor(pt.y / blockSize) * blockSize
            for ox in [-blockSize, 0, blockSize] {
                for oy in [-blockSize, 0, blockSize] {
                    let bx = gx + ox
                    let by = gy + oy
                    let key = "\(Int(bx))_\(Int(by))"
                    if visited.insert(key).inserted {
                        clipPath.appendRect(CGRect(x: bx, y: by, width: blockSize, height: blockSize))
                    }
                }
            }
        }
        guard !visited.isEmpty else { return }

        NSGraphicsContext.saveGraphicsState()
        clipPath.addClip()
        cgCtx.saveGState()
        cgCtx.interpolationQuality = .none
        cgCtx.translateBy(x: 0, y: bounds.height)
        cgCtx.scaleBy(x: 1, y: -1)
        cgCtx.draw(pixelImg, in: CGRect(x: 0, y: 0, width: bounds.width, height: bounds.height))
        cgCtx.restoreGState()
        NSGraphicsContext.restoreGraphicsState()
    }

    private func drawRedactionRects(_ rects: [CGRect]) {
        guard !rects.isEmpty,
              let pixelImg = pixelatedCGImage,
              let cgCtx = NSGraphicsContext.current?.cgContext else {
            return
        }
        let clipPath = NSBezierPath()
        for r in rects {
            clipPath.appendRoundedRect(r, xRadius: 3, yRadius: 3)
        }
        NSGraphicsContext.saveGraphicsState()
        clipPath.addClip()
        cgCtx.saveGState()
        cgCtx.interpolationQuality = .none
        cgCtx.translateBy(x: 0, y: bounds.height)
        cgCtx.scaleBy(x: 1, y: -1)
        cgCtx.draw(pixelImg, in: CGRect(x: 0, y: 0, width: bounds.width, height: bounds.height))
        cgCtx.restoreGState()
        NSGraphicsContext.restoreGraphicsState()
    }

    func cancelAutoRedact() {
        autoRedactGeneration &+= 1
        autoRedactTask?.cancel()
        autoRedactTask = nil
        toolbarState.isAutoRedacting = false
    }

    private func guardNotAutoRedacting() -> Bool {
        guard !toolbarState.isAutoRedacting else {
            ToastHUDController.shared.show(
                message: OmniL10n.loc("正在识别敏感信息，请稍候…"),
                symbol: "eye.slash",
                accent: .orange
            )
            return false
        }
        return true
    }

    private func performSmartAutoRedact() {
        guard !toolbarState.isAutoRedacting, let sel = normalizedSelection else { return }
        let scaleX = CGFloat(capturedImage.width) / bounds.width
        let scaleY = CGFloat(capturedImage.height) / bounds.height
        let cropRect = CGRect(
            x: (sel.minX * scaleX).rounded(),
            y: (sel.minY * scaleY).rounded(),
            width: max(1, (sel.width * scaleX).rounded()),
            height: max(1, (sel.height * scaleY).rounded())
        )
        guard let cropped = capturedImage.cropping(to: cropRect) else { return }

        autoRedactGeneration &+= 1
        let gen = autoRedactGeneration
        toolbarState.isAutoRedacting = true
        autoRedactTask?.cancel()
        autoRedactTask = Task { [weak self] in
            let detectedRects: [CGRect] = await Task.detached(priority: .userInitiated) {
                let request = VNRecognizeTextRequest()
                request.recognitionLevel = .accurate
                request.recognitionLanguages = ["zh-Hans", "zh-Hant", "en-US"]
                request.usesLanguageCorrection = false
                let handler = VNImageRequestHandler(cgImage: cropped, options: [:])
                try? handler.perform([request])
                guard let observations = request.results else { return [] }

                var boxes: [CGRect] = []
                for obs in observations {
                    guard let top = obs.topCandidates(1).first else { continue }
                    let matches = SensitiveDataDetector.detect(in: top.string)
                    for match in matches {
                        if let boxObs = try? top.boundingBox(for: match.range) {
                            let vb = boxObs.boundingBox
                            let rawRect = CGRect(
                                x: sel.minX + vb.minX * sel.width,
                                y: sel.minY + (1.0 - vb.maxY) * sel.height,
                                width: vb.width * sel.width,
                                height: vb.height * sel.height
                            )
                            let padded = rawRect.insetBy(dx: -3, dy: -2).intersection(sel)
                            if !padded.isNull && padded.width >= 4 && padded.height >= 4 {
                                boxes.append(padded)
                            }
                        }
                    }
                }
                return boxes
            }.value

            guard let self else { return }
            if self.autoRedactGeneration == gen {
                self.autoRedactTask = nil
                self.toolbarState.isAutoRedacting = false
            }
            guard !Task.isCancelled, self.autoRedactGeneration == gen, self.window?.isVisible == true, self.normalizedSelection == sel else {
                return
            }
            guard !detectedRects.isEmpty else {
                ToastHUDController.shared.show(
                    message: OmniL10n.loc("未检测到敏感信息（API Key / 手机号 / 邮箱 / IP）"),
                    symbol: "checkmark.shield",
                    accent: .secondary
                )
                return
            }

            var item = DrawnAnnotation(
                tool: .redactRect,
                color: self.activeColor,
                lineWidth: 12,
                startPoint: .zero,
                endPoint: .zero
            )
            item.redactRects = detectedRects
            // Replace any previous auto-redact batch so pressing M twice doesn't create duplicate undo entries
            self.annotations.removeAll { $0.tool == .redactRect }
            self.annotations.append(item)
            self.redoStack.removeAll()
            self.toolbarState.canUndo = true
            self.toolbarState.canRedo = false
            self.needsDisplay = true
            ToastHUDController.shared.show(
                message: OmniL10n.locf("已自动打码 %@ 处敏感信息（⌘Z 可撤销）", "\(detectedRects.count)"),
                symbol: "eye.slash.fill",
                accent: .green
            )
        }
    }

    // MARK: - Export & Actions

    private func renderFinalCroppedImage() -> CGImage? {
        guard let sel = normalizedSelection else { return nil }
        let scaleX = CGFloat(capturedImage.width) / bounds.width
        let scaleY = CGFloat(capturedImage.height) / bounds.height

        let cropRect = CGRect(
            x: (sel.minX * scaleX).rounded(),
            y: (sel.minY * scaleY).rounded(),
            width: max(1, (sel.width * scaleX).rounded()),
            height: max(1, (sel.height * scaleY).rounded())
        )

        guard let cropped = capturedImage.cropping(to: cropRect) else { return nil }
        guard !annotations.isEmpty else { return cropped }

        let width = cropped.width
        let height = cropped.height
        guard let ctx = Self.makeCompatibleBitmapContext(
            width: width,
            height: height,
            preferredColorSpace: cropped.colorSpace
        ) else {
            return cropped
        }

        ctx.draw(cropped, in: CGRect(x: 0, y: 0, width: width, height: height))

        ctx.translateBy(x: 0, y: CGFloat(height))
        ctx.scaleBy(x: scaleX, y: -scaleY)
        ctx.translateBy(x: -sel.minX, y: -sel.minY)

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
        for item in annotations {
            drawAnnotation(item)
        }
        NSGraphicsContext.restoreGraphicsState()

        return ctx.makeImage() ?? cropped
    }

    private func commitPrimaryAction() {
        switch activeMode {
        case .scrollCapture:
            commitScrollCapture()
        case .recordRegion:
            commitRecordRegion()
        case .watchTranslate:
            commitWatchTranslate()
        default:
            commitCopy()
        }
    }

    private func selectionRegionInScreenPoints() -> CGRect? {
        guard let sel = normalizedSelection else { return nil }
        return CGRect(
            x: sel.minX,
            y: screenFrame.height - sel.maxY,
            width: sel.width,
            height: sel.height
        )
    }

    private func commitCopy() {
        guard guardNotAutoRedacting(), let img = renderFinalCroppedImage() else { return }
        onCopy(img)
    }

    private func commitSave() {
        guard guardNotAutoRedacting(), let img = renderFinalCroppedImage() else { return }
        onSave(img)
    }

    private func commitPin() {
        guard guardNotAutoRedacting(), let img = renderFinalCroppedImage(), let sel = normalizedSelection else { return }
        let appKitRect = NSRect(
            x: screenFrame.minX + sel.minX,
            y: screenFrame.maxY - sel.maxY,
            width: sel.width,
            height: sel.height
        )
        onPin(img, appKitRect)
    }

    private func commitOCR() {
        guard guardNotAutoRedacting(), let img = renderFinalCroppedImage() else { return }
        onOCR(img)
    }

    private func commitTranslate() {
        guard guardNotAutoRedacting(), let img = renderFinalCroppedImage() else { return }
        onTranslate(img)
    }

    private func commitScrollCapture() {
        guard let regionPoints = selectionRegionInScreenPoints() else { return }
        onScrollCapture?(regionPoints)
    }

    private func commitRecordRegion() {
        guard let regionPoints = selectionRegionInScreenPoints() else { return }
        onRecordRegion?(regionPoints)
    }

    private func commitWatchTranslate() {
        guard let regionPoints = selectionRegionInScreenPoints() else { return }
        onWatchTranslate?(regionPoints)
    }

    private func commitBeautify() {
        guard guardNotAutoRedacting(), let img = renderFinalCroppedImage(), let onBeautify else { return }
        onBeautify(img)
    }

    private func commitVisionAI() {
        guard guardNotAutoRedacting(), let img = renderFinalCroppedImage(), let onVisionAI else { return }
        onVisionAI(img)
    }

    private func commitOCRAI(action: AIQuickActionKind) {
        guard guardNotAutoRedacting(), let img = renderFinalCroppedImage(), let onOCRAI else { return }
        onOCRAI(img, action)
    }
}

@Observable
@MainActor
private final class ScreenshotToolbarState {
    var activeMode: ScreenshotCaptureMode = .interactive
    var hasScrollCapture: Bool = false
    var hasRecordRegion: Bool = false
    var hasWatchTranslate: Bool = false
    var activeTool: AnnotationTool = .none
    var activeColor: NSColor = NSColor(srgbRed: 1.0, green: 0.23, blue: 0.19, alpha: 1.0)
    var strokeWidth: CGFloat = 3.5
    var canUndo: Bool = false
    var canRedo: Bool = false
    var isAIReady: Bool = false
    var isAutoRedacting: Bool = false
    var compactLabels: Bool = false

    var onSelectMode: ((ScreenshotCaptureMode) -> Void)?
    var onSelectTool: ((AnnotationTool) -> Void)?
    var onSelectColor: ((NSColor) -> Void)?
    var onSelectWidth: ((CGFloat) -> Void)?
    var onUndo: (() -> Void)?
    var onRedo: (() -> Void)?
    var onResetSelection: (() -> Void)?
    var onCopy: (() -> Void)?
    var onSave: (() -> Void)?
    var onPin: (() -> Void)?
    var onOCR: (() -> Void)?
    var onTranslate: (() -> Void)?
    var onScrollCapture: (() -> Void)?
    var onRecordRegion: (() -> Void)?
    var onWatchTranslate: (() -> Void)?
    var onAutoRedact: (() -> Void)?
    var onBeautify: (() -> Void)?
    var onVisionAI: (() -> Void)?
    var onOCRAI: ((AIQuickActionKind) -> Void)?
    var onCancel: (() -> Void)?
}

private struct CaptureModeSwitcherView: View {
    let state: ScreenshotToolbarState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var modePillNS

    private struct ModeOption: Identifiable {
        let mode: ScreenshotCaptureMode
        let title: String
        let icon: String
        let tint: Color
        var id: String { title }
    }

    private var options: [ModeOption] {
        var list = [ModeOption(mode: .interactive, title: OmniL10n.loc("截图"), icon: "camera.viewfinder", tint: .accentColor)]
        if state.hasScrollCapture {
            list.append(ModeOption(mode: .scrollCapture, title: OmniL10n.loc("长截图"), icon: "rectangle.expand.vertical", tint: .pink))
        }
        if state.hasRecordRegion {
            list.append(ModeOption(mode: .recordRegion, title: OmniL10n.loc("录屏"), icon: "record.circle", tint: .red))
        }
        if state.hasWatchTranslate {
            list.append(ModeOption(mode: .watchTranslate, title: OmniL10n.loc("区域翻译"), icon: "captions.bubble", tint: .indigo))
        }
        return list
    }

    var body: some View {
        HStack(spacing: 4) {
            ForEach(options) { item in
                let isSelected = state.activeMode == item.mode
                Button {
                    withAnimation(OmniMotion.animation(OmniMotion.snappy, reducedMotion: reduceMotion)) {
                        state.onSelectMode?(item.mode)
                    }
                } label: {
                    HStack(spacing: 5) {
                        Image(systemName: item.icon)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(isSelected ? .white : item.tint)
                        Text(item.title)
                            .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                            .foregroundStyle(isSelected ? .white : .primary)
                    }
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .background {
                        if isSelected {
                            Capsule(style: .continuous)
                                .fill(item.tint)
                                .matchedGeometryEffect(id: "captureModePill", in: modePillNS)
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(VisualEffectView(material: .hudWindow, blendingMode: .withinWindow))
        .clipShape(Capsule(style: .continuous))
        .overlay(
            Capsule(style: .continuous)
                .strokeBorder(Color.white.opacity(0.22), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.32), radius: 14, y: 6)
    }
}

private struct ScreenshotToolbarView: View {
    let state: ScreenshotToolbarState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let colors: [NSColor] = [
        NSColor(srgbRed: 1.0, green: 0.23, blue: 0.19, alpha: 1.0),
        NSColor(srgbRed: 0.04, green: 0.52, blue: 1.0, alpha: 1.0),
        NSColor(srgbRed: 0.19, green: 0.82, blue: 0.35, alpha: 1.0),
        NSColor(srgbRed: 1.0, green: 0.80, blue: 0.0, alpha: 1.0),
        NSColor.white
    ]

    var body: some View {
        Group {
            switch state.activeMode {
            case .scrollCapture:
                regionConfirmBar(
                    title: OmniL10n.loc("开始长截图"),
                    icon: "rectangle.expand.vertical",
                    tint: .pink,
                    action: { state.onScrollCapture?() }
                )
            case .recordRegion:
                regionConfirmBar(
                    title: OmniL10n.loc("开始录屏"),
                    icon: "record.circle.fill",
                    tint: .red,
                    action: { state.onRecordRegion?() }
                )
            case .watchTranslate:
                regionConfirmBar(
                    title: OmniL10n.loc("开始区域翻译"),
                    icon: "captions.bubble.fill",
                    tint: .indigo,
                    action: { state.onWatchTranslate?() }
                )
            default:
                screenshotBar
            }
        }
        .background(VisualEffectView(material: .hudWindow, blendingMode: .withinWindow))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.white.opacity(0.22), lineWidth: 1)
        )
        .shadow(color: .black.opacity(0.35), radius: 14, y: 6)
        .animation(OmniMotion.animation(OmniMotion.snappy, reducedMotion: reduceMotion), value: state.activeTool)
        .animation(OmniMotion.animation(OmniMotion.snappy, reducedMotion: reduceMotion), value: state.activeMode)
    }

    private func regionConfirmBar(title: String, icon: String, tint: Color, action: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            Button {
                state.onResetSelection?()
            } label: {
                Label(OmniL10n.loc("重选 (R)"), systemImage: "arrow.counterclockwise")
                    .font(.system(size: 11.5, weight: .medium))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.primary.opacity(0.08)))
            }
            .buttonStyle(.plain)

            Button {
                state.onCancel?()
            } label: {
                Text(OmniL10n.loc("取消 (ESC)"))
                    .font(.system(size: 11.5, weight: .medium))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.primary.opacity(0.08)))
            }
            .buttonStyle(.plain)

            Button(action: action) {
                HStack(spacing: 5) {
                    Image(systemName: icon)
                        .font(.system(size: 12, weight: .semibold))
                    Text("\(title) (↩)")
                        .font(.system(size: 12, weight: .semibold))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(tint))
                .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
    }

    private var screenshotBar: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                toolButton(.rectangle, icon: "rectangle", help: OmniL10n.loc("矩形框"))
                toolButton(.ellipse, icon: "circle", help: OmniL10n.loc("椭圆"))
                toolButton(.arrow, icon: "arrow.up.right", help: OmniL10n.loc("箭头"))
                toolButton(.pen, icon: "pencil.tip", help: OmniL10n.loc("画笔"))
                toolButton(.highlighter, icon: "highlighter", help: OmniL10n.loc("荧光笔"))
                toolButton(.stepStamp, icon: "1.circle.fill", help: OmniL10n.loc("序号标注 ①②③"))
                toolButton(.mosaic, icon: "checkerboard.rectangle", help: OmniL10n.loc("像素马赛克"))
                Button {
                    state.onAutoRedact?()
                } label: {
                    Group {
                        if state.isAutoRedacting {
                            ProgressView()
                                .controlSize(.mini)
                        } else {
                            Image(systemName: "eye.slash.fill")
                                .font(.system(size: 12.5, weight: .medium))
                        }
                    }
                    .frame(width: 25, height: 25)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.07)))
                    .foregroundStyle(.orange)
                }
                .buttonStyle(.plain)
                .disabled(state.isAutoRedacting)
                .help(OmniL10n.loc("一键智能打码敏感信息 (M)"))
                toolButton(.text, icon: "textformat", help: OmniL10n.loc("画布文字标注"))

                Divider().frame(height: 18)

                Button {
                    state.onUndo?()
                } label: {
                    Image(systemName: "arrow.uturn.backward")
                        .font(.system(size: 12.5))
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .disabled(!state.canUndo)
                .help(OmniL10n.loc("撤销 (⌘Z)"))

                Button {
                    state.onRedo?()
                } label: {
                    Image(systemName: "arrow.uturn.forward")
                        .font(.system(size: 12.5))
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain)
                .disabled(!state.canRedo)
                .help(OmniL10n.loc("重做 (⇧⌘Z)"))

                Divider().frame(height: 18)

                actionButton(OmniL10n.loc("贴图"), icon: "pin.fill", tint: .orange) { state.onPin?() }
                actionButton("OCR", icon: "text.viewfinder", tint: .blue) { state.onOCR?() }
                actionButton(OmniL10n.loc("翻译"), icon: "character.book.closed.fill", tint: .indigo) { state.onTranslate?() }
                actionButton(OmniL10n.loc("长截图"), icon: "rectangle.expand.vertical", tint: .pink, help: OmniL10n.loc("滚动长截图 (L)")) { state.onScrollCapture?() }
                actionButton(OmniL10n.loc("美化"), icon: "photo.artframe", tint: .teal, help: OmniL10n.loc("美化画布：渐变背景/圆角/阴影 (B)")) { state.onBeautify?() }
                if state.isAIReady {
                    Menu {
                        Button {
                            state.onVisionAI?()
                        } label: {
                            Label(OmniL10n.loc("AI 识图分析"), systemImage: "sparkle.magnifyingglass")
                        }
                        Button {
                            state.onOCRAI?(.ocrDigest)
                        } label: {
                            Label(OmniL10n.loc("OCR 提取并总结"), systemImage: "text.viewfinder")
                        }
                        Button {
                            state.onOCRAI?(.explainError)
                        } label: {
                            Label(OmniL10n.loc("OCR 报错诊断"), systemImage: "ladybug.fill")
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "sparkles")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.purple)
                            Text("AI")
                                .font(.system(size: 11.5, weight: .semibold))
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 5)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Color.purple.opacity(0.16)))
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                    .help(OmniL10n.loc("AI 识图 / OCR 分析 (A)"))
                }
                actionButton(OmniL10n.loc("保存"), icon: "square.and.arrow.down", tint: .secondary) { state.onSave?() }

                Button {
                    state.onCancel?()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(width: 26, height: 26)
                        .background(RoundedRectangle(cornerRadius: 7).fill(Color.primary.opacity(0.08)))
                }
                .buttonStyle(.plain)
                .help(OmniL10n.loc("取消 (ESC)"))

                Button {
                    state.onCopy?()
                } label: {
                    Label(OmniL10n.loc("复制"), systemImage: "checkmark")
                        .font(.system(size: 12, weight: .semibold))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(RoundedRectangle(cornerRadius: 7).fill(Color.accentColor))
                        .foregroundStyle(.white)
                }
                .buttonStyle(.plain)
                .help(OmniL10n.loc("复制截图 (↩)"))
            }

            if state.activeTool != .none {
                HStack(spacing: 10) {
                    HStack(spacing: 4) {
                        widthButton(2.0, size: 5, help: OmniL10n.loc("细线"))
                        widthButton(3.5, size: 8, help: OmniL10n.loc("中线"))
                        widthButton(6.0, size: 11, help: OmniL10n.loc("粗线"))
                    }
                    Divider().frame(height: 14)
                    HStack(spacing: 5) {
                        ForEach(Array(colors.enumerated()), id: \.offset) { _, color in
                            let isSelected = state.activeColor == color
                            Button {
                                state.onSelectColor?(color)
                            } label: {
                                Circle()
                                    .fill(Color(nsColor: color))
                                    .frame(width: 14, height: 14)
                                    .overlay(
                                        Circle()
                                            .strokeBorder(Color.white, lineWidth: isSelected ? 2 : 0.7)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    Spacer(minLength: 6)
                    Text(OmniL10n.loc("按 R 重选区域"))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                    Button {
                        state.onSelectTool?(.none)
                    } label: {
                        Text(OmniL10n.loc("完成"))
                            .font(.system(size: 11, weight: .semibold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(RoundedRectangle(cornerRadius: 5).fill(Color.primary.opacity(0.09)))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 2)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
    }

    private func toolButton(_ tool: AnnotationTool, icon: String, help: String) -> some View {
        let active = state.activeTool == tool
        return Button {
            state.onSelectTool?(active ? .none : tool)
        } label: {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .medium))
                .frame(width: 25, height: 25)
                .background(RoundedRectangle(cornerRadius: 6).fill(active ? Color.accentColor : Color.clear))
                .foregroundStyle(active ? .white : .primary)
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private func widthButton(_ width: CGFloat, size: CGFloat, help: String) -> some View {
        let selected = abs(state.strokeWidth - width) < 0.5
        return Button {
            state.onSelectWidth?(width)
        } label: {
            Circle()
                .fill(selected ? Color.accentColor : Color.primary.opacity(0.45))
                .frame(width: size, height: size)
                .frame(width: 16, height: 20)
        }
        .buttonStyle(.plain)
        .help(help)
    }

    private func actionButton(_ title: String, icon: String, tint: Color, help: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: icon)
                    .font(.system(size: 11.5))
                    .foregroundStyle(tint)
                if !state.compactLabels {
                    Text(title)
                        .font(.system(size: 11.5, weight: .medium))
                }
            }
            .padding(.horizontal, state.compactLabels ? 6 : 7)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.07)))
        }
        .buttonStyle(.plain)
        .help(help ?? title)
    }
}
