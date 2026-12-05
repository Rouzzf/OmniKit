@preconcurrency import AVFoundation
import AppKit
import OmniKitCore

/// Floating camera preview bubble shown while screen recording (draggable PiP companion).
/// Sets `sharingType = .readOnly` and exposes `overlayWindowID` so ScreenCaptureKit can
/// composite the presenter bubble directly into recorded videos while control HUDs stay excluded.
@MainActor
final class CameraOverlayController {
    static let shared = CameraOverlayController()

    private var panel: NSPanel?
    private var session: AVCaptureSession?
    private var previewLayer: AVCaptureVideoPreviewLayer?

    /// Window ID included in ScreenCaptureKit filters when camera PiP is enabled.
    var overlayWindowID: CGWindowID? {
        guard let panel else { return nil }
        return CGWindowID(panel.windowNumber)
    }

    private init() {}

    func show() {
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
        panel?.orderOut(nil)
        panel = nil
    }

    private func buildAndShow() {
        guard let device = AVCaptureDevice.default(for: .video),
              let input = try? AVCaptureDeviceInput(device: device) else {
            ToastHUDController.shared.show(message: OmniL10n.loc("未找到可用摄像头"), symbol: "video.slash", accent: .orange)
            return
        }
        let session = AVCaptureSession()
        session.sessionPreset = .medium
        guard session.canAddInput(input) else { return }
        session.addInput(input)

        let size = NSSize(width: 208, height: 156)
        let screen = NSScreen.main ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let origin = NSPoint(x: visible.maxX - size.width - 18, y: visible.minY + 18)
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

        let container = NSView(frame: NSRect(origin: .zero, size: size))
        container.wantsLayer = true
        container.layer?.cornerRadius = 14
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
        self.panel = panel
        panel.orderFrontRegardless()
        DispatchQueue.global(qos: .userInitiated).async { [weak session] in
            session?.startRunning()
        }
    }
}
