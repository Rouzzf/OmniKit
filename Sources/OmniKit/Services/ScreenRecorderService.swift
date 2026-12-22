@preconcurrency import AVFoundation
import AppKit
import CoreImage
import Foundation
import Observation
import OmniKitCore
@preconcurrency import ScreenCaptureKit
import SwiftUI

struct ScreenRecordingRecord: Identifiable, Codable, Sendable {
    let id: UUID
    let url: URL
    let format: ScreenRecordingFormat
    let durationSeconds: TimeInterval
    let frameCount: Int
    let fileSizeBytes: Int64
    let createdAt: Date
    let clickEvents: [RecordingClickEvent]?

    init(
        id: UUID = UUID(),
        url: URL,
        format: ScreenRecordingFormat,
        durationSeconds: TimeInterval,
        frameCount: Int,
        fileSizeBytes: Int64,
        createdAt: Date = Date(),
        clickEvents: [RecordingClickEvent]? = nil
    ) {
        self.id = id
        self.url = url
        self.format = format
        self.durationSeconds = durationSeconds
        self.frameCount = frameCount
        self.fileSizeBytes = fileSizeBytes
        self.createdAt = createdAt
        self.clickEvents = clickEvents
    }
}

/// Serial SCStreamOutput delegate streaming MP4 directly to disk via AVAssetWriter or buffering downscaled GIF frames.
private final class RecordingStreamCoordinator: NSObject, SCStreamOutput, SCStreamDelegate, @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.omnikit.screenrecorder.stream")
    private let ciContext = CIContext()
    private let format: ScreenRecordingFormat
    private let maxWidth: Int
    private let maxGIFFrames: Int

    private var assetWriter: AVAssetWriter?
    private var videoInput: AVAssetWriterInput?
    private var audioInput: AVAssetWriterInput?
    private var micInput: AVAssetWriterInput?
    private var sessionStarted = false
    private var isPaused = false
    private var pauseStartedPTS: Double?
    private var pauseStartedWallTime: Double?
    private var accumulatedPausedSeconds: Double = 0
    private(set) var timedGIFFrames: [(image: CGImage, pts: Double)] = []
    private(set) var frameCount = 0
    private(set) var outputURL: URL
    var onFrameTick: (@Sendable (Int) -> Void)?
    var onFirstVideoFrame: (@Sendable () -> Void)?
    var onAutoFinish: (@Sendable () -> Void)?

    init(
        format: ScreenRecordingFormat,
        outputURL: URL,
        targetWidth: Int,
        targetHeight: Int,
        maxWidth: Int,
        recordAudio: Bool,
        recordMicrophone: Bool,
        maxGIFFrames: Int = 450
    ) throws {
        self.format = format
        self.outputURL = outputURL
        self.maxWidth = maxWidth
        self.maxGIFFrames = maxGIFFrames
        super.init()

        if format == .mp4 {
            try? FileManager.default.removeItem(at: outputURL)
            let writer = try AVAssetWriter(outputURL: outputURL, fileType: .mp4)
            let evenW = max(2, targetWidth % 2 == 0 ? targetWidth : targetWidth - 1)
            let evenH = max(2, targetHeight % 2 == 0 ? targetHeight : targetHeight - 1)

            let videoSettings: [String: Any] = [
                AVVideoCodecKey: AVVideoCodecType.h264,
                AVVideoWidthKey: evenW,
                AVVideoHeightKey: evenH,
                AVVideoCompressionPropertiesKey: [
                    AVVideoAverageBitRateKey: max(2_000_000, evenW * evenH * 4)
                ]
            ]
            let vInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
            vInput.expectsMediaDataInRealTime = true
            if writer.canAdd(vInput) {
                writer.add(vInput)
                self.videoInput = vInput
            }

            if recordAudio {
                let audioSettings: [String: Any] = [
                    AVFormatIDKey: kAudioFormatMPEG4AAC,
                    AVNumberOfChannelsKey: 2,
                    AVSampleRateKey: 48_000,
                    AVEncoderBitRateKey: 128_000
                ]
                let aInput = AVAssetWriterInput(mediaType: .audio, outputSettings: audioSettings)
                aInput.expectsMediaDataInRealTime = true
                if writer.canAdd(aInput) {
                    writer.add(aInput)
                    self.audioInput = aInput
                }
            }

            if recordMicrophone {
                let micSettings: [String: Any] = [
                    AVFormatIDKey: kAudioFormatMPEG4AAC,
                    AVNumberOfChannelsKey: 1,
                    AVSampleRateKey: 48_000,
                    AVEncoderBitRateKey: 96_000
                ]
                let mInput = AVAssetWriterInput(mediaType: .audio, outputSettings: micSettings)
                mInput.expectsMediaDataInRealTime = true
                if writer.canAdd(mInput) {
                    writer.add(mInput)
                    self.micInput = mInput
                }
            }

            guard writer.startWriting() else {
                throw ScreenRecorderError.writerFailed(writer.error?.localizedDescription ?? OmniL10n.loc("AVAssetWriter 启动失败"))
            }
            self.assetWriter = writer
        }
    }

    var sampleQueue: DispatchQueue { queue }

    func setPaused(_ paused: Bool) {
        queue.async {
            if self.isPaused == paused { return }
            self.isPaused = paused
            if paused {
                self.pauseStartedWallTime = CACurrentMediaTime()
            } else {
                if self.pauseStartedPTS == nil, let wallStart = self.pauseStartedWallTime {
                    let delta = CACurrentMediaTime() - wallStart
                    if delta > 0.001 && delta.isFinite {
                        self.accumulatedPausedSeconds += delta
                    }
                }
                self.pauseStartedWallTime = nil
            }
        }
    }

    func cancel() {
        queue.async {
            if let writer = self.assetWriter, writer.status == .writing {
                writer.cancelWriting()
            }
        }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard CMSampleBufferDataIsReady(sampleBuffer) else { return }

        if isPaused {
            if type == .screen {
                let pts = CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sampleBuffer))
                if pts.isFinite && pauseStartedPTS == nil {
                    pauseStartedPTS = pts
                }
            }
            return
        }

        if let pauseStart = pauseStartedPTS {
            if type == .screen {
                let pts = CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sampleBuffer))
                if pts.isFinite && pts > pauseStart {
                    accumulatedPausedSeconds += (pts - pauseStart)
                }
                pauseStartedPTS = nil
            } else {
                // Drop pre-resync audio/mic samples until the first post-resume video frame updates paused offset.
                return
            }
        }

        switch format {
        case .mp4:
            handleMP4Sample(sampleBuffer, type: type)
        case .gif:
            if type == .screen {
                handleGIFFrame(sampleBuffer)
            }
        }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) {
        onAutoFinish?()
    }

    private func retimeSampleBuffer(_ sampleBuffer: CMSampleBuffer, subtractSeconds offsetSeconds: Double) -> CMSampleBuffer? {
        guard offsetSeconds > 0.001 else { return sampleBuffer }
        var timingCount: CMItemCount = 0
        guard CMSampleBufferGetSampleTimingInfoArray(sampleBuffer, entryCount: 0, arrayToFill: nil, entriesNeededOut: &timingCount) == noErr,
              timingCount > 0 else {
            return sampleBuffer
        }
        var timings = Array(repeating: CMSampleTimingInfo(), count: Int(timingCount))
        guard CMSampleBufferGetSampleTimingInfoArray(sampleBuffer, entryCount: timingCount, arrayToFill: &timings, entriesNeededOut: &timingCount) == noErr else {
            return sampleBuffer
        }
        let delta = CMTime(seconds: offsetSeconds, preferredTimescale: 1_000_000)
        for i in 0..<timings.count {
            if timings[i].presentationTimeStamp.isValid && timings[i].presentationTimeStamp.isNumeric {
                timings[i].presentationTimeStamp = CMTimeSubtract(timings[i].presentationTimeStamp, delta)
            }
            if timings[i].decodeTimeStamp.isValid && timings[i].decodeTimeStamp.isNumeric {
                timings[i].decodeTimeStamp = CMTimeSubtract(timings[i].decodeTimeStamp, delta)
            }
        }
        var retimed: CMSampleBuffer?
        let status = CMSampleBufferCreateCopyWithNewTiming(
            allocator: kCFAllocatorDefault,
            sampleBuffer: sampleBuffer,
            sampleTimingEntryCount: timings.count,
            sampleTimingArray: &timings,
            sampleBufferOut: &retimed
        )
        return status == noErr ? (retimed ?? sampleBuffer) : sampleBuffer
    }

    private func handleMP4Sample(_ sampleBuffer: CMSampleBuffer, type: SCStreamOutputType) {
        guard let writer = assetWriter else { return }
        guard writer.status == .writing else { return }

        guard let adjustedBuffer = retimeSampleBuffer(sampleBuffer, subtractSeconds: accumulatedPausedSeconds) else { return }

        switch type {
        case .screen:
            guard let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
                  let statusRaw = attachments.first?[.status] as? Int,
                  let status = SCFrameStatus(rawValue: statusRaw),
                  status == .complete else {
                return
            }
            if !sessionStarted {
                let pts = CMSampleBufferGetPresentationTimeStamp(adjustedBuffer)
                writer.startSession(atSourceTime: pts)
                sessionStarted = true
                onFirstVideoFrame?()
            }
            if let vInput = videoInput, vInput.isReadyForMoreMediaData, writer.status == .writing {
                if vInput.append(adjustedBuffer) {
                    frameCount += 1
                    onFrameTick?(frameCount)
                }
            }
        case .audio:
            guard sessionStarted, let aInput = audioInput, aInput.isReadyForMoreMediaData, writer.status == .writing else { return }
            aInput.append(adjustedBuffer)
        case .microphone:
            guard sessionStarted, let mInput = micInput, mInput.isReadyForMoreMediaData, writer.status == .writing else { return }
            mInput.append(adjustedBuffer)
        @unknown default:
            break
        }
    }

    private func handleGIFFrame(_ sampleBuffer: CMSampleBuffer) {
        guard let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
              let statusRaw = attachments.first?[.status] as? Int,
              let status = SCFrameStatus(rawValue: statusRaw),
              status == .complete else {
            return
        }
        guard let pb = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        let ci = CIImage(cvImageBuffer: pb)
        guard let rawCG = ciContext.createCGImage(ci, from: ci.extent) else { return }
        let downscaled = ScreenRecorderEngine.resizeCGImage(rawCG, maxWidth: maxWidth)
        let rawPTS = CMTimeGetSeconds(CMSampleBufferGetPresentationTimeStamp(sampleBuffer))
        let adjustedPTS = rawPTS.isFinite ? max(0, rawPTS - accumulatedPausedSeconds) : Double(timedGIFFrames.count) * 0.1
        timedGIFFrames.append((image: downscaled, pts: adjustedPTS))
        frameCount = timedGIFFrames.count
        onFrameTick?(frameCount)
        if timedGIFFrames.count >= maxGIFFrames {
            onAutoFinish?()
        }
    }

    func finishMP4() async throws -> Int {
        guard assetWriter != nil else { return frameCount }
        return try await withCheckedThrowingContinuation { continuation in
            queue.async {
                guard let writer = self.assetWriter else {
                    continuation.resume(returning: self.frameCount)
                    return
                }
                guard writer.status == .writing else {
                    let msg = writer.error?.localizedDescription ?? OmniL10n.loc("视频写入器状态异常")
                    continuation.resume(throwing: ScreenRecorderError.writerFailed(msg))
                    return
                }
                if !self.sessionStarted {
                    writer.cancelWriting()
                    continuation.resume(throwing: ScreenRecorderError.emptyFrames)
                    return
                }
                self.videoInput?.markAsFinished()
                self.audioInput?.markAsFinished()
                self.micInput?.markAsFinished()
                writer.finishWriting {
                    let status = self.assetWriter?.status
                    let errorMessage = self.assetWriter?.error?.localizedDescription ?? OmniL10n.loc("完成写入失败")
                    if status == .failed {
                        continuation.resume(throwing: ScreenRecorderError.writerFailed(errorMessage))
                    } else {
                        continuation.resume(returning: self.frameCount)
                    }
                }
            }
        }
    }

    func collectTimedGIFFrames(fallbackFPS: Double) async -> [(image: CGImage, delay: Double)] {
        await withCheckedContinuation { continuation in
            queue.async {
                let raw = self.timedGIFFrames
                self.timedGIFFrames.removeAll()
                guard !raw.isEmpty else {
                    continuation.resume(returning: [])
                    return
                }
                let defaultDelay = 1.0 / max(1.0, fallbackFPS)
                var result: [(image: CGImage, delay: Double)] = []
                result.reserveCapacity(raw.count)
                for i in 0..<raw.count {
                    let delay: Double
                    if i + 1 < raw.count {
                        let delta = raw[i + 1].pts - raw[i].pts
                        delay = delta > 0.02 ? min(3.0, delta) : defaultDelay
                    } else {
                        delay = defaultDelay
                    }
                    result.append((image: raw[i].image, delay: delay))
                }
                continuation.resume(returning: result)
            }
        }
    }
}

