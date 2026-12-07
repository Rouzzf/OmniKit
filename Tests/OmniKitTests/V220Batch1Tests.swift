import CoreGraphics
import Foundation
import XCTest
@testable import OmniKitCore

final class V220Batch1Tests: XCTestCase {

    // MARK: - TranslationEngine Hover Tokenization & zhHant Resolution

    func testExtractTokenAroundCursorEnglishWord() {
        let line = "Use ScreenCaptureKit framework for macOS"
        let offset = ("Use Screen" as NSString).length
        XCTAssertEqual(TranslationEngine.extractTokenAroundCursor(in: line, utf16Offset: offset), "ScreenCaptureKit")
    }

    func testExtractTokenAroundCursorMixedCJKEnglish() {
        let line = "使用 ScreenCaptureKit 捕获画面"
        let engOffset = ("使用 Screen" as NSString).length
        XCTAssertEqual(TranslationEngine.extractTokenAroundCursor(in: line, utf16Offset: engOffset), "ScreenCaptureKit")

        let cjkOffset = ("使用 ScreenCaptureKit 捕" as NSString).length
        let token = TranslationEngine.extractTokenAroundCursor(in: line, utf16Offset: cjkOffset)
        XCTAssertNotNil(token)
        XCTAssertFalse(token!.contains("ScreenCaptureKit"))
        XCTAssertTrue(token!.count <= 8)
    }

    func testExtractTokenAroundCursorPureCJKDoesNotSliceLine() {
        let line = "人工智能正在改变软件工程的开发效率"
        let offset = ("人工智能正在" as NSString).length
        let token = TranslationEngine.extractTokenAroundCursor(in: line, utf16Offset: offset)
        XCTAssertNotNil(token)
        XCTAssertTrue(token!.count < line.count)
    }

    func testExtractTokenAroundCursorWhitespaceReturnsNil() {
        let line = "hello   world"
        let spaceOffset = ("hello " as NSString).length + 1
        XCTAssertNil(TranslationEngine.extractTokenAroundCursor(in: line, utf16Offset: spaceOffset))
    }

    func testExtractTokenAroundCursorHandlesSurrogatePairsSafely() {
        let line = "😀😀 SwiftUI preview 🚀"
        let midSurrogateOffset = 1 // inside first UTF-16 surrogate pair; must not crash
        _ = TranslationEngine.extractTokenAroundCursor(in: line, utf16Offset: midSurrogateOffset)
        let swiftOffset = ("😀😀 Sw" as NSString).length
        XCTAssertEqual(TranslationEngine.extractTokenAroundCursor(in: line, utf16Offset: swiftOffset), "SwiftUI")
    }

    func testResolveTargetLanguageFlipsTraditionalChineseToEnglish() {
        let resolved = TranslationEngine.resolveTargetLanguage(
            source: .auto,
            preferredTarget: .zhHant,
            text: "繁體中文與系統工具測試"
        )
        XCTAssertEqual(resolved, .en)
    }

    // MARK: - ScrollStitchEngine Stitching

    func testScrollStitchEngineStitchesOverlapAndIgnoresMovingScrollbar() throws {
        let w = 240
        let h = 160
        let f1 = try makePatternFrame(width: w, height: h, scrollY: 0, headerHeight: 0, scrollbarTop: 10)
        let f2 = try makePatternFrame(width: w, height: h, scrollY: 80, headerHeight: 0, scrollbarTop: 50)
        let f3 = try makePatternFrame(width: w, height: h, scrollY: 160, headerHeight: 0, scrollbarTop: 90)

        let engine = try XCTUnwrap(ScrollStitchEngine(firstFrame: f1))
        XCTAssertEqual(engine.height, 160)

        // Identical static frame returns 0 added rows
        XCTAssertEqual(engine.append(frame: f1), 0)

        let added2 = engine.append(frame: f2)
        XCTAssertEqual(added2, 80, accuracy: 2)

        let added3 = engine.append(frame: f3)
        XCTAssertEqual(added3, 80, accuracy: 2)
        XCTAssertEqual(engine.height, 320, accuracy: 4)
        XCTAssertNotNil(engine.makeImage())
    }

