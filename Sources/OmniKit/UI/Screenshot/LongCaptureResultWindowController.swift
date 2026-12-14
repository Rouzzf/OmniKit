import AppKit
import OmniKitCore
import SwiftUI
import Vision

private enum LongCaptureZoomMode: Int, CaseIterable, Identifiable {
    case half = 0
    case fitWidth = 1
    case actual = 2

    var id: Int { rawValue }
}

@Observable
@MainActor
private final class LongCaptureSessionState {
    var cgImage: CGImage
    var nsImage: NSImage
    var undoStack: [CGImage] = []
    var isRedacting = false
    var dragFileURL: URL?

    init(cgImage: CGImage) {
        self.cgImage = cgImage
        self.nsImage = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
    }

    func pushImage(_ next: CGImage) {
        undoStack.append(cgImage)
        cgImage = next
        nsImage = NSImage(cgImage: next, size: NSSize(width: next.width, height: next.height))
        dragFileURL = nil
    }

    func undo() {
        guard let prev = undoStack.popLast() else { return }
        cgImage = prev
        nsImage = NSImage(cgImage: prev, size: NSSize(width: prev.width, height: prev.height))
        dragFileURL = nil
    }
}

@MainActor
final class LongCaptureResultWindowController: NSObject, NSWindowDelegate {
    private let session: LongCaptureSessionState
    private let wasSingleFrameStatic: Bool
    private let onCopy: (CGImage) -> Void
    private let onSave: (CGImage) -> Void
    private let onPin: (CGImage) -> Void
    private let onOCR: (CGImage) -> Void
    private let onTranslate: (CGImage) -> Void
    private let onBeautify: ((CGImage) -> Void)?
    private let onVisionAI: ((CGImage) -> Void)?
    private let onSendToDropShelf: ((CGImage) -> Void)?
    private let onClosed: (LongCaptureResultWindowController) -> Void

    private var window: NSWindow?
    private var keyMonitor: Any?

    init(
        cgImage: CGImage,
        wasSingleFrameStatic: Bool,
        appearance: NSAppearance? = nil,
        onCopy: @escaping (CGImage) -> Void,
        onSave: @escaping (CGImage) -> Void,
        onPin: @escaping (CGImage) -> Void,
        onOCR: @escaping (CGImage) -> Void,
        onTranslate: @escaping (CGImage) -> Void,
        onBeautify: ((CGImage) -> Void)? = nil,
        onVisionAI: ((CGImage) -> Void)? = nil,
        onSendToDropShelf: ((CGImage) -> Void)? = nil,
        onClosed: @escaping (LongCaptureResultWindowController) -> Void
    ) {
        self.session = LongCaptureSessionState(cgImage: cgImage)
        self.wasSingleFrameStatic = wasSingleFrameStatic
        self.onCopy = onCopy
        self.onSave = onSave
        self.onPin = onPin
        self.onOCR = onOCR
        self.onTranslate = onTranslate
        self.onBeautify = onBeautify
        self.onVisionAI = onVisionAI
        self.onSendToDropShelf = onSendToDropShelf
        self.onClosed = onClosed
        super.init()
        buildWindow(appearance: appearance)
    }

    func show() {
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func close() {
        removeKeyMonitor()
        window?.delegate = nil
        window?.orderOut(nil)
        window?.close()
        window = nil
        onClosed(self)
    }

    func windowWillClose(_ notification: Notification) {
        removeKeyMonitor()
        window?.delegate = nil
        window = nil
        onClosed(self)
    }

    private func removeKeyMonitor() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
    }

    private func runSmartRedact() {
        guard !session.isRedacting else { return }
        session.isRedacting = true
        let img = session.cgImage
        Task { @MainActor [weak self] in
            defer { self?.session.isRedacting = false }
            let redacted = await Task.detached(priority: .userInitiated) {
                Self.redactSensitiveRegionsSync(in: img)
            }.value
            guard let self else { return }
            if let redacted {
                self.session.pushImage(redacted.image)
                ToastHUDController.shared.show(
                    message: OmniL10n.locf("已自动打码 %@ 处敏感信息（⌘Z 可撤销）", "\(redacted.count)"),
                    symbol: "eye.slash.fill",
                    accent: .green
                )
            } else {
                ToastHUDController.shared.show(
                    message: OmniL10n.loc("未检测到敏感信息（API Key / 手机号 / 邮箱 / IP）"),
                    symbol: "checkmark.shield",
                    accent: .secondary
                )
            }
        }
    }

