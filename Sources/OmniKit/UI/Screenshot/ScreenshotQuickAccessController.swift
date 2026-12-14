import AppKit
import OmniKitCore
import SwiftUI

enum QuickAccessPayload {
    case image(
        cgImage: CGImage,
        pngData: Data?,
        alreadyCopied: Bool,
        onSave: (CGImage) -> Void,
        onBeautify: (CGImage) -> Void,
        onPin: (CGImage) -> Void,
        onOCR: (CGImage) -> Void,
        onTranslate: (CGImage) -> Void,
        onVisionAI: ((CGImage) -> Void)?,
        onCopy: (CGImage) -> Void,
        onSendToDropShelf: ((URL) -> Void)?
    )
    case recording(
        record: ScreenRecordingRecord,
        thumbnail: NSImage?,
        alreadyCopied: Bool,
        onCopyFile: (ScreenRecordingRecord) -> Void,
        onOpen: (ScreenRecordingRecord) -> Void,
        onReveal: (ScreenRecordingRecord) -> Void,
        onTrim: ((ScreenRecordingRecord) -> Void)?,
        onShareLAN: ((ScreenRecordingRecord) -> Void)?
    )
}

/// Unified CleanShot-style bottom-right floating Quick Access hub shown after screenshots or screen recordings.
/// Supports synchronous-safe drag-and-drop into chat/browser apps plus full follow-up handoffs.
@MainActor
final class ScreenshotQuickAccessController: NSObject {
    private var panel: NSPanel?
    private var currentImage: CGImage?
    private var currentRecording: ScreenRecordingRecord?
    private var tempDragURL: URL?
    private var dismissTask: Task<Void, Never>?
    private var localKeyMonitor: Any?
    private var isHovering = false
    private var generation: UInt64 = 0

    deinit {
        if let localKeyMonitor {
            NSEvent.removeMonitor(localKeyMonitor)
        }
    }

    func show(
        cgImage: CGImage,
        pngData: Data? = nil,
        alreadyCopied: Bool = true,
        appearance: NSAppearance?,
        onSave: @escaping (CGImage) -> Void,
        onBeautify: @escaping (CGImage) -> Void,
        onPin: @escaping (CGImage) -> Void,
        onOCR: @escaping (CGImage) -> Void,
        onTranslate: @escaping (CGImage) -> Void,
        onVisionAI: ((CGImage) -> Void)? = nil,
        onCopy: @escaping (CGImage) -> Void,
        onSendToDropShelf: ((URL) -> Void)? = nil
    ) {
        present(
            payload: .image(
                cgImage: cgImage,
                pngData: pngData,
                alreadyCopied: alreadyCopied,
                onSave: onSave,
                onBeautify: onBeautify,
                onPin: onPin,
                onOCR: onOCR,
                onTranslate: onTranslate,
                onVisionAI: onVisionAI,
                onCopy: onCopy,
                onSendToDropShelf: onSendToDropShelf
            ),
            preferredScreen: nil,
            appearance: appearance
        )
    }

    func showRecording(
        record: ScreenRecordingRecord,
        thumbnail: NSImage?,
        alreadyCopied: Bool,
        preferredScreen: NSScreen?,
        appearance: NSAppearance?,
        onCopyFile: @escaping (ScreenRecordingRecord) -> Void,
        onOpen: @escaping (ScreenRecordingRecord) -> Void,
        onReveal: @escaping (ScreenRecordingRecord) -> Void,
        onTrim: ((ScreenRecordingRecord) -> Void)?,
        onShareLAN: ((ScreenRecordingRecord) -> Void)?
    ) {
        present(
            payload: .recording(
                record: record,
                thumbnail: thumbnail,
                alreadyCopied: alreadyCopied,
                onCopyFile: onCopyFile,
                onOpen: onOpen,
                onReveal: onReveal,
                onTrim: onTrim,
                onShareLAN: onShareLAN
            ),
            preferredScreen: preferredScreen,
            appearance: appearance
        )
    }