@Observable
@MainActor
final class ScreenRecorderService {
    private static let configDefaultsKey = "omnikit.screenRecorder.config"
    private static let saveDirDefaultsKey = "omnikit.screenRecorder.saveDirectory"

    var config: ScreenRecordingConfig {
        didSet {
            if config.format == .gif && config.fps > 30 {
                config.fps = 30
            }
            saveConfig()
        }
    }
    var customSaveDirectoryPath: String {
        didSet {
            UserDefaults.standard.set(customSaveDirectoryPath, forKey: Self.saveDirDefaultsKey)
        }
    }
    var resolvedSaveDirectory: URL {
        let trimmed = customSaveDirectoryPath.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            return URL(fileURLWithPath: trimmed, isDirectory: true)
        }
        return FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
    }
    private(set) var isRecording = false
    private(set) var isPaused = false
    private(set) var isExporting = false
    private(set) var elapsedSeconds: TimeInterval = 0
    private(set) var capturedFrameCount = 0
    private(set) var history: [ScreenRecordingRecord] = []
    private(set) var lastError: String?

    weak var keystrokeHUDController: KeystrokeHUDController?
    @ObservationIgnored var onExportReady: ((ScreenRecordingRecord, NSScreen?) -> Void)?

    @ObservationIgnored private var stream: SCStream?
    @ObservationIgnored private var coordinator: RecordingStreamCoordinator?
    @ObservationIgnored private var durationTimer: Timer?
    @ObservationIgnored private var regionOverlayPanel: RegionSelectPanel?
    @ObservationIgnored private var regionBorderPanel: RegionBorderOverlayPanel?
    @ObservationIgnored private var controlHUDPanel: RecordingControlHUDPanel?
    @ObservationIgnored private var countdownPanel: RecordingCountdownPanel?
    @ObservationIgnored private var resultOverlayPanel: RecordingResultOverlayPanel?
    @ObservationIgnored private var countdownTask: Task<Void, Never>?
    @ObservationIgnored private var startupTask: Task<Void, Never>?
    @ObservationIgnored private var resultDismissTask: Task<Void, Never>?
    @ObservationIgnored private var countdownLocalEscMonitor: Any?
    @ObservationIgnored private var countdownGlobalEscMonitor: Any?
    @ObservationIgnored private var captureSessionToken: Int = 0
    @ObservationIgnored private var didEnableKeystrokeForSession = false
    @ObservationIgnored private var accumulatedActiveSeconds: TimeInterval = 0
    @ObservationIgnored private var activeResumeDate: Date?
    @ObservationIgnored private var activeOutputURL: URL?
    @ObservationIgnored private var activeFormat: ScreenRecordingFormat = .gif
    @ObservationIgnored private var activeConfigSnapshot = ScreenRecordingConfig()
    @ObservationIgnored private var activeRecordingScreen: NSScreen?
    @ObservationIgnored private var activeCaptureScreenRect: CGRect?
    @ObservationIgnored private var recordedClickEvents: [RecordingClickEvent] = []
    @ObservationIgnored private let clickMonitorBag = ClickMonitorBag()
    @ObservationIgnored private let historyURL: URL

    init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = appSupport.appendingPathComponent("OmniKit", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        self.historyURL = dir.appendingPathComponent("recordings_history.json")
        self.customSaveDirectoryPath = UserDefaults.standard.string(forKey: Self.saveDirDefaultsKey) ?? ""

        if let data = UserDefaults.standard.data(forKey: Self.configDefaultsKey),
           let decoded = try? JSONDecoder().decode(ScreenRecordingConfig.self, from: data) {
            self.config = decoded
        } else {
            self.config = ScreenRecordingConfig()
        }
        loadPersistedHistory()
    }

    private func saveConfig() {
        if let data = try? JSONEncoder().encode(config) {
            UserDefaults.standard.set(data, forKey: Self.configDefaultsKey)
        }
    }

    private func loadPersistedHistory() {
        guard let data = try? Data(contentsOf: historyURL),
              let decoded = try? JSONDecoder().decode([ScreenRecordingRecord].self, from: data) else {
            return
        }
        history = decoded.filter { FileManager.default.fileExists(atPath: $0.url.path) }
    }

    private func persistHistory() {
        let trimmed = Array(history.prefix(40))
        if trimmed.count != history.count {
            history = trimmed
        }
        guard let data = try? JSONEncoder().encode(trimmed) else { return }
        try? data.write(to: historyURL, options: .atomic)
    }

    /// Begins region capture from an external unified selection stage.
    func startWithRegion(_ cropLocalRect: CGRect, on screen: NSScreen, permissionManager: PermissionManager) {
        guard !isRecording && !isExporting else { return }
        guard cropLocalRect.width >= 24, cropLocalRect.height >= 24 else { return }
        guard CGPreflightScreenCaptureAccess() else {
            ToastHUDController.shared.show(message: OmniL10n.loc("需要屏幕录制权限以进行录屏"), symbol: "record.circle", accent: .orange)
            permissionManager.request(.screenRecording)
            return
        }
        beginCapture(on: screen, cropLocalRect: cropLocalRect)
    }

    func startRegionRecording(permissionManager: PermissionManager) {
        guard !isRecording && !isExporting else { return }
        guard CGPreflightScreenCaptureAccess() else {
            ToastHUDController.shared.show(message: OmniL10n.loc("需要屏幕录制权限以进行录屏"), symbol: "record.circle", accent: .orange)
            permissionManager.request(.screenRecording)
            return
        }

        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main
        guard let screen else { return }

        regionOverlayPanel?.orderOut(nil)
        let selector = RegionSelectPanel(screen: screen) { [weak self] selectedLocalRect in
            Task { @MainActor [weak self] in
                self?.regionOverlayPanel = nil
                if let rect = selectedLocalRect, rect.width >= 24, rect.height >= 24 {
                    self?.beginCapture(on: screen, cropLocalRect: rect)
                }
            }
        }
        regionOverlayPanel = selector
        selector.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func startFullScreenRecording(permissionManager: PermissionManager) {
        guard !isRecording && !isExporting else { return }
        guard CGPreflightScreenCaptureAccess() else {
            ToastHUDController.shared.show(message: OmniL10n.loc("需要屏幕录制权限以进行录屏"), symbol: "record.circle", accent: .orange)
            permissionManager.request(.screenRecording)
            return
        }
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { NSMouseInRect(mouse, $0.frame, false) }) ?? NSScreen.main
        guard let screen else { return }
        beginCapture(on: screen, cropLocalRect: nil)
    }

    func togglePause() {
        guard isRecording, stream != nil else { return }
        if isPaused {
            isPaused = false
            activeResumeDate = Date()
            coordinator?.setPaused(false)
        } else {
            if let resumed = activeResumeDate {
                accumulatedActiveSeconds += Date().timeIntervalSince(resumed)
                activeResumeDate = nil
            }
            isPaused = true
            coordinator?.setPaused(true)
        }
    }

    func cancelRecording() {
        guard isRecording else { return }
        cleanupCountdownMonitors()
        isRecording = false
        isPaused = false
        CameraOverlayController.shared.hide()
        captureSessionToken &+= 1
        startupTask?.cancel()
        startupTask = nil
        durationTimer?.invalidate()
        durationTimer = nil
        clickMonitorBag.remove()
        recordedClickEvents = []
        activeCaptureScreenRect = nil
        regionBorderPanel?.orderOut(nil)
        regionBorderPanel = nil
        controlHUDPanel?.orderOut(nil)
        controlHUDPanel = nil

        if let countdownTask, stream == nil {
            countdownTask.cancel()
            self.countdownTask = nil
            countdownPanel?.orderOut(nil)
            countdownPanel = nil
            keystrokeHUDController?.preferredScreen = nil
            ToastHUDController.shared.show(message: OmniL10n.loc("已取消录屏"), symbol: "xmark.circle", accent: .secondary)
            return
        }

        if didEnableKeystrokeForSession {
            keystrokeHUDController?.setEnabled(false, showToast: false)
            didEnableKeystrokeForSession = false
        }
        keystrokeHUDController?.preferredScreen = nil

        let currentStream = stream
        let currentCoordinator = coordinator
        let partialURL = activeOutputURL
        stream = nil
        coordinator = nil
        activeOutputURL = nil
        activeRecordingScreen = nil

        currentCoordinator?.cancel()
        Task {
            if let currentStream {
                try? await currentStream.stopCapture()
            }
            if let partialURL {
                try? FileManager.default.removeItem(at: partialURL)
            }
        }
        ToastHUDController.shared.show(message: OmniL10n.loc("已放弃本次录制"), symbol: "trash", accent: .secondary)
    }

    func stopRecording() {
        guard isRecording else { return }
        cleanupCountdownMonitors()
        if let resumed = activeResumeDate {
            accumulatedActiveSeconds += Date().timeIntervalSince(resumed)
            activeResumeDate = nil
        }
        isRecording = false
        isPaused = false
        CameraOverlayController.shared.hide()
        captureSessionToken &+= 1
        startupTask?.cancel()
        startupTask = nil
        durationTimer?.invalidate()
        durationTimer = nil
        clickMonitorBag.remove()
        recordedClickEvents = []
        activeCaptureScreenRect = nil
        regionBorderPanel?.orderOut(nil)
        regionBorderPanel = nil
        controlHUDPanel?.orderOut(nil)
        controlHUDPanel = nil

        if let countdownTask, stream == nil {
            countdownTask.cancel()
            self.countdownTask = nil
            countdownPanel?.orderOut(nil)
            countdownPanel = nil
            keystrokeHUDController?.preferredScreen = nil
            return
        }

        if didEnableKeystrokeForSession {
            keystrokeHUDController?.setEnabled(false, showToast: false)
            didEnableKeystrokeForSession = false
        }
        keystrokeHUDController?.preferredScreen = nil

        let currentStream = stream
        let currentCoordinator = coordinator
        stream = nil
        coordinator = nil

        let finalDuration = max(accumulatedActiveSeconds, elapsedSeconds)
        let currentFormat = activeFormat
        let snapshotCfg = activeConfigSnapshot
        let exportScreen = activeRecordingScreen
        let capturedClicks = recordedClickEvents
        recordedClickEvents = []
        activeCaptureScreenRect = nil
        clickMonitorBag.remove()
        guard let outputURL = activeOutputURL, let currentCoordinator else {
            lastError = OmniL10n.loc("未采集到画面，请重试")
            return
        }

        isExporting = true
        Task {
            do {
                if let currentStream {
                    try? await currentStream.stopCapture()
                }

                let finalFrames: Int
                switch currentFormat {
                case .mp4:
                    finalFrames = try await currentCoordinator.finishMP4()
                case .gif:
                    let timedFrames = await currentCoordinator.collectTimedGIFFrames(fallbackFPS: Double(snapshotCfg.fps))
                    guard !timedFrames.isEmpty else { throw ScreenRecorderError.emptyFrames }
                    finalFrames = timedFrames.count
                    try await Task.detached(priority: .userInitiated) {
                        try ScreenRecorderEngine.encodeGIF(timedFrames: timedFrames, outputURL: outputURL)
                    }.value
                }

                let attrs = try? FileManager.default.attributesOfItem(atPath: outputURL.path)
                let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
                let rec = ScreenRecordingRecord(
                    url: outputURL,
                    format: currentFormat,
                    durationSeconds: finalDuration,
                    frameCount: finalFrames,
                    fileSizeBytes: size,
                    clickEvents: capturedClicks.isEmpty ? nil : capturedClicks
                )
                history.insert(rec, at: 0)
                persistHistory()
                isExporting = false
                lastError = nil

                if snapshotCfg.copyToClipboardOnFinish {
                    let pb = NSPasteboard.general
                    pb.clearContents()
                    pb.writeObjects([outputURL as NSURL])
                }
                ToastHUDController.shared.show(
                    message: OmniL10n.locf("录屏已导出 %@ (%@)", "\(outputURL.lastPathComponent)", "\(SystemMetricsFormatter.formatBytes(UInt64(max(0, size))))"),
                    symbol: "checkmark.circle.fill",
                    accent: .green
                )
                if let onExportReady {
                    onExportReady(rec, exportScreen)
                } else {
                    await showExportResultCard(for: rec, preferredScreen: exportScreen)
                }
            } catch {
                isExporting = false
                lastError = error.localizedDescription
                ToastHUDController.shared.show(message: OmniL10n.locf("导出失败：%@", "\(error.localizedDescription)"), symbol: "exclamationmark.triangle", accent: .red)
            }
        }
    }

    func removeRecord(id: UUID, deleteFile: Bool = false) {
        if deleteFile, let item = history.first(where: { $0.id == id }) {
            try? FileManager.default.trashItem(at: item.url, resultingItemURL: nil)
        }
        history.removeAll { $0.id == id }
        persistHistory()
    }

    func clearHistory() {
        history.removeAll()
        persistHistory()
    }

    /// Exports a trimmed copy of an MP4 history record and adds it to the history list.
    @discardableResult
    func trimRecord(_ record: ScreenRecordingRecord, startSeconds: Double, endSeconds: Double) async -> Bool {
        guard record.format == .mp4, !isExporting else { return false }
        isExporting = true
        defer { isExporting = false }
        do {
            let outputURL = try await ScreenRecorderEngine.trimVideo(
                sourceURL: record.url,
                startSeconds: startSeconds,
                endSeconds: endSeconds
            )
            let attrs = try? FileManager.default.attributesOfItem(atPath: outputURL.path)
            let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
            let ratio = (endSeconds - startSeconds) / max(0.1, record.durationSeconds)
            let estimatedFrames = max(1, Int((Double(record.frameCount) * ratio).rounded()))
            let rebasedClicks: [RecordingClickEvent]? = record.clickEvents.map { list in
                list.compactMap { ev -> RecordingClickEvent? in
                    guard ev.timeSeconds >= startSeconds && ev.timeSeconds <= endSeconds else { return nil }
                    return RecordingClickEvent(
                        timeSeconds: max(0, ev.timeSeconds - startSeconds),
                        normX: ev.normX,
                        normY: ev.normY
                    )
                }
            }
            let trimmed = ScreenRecordingRecord(
                url: outputURL,
                format: .mp4,
                durationSeconds: max(0, endSeconds - startSeconds),
                frameCount: estimatedFrames,
                fileSizeBytes: size,
                clickEvents: rebasedClicks
            )
            history.insert(trimmed, at: 0)
            persistHistory()
            ToastHUDController.shared.show(
                message: OmniL10n.locf("裁剪已导出 %@", "\(outputURL.lastPathComponent)"),
                symbol: "scissors",
                accent: .green
            )
            return true
        } catch {
            ToastHUDController.shared.show(message: OmniL10n.locf("裁剪失败：%@", "\(error.localizedDescription)"), symbol: "exclamationmark.triangle", accent: .red)
            return false
        }
    }

    /// Exports a Screen Studio-style MP4 with smooth click-zoom motion, rounded corners, and gradient backdrop.
    @discardableResult
    func exportStudioRecord(_ record: ScreenRecordingRecord, config: RecordingStudioConfig) async -> Bool {
        guard record.format == .mp4, !isExporting else { return false }
        isExporting = true
        defer { isExporting = false }
        do {
            let outputURL = try await ScreenRecorderEngine.exportStudioVideo(
                sourceURL: record.url,
                clicks: record.clickEvents ?? [],
                config: config
            )
            let attrs = try? FileManager.default.attributesOfItem(atPath: outputURL.path)
            let size = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
            let exported = ScreenRecordingRecord(
                url: outputURL,
                format: .mp4,
                durationSeconds: record.durationSeconds,
                frameCount: record.frameCount,
                fileSizeBytes: size
            )
            history.insert(exported, at: 0)
            persistHistory()
            ToastHUDController.shared.show(
                message: OmniL10n.locf("美化运镜视频已导出 %@", "\(outputURL.lastPathComponent)"),
                symbol: "wand.and.stars",
                accent: .purple
            )
            return true
        } catch {
            ToastHUDController.shared.show(
                message: OmniL10n.locf("运镜导出失败：%@", "\(error.localizedDescription)"),
                symbol: "exclamationmark.triangle",
                accent: .red
            )
            return false
        }
    }

    func shutdown() {
        clickMonitorBag.remove()
        cleanupCountdownMonitors()
        CameraOverlayController.shared.hide()
        keystrokeHUDController?.preferredScreen = nil
        if didEnableKeystrokeForSession {
            keystrokeHUDController?.setEnabled(false, showToast: false)
            didEnableKeystrokeForSession = false
        }
        durationTimer?.invalidate()
        durationTimer = nil
        countdownTask?.cancel()
        countdownTask = nil
        resultDismissTask?.cancel()
        resultDismissTask = nil
        regionOverlayPanel?.orderOut(nil)
        regionOverlayPanel = nil
        regionBorderPanel?.orderOut(nil)
        regionBorderPanel = nil
        controlHUDPanel?.orderOut(nil)
        controlHUDPanel = nil
        countdownPanel?.orderOut(nil)
        countdownPanel = nil
        resultOverlayPanel?.orderOut(nil)
        resultOverlayPanel = nil
        let activeStream = stream
        let activeCoord = coordinator
        stream = nil
        coordinator = nil
        isRecording = false
        activeCoord?.cancel()
        if let activeStream {
            Task { try? await activeStream.stopCapture() }
        }
    }

    // MARK: - SCStream Streaming Capture

    private func beginCapture(on screen: NSScreen, cropLocalRect: CGRect?) {
        countdownTask?.cancel()
        countdownPanel?.orderOut(nil)
        countdownPanel = nil

        if let cropLocalRect {
            showRegionBorder(cropLocalRect: cropLocalRect, on: screen)
        } else {
            regionBorderPanel?.orderOut(nil)
            regionBorderPanel = nil
        }

        let countdown = max(0, config.countdownSeconds)
        if countdown == 0 {
            startCaptureNow(on: screen, cropLocalRect: cropLocalRect)
            return
        }

        isRecording = true
        isPaused = false
        elapsedSeconds = 0
        capturedFrameCount = 0
        lastError = nil

        if config.showCameraOverlay {
            CameraOverlayController.shared.show(on: screen, cropRect: cropLocalRect)
        }

        let panel = RecordingCountdownPanel(screen: screen, initialCount: countdown)
        panel.orderFrontRegardless()
        countdownPanel = panel
        installCountdownEscMonitors()

        countdownTask = Task { @MainActor [weak self] in
            guard let self else { return }
            for remaining in stride(from: countdown, through: 1, by: -1) {
                if Task.isCancelled || !self.isRecording {
                    self.cleanupCountdownMonitors()
                    panel.orderOut(nil)
                    return
                }
                panel.update(count: remaining)
                try? await Task.sleep(for: .seconds(1))
            }
            self.cleanupCountdownMonitors()
            panel.orderOut(nil)
            self.countdownPanel = nil
            guard !Task.isCancelled, self.isRecording else { return }
            self.startCaptureNow(on: screen, cropLocalRect: cropLocalRect)
        }
    }

    private func installCountdownEscMonitors() {
        cleanupCountdownMonitors()
        countdownLocalEscMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 {
                Task { @MainActor [weak self] in self?.cancelRecording() }
                return nil
            }
            return event
        }
        countdownGlobalEscMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 {
                Task { @MainActor [weak self] in self?.cancelRecording() }
            }
        }
    }

    private func cleanupCountdownMonitors() {
        if let m = countdownLocalEscMonitor {
            NSEvent.removeMonitor(m)
            countdownLocalEscMonitor = nil
        }
        if let m = countdownGlobalEscMonitor {
            NSEvent.removeMonitor(m)
            countdownGlobalEscMonitor = nil
        }
    }

    private func startCaptureNow(on screen: NSScreen, cropLocalRect: CGRect?) {
        capturedFrameCount = 0
        elapsedSeconds = 0
        accumulatedActiveSeconds = 0
        activeResumeDate = Date()
        lastError = nil
        activePausedReset()
        activeConfigSnapshot = config
        activeFormat = config.format
        activeRecordingScreen = screen
        recordedClickEvents = []
        if let crop = cropLocalRect {
            activeCaptureScreenRect = CGRect(
                x: screen.frame.minX + crop.minX,
                y: screen.frame.minY + crop.minY,
                width: crop.width,
                height: crop.height
            )
        } else {
            activeCaptureScreenRect = screen.frame
        }
        clickMonitorBag.install(enabled: config.format == .mp4) { [weak self] point in
            Task { @MainActor [weak self] in
                guard let self, self.isRecording, !self.isPaused,
                      let rect = self.activeCaptureScreenRect,
                      rect.width > 1, rect.height > 1,
                      rect.contains(point) else { return }
                let normX = (point.x - rect.minX) / rect.width
                let normY = (point.y - rect.minY) / rect.height
                let t = self.activeResumeDate.map { self.accumulatedActiveSeconds + Date().timeIntervalSince($0) } ?? self.elapsedSeconds
                if self.recordedClickEvents.count < 500 {
                    self.recordedClickEvents.append(RecordingClickEvent(timeSeconds: t, normX: normX, normY: normY))
                }
            }
        }
        let outputURL = makeOutputURL(format: config.format)
        activeOutputURL = outputURL

        isRecording = true
        isPaused = false

        keystrokeHUDController?.preferredScreen = screen
        if config.showKeystrokes, let hud = keystrokeHUDController, !hud.isEnabled {
            hud.setEnabled(true, showToast: false)
            didEnableKeystrokeForSession = true
        }

        if config.showCameraOverlay {
            CameraOverlayController.shared.show(on: screen, cropRect: cropLocalRect)
        }

        showFloatingControlHUD(on: screen)

        durationTimer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isRecording else { return }
                if let resumed = self.activeResumeDate {
                    self.elapsedSeconds = self.accumulatedActiveSeconds + Date().timeIntervalSince(resumed)
                } else {
                    self.elapsedSeconds = self.accumulatedActiveSeconds
                }
            }
        }

        let targetFPS = config.format == .mp4 ? max(4, min(60, config.fps)) : max(4, min(30, config.fps))
        let snapshotCfg = config
        captureSessionToken &+= 1
        let sessionToken = captureSessionToken

        startupTask?.cancel()
        startupTask = Task { [weak self] in
            guard let self else { return }
            defer {
                if self.captureSessionToken == sessionToken {
                    self.startupTask = nil
                }
            }
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                guard !Task.isCancelled, self.captureSessionToken == sessionToken, self.isRecording else { return }
                let screenNumber = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
                guard let display = content.displays.first(where: { $0.displayID == screenNumber }) ?? content.displays.first else {
                    self.lastError = OmniL10n.loc("未找到显示器")
                    self.stopRecording()
                    return
                }

                let ownPID = ProcessInfo.processInfo.processIdentifier
                let cameraWinID = snapshotCfg.showCameraOverlay ? CameraOverlayController.shared.overlayWindowID : nil
                let keystrokeWinID = snapshotCfg.showKeystrokes ? self.keystrokeHUDController?.panelWindowID : nil
                let ownWindows = content.windows.filter {
                    $0.owningApplication?.processID == ownPID
                        && $0.windowID != cameraWinID
                        && $0.windowID != keystrokeWinID
                }
                let filter = SCContentFilter(display: display, excludingWindows: ownWindows)

                let streamCfg = SCStreamConfiguration()
                let scale = screen.backingScaleFactor
                let baseW = cropLocalRect?.width ?? screen.frame.width
                let baseH = cropLocalRect?.height ?? screen.frame.height
                let sourcePixelW = Int((baseW * scale).rounded())
                let sourcePixelH = Int((baseH * scale).rounded())

                let outW: Int
                let outH: Int
                if snapshotCfg.maxWidth > 0 && sourcePixelW > snapshotCfg.maxWidth {
                    let ratio = Double(snapshotCfg.maxWidth) / Double(max(1, sourcePixelW))
                    let w = snapshotCfg.maxWidth
                    let h = max(2, Int((Double(sourcePixelH) * ratio).rounded()))
                    outW = w % 2 == 0 ? w : w - 1
                    outH = h % 2 == 0 ? h : h - 1
                } else {
                    outW = max(2, sourcePixelW % 2 == 0 ? sourcePixelW : sourcePixelW - 1)
                    outH = max(2, sourcePixelH % 2 == 0 ? sourcePixelH : sourcePixelH - 1)
                }

                streamCfg.width = outW
                streamCfg.height = outH
                streamCfg.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(targetFPS))
                streamCfg.queueDepth = 5
                streamCfg.showsCursor = true
                streamCfg.capturesAudio = (snapshotCfg.format == .mp4 && snapshotCfg.recordSystemAudio)
                var shouldCaptureMic = false
                if #available(macOS 15.0, *), snapshotCfg.format == .mp4 && snapshotCfg.recordMicrophone {
                    streamCfg.captureMicrophone = true
                    shouldCaptureMic = true
                }

                if let crop = cropLocalRect {
                    // sourceRect uses point coordinates in display space (top-left origin)
                    let topOriginY = screen.frame.height - crop.maxY
                    streamCfg.sourceRect = CGRect(x: crop.minX, y: topOriginY, width: crop.width, height: crop.height)
                }

                let coord = try RecordingStreamCoordinator(
                    format: snapshotCfg.format,
                    outputURL: outputURL,
                    targetWidth: outW,
                    targetHeight: outH,
                    maxWidth: snapshotCfg.maxWidth,
                    recordAudio: snapshotCfg.format == .mp4 && snapshotCfg.recordSystemAudio,
                    recordMicrophone: shouldCaptureMic
                )
                coord.onFrameTick = { [weak self] count in
                    Task { @MainActor [weak self] in
                        self?.capturedFrameCount = count
                    }
                }
                coord.onFirstVideoFrame = { [weak self] in
                    Task { @MainActor [weak self] in
                        guard let self, self.captureSessionToken == sessionToken, self.isRecording else { return }
                        self.accumulatedActiveSeconds = 0
                        self.activeResumeDate = Date()
                    }
                }
                coord.onAutoFinish = { [weak self] in
                    Task { @MainActor [weak self] in
                        if self?.isRecording == true {
                            self?.stopRecording()
                        }
                    }
                }

                guard !Task.isCancelled, self.captureSessionToken == sessionToken, self.isRecording else {
                    coord.cancel()
                    try? FileManager.default.removeItem(at: outputURL)
                    return
                }
                self.coordinator = coord
                let scStream = SCStream(filter: filter, configuration: streamCfg, delegate: coord)
                try scStream.addStreamOutput(coord, type: .screen, sampleHandlerQueue: coord.sampleQueue)
                if snapshotCfg.format == .mp4 && snapshotCfg.recordSystemAudio {
                    try scStream.addStreamOutput(coord, type: .audio, sampleHandlerQueue: coord.sampleQueue)
                }
                if #available(macOS 15.0, *), shouldCaptureMic {
                    try scStream.addStreamOutput(coord, type: .microphone, sampleHandlerQueue: coord.sampleQueue)
                }
                self.stream = scStream
                try await scStream.startCapture()
                if Task.isCancelled || self.captureSessionToken != sessionToken || !self.isRecording {
                    try? await scStream.stopCapture()
                    if self.captureSessionToken == sessionToken {
                        coord.cancel()
                        self.stream = nil
                        self.coordinator = nil
                        self.clickMonitorBag.remove()
                        self.recordedClickEvents = []
                        self.activeCaptureScreenRect = nil
                        if let partial = self.activeOutputURL {
                            try? FileManager.default.removeItem(at: partial)
                            self.activeOutputURL = nil
                        }
                    }
                }
            } catch {
                guard !Task.isCancelled, self.captureSessionToken == sessionToken else { return }
                self.coordinator?.cancel()
                self.stream = nil
                self.coordinator = nil
                self.clickMonitorBag.remove()
                self.recordedClickEvents = []
                self.activeCaptureScreenRect = nil
                if let partial = self.activeOutputURL {
                    try? FileManager.default.removeItem(at: partial)
                    self.activeOutputURL = nil
                }
                CameraOverlayController.shared.hide()
                self.keystrokeHUDController?.preferredScreen = nil
                if self.didEnableKeystrokeForSession {
                    self.keystrokeHUDController?.setEnabled(false, showToast: false)
                    self.didEnableKeystrokeForSession = false
                }
                self.activeRecordingScreen = nil
                self.lastError = error.localizedDescription
                self.isRecording = false
                self.isPaused = false
                self.durationTimer?.invalidate()
                self.durationTimer = nil
                self.regionBorderPanel?.orderOut(nil)
                self.regionBorderPanel = nil
                self.controlHUDPanel?.orderOut(nil)
                self.controlHUDPanel = nil
                ToastHUDController.shared.show(message: OmniL10n.locf("录屏启动失败：%@", "\(error.localizedDescription)"), symbol: "exclamationmark.triangle", accent: .red)
            }
        }
    }

    private func activePausedReset() {
        isPaused = false
        accumulatedActiveSeconds = 0
    }

    private func showRegionBorder(cropLocalRect: CGRect, on screen: NSScreen) {
        regionBorderPanel?.orderOut(nil)
        let border = RegionBorderOverlayPanel(cropLocalRect: cropLocalRect, screen: screen)
        border.orderFrontRegardless()
        regionBorderPanel = border
    }

    private func showFloatingControlHUD(on screen: NSScreen) {
        controlHUDPanel?.orderOut(nil)
        let hud = RecordingControlHUDPanel(service: self, screen: screen)
        hud.orderFrontRegardless()
        controlHUDPanel = hud
    }

    private func showExportResultCard(for record: ScreenRecordingRecord, preferredScreen: NSScreen? = nil) async {
        resultDismissTask?.cancel()
        resultOverlayPanel?.orderOut(nil)

        let thumbnail = await Self.generateThumbnail(for: record.url, format: record.format)
        let screen = preferredScreen ?? NSScreen.main ?? NSScreen.screens.first
        let vf = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        let width: CGFloat = 310
        let height: CGFloat = 190
        let rect = NSRect(x: vf.maxX - width - 18, y: vf.minY + 18, width: width, height: height)

        let panel = RecordingResultOverlayPanel(
            rect: rect,
            record: record,
            thumbnail: thumbnail,
            onCopy: {
                let pb = NSPasteboard.general
                pb.clearContents()
                pb.writeObjects([record.url as NSURL])
                ToastHUDController.shared.show(message: OmniL10n.locf("已复制 %@", "\(record.url.lastPathComponent)"), symbol: "doc.on.doc", accent: .green)
            },
            onOpen: {
                NSWorkspace.shared.open(record.url)
            },
            onReveal: {
                NSWorkspace.shared.activateFileViewerSelecting([record.url])
            },
            onDismiss: { [weak self] in
                self?.resultOverlayPanel?.orderOut(nil)
                self?.resultOverlayPanel = nil
            }
        )
        panel.orderFrontRegardless()
        resultOverlayPanel = panel

        resultDismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(10))
            guard !Task.isCancelled else { return }
            self?.resultOverlayPanel?.orderOut(nil)
            self?.resultOverlayPanel = nil
        }
    }

    static func generateThumbnail(for url: URL, format: ScreenRecordingFormat) async -> NSImage? {
        if format == .gif {
            return await Task.detached(priority: .utility) { () -> NSImage? in
                guard let data = try? Data(contentsOf: url) else { return nil }
                return NSImage(data: data)
            }.value
        }
        let cgImage: CGImage? = await Task.detached(priority: .utility) { () -> CGImage? in
            let asset = AVURLAsset(url: url)
            let generator = AVAssetImageGenerator(asset: asset)
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: 560, height: 340)
            return try? generator.copyCGImage(at: .zero, actualTime: nil)
        }.value
        guard let cgImage else { return nil }
        return NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
    }

    private func makeOutputURL(format: ScreenRecordingFormat) -> URL {
        let dir = resolvedSaveDirectory
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let df = DateFormatter()
        df.dateFormat = "yyyyMMdd_HHmmss"
        return dir.appendingPathComponent("OmniKit_Recording_\(df.string(from: Date())).\(format.fileExtension)")
    }
}

