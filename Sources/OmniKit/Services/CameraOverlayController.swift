@preconcurrency import AVFoundation
import AppKit
import OmniKitCore
import SwiftUI

enum CameraBubbleShape: String {
    case roundedRect
    case circle
}

enum CameraBubbleSize: CGFloat, CaseIterable {
    case small = 148
    case medium = 208
    case large = 264

    var title: String {
        switch self {
        case .small: return OmniL10n.loc("小尺寸")
        case .medium: return OmniL10n.loc("中尺寸")
        case .large: return OmniL10n.loc("大尺寸")
        }
    }

    var next: CameraBubbleSize {
        switch self {
        case .small: return .medium
        case .medium: return .large
        case .large: return .small
        }
    }
}

private final class AtomicCameraToken: @unchecked Sendable {
    private let lock = NSLock()
    private var current: Int = 0

    func advance() -> Int {
        lock.lock()
        defer { lock.unlock() }
        current &+= 1
        return current
    }

    func matches(_ token: Int) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        return current == token
    }
}

/// Floating camera preview bubble shown while screen recording (draggable PiP companion).
/// Sets `sharingType = .readOnly` and exposes `overlayWindowID` so ScreenCaptureKit can
/// composite the presenter bubble directly into recorded videos while control HUDs stay excluded.
@MainActor
final class CameraOverlayController {
    static let shared = CameraOverlayController()

    private enum DefaultsKeys {
        static let shape = "omnikit.cameraBubble.shape"
        static let size = "omnikit.cameraBubble.size"
        static let mirrored = "omnikit.cameraBubble.mirrored"
        static let deviceID = "omnikit.cameraBubble.deviceID"
    }

    private var panel: NSPanel?
    private var containerView: CameraBubbleContainerView?
    private var session: AVCaptureSession?
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private var targetScreen: NSScreen?
    private var targetCropRect: CGRect?

    private let sessionQueue = DispatchQueue(label: "com.omnikit.camera.session", qos: .userInitiated)
    private let tokenBox = AtomicCameraToken()

    private var shape: CameraBubbleShape {
        didSet { UserDefaults.standard.set(shape.rawValue, forKey: DefaultsKeys.shape) }
    }
    private var bubbleSize: CameraBubbleSize {
        didSet { UserDefaults.standard.set(Double(bubbleSize.rawValue), forKey: DefaultsKeys.size) }
    }
    private var isMirrored: Bool {
        didSet { UserDefaults.standard.set(isMirrored, forKey: DefaultsKeys.mirrored) }
    }
    private var selectedDeviceID: String? {
        didSet { UserDefaults.standard.set(selectedDeviceID, forKey: DefaultsKeys.deviceID) }
    }

    /// Window ID included in ScreenCaptureKit filters when camera PiP is enabled.
    var overlayWindowID: CGWindowID? {
        guard let panel else { return nil }
        return CGWindowID(panel.windowNumber)
    }

    private init() {
        let d = UserDefaults.standard
        if let rawShape = d.string(forKey: DefaultsKeys.shape),
           let parsedShape = CameraBubbleShape(rawValue: rawShape) {
            self.shape = parsedShape
        } else {
            self.shape = .roundedRect
        }
        let rawSize = d.double(forKey: DefaultsKeys.size)
        if rawSize > 0, let parsedSize = CameraBubbleSize(rawValue: CGFloat(rawSize)) {
            self.bubbleSize = parsedSize
        } else {
            self.bubbleSize = .medium
        }
        self.isMirrored = d.object(forKey: DefaultsKeys.mirrored) as? Bool ?? true
        self.selectedDeviceID = d.string(forKey: DefaultsKeys.deviceID)
    }