    private nonisolated static func redactSensitiveRegionsSync(in img: CGImage) -> (image: CGImage, count: Int)? {
        let req = VNRecognizeTextRequest()
        req.recognitionLevel = .accurate
        req.recognitionLanguages = ["zh-Hans", "zh-Hant", "en-US", "ja-JP", "ko-KR"]
        let handler = VNImageRequestHandler(cgImage: img, options: [:])
        guard (try? handler.perform([req])) != nil,
              let observations = req.results else {
            return nil
        }

        let w = img.width
        let h = img.height
        var boxes: [CGRect] = []
        for obs in observations {
            guard let top = obs.topCandidates(1).first else { continue }
            for match in SensitiveDataDetector.detect(in: top.string) {
                if let boxObs = try? top.boundingBox(for: match.range) {
                    let vb = boxObs.boundingBox
                    // Vision normalized origin is bottom-left; CGContext pixel coordinates also use bottom-left origin.
                    let rawRect = CGRect(
                        x: vb.minX * CGFloat(w),
                        y: vb.minY * CGFloat(h),
                        width: vb.width * CGFloat(w),
                        height: vb.height * CGFloat(h)
                    ).insetBy(dx: -4, dy: -3).intersection(CGRect(x: 0, y: 0, width: w, height: h))
                    if !rawRect.isNull && rawRect.width >= 4 && rawRect.height >= 4 {
                        boxes.append(rawRect)
                    }
                }
            }
        }
        guard !boxes.isEmpty else { return nil }

        let space = img.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: w,
            height: h,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
        ctx.setFillColor(NSColor.black.cgColor)
        for box in boxes {
            let path = CGPath(roundedRect: box, cornerWidth: 4, cornerHeight: 4, transform: nil)
            ctx.addPath(path)
            ctx.fillPath()
        }
        guard let output = ctx.makeImage() else { return nil }
        return (output, boxes.count)
    }

    private func buildWindow(appearance: NSAppearance?) {
        let vis = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 800)
        let initW = min(max(840, CGFloat(session.cgImage.width) * 0.55 + 64), vis.width * 0.90)
        let initH = min(max(540, CGFloat(session.cgImage.height) * 0.55 + 100), vis.height * 0.88)

        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: initW, height: initH),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        win.title = OmniL10n.loc("长截图预览与后处理")
        win.center()
        win.appearance = appearance
        win.isReleasedWhenClosed = false
        win.minSize = NSSize(width: 780, height: 420)
        win.delegate = self

        let view = LongCapturePreviewView(
            session: session,
            wasSingleFrameStatic: wasSingleFrameStatic,
            onCopy: { [weak self] in
                guard let self else { return }
                self.onCopy(self.session.cgImage)
            },
            onSave: { [weak self] in
                guard let self else { return }
                self.onSave(self.session.cgImage)
            },
            onPin: { [weak self] in
                guard let self else { return }
                self.onPin(self.session.cgImage)
            },
            onOCR: { [weak self] in
                guard let self else { return }
                self.onOCR(self.session.cgImage)
            },
            onTranslate: { [weak self] in
                guard let self else { return }
                self.onTranslate(self.session.cgImage)
            },
            onRedact: { [weak self] in
                self?.runSmartRedact()
            },
            onBeautify: onBeautify.map { cb in
                { [weak self] in
                    guard let self else { return }
                    cb(self.session.cgImage)
                }
            },
            onVisionAI: onVisionAI.map { cb in
                { [weak self] in
                    guard let self else { return }
                    cb(self.session.cgImage)
                }
            },
            onSendToDropShelf: onSendToDropShelf.map { cb in
                { [weak self] in
                    guard let self else { return }
                    cb(self.session.cgImage)
                }
            }
        )
        win.contentViewController = NSHostingController(rootView: view)
        self.window = win

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let win = self.window, win.isKeyWindow, event.window === win else {
                return event
            }
            let cmd = event.modifierFlags.contains(.command)
            let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""
            if event.keyCode == 53 || (cmd && chars == "w") {
                self.close()
                return nil
            }
            if cmd && chars == "z" {
                self.session.undo()
                return nil
            }
            if cmd && chars == "s" {
                self.onSave(self.session.cgImage)
                return nil
            }
            if cmd && chars == "c" {
                self.onCopy(self.session.cgImage)
                return nil
            }
            if !cmd && chars == "m" {
                self.runSmartRedact()
                return nil
            }
            return event
        }
    }
}

