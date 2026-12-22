import AppKit
import CoreGraphics
import Foundation
import ImageIO
import Observation
import OmniKitCore
@preconcurrency import ScreenCaptureKit
import UniformTypeIdentifiers
import Vision

enum ScreenshotCaptureMode {
    case interactive
    case ocrOnly
    case ocrTranslate
    case ocrToAI
    case visionToAI
    case pipelineRegion
    case scrollCapture
    case recordRegion
    case watchTranslate
}

@Observable
@MainActor
final class ScreenshotService {
    @ObservationIgnored private var overlayWindow: ScreenshotOverlayWindow?
    @ObservationIgnored private var pinControllers: [PinWindowController] = []
    @ObservationIgnored private let ghostExitPill = PinGhostExitPillController()
    @ObservationIgnored private var ocrWindowController: OCRResultWindowController?
    @ObservationIgnored private var longCapturePreviewController: LongCaptureResultWindowController?
    @ObservationIgnored private var beautifierController: ScreenshotBeautifierWindowController?
    @ObservationIgnored private var quickAccessController: ScreenshotQuickAccessController?
    @ObservationIgnored private var pendingPipelineFinish: (() -> Void)?
    @ObservationIgnored var shouldShowQuickAccess: (() -> Bool)?
    @ObservationIgnored let historyStore: ScreenshotHistoryStore
    @ObservationIgnored private let historyIOQueue = DispatchQueue(label: "com.omnikit.screenshot.history", qos: .utility)

    private(set) var historyEntries: [ScreenshotHistoryEntry] = []
    private(set) var hasClickThroughPins: Bool = false

    init(storageDirectory: URL? = nil) {
        self.historyStore = ScreenshotHistoryStore(storageDirectory: storageDirectory, maxEntries: 20)
        self.historyEntries = historyStore.entries
    }

    private func cancelPendingPipelineCapture() {
        let finish = pendingPipelineFinish
        pendingPipelineFinish = nil
        finish?()
        overlayWindow?.closeOverlay()
        overlayWindow = nil
    }
    @ObservationIgnored private var isCapturing = false
    @ObservationIgnored private lazy var scrollingCaptureService: ScrollingCaptureService = {
        let service = ScrollingCaptureService()
        service.onFinish = { [weak self] image, wasSingleFrameStatic in
            guard let self else { return }
            self.copyImageToPasteboard(image, showQuickAccess: false, historyLabel: OmniL10n.loc("长截图"), sourceMode: "long")
            self.showLongCapturePreview(image, wasSingleFrameStatic: wasSingleFrameStatic)
        }
        return service
    }()

    func startScrollingCapture(permissionManager: PermissionManager) {
        startCapture(mode: .scrollCapture, permissionManager: permissionManager)
    }

    func startUnifiedRegionRecording(permissionManager: PermissionManager) {
        startCapture(mode: .recordRegion, permissionManager: permissionManager)
    }

    func startUnifiedRegionWatchTranslate(permissionManager: PermissionManager) {
        startCapture(mode: .watchTranslate, permissionManager: permissionManager)
    }

    @ObservationIgnored var onStartRegionRecording: ((CGRect, NSScreen) -> Void)?
    @ObservationIgnored var onStartRegionWatchTranslate: ((CGRect, NSScreen) -> Void)?
    @ObservationIgnored var onPickColorHex: ((String) -> Void)?
    @ObservationIgnored var onSendURLToDropShelf: ((URL) -> Void)?
    @ObservationIgnored var onOCRTextToScratchpad: ((String) -> Void)?
    @ObservationIgnored var onOCRTextToSnippet: ((String) -> Void)?
    @ObservationIgnored var onTranslateText: ((String, String) -> Void)?
    /// Line-by-line translator used by the in-place screenshot translation overlay. Wired by AppState.
    @ObservationIgnored var translateTextProvider: ((String) async -> String?)?
    @ObservationIgnored private var translatedOverlayController: TranslatedImageOverlayController?
    @ObservationIgnored var onOCRTextToAI: ((String, AIQuickActionKind) -> Void)?
    @ObservationIgnored var onImageToAI: ((CGImage) -> Void)?
    @ObservationIgnored var isAIEnabled: (() -> Bool)?

