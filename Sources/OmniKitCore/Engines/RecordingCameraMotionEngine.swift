import CoreGraphics
import Foundation

public struct RecordingClickEvent: Codable, Sendable, Equatable {
    public let timeSeconds: Double
    /// Normalized coordinates in [0, 1] with origin at bottom-left (CoreImage / AppKit space).
    public let normX: Double
    public let normY: Double

    public init(timeSeconds: Double, normX: Double, normY: Double) {
        self.timeSeconds = max(0, timeSeconds)
        self.normX = min(1.0, max(0.0, normX))
        self.normY = min(1.0, max(0.0, normY))
    }
}

public enum RecordingStudioBackdrop: String, CaseIterable, Identifiable, Codable, Sendable {
    case none
    case midnight
    case ocean
    case sunset
    case emerald

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .none: return OmniL10n.loc("无背景")
        case .midnight: return OmniL10n.loc("午夜紫")
        case .ocean: return OmniL10n.loc("深海蓝")
        case .sunset: return OmniL10n.loc("日落橙")
        case .emerald: return OmniL10n.loc("翡翠绿")
        }
    }

    public var startRGB: (r: Double, g: Double, b: Double) {
        switch self {
        case .none: return (0, 0, 0)
        case .midnight: return (0.11, 0.08, 0.24)
        case .ocean: return (0.04, 0.16, 0.34)
        case .sunset: return (0.48, 0.15, 0.28)
        case .emerald: return (0.05, 0.22, 0.20)
        }
    }

    public var endRGB: (r: Double, g: Double, b: Double) {
        switch self {
        case .none: return (0, 0, 0)
        case .midnight: return (0.31, 0.16, 0.56)
        case .ocean: return (0.10, 0.44, 0.68)
        case .sunset: return (0.94, 0.50, 0.24)
        case .emerald: return (0.14, 0.58, 0.48)
        }
    }
}

public struct RecordingStudioConfig: Codable, Sendable, Equatable {
    public var zoomScale: Double
    public var backdrop: RecordingStudioBackdrop
    public var paddingRatio: Double
    public var cornerRadius: Double
    public var zoomHoldSeconds: Double
    public var zoomTransitionSeconds: Double

    public init(
        zoomScale: Double = 1.5,
        backdrop: RecordingStudioBackdrop = .midnight,
        paddingRatio: Double = 0.06,
        cornerRadius: Double = 18,
        zoomHoldSeconds: Double = 1.2,
        zoomTransitionSeconds: Double = 0.35
    ) {
        self.zoomScale = max(1.0, min(3.0, zoomScale))
        self.backdrop = backdrop
        self.paddingRatio = max(0.0, min(0.18, paddingRatio))
        self.cornerRadius = max(0.0, min(48.0, cornerRadius))
        self.zoomHoldSeconds = max(0.2, zoomHoldSeconds)
        self.zoomTransitionSeconds = max(0.05, zoomTransitionSeconds)
    }
}

public struct CameraViewportState: Sendable, Equatable {
    public let scale: Double
    public let centerX: Double
    public let centerY: Double

    public init(scale: Double, centerX: Double, centerY: Double) {
        self.scale = scale
        self.centerX = centerX
        self.centerY = centerY
    }
}

/// Computes smooth cubic ease-in-out click-zoom viewport motion for Screen Studio-style exports.
public enum RecordingCameraMotionEngine {
    public static func viewport(
        at timeSeconds: Double,
        clicks: [RecordingClickEvent],
        config: RecordingStudioConfig
    ) -> CameraViewportState {
        let targetScale = max(1.0, config.zoomScale)
        guard targetScale > 1.01, !clicks.isEmpty else {
            return CameraViewportState(scale: 1.0, centerX: 0.5, centerY: 0.5)
        }

        let trans = max(0.05, config.zoomTransitionSeconds)
        let hold = max(0.2, config.zoomHoldSeconds)
        let isSorted: Bool = {
            var prev = -Double.infinity
            for c in clicks {
                if c.timeSeconds < prev { return false }
                prev = c.timeSeconds
            }
            return true
        }()
        let sorted = isSorted ? clicks : clicks.sorted { $0.timeSeconds < $1.timeSeconds }

        var maxWeight = 0.0
        var weightedX = 0.0
        var weightedY = 0.0
        var weightSum = 0.0

        for click in sorted {
            let startIn = click.timeSeconds - trans * 0.4
            let peakStart = click.timeSeconds + trans * 0.6
            let peakEnd = peakStart + hold
            let endOut = peakEnd + trans
            guard timeSeconds >= startIn && timeSeconds <= endOut else { continue }

            let w: Double
            if timeSeconds < peakStart {
                w = easeInOutCubic((timeSeconds - startIn) / max(0.001, peakStart - startIn))
            } else if timeSeconds <= peakEnd {
                w = 1.0
            } else {
                w = 1.0 - easeInOutCubic((timeSeconds - peakEnd) / max(0.001, endOut - peakEnd))
            }

            if w > 0.0001 {
                maxWeight = max(maxWeight, w)
                weightedX += click.normX * w
                weightedY += click.normY * w
                weightSum += w
            }
        }

        guard maxWeight > 0.0001, weightSum > 0.0001 else {
            return CameraViewportState(scale: 1.0, centerX: 0.5, centerY: 0.5)
        }

        let scale = 1.0 + (targetScale - 1.0) * maxWeight
        let rawCX = weightedX / weightSum
        let rawCY = weightedY / weightSum
        let blendCX = 0.5 + (rawCX - 0.5) * maxWeight
        let blendCY = 0.5 + (rawCY - 0.5) * maxWeight

        let halfW = 0.5 / scale
        let clampedCX = min(1.0 - halfW, max(halfW, blendCX))
        let clampedCY = min(1.0 - halfW, max(halfW, blendCY))
        return CameraViewportState(scale: scale, centerX: clampedCX, centerY: clampedCY)
    }

    public static func cropRect(for imageSize: CGSize, state: CameraViewportState) -> CGRect {
        let s = max(1.0, state.scale)
        let cropW = imageSize.width / s
        let cropH = imageSize.height / s
        let x = max(0, min(imageSize.width - cropW, state.centerX * imageSize.width - cropW / 2))
        let y = max(0, min(imageSize.height - cropH, state.centerY * imageSize.height - cropH / 2))
        return CGRect(x: x, y: y, width: cropW, height: cropH)
    }

    private static func easeInOutCubic(_ raw: Double) -> Double {
        let t = min(1.0, max(0.0, raw))
        return t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2
    }
}
