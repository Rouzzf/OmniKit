import AppKit
import CoreGraphics
import Foundation
import Observation
import OmniKitCore
@preconcurrency import ScreenCaptureKit

/// Continuous region translation: watches a user-selected screen region (e.g. a video's
/// subtitle area), OCRs it on an interval and shows the translation in a subtitle bar
/// pinned under the region whenever the recognized text changes.
@Observable
@MainActor
final class RegionWatchTranslateService: NSObject {
    @ObservationIgnored private var selectPanel: NSPanel?
    @ObservationIgnored private var subtitlePanel: NSPanel?
    @ObservationIgnored private var subtitleLabel: NSTextField?
    @ObservationIgnored private var loopTask: Task<Void, Never>?
    @ObservationIgnored private var escMonitor: Any?
    @ObservationIgnored private var cachedFilter: SCContentFilter?
    private(set) var isActive: Bool = false

    private var screen: NSScreen?
    private var regionPoints: CGRect = .zero
    private var lastRecognized: String = ""
    private var emptyStreak: Int = 0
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
        subtitlePanel?.orderOut(nil)
        subtitlePanel = nil
        subtitleLabel = nil
        cachedFilter = nil
        lastRecognized = ""
        emptyStreak = 0
    }

    private func beginWatch() {
        guard let screen else { stop(); return }
        showSubtitleBar(on: screen)
        if let translationService {
            let message = translationService.activeEngineIsRemote
                ? OmniL10n.loc("区域持续翻译已开启：识别到的文字会发送到当前翻译引擎（网络服务）处理，点字幕条 ✕ 或菜单栏停止")
                : OmniL10n.loc("区域持续翻译已开启（本地引擎处理），点字幕条 ✕ 或菜单栏停止")
            ToastHUDController.shared.show(message: message, symbol: "captions.bubble", accent: .indigo)
        }
        escMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53, let panel = self?.subtitlePanel, event.window === panel {
                Task { @MainActor [weak self] in self?.stop() }
                return nil
            }
            return event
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
            if text.isEmpty {
                emptyStreak += 1
                if emptyStreak >= 2 && !lastRecognized.isEmpty {
                    lastRecognized = ""
                    updateSubtitle(OmniL10n.loc("等待字幕…"))
                }
                return
            }
            emptyStreak = 0
            guard text != lastRecognized, !Self.isMinorOCRJitter(text, lastRecognized) else { return }
            lastRecognized = text
            let result = await translationService.translate(text, recordHistory: false)
            guard isActive else { return }
            if result.errorMessage == nil, !result.translatedText.isEmpty {
                updateSubtitle(result.translatedText)
            }
        } catch {
            cachedFilter = nil
        }
    }

    private static func isMinorOCRJitter(_ lhs: String, _ rhs: String) -> Bool {
        guard !lhs.isEmpty, !rhs.isEmpty else { return false }
        let minLen = min(lhs.count, rhs.count)
        guard minLen >= 8, abs(lhs.count - rhs.count) <= 1 else { return false }
        let a = Array(lhs)
        let b = Array(rhs)
        var i = 0
        while i < min(a.count, b.count), a[i] == b[i] { i += 1 }
        var j = 0
        while j < min(a.count - i, b.count - i), a[a.count - 1 - j] == b[b.count - 1 - j] { j += 1 }
        return (a.count - i - j) <= 1 && (b.count - i - j) <= 1
    }

    private func ensureFilter(for screen: NSScreen) async throws -> SCContentFilter? {
        if let cachedFilter { return cachedFilter }
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let screenNumber = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
        guard let display = content.displays.first(where: { $0.displayID == screenNumber }) ?? content.displays.first else {
            return nil
        }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let ownWindows = content.windows.filter { $0.owningApplication?.processID == ownPID }
        let filter = SCContentFilter(display: display, excludingWindows: ownWindows)
        cachedFilter = filter
        return filter
    }

    /// Captures just the watched region using SCStreamConfiguration.sourceRect.
    /// Returns nil when the result does not match the expected region size, so the
    /// caller can fall back to a full-display capture + crop.
    private func captureRegionOnly(screen: NSScreen) async throws -> CGImage? {
        guard let filter = try await ensureFilter(for: screen) else { return nil }
        let scale = screen.backingScaleFactor
        let config = SCStreamConfiguration()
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
        if let regionImage = try? await captureRegionOnly(screen: screen) {
            return regionImage
        }
        guard let filter = try await ensureFilter(for: screen) else { return nil }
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
        let vis = screen.visibleFrame
        var originX = screen.frame.minX + regionPoints.minX + (regionPoints.width - width) / 2
        originX = max(vis.minX + 8, min(originX, vis.maxX - width - 8))
        var originY = screen.frame.minY + regionPoints.minY - height - 8
        if originY < vis.minY + 8 {
            originY = screen.frame.minY + regionPoints.maxY + 8
        }
        originY = max(vis.minY + 8, min(originY, vis.maxY - height - 8))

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
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let container = NSVisualEffectView(frame: NSRect(x: 0, y: 0, width: width, height: height))
        container.material = .hudWindow
        container.state = .active
        container.wantsLayer = true
        container.layer?.cornerRadius = 10
        container.layer?.masksToBounds = true

        let label = NSTextField(wrappingLabelWithString: OmniL10n.loc("区域持续翻译已启动，等待字幕…"))
        label.font = .systemFont(ofSize: 14, weight: .medium)
        label.textColor = .white
        label.alignment = .center
        label.maximumNumberOfLines = 3
        label.frame = NSRect(x: 12, y: 8, width: max(120, width - 42), height: height - 16)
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