    func startCapture(mode: ScreenshotCaptureMode, permissionManager: PermissionManager) {
        guard !isCapturing else { return }

        guard CGPreflightScreenCaptureAccess() else {
            ToastHUDController.shared.show(
                message: OmniL10n.loc("需要屏幕录制权限以进行截图"),
                symbol: "camera.viewfinder",
                accent: .orange
            )
            permissionManager.request(.screenRecording)
            return
        }

        let targetScreen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main
        guard let screen = targetScreen else { return }

        cancelPendingPipelineCapture()
        quickAccessController?.dismiss()
        overlayWindow?.closeOverlay()
        overlayWindow = nil
        ToastHUDController.shared.hideNow()

        let windowRects = Self.collectOnScreenWindowRects(for: screen)

        isCapturing = true
        Task {
            defer { self.isCapturing = false }
            do {
                let image = try await captureScreenImage(for: screen)
                presentOverlay(image: image, screen: screen, mode: mode, windowRects: windowRects, permissionManager: permissionManager)
            } catch {
                ToastHUDController.shared.show(
                    message: OmniL10n.locf("截屏失败：%@", "\(error.localizedDescription)"),
                    symbol: "exclamationmark.triangle.fill",
                    accent: .red
                )
            }
        }
    }

    /// Captures a single region/window image for a Workflow Pipeline without mutating the clipboard or showing Quick Access.
    func captureRegionForPipeline(permissionManager: PermissionManager, completion: @escaping @MainActor (CGImage?) -> Void) {
        guard !isCapturing else {
            completion(nil)
            return
        }
        guard CGPreflightScreenCaptureAccess() else {
            ToastHUDController.shared.show(
                message: OmniL10n.loc("需要屏幕录制权限以进行截图"),
                symbol: "camera.viewfinder",
                accent: .orange
            )
            permissionManager.request(.screenRecording)
            completion(nil)
            return
        }
        let targetScreen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main
        guard let screen = targetScreen else {
            completion(nil)
            return
        }

        cancelPendingPipelineCapture()
        quickAccessController?.dismiss()
        overlayWindow?.closeOverlay()
        overlayWindow = nil
        ToastHUDController.shared.hideNow()

        var finished = false
        @MainActor
        func finishOnce(_ result: CGImage?) {
            guard !finished else { return }
            finished = true
            self.pendingPipelineFinish = nil
            self.overlayWindow?.closeOverlay()
            self.overlayWindow = nil
            completion(result)
        }
        self.pendingPipelineFinish = { finishOnce(nil) }

        let windowRects = Self.collectOnScreenWindowRects(for: screen)
        isCapturing = true
        Task {
            defer { self.isCapturing = false }
            do {
                let image = try await captureScreenImage(for: screen)
                guard !finished else { return }
                let overlay = ScreenshotOverlayWindow(
                    capturedImage: image,
                    screen: screen,
                    mode: .pipelineRegion,
                    windowRects: windowRects,
                    isAIReady: false,
                    onCopy: { img in finishOnce(img) },
                    onSave: { img in finishOnce(img) },
                    onPin: { img, _ in finishOnce(img) },
                    onOCR: { img in finishOnce(img) },
                    onTranslate: { img in finishOnce(img) },
                    onCopyColorHex: { _ in finishOnce(nil) },
                    onCancel: { finishOnce(nil) }
                )
                self.overlayWindow = overlay
                overlay.showOverlay()
            } catch {
                ToastHUDController.shared.show(
                    message: OmniL10n.locf("截屏失败：%@", "\(error.localizedDescription)"),
                    symbol: "exclamationmark.triangle.fill",
                    accent: .red
                )
                finishOnce(nil)
            }
        }
    }

