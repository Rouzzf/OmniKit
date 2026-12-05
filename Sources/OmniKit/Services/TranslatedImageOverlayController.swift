import AppKit
import OmniKitCore

/// Shows a screenshot with its translation rendered in place: every OCR line's box gets a
/// translated label drawn over the original text, plus an optional side-by-side对照 list.
@MainActor
final class TranslatedImageOverlayController: NSObject, NSWindowDelegate {
    struct Line {
        let original: String
        let translation: String
        let box: CGRect // Vision-normalized (bottom-left origin)
    }

    private let image: CGImage
    private let lines: [Line]
    private var window: NSWindow?
    private var imageContainer: NSView?
    private var sideTextView: NSTextView?
    private var compareButton: NSButton?
    private var showingCompare = false
    private var escMonitor: Any?

    init(image: CGImage, lines: [(original: String, translation: String, box: CGRect)]) {
        self.image = image
        self.lines = lines.map { Line(original: $0.original, translation: $0.translation, box: $0.box) }
        super.init()
    }

    func show() {
        let imageW = CGFloat(image.width)
        let imageH = CGFloat(image.height)
        let scale = min(1.0, min(980 / max(1, imageW), 680 / max(1, imageH)))
        let displayW = max(200, imageW * scale)
        let displayH = max(120, imageH * scale)
        let windowW = max(480, displayW)
        let barH: CGFloat = 40
        let contentSize = NSSize(width: windowW, height: displayH + barH)

        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: contentSize),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = OmniL10n.loc("截图翻译 · 原位对照")
        window.level = .floating
        window.delegate = self
        window.isReleasedWhenClosed = false

        let root = NSView(frame: NSRect(origin: .zero, size: contentSize))
        root.wantsLayer = true
        root.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor

        let containerX = floor((windowW - displayW) / 2)
        let container = NSView(frame: NSRect(x: containerX, y: barH, width: displayW, height: displayH))
        container.wantsLayer = true
        container.layer?.backgroundColor = NSColor.black.cgColor
        let imageView = NSImageView(frame: container.bounds)
        imageView.image = NSImage(cgImage: image, size: NSSize(width: displayW, height: displayH))
        imageView.imageScaling = .scaleAxesIndependently
        container.addSubview(imageView)

        for line in lines {
            let boxW = max(24, line.box.width * displayW)
            let boxH = max(12, line.box.height * displayH)
            let x = max(2, min(displayW - 26, line.box.minX * displayW))
            let y = line.box.minY * displayH
            let font = NSFont.systemFont(ofSize: min(26, max(9, boxH * 0.68)), weight: .medium)
            let maxAvailW = max(24, displayW - x - 2)
            let width = min(maxAvailW, max(min(boxW, maxAvailW), min(460, CGFloat(line.translation.count) * boxH * 0.62 + 24)))
            let innerW = max(12, width - 12)
            let label = NSTextField(labelWithString: line.translation)
            label.font = font
            label.textColor = .white
            label.isBezeled = false
            label.drawsBackground = false
            label.lineBreakMode = .byWordWrapping
            label.maximumNumberOfLines = 2
            label.toolTip = line.original
            label.preferredMaxLayoutWidth = innerW
            let textH = ceil(label.sizeThatFits(NSSize(width: innerW, height: .greatestFiniteMagnitude)).height)
            let chipH = min(displayH - 4, min(boxH * 2.3, max(boxH + 4, textH + 6)))
            let chipY = max(2, min(displayH - chipH - 2, y - 1))
            let chip = NSView(frame: NSRect(x: x, y: chipY, width: width, height: chipH))
            chip.wantsLayer = true
            chip.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.72).cgColor
            chip.layer?.cornerRadius = 6
            label.frame = NSRect(x: 6, y: max(0, (chipH - textH) / 2), width: innerW, height: textH)
            chip.addSubview(label)
            container.addSubview(chip)
        }
        root.addSubview(container)
        imageContainer = container

        let copyTranslation = NSButton(title: OmniL10n.loc("复制译文"), target: self, action: #selector(copyTranslationTapped))
        copyTranslation.bezelStyle = .rounded
        copyTranslation.controlSize = .small
        copyTranslation.frame = NSRect(x: 10, y: 7, width: 86, height: 26)
        root.addSubview(copyTranslation)

        let copyPairs = NSButton(title: OmniL10n.loc("复制对照"), target: self, action: #selector(copyPairsTapped))
        copyPairs.bezelStyle = .rounded
        copyPairs.controlSize = .small
        copyPairs.frame = NSRect(x: 104, y: 7, width: 86, height: 26)
        root.addSubview(copyPairs)

        let compare = NSButton(title: OmniL10n.loc("对照列表"), target: self, action: #selector(toggleCompareTapped))
        compare.bezelStyle = .rounded
        compare.controlSize = .small
        compare.frame = NSRect(x: 198, y: 7, width: 86, height: 26)
        root.addSubview(compare)
        compareButton = compare

        let hint = NSTextField(labelWithString: OmniL10n.loc("悬停译文可查看原文"))
        hint.font = .systemFont(ofSize: 11)
        hint.textColor = .secondaryLabelColor
        hint.frame = NSRect(x: 292, y: 12, width: 180, height: 16)
        root.addSubview(hint)

        window.contentView = root
        window.center()
        self.window = window
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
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
        window?.close()
        window = nil
    }

    func windowWillClose(_ notification: Notification) {
        if let escMonitor {
            NSEvent.removeMonitor(escMonitor)
            self.escMonitor = nil
        }
        window = nil
    }

    @objc private func copyTranslationTapped() {
        let text = lines.map(\.translation).joined(separator: "\n")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        ToastHUDController.shared.show(message: OmniL10n.loc("译文已复制"), symbol: "doc.on.clipboard.fill", accent: .green)
    }

    @objc private func copyPairsTapped() {
        let text = lines.map { "\($0.original)\n\($0.translation)" }.joined(separator: "\n\n")
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        ToastHUDController.shared.show(message: OmniL10n.loc("对照文本已复制"), symbol: "doc.on.clipboard.fill", accent: .green)
    }

    @objc private func toggleCompareTapped() {
        guard let window, let container = imageContainer else { return }
        showingCompare.toggle()
        var frame = window.frame
        let sideWidth: CGFloat = 340
        if showingCompare {
            let sideX = max(container.frame.maxX, window.contentView?.bounds.width ?? container.frame.maxX)
            let scroll = NSScrollView(frame: NSRect(x: sideX, y: 40, width: sideWidth, height: container.frame.height))
            scroll.hasVerticalScroller = true
            scroll.borderType = .noBorder
            let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: sideWidth, height: container.frame.height))
            textView.isEditable = false
            textView.font = .systemFont(ofSize: 12)
            textView.textContainerInset = NSSize(width: 10, height: 10)
            textView.string = lines.map { "\($0.original)\n→ \($0.translation)" }.joined(separator: "\n\n")
            textView.textContainer?.widthTracksTextView = true
            textView.isVerticallyResizable = true
            textView.autoresizingMask = [.width]
            scroll.documentView = textView
            window.contentView?.addSubview(scroll)
            sideTextView = textView
            frame.size.width += sideWidth
            window.setFrame(frame, display: true, animate: true)
        } else {
            sideTextView?.enclosingScrollView?.removeFromSuperview()
            sideTextView = nil
            frame.size.width -= sideWidth
            window.setFrame(frame, display: true, animate: true)
        }
    }
}