private final class RegionBorderOverlayPanel: NSPanel {
    init(cropLocalRect: CGRect, screen: NSScreen) {
        let outset: CGFloat = 3
        let panelRect = NSRect(
            x: screen.frame.minX + cropLocalRect.minX - outset,
            y: screen.frame.minY + cropLocalRect.minY - outset,
            width: cropLocalRect.width + outset * 2,
            height: cropLocalRect.height + outset * 2
        )
        super.init(contentRect: panelRect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .statusBar
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        isReleasedWhenClosed = false

        let view = NSView(frame: NSRect(origin: .zero, size: panelRect.size))
        view.wantsLayer = true
        let shape = CAShapeLayer()
        shape.frame = view.bounds
        shape.fillColor = NSColor.clear.cgColor
        shape.strokeColor = NSColor.systemRed.withAlphaComponent(0.92).cgColor
        shape.lineWidth = 2.0
        shape.lineDashPattern = [7, 5]
        shape.path = CGPath(roundedRect: view.bounds.insetBy(dx: 1.5, dy: 1.5), cornerWidth: 4, cornerHeight: 4, transform: nil)
        view.layer?.addSublayer(shape)
        contentView = view
    }
}

// MARK: - Floating Top Recording Control Pill

private final class RecordingControlHUDPanel: NSPanel {
    init(service: ScreenRecorderService, screen: NSScreen) {
        let width: CGFloat = 358
        let height: CGFloat = 42
        let vf = screen.visibleFrame
        let rect = NSRect(x: vf.midX - width / 2, y: vf.maxY - height - 10, width: width, height: height)
        super.init(
            contentRect: rect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        level = .statusBar
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isMovableByWindowBackground = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        isReleasedWhenClosed = false
        contentViewController = NSHostingController(rootView: RecordingControlHUDView(service: service))
    }
}

private struct RecordingControlHUDView: View {
    let service: ScreenRecorderService

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(service.isPaused ? Color.orange : Color.red)
                .frame(width: 9, height: 9)