    private static func collectOnScreenWindowRects(for screen: NSScreen) -> [CGRect] {
        guard let infoList = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else {
            return []
        }

        let primaryHeight = NSScreen.screens.first?.frame.height ?? screen.frame.height
        let screenTopQuartz = primaryHeight - screen.frame.maxY
        let screenBounds = CGRect(origin: .zero, size: screen.frame.size)
        let currentPID = ProcessInfo.processInfo.processIdentifier

        var results: [CGRect] = []
        for info in infoList {
            let layer = (info[kCGWindowLayer as String] as? Int) ?? -1
            let ownerPID = (info[kCGWindowOwnerPID as String] as? Int32) ?? 0
            let alpha = (info[kCGWindowAlpha as String] as? Double) ?? 1.0
            guard layer == 0, ownerPID != currentPID, alpha > 0.05 else { continue }
            guard let boundsDict = info[kCGWindowBounds as String] as? NSDictionary,
                  let quartzRect = CGRect(dictionaryRepresentation: boundsDict) else {
                continue
            }

            let localRect = CGRect(
                x: quartzRect.minX - screen.frame.minX,
                y: quartzRect.minY - screenTopQuartz,
                width: quartzRect.width,
                height: quartzRect.height
            ).intersection(screenBounds)

            if !localRect.isNull && localRect.width >= 44 && localRect.height >= 44 {
                results.append(localRect)
            }
        }
        return results
    }

    private func captureScreenImage(for screen: NSScreen) async throws -> CGImage {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        let screenNumber = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0

        guard let display = content.displays.first(where: { $0.displayID == screenNumber }) ?? content.displays.first else {
            throw NSError(domain: "OmniKit.Screenshot", code: -1, userInfo: [NSLocalizedDescriptionKey: OmniL10n.loc("未找到显示器")])
        }

        let ownPID = ProcessInfo.processInfo.processIdentifier
        let ownWindows = content.windows.filter { $0.owningApplication?.processID == ownPID }
        let filter = SCContentFilter(display: display, excludingWindows: ownWindows)
        let config = SCStreamConfiguration()
        config.width = Int(screen.frame.width * screen.backingScaleFactor)
        config.height = Int(screen.frame.height * screen.backingScaleFactor)
        config.showsCursor = false

        return try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
    }

    private func presentOverlay(image: CGImage, screen: NSScreen, mode: ScreenshotCaptureMode, windowRects: [CGRect], permissionManager: PermissionManager) {
        cancelPendingPipelineCapture()
        overlayWindow?.closeOverlay()

        let aiReady = isAIEnabled?() ?? false
        let overlay = ScreenshotOverlayWindow(
            capturedImage: image,
            screen: screen,
            mode: mode,
            windowRects: windowRects,
            isAIReady: aiReady,
            onCopy: { [weak self] finalImage in
                self?.copyImageToPasteboard(finalImage)
                self?.overlayWindow = nil
            },
            onSave: { [weak self] finalImage in
                self?.saveImagePanel(finalImage)
                self?.overlayWindow = nil
            },
            onPin: { [weak self] finalImage, screenRect in
                self?.pinImage(finalImage, at: screenRect)
                self?.overlayWindow = nil
            },
            onOCR: { [weak self] finalImage in
                self?.overlayWindow = nil
                switch mode {
                case .ocrToAI:
                    self?.performOCRToAI(on: finalImage, action: .ocrDigest)
                case .visionToAI:
                    self?.onImageToAI?(finalImage)
                default:
                    self?.performOCR(on: finalImage)
                }
            },
            onTranslate: { [weak self] finalImage in
                self?.overlayWindow = nil
                self?.performOCRTranslate(on: finalImage)
            },
            onScrollCapture: { [weak self] regionPoints, targetScreen in
                self?.overlayWindow = nil
                self?.scrollingCaptureService.start(withRegion: regionPoints, on: targetScreen, permissionManager: permissionManager)
            },
            onRecordRegion: { [weak self] regionPoints, targetScreen in
                self?.overlayWindow = nil
                self?.onStartRegionRecording?(regionPoints, targetScreen)
            },
            onWatchTranslate: { [weak self] regionPoints, targetScreen in
                self?.overlayWindow = nil
                self?.onStartRegionWatchTranslate?(regionPoints, targetScreen)
            },
            onBeautify: { [weak self] finalImage in
                self?.overlayWindow = nil
                self?.openBeautifier(for: finalImage, displayScale: screen.backingScaleFactor)
            },
            onVisionAI: aiReady ? { [weak self] finalImage in
                self?.overlayWindow = nil
                self?.onImageToAI?(finalImage)
            } : nil,
            onOCRAI: aiReady ? { [weak self] finalImage, action in
                self?.overlayWindow = nil
                self?.performOCRToAI(on: finalImage, action: action)
            } : nil,
            onCopyColorHex: { [weak self] hex in
                self?.overlayWindow = nil
                let pb = NSPasteboard.general
                pb.clearContents()
                pb.setString(hex, forType: .string)
                self?.onPickColorHex?(hex)
                ToastHUDController.shared.show(message: OmniL10n.locf("已取色 %@", "\(hex)"), symbol: "eyedropper.halffull", accent: .purple)
            },
            onCancel: { [weak self] in
                self?.overlayWindow = nil
            }
        )
        overlayWindow = overlay
        overlay.showOverlay()
    }

