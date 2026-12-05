import AppKit
import CoreGraphics
import Foundation
import OmniKitCore
@preconcurrency import ScreenCaptureKit

/// Continuous region translation: watches a user-selected screen region (e.g. a video's
/// subtitle area), OCRs it on an interval and shows the translation in a subtitle bar
/// pinned under the region whenever the recognized text changes.
@MainActor
final class RegionWatchTranslateService: NSObject {
    private var selectPanel: NSPanel?
    private var subtitlePanel: NSPanel?
    private var subtitleLabel: NSTextField?
    private var loopTask: Task<Void, Never>?
    private var escMonitor: Any?
    private var globalEscMonitor: Any?
    private var isActive = false

    private var screen: NSScreen?
    private var regionPoints: CGRect = .zero
    private var lastRecognized: String = ""
    private weak var translationService: TranslationService?

    func start(permissionManager: PermissionManager, translationService: TranslationService) {
        guard !isActive else {
            ToastHUDController.shared.show(message: OmniL10n.loc("区域持续翻译已在运行"), symbol: "captions.bubble", accent: .indigo)
            return
        }
        guard CGPreflightScreenCaptureAccess() else {
            ToastHUDController.shared.show(message: OmniL10n.loc("需要屏幕录制权限以进行区域翻译"), symbol: "captions.bubble", accent: .orange)
            permissionManager.request(.screenRecording)
            return
        }
        self.translationService = translationService
        let mouse = NSEvent.mouseLocation
        guard let target = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main else { return }
        screen = target
        isActive = true

        let panel = ScrollRegionSelectPanel(
            screen: target,
            tipText: OmniL10n.loc("拖拽框选持续翻译区域（内容变化自动翻译，Esc / 右键取消）")
        ) { [weak self] rect in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.selectPanel = nil
                guard let rect, rect.width >= 40, rect.height >= 24 else {
                    self.isActive = false
                    return
                }
                self.regionPoints = rect
                self.beginWatch()
            }
        }
        selectPanel = panel
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        ToastHUDController.shared.show(message: OmniL10n.loc("框选要持续翻译的区域（如视频字幕区）"), symbol: "captions.bubble", accent: .indigo)
    }

    func stop() {
        isActive = false
        loopTask?.cancel()
        loopTask = nil
        if let escMonitor { NSEvent.removeMonitor(escMonitor) }
        escMonitor = nil
        if let globalEscMonitor { NSEvent.removeMonitor(globalEscMonitor) }
        globalEscMonitor = nil
        subtitlePanel?.orderOut(nil)
        subtitlePanel = nil
        subtitleLabel = nil
        lastRecognized = ""
    }

    private func beginWatch() {
        guard let screen else { stop(); return }
        showSubtitleBar(on: screen)
        if let translationService {
            let message = translationService.activeEngineIsRemote
                ? OmniL10n.loc("区域持续翻译已开启：识别到的文字会发送到当前翻译引擎（网络服务）处理，Esc 或点字幕条 ✕ 停止")
                : OmniL10n.loc("区域持续翻译已开启（本地引擎处理），Esc 或点字幕条 ✕ 停止")
            ToastHUDController.shared.show(message: message, symbol: "captions.bubble", accent: .indigo)
        }
        escMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 {
                Task { @MainActor [weak self] in self?.stop() }
                return nil
            }
            return event
        }
        // The watched app (e.g. a video player) is frontmost, so Esc must also be
        // observed globally (requires the Accessibility permission).
        globalEscMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 {
                Task { @MainActor [weak self] in self?.stop() }
            }
        }
        loopTask = Task { @MainActor [weak self] in
            guard let self else { return }
            while self.isActive {
                await self.tick()
                try? await Task.sleep(for: .milliseconds(1600))
            }
        }
    }

    private func tick() async {
        guard isActive, let translationService else { return }
        do {
            guard let frame = try await captureRegionFrame() else { return }
            let lines = await ScreenshotService.recognizeTextLines(from: frame)
            let text = lines.map(\.text).joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty, text != lastRecognized else { return }
            lastRecognized = text
            let result = await translationService.translate(text, recordHistory: false)
            guard isActive else { return }
            if result.errorMessage == nil, !result.translatedText.isEmpty {
                updateSubtitle(result.translatedText)
            }
        } catch {
            // Transient capture failures (e.g. screen locked) are ignored; the loop retries.
        }
    }

    /// Captures just the watched region using SCStreamConfiguration.sourceRect.
    /// Returns nil when the result does not match the expected region size, so the
    /// caller can fall back to a full-display capture + crop.
    private func captureRegionOnly(screen: NSScreen) async throws -> CGImage? {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let screenNumber = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
        guard let display = content.displays.first(where: { $0.displayID == screenNumber }) ?? content.displays.first else {
            return nil
        }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let ownWindows = content.windows.filter { $0.owningApplication?.processID == ownPID }
        let filter = SCContentFilter(display: display, excludingWindows: ownWindows)
        let scale = screen.backingScaleFactor
        let config = SCStreamConfiguration()
        // sourceRect and regionPoints both live in screen-local point coordinates.
        let localX = regionPoints.minX
        let localY = screen.frame.height - regionPoints.maxY
        config.sourceRect = CGRect(x: localX, y: localY, width: regionPoints.width, height: regionPoints.height)
        config.width = max(2, Int(regionPoints.width * scale))
        config.height = max(2, Int(regionPoints.height * scale))
        config.showsCursor = false
        let image = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        guard abs(image.width - config.width) <= 2, abs(image.height - config.height) <= 2 else { return nil }
        return image
    }

    private func captureRegionFrame() async throws -> CGImage? {
        guard let screen else { return nil }
        // Preferred path: capture only the watched region via sourceRect (a full-display
        // capture every tick is needlessly expensive). Falls back to full capture + crop
        // whenever the region capture is unavailable or returns an unexpected size.
        if let regionImage = try? await captureRegionOnly(screen: screen) {
            return regionImage
        }
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let screenNumber = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
        guard let display = content.displays.first(where: { $0.displayID == screenNumber }) ?? content.displays.first else {
            return nil
        }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let ownWindows = content.windows.filter { $0.owningApplication?.processID == ownPID }
        let filter = SCContentFilter(display: display, excludingWindows: ownWindows)
        let config = SCStreamConfiguration()
        config.width = Int(screen.frame.width * screen.backingScaleFactor)
        config.height = Int(screen.frame.height * screen.backingScaleFactor)
        config.showsCursor = false
        let full = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
        let scale = screen.backingScaleFactor
        let pixelRect = CGRect(
            x: regionPoints.minX * scale,
            y: (screen.frame.height - regionPoints.maxY) * scale,
            width: regionPoints.width * scale,
            height: regionPoints.height * scale
        ).integral
        return full.cropping(to: pixelRect)
    }

    // MARK: - Subtitle bar

    private func showSubtitleBar(on screen: NSScreen) {
        let width = max(280, regionPoints.width)
        let height: CGFloat = 64
        var originX = screen.frame.minX + regionPoints.minX + (regionPoints.width - width) / 2
        originX = max(screen.frame.minX + 8, min(originX, screen.frame.maxX - width - 8))
        var originY = screen.frame.minY + regionPoints.minY - height - 8
        if originY < screen.visibleFrame.minY + 4 {
            originY = screen.frame.minY + regionPoints.maxY + 8
        }
        let panel = NSPanel(
            contentRect: NSRect(x: originX, y: originY, width: width, height: height),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .statusBar
        panel.hasShadow = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let container = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        container.material = .hudWindow
        container.state = .active
        container.wantsLayer = true
        container.layer?.cornerRadius = 10
        container.layer?.masksToBounds = true

        let label = NSTextField(wrappingLabelWithString: OmniL10n.loc("区域持续翻译已启动，等待字幕…（Esc 停止）"))
        label.font = .systemFont(ofSize: 14, weight: .medium)
        label.textColor = .white
        label.alignment = .center
        label.maximumNumberOfLines = 3
        label.frame = NSRect(x: 12, y: 8, width: width - 24, height: height - 16)
        container.addSubview(label)
        subtitleLabel = label

        let stopButton = NSButton(title: "✕", target: self, action: #selector(stopButtonTapped))
        stopButton.bezelStyle = .inline
        stopButton.isBordered = false
        stopButton.font = .systemFont(ofSize: 11, weight: .bold)
        stopButton.contentTintColor = .white
        stopButton.frame = NSRect(x: width - 26, y: height - 24, width: 20, height: 20)
        container.addSubview(stopButton)

        panel.contentView = container
        subtitlePanel = panel
        panel.orderFrontRegardless()
    }

    private func updateSubtitle(_ text: String) {
        subtitleLabel?.stringValue = text
    }

    @objc private func stopButtonTapped() {
        stop()
    }
}
