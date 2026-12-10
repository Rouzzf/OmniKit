import AppKit
import SwiftUI
import OmniKitCore

@MainActor
final class PinWindowController {
    private let cgImage: CGImage
    private let initialScreenRect: NSRect
    private let onOCR: ((CGImage) -> Void)?
    private let onTranslate: ((CGImage) -> Void)?
    private let onBeautify: ((CGImage) -> Void)?
    private let onVisionAI: ((CGImage) -> Void)?
    private let canVisionAI: (() -> Bool)?
    private let onClosed: (PinWindowController) -> Void
    private var panel: PinPanel?
    private var currentOpacity: Double = 1.0

    init(
        cgImage: CGImage,
        initialScreenRect: NSRect,
        onOCR: ((CGImage) -> Void)? = nil,
        onTranslate: ((CGImage) -> Void)? = nil,
        onBeautify: ((CGImage) -> Void)? = nil,
        onVisionAI: ((CGImage) -> Void)? = nil,
        canVisionAI: (() -> Bool)? = nil,
        onClosed: @escaping (PinWindowController) -> Void
    ) {
        self.cgImage = cgImage
        self.initialScreenRect = initialScreenRect
        self.onOCR = onOCR
        self.onTranslate = onTranslate
        self.onBeautify = onBeautify
        self.onVisionAI = onVisionAI
        self.canVisionAI = canVisionAI
        self.onClosed = onClosed
    }