    nonisolated private static func encodePNGData(from cgImage: CGImage) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(
            data,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else {
            return nil
        }
        CGImageDestinationAddImage(dest, cgImage, nil)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return data as Data
    }

    func copyImageToPasteboard(
        _ cgImage: CGImage,
        showQuickAccess: Bool = true,
        historyLabel: String? = nil,
        sourceMode: String = "region"
    ) {
        let shouldRecord = showQuickAccess || historyLabel != nil
        let label = historyLabel ?? OmniL10n.loc("区域截图")
        Task { @MainActor [weak self] in
            guard let pngData = await Task.detached(priority: .userInitiated, operation: {
                Self.encodePNGData(from: cgImage)
            }).value else { return }
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setData(pngData, forType: .png)
            if shouldRecord, let self {
                let store = self.historyStore
                let w = cgImage.width
                let h = cgImage.height
                self.historyIOQueue.async { [weak self] in
                    _ = store.record(pngData: pngData, width: w, height: h, label: label, sourceMode: sourceMode)
                    let updated = store.entries
                    Task { @MainActor [weak self] in
                        self?.historyEntries = updated
                    }
                }
            }
            ToastHUDController.shared.show(message: OmniL10n.loc("截图已复制到剪贴板"), symbol: "camera.viewfinder", accent: .pink)
            if showQuickAccess {
                self?.presentQuickAccessIfEnabled(cgImage, pngData: pngData, alreadyCopied: true)
            }
        }
    }

    func saveImagePanel(_ cgImage: CGImage, showQuickAccess: Bool = true) {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd_HH-mm-ss"
        let defaultName = "OmniKit_\(formatter.string(from: Date())).png"

        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.nameFieldStringValue = defaultName
        panel.canCreateDirectories = true
        NSApp.activate(ignoringOtherApps: true)

        guard panel.runModal() == .OK, let url = panel.url else { return }
        Task { @MainActor [weak self] in
            let writeError: Error? = await Task.detached(priority: .userInitiated) {
                guard let pngData = Self.encodePNGData(from: cgImage) else {
                    return NSError(domain: "OmniKit.Screenshot", code: -2, userInfo: [NSLocalizedDescriptionKey: "PNG encode failed"])
                }
                do {
                    try pngData.write(to: url, options: .atomic)
                    return nil
                } catch {
                    return error
                }
            }.value
            if let writeError {
                ToastHUDController.shared.show(message: OmniL10n.locf("保存失败：%@", "\(writeError.localizedDescription)"), symbol: "exclamationmark.triangle.fill", accent: .red)
            } else {
                ToastHUDController.shared.show(message: OmniL10n.locf("已保存至 %@", "\(url.lastPathComponent)"), symbol: "square.and.arrow.down", accent: .green)
                if showQuickAccess {
                    self?.presentQuickAccessIfEnabled(cgImage, pngData: nil, alreadyCopied: false)
                }
            }
        }
    }

