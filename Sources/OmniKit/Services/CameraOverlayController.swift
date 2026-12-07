@preconcurrency import AVFoundation
import AppKit
import OmniKitCore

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
}

/// Floating camera preview bubble shown while screen recording (draggable PiP companion).
/// Sets `sharingType = .readOnly` and exposes `overlayWindowID` so ScreenCaptureKit can
/// composite the presenter bubble directly into recorded videos while control HUDs stay excluded.
@MainActor
final class CameraOverlayController {
    static let shared = CameraOverlayController()

    private var panel: NSPanel?
    private var containerView: CameraBubbleContainerView?
    private var session: AVCaptureSession?
    private var previewLayer: AVCaptureVideoPreviewLayer?
    private var targetScreen: NSScreen?
    private var targetCropRect: CGRect?

    private var shape: CameraBubbleShape = .roundedRect
    private var bubbleSize: CameraBubbleSize = .medium
    private var isMirrored: Bool = true
    private var selectedDeviceID: String?

    /// Window ID included in ScreenCaptureKit filters when camera PiP is enabled.
    var overlayWindowID: CGWindowID? {
        guard let panel else { return nil }
        return CGWindowID(panel.windowNumber)
    }

    private init() {}

    func show(on screen: NSScreen? = nil, cropRect: CGRect? = nil) {
        targetScreen = screen
        targetCropRect = cropRect
        guard panel == nil else { return }
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized:
            buildAndShow()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                Task { @MainActor [weak self] in
                    if granted {
                        self?.buildAndShow()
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
        session?.stopRunning()
        session = nil
        previewLayer = nil
        containerView = nil
        panel?.orderOut(nil)
        panel = nil
        targetScreen = nil
        targetCropRect = nil
    }

    private func discoveredVideoDevices() -> [AVCaptureDevice] {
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

    private func buildAndShow() {
        let devices = discoveredVideoDevices()
        let device = devices.first(where: { $0.uniqueID == selectedDeviceID })
            ?? AVCaptureDevice.default(for: .video)
            ?? devices.first
        guard let device,
              let input = try? AVCaptureDeviceInput(device: device) else {
            ToastHUDController.shared.show(message: OmniL10n.loc("未找到可用摄像头"), symbol: "video.slash", accent: .orange)
            return
        }
        selectedDeviceID = device.uniqueID

        let session = AVCaptureSession()
        session.sessionPreset = .medium
        guard session.canAddInput(input) else { return }
        session.addInput(input)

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
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let container = CameraBubbleContainerView(frame: NSRect(origin: .zero, size: size))
        container.menuBuilder = { [weak self] in
            self?.buildContextMenu() ?? NSMenu()
        }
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

        panel.contentView = container
        self.session = session
        self.previewLayer = preview
        self.containerView = container
        self.panel = panel
        applyMirrorTransform()
        panel.orderFrontRegardless()
        DispatchQueue.global(qos: .userInitiated).async { [weak session] in
            session?.startRunning()
        }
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
        let devices = discoveredVideoDevices()
        guard let newDevice = devices.first(where: { $0.uniqueID == uniqueID }),
              let newInput = try? AVCaptureDeviceInput(device: newDevice) else {
            return
        }
        selectedDeviceID = newDevice.uniqueID
        session.beginConfiguration()
        for existing in session.inputs {
            session.removeInput(existing)
        }
        if session.canAddInput(newInput) {
            session.addInput(newInput)
        }
        session.commitConfiguration()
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

        let devices = discoveredVideoDevices()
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

private final class CameraBubbleContainerView: NSView {
    var menuBuilder: (() -> NSMenu)?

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
