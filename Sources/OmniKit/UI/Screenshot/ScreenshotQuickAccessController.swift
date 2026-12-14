import AppKit
import OmniKitCore
import SwiftUI

/// CleanShot-style bottom-right floating Quick Access preview card shown briefly after copying/saving a screenshot.
/// Supports direct drag-and-drop into chat/browser apps plus 1-click Beautify, Pin, OCR, and Copy actions.
@MainActor
final class ScreenshotQuickAccessController: NSObject {
    private var panel: NSPanel?
    private var currentImage: CGImage?
    private var tempDragURL: URL?
    private var dismissTask: Task<Void, Never>?
    private var localKeyMonitor: Any?
    private var globalKeyMonitor: Any?
    private var isHovering = false
    private var generation: UInt64 = 0

    deinit {
        if let localKeyMonitor {
            NSEvent.removeMonitor(localKeyMonitor)
        }
        if let globalKeyMonitor {
            NSEvent.removeMonitor(globalKeyMonitor)
        }
    }

    func show(
        cgImage: CGImage,
        pngData: Data? = nil,
        appearance: NSAppearance?,
        onBeautify: @escaping (CGImage) -> Void,
        onPin: @escaping (CGImage) -> Void,
        onOCR: @escaping (CGImage) -> Void,
        onCopy: @escaping (CGImage) -> Void
    ) {
        dismissTask?.cancel()
        isHovering = false
        pruneStaleTempFiles()
        generation &+= 1
        let gen = generation
        currentImage = cgImage

        let dragFileURL = makeTempFileURL()
        tempDragURL = dragFileURL
        writeTempPNGAsync(cgImage: cgImage, preEncodedPNG: pngData, to: dragFileURL)

        let cardW: CGFloat = 248
        let cardH: CGFloat = 176
        let vis = (NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        let frame = NSRect(x: vis.maxX - cardW - 18, y: vis.minY + 18, width: cardW, height: cardH)

        let p: NSPanel
        if let existing = panel {
            p = existing
            p.setFrame(frame, display: true)
        } else {
            p = NSPanel(
                contentRect: frame,
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            p.level = .floating
            p.hidesOnDeactivate = false
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = true
            p.collectionBehavior = [.canJoinAllSpaces, .transient, .ignoresCycle]
            panel = p
        }
        p.appearance = appearance

        let view = ScreenshotQuickAccessCardView(
            cgImage: cgImage,
            dragFileURL: dragFileURL,
            onHoverChanged: { [weak self] hovering in
                guard let self else { return }
                self.isHovering = hovering
                if hovering {
                    self.dismissTask?.cancel()
                } else {
                    self.scheduleDismiss(generation: gen)
                }
            },
            onBeautify: { [weak self] in
                guard let img = self?.currentImage else { return }
                self?.dismiss()
                onBeautify(img)
            },
            onPin: { [weak self] in
                guard let img = self?.currentImage else { return }
                self?.dismiss()
                onPin(img)
            },
            onOCR: { [weak self] in
                guard let img = self?.currentImage else { return }
                self?.dismiss()
                onOCR(img)
            },
            onCopy: { [weak self] in
                guard let img = self?.currentImage else { return }
                onCopy(img)
                self?.dismiss()
            },
            onClose: { [weak self] in
                self?.dismiss()
            }
        )
        p.contentViewController = NSHostingController(rootView: view)
        let reducedMotion = OmniMotion.isReducedMotionEnabled
        if reducedMotion {
            p.setFrame(frame, display: true)
            p.alphaValue = 0
            p.orderFrontRegardless()
            installEscMonitor()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.15
                p.animator().alphaValue = 1
            }
        } else {
            p.setFrame(frame.offsetBy(dx: 24, dy: 0), display: true)
            p.alphaValue = 0
            p.orderFrontRegardless()
            installEscMonitor()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.24
                ctx.timingFunction = OmniMotion.appleEaseOut
                ctx.allowsImplicitAnimation = true
                p.animator().setFrame(frame, display: true)
                p.animator().alphaValue = 1
            }
        }
        scheduleDismiss(generation: gen)
    }