    func showPin() {
        let p = PinPanel(
            contentRect: initialScreenRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.level = .floating
        p.isFloatingPanel = true
        p.hidesOnDeactivate = false
        p.isMovable = true
        p.isMovableByWindowBackground = true
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let toolbarView = PinToolbarView(
            onZoom: { [weak self] factor in self?.zoom(by: factor) },
            onToggleOpacity: { [weak self] in self?.toggleOpacity() },
            onCopy: { [weak self] in self?.copyImage() },
            onClose: { [weak self] in self?.closePin() }
        )

        let container = PinContainerNSView(
            frame: NSRect(origin: .zero, size: initialScreenRect.size),
            image: NSImage(cgImage: cgImage, size: initialScreenRect.size),
            toolbarView: toolbarView,
            onDoubleClick: { [weak self] in self?.closePin() },
            contextMenuBuilder: { [weak self] in self?.buildContextMenu() ?? NSMenu() }
        )

        p.contentView = container
        p.onEscapeOrClose = { [weak self] in self?.closePin() }
        p.onCopyImage = { [weak self] in self?.copyImage() }
        p.onSaveImage = { [weak self] in self?.saveImage() }
        p.onScrollZoom = { [weak self] deltaY in
            let factor = max(0.88, min(1.12, 1.0 + deltaY * 0.008))
            self?.zoom(by: factor)
        }

        p.makeKeyAndOrderFront(nil)
        panel = p
    }

    private func zoom(by factor: CGFloat) {
        guard let panel else { return }
        let current = panel.frame
        let minW: CGFloat = min(80, max(24, initialScreenRect.width))
        let maxW: CGFloat = max(400, initialScreenRect.width * 3.0)
        let newW = max(minW, min(maxW, current.width * factor))
        let ratio = newW / max(1, current.width)
        let newH = current.height * ratio
        let updated = NSRect(
            x: current.midX - newW / 2,
            y: current.midY - newH / 2,
            width: newW,
            height: newH
        )
        panel.setFrame(updated, display: true)
    }

    private func resetSize() {
        guard let panel else { return }
        let current = panel.frame
        let updated = NSRect(
            x: current.midX - initialScreenRect.width / 2,
            y: current.midY - initialScreenRect.height / 2,
            width: initialScreenRect.width,
            height: initialScreenRect.height
        )
        panel.setFrame(updated, display: true)
    }

    private func toggleOpacity() {
        setOpacity(currentOpacity > 0.75 ? 0.55 : 1.0)
    }

    private func setOpacity(_ alpha: Double) {
        currentOpacity = alpha
        panel?.alphaValue = alpha
    }

    private func copyImage() {
        let rep = NSBitmapImageRep(cgImage: cgImage)
        if let png = rep.representation(using: .png, properties: [:]) {
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setData(png, forType: .png)
            ToastHUDController.shared.show(message: OmniL10n.loc("已复制贴图"), symbol: "pin.fill", accent: .orange)
        }
    }

    private func saveImage() {
        let rep = NSBitmapImageRep(cgImage: cgImage)
        guard let pngData = rep.representation(using: .png, properties: [:]) else { return }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        let savePanel = NSSavePanel()
        savePanel.allowedContentTypes = [.png]
        savePanel.nameFieldStringValue = "OmniKit_Pin_\(formatter.string(from: Date())).png"
        NSApp.activate(ignoringOtherApps: true)
        if savePanel.runModal() == .OK, let url = savePanel.url {
            do {
                try pngData.write(to: url, options: .atomic)
                ToastHUDController.shared.show(message: OmniL10n.loc("已保存贴图"), symbol: "square.and.arrow.down", accent: .green)
            } catch {
                ToastHUDController.shared.show(
                    message: OmniL10n.locf("保存贴图失败: %@", "\(error.localizedDescription)"),
                    symbol: "exclamationmark.triangle.fill",
                    accent: .red
                )
            }
        }
    }

    private func buildContextMenu() -> NSMenu {
        let menu = NSMenu()

        let copyItem = NSMenuItem(title: OmniL10n.loc("复制贴图"), action: #selector(PinMenuActionTarget.copyAction), keyEquivalent: "c")
        copyItem.target = PinMenuActionTarget.bind(to: self, copy: { [weak self] in self?.copyImage() })
        menu.addItem(copyItem)

        let saveItem = NSMenuItem(title: OmniL10n.loc("保存为 PNG…"), action: #selector(PinMenuActionTarget.saveAction), keyEquivalent: "s")
        saveItem.target = copyItem.target
        menu.addItem(saveItem)

        menu.addItem(.separator())

        let opacitySub = NSMenu()
        for (label, alpha) in [(OmniL10n.loc("100% 不透明"), 1.0), (OmniL10n.loc("75% 半透明"), 0.75), (OmniL10n.loc("50% 半透明"), 0.50)] {
            let item = NSMenuItem(title: label, action: #selector(PinMenuActionTarget.opacityAction(_:)), keyEquivalent: "")
            item.representedObject = alpha
            item.state = abs(currentOpacity - alpha) < 0.05 ? .on : .off
            item.target = copyItem.target
            opacitySub.addItem(item)
        }
        let opacityMenuItem = NSMenuItem(title: OmniL10n.loc("透明度"), action: nil, keyEquivalent: "")
        opacityMenuItem.submenu = opacitySub
        menu.addItem(opacityMenuItem)

        let resetItem = NSMenuItem(title: OmniL10n.loc("重置为 100% 大小"), action: #selector(PinMenuActionTarget.resetAction), keyEquivalent: "")
        resetItem.target = copyItem.target
        menu.addItem(resetItem)

        menu.addItem(.separator())

        var addedExtraAction = false
        if onOCR != nil {
            let ocrItem = NSMenuItem(title: OmniL10n.loc("OCR 识字"), action: #selector(PinMenuActionTarget.ocrAction), keyEquivalent: "")
            ocrItem.target = copyItem.target
            menu.addItem(ocrItem)
            addedExtraAction = true
        }
        if onTranslate != nil {
            let translateItem = NSMenuItem(title: OmniL10n.loc("原位翻译"), action: #selector(PinMenuActionTarget.translateAction), keyEquivalent: "")
            translateItem.target = copyItem.target
            menu.addItem(translateItem)
            addedExtraAction = true
        }
        if onBeautify != nil {
            let beautifyItem = NSMenuItem(title: OmniL10n.loc("美化画布…"), action: #selector(PinMenuActionTarget.beautifyAction), keyEquivalent: "")
            beautifyItem.target = copyItem.target
            menu.addItem(beautifyItem)
            addedExtraAction = true
        }
        let showVisionAI = onVisionAI != nil && (canVisionAI?() ?? true)
        if showVisionAI {
            let aiItem = NSMenuItem(title: OmniL10n.loc("AI 识图分析"), action: #selector(PinMenuActionTarget.visionAIAction), keyEquivalent: "")
            aiItem.target = copyItem.target
            menu.addItem(aiItem)
            addedExtraAction = true
        }
        if addedExtraAction {
            menu.addItem(.separator())
        }

        let closeItem = NSMenuItem(title: OmniL10n.loc("关闭贴图 (Esc / 双击)"), action: #selector(PinMenuActionTarget.closeAction), keyEquivalent: "w")
        closeItem.target = copyItem.target
        menu.addItem(closeItem)

        if let target = copyItem.target as? PinMenuActionTarget {
            target.onSave = { [weak self] in self?.saveImage() }
            target.onOpacity = { [weak self] a in self?.setOpacity(a) }
            target.onReset = { [weak self] in self?.resetSize() }
            target.onOCR = { [weak self] in
                guard let self else { return }
                self.onOCR?(self.cgImage)
            }
            target.onTranslate = { [weak self] in
                guard let self else { return }
                self.onTranslate?(self.cgImage)
            }
            target.onBeautify = { [weak self] in
                guard let self else { return }
                self.onBeautify?(self.cgImage)
            }
            target.onVisionAI = { [weak self] in
                guard let self else { return }
                self.onVisionAI?(self.cgImage)
            }
            target.onClose = { [weak self] in self?.closePin() }
            storedMenuTarget = target
        }

        return menu
    }

    private var storedMenuTarget: PinMenuActionTarget?

    func closePin() {
        panel?.orderOut(nil)
        panel = nil
        storedMenuTarget = nil
        onClosed(self)
    }
}

@MainActor
private final class PinMenuActionTarget: NSObject {
    var onCopy: (() -> Void)?
    var onSave: (() -> Void)?
    var onOpacity: ((Double) -> Void)?
    var onReset: (() -> Void)?
    var onOCR: (() -> Void)?
    var onTranslate: (() -> Void)?
    var onBeautify: (() -> Void)?
    var onVisionAI: (() -> Void)?
    var onClose: (() -> Void)?

    static func bind(to controller: PinWindowController, copy: @escaping () -> Void) -> PinMenuActionTarget {
        let t = PinMenuActionTarget()
        t.onCopy = copy
        return t
    }

    @objc func copyAction() { onCopy?() }
    @objc func saveAction() { onSave?() }
    @objc func opacityAction(_ sender: NSMenuItem) {
        if let alpha = sender.representedObject as? Double {
            onOpacity?(alpha)
        }
    }
    @objc func resetAction() { onReset?() }
    @objc func ocrAction() { onOCR?() }
    @objc func translateAction() { onTranslate?() }
    @objc func beautifyAction() { onBeautify?() }
    @objc func visionAIAction() { onVisionAI?() }
    @objc func closeAction() { onClose?() }
}

private final class PinPanel: NSPanel {
    var onEscapeOrClose: (() -> Void)?
    var onCopyImage: (() -> Void)?
    var onSaveImage: (() -> Void)?
    var onScrollZoom: ((CGFloat) -> Void)?

    override var canBecomeKey: Bool { true }

    override func scrollWheel(with event: NSEvent) {
        if !event.momentumPhase.isEmpty {
            return
        }
        if abs(event.scrollingDeltaY) > 0.25 {
            onScrollZoom?(event.scrollingDeltaY)
        } else {
            super.scrollWheel(with: event)
        }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if handlePinShortcut(event) {
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override func keyDown(with event: NSEvent) {
        if !handlePinShortcut(event) {
            super.keyDown(with: event)
        }
    }

    private func handlePinShortcut(_ event: NSEvent) -> Bool {
        let cmd = event.modifierFlags.contains(.command)
        let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""
        if event.keyCode == 53 || (cmd && chars == "w") {
            onEscapeOrClose?()
            return true
        }
        if cmd && chars == "c" {
            onCopyImage?()
            return true
        }
        if cmd && chars == "s" {
            onSaveImage?()
            return true
        }
        return false
    }
}

@MainActor
private final class PinContainerNSView: NSView {
    private let imageView: PinImageDragView
    private let toolbarHost: NSHostingView<PinToolbarView>
    private var trackingArea: NSTrackingArea?

    init(
        frame: NSRect,
        image: NSImage,
        toolbarView: PinToolbarView,
        onDoubleClick: @escaping () -> Void,
        contextMenuBuilder: @escaping () -> NSMenu
    ) {
        self.imageView = PinImageDragView(
            image: image,
            onDoubleClick: onDoubleClick,
            contextMenuBuilder: contextMenuBuilder
        )
        self.toolbarHost = NSHostingView(rootView: toolbarView)
        super.init(frame: frame)

        wantsLayer = true
        layer?.borderWidth = 1.0
        layer?.borderColor = NSColor.white.withAlphaComponent(0.28).cgColor
        layer?.cornerRadius = 6
        layer?.masksToBounds = true

        imageView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(imageView)
        NSLayoutConstraint.activate([
            imageView.leadingAnchor.constraint(equalTo: leadingAnchor),
            imageView.trailingAnchor.constraint(equalTo: trailingAnchor),
            imageView.topAnchor.constraint(equalTo: topAnchor),
            imageView.bottomAnchor.constraint(equalTo: bottomAnchor)
        ])

        toolbarHost.translatesAutoresizingMaskIntoConstraints = false
        toolbarHost.isHidden = true
        addSubview(toolbarHost)
        NSLayoutConstraint.activate([
            toolbarHost.topAnchor.constraint(equalTo: topAnchor, constant: 6),
            toolbarHost.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea {
            removeTrackingArea(trackingArea)
        }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseEntered(with event: NSEvent) {
        toolbarHost.isHidden = false
        layer?.borderColor = NSColor.controlAccentColor.withAlphaComponent(0.95).cgColor
        layer?.borderWidth = 2
    }

    override func mouseExited(with event: NSEvent) {
        toolbarHost.isHidden = true
        layer?.borderColor = NSColor.white.withAlphaComponent(0.28).cgColor
        layer?.borderWidth = 1.0
    }
}

@MainActor
private final class PinImageDragView: NSImageView {
    private let onDoubleClick: () -> Void
    private let contextMenuBuilder: () -> NSMenu

    init(
        image: NSImage,
        onDoubleClick: @escaping () -> Void,
        contextMenuBuilder: @escaping () -> NSMenu
    ) {
        self.onDoubleClick = onDoubleClick
        self.contextMenuBuilder = contextMenuBuilder
        super.init(frame: .zero)
        self.image = image
        self.imageScaling = .scaleProportionallyUpOrDown
        self.isEditable = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var mouseDownCanMoveWindow: Bool { true }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .openHand)
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeKey()
        if event.clickCount == 2 {
            onDoubleClick()
        } else {
            window?.performDrag(with: event)
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        let menu = contextMenuBuilder()
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }
}

private struct PinToolbarView: View {
    let onZoom: (CGFloat) -> Void
    let onToggleOpacity: () -> Void
    let onCopy: () -> Void
    let onClose: () -> Void

    var body: some View {
        HStack(spacing: 7) {
            Button { onZoom(0.85) } label: {
                Image(systemName: "minus.magnifyingglass")
            }
            .buttonStyle(.plain)
            .help(OmniL10n.loc("缩小"))

            Button { onZoom(1.15) } label: {
                Image(systemName: "plus.magnifyingglass")
            }
            .buttonStyle(.plain)
            .help(OmniL10n.loc("放大"))

            Button(action: onToggleOpacity) {
                Image(systemName: "circle.lefthalf.filled")
            }
            .buttonStyle(.plain)
            .help(OmniL10n.loc("切换半透明"))

            Button(action: onCopy) {
                Image(systemName: "doc.on.doc")
            }
            .buttonStyle(.plain)
            .help(OmniL10n.loc("复制贴图"))

            Button(action: onClose) {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.red)
            }
            .buttonStyle(.plain)
            .help(OmniL10n.loc("关闭贴图 (Esc)"))
        }
        .font(.system(size: 12))
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.15), lineWidth: 0.6))
    }
}
