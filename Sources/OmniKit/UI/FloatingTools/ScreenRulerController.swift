import AppKit
import Foundation
import OmniKitCore

/// Full-screen Retina transparent crosshair & pixel measurement overlay (zero screen recording permission needed).
@MainActor
final class ScreenRulerController {
    private var panel: NSPanel?
    private var canvasView: ScreenRulerCanvasView?

    var isVisible: Bool {
        panel?.isVisible ?? false
    }

    func toggle() {
        if isVisible {
            dismiss()
        } else {
            show()
        }
    }

    func show() {
        let mousePoint = NSEvent.mouseLocation
        let targetScreen = NSScreen.screens.first(where: { NSMouseInRect(mousePoint, $0.frame, false) })
            ?? NSScreen.main
            ?? NSScreen.screens.first
        guard let screen = targetScreen else { return }

        dismiss()

        let overlayPanel = ScreenRulerPanel(
            contentRect: screen.frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        overlayPanel.level = .screenSaver
        overlayPanel.isOpaque = false
        overlayPanel.backgroundColor = .clear
        overlayPanel.hasShadow = false
        overlayPanel.ignoresMouseEvents = false
        overlayPanel.acceptsMouseMovedEvents = true
        overlayPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        overlayPanel.isReleasedWhenClosed = false

        let canvas = ScreenRulerCanvasView(frame: NSRect(origin: .zero, size: screen.frame.size))
        canvas.onDismiss = { [weak self] in
            self?.dismiss()
        }
        canvas.onCopyDimension = { [weak self] widthPx, heightPx in
            let text = "\(widthPx)×\(heightPx)"
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setString(text, forType: .string)
            ToastHUDController.shared.show(
                message: OmniL10n.locf("已复制像素尺寸 %@ px", "\(text)"),
                symbol: "ruler",
                accent: .cyan
            )
            self?.dismiss()
        }

        overlayPanel.contentView = canvas
        overlayPanel.setFrame(screen.frame, display: true)
        overlayPanel.makeKeyAndOrderFront(nil)
        overlayPanel.makeFirstResponder(canvas)
        NSApp.activate(ignoringOtherApps: true)

        self.panel = overlayPanel
        self.canvasView = canvas
    }

    func dismiss() {
        panel?.orderOut(nil)
        panel = nil
        canvasView = nil
    }
}

private final class ScreenRulerPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

private final class ScreenRulerCanvasView: NSView {
    var onDismiss: (() -> Void)?
    var onCopyDimension: ((Int, Int) -> Void)?

    private var cursorPoint: NSPoint = .zero
    private var dragStartPoint: NSPoint?
    private var dragEndPoint: NSPoint?
    private var isDraggingSelection = false
    private var isFrozen = false
    private var trackingArea: NSTrackingArea?

    override var acceptsFirstResponder: Bool { true }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        updateTrackingAreas()
        if let win = window {
            let screenPos = NSEvent.mouseLocation
            cursorPoint = NSPoint(
                x: screenPos.x - win.frame.origin.x,
                y: screenPos.y - win.frame.origin.y
            )
        }
        NSCursor.crosshair.set()
        needsDisplay = true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea {
            removeTrackingArea(trackingArea)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseMoved, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .crosshair)
    }