    func testScrollStitchEngineStripsStickyHeaderAcrossFrames() throws {
        let w = 240
        let h = 180
        let stickyHeader = 32
        let f1 = try makePatternFrame(width: w, height: h, scrollY: 0, headerHeight: stickyHeader, scrollbarTop: 36)
        let f2 = try makePatternFrame(width: w, height: h, scrollY: 70, headerHeight: stickyHeader, scrollbarTop: 72)
        let f3 = try makePatternFrame(width: w, height: h, scrollY: 140, headerHeight: stickyHeader, scrollbarTop: 108)

        let engine = try XCTUnwrap(ScrollStitchEngine(firstFrame: f1))
        let added2 = engine.append(frame: f2)
        let added3 = engine.append(frame: f3)

        XCTAssertEqual(added2, 70, accuracy: 2)
        XCTAssertEqual(added3, 70, accuracy: 2)
        XCTAssertEqual(engine.height, 320, accuracy: 4)
        XCTAssertEqual(engine.frameCount, 3)
    }

    // MARK: - Popover Tiles & Onboarding Preset Integrity

    func testNewPopoverTilesAndMinimalPresetConsistency() {
        XCTAssertTrue(PopoverTileID.allCases.contains(.scrollingCapture))
        XCTAssertTrue(PopoverTileID.allCases.contains(.regionWatchTranslate))
        XCTAssertEqual(PopoverTileID.scrollingCapture.requiredModule, .screenshot)
        XCTAssertEqual(PopoverTileID.regionWatchTranslate.requiredModule, .translator)

        let minimal = RolePresetEngine.spec(for: .minimalDaily)
        for tile in minimal.popoverTiles {
            XCTAssertTrue(
                minimal.enabledModules.contains(tile.requiredModule),
                "Minimal preset tile \(tile.rawValue) requires \(tile.requiredModule.rawValue) to be enabled"
            )
        }
    }

    // MARK: - Synthetic Frame Builder

    private func makePatternFrame(
        width: Int,
        height: Int,
        scrollY: Int,
        headerHeight: Int,
        scrollbarTop: Int
    ) throws -> CGImage {
        let rowBytes = width * 4
        var bytes = [UInt8](repeating: 255, count: rowBytes * height)

        for y in 0..<height {
            let isStickyHeader = y < headerHeight
            let docY = isStickyHeader ? (90_000 + y) : (y - headerHeight + scrollY)
            for x in 0..<width {
                let offset = y * rowBytes + x * 4
                let inScrollbar = x >= (width - 14) && y >= scrollbarTop && y < (scrollbarTop + 34)
                if inScrollbar {
                    bytes[offset] = 120
                    bytes[offset + 1] = 120
                    bytes[offset + 2] = 130
                    bytes[offset + 3] = 255
                } else if isStickyHeader {
                    let stripe = UInt8(((docY * 13 + x * 7) % 160) + 30)
                    bytes[offset] = 40
                    bytes[offset + 1] = stripe
                    bytes[offset + 2] = 210
                    bytes[offset + 3] = 255
                } else {
                    // Rich multi-frequency non-repeating row pattern per docY so every row is distinct
                    let r = UInt8((docY &* 29 &+ x &* 5) & 0xFF)
                    let g = UInt8(((docY / 4) &* 53 &+ x &* 11) & 0xFF)
                    let b = UInt8((docY &* 17 &+ (x / 3) &* 37) & 0xFF)
                    bytes[offset] = r
                    bytes[offset + 1] = g
                    bytes[offset + 2] = b
                    bytes[offset + 3] = 255
                }
            }
        }

        return try bytes.withUnsafeMutableBytes { raw -> CGImage in
            guard let base = raw.baseAddress,
                  let ctx = CGContext(
                    data: base,
                    width: width,
                    height: height,
                    bitsPerComponent: 8,
                    bytesPerRow: rowBytes,
                    space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
                  ),
                  let image = ctx.makeImage() else {
                throw NSError(domain: "V220Batch1Tests", code: 1)
            }
            return image
        }
    }
}