            Text(SystemMetricsFormatter.formatCountdown(service.elapsedSeconds))
                .font(.system(size: 13, weight: .bold, design: .monospaced))
                .foregroundStyle(.white)
                .monospacedDigit()

            Text(OmniL10n.locf("%@ 帧", "\(service.capturedFrameCount)"))
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.white.opacity(0.72))

            Spacer(minLength: 4)

            Button {
                service.togglePause()
            } label: {
                Image(systemName: service.isPaused ? "play.fill" : "pause.fill")
                    .font(.system(size: 10.5))
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(Color.white.opacity(0.16)))
                    .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
            .help(service.isPaused ? OmniL10n.loc("继续录制") : OmniL10n.loc("暂停录制"))

            Button {
                service.cancelRecording()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10.5, weight: .bold))
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(Color.white.opacity(0.16)))
                    .foregroundStyle(.white.opacity(0.85))
            }
            .buttonStyle(.plain)
            .help(OmniL10n.loc("放弃本次录制"))

            Button {
                service.stopRecording()
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "stop.fill")
                        .font(.system(size: 10))
                    Text(OmniL10n.loc("停止导出"))
                        .font(.system(size: 11.5, weight: .semibold))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Capsule().fill(Color.red))
                .foregroundStyle(.white)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 7)
        .background(Capsule().fill(Color.black.opacity(0.86)))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.75))
    }
}