    func sendImageToDropShelf(_ cgImage: CGImage) {
        guard let onSendURLToDropShelf else { return }
        Task { @MainActor in
            let result: Result<URL, Error> = await Task.detached(priority: .userInitiated) {
                guard let data = Self.encodePNGData(from: cgImage) else {
                    return .failure(NSError(domain: "OmniKit.Screenshot", code: -2, userInfo: [NSLocalizedDescriptionKey: "PNG encode failed"]))
                }
                let formatter = DateFormatter()
                formatter.dateFormat = "yyyyMMdd_HHmmss"
                let name = "OmniKit_\(formatter.string(from: Date()))_\(UUID().uuidString.prefix(4)).png"
                let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(name)
                do {
                    try data.write(to: url, options: .atomic)
                    return .success(url)
                } catch {
                    return .failure(error)
                }
            }.value
            switch result {
            case .success(let fileURL):
                onSendURLToDropShelf(fileURL)
            case .failure(let err):
                ToastHUDController.shared.show(
                    message: OmniL10n.locf("保存失败：%@", "\(err.localizedDescription)"),
                    symbol: "exclamationmark.triangle.fill",
                    accent: .red
                )
            }
        }
    }

    private func presentQuickAccessIfEnabled(_ cgImage: CGImage, pngData: Data? = nil, alreadyCopied: Bool = true) {
        guard shouldShowQuickAccess?() ?? false else { return }
        let ctrl = quickAccessController ?? ScreenshotQuickAccessController()
        quickAccessController = ctrl
        let aiReady = isAIEnabled?() ?? false
        ctrl.show(
            cgImage: cgImage,
            pngData: pngData,
            alreadyCopied: alreadyCopied,
            appearance: NSApp.appearance,
            onSave: { [weak self] img in self?.saveImagePanel(img, showQuickAccess: false) },
            onBeautify: { [weak self] img in self?.openBeautifier(for: img) },
            onPin: { [weak self] img in self?.pinCenteredImage(img) },
            onOCR: { [weak self] img in self?.performOCR(on: img) },
            onTranslate: { [weak self] img in self?.performOCRTranslate(on: img) },
            onVisionAI: aiReady ? { [weak self] img in self?.onImageToAI?(img) } : nil,
            onCopy: { [weak self] img in self?.copyImageToPasteboard(img, showQuickAccess: false) },
            onSendToDropShelf: onSendURLToDropShelf != nil ? { [weak self] url in self?.onSendURLToDropShelf?(url) } : nil
        )
    }

    func showRecordingQuickAccess(
        record: ScreenRecordingRecord,
        thumbnail: NSImage?,
        alreadyCopied: Bool,
        preferredScreen: NSScreen?,
        onCopyFile: @escaping (ScreenRecordingRecord) -> Void,
        onOpen: @escaping (ScreenRecordingRecord) -> Void,
        onReveal: @escaping (ScreenRecordingRecord) -> Void,
        onTrim: ((ScreenRecordingRecord) -> Void)?,
        onShareLAN: ((ScreenRecordingRecord) -> Void)?
    ) {
        let ctrl = quickAccessController ?? ScreenshotQuickAccessController()
        quickAccessController = ctrl
        ctrl.showRecording(
            record: record,
            thumbnail: thumbnail,
            alreadyCopied: alreadyCopied,
            preferredScreen: preferredScreen,
            appearance: NSApp.appearance,
            onCopyFile: onCopyFile,
            onOpen: onOpen,
            onReveal: onReveal,
            onTrim: onTrim,
            onShareLAN: onShareLAN
        )
    }

    func pinCenteredImage(_ cgImage: CGImage) {
        let vis = (NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1200, height: 800)
        let imgW = max(1, CGFloat(cgImage.width))
        let imgH = max(1, CGFloat(cgImage.height))
        let maxW = min(460, vis.width * 0.65)
        let maxH = min(640, vis.height * 0.78)
        let scale = min(1.0, min(maxW / imgW, maxH / imgH))
        let w = max(80, imgW * scale)
        let h = max(80, imgH * scale)
        let rect = NSRect(x: vis.midX - w / 2, y: vis.midY - h / 2, width: w, height: h)
        pinImage(cgImage, at: rect)
    }

