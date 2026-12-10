import AppKit
import OmniKitCore
import SwiftUI

private enum LongCaptureZoomMode: Int, CaseIterable, Identifiable {
    case half = 0
    case fitWidth = 1
    case actual = 2

    var id: Int { rawValue }
}

@MainActor
final class LongCaptureResultWindowController: NSObject, NSWindowDelegate {
    private let cgImage: CGImage
    private let nsImage: NSImage
    private let wasSingleFrameStatic: Bool
    private let onCopy: (CGImage) -> Void
    private let onSave: (CGImage) -> Void
    private let onPin: (CGImage) -> Void
    private let onOCR: (CGImage) -> Void
    private let onTranslate: (CGImage) -> Void
    private let onBeautify: ((CGImage) -> Void)?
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
        onClosed: @escaping (LongCaptureResultWindowController) -> Void
    ) {
        self.cgImage = cgImage
        self.nsImage = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
        self.wasSingleFrameStatic = wasSingleFrameStatic
        self.onCopy = onCopy
        self.onSave = onSave
        self.onPin = onPin
        self.onOCR = onOCR
        self.onTranslate = onTranslate
        self.onBeautify = onBeautify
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

    private func buildWindow(appearance: NSAppearance?) {
        let vis = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 800)
        let initW = min(max(780, CGFloat(cgImage.width) * 0.55 + 64), vis.width * 0.88)
        let initH = min(max(520, CGFloat(cgImage.height) * 0.55 + 100), vis.height * 0.86)

        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: initW, height: initH),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        win.title = OmniL10n.loc("长截图预览")
        win.center()
        win.appearance = appearance
        win.isReleasedWhenClosed = false
        win.minSize = NSSize(width: 740, height: 420)
        win.delegate = self

        let view = LongCapturePreviewView(
            image: nsImage,
            pixelWidth: cgImage.width,
            pixelHeight: cgImage.height,
            wasSingleFrameStatic: wasSingleFrameStatic,
            onCopy: { [weak self] in
                guard let self else { return }
                self.onCopy(self.cgImage)
            },
            onSave: { [weak self] in
                guard let self else { return }
                self.onSave(self.cgImage)
            },
            onPin: { [weak self] in
                guard let self else { return }
                let img = self.cgImage
                self.onPin(img)
            },
            onOCR: { [weak self] in
                guard let self else { return }
                self.onOCR(self.cgImage)
            },
            onTranslate: { [weak self] in
                guard let self else { return }
                self.onTranslate(self.cgImage)
            },
            onBeautify: onBeautify.map { cb in
                { [weak self] in
                    guard let self else { return }
                    cb(self.cgImage)
                }
            },
            onClose: { [weak self] in
                self?.close()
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
            if cmd && chars == "s" {
                self.onSave(self.cgImage)
                return nil
            }
            if cmd && chars == "c" {
                self.onCopy(self.cgImage)
                return nil
            }
            return event
        }
    }
}

private struct LongCapturePreviewView: View {
    @Environment(\.colorScheme) private var colorScheme
    let image: NSImage
    let pixelWidth: Int
    let pixelHeight: Int
    let wasSingleFrameStatic: Bool
    let onCopy: () -> Void
    let onSave: () -> Void
    let onPin: () -> Void
    let onOCR: () -> Void
    let onTranslate: () -> Void
    let onBeautify: (() -> Void)?
    let onClose: () -> Void

    @State private var zoomMode: LongCaptureZoomMode = .fitWidth

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                OmniBadge(text: "\(pixelWidth) × \(pixelHeight) px", color: .pink)

                Spacer()

                OmniSegmentedControl(
                    options: [
                        (.half, "50%"),
                        (.fitWidth, OmniL10n.loc("适配宽度")),
                        (.actual, "100%"),
                    ],
                    selection: $zoomMode
                )

                OmniActionButton(title: OmniL10n.loc("贴图"), systemImage: "pin.fill", role: .secondary, height: 26, action: onPin)
                if let onBeautify {
                    OmniActionButton(title: OmniL10n.loc("美化"), systemImage: "photo.artframe", role: .secondary, height: 26, action: onBeautify)
                }
                OmniActionButton(title: "OCR", systemImage: "text.viewfinder", role: .secondary, height: 26, action: onOCR)
                OmniActionButton(title: OmniL10n.loc("翻译"), systemImage: "character.book.closed.fill", role: .secondary, height: 26, action: onTranslate)
                OmniActionButton(title: OmniL10n.loc("复制"), systemImage: "doc.on.doc", role: .secondary, height: 26, action: onCopy)
                OmniActionButton(title: OmniL10n.loc("保存 PNG"), systemImage: "square.and.arrow.down", role: .primary, height: 26, action: onSave)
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
                                let ratio = CGFloat(pixelHeight) / max(1, CGFloat(pixelWidth))
                                Image(nsImage: image)
                                    .resizable()
                                    .interpolation(.high)
                                    .frame(width: min(targetW, CGFloat(pixelWidth)), height: min(targetW, CGFloat(pixelWidth)) * ratio)
                            case .half:
                                Image(nsImage: image)
                                    .resizable()
                                    .interpolation(.high)
                                    .frame(width: CGFloat(pixelWidth) * 0.5, height: CGFloat(pixelHeight) * 0.5)
                            case .actual:
                                Image(nsImage: image)
                                    .resizable()
                                    .interpolation(.none)
                                    .frame(width: CGFloat(pixelWidth), height: CGFloat(pixelHeight))
                            }
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
                        .padding(18)
                        Spacer(minLength: 0)
                    }
                    .frame(minWidth: geo.size.width)
                }
            }
            .background(colorScheme == .dark ? Color.black.opacity(0.35) : Color.black.opacity(0.06))
        }
    }
}