// MARK: - Drag Region Selection Panel

private final class RegionSelectPanel: NSPanel {
    init(screen: NSScreen, completion: @escaping (CGRect?) -> Void) {
        super.init(
            contentRect: screen.frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        level = .screenSaver
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isReleasedWhenClosed = false

        let selector = RegionSelectCanvasView(frame: NSRect(origin: .zero, size: screen.frame.size))
        selector.onComplete = { [weak self] rect in
            self?.orderOut(nil)
            completion(rect)
        }
        contentView = selector
        makeFirstResponder(selector)
    }

    override var canBecomeKey: Bool { true }
}

private final class RegionSelectCanvasView: NSView {
    var onComplete: ((CGRect?) -> Void)?
    private var startPt: NSPoint?
    private var currentPt: NSPoint?

    override var acceptsFirstResponder: Bool { true }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .crosshair)
    }

    override func mouseDown(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        startPt = pt
        currentPt = pt
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        currentPt = convert(event.locationInWindow, from: nil)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        currentPt = convert(event.locationInWindow, from: nil)
        if let s = startPt, let e = currentPt {
            let rect = NSRect(x: min(s.x, e.x), y: min(s.y, e.y), width: abs(e.x - s.x), height: abs(e.y - s.y))
            onComplete?(rect)
        } else {
            onComplete?(nil)
        }
    }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 {
            onComplete?(nil)
        }
    }

    override func rightMouseDown(with event: NSEvent) {
        onComplete?(nil)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.setFillColor(NSColor.black.withAlphaComponent(0.28).cgColor)
        ctx.fill(bounds)

        if let s = startPt, let e = currentPt {
            let rect = NSRect(x: min(s.x, e.x), y: min(s.y, e.y), width: abs(e.x - s.x), height: abs(e.y - s.y))
            ctx.clear(rect)
            ctx.setStrokeColor(NSColor.systemRed.cgColor)
            ctx.setLineWidth(2)
            ctx.stroke(rect)
        }

        let tip = OmniL10n.loc("拖拽框选录屏区域（Esc / 右键取消）") as NSString
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13, weight: .semibold),
            .foregroundColor: NSColor.white
        ]
        let sz = tip.size(withAttributes: attrs)
        tip.draw(at: NSPoint(x: bounds.midX - sz.width / 2, y: 42), withAttributes: attrs)
    }
}

