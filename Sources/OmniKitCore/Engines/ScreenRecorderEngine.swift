@preconcurrency import AVFoundation
import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum ScreenRecordingFormat: String, CaseIterable, Identifiable, Codable, Sendable {
    case gif
    case mp4

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .gif: return OmniL10n.loc("GIF 动图")
        case .mp4: return OmniL10n.loc("MP4 视频")
        }
    }

    public var fileExtension: String { rawValue }
}

public struct ScreenRecordingConfig: Codable, Sendable, Equatable {
    public var format: ScreenRecordingFormat
    public var fps: Int
    public var maxWidth: Int
    public var showKeystrokes: Bool
    public var recordSystemAudio: Bool
    public var recordMicrophone: Bool
    public var countdownSeconds: Int
    public var copyToClipboardOnFinish: Bool
    /// Shows a floating camera PiP preview bubble while recording and includes it in captured frames.
    public var showCameraOverlay: Bool

    public init(
        format: ScreenRecordingFormat = .gif,
        fps: Int = 10,
        maxWidth: Int = 960,
        showKeystrokes: Bool = true,
        recordSystemAudio: Bool = true,
        recordMicrophone: Bool = false,
        countdownSeconds: Int = 0,
        copyToClipboardOnFinish: Bool = true,
        showCameraOverlay: Bool = false
    ) {
        self.format = format
        self.fps = fps
        self.maxWidth = maxWidth
        self.showKeystrokes = showKeystrokes
        self.recordSystemAudio = recordSystemAudio
        self.recordMicrophone = recordMicrophone
        self.countdownSeconds = countdownSeconds
        self.copyToClipboardOnFinish = copyToClipboardOnFinish
        self.showCameraOverlay = showCameraOverlay
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.format = try c.decodeIfPresent(ScreenRecordingFormat.self, forKey: .format) ?? .gif
        self.fps = try c.decodeIfPresent(Int.self, forKey: .fps) ?? 10
        self.maxWidth = try c.decodeIfPresent(Int.self, forKey: .maxWidth) ?? 960
        self.showKeystrokes = try c.decodeIfPresent(Bool.self, forKey: .showKeystrokes) ?? true
        self.recordSystemAudio = try c.decodeIfPresent(Bool.self, forKey: .recordSystemAudio) ?? true
        self.recordMicrophone = try c.decodeIfPresent(Bool.self, forKey: .recordMicrophone) ?? false
        self.countdownSeconds = try c.decodeIfPresent(Int.self, forKey: .countdownSeconds) ?? 0
        self.copyToClipboardOnFinish = try c.decodeIfPresent(Bool.self, forKey: .copyToClipboardOnFinish) ?? true
        self.showCameraOverlay = try c.decodeIfPresent(Bool.self, forKey: .showCameraOverlay) ?? false
    }
}

public enum ScreenRecorderError: LocalizedError, Equatable {
    case emptyFrames
    case destinationCreateFailed
    case finalizeFailed
    case writerFailed(String)

    public var errorDescription: String? {
        switch self {
        case .emptyFrames: return OmniL10n.loc("未捕获到有效画面帧")
        case .destinationCreateFailed: return OmniL10n.loc("无法创建导出文件")
        case .finalizeFailed: return OmniL10n.loc("生成 GIF / 视频文件失败")
        case .writerFailed(let detail): return OmniL10n.locf("视频编码失败：%@", "\(detail)")
        }
    }
}