    private func showLongCapturePreview(_ cgImage: CGImage, wasSingleFrameStatic: Bool) {
        longCapturePreviewController?.close()
        let aiReady = isAIEnabled?() ?? false
        let controller = LongCaptureResultWindowController(
            cgImage: cgImage,
            wasSingleFrameStatic: wasSingleFrameStatic,
            appearance: NSApp.appearance,
            onCopy: { [weak self] img in self?.copyImageToPasteboard(img, showQuickAccess: false) },
            onSave: { [weak self] img in self?.saveImagePanel(img, showQuickAccess: false) },
            onPin: { [weak self] img in self?.pinCenteredImage(img) },
            onOCR: { [weak self] img in self?.performOCR(on: img) },
            onTranslate: { [weak self] img in self?.performOCRTranslate(on: img) },
            onBeautify: { [weak self] img in self?.openBeautifier(for: img) },
            onVisionAI: aiReady ? { [weak self] img in self?.onImageToAI?(img) } : nil,
            onSendToDropShelf: onSendURLToDropShelf != nil ? { [weak self] img in self?.sendImageToDropShelf(img) } : nil,
            onClosed: { [weak self] closed in
                if self?.longCapturePreviewController === closed {
                    self?.longCapturePreviewController = nil
                }
            }
        )
        longCapturePreviewController = controller
        controller.show()
    }

    func openBeautifier(for cgImage: CGImage, displayScale: CGFloat? = nil) {
        beautifierController?.close()
        let controller = ScreenshotBeautifierWindowController(
            cgImage: cgImage,
            displayScale: displayScale ?? (NSScreen.main?.backingScaleFactor ?? 2.0),
            appearance: NSApp.appearance,
            onCopy: { [weak self] rendered in self?.copyImageToPasteboard(rendered, showQuickAccess: false) },
            onSave: { [weak self] rendered in self?.saveImagePanel(rendered, showQuickAccess: false) },
            onPin: { [weak self] rendered in self?.pinCenteredImage(rendered) },
            onClosed: { [weak self] closed in
                if self?.beautifierController === closed {
                    self?.beautifierController = nil
                }
            }
        )
        beautifierController = controller
        controller.show()
    }

    func pinImage(_ cgImage: CGImage, at screenRect: NSRect) {
        let controller = PinWindowController(
            cgImage: cgImage,
            initialScreenRect: screenRect,
            onOCR: { [weak self] img in self?.performOCR(on: img) },
            onTranslate: { [weak self] img in self?.performOCRTranslate(on: img) },
            onBeautify: { [weak self] img in self?.openBeautifier(for: img) },
            onVisionAI: { [weak self] img in
                guard let self, (self.isAIEnabled?() ?? false) else { return }
                self.onImageToAI?(img)
            },
            canVisionAI: { [weak self] in
                self?.isAIEnabled?() ?? false
            }
        ) { [weak self] closed in
            self?.pinControllers.removeAll { $0 === closed }
            self?.refreshClickThroughStatus()
        }
        controller.onClickThroughChanged = { [weak self] _ in
            self?.refreshClickThroughStatus()
        }
        pinControllers.append(controller)
        controller.showPin()
    }

    func disableAllPinClickThrough() {
        for pin in pinControllers where pin.isClickThrough {
            pin.setClickThrough(false)
        }
        refreshClickThroughStatus()
        ToastHUDController.shared.show(message: OmniL10n.loc("已恢复所有贴图鼠标交互"), symbol: "cursorarrow", accent: .green)
    }

    private func refreshClickThroughStatus() {
        let activePin = pinControllers.first(where: { $0.isClickThrough })
        let active = activePin != nil
        hasClickThroughPins = active
        ghostExitPill.setVisible(active, on: activePin?.currentScreen, appearance: activePin?.currentAppearance) { [weak self] in
            self?.disableAllPinClickThrough()
        }
    }