private final class RecordingCountdownPanel: NSPanel {
    private let hosting: NSHostingController<RecordingCountdownView>

    init(screen: NSScreen, initialCount: Int) {
        let size: CGFloat = 110
        let vf = screen.visibleFrame
        let rect = NSRect(x: vf.midX - size / 2, y: vf.midY - size / 2, width: size, height: size)
        self.hosting = NSHostingController(rootView: RecordingCountdownView(count: initialCount))
        super.init(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .screenSaver
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        ignoresMouseEvents = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isReleasedWhenClosed = false
        contentViewController = hosting
    }

    func update(count: Int) {
        hosting.rootView = RecordingCountdownView(count: count)
    }
}

private struct RecordingCountdownView: View {
    let count: Int

    var body: some View {
        ZStack {
            Circle()
                .fill(Color.black.opacity(0.82))
                .overlay(Circle().strokeBorder(Color.white.opacity(0.22), lineWidth: 1.5))
            Text("\(count)")
                .font(.system(size: 46, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .monospacedDigit()
        }
        .frame(width: 110, height: 110)
    }
}

private final class RecordingResultOverlayPanel: NSPanel {
    init(
        rect: NSRect,
        record: ScreenRecordingRecord,
        thumbnail: NSImage?,
        onCopy: @escaping () -> Void,
        onOpen: @escaping () -> Void,
        onReveal: @escaping () -> Void,
        onDismiss: @escaping () -> Void
    ) {
        super.init(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .floating
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isMovableByWindowBackground = true
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isReleasedWhenClosed = false
        contentViewController = NSHostingController(
            rootView: RecordingResultOverlayView(
                record: record,
                thumbnail: thumbnail,
                onCopy: onCopy,
                onOpen: onOpen,
                onReveal: onReveal,
                onDismiss: onDismiss
            )
        )
    }
}

private struct RecordingResultOverlayView: View {
    @Environment(\.colorScheme) private var colorScheme
    let record: ScreenRecordingRecord
    let thumbnail: NSImage?
    let onCopy: () -> Void
    let onOpen: () -> Void
    let onReveal: () -> Void
    let onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ZStack(alignment: .topTrailing) {
                Group {
                    if let thumbnail {
                        Image(nsImage: thumbnail)
                            .resizable()
                            .scaledToFill()
                    } else {
                        ZStack {
                            Color.black.opacity(0.25)
                            Image(systemName: "film")
                                .font(.system(size: 24))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .frame(width: 290, height: 108)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .onTapGesture(perform: onOpen)

                Button(action: onDismiss) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(.white.opacity(0.9))
                        .shadow(radius: 2)
                }
                .buttonStyle(.plain)
                .padding(6)
            }

            HStack(spacing: 6) {
                OmniBadge(text: record.format.rawValue.uppercased(), color: record.format == .mp4 ? .blue : .pink)
                Text(SystemMetricsFormatter.formatBytes(UInt64(max(0, record.fileSizeBytes))))
                    .font(OmniFont.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                OmniActionButton(title: OmniL10n.loc("复制"), role: .secondary, height: 22, action: onCopy)
                OmniActionButton(title: OmniL10n.loc("预览"), role: .secondary, height: 22, action: onOpen)
                OmniActionButton(title: OmniL10n.loc("访达"), role: .primary, height: 22, action: onReveal)
            }
        }
        .padding(10)
        .frame(width: 310, height: 190)
        .background(VisualEffectView(material: .hudWindow, blendingMode: .behindWindow))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(OmniPalette.borderColor(colorScheme), lineWidth: 0.9)
        )
    }
}

private final class ClickMonitorBag: @unchecked Sendable {
    private let lock = NSLock()
    private var monitor: Any?

    func install(enabled: Bool, onClick: @escaping @Sendable (NSPoint) -> Void) {
        remove()
        guard enabled else { return }
        let mon = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { _ in
            onClick(NSEvent.mouseLocation)
        }
        lock.lock()
        monitor = mon
        lock.unlock()
    }

    func remove() {
        lock.lock()
        let m = monitor
        monitor = nil
        lock.unlock()
        if let m {
            NSEvent.removeMonitor(m)
        }
    }

    deinit {
        remove()
    }
}
