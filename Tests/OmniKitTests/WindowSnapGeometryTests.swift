import CoreGraphics
import XCTest
@testable import OmniKitCore

final class WindowSnapGeometryTests: XCTestCase {
    private let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)

    func testHalfAndMaximizeSnaps() {
        let left = WindowSnapGeometry.targetRect(for: .leftHalf, in: screen)
        XCTAssertEqual(left, CGRect(x: 0, y: 0, width: 720, height: 900))

        let right = WindowSnapGeometry.targetRect(for: .rightHalf, in: screen)
        XCTAssertEqual(right, CGRect(x: 720, y: 0, width: 720, height: 900))

        let top = WindowSnapGeometry.targetRect(for: .topHalf, in: screen)
        XCTAssertEqual(top, CGRect(x: 0, y: 450, width: 1440, height: 450))

        let bottom = WindowSnapGeometry.targetRect(for: .bottomHalf, in: screen)
        XCTAssertEqual(bottom, CGRect(x: 0, y: 0, width: 1440, height: 450))

        let maxRect = WindowSnapGeometry.targetRect(for: .maximize, in: screen)
        XCTAssertEqual(maxRect, screen)
    }

    func testQuarterAndThirdSnaps() {
        let topLeft = WindowSnapGeometry.targetRect(for: .topLeft, in: screen)
        XCTAssertEqual(topLeft, CGRect(x: 0, y: 450, width: 720, height: 450))

        let bottomRight = WindowSnapGeometry.targetRect(for: .bottomRight, in: screen)
        XCTAssertEqual(bottomRight, CGRect(x: 720, y: 0, width: 720, height: 450))

        let leftThird = WindowSnapGeometry.targetRect(for: .leftThird, in: screen)
        let centerThird = WindowSnapGeometry.targetRect(for: .centerThird, in: screen)
        let rightThird = WindowSnapGeometry.targetRect(for: .rightThird, in: screen)
        XCTAssertEqual(leftThird.width + centerThird.width + rightThird.width, 1440)
    }

    func testAXCoordinateRoundTrip() {
        let appKitRect = CGRect(x: 100, y: 450, width: 720, height: 450)
        let axRect = WindowSnapGeometry.toAXCoordinates(appKitRect: appKitRect, primaryScreenHeight: 900)
        XCTAssertEqual(axRect, CGRect(x: 100, y: 0, width: 720, height: 450))

        let roundTrip = WindowSnapGeometry.fromAXCoordinates(axRect: axRect, primaryScreenHeight: 900)
        XCTAssertEqual(roundTrip, appKitRect)
    }
}
