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
    private var opacityBeforeClickThrough: Double? = nil
    private var isZoomedActual = false
    private(set) var isClickThrough = false
    private var isFlippedHorizontally = false
    var currentScreen: NSScreen? { panel?.screen }
    var currentAppearance: NSAppearance? { panel?.effectiveAppearance }
    var onClickThroughChanged: ((Bool) -> Void)?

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

        let showVisionAI = onVisionAI != nil && (canVisionAI?() ?? true)
        let toolbarView = PinToolbarView(
            hasOCR: onOCR != nil,
            hasTranslate: onTranslate != nil,
            hasBeautify: onBeautify != nil,
            hasVisionAI: showVisionAI,
            onZoom: { [weak self] factor in self?.zoom(by: factor) },
            onToggleOpacity: { [weak self] in self?.toggleOpacity() },
            onToggleClickThrough: { [weak self] in self?.setClickThrough(true) },
            onCopy: { [weak self] in self?.copyImage() },
            onOCR: { [weak self] in
                guard let self else { return }
                self.onOCR?(self.cgImage)
            },
            onTranslate: { [weak self] in
                guard let self else { return }
                self.onTranslate?(self.cgImage)
            },
            onBeautify: { [weak self] in
                guard let self else { return }
                self.onBeautify?(self.cgImage)
            },
            onVisionAI: { [weak self] in
                guard let self else { return }
                self.onVisionAI?(self.cgImage)
            },
            onSave: { [weak self] in self?.saveImage() },
            onClose: { [weak self] in self?.closePin() }
        )

        let container = PinContainerNSView(
            frame: NSRect(origin: .zero, size: initialScreenRect.size),
            image: NSImage(cgImage: cgImage, size: initialScreenRect.size),
            toolbarView: toolbarView,
            onDoubleClick: { [weak self] in self?.toggleZoom100() },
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

    private func toggleZoom100() {
        guard let panel else { return }
        if isZoomedActual {
            isZoomedActual = false
            resetSize()
            return
        }
        let scale = max(1.0, (panel.screen ?? NSScreen.main)?.backingScaleFactor ?? 2.0)
        var targetW = max(80, CGFloat(cgImage.width) / scale)
        var targetH = max(80, CGFloat(cgImage.height) / scale)
        if let vis = (panel.screen ?? NSScreen.main)?.visibleFrame {
            let clampScale = min(1.0, min((vis.width * 0.9) / targetW, (vis.height * 0.9) / targetH))
            targetW *= clampScale
            targetH *= clampScale
        }
        let current = panel.frame
        if abs(current.width - targetW) < 4 && abs(current.height - targetH) < 4 {
            resetSize()
            return
        }
        isZoomedActual = true
        let updated = NSRect(
            x: current.midX - targetW / 2,
            y: current.midY - targetH / 2,
            width: targetW,
            height: targetH
        )
        panel.setFrame(updated, display: true, animate: true)
    }

    private func resetSize() {
        guard let panel else { return }
        isZoomedActual = false
        let current = panel.frame
        let updated = NSRect(
            x: current.midX - initialScreenRect.width / 2,
            y: current.midY - initialScreenRect.height / 2,
            width: initialScreenRect.width,
            height: initialScreenRect.height
        )
        panel.setFrame(updated, display: true, animate: true)
    }

    private func toggleOpacity() {
        setOpacity(currentOpacity > 0.75 ? 0.55 : 1.0)
    }

    private func setOpacity(_ alpha: Double) {
        currentOpacity = alpha
        panel?.alphaValue = alpha
    }

    func setClickThrough(_ enabled: Bool) {
        isClickThrough = enabled
        panel?.ignoresMouseEvents = enabled
        if enabled {
            if opacityBeforeClickThrough == nil {
                opacityBeforeClickThrough = currentOpacity
            }
            if let container = panel?.contentView as? PinContainerNSView {
                container.resetHoverChrome()
            }
            if currentOpacity > 0.55 {
                setOpacity(0.55)
            }
            ToastHUDController.shared.show(
                message: OmniL10n.loc("贴图已开启鼠标穿透，点击右上角浮条可恢复"),
                symbol: "cursorarrow.slash",
                accent: .indigo
            )
        } else if let prev = opacityBeforeClickThrough {
            opacityBeforeClickThrough = nil
            setOpacity(prev)
        }
        onClickThroughChanged?(enabled)
    }

    private func toggleFlipHorizontal() {
        isFlippedHorizontally.toggle()
        if let iv = panel?.contentView?.subviews.compactMap({ $0 as? PinImageDragView }).first {
            iv.isFlippedHorizontally = isFlippedHorizontally
        }
    }

    nonisolated private static func encodePNG(from img: CGImage) -> Data? {
        NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])
    }

    private func copyImage() {
        let img = cgImage
        Task { @MainActor in
            guard let png = await Task.detached(priority: .userInitiated, operation: {
                Self.encodePNG(from: img)
            }).value else { return }
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setData(png, forType: .png)
            ToastHUDController.shared.show(message: OmniL10n.loc("已复制贴图"), symbol: "pin.fill", accent: .orange)
        }
    }

    private func saveImage() {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        let savePanel = NSSavePanel()
        savePanel.allowedContentTypes = [.png]
        savePanel.nameFieldStringValue = "OmniKit_Pin_\(formatter.string(from: Date())).png"
        NSApp.activate(ignoringOtherApps: true)
        guard savePanel.runModal() == .OK, let url = savePanel.url else { return }
        let img = cgImage
        Task { @MainActor in
            let writeError: Error? = await Task.detached(priority: .userInitiated) {
                guard let pngData = Self.encodePNG(from: img) else {
                    return NSError(domain: "OmniKit.Pin", code: -1, userInfo: [NSLocalizedDescriptionKey: "PNG encode failed"])
                }
                do {
                    try pngData.write(to: url, options: .atomic)
                    return nil
                } catch {
                    return error
                }
            }.value
            if let writeError {
                ToastHUDController.shared.show(
                    message: OmniL10n.locf("保存贴图失败: %@", "\(writeError.localizedDescription)"),
                    symbol: "exclamationmark.triangle.fill",
                    accent: .red
                )
            } else {
                ToastHUDController.shared.show(message: OmniL10n.loc("已保存贴图"), symbol: "square.and.arrow.down", accent: .green)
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
        for (label, alpha) in [
            (OmniL10n.loc("100% 不透明"), 1.0),
            (OmniL10n.loc("75% 半透明"), 0.75),
            (OmniL10n.loc("50% 半透明"), 0.50),
            (OmniL10n.loc("30% 叠图对比"), 0.30)
        ] {
            let item = NSMenuItem(title: label, action: #selector(PinMenuActionTarget.opacityAction(_:)), keyEquivalent: "")
            item.representedObject = alpha
            item.state = abs(currentOpacity - alpha) < 0.05 ? .on : .off
            item.target = copyItem.target
            opacitySub.addItem(item)
        }
        let opacityMenuItem = NSMenuItem(title: OmniL10n.loc("透明度"), action: nil, keyEquivalent: "")
        opacityMenuItem.submenu = opacitySub
        menu.addItem(opacityMenuItem)

        let clickThroughItem = NSMenuItem(title: OmniL10n.loc("鼠标穿透 (叠图对比)"), action: #selector(PinMenuActionTarget.clickThroughAction), keyEquivalent: "")
        clickThroughItem.state = isClickThrough ? .on : .off
        clickThroughItem.target = copyItem.target
        menu.addItem(clickThroughItem)

        let flipItem = NSMenuItem(title: OmniL10n.loc("水平翻转"), action: #selector(PinMenuActionTarget.flipAction), keyEquivalent: "")
        flipItem.state = isFlippedHorizontally ? .on : .off
        flipItem.target = copyItem.target
        menu.addItem(flipItem)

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

        let closeItem = NSMenuItem(title: OmniL10n.loc("关闭贴图 (Esc)"), action: #selector(PinMenuActionTarget.closeAction), keyEquivalent: "w")
        closeItem.target = copyItem.target
        menu.addItem(closeItem)

        if let target = copyItem.target as? PinMenuActionTarget {
            target.onSave = { [weak self] in self?.saveImage() }
            target.onOpacity = { [weak self] a in self?.setOpacity(a) }
            target.onClickThrough = { [weak self] in self?.setClickThrough(true) }
            target.onFlip = { [weak self] in self?.toggleFlipHorizontal() }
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
    var onClickThrough: (() -> Void)?
    var onFlip: (() -> Void)?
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
    @objc func clickThroughAction() { onClickThrough?() }
    @objc func flipAction() { onFlip?() }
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
            toolbarHost.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            toolbarHost.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor, constant: 6)
        ])
    }

    func resetHoverChrome() {
        toolbarHost.isHidden = true
        layer?.borderColor = NSColor.white.withAlphaComponent(0.28).cgColor
        layer?.borderWidth = 1.0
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
    var isFlippedHorizontally: Bool = false {
        didSet { needsLayout = true }
    }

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

    override func layout() {
        super.layout()
        wantsLayer = true
        guard let layer else { return }
        if isFlippedHorizontally {
            var t = CATransform3DIdentity
            t = CATransform3DTranslate(t, layer.bounds.width, 0, 0)
            t = CATransform3DScale(t, -1, 1, 1)
            layer.transform = t
        } else {
            layer.transform = CATransform3DIdentity
        }
    }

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
    let hasOCR: Bool
    let hasTranslate: Bool
    let hasBeautify: Bool
    let hasVisionAI: Bool
    let onZoom: (CGFloat) -> Void
    let onToggleOpacity: () -> Void
    let onToggleClickThrough: () -> Void
    let onCopy: () -> Void
    let onOCR: () -> Void
    let onTranslate: () -> Void
    let onBeautify: () -> Void
    let onVisionAI: () -> Void
    let onSave: () -> Void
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

            Button(action: onToggleClickThrough) {
                Image(systemName: "cursorarrow.slash")
            }
            .buttonStyle(.plain)
            .help(OmniL10n.loc("鼠标穿透 (叠图对比)"))

            Button(action: onCopy) {
                Image(systemName: "doc.on.doc")
            }
            .buttonStyle(.plain)
            .help(OmniL10n.loc("复制贴图"))

            Menu {
                if hasOCR {
                    Button(action: onOCR) {
                        Label(OmniL10n.loc("OCR 识字"), systemImage: "text.viewfinder")
                    }
                }
                if hasTranslate {
                    Button(action: onTranslate) {
                        Label(OmniL10n.loc("原位翻译"), systemImage: "character.book.closed.fill")
                    }
                }
                if hasBeautify {
                    Button(action: onBeautify) {
                        Label(OmniL10n.loc("美化画布…"), systemImage: "photo.artframe")
                    }
                }
                if hasVisionAI {
                    Button(action: onVisionAI) {
                        Label(OmniL10n.loc("AI 识图分析"), systemImage: "sparkles")
                    }
                }
                Divider()
                Button(action: onSave) {
                    Label(OmniL10n.loc("保存为 PNG…"), systemImage: "square.and.arrow.down")
                }
                Button(role: .destructive, action: onClose) {
                    Label(OmniL10n.loc("关闭贴图"), systemImage: "xmark.circle")
                }
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help(OmniL10n.loc("更多操作"))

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

/// Always-clickable recovery pill shown whenever one or more Pin windows are in click-through mode.
@MainActor
final class PinGhostExitPillController {
    private var panel: NSPanel?

    func setVisible(
        _ visible: Bool,
        on targetScreen: NSScreen? = nil,
        appearance: NSAppearance? = nil,
        onRestore: @escaping @MainActor () -> Void
    ) {
        guard visible else {
            panel?.orderOut(nil)
            return
        }
        let view = Button(action: onRestore) {
            HStack(spacing: 6) {
                Image(systemName: "cursorarrow.slash")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.indigo)
                Text(OmniL10n.loc("贴图穿透中 · 点此恢复"))
                    .font(.system(size: 11.5, weight: .semibold))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .omniGlassSurface(Capsule(), material: .regularMaterial)
        }
        .buttonStyle(.plain)

        let hosting = NSHostingView(rootView: view)
        let fitting = hosting.fittingSize
        let vf = (targetScreen ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        let frame = NSRect(x: vf.maxX - fitting.width - 18, y: vf.maxY - fitting.height - 14, width: fitting.width, height: fitting.height)

        let p: NSPanel
        if let existing = panel {
            p = existing
        } else {
            p = NSPanel(
                contentRect: frame,
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            p.level = .popUpMenu
            p.isFloatingPanel = true
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = true
            p.hidesOnDeactivate = false
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            panel = p
        }
        p.appearance = appearance
        p.contentView = hosting
        p.setFrame(frame, display: true)
        p.orderFrontRegardless()
    }
}
