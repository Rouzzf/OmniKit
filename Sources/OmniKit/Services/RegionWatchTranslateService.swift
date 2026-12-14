import AppKit
import CoreGraphics
import Foundation
import Observation
import OmniKitCore
@preconcurrency import ScreenCaptureKit
import SwiftUI

@Observable
@MainActor
private final class RegionWatchHUDState {
    var subtitle: String = OmniL10n.loc("区域持续翻译已启动，等待字幕…")
    var isPaused: Bool = false
    var isRemoteEngine: Bool = false
}

/// Continuous region translation: watches a user-selected screen region (e.g. a video's
/// subtitle area), OCRs it on an interval and shows the translation in a SwiftUI glass
/// subtitle bar pinned under the region whenever the recognized text changes.
@Observable
@MainActor
final class RegionWatchTranslateService: NSObject {
    @ObservationIgnored private var selectPanel: NSPanel?
    @ObservationIgnored private var subtitlePanel: NSPanel?
    @ObservationIgnored private let hudState = RegionWatchHUDState()
    @ObservationIgnored private var loopTask: Task<Void, Never>?
    @ObservationIgnored private var escMonitor: Any?
    @ObservationIgnored private var globalEscMonitor: Any?
    @ObservationIgnored private var cachedFilter: SCContentFilter?
    private(set) var isActive: Bool = false

    private var screen: NSScreen?
    private var regionPoints: CGRect = .zero
    private var lastRecognized: String = ""
    private var emptyStreak: Int = 0
    private weak var translationService: TranslationService?

    deinit {
        if let escMonitor { NSEvent.removeMonitor(escMonitor) }
        if let globalEscMonitor { NSEvent.removeMonitor(globalEscMonitor) }
    }

    func start(withRegion rect: CGRect, on targetScreen: NSScreen, permissionManager: PermissionManager, translationService: TranslationService) {
        guard !isActive else {
            ToastHUDController.shared.show(message: OmniL10n.loc("区域持续翻译已在运行"), symbol: "captions.bubble", accent: .indigo)
            return
        }
        guard rect.width >= 40, rect.height >= 24 else { return }
        guard CGPreflightScreenCaptureAccess() else {
            ToastHUDController.shared.show(message: OmniL10n.loc("需要屏幕录制权限以进行区域翻译"), symbol: "captions.bubble", accent: .orange)
            permissionManager.request(.screenRecording)
            return
        }
        self.translationService = translationService
        self.screen = targetScreen
        self.regionPoints = rect
        self.isActive = true
        self.beginWatch()
    }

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
        hudState.isPaused = false
        loopTask?.cancel()
        loopTask = nil
        if let escMonitor { NSEvent.removeMonitor(escMonitor) }
        escMonitor = nil
        if let globalEscMonitor { NSEvent.removeMonitor(globalEscMonitor) }
        globalEscMonitor = nil
        subtitlePanel?.orderOut(nil)
        subtitlePanel = nil
        cachedFilter = nil
        lastRecognized = ""
        emptyStreak = 0
    }

    private func beginWatch() {
        guard let screen else { stop(); return }
        hudState.subtitle = OmniL10n.loc("区域持续翻译已启动，等待字幕…")
        hudState.isPaused = false
        hudState.isRemoteEngine = translationService?.activeEngineIsRemote ?? false
        showSubtitleBar(on: screen)
        if let translationService {
            let message = translationService.activeEngineIsRemote
                ? OmniL10n.loc("区域持续翻译已开启：识别到的文字会发送到当前翻译引擎（网络服务）处理，按 ESC 或点 ✕ 停止")
                : OmniL10n.loc("区域持续翻译已开启（本地引擎处理），按 ESC 或点 ✕ 停止")
            ToastHUDController.shared.show(message: message, symbol: "captions.bubble", accent: .indigo)
        }
        if let escMonitor { NSEvent.removeMonitor(escMonitor) }
        escMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53, let panel = self?.subtitlePanel, event.window === panel {
                Task { @MainActor [weak self] in self?.stop() }
                return nil
            }
            return event
        }
        if let globalEscMonitor { NSEvent.removeMonitor(globalEscMonitor) }
        globalEscMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == 53 else { return }
            Task { @MainActor [weak self] in
                guard let self, self.isActive else { return }
                self.stop()
            }
        }
        loopTask = Task { @MainActor [weak self] in
            guard let self else { return }
            while self.isActive {
                if !self.hudState.isPaused {
                    await self.tick()
                }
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
        let width = max(320, min(680, regionPoints.width))
        let height: CGFloat = 78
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

        let hudView = RegionWatchSubtitleHUDView(
            state: hudState,
            onTogglePause: { [weak self] in
                self?.hudState.isPaused.toggle()
            },
            onCopy: { [weak self] in
                guard let text = self?.hudState.subtitle, !text.isEmpty else { return }
                let pb = NSPasteboard.general
                pb.clearContents()
                pb.setString(text, forType: .string)
                ToastHUDController.shared.show(message: OmniL10n.loc("译文已复制"), symbol: "doc.on.doc", accent: .green)
            },
            onStop: { [weak self] in
                self?.stop()
            }
        )
        panel.contentViewController = NSHostingController(rootView: hudView)
        subtitlePanel = panel
        panel.orderFrontRegardless()
    }

    private func updateSubtitle(_ text: String) {
        hudState.subtitle = text
    }
}

private struct RegionWatchSubtitleHUDView: View {
    let state: RegionWatchHUDState
    let onTogglePause: () -> Void
    let onCopy: () -> Void
    let onStop: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 5) {
                    Circle()
                        .fill(state.isPaused ? Color.orange : Color.green)
                        .frame(width: 6.5, height: 6.5)
                    Text(state.isPaused ? OmniL10n.loc("已暂停") : (state.isRemoteEngine ? OmniL10n.loc("云端引擎") : OmniL10n.loc("本地引擎")))
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                Text(state.subtitle)
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            HStack(spacing: 4) {
                Button(action: onCopy) {
                    Image(systemName: "doc.on.doc")
                        .font(.system(size: 11.5))
                        .frame(width: 24, height: 24)
                        .background(Circle().fill(Color.primary.opacity(0.08)))
                }
                .buttonStyle(.plain)
                .help(OmniL10n.loc("复制当前译文"))

                Button(action: onTogglePause) {
                    Image(systemName: state.isPaused ? "play.fill" : "pause.fill")
                        .font(.system(size: 11.5))
                        .frame(width: 24, height: 24)
                        .background(Circle().fill(Color.primary.opacity(0.08)))
                }
                .buttonStyle(.plain)
                .help(state.isPaused ? OmniL10n.loc("继续识别") : OmniL10n.loc("暂停识别"))

                Button(action: onStop) {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 24, height: 24)
                        .background(Circle().fill(Color.primary.opacity(0.08)))
                }
                .buttonStyle(.plain)
                .help(OmniL10n.loc("停止区域翻译 (ESC)"))
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .omniGlassSurface(RoundedRectangle(cornerRadius: 12, style: .continuous), material: .regularMaterial)
    }
}
