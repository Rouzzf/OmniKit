import CoreGraphics
import Foundation

/// Pure physics helpers implementing Apple's Fluid Interfaces math:
/// momentum projection, rubber-banding, normalized velocity handoff, and projected corner snapping.
public enum FluidPhysicsEngine {
    /// Projects resting offset using Apple's exponential deceleration formula:
    /// `project(v) = (v / 1000) * d / (1 - d)`.
    public static func project(initialVelocity: CGFloat, decelerationRate: CGFloat = 0.998) -> CGFloat {
        guard initialVelocity.isFinite,
              decelerationRate.isFinite,
              decelerationRate > 0,
              decelerationRate < 1 else {
            return 0
        }
        return (initialVelocity / 1000.0) * decelerationRate / (1.0 - decelerationRate)
    }

    /// Progressive edge resistance past boundaries (`(overshoot * d * c) / (d + c * |overshoot|)`).
    public static func rubberband(overshoot: CGFloat, dimension: CGFloat, constant: CGFloat = 0.55) -> CGFloat {
        guard overshoot.isFinite, dimension.isFinite, constant.isFinite, constant > 0 else {
            return 0
        }
        let safeDim = max(1.0, abs(dimension))
        return (overshoot * safeDim * constant) / (safeDim + constant * abs(overshoot))
    }

    /// Normalizes raw gesture velocity (px/s) by remaining travel distance for spring handoff.
    public static func relativeSpringVelocity(
        gestureVelocity: CGFloat,
        distance: CGFloat,
        maxMagnitude: CGFloat = 30
    ) -> CGFloat {
        guard gestureVelocity.isFinite,
              distance.isFinite,
              abs(distance) >= 1e-3 else {
            return 0
        }
        let raw = gestureVelocity / distance
        guard raw.isFinite else { return 0 }
        let cap = abs(maxMagnitude)
        return max(-cap, min(cap, raw))
    }

    /// Projects the item's resting origin from release velocity and snaps to the nearest inset corner inside `bounds`.
    public static func nearestCornerSnap(
        currentOrigin: CGPoint,
        releaseVelocity: CGPoint,
        itemSize: CGSize,
        bounds: CGRect,
        inset: CGFloat = 18,
        decelerationRate: CGFloat = 0.995
    ) -> CGPoint {
        let minXCandidate = bounds.minX + inset
        let maxXCandidate = bounds.maxX - itemSize.width - inset
        let minYCandidate = bounds.minY + inset
        let maxYCandidate = bounds.maxY - itemSize.height - inset

        let safeMinX: CGFloat
        let safeMaxX: CGFloat
        if minXCandidate <= maxXCandidate {
            safeMinX = minXCandidate
            safeMaxX = maxXCandidate
        } else {
            let centered = bounds.minX + max(0, (bounds.width - itemSize.width) / 2)
            safeMinX = centered
            safeMaxX = centered
        }

        let safeMinY: CGFloat
        let safeMaxY: CGFloat
        if minYCandidate <= maxYCandidate {
            safeMinY = minYCandidate
            safeMaxY = maxYCandidate
        } else {
            let centered = bounds.minY + max(0, (bounds.height - itemSize.height) / 2)
            safeMinY = centered
            safeMaxY = centered
        }

        let projX = currentOrigin.x + project(initialVelocity: releaseVelocity.x, decelerationRate: decelerationRate)
        let projY = currentOrigin.y + project(initialVelocity: releaseVelocity.y, decelerationRate: decelerationRate)

        let corners: [CGPoint] = [
            CGPoint(x: safeMinX, y: safeMinY),
            CGPoint(x: safeMaxX, y: safeMinY),
            CGPoint(x: safeMinX, y: safeMaxY),
            CGPoint(x: safeMaxX, y: safeMaxY)
        ]

        var best = corners[0]
        var bestDist = CGFloat.greatestFiniteMagnitude
        for corner in corners {
            let dx = corner.x - projX
            let dy = corner.y - projY
            let distSq = dx * dx + dy * dy
            if distSq < bestDist {
                bestDist = distSq
                best = corner
            }
        }
        return best
    }
}