/// Pure CoreGraphics / ImageIO / AVFoundation GIF & MP4 screen recording encoder.
public enum ScreenRecorderEngine {
    public static func resizeCGImage(_ image: CGImage, maxWidth: Int) -> CGImage {
        let srcW = image.width
        let srcH = image.height
        guard srcW > 0, srcH > 0 else { return image }

        let targetW: Int
        let targetH: Int
        if maxWidth > 0 && srcW > maxWidth {
            let ratio = Double(maxWidth) / Double(srcW)
            let w = max(2, maxWidth)
            let h = max(2, Int((Double(srcH) * ratio).rounded()))
            // Force even dimensions for H.264 compatibility
            targetW = w % 2 == 0 ? w : w - 1
            targetH = h % 2 == 0 ? h : h - 1
        } else {
            targetW = srcW % 2 == 0 ? srcW : max(2, srcW - 1)
            targetH = srcH % 2 == 0 ? srcH : max(2, srcH - 1)
        }

        if targetW == srcW && targetH == srcH {
            return image
        }

        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                data: nil,
                width: targetW,
                height: targetH,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
              ) else {
            return image
        }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: targetW, height: targetH))
        return ctx.makeImage() ?? image
    }

    /// Exports a trimmed copy of an existing MP4 recording. Returns the new file URL.
    public static func trimVideo(sourceURL: URL, startSeconds: Double, endSeconds: Double) async throws -> URL {
        let asset = AVURLAsset(url: sourceURL)
        let duration = try await asset.load(.duration)
        let durationSeconds = CMTimeGetSeconds(duration)
        guard durationSeconds.isFinite, durationSeconds > 0 else { throw ScreenRecorderError.finalizeFailed }
        let start = max(0, min(startSeconds, durationSeconds - 0.1))
        let end = max(start + 0.1, min(endSeconds, durationSeconds))
        // HighestQuality re-encodes, so the cut points match the requested range
        // frame-accurately (Passthrough would snap them to the nearest keyframes).
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetHighestQuality) else {
            throw ScreenRecorderError.finalizeFailed
        }
        let base = sourceURL.deletingPathExtension().lastPathComponent
        let sTag = String(format: "%.1f", start).replacingOccurrences(of: ".", with: "_")
        let eTag = String(format: "%.1f", end).replacingOccurrences(of: ".", with: "_")
        let shortID = String(UUID().uuidString.prefix(4))
        let outputURL = sourceURL.deletingLastPathComponent()
            .appendingPathComponent("\(base)-trim-\(sTag)-\(eTag)-\(shortID).mp4")
        session.outputURL = outputURL
        session.outputFileType = .mp4
        session.timeRange = CMTimeRange(
            start: CMTime(seconds: start, preferredTimescale: 600),
            end: CMTime(seconds: end, preferredTimescale: 600)
        )
        await session.export()
        guard session.status == .completed else {
            throw ScreenRecorderError.writerFailed(session.error?.localizedDescription ?? "trim export failed")
        }
        return outputURL
    }

    public static func encodeGIF(frames: [CGImage], fps: Double, outputURL: URL) throws {
        let safeFPS = max(1.0, min(30.0, fps))
        let delay = 1.0 / safeFPS
        try encodeGIF(timedFrames: frames.map { ($0, delay) }, outputURL: outputURL)
    }

    public static func encodeGIF(timedFrames: [(image: CGImage, delay: Double)], outputURL: URL) throws {
        guard !timedFrames.isEmpty else { throw ScreenRecorderError.emptyFrames }

        let fileProperties: [String: Any] = [
            kCGImagePropertyGIFDictionary as String: [
                kCGImagePropertyGIFLoopCount as String: 0
            ]
        ]

        guard let destination = CGImageDestinationCreateWithURL(
            outputURL as CFURL,
            UTType.gif.identifier as CFString,
            timedFrames.count,
            nil
        ) else {
            throw ScreenRecorderError.destinationCreateFailed
        }

        CGImageDestinationSetProperties(destination, fileProperties as CFDictionary)
        for item in timedFrames {
            let clamped = max(0.04, min(3.0, item.delay))
            let frameProperties: [String: Any] = [
                kCGImagePropertyGIFDictionary as String: [
                    kCGImagePropertyGIFUnclampedDelayTime as String: clamped,
                    kCGImagePropertyGIFDelayTime as String: clamped
                ]
            ]
            CGImageDestinationAddImage(destination, item.image, frameProperties as CFDictionary)
        }

        guard CGImageDestinationFinalize(destination) else {
            throw ScreenRecorderError.finalizeFailed
        }
    }

    public static func encodeMP4(frames: [CGImage], fps: Int, outputURL: URL) async throws {
        guard let first = frames.first else { throw ScreenRecorderError.emptyFrames }
        try? FileManager.default.removeItem(at: outputURL)

        let width = max(2, first.width % 2 == 0 ? first.width : first.width - 1)
        let height = max(2, first.height % 2 == 0 ? first.height : first.height - 1)
        let safeFPS = Int32(max(1, min(60, fps)))

        let writer = try AVAssetWriter(outputURL: outputURL, fileType: .mp4)
        let videoSettings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height
        ]
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        input.expectsMediaDataInRealTime = false

        let pixelAttrs: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height
        ]
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: pixelAttrs)
        guard writer.canAdd(input) else {
            throw ScreenRecorderError.writerFailed(OmniL10n.loc("无法添加视频轨"))
        }
        writer.add(input)

        guard writer.startWriting() else {
            throw ScreenRecorderError.writerFailed(writer.error?.localizedDescription ?? OmniL10n.loc("startWriting 失败"))
        }
        writer.startSession(atSourceTime: .zero)

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        for (idx, frame) in frames.enumerated() {
            while !input.isReadyForMoreMediaData {
                guard writer.status == .writing else {
                    throw ScreenRecorderError.writerFailed(writer.error?.localizedDescription ?? OmniL10n.loc("编码写入失败"))
                }
                try await Task.sleep(for: .milliseconds(5))
            }
            guard writer.status == .writing else {
                throw ScreenRecorderError.writerFailed(writer.error?.localizedDescription ?? OmniL10n.loc("编码写入失败"))
            }
            var pixelBuffer: CVPixelBuffer?
            let status = CVPixelBufferCreate(
                kCFAllocatorDefault,
                width,
                height,
                kCVPixelFormatType_32BGRA,
                pixelAttrs as CFDictionary,
                &pixelBuffer
            )
            guard status == kCVReturnSuccess, let pb = pixelBuffer else {
                throw ScreenRecorderError.writerFailed(OmniL10n.loc("无法分配 CVPixelBuffer"))
            }

            CVPixelBufferLockBaseAddress(pb, [])
            if let baseAddr = CVPixelBufferGetBaseAddress(pb),
               let ctx = CGContext(
                data: baseAddr,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: CVPixelBufferGetBytesPerRow(pb),
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
               ) {
                ctx.draw(frame, in: CGRect(x: 0, y: 0, width: width, height: height))
            }
            CVPixelBufferUnlockBaseAddress(pb, [])

            let pts = CMTime(value: CMTimeValue(idx), timescale: safeFPS)
            if !adaptor.append(pb, withPresentationTime: pts) {
                throw ScreenRecorderError.writerFailed(writer.error?.localizedDescription ?? OmniL10n.loc("编码写入失败"))
            }
        }

        input.markAsFinished()
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            writer.finishWriting {
                continuation.resume()
            }
        }
        if writer.status == .failed {
            throw ScreenRecorderError.writerFailed(writer.error?.localizedDescription ?? OmniL10n.loc("编码写入失败"))
        }
    }

    /// Exports a Screen Studio-style MP4 with optional smooth click-zoom motion, rounded corners, and gradient backdrop.
    public static func exportStudioVideo(
        sourceURL: URL,
        clicks: [RecordingClickEvent],
        config: RecordingStudioConfig
    ) async throws -> URL {
        let asset = AVURLAsset(url: sourceURL)
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        guard let videoTrack = videoTracks.first else {
            throw ScreenRecorderError.emptyFrames
        }
        let naturalSize = try await videoTrack.load(.naturalSize)
        let preferredTransform = try await videoTrack.load(.preferredTransform)
        let transformedRect = CGRect(origin: .zero, size: naturalSize).applying(preferredTransform)
        let evenW = max(2, Int(abs(transformedRect.width)) & ~1)
        let evenH = max(2, Int(abs(transformedRect.height)) & ~1)

        let baseName = sourceURL.deletingPathExtension().lastPathComponent
        let dir = sourceURL.deletingLastPathComponent()
        var outURL = dir.appendingPathComponent("\(baseName)_studio.mp4")
        var counter = 2
        while FileManager.default.fileExists(atPath: outURL.path) {
            outURL = dir.appendingPathComponent("\(baseName)_studio_\(counter).mp4")
            counter += 1
        }

        let capturedClicks = clicks.sorted { $0.timeSeconds < $1.timeSeconds }
        let capturedConfig = config

        let composition = AVMutableVideoComposition(asset: asset) { request in
            let source = request.sourceImage
            let extent = source.extent
            guard extent.width > 1, extent.height > 1, extent.width.isFinite, extent.height.isFinite else {
                request.finish(with: source, context: nil)
                return
            }
            let timeSec = CMTimeGetSeconds(request.compositionTime)
            let state = RecordingCameraMotionEngine.viewport(
                at: timeSec.isFinite ? timeSec : 0,
                clicks: capturedClicks,
                config: capturedConfig
            )

            // 1. Crop & scale zoomed region back to full frame extent
            let cropRect = RecordingCameraMotionEngine.cropRect(for: extent.size, state: state)
                .offsetBy(dx: extent.minX, dy: extent.minY)
            let cropped = source.cropped(to: cropRect)
            let scaleX = extent.width / max(1, cropRect.width)
            let scaleY = extent.height / max(1, cropRect.height)
            let zoomed = cropped
                .transformed(by: CGAffineTransform(translationX: -cropRect.minX, y: -cropRect.minY))
                .transformed(by: CGAffineTransform(scaleX: scaleX, y: scaleY))
                .transformed(by: CGAffineTransform(translationX: extent.minX, y: extent.minY))
                .cropped(to: extent)

            guard capturedConfig.backdrop != .none else {
                request.finish(with: zoomed, context: nil)
                return
            }

            // 2. Render studio gradient backdrop
            let bgImage: CIImage
            if let grad = CIFilter(name: "CILinearGradient") {
                let sRGB = capturedConfig.backdrop.startRGB
                let eRGB = capturedConfig.backdrop.endRGB
                grad.setValue(CIVector(x: extent.minX, y: extent.maxY), forKey: "inputPoint0")
                grad.setValue(CIColor(red: sRGB.r, green: sRGB.g, blue: sRGB.b), forKey: "inputColor0")
                grad.setValue(CIVector(x: extent.maxX, y: extent.minY), forKey: "inputPoint1")
                grad.setValue(CIColor(red: eRGB.r, green: eRGB.g, blue: eRGB.b), forKey: "inputColor1")
                bgImage = (grad.outputImage ?? CIImage(color: .black)).cropped(to: extent)
            } else {
                bgImage = CIImage(color: .black).cropped(to: extent)
            }

            // 3. Inset video with padding & rounded corners
            let padX = extent.width * capturedConfig.paddingRatio
            let padY = extent.height * capturedConfig.paddingRatio
            let targetW = max(16, extent.width - padX * 2)
            let targetH = max(16, extent.height - padY * 2)
            let fitScale = min(targetW / max(1, extent.width), targetH / max(1, extent.height))
            let drawW = extent.width * fitScale
            let drawH = extent.height * fitScale
            let drawX = extent.minX + (extent.width - drawW) / 2
            let drawY = extent.minY + (extent.height - drawH) / 2
            let targetRect = CGRect(x: drawX, y: drawY, width: drawW, height: drawH)

            let scaledForeground = zoomed
                .transformed(by: CGAffineTransform(translationX: -extent.minX, y: -extent.minY))
                .transformed(by: CGAffineTransform(scaleX: fitScale, y: fitScale))
                .transformed(by: CGAffineTransform(translationX: drawX, y: drawY))
                .cropped(to: targetRect)

            let maskedFG: CIImage
            if capturedConfig.cornerRadius > 0.5,
               let roundGen = CIFilter(name: "CIRoundedRectangleGenerator"),
               let blend = CIFilter(name: "CIBlendWithMask") {
                let clampedRadius = min(capturedConfig.cornerRadius * fitScale, min(targetRect.width, targetRect.height) / 2)
                roundGen.setValue(CIVector(cgRect: targetRect), forKey: "inputExtent")
                roundGen.setValue(clampedRadius, forKey: "inputRadius")
                roundGen.setValue(CIColor.white, forKey: "inputColor")
                let mask = (roundGen.outputImage ?? CIImage(color: .white)).cropped(to: targetRect)
                blend.setValue(scaledForeground, forKey: kCIInputImageKey)
                blend.setValue(CIImage(color: .clear).cropped(to: targetRect), forKey: kCIInputBackgroundImageKey)
                blend.setValue(mask, forKey: kCIInputMaskImageKey)
                maskedFG = blend.outputImage ?? scaledForeground
            } else {
                maskedFG = scaledForeground
            }

            let composited = maskedFG.composited(over: bgImage).cropped(to: extent)
            request.finish(with: composited, context: nil)
        }
        composition.renderSize = CGSize(width: evenW, height: evenH)

        guard let export = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetHighestQuality) else {
            throw ScreenRecorderError.destinationCreateFailed
        }
        export.outputURL = outURL
        export.outputFileType = .mp4
        export.videoComposition = composition
        export.shouldOptimizeForNetworkUse = true

        try await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                export.exportAsynchronously {
                    continuation.resume()
                }
            }
            if Task.isCancelled || export.status == .cancelled {
                try? FileManager.default.removeItem(at: outURL)
                throw CancellationError()
            }
            if export.status != .completed {
                try? FileManager.default.removeItem(at: outURL)
                throw ScreenRecorderError.writerFailed(export.error?.localizedDescription ?? OmniL10n.loc("导出美化视频失败"))
            }
        } onCancel: {
            export.cancelExport()
            try? FileManager.default.removeItem(at: outURL)
        }
        return outURL
    }
}