    override func mouseMoved(with event: NSEvent) {
        guard !isFrozen else { return }
        cursorPoint = convert(event.locationInWindow, from: nil)
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        cursorPoint = pt
        dragStartPoint = pt
        dragEndPoint = pt
        isDraggingSelection = true
        isFrozen = false
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        cursorPoint = pt
        dragEndPoint = pt
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        cursorPoint = pt
        if isDraggingSelection {
            dragEndPoint = pt
            isDraggingSelection = false
            needsDisplay = true
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        onDismiss?()
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { // Esc
            onDismiss?()
            return
        }
        if event.keyCode == 49 { // Space -> freeze / unfreeze crosshair & rect
            isFrozen.toggle()
            needsDisplay = true
            return
        }
        let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""
        if chars == "c" {
            if let rect = activeSelectionRect(), rect.width >= 1, rect.height >= 1 {
                onCopyDimension?(Int(rect.width.rounded()), Int(rect.height.rounded()))
            } else {
                let coords = "\(Int(cursorPoint.x.rounded())), \(Int((bounds.height - cursorPoint.y).rounded()))"
                let pb = NSPasteboard.general
                pb.clearContents()
                pb.setString(coords, forType: .string)
                ToastHUDController.shared.show(
                    message: OmniL10n.locf("已复制坐标 (%@)", "\(coords)"),
                    symbol: "ruler",
                    accent: .cyan
                )
                onDismiss?()
            }
            return
        }
        if chars == "r" {
            dragStartPoint = nil
            dragEndPoint = nil
            isDraggingSelection = false
            isFrozen = false
            needsDisplay = true
            return
        }
    }

    private func activeSelectionRect() -> NSRect? {
        guard let start = dragStartPoint, let end = dragEndPoint else { return nil }
        return NSRect(
            x: min(start.x, end.x),
            y: min(start.y, end.y),
            width: abs(end.x - start.x),
            height: abs(end.y - start.y)
        )
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }

        // Slight dim to clarify active ruler mode without obstructing inspection
        ctx.setFillColor(NSColor.black.withAlphaComponent(0.06).cgColor)
        ctx.fill(bounds)

        // Draw selection rectangle & ruler ticks if dragging/selected
        if let rect = activeSelectionRect(), rect.width >= 2 || rect.height >= 2 {
            ctx.saveGState()
            ctx.setFillColor(NSColor.systemCyan.withAlphaComponent(0.14).cgColor)
            ctx.fill(rect)

            // Crisp dark outer halo + cyan border
            ctx.setLineWidth(2.0)
            ctx.setStrokeColor(NSColor.black.withAlphaComponent(0.55).cgColor)
            ctx.stroke(rect)

            ctx.setLineWidth(1.25)
            ctx.setStrokeColor(NSColor.systemCyan.cgColor)
            ctx.stroke(rect)

            // Diagonal dashed line
            ctx.setLineDash(phase: 0, lengths: [4, 4])
            ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.7).cgColor)
            ctx.move(to: CGPoint(x: rect.minX, y: rect.minY))
            ctx.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            ctx.strokePath()
            ctx.setLineDash(phase: 0, lengths: [])

            // Top & Left pixel tick marks every 10pt / 50pt
            ctx.setStrokeColor(NSColor.systemCyan.withAlphaComponent(0.95).cgColor)
            ctx.setLineWidth(1.0)
            var xOffset: CGFloat = 10
            while xOffset < rect.width {
                let tickHeight: CGFloat = (Int(xOffset) % 50 == 0) ? 8 : 4
                let x = rect.minX + xOffset
                ctx.move(to: CGPoint(x: x, y: rect.maxY))
                ctx.addLine(to: CGPoint(x: x, y: rect.maxY - tickHeight))
                xOffset += 10
            }
            var yOffset: CGFloat = 10
            while yOffset < rect.height {
                let tickWidth: CGFloat = (Int(yOffset) % 50 == 0) ? 8 : 4
                let y = rect.maxY - yOffset
                ctx.move(to: CGPoint(x: rect.minX, y: y))
                ctx.addLine(to: CGPoint(x: rect.minX + tickWidth, y: y))
                yOffset += 10
            }
            ctx.strokePath()
            ctx.restoreGState()

