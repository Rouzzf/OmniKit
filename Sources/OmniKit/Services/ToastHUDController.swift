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

        let hosting = NSHostingView(rootView: ToastHUDView(message: message, symbol: symbol, accent: accent, multiLine: false))
        hosting.layoutSubtreeIfNeeded()
        let singleSize = hosting.fittingSize
        let isMultiLine = singleSize.width + 12 > 460
        let activeHosting: NSHostingView<ToastHUDView>
        if isMultiLine {
            let wrapped = NSHostingView(rootView: ToastHUDView(message: message, symbol: symbol, accent: accent, multiLine: true))
            wrapped.frame = NSRect(x: 0, y: 0, width: 460, height: 100)
            wrapped.layoutSubtreeIfNeeded()
            activeHosting = wrapped
        } else {
            activeHosting = hosting
        }
        let size = activeHosting.fittingSize
        let width = max(180, min(460, size.width + 12))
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
            p.contentView = activeHosting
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
            p.contentView = activeHosting
            panel = p
        }
        p.appearance = NSApp?.appearance

        let reducedMotion = OmniMotion.isReducedMotionEnabled
        if reducedMotion {
            p.setFrame(frame, display: true)
            p.alphaValue = 0
            p.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.14
                p.animator().alphaValue = 1
            }
        } else {
            p.setFrame(frame.offsetBy(dx: 0, dy: 10), display: true)
            p.alphaValue = 0
            p.orderFrontRegardless()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.20
                ctx.timingFunction = OmniMotion.appleEaseOut
                ctx.allowsImplicitAnimation = true
                p.animator().setFrame(frame, display: true)
                p.animator().alphaValue = 1
            }
        }

        let displaySeconds: Double = (accent == .red || accent == .orange) ? 3.4 : 2.0
        dismissTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(displaySeconds))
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
        let reducedMotion = OmniMotion.isReducedMotionEnabled
        let exitFrame = reducedMotion ? panel.frame : panel.frame.offsetBy(dx: 0, dy: 10)
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = reducedMotion ? 0.14 : 0.18
            ctx.timingFunction = OmniMotion.appleEaseOut
            ctx.allowsImplicitAnimation = true
            panel.animator().alphaValue = 0
            if !reducedMotion {
                panel.animator().setFrame(exitFrame, display: true)
            }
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
    @Environment(\.colorScheme) private var colorScheme
    let message: String
    let symbol: String
    let accent: Color
    let multiLine: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(accent)
            Text(message)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.primary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: 448)
        .background {
            if multiLine {
                Color.clear.omniGlassSurface(RoundedRectangle(cornerRadius: 14, style: .continuous))
            } else {
                Color.clear.omniGlassSurface(Capsule())
            }
        }
    }
}