    func dismiss(animated: Bool = true) {
        dismissTask?.cancel()
        dismissTask = nil
        isHovering = false
        generation &+= 1
        let dismissGen = generation
        if let localKeyMonitor {
            NSEvent.removeMonitor(localKeyMonitor)
            self.localKeyMonitor = nil
        }
        if let globalKeyMonitor {
            NSEvent.removeMonitor(globalKeyMonitor)
            self.globalKeyMonitor = nil
        }
        currentImage = nil

        guard let panel, panel.isVisible else {
            panel?.orderOut(nil)
            return
        }
        if !animated {
            panel.orderOut(nil)
            return
        }
        let reducedMotion = OmniMotion.isReducedMotionEnabled
        let targetFrame = reducedMotion ? panel.frame : panel.frame.offsetBy(dx: 24, dy: 0)
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = reducedMotion ? 0.14 : 0.18
            ctx.timingFunction = OmniMotion.appleEaseOut
            ctx.allowsImplicitAnimation = true
            panel.animator().alphaValue = 0
            if !reducedMotion {
                panel.animator().setFrame(targetFrame, display: true)
            }
        }, completionHandler: { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.generation == dismissGen else { return }
                self.panel?.orderOut(nil)
            }
        })
    }

    private func scheduleDismiss(generation gen: UInt64) {
        dismissTask?.cancel()
        dismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(6.5))
            while !Task.isCancelled {
                guard let self, self.generation == gen, !self.isHovering else { return }
                if NSEvent.pressedMouseButtons != 0 {
                    try? await Task.sleep(for: .milliseconds(350))
                    continue
                }
                self.dismiss()
                return
            }
        }
    }

    private func installEscMonitor() {
        if let localKeyMonitor {
            NSEvent.removeMonitor(localKeyMonitor)
            self.localKeyMonitor = nil
        }
        if let globalKeyMonitor {
            NSEvent.removeMonitor(globalKeyMonitor)
            self.globalKeyMonitor = nil
        }
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let p = self.panel, p.isVisible, event.keyCode == 53 else { return event }
            self.dismiss()
            return nil
        }
        globalKeyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == 53 else { return }
            Task { @MainActor [weak self] in
                guard let self, let p = self.panel, p.isVisible else { return }
                self.dismiss()
            }
        }
    }

    private func makeTempFileURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("OmniKit_Quick_\(UUID().uuidString.prefix(8)).png")
    }

    private func writeTempPNGAsync(cgImage: CGImage, preEncodedPNG: Data?, to url: URL) {
        DispatchQueue.global(qos: .userInitiated).async {
            let pngData: Data?
            if let preEncodedPNG {
                pngData = preEncodedPNG
            } else {
                let rep = NSBitmapImageRep(cgImage: cgImage)
                pngData = rep.representation(using: .png, properties: [:])
            }
            if let pngData {
                try? pngData.write(to: url, options: .atomic)
            }
        }
    }

    private func pruneStaleTempFiles() {
        let dir = FileManager.default.temporaryDirectory
        DispatchQueue.global(qos: .utility).async {
            let fm = FileManager.default
            guard let urls = try? fm.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.creationDateKey, .contentModificationDateKey],
                options: [.skipsHiddenFiles]
            ) else { return }
            let cutoff = Date().addingTimeInterval(-600)
            for url in urls where url.lastPathComponent.hasPrefix("OmniKit_Quick_") && url.pathExtension.lowercased() == "png" {
                let vals = try? url.resourceValues(forKeys: [.creationDateKey, .contentModificationDateKey])
                let stamp = vals?.contentModificationDate ?? vals?.creationDate ?? .distantPast
                if stamp < cutoff {
                    try? fm.removeItem(at: url)
                }
            }
        }
    }
}

private struct ScreenshotQuickAccessCardView: View {
    @Environment(\.colorScheme) private var colorScheme
    let cgImage: CGImage
    let dragFileURL: URL?
    let onHoverChanged: (Bool) -> Void
    let onBeautify: () -> Void
    let onPin: () -> Void
    let onOCR: () -> Void
    let onCopy: () -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            ZStack(alignment: .topTrailing) {
                Image(nsImage: NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height)))
                    .resizable()
                    .interpolation(.high)
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: .infinity, maxHeight: 108)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .onDrag {
                        if let dragFileURL {
                            return NSItemProvider(object: dragFileURL as NSURL)
                        }
                        return NSItemProvider()
                    }

                Button(action: { onClose() }) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 16))
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(OmniInteractiveButtonStyle())
                .padding(4)
            }

            HStack(spacing: 6) {
                iconButton("photo.artframe", help: OmniL10n.loc("美化"), tint: .teal, action: onBeautify)
                iconButton("pin.fill", help: OmniL10n.loc("贴图"), tint: .orange, action: onPin)
                iconButton("text.viewfinder", help: "OCR", tint: .blue, action: onOCR)
                Spacer(minLength: 0)
                Button(action: onCopy) {
                    Label(OmniL10n.loc("复制"), systemImage: "doc.on.doc")
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.accentColor))
                        .foregroundStyle(.white)
                }
                .buttonStyle(OmniInteractiveButtonStyle())
            }
        }
        .padding(10)
        .frame(width: 248, height: 176)
        .omniGlassSurface(RoundedRectangle(cornerRadius: 14, style: .continuous), material: .regularMaterial)
        .onHover { onHoverChanged($0) }
    }

    private func iconButton(_ icon: String, help: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(tint)
                .frame(width: 28, height: 26)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.primary.opacity(0.08)))
        }
        .buttonStyle(OmniInteractiveButtonStyle())
        .help(help)
    }
}
