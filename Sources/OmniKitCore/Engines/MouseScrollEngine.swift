import Foundation

public struct MouseScrollConfig: Codable, Sendable, Equatable {
    public var enabled: Bool
    public var reverseExternalWheelY: Bool
    public var reverseExternalWheelX: Bool
    public var speedMultiplier: Double

    public init(
        enabled: Bool = false,
        reverseExternalWheelY: Bool = true,
        reverseExternalWheelX: Bool = false,
        speedMultiplier: Double = 1.0
    ) {
        self.enabled = enabled
        self.reverseExternalWheelY = reverseExternalWheelY
        self.reverseExternalWheelX = reverseExternalWheelX
        self.speedMultiplier = speedMultiplier
    }
}

/// Pure event delta transformer leaving Apple Trackpad (`isContinuous == true`) untouched while fixing external mouse wheel direction/speed.
public enum MouseScrollEngine {
    public static func transformWheelDelta(
        deltaY: Double,
        deltaX: Double,
        isContinuous: Bool,
        config: MouseScrollConfig
    ) -> (y: Double, x: Double, modified: Bool) {
        guard config.enabled, !isContinuous else {
            return (deltaY, deltaX, false)
        }
        var outY = deltaY
        var outX = deltaX
        let scale = max(0.3, min(4.0, config.speedMultiplier))

        if config.reverseExternalWheelY {
            outY = -outY
        }
        if config.reverseExternalWheelX {
            outX = -outX
        }
        outY *= scale
        outX *= scale

        let changed = (outY != deltaY) || (outX != deltaX)
        return (outY, outX, changed)
    }
}
