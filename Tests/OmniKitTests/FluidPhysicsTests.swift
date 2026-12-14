import XCTest
@testable import OmniKitCore

final class FluidPhysicsTests: XCTestCase {
    func testMomentumProjectionFormulaAndBounds() {
        XCTAssertEqual(FluidPhysicsEngine.project(initialVelocity: 0), 0, accuracy: 1e-6)
        XCTAssertEqual(FluidPhysicsEngine.project(initialVelocity: 1000, decelerationRate: 0.998), 499.0, accuracy: 1e-4)
        XCTAssertEqual(FluidPhysicsEngine.project(initialVelocity: -1000, decelerationRate: 0.998), -499.0, accuracy: 1e-4)
        XCTAssertEqual(FluidPhysicsEngine.project(initialVelocity: 500, decelerationRate: 1.0), 0)
        XCTAssertEqual(FluidPhysicsEngine.project(initialVelocity: 500, decelerationRate: 0.0), 0)
        XCTAssertEqual(FluidPhysicsEngine.project(initialVelocity: 500, decelerationRate: -0.5), 0)
    }

    func testRubberbandProgressiveResistanceAndSymmetry() {
        XCTAssertEqual(FluidPhysicsEngine.rubberband(overshoot: 0, dimension: 400), 0, accuracy: 1e-6)

        let r1 = FluidPhysicsEngine.rubberband(overshoot: 40, dimension: 400)
        let r2 = FluidPhysicsEngine.rubberband(overshoot: 200, dimension: 400)
        let rNeg = FluidPhysicsEngine.rubberband(overshoot: -40, dimension: 400)

        XCTAssertGreaterThan(r1, 0)
        XCTAssertLessThan(r1, 40)
        XCTAssertGreaterThan(r2, r1)
        XCTAssertLessThan(r2, 200)
        XCTAssertEqual(rNeg, -r1, accuracy: 1e-6)
    }

    func testRelativeSpringVelocityHandoff() {
        XCTAssertEqual(FluidPhysicsEngine.relativeSpringVelocity(gestureVelocity: 50, distance: 100), 0.5, accuracy: 1e-6)
        XCTAssertEqual(FluidPhysicsEngine.relativeSpringVelocity(gestureVelocity: 500, distance: 0), 0)
        XCTAssertEqual(FluidPhysicsEngine.relativeSpringVelocity(gestureVelocity: 500, distance: 0.0001), 0)
        XCTAssertEqual(FluidPhysicsEngine.relativeSpringVelocity(gestureVelocity: 10_000, distance: 1, maxMagnitude: 25), 25, accuracy: 1e-6)
        XCTAssertEqual(FluidPhysicsEngine.relativeSpringVelocity(gestureVelocity: -10_000, distance: 1, maxMagnitude: 25), -25, accuracy: 1e-6)
    }

    func testNearestCornerSnapHonorsMomentumProjection() {
        let bounds = CGRect(x: 0, y: 0, width: 1200, height: 800)
        let size = CGSize(width: 200, height: 150)

        // Gentle release near bottom-right stays anchored at bottom-right
        let stay = FluidPhysicsEngine.nearestCornerSnap(
            currentOrigin: CGPoint(x: 920, y: 40),
            releaseVelocity: CGPoint(x: 10, y: -5),
            itemSize: size,
            bounds: bounds,
            inset: 18
        )
        XCTAssertEqual(stay, CGPoint(x: 982, y: 18))

        // Brisk leftward flick throws from right side across to bottom-left corner
        let flickLeft = FluidPhysicsEngine.nearestCornerSnap(
            currentOrigin: CGPoint(x: 780, y: 40),
            releaseVelocity: CGPoint(x: -2400, y: 0),
            itemSize: size,
            bounds: bounds,
            inset: 18
        )
        XCTAssertEqual(flickLeft, CGPoint(x: 18, y: 18))

        // Brisk upward flick throws to top-right corner
        let flickUp = FluidPhysicsEngine.nearestCornerSnap(
            currentOrigin: CGPoint(x: 900, y: 200),
            releaseVelocity: CGPoint(x: 0, y: 2200),
            itemSize: size,
            bounds: bounds,
            inset: 18
        )
        XCTAssertEqual(flickUp, CGPoint(x: 982, y: 632))
    }
}