    private func present(payload: QuickAccessPayload, preferredScreen: NSScreen?, appearance: NSAppearance?) {
        dismissTask?.cancel()
        isHovering = false
        pruneStaleTempFiles()
        generation &+= 1
        let gen = generation

        let dragFileURL: URL
        switch payload {
        case .image(let cgImage, let pngData, _, _, _, _, _, _, _, _, _):
            currentImage = cgImage
            currentRecording = nil
            let url = makeTempFileURL()
            tempDragURL = url
            dragFileURL = url
            writeTempPNGAsync(cgImage: cgImage, preEncodedPNG: pngData, to: url)
        case .recording(let rec, _, _, _, _, _, _, _):
            currentImage = nil
            currentRecording = rec
            tempDragURL = nil
            dragFileURL = rec.url
        }

        let cardW: CGFloat = 336
        let cardH: CGFloat = 192
        let screen = preferredScreen
            ?? NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) })
            ?? NSScreen.main
        let vis = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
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

        let cardView = buildCardView(payload: payload, dragFileURL: dragFileURL, gen: gen)
        p.contentViewController = NSHostingController(rootView: cardView)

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

    private func buildCardView(payload: QuickAccessPayload, dragFileURL: URL, gen: UInt64) -> CaptureQuickAccessCardView {
        switch payload {
        case .image(let cgImage, let pngData, let alreadyCopied, let onSave, let onBeautify, let onPin, let onOCR, let onTranslate, let onVisionAI, let onCopy, let onSendToDropShelf):
            return CaptureQuickAccessCardView(
                kind: .image(
                    nsImage: NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height)),
                    alreadyCopied: alreadyCopied,
                    pixelLabel: "\(cgImage.width) × \(cgImage.height)"
                ),
                onHoverChanged: { [weak self] hovering in
                    self?.handleHoverChanged(hovering, generation: gen)
                },
                onProvideDragItem: { [weak self] in
                    self?.ensureImageFlushedSync(cgImage: cgImage, preEncodedPNG: pngData, to: dragFileURL)
                    return NSItemProvider(object: dragFileURL as NSURL)
                },
                onPreviewTap: { [weak self] in
                    guard let img = self?.currentImage else { return }
                    self?.dismiss()
                    onPin(img)
                },
                onSave: { [weak self] in
                    guard let img = self?.currentImage else { return }
                    self?.dismiss()
                    onSave(img)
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
                onTranslate: { [weak self] in
                    guard let img = self?.currentImage else { return }
                    self?.dismiss()
                    onTranslate(img)
                },
                onVisionAI: onVisionAI.map { cb in
                    { [weak self] in
                        guard let img = self?.currentImage else { return }
                        self?.dismiss()
                        cb(img)
                    }
                },
                onSendToDropShelf: onSendToDropShelf.map { cb in
                    { [weak self] in
                        self?.ensureImageFlushedSync(cgImage: cgImage, preEncodedPNG: pngData, to: dragFileURL)
                        self?.dismiss()
                        cb(dragFileURL)
                    }
                },
                onPrimaryCopy: { [weak self] in
                    guard let img = self?.currentImage else { return }
                    onCopy(img)
                    self?.dismiss()
                },
                onRecTrim: nil,
                onRecShareLAN: nil,
                onRecReveal: nil,
                onClose: { [weak self] in
                    self?.dismiss()
                }
            )

        case .recording(let rec, let thumbnail, let alreadyCopied, let onCopyFile, let onOpen, let onReveal, let onTrim, let onShareLAN):
            return CaptureQuickAccessCardView(
                kind: .recording(
                    record: rec,
                    thumbnail: thumbnail,
                    alreadyCopied: alreadyCopied
                ),
                onHoverChanged: { [weak self] hovering in
                    self?.handleHoverChanged(hovering, generation: gen)
                },
                onProvideDragItem: {
                    NSItemProvider(object: rec.url as NSURL)
                },
                onPreviewTap: { [weak self] in
                    self?.dismiss()
                    onOpen(rec)
                },
                onSave: nil,
                onBeautify: nil,
                onPin: nil,
                onOCR: nil,
                onTranslate: nil,
                onVisionAI: nil,
                onSendToDropShelf: nil,
                onPrimaryCopy: { [weak self] in
                    onCopyFile(rec)
                    self?.dismiss()
                },
                onRecTrim: (rec.format == .mp4 ? onTrim.map { cb in
                    { [weak self] in
                        self?.dismiss()
                        cb(rec)
                    }
                } : nil),
                onRecShareLAN: onShareLAN.map { cb in
                    { [weak self] in
                        self?.dismiss()
                        cb(rec)
                    }
                },
                onRecReveal: { [weak self] in
                    self?.dismiss()
                    onReveal(rec)
                },
                onClose: { [weak self] in
                    self?.dismiss()
                }
            )
        }
    }

    private func handleHoverChanged(_ hovering: Bool, generation gen: UInt64) {
        self.isHovering = hovering
        if hovering {
            self.dismissTask?.cancel()
        } else {
            self.scheduleDismiss(generation: gen)
        }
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
        currentImage = nil
        currentRecording = nil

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
            try? await Task.sleep(for: .seconds(7.5))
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

    /// Dismisses on Esc ONLY when this Quick Access panel itself is hovered or key — never steals Esc from sibling windows or external apps.
    private func installEscMonitor() {
        if let localKeyMonitor {
            NSEvent.removeMonitor(localKeyMonitor)
            self.localKeyMonitor = nil
        }
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self,
                  let p = self.panel,
                  p.isVisible,
                  event.keyCode == 53,
                  (self.isHovering || event.window === p) else {
                return event
            }
            self.dismiss()
            return nil
        }
    }

    private func makeTempFileURL() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("OmniKit_Quick_\(UUID().uuidString.prefix(8)).png")
    }

    private func ensureImageFlushedSync(cgImage: CGImage, preEncodedPNG: Data?, to url: URL) {
        if FileManager.default.fileExists(atPath: url.path) { return }
        if let data = preEncodedPNG ?? NSBitmapImageRep(cgImage: cgImage).representation(using: .png, properties: [:]) {
            try? data.write(to: url, options: .atomic)
        }
    }

    private func writeTempPNGAsync(cgImage: CGImage, preEncodedPNG: Data?, to url: URL) {
        DispatchQueue.global(qos: .userInitiated).async {
            if FileManager.default.fileExists(atPath: url.path) { return }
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

private struct CaptureQuickAccessCardView: View {
    enum CardKind {
        case image(nsImage: NSImage, alreadyCopied: Bool, pixelLabel: String)
        case recording(record: ScreenRecordingRecord, thumbnail: NSImage?, alreadyCopied: Bool)
    }

    let kind: CardKind
    let onHoverChanged: (Bool) -> Void
    let onProvideDragItem: () -> NSItemProvider
    let onPreviewTap: () -> Void
    let onSave: (() -> Void)?
    let onBeautify: (() -> Void)?
    let onPin: (() -> Void)?
    let onOCR: (() -> Void)?
    let onTranslate: (() -> Void)?
    let onVisionAI: (() -> Void)?
    let onSendToDropShelf: (() -> Void)?
    let onPrimaryCopy: () -> Void
    let onRecTrim: (() -> Void)?
    let onRecShareLAN: (() -> Void)?
    let onRecReveal: (() -> Void)?
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            ZStack(alignment: .topTrailing) {
                previewArea
                    .frame(maxWidth: .infinity, maxHeight: 112)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(alignment: .bottomLeading) {
                        badgeOverlay
                            .padding(5)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { onPreviewTap() }
                    .onDrag { onProvideDragItem() }

                Button(action: { onClose() }) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 16))
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(OmniInteractiveButtonStyle())
                .padding(4)
            }

            HStack(spacing: 4) {
                switch kind {
                case .image(_, let alreadyCopied, _):
                    if let onSave {
                        iconButton("square.and.arrow.down", help: OmniL10n.loc("保存 PNG"), tint: .secondary, action: onSave)
                    }
                    if let onBeautify {
                        iconButton("photo.artframe", help: OmniL10n.loc("美化"), tint: .teal, action: onBeautify)
                    }
                    if let onPin {
                        iconButton("pin.fill", help: OmniL10n.loc("贴图"), tint: .orange, action: onPin)
                    }
                    if let onOCR {
                        iconButton("text.viewfinder", help: "OCR", tint: .blue, action: onOCR)
                    }
                    if let onTranslate {
                        iconButton("character.book.closed.fill", help: OmniL10n.loc("翻译"), tint: .indigo, action: onTranslate)
                    }
                    if let onVisionAI {
                        iconButton("sparkles", help: OmniL10n.loc("AI 识图"), tint: .purple, action: onVisionAI)
                    }
                    if let onSendToDropShelf {
                        iconButton("tray.and.arrow.down.fill", help: OmniL10n.loc("中转站"), tint: .cyan, action: onSendToDropShelf)
                    }
                    Spacer(minLength: 0)
                    Button(action: onPrimaryCopy) {
                        Label(
                            alreadyCopied ? OmniL10n.loc("已复制") : OmniL10n.loc("复制"),
                            systemImage: alreadyCopied ? "checkmark" : "doc.on.doc"
                        )
                        .font(.system(size: 10.5, weight: .semibold))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(alreadyCopied ? Color.green.opacity(0.85) : Color.accentColor))
                        .foregroundStyle(.white)
                    }
                    .buttonStyle(OmniInteractiveButtonStyle())

                case .recording(let rec, _, let alreadyCopied):
                    if let onRecTrim {
                        iconButton("scissors", help: OmniL10n.loc("裁剪"), tint: .orange, action: onRecTrim)
                    }
                    if let onRecShareLAN {
                        iconButton("wifi.router", help: OmniL10n.loc("快传"), tint: .cyan, action: onRecShareLAN)
                    }
                    if let onRecReveal {
                        iconButton("folder", help: OmniL10n.loc("访达定位"), tint: .secondary, action: onRecReveal)
                    }
                    iconButton("play.fill", help: OmniL10n.loc("预览"), tint: .blue, action: onPreviewTap)
                    Spacer(minLength: 0)
                    Button(action: onPrimaryCopy) {
                        Label(
                            alreadyCopied ? OmniL10n.loc("已复制") : OmniL10n.loc("复制"),
                            systemImage: alreadyCopied ? "checkmark" : "doc.on.doc"
                        )
                        .font(.system(size: 10.5, weight: .semibold))
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(alreadyCopied ? Color.green.opacity(0.85) : Color.accentColor))
                        .foregroundStyle(.white)
                    }
                    .buttonStyle(OmniInteractiveButtonStyle())
                    .help(rec.url.lastPathComponent)
                }
            }
        }
        .padding(10)
        .frame(width: 336, height: 192)
        .omniGlassSurface(RoundedRectangle(cornerRadius: 14, style: .continuous), material: .regularMaterial)
        .onHover { onHoverChanged($0) }
    }

    @ViewBuilder
    private var previewArea: some View {
        switch kind {
        case .image(let nsImage, _, _):
            Image(nsImage: nsImage)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: .fit)
        case .recording(_, let thumb, _):
            if let thumb {
                Image(nsImage: thumb)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    Color.black.opacity(0.28)
                    Image(systemName: "film")
                        .font(.system(size: 24))
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    @ViewBuilder
    private var badgeOverlay: some View {
        switch kind {
        case .image(_, _, let pixelLabel):
            HStack(spacing: 4) {
                Image(systemName: "hand.draw.fill")
                    .font(.system(size: 9))
                Text(pixelLabel)
                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 2.5)
            .background(Capsule().fill(Color.black.opacity(0.62)))
            .foregroundStyle(.white)
        case .recording(let rec, _, _):
            HStack(spacing: 4) {
                Image(systemName: "hand.draw.fill")
                    .font(.system(size: 9))
                Text("\(rec.format.rawValue.uppercased()) · \(SystemMetricsFormatter.formatBytes(UInt64(max(0, rec.fileSizeBytes))))")
                    .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 2.5)
            .background(Capsule().fill(Color.black.opacity(0.62)))
            .foregroundStyle(.white)
        }
    }

    private func iconButton(_ icon: String, help: String, tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 11.5, weight: .semibold))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(tint)
                .frame(width: 26, height: 26)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.primary.opacity(0.08)))
        }
        .buttonStyle(OmniInteractiveButtonStyle())
        .help(help)
    }
}
