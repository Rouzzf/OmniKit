import AppKit
import SwiftUI

@MainActor
final class ToastHUDController {
    static let shared = ToastHUDController()

    private var panel: NSPanel?
    private var dismissTask: Task<Void, Never>?
    private var generation: UInt64 = 0

    private init() {}

    func show(message: String, symbol: String = "checkmark.circle.fill", accent: Color = .accentColor) {
        dismissTask?.cancel()
        generation &+= 1
        let showGen = generation

        let hosting = NSHostingView(rootView: ToastHUDView(message: message, symbol: symbol, accent: accent))
        hosting.layoutSubtreeIfNeeded()
        let size = hosting.fittingSize
        let width = max(180, min(420, size.width + 8))
        let height = max(40, size.height)

        let targetScreen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main
        let visibleFrame = targetScreen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 800)
        let origin = NSPoint(
            x: visibleFrame.midX - width / 2,
            y: visibleFrame.maxY - height - 64
        )
        let frame = NSRect(origin: origin, size: NSSize(width: width, height: height))

        let p: NSPanel
        if let existing = panel {
            p = existing
            p.contentView = hosting
            p.setFrame(frame, display: true)
        } else {
            p = NSPanel(
                contentRect: frame,
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            p.level = .statusBar
            p.hidesOnDeactivate = false
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = true
            p.ignoresMouseEvents = true
            p.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle]
            p.contentView = hosting
            panel = p
        }

        p.alphaValue = 0
        p.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.16
            p.animator().alphaValue = 1
        }

        dismissTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.8))
            guard !Task.isCancelled, let self, self.generation == showGen else { return }
            self.hide(expectedGeneration: showGen)
        }
    }

    func hideNow() {
        dismissTask?.cancel()
        generation &+= 1
        panel?.orderOut(nil)
    }

    private func hide(expectedGeneration: UInt64) {
        guard let panel, generation == expectedGeneration else { return }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.22
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            Task { @MainActor in
                guard let self, self.generation == expectedGeneration else { return }
                if self.panel?.alphaValue == 0 {
                    self.panel?.orderOut(nil)
                }
            }
        })
    }
}

private struct ToastHUDView: View {
    let message: String
    let symbol: String
    let accent: Color

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(accent)
            Text(message)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.primary)
                .lineLimit(1)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background {
            Capsule()
                .fill(.regularMaterial)
                .overlay(
                    Capsule()
                        .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.75)
                )
        }
    }
}