private struct LongCapturePreviewView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Bindable var session: LongCaptureSessionState
    let wasSingleFrameStatic: Bool
    let onCopy: () -> Void
    let onSave: () -> Void
    let onPin: () -> Void
    let onOCR: () -> Void
    let onTranslate: () -> Void
    let onRedact: () -> Void
    let onBeautify: (() -> Void)?
    let onVisionAI: (() -> Void)?
    let onSendToDropShelf: (() -> Void)?

    @State private var zoomMode: LongCaptureZoomMode = .fitWidth

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                OmniBadge(text: "\(session.cgImage.width) × \(session.cgImage.height) px", color: .pink)
                    .fixedSize()

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        OmniSegmentedControl(
                            options: [
                                (.half, "50%"),
                                (.fitWidth, OmniL10n.loc("适配宽度")),
                                (.actual, "100%"),
                            ],
                            selection: $zoomMode
                        )
                        .fixedSize()

                        OmniActionButton(title: OmniL10n.loc("打码"), systemImage: "eye.slash.fill", role: .secondary, height: 26, action: onRedact)
                            .disabled(session.isRedacting)
                            .help(OmniL10n.loc("一键智能打码敏感信息 (M)"))
                            .fixedSize()
                        if !session.undoStack.isEmpty {
                            Button {
                                session.undo()
                            } label: {
                                Image(systemName: "arrow.uturn.backward")
                                    .font(.system(size: 12))
                                    .frame(width: 26, height: 26)
                                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.08)))
                            }
                            .buttonStyle(OmniInteractiveButtonStyle())
                            .help(OmniL10n.loc("撤销打码 (⌘Z)"))
                        }

                        OmniActionButton(title: OmniL10n.loc("贴图"), systemImage: "pin.fill", role: .secondary, height: 26, action: onPin)
                            .fixedSize()
                        if let onBeautify {
                            OmniActionButton(title: OmniL10n.loc("美化"), systemImage: "photo.artframe", role: .secondary, height: 26, action: onBeautify)
                                .fixedSize()
                        }
                        OmniActionButton(title: "OCR", systemImage: "text.viewfinder", role: .secondary, height: 26, action: onOCR)
                            .fixedSize()
                        OmniActionButton(title: OmniL10n.loc("翻译"), systemImage: "character.book.closed.fill", role: .secondary, height: 26, action: onTranslate)
                            .fixedSize()
                        if let onVisionAI {
                            OmniActionButton(title: "AI", systemImage: "sparkles", role: .secondary, height: 26, action: onVisionAI)
                                .fixedSize()
                        }
                        if let onSendToDropShelf {
                            OmniActionButton(title: OmniL10n.loc("中转站"), systemImage: "tray.and.arrow.down.fill", role: .secondary, height: 26, action: onSendToDropShelf)
                                .fixedSize()
                        }
                    }
                }

                OmniActionButton(title: OmniL10n.loc("复制"), systemImage: "doc.on.doc", role: .secondary, height: 26, action: onCopy)
                    .fixedSize()
                OmniActionButton(title: OmniL10n.loc("保存 PNG"), systemImage: "square.and.arrow.down", role: .primary, height: 26, action: onSave)
                    .fixedSize()
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(OmniPalette.subtleSurface(colorScheme))

            if wasSingleFrameStatic {
                HStack(spacing: 6) {
                    Image(systemName: "info.circle.fill")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.orange)
                    Text(OmniL10n.loc("页面未检测到滚动，仅捕获当前画面"))
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.orange)
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
                .background(Color.orange.opacity(0.10))
            }

            Divider().opacity(0.5)

            GeometryReader { geo in
                ScrollView([.vertical, .horizontal]) {
                    HStack {
                        Spacer(minLength: 0)
                        Group {
                            switch zoomMode {
                            case .fitWidth:
                                let targetW = max(240, geo.size.width - 36)
                                let ratio = CGFloat(session.cgImage.height) / max(1, CGFloat(session.cgImage.width))
                                Image(nsImage: session.nsImage)
                                    .resizable()
                                    .interpolation(.high)
                                    .frame(width: min(targetW, CGFloat(session.cgImage.width)), height: min(targetW, CGFloat(session.cgImage.width)) * ratio)
                            case .half:
                                Image(nsImage: session.nsImage)
                                    .resizable()
                                    .interpolation(.high)
                                    .frame(width: CGFloat(session.cgImage.width) * 0.5, height: CGFloat(session.cgImage.height) * 0.5)
                            case .actual:
                                Image(nsImage: session.nsImage)
                                    .resizable()
                                    .interpolation(.none)
                                    .frame(width: CGFloat(session.cgImage.width), height: CGFloat(session.cgImage.height))
                            }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
                        .onDrag {
                            let url = ensureDragFileURL()
                            return NSItemProvider(object: url as NSURL)
                        }
                        .padding(18)
                        Spacer(minLength: 0)
                    }
                    .frame(minWidth: geo.size.width)
                }
            }
            .background(colorScheme == .dark ? Color.black.opacity(0.35) : Color.black.opacity(0.06))
        }
    }

    private func ensureDragFileURL() -> URL {
        if let existing = session.dragFileURL, FileManager.default.fileExists(atPath: existing.path) {
            return existing
        }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("OmniKit_LongCapture_\(UUID().uuidString.prefix(8)).png")
        let rep = NSBitmapImageRep(cgImage: session.cgImage)
        if let data = rep.representation(using: .png, properties: [:]) {
            try? data.write(to: url, options: .atomic)
        }
        session.dragFileURL = url
        return url
    }
}