    func loadHistoryImage(for entry: ScreenshotHistoryEntry) -> CGImage? {
        guard let url = historyStore.imageURL(for: entry),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            return nil
        }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    func loadHistoryImageAsync(for entry: ScreenshotHistoryEntry) async -> CGImage? {
        guard let url = historyStore.imageURL(for: entry) else { return nil }
        return await withCheckedContinuation { continuation in
            historyIOQueue.async {
                guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
                    continuation.resume(returning: nil)
                    return
                }
                continuation.resume(returning: CGImageSourceCreateImageAtIndex(source, 0, nil))
            }
        }
    }

    func reopenHistoryEntryForBeautify(_ entry: ScreenshotHistoryEntry) {
        Task { @MainActor [weak self] in
            guard let self, let img = await self.loadHistoryImageAsync(for: entry) else { return }
            self.openBeautifier(for: img)
        }
    }

    func pinHistoryEntry(_ entry: ScreenshotHistoryEntry) {
        Task { @MainActor [weak self] in
            guard let self, let img = await self.loadHistoryImageAsync(for: entry) else { return }
            self.pinCenteredImage(img)
        }
    }

    func ocrHistoryEntry(_ entry: ScreenshotHistoryEntry) {
        Task { @MainActor [weak self] in
            guard let self, let img = await self.loadHistoryImageAsync(for: entry) else { return }
            self.performOCR(on: img)
        }
    }

    func copyHistoryEntry(_ entry: ScreenshotHistoryEntry) {
        Task { @MainActor [weak self] in
            guard let self, let img = await self.loadHistoryImageAsync(for: entry) else { return }
            self.copyImageToPasteboard(img, showQuickAccess: false)
        }
    }

    func deleteHistoryEntry(id: UUID) {
        let store = historyStore
        historyIOQueue.async { [weak self] in
            store.delete(id: id)
            let updated = store.entries
            Task { @MainActor [weak self] in
                self?.historyEntries = updated
            }
        }
    }

    func clearHistory() {
        let store = historyStore
        historyIOQueue.async { [weak self] in
            store.clearAll()
            let updated = store.entries
            Task { @MainActor [weak self] in
                self?.historyEntries = updated
            }
        }
    }

    func performOCR(on cgImage: CGImage) {
        ToastHUDController.shared.show(message: OmniL10n.loc("正在识别文字…"), symbol: "text.viewfinder", accent: .blue)

        Task {
            guard let recognized = await Self.recognizeText(from: cgImage), !recognized.isEmpty else {
                ToastHUDController.shared.show(message: OmniL10n.loc("未识别到文字"), symbol: "text.magnifyingglass", accent: .secondary)
                return
            }
            let lineCount = recognized.components(separatedBy: .newlines).count
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setString(recognized, forType: .string)
            ToastHUDController.shared.show(message: OmniL10n.locf("OCR 完成并已复制（%@ 行）", "\(lineCount)"), symbol: "doc.text.viewfinder", accent: .green)
            showOCRWindow(text: recognized)
        }
    }

    func performOCRTranslate(on cgImage: CGImage) {
        ToastHUDController.shared.show(message: OmniL10n.loc("正在识别并翻译…"), symbol: "character.book.closed.fill", accent: .indigo)

        Task { @MainActor [weak self] in
            guard let self else { return }
            // Preferred path: per-line OCR with bounding boxes → batched translation → in-place overlay.
            if let translateTextProvider {
                let lines = await Self.recognizeTextLines(from: cgImage)
                let usable = lines.filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
                if !usable.isEmpty {
                    let capped = Array(usable.prefix(60))
                    guard let translated = await Self.batchTranslateLines(capped, provider: translateTextProvider) else {
                        ToastHUDController.shared.show(
                            message: OmniL10n.loc("翻译服务暂不可用，请检查网络或 AI 配置"),
                            symbol: "exclamationmark.triangle",
                            accent: .orange
                        )
                        return
                    }
                    translatedOverlayController?.close()
                    let controller = TranslatedImageOverlayController(image: cgImage, lines: translated)
                    controller.onClosed = { [weak self, weak controller] in
                        if let controller, self?.translatedOverlayController === controller {
                            self?.translatedOverlayController = nil
                        }
                    }
                    translatedOverlayController = controller
                    controller.show()
                    return
                }
            }
            guard let recognized = await Self.recognizeText(from: cgImage), !recognized.isEmpty else {
                ToastHUDController.shared.show(message: OmniL10n.loc("未识别到可翻译文字"), symbol: "text.magnifyingglass", accent: .secondary)
                return
            }
            onTranslateText?(recognized, OmniL10n.loc("截图直译"))
        }
    }

    func performOCRToAI(on cgImage: CGImage, action: AIQuickActionKind = .ocrDigest) {
        ToastHUDController.shared.show(message: OmniL10n.loc("正在识别文字并发往 AI…"), symbol: "sparkles", accent: .purple)

        Task {
            guard let recognized = await Self.recognizeText(from: cgImage), !recognized.isEmpty else {
                ToastHUDController.shared.show(message: OmniL10n.loc("未识别到文字"), symbol: "text.magnifyingglass", accent: .secondary)
                return
            }
            onOCRTextToAI?(recognized, action)
        }
    }

    private static func batchTranslateLines(
        _ lines: [(text: String, box: CGRect)],
        provider: @escaping (String) async -> String?
    ) async -> [(original: String, translation: String, box: CGRect)]? {
        var output: [(original: String, translation: String, box: CGRect)] = []
        let chunkSize = 20
        var start = 0
        while start < lines.count {
            let end = min(start + chunkSize, lines.count)
            let chunk = Array(lines[start..<end])
            let originals = chunk.map(\.text)
            let joined = originals.joined(separator: "\n")
            guard let block = await provider(joined) else {
                // Abort cleanly if the translation engine itself failed instead of firing 60 fallback requests.
                return output.isEmpty ? nil : output
            }
            if let aligned = TranslationEngine.alignBatchLines(originals: originals, translatedBlock: block) {
                for (item, trans) in zip(chunk, aligned) {
                    output.append((original: item.text, translation: trans, box: item.box))
                }
            } else {
                // Fall back to individual lines only when the engine merged/split line breaks cleanly.
                for item in chunk {
                    let single = await provider(item.text)
                    let text = (single?.isEmpty == false ? single! : item.text)
                    output.append((original: item.text, translation: text, box: item.box))
                }
            }
            start = end
        }
        return output
    }

    /// OCR that also returns each line's bounding box (Vision-normalized, bottom-left origin)
    /// so callers can render translations in place over the source image.
    nonisolated static func recognizeTextLines(from cgImage: CGImage) async -> [(text: String, box: CGRect)] {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let request = VNRecognizeTextRequest()
                request.recognitionLevel = .accurate
                request.recognitionLanguages = ["zh-Hans", "zh-Hant", "en-US", "ja-JP", "ko-KR"]
                request.usesLanguageCorrection = true

                let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
                do {
                    try handler.perform([request])
                    let lines: [(text: String, box: CGRect)] = (request.results ?? []).compactMap { observation in
                        guard let candidate = observation.topCandidates(1).first else { return nil }
                        return (text: candidate.string, box: observation.boundingBox)
                    }
                    continuation.resume(returning: lines)
                } catch {
                    continuation.resume(returning: [])
                }
            }
        }
    }

    nonisolated static func recognizeText(from cgImage: CGImage) async -> String? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let request = VNRecognizeTextRequest()
                request.recognitionLevel = .accurate
                request.recognitionLanguages = ["zh-Hans", "zh-Hant", "en-US", "ja-JP", "ko-KR"]
                request.usesLanguageCorrection = true

                let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
                do {
                    try handler.perform([request])
                    let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
                    let recognized = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
                    continuation.resume(returning: recognized.isEmpty ? nil : recognized)
                } catch {
                    continuation.resume(returning: nil)
                }
            }
        }
    }

    private func showOCRWindow(text: String) {
        ocrWindowController?.close()
        let sendToAIHandler: ((String, AIQuickActionKind) -> Void)? = (isAIEnabled?() ?? false)
            ? { [weak self] editedText, action in
                self?.onOCRTextToAI?(editedText, action)
            }
            : nil
        let ctrl = OCRResultWindowController(
            text: text,
            onTranslate: { [weak self] editedText in
                self?.onTranslateText?(editedText, OmniL10n.loc("OCR 识别"))
            },
            onSendToAI: sendToAIHandler,
            onSendToScratchpad: onOCRTextToScratchpad,
            onSaveAsSnippet: onOCRTextToSnippet,
            onClosed: { [weak self] in
                self?.ocrWindowController = nil
            }
        )
        ocrWindowController = ctrl
        ctrl.show()
    }
}
