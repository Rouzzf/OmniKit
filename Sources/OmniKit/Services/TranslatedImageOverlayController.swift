import AppKit
import OmniKitCore
import SwiftUI

/// Shows a screenshot with its translation rendered in place over each OCR line box,
/// paired with a native SwiftUI glass toolbar and collapsible bilingual side drawer.
@MainActor
final class TranslatedImageOverlayController: NSObject, NSWindowDelegate {
    struct Line: Identifiable {
        let id = UUID()
        let original: String
        let translation: String
        let box: CGRect // Vision-normalized (bottom-left origin)
    }

    var onClosed: (() -> Void)?
    private let image: CGImage
    private let lines: [Line]
    private var window: NSWindow?
    private var escMonitor: Any?

    deinit {
        if let escMonitor {
            NSEvent.removeMonitor(escMonitor)
        }
    }

    init(image: CGImage, lines: [(original: String, translation: String, box: CGRect)]) {
        self.image = image
        self.lines = lines.map { Line(original: $0.original, translation: $0.translation, box: $0.box) }
        super.init()
    }

    func show() {
        let backingScale = NSScreen.main?.backingScaleFactor ?? 2.0
        let ptW = max(1, CGFloat(image.width) / backingScale)
        let ptH = max(1, CGFloat(image.height) / backingScale)
        let fitScale = min(1.8, min(880 / ptW, 620 / ptH))
        let initW = max(600, min(980, (ptW * fitScale).rounded() + 48))
        let initH = max(360, min(720, (ptH * fitScale).rounded() + 92))

        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: initW, height: initH),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        win.title = OmniL10n.loc("截图翻译 · 原位对照")
        win.level = .floating
        win.minSize = NSSize(width: 560, height: 320)
        win.appearance = NSApp.appearance
        win.delegate = self
        win.isReleasedWhenClosed = false

        let view = TranslatedImageOverlayView(
            image: image,
            lines: lines,
            onCopyTranslation: { [weak self] in self?.copyTranslationTapped() },
            onCopyPairs: { [weak self] in self?.copyPairsTapped() },
            onClose: { [weak self] in self?.close() }
        )
        win.contentViewController = NSHostingController(rootView: view)
        win.center()
        self.window = win
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)

        if let escMonitor { NSEvent.removeMonitor(escMonitor) }
        escMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let win = self.window, event.window === win, event.keyCode == 53 else {
                return event
            }
            self.close()
            return nil
        }
    }

    func close() {
        if let escMonitor {
            NSEvent.removeMonitor(escMonitor)
            self.escMonitor = nil
        }
        window?.delegate = nil
        window?.orderOut(nil)
        window?.close()
        window = nil
        let cb = onClosed
        onClosed = nil
        cb?()
    }

    func windowWillClose(_ notification: Notification) {
        if let escMonitor {
            NSEvent.removeMonitor(escMonitor)
            self.escMonitor = nil
        }
        window = nil
        let cb = onClosed
        onClosed = nil
        cb?()
    }

    private func copyTranslationTapped() {
        let text = lines.map(\.translation).joined(separator: "\n")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        ToastHUDController.shared.show(message: OmniL10n.loc("译文已复制"), symbol: "doc.on.clipboard.fill", accent: .green)
    }

    private func copyPairsTapped() {
        let text = lines.map { "\($0.original)\n\($0.translation)" }.joined(separator: "\n\n")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        ToastHUDController.shared.show(message: OmniL10n.loc("对照文本已复制"), symbol: "doc.on.clipboard.fill", accent: .green)
    }
}