            // Floating measurement HUD badge above/near rect
            let wPx = max(1, Int(rect.width.rounded()))
            let hPx = max(1, Int(rect.height.rounded()))
            let diagPx = Int(hypot(Double(wPx), Double(hPx)).rounded())
            let ratioText = formattedAspectRatio(w: wPx, h: hPx)
            let measureText = "\(wPx) × \(hPx) px  ·  ↗ \(diagPx) px  ·  \(ratioText)"
            let badgePos = CGPoint(
                x: rect.midX,
                y: min(bounds.height - 44, rect.maxY + 26)
            )
            drawFloatingBadge(text: measureText, center: badgePos, accent: .systemCyan)
        }

        // Full-screen crosshair guides centered at cursorPoint
        ctx.saveGState()
        ctx.setLineWidth(2.0)
        ctx.setStrokeColor(NSColor.black.withAlphaComponent(0.35).cgColor)
        ctx.move(to: CGPoint(x: 0, y: cursorPoint.y))
        ctx.addLine(to: CGPoint(x: bounds.width, y: cursorPoint.y))
        ctx.move(to: CGPoint(x: cursorPoint.x, y: 0))
        ctx.addLine(to: CGPoint(x: cursorPoint.x, y: bounds.height))
        ctx.strokePath()

        ctx.setLineWidth(1.0)
        ctx.setLineDash(phase: 0, lengths: [5, 4])
        ctx.setStrokeColor(isFrozen ? NSColor.systemOrange.withAlphaComponent(0.95).cgColor : NSColor.systemCyan.withAlphaComponent(0.9).cgColor)
        ctx.move(to: CGPoint(x: 0, y: cursorPoint.y))
        ctx.addLine(to: CGPoint(x: bounds.width, y: cursorPoint.y))
        ctx.move(to: CGPoint(x: cursorPoint.x, y: 0))
        ctx.addLine(to: CGPoint(x: cursorPoint.x, y: bounds.height))
        ctx.strokePath()
        ctx.restoreGState()

        // Cursor live coordinate HUD
        let topDownY = max(0, Int((bounds.height - cursorPoint.y).rounded()))
        let curX = max(0, Int(cursorPoint.x.rounded()))
        let coordText = isFrozen ? OmniL10n.locf("冻结  X %@ · Y %@", "\(curX)", "\(topDownY)") : "X \(curX) · Y \(topDownY)"
        let offsetX: CGFloat = cursorPoint.x > bounds.width - 170 ? -82 : 72
        let offsetY: CGFloat = cursorPoint.y < 60 ? 28 : -26
        drawFloatingBadge(
            text: coordText,
            center: CGPoint(x: cursorPoint.x + offsetX, y: cursorPoint.y + offsetY),
            accent: isFrozen ? .systemOrange : .white
        )

        // Bottom instruction pill
        let hint = OmniL10n.loc("拖拽测量像素宽高 · C 复制尺寸 · Space 冻结准线 · R 清除选区 · Esc / 右键退出")
        drawFloatingBadge(
            text: hint,
            center: CGPoint(x: bounds.midX, y: 42),
            accent: .secondaryLabelColor
        )
    }

    private func drawFloatingBadge(text: String, center: CGPoint, accent: NSColor) {
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 12, weight: .semibold),
            .foregroundColor: NSColor.white
        ]
        let size = (text as NSString).size(withAttributes: attrs)
        let padX: CGFloat = 12
        let padY: CGFloat = 6
        let boxWidth = size.width + padX * 2
        let boxHeight = size.height + padY * 2
        let clampedX = max(12, min(bounds.width - boxWidth - 12, center.x - boxWidth / 2))
        let clampedY = max(12, min(bounds.height - boxHeight - 12, center.y - boxHeight / 2))
        let boxRect = NSRect(x: clampedX, y: clampedY, width: boxWidth, height: boxHeight)

        let path = NSBezierPath(roundedRect: boxRect, xRadius: boxHeight / 2, yRadius: boxHeight / 2)
        NSColor(calibratedWhite: 0.08, alpha: 0.86).setFill()
        path.fill()
        accent.withAlphaComponent(0.65).setStroke()
        path.lineWidth = 1.0
        path.stroke()

        (text as NSString).draw(
            at: NSPoint(x: boxRect.minX + padX, y: boxRect.minY + padY - 1),
            withAttributes: attrs
        )
    }

    private func formattedAspectRatio(w: Int, h: Int) -> String {
        guard w > 0, h > 0 else { return "1:1" }
        var a = w
        var b = h
        while b != 0 {
            let t = a % b
            a = b
            b = t
        }
        let rw = w / max(1, a)
        let rh = h / max(1, a)
        if rw <= 32 && rh <= 32 {
            return "\(rw):\(rh)"
        }
        return String(format: "%.2f:1", Double(w) / Double(h))
    }
}
