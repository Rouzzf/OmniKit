import AppKit
import SwiftUI

private final class DropShakeMonitorStorage {
    var dragMonitor: Any?
    var upMonitor: Any?
    var keyMonitor: Any?

    deinit {
        if let dragMonitor { NSEvent.removeMonitor(dragMonitor) }
        if let upMonitor { NSEvent.removeMonitor(upMonitor) }
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
    }
}

@MainActor
final class DropShelfController {
    private let appState: AppState
    private var panel: NSPanel?
    private let storage = DropShakeMonitorStorage()

    // Cursor shake detector state (Dropover-style drag shake)
    private var lastX: CGFloat?
    private var lastDir: Int = 0
    private var reversalTimestamps: [TimeInterval] = []
    private var segmentDistance: CGFloat = 0
    private var lastSummonTime: TimeInterval = 0

    init(appState: AppState) {
        self.appState = appState
        installGlobalDragShakeMonitor()
    }

    func toggle() {
        if let panel, panel.isVisible {
            hide()
        } else {
            show(near: nil)
        }
    }

    func show(near point: NSPoint? = nil) {
        let p = ensurePanel()
        p.appearance = appState.appearanceMode.nsAppearance
        if !p.isVisible {
            let screen = NSScreen.screens.first(where: { $0.frame.contains(point ?? NSEvent.mouseLocation) }) ?? NSScreen.main
            if let screen {
                let vf = screen.visibleFrame
                let width: CGFloat = 296
                let height: CGFloat = 348
                let origin: NSPoint
                if let point {
                    let x = max(vf.minX + 12, min(vf.maxX - width - 12, point.x - width / 2))
                    let y = max(vf.minY + 12, min(vf.maxY - height - 12, point.y - height / 2))
                    origin = NSPoint(x: x, y: y)
                } else {
                    origin = NSPoint(x: vf.maxX - width - 18, y: vf.midY - height / 2)
                }
                p.setFrame(NSRect(origin: origin, size: NSSize(width: width, height: height)), display: true)
            }
        }
        p.orderFrontRegardless()
        installLocalKeyMonitor()
    }

    func hide() {
        if let keyMonitor = storage.keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            storage.keyMonitor = nil
        }
        panel?.orderOut(nil)
    }

    private func installLocalKeyMonitor() {
        if let keyMonitor = storage.keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
        }
        storage.keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let panel = self.panel, panel.isVisible else { return event }
            if event.window === panel && (event.keyCode == 53 || (event.modifierFlags.contains(.command) && event.charactersIgnoringModifiers?.lowercased() == "w")) {
                self.hide()
                return nil
            }
            return event
        }
    }

    private func installGlobalDragShakeMonitor() {
        storage.dragMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDragged) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleGlobalMouseDragged()
            }
        }
        storage.upMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.resetShakeTracking()
            }
        }
    }

    private func handleGlobalMouseDragged() {
        guard appState.enableDropShelfShake, appState.isEnabled(.dropShelf) else { return }
        if let panel, panel.isVisible { return }

        let dragPB = NSPasteboard(name: .drag)
        let types = dragPB.types ?? []
        guard types.contains(.fileURL) || types.contains(NSPasteboard.PasteboardType("NSFilenamesPboardType")) else {
            return
        }

        let now = Date().timeIntervalSinceReferenceDate
        guard now - lastSummonTime > 1.5 else { return }

        let loc = NSEvent.mouseLocation
        guard let prevX = lastX else {
            lastX = loc.x
            segmentDistance = 0
            return
        }

        let dx = loc.x - prevX
        lastX = loc.x
        segmentDistance += abs(dx)
        guard abs(dx) >= 3 else { return }

        let dir = dx > 0 ? 1 : -1
        if lastDir != 0 && dir != lastDir && segmentDistance >= 14 && segmentDistance <= 340 {
            reversalTimestamps = reversalTimestamps.filter { now - $0 <= 0.68 }
            reversalTimestamps.append(now)
            segmentDistance = 0
            if reversalTimestamps.count >= 4 {
                lastSummonTime = now
                resetShakeTracking()
                show(near: loc)
                return
            }
        } else if lastDir == 0 || dir != lastDir {
            segmentDistance = abs(dx)
        }
        lastDir = dir
    }

    private func resetShakeTracking() {
        lastX = nil
        lastDir = 0
        segmentDistance = 0
        reversalTimestamps.removeAll()
    }

    private func ensurePanel() -> NSPanel {
        if let panel { return panel }

        let view = DropShelfView(appState: appState) { [weak self] in
            self?.hide()
        }

        let p = KeyablePanel(
            contentRect: NSRect(x: 0, y: 0, width: 296, height: 348),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.level = .floating
        p.isFloatingPanel = true
        p.hidesOnDeactivate = false
        p.isMovableByWindowBackground = true
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.appearance = appState.appearanceMode.nsAppearance
        p.contentView = NSHostingView(rootView: view)
        panel = p
        return p
    }
}