private struct TranslatedImageOverlayView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let image: CGImage
    let lines: [TranslatedImageOverlayController.Line]
    let onCopyTranslation: () -> Void
    let onCopyPairs: () -> Void
    let onClose: () -> Void

    @State private var showChips = true
    @State private var showCompareList = false

    private var nsImage: NSImage {
        NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                GeometryReader { geo in
                    let imgAspect = CGFloat(max(1, image.width)) / CGFloat(max(1, image.height))
                    let availW = max(120, geo.size.width - 24)
                    let availH = max(80, geo.size.height - 24)
                    let fitW: CGFloat = (availW / availH > imgAspect) ? availH * imgAspect : availW
                    let fitH: CGFloat = fitW / imgAspect

                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color.black.opacity(colorScheme == .dark ? 0.35 : 0.08))

                        ZStack(alignment: .topLeading) {
                            Image(nsImage: nsImage)
                                .resizable()
                                .interpolation(.high)
                                .frame(width: fitW, height: fitH)

                            if showChips {
                                ForEach(lines) { line in
                                    let boxW = max(24, line.box.width * fitW)
                                    let boxH = max(14, line.box.height * fitH)
                                    let chipX = max(2, min(fitW - 28, line.box.minX * fitW))
                                    let chipY = max(2, min(fitH - boxH - 2, (1.0 - line.box.maxY) * fitH))
                                    let maxAvailW = max(28, fitW - chipX - 2)
                                    let chipW = min(maxAvailW, max(boxW, min(420, CGFloat(line.translation.count) * boxH * 0.62 + 22)))
                                    let fontSize = min(22, max(9.5, boxH * 0.65))

                                    Text(line.translation)
                                        .font(.system(size: fontSize, weight: .medium))
                                        .foregroundStyle(.white)
                                        .lineLimit(2)
                                        .multilineTextAlignment(.leading)
                                        .padding(.horizontal, 6)
                                        .padding(.vertical, 2)
                                        .frame(minWidth: min(boxW, chipW), maxWidth: chipW, alignment: .leading)
                                        .background(
                                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                .fill(Color.black.opacity(0.76))
                                        )
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.5)
                                        )
                                        .help(line.original)
                                        .offset(x: chipX, y: chipY)
                                }
                            }
                        }
                        .frame(width: fitW, height: fitH)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                if showCompareList {
                    Divider().opacity(0.5)

                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 10) {
                            ForEach(lines) { line in
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(line.original)
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(.secondary)
                                        .textSelection(.enabled)
                                    Text(line.translation)
                                        .font(.system(size: 12.5, weight: .medium))
                                        .foregroundStyle(.primary)
                                        .textSelection(.enabled)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(8)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(Color.primary.opacity(0.05))
                                )
                            }
                        }
                        .padding(12)
                    }
                    .frame(width: 310)
                    .background(OmniPalette.subtleSurface(colorScheme))
                    .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }

            Divider().opacity(0.5)

            HStack(spacing: 8) {
                OmniActionButton(title: OmniL10n.loc("复制译文"), systemImage: "doc.on.doc", role: .primary, height: 26, action: onCopyTranslation)
                OmniActionButton(title: OmniL10n.loc("复制对照"), systemImage: "doc.on.doc.fill", role: .secondary, height: 26, action: onCopyPairs)
                OmniActionButton(
                    title: showCompareList ? OmniL10n.loc("收起对照") : OmniL10n.loc("对照列表"),
                    systemImage: "sidebar.right",
                    role: .secondary,
                    height: 26
                ) {
                    withAnimation(OmniMotion.animation(OmniMotion.snappy, reducedMotion: reduceMotion)) {
                        showCompareList.toggle()
                    }
                }
                OmniActionButton(
                    title: showChips ? OmniL10n.loc("显示原图") : OmniL10n.loc("显示译文"),
                    systemImage: showChips ? "eye.slash" : "eye",
                    role: .secondary,
                    height: 26
                ) {
                    withAnimation(OmniMotion.animation(OmniMotion.snappy, reducedMotion: reduceMotion)) {
                        showChips.toggle()
                    }
                }
                Spacer()
                Text(OmniL10n.loc("悬停译文可查看原文"))
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.ultraThinMaterial)
        }
        .background(OmniPalette.windowBackground(colorScheme))
    }
}
