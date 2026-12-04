import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum ImageOutputFormat: String, CaseIterable, Identifiable, Sendable {
    case jpeg
    case png
    case heic
    case tiff

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .jpeg: return "JPEG"
        case .png: return "PNG"
        case .heic: return "HEIC"
        case .tiff: return "TIFF"
        }
    }

    public var fileExtension: String {
        switch self {
        case .jpeg: return "jpg"
        case .png: return "png"
        case .heic: return "heic"
        case .tiff: return "tiff"
        }
    }

    public var utTypeIdentifier: CFString {
        switch self {
        case .jpeg: return UTType.jpeg.identifier as CFString
        case .png: return UTType.png.identifier as CFString
        case .heic: return UTType.heic.identifier as CFString
        case .tiff: return UTType.tiff.identifier as CFString
        }
    }
}

public struct ImageOptimizationResult: Identifiable, Sendable {
    public let id = UUID()
    public let inputURL: URL
    public let outputURL: URL
    public let originalSize: Int64
    public let optimizedSize: Int64
    public let width: Int
    public let height: Int

    public var savedPercent: Double {
        guard originalSize > 0 else { return 0 }
        return Double(originalSize - optimizedSize) / Double(originalSize) * 100.0
    }
}

public enum ImageOptimizerEngine {
    public enum OptimizationError: LocalizedError {
        case cannotLoadImage
        case cannotCreateDestination
        case cannotFinalizeImage

        public var errorDescription: String? {
            switch self {
            case .cannotLoadImage: return OmniL10n.loc("无法读取该图片文件")
            case .cannotCreateDestination: return OmniL10n.loc("无法创建输出文件")
            case .cannotFinalizeImage: return OmniL10n.loc("图片编码写入失败")
            }
        }
    }

    public static func optimize(
        inputURL: URL,
        outputDirectory: URL? = nil,
        format: ImageOutputFormat = .jpeg,
        quality: Double = 0.82,
        maxDimension: Int? = nil
    ) throws -> ImageOptimizationResult {
        let originalSize = (try? FileManager.default.attributesOfItem(atPath: inputURL.path)[.size] as? Int64) ?? 0

        let sourceOptions: [CFString: Any] = [kCGImageSourceShouldCache: false]
        guard let source = CGImageSourceCreateWithURL(inputURL as CFURL, sourceOptions as CFDictionary) else {
            throw OptimizationError.cannotLoadImage
        }

        let sourceProps = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let orientationValue = sourceProps?[kCGImagePropertyOrientation]

        let image: CGImage?
        let resizedWithTransform: Bool
        if let maxDim = maxDimension, maxDim > 0 {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceThumbnailMaxPixelSize: maxDim,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCache: false
            ]
            image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
            resizedWithTransform = true
        } else {
            image = CGImageSourceCreateImageAtIndex(source, 0, sourceOptions as CFDictionary)
            resizedWithTransform = false
        }

        guard let finalImage = image else {
            throw OptimizationError.cannotLoadImage
        }

        let targetDir = outputDirectory ?? inputURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: targetDir, withIntermediateDirectories: true)

        let baseName = inputURL.deletingPathExtension().lastPathComponent
        var outputURL = targetDir.appendingPathComponent("\(baseName)_optimized.\(format.fileExtension)")
        var suffixIdx = 2
        while outputURL == inputURL || FileManager.default.fileExists(atPath: outputURL.path) {
            outputURL = targetDir.appendingPathComponent("\(baseName)_optimized_\(suffixIdx).\(format.fileExtension)")
            suffixIdx += 1
        }

        guard let destination = CGImageDestinationCreateWithURL(outputURL as CFURL, format.utTypeIdentifier, 1, nil) else {
            throw OptimizationError.cannotCreateDestination
        }

        let clampedQuality = max(0.05, min(1.0, quality))
        var props: [CFString: Any] = [
            kCGImageDestinationLossyCompressionQuality: clampedQuality
        ]
        if !resizedWithTransform, let orientationValue {
            props[kCGImagePropertyOrientation] = orientationValue
        }
        CGImageDestinationAddImage(destination, finalImage, props as CFDictionary)

        guard CGImageDestinationFinalize(destination) else {
            try? FileManager.default.removeItem(at: outputURL)
            throw OptimizationError.cannotFinalizeImage
        }

        let optimizedSize = (try? FileManager.default.attributesOfItem(atPath: outputURL.path)[.size] as? Int64) ?? 0

        return ImageOptimizationResult(
            inputURL: inputURL,
            outputURL: outputURL,
            originalSize: originalSize,
            optimizedSize: optimizedSize,
            width: finalImage.width,
            height: finalImage.height
        )
    }
}