    func show(on screen: NSScreen? = nil, cropRect: CGRect? = nil) {
        targetScreen = screen
        targetCropRect = cropRect
        guard panel == nil else {
            containerView?.snapTargetBoundsProvider = { [weak self] _ in
                self?.resolvedSnapBounds(for: NSEvent.mouseLocation)
            }
            return
        }
        let token = tokenBox.advance()
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            buildAndShow(expectedToken: token)
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                Task { @MainActor [weak self] in
                    guard let self, self.tokenBox.matches(token) else { return }
                    if granted {
                        self.buildAndShow(expectedToken: token)
                    } else {
                        ToastHUDController.shared.show(message: OmniL10n.loc("未获得摄像头权限，已跳过摄像头预览"), symbol: "video.slash", accent: .orange)
                    }
                }
            }
        default:
            ToastHUDController.shared.show(message: OmniL10n.loc("未获得摄像头权限，已跳过摄像头预览"), symbol: "video.slash", accent: .orange)
        }
    }

    func hide() {
        _ = tokenBox.advance()
        let sessionToStop = session
        session = nil
        previewLayer?.session = nil
        previewLayer = nil
        containerView = nil
        let closingPanel = panel
        panel = nil
        targetScreen = nil
        targetCropRect = nil

        if let sessionToStop {
            sessionQueue.async {
                if sessionToStop.isRunning {
                    sessionToStop.stopRunning()
                }
            }
        }

        guard let closingPanel else { return }
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = OmniMotion.isReducedMotionEnabled ? 0.12 : 0.15
            ctx.timingFunction = OmniMotion.appleEaseOut
            closingPanel.animator().alphaValue = 0
        }, completionHandler: {
            Task { @MainActor in
                closingPanel.orderOut(nil)
            }
        })
    }

    private nonisolated static func discoveredVideoDevices() -> [AVCaptureDevice] {
        var types: [AVCaptureDevice.DeviceType] = [.builtInWideAngleCamera]
        if #available(macOS 14.0, *) {
            types.append(contentsOf: [.continuityCamera, .external])
        }
        return AVCaptureDevice.DiscoverySession(
            deviceTypes: types,
            mediaType: .video,
            position: .unspecified
        ).devices
    }

    private func buildAndShow(expectedToken: Int) {
        guard tokenBox.matches(expectedToken) else { return }
        let devices = Self.discoveredVideoDevices()
        let device = devices.first(where: { $0.uniqueID == selectedDeviceID })
            ?? AVCaptureDevice.default(for: .video)
            ?? devices.first
        guard let device else {
            ToastHUDController.shared.show(message: OmniL10n.loc("未找到可用摄像头"), symbol: "video.slash", accent: .orange)
            return
        }
        selectedDeviceID = device.uniqueID

        let session = AVCaptureSession()
        session.sessionPreset = .medium

        let size = currentPixelSize()
        let origin = initialOrigin(for: size)
        let panel = NSPanel(
            contentRect: NSRect(origin: origin, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .statusBar
        panel.sharingType = .readOnly
        panel.hasShadow = true
        panel.isMovableByWindowBackground = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let container = CameraBubbleContainerView(frame: NSRect(origin: .zero, size: size))
        container.menuBuilder = { [weak self] in
            self?.buildContextMenu() ?? NSMenu()
        }
        container.snapTargetBoundsProvider = { [weak self] mousePoint in
            self?.resolvedSnapBounds(for: mousePoint)
        }
        container.hoverActions = CameraHoverActions(
            onToggleShape: { [weak self] in
                guard let self else { return }
                self.shape = (self.shape == .roundedRect) ? .circle : .roundedRect
                self.applyLayoutUpdate()
            },
            onCycleSize: { [weak self] in
                guard let self else { return }
                self.bubbleSize = self.bubbleSize.next
                self.applyLayoutUpdate()
            },
            onToggleMirror: { [weak self] in
                guard let self else { return }
                self.isMirrored.toggle()
                self.applyMirrorTransform()
            },
            onClose: { [weak self] in
                self?.hide()
            }
        )

        container.wantsLayer = true
        container.layer?.cornerRadius = currentCornerRadius(for: size)
        container.layer?.masksToBounds = true
        container.layer?.borderWidth = 2
        container.layer?.borderColor = NSColor.white.withAlphaComponent(0.65).cgColor
        container.layer?.backgroundColor = NSColor.black.cgColor

        let preview = AVCaptureVideoPreviewLayer(session: session)
        preview.videoGravity = .resizeAspectFill
        preview.frame = container.bounds
        container.layer?.addSublayer(preview)
        container.installHoverControlsOverlay()

        panel.contentView = container
        self.session = session
        self.previewLayer = preview
        self.containerView = container
        self.panel = panel
        applyMirrorTransform()
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = OmniMotion.isReducedMotionEnabled ? 0.14 : 0.18
            ctx.timingFunction = OmniMotion.appleEaseOut
            panel.animator().alphaValue = 1
        }

        let tokenBox = self.tokenBox
        sessionQueue.async {
            guard tokenBox.matches(expectedToken) else { return }
            guard let input = try? AVCaptureDeviceInput(device: device) else {
                Task { @MainActor in
                    if tokenBox.matches(expectedToken) {
                        ToastHUDController.shared.show(message: OmniL10n.loc("未找到可用摄像头"), symbol: "video.slash", accent: .orange)
                        CameraOverlayController.shared.hide()
                    }
                }
                return
            }
            session.beginConfiguration()
            if session.canAddInput(input) {
                session.addInput(input)
            }
            session.commitConfiguration()
            guard tokenBox.matches(expectedToken) else { return }
            session.startRunning()
        }
    }

    private func resolvedSnapBounds(for mousePoint: NSPoint) -> (snapBounds: CGRect, dragClampBounds: CGRect, inset: CGFloat) {
        let desktopBounds = NSScreen.screens.reduce(CGRect.null) { acc, s in
            acc.isNull ? s.frame : acc.union(s.frame)
        }
        let activeScreen = NSScreen.screens.first(where: { $0.frame.contains(mousePoint) })
            ?? targetScreen
            ?? panel?.screen
            ?? NSScreen.main
        let visible = activeScreen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let clamp = desktopBounds.isNull ? visible : desktopBounds

        if let screen = targetScreen,
           let crop = targetCropRect,
           crop.width >= 160,
           crop.height >= 120 {
            let cropScreen = NSRect(
                x: screen.frame.minX + crop.minX,
                y: screen.frame.minY + crop.minY,
                width: crop.width,
                height: crop.height
            )
            return (snapBounds: cropScreen, dragClampBounds: clamp, inset: 10)
        }
        return (snapBounds: visible, dragClampBounds: clamp, inset: 18)
    }

    private func currentPixelSize() -> NSSize {
        let w = bubbleSize.rawValue
        switch shape {
        case .roundedRect:
            return NSSize(width: w, height: (w * 0.75).rounded())
        case .circle:
            return NSSize(width: w, height: w)
        }
    }

    private func currentCornerRadius(for size: NSSize) -> CGFloat {
        switch shape {
        case .roundedRect: return 14
        case .circle: return min(size.width, size.height) / 2
        }
    }

    private func initialOrigin(for size: NSSize) -> NSPoint {
        let screen = targetScreen ?? NSScreen.main ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        if let screen, let crop = targetCropRect {
            let cropScreen = NSRect(
                x: screen.frame.minX + crop.minX,
                y: screen.frame.minY + crop.minY,
                width: crop.width,
                height: crop.height
            )
            let x = max(visible.minX + 8, min(cropScreen.maxX - size.width - 12, visible.maxX - size.width - 12))
            let y = max(visible.minY + 8, min(cropScreen.minY + 12, visible.maxY - size.height - 8))
            return NSPoint(x: x, y: y)
        }
        return NSPoint(x: visible.maxX - size.width - 18, y: visible.minY + 18)
    }

    private func applyLayoutUpdate() {
        guard let panel, let containerView, let previewLayer else { return }
        let old = panel.frame
        let newSize = currentPixelSize()
        let screenVisible = (targetScreen ?? panel.screen ?? NSScreen.main)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        var newX = old.midX - newSize.width / 2
        var newY = old.midY - newSize.height / 2
        newX = max(screenVisible.minX + 6, min(newX, screenVisible.maxX - newSize.width - 6))
        newY = max(screenVisible.minY + 6, min(newY, screenVisible.maxY - newSize.height - 6))

        panel.setFrame(NSRect(x: newX, y: newY, width: newSize.width, height: newSize.height), display: true)
        containerView.frame = NSRect(origin: .zero, size: newSize)
        containerView.layer?.cornerRadius = currentCornerRadius(for: newSize)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        previewLayer.frame = containerView.bounds
        CATransaction.commit()
        containerView.layoutHoverControls()
    }

    private func applyMirrorTransform() {
        guard let previewLayer else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        previewLayer.transform = isMirrored ? CATransform3DMakeScale(-1, 1, 1) : CATransform3DIdentity
        CATransaction.commit()
    }

    private func switchCameraDevice(uniqueID: String) {
        guard let session else { return }
        let devices = Self.discoveredVideoDevices()
        guard let newDevice = devices.first(where: { $0.uniqueID == uniqueID }) else {
            return
        }
        selectedDeviceID = newDevice.uniqueID
        sessionQueue.async {
            guard let newInput = try? AVCaptureDeviceInput(device: newDevice) else { return }
            session.beginConfiguration()
            for existing in session.inputs {
                session.removeInput(existing)
            }
            if session.canAddInput(newInput) {
                session.addInput(newInput)
            }
            session.commitConfiguration()
        }
    }

    private func buildContextMenu() -> NSMenu {
        let menu = NSMenu()
        let actionTarget = CameraBubbleMenuTarget.shared

        let rectItem = NSMenuItem(title: OmniL10n.loc("圆角矩形"), action: #selector(CameraBubbleMenuTarget.selectShape(_:)), keyEquivalent: "")
        rectItem.representedObject = CameraBubbleShape.roundedRect.rawValue
        rectItem.state = shape == .roundedRect ? .on : .off
        rectItem.target = actionTarget
        menu.addItem(rectItem)

        let circleItem = NSMenuItem(title: OmniL10n.loc("圆形气泡"), action: #selector(CameraBubbleMenuTarget.selectShape(_:)), keyEquivalent: "")
        circleItem.representedObject = CameraBubbleShape.circle.rawValue
        circleItem.state = shape == .circle ? .on : .off
        circleItem.target = actionTarget
        menu.addItem(circleItem)

        menu.addItem(.separator())

        for preset in CameraBubbleSize.allCases {
            let item = NSMenuItem(title: preset.title, action: #selector(CameraBubbleMenuTarget.selectSize(_:)), keyEquivalent: "")
            item.representedObject = Double(preset.rawValue)
            item.state = bubbleSize == preset ? .on : .off
            item.target = actionTarget
            menu.addItem(item)
        }

        menu.addItem(.separator())

        let mirrorItem = NSMenuItem(title: OmniL10n.loc("水平镜像"), action: #selector(CameraBubbleMenuTarget.toggleMirror), keyEquivalent: "")
        mirrorItem.state = isMirrored ? .on : .off
        mirrorItem.target = actionTarget
        menu.addItem(mirrorItem)

        let devices = Self.discoveredVideoDevices()
        if devices.count > 1 {
            let camSub = NSMenu()
            for dev in devices {
                let dItem = NSMenuItem(title: dev.localizedName, action: #selector(CameraBubbleMenuTarget.selectDevice(_:)), keyEquivalent: "")
                dItem.representedObject = dev.uniqueID
                dItem.state = dev.uniqueID == selectedDeviceID ? .on : .off
                dItem.target = actionTarget
                camSub.addItem(dItem)
            }
            let camMenu = NSMenuItem(title: OmniL10n.loc("切换摄像头"), action: nil, keyEquivalent: "")
            camMenu.submenu = camSub
            menu.addItem(camMenu)
        }

        menu.addItem(.separator())

        let closeItem = NSMenuItem(title: OmniL10n.loc("隐藏摄像头气泡"), action: #selector(CameraBubbleMenuTarget.closeBubble), keyEquivalent: "")
        closeItem.target = actionTarget
        menu.addItem(closeItem)

        actionTarget.onSelectShape = { [weak self] next in
            self?.shape = next
            self?.applyLayoutUpdate()
        }
        actionTarget.onSelectSize = { [weak self] next in
            self?.bubbleSize = next
            self?.applyLayoutUpdate()
        }
        actionTarget.onToggleMirror = { [weak self] in
            self?.isMirrored.toggle()
            self?.applyMirrorTransform()
        }
        actionTarget.onSelectDevice = { [weak self] id in
            self?.switchCameraDevice(uniqueID: id)
        }
        actionTarget.onClose = { [weak self] in
            self?.hide()
        }

        return menu
    }
}

private struct CameraHoverActions {
    let onToggleShape: () -> Void
    let onCycleSize: () -> Void
    let onToggleMirror: () -> Void
    let onClose: () -> Void
}

private struct CameraHoverControlsView: View {
    let actions: CameraHoverActions

    var body: some View {
        HStack(spacing: 4) {
            hoverBtn(icon: "circle.square", help: OmniL10n.loc("切换形状"), action: actions.onToggleShape)
            hoverBtn(icon: "arrow.up.left.and.arrow.down.right", help: OmniL10n.loc("切换尺寸"), action: actions.onCycleSize)
            hoverBtn(icon: "arrow.left.and.right.righttriangle.left.righttriangle.right", help: OmniL10n.loc("水平镜像"), action: actions.onToggleMirror)
            hoverBtn(icon: "xmark", help: OmniL10n.loc("隐藏摄像头气泡"), tint: .red, action: actions.onClose)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(Capsule().fill(Color.black.opacity(0.68)))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.24), lineWidth: 0.65))
    }

    private func hoverBtn(icon: String, help: String, tint: Color = .white, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 20, height: 20)
                .background(Circle().fill(Color.white.opacity(0.12)))
        }
        .buttonStyle(OmniInteractiveButtonStyle())
        .help(help)
    }
}

private final class CameraBubbleContainerView: NSView {
    var menuBuilder: (() -> NSMenu)?
    var snapTargetBoundsProvider: ((NSPoint) -> (snapBounds: CGRect, dragClampBounds: CGRect, inset: CGFloat)?)?
    var hoverActions: CameraHoverActions?

    private var dragStartPoint: NSPoint = .zero
    private var grabOffset: NSPoint = .zero
    private var hasDragged = false
    private var velocitySamples: [(point: NSPoint, time: TimeInterval)] = []
    private var hoverPillView: NSHostingView<CameraHoverControlsView>?
    private var trackingArea: NSTrackingArea?

    func installHoverControlsOverlay() {
        guard hoverPillView == nil, let hoverActions else { return }
        let pill = NSHostingView(rootView: CameraHoverControlsView(actions: hoverActions))
        pill.alphaValue = 0
        addSubview(pill)
        hoverPillView = pill
        layoutHoverControls()
    }

    func layoutHoverControls() {
        guard let pill = hoverPillView else { return }
        pill.layoutSubtreeIfNeeded()
        let sz = pill.fittingSize
        pill.frame = NSRect(
            x: max(4, (bounds.width - sz.width) / 2),
            y: 8,
            width: sz.width,
            height: sz.height
        )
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
        setHoverControlsVisible(true)
    }

    override func mouseExited(with event: NSEvent) {
        setHoverControlsVisible(false)
    }

    private func setHoverControlsVisible(_ visible: Bool) {
        guard let pill = hoverPillView else { return }
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = OmniMotion.isReducedMotionEnabled ? 0.10 : 0.16
            ctx.timingFunction = OmniMotion.appleEaseOut
            pill.animator().alphaValue = visible ? 1 : 0
        }
    }

    override func mouseDown(with event: NSEvent) {
        guard let window else {
            super.mouseDown(with: event)
            return
        }
        // Cancel any in-flight corner snap animation immediately at the current rendered frame.
        let currentFrame = window.frame
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0
            window.animator().setFrame(currentFrame, display: false)
        }
        let screenPoint = NSEvent.mouseLocation
        dragStartPoint = screenPoint
        grabOffset = NSPoint(
            x: screenPoint.x - window.frame.origin.x,
            y: screenPoint.y - window.frame.origin.y
        )
        hasDragged = false
        velocitySamples = [(screenPoint, event.timestamp)]
    }

    override func mouseDragged(with event: NSEvent) {
        guard let window else {
            super.mouseDragged(with: event)
            return
        }
        let screenPoint = NSEvent.mouseLocation
        if !hasDragged && hypot(screenPoint.x - dragStartPoint.x, screenPoint.y - dragStartPoint.y) >= 3 {
            hasDragged = true
        }
        guard hasDragged else { return }

        let boundsInfo = snapTargetBoundsProvider?(screenPoint) ?? {
            let vf = (NSScreen.screens.first(where: { $0.frame.contains(screenPoint) }) ?? window.screen ?? NSScreen.main)?.visibleFrame
                ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
            return (vf, vf, 18)
        }()
        let clampBounds = boundsInfo.dragClampBounds
        let rawOrigin = CGPoint(x: screenPoint.x - grabOffset.x, y: screenPoint.y - grabOffset.y)

        let minX = clampBounds.minX + 6
        let maxX = max(minX, clampBounds.maxX - window.frame.width - 6)
        let minY = clampBounds.minY + 6
        let maxY = max(minY, clampBounds.maxY - window.frame.height - 6)

        let dampedX: CGFloat
        if rawOrigin.x < minX {
            dampedX = minX + FluidPhysicsEngine.rubberband(overshoot: rawOrigin.x - minX, dimension: clampBounds.width)
        } else if rawOrigin.x > maxX {
            dampedX = maxX + FluidPhysicsEngine.rubberband(overshoot: rawOrigin.x - maxX, dimension: clampBounds.width)
        } else {
            dampedX = rawOrigin.x
        }

        let dampedY: CGFloat
        if rawOrigin.y < minY {
            dampedY = minY + FluidPhysicsEngine.rubberband(overshoot: rawOrigin.y - minY, dimension: clampBounds.height)
        } else if rawOrigin.y > maxY {
            dampedY = maxY + FluidPhysicsEngine.rubberband(overshoot: rawOrigin.y - maxY, dimension: clampBounds.height)
        } else {
            dampedY = rawOrigin.y
        }

        window.setFrameOrigin(NSPoint(x: dampedX, y: dampedY))
        velocitySamples.append((screenPoint, event.timestamp))
        if velocitySamples.count > 6 {
            velocitySamples.removeFirst(velocitySamples.count - 6)
        }
    }

    override func mouseUp(with event: NSEvent) {
        guard hasDragged, let window else {
            super.mouseUp(with: event)
            return
        }
        hasDragged = false
        defer { velocitySamples.removeAll() }

        // Holding Option lets the user leave the camera bubble anywhere freely without corner snap.
        if event.modifierFlags.contains(.option) {
            return
        }

        let screenPoint = NSEvent.mouseLocation
        let boundsInfo = snapTargetBoundsProvider?(screenPoint) ?? {
            let vf = (NSScreen.screens.first(where: { $0.frame.contains(screenPoint) }) ?? window.screen ?? NSScreen.main)?.visibleFrame
                ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
            return (vf, vf, 18)
        }()
        let releaseVel = computeReleaseVelocity(releaseTime: event.timestamp)
        let snapOrigin = FluidPhysicsEngine.nearestCornerSnap(
            currentOrigin: window.frame.origin,
            releaseVelocity: releaseVel,
            itemSize: window.frame.size,
            bounds: boundsInfo.snapBounds,
            inset: boundsInfo.inset,
            decelerationRate: 0.995
        )
        let targetFrame = NSRect(origin: snapOrigin, size: window.frame.size)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = OmniMotion.isReducedMotionEnabled ? 0.12 : 0.36
            ctx.timingFunction = OmniMotion.appleEaseOut
            ctx.allowsImplicitAnimation = true
            window.animator().setFrame(targetFrame, display: true)
        }
        OmniHaptics.alignment()
    }

    private func computeReleaseVelocity(releaseTime: TimeInterval) -> CGPoint {
        guard let latest = velocitySamples.last else { return .zero }
        if releaseTime - latest.time > 0.08 {
            return .zero
        }
        let cutoffTime = latest.time - 0.12
        let recent = velocitySamples.filter { $0.time >= cutoffTime }
        guard let first = recent.first, recent.count >= 2 else { return .zero }
        let dt = CGFloat(max(0.012, latest.time - first.time))
        return CGPoint(
            x: (latest.point.x - first.point.x) / dt,
            y: (latest.point.y - first.point.y) / dt
        )
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        menuBuilder?()
    }
}

@MainActor
private final class CameraBubbleMenuTarget: NSObject {
    static let shared = CameraBubbleMenuTarget()

    var onSelectShape: ((CameraBubbleShape) -> Void)?
    var onSelectSize: ((CameraBubbleSize) -> Void)?
    var onToggleMirror: (() -> Void)?
    var onSelectDevice: ((String) -> Void)?
    var onClose: (() -> Void)?

    @objc func selectShape(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? String,
           let next = CameraBubbleShape(rawValue: raw) {
            onSelectShape?(next)
        }
    }

    @objc func selectSize(_ sender: NSMenuItem) {
        if let raw = sender.representedObject as? Double,
           let next = CameraBubbleSize(rawValue: CGFloat(raw)) {
            onSelectSize?(next)
        }
    }

    @objc func toggleMirror() {
        onToggleMirror?()
    }

    @objc func selectDevice(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? String {
            onSelectDevice?(id)
        }
    }

    @objc func closeBubble() {
        onClose?()
    }
}
