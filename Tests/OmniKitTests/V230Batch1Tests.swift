import CoreGraphics
import XCTest
@testable import OmniKitCore

final class V230Batch1Tests: XCTestCase {
    private func makeTestImage(width: Int = 400, height: Int = 240) throws -> CGImage {
        let cs = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            throw XCTSkip("Could not allocate test CGContext")
        }
        ctx.setFillColor(red: 0.2, green: 0.4, blue: 0.8, alpha: 1.0)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        guard let img = ctx.makeImage() else {
            throw XCTSkip("Could not create test CGImage")
        }
        return img
    }

    func testSensitiveDataDetectorRecognizesSecretsAndPII() {
        let sample = """
        OPENAI_API_KEY=sk-projAbCdEfGhIjKlMnOpQrStUvWxYz123456
        GITHUB=ghp_1234567890abcdefghijABCDEFGH
        AUTH=Bearer abcdef1234567890ghij
        JWT=eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0NTY3OCJ9.SflKxwRJSMeKKF2QT4fwpMeJf36POk6yJV_adQssw5c
        MAIL=ops.team+alert@example.org
        TEL=13812345678
        HOST=192.168.10.25
        CARD=4532 0151 1283 0366
        FAKECARD=4532 0151 1283 0367
        """
        let hits = SensitiveDataDetector.detect(in: sample)
        let texts = Set(hits.map(\.matchedText))
        XCTAssertTrue(texts.contains("sk-projAbCdEfGhIjKlMnOpQrStUvWxYz123456"))
        XCTAssertTrue(texts.contains("ghp_1234567890abcdefghijABCDEFGH"))
        XCTAssertTrue(texts.contains("abcdef1234567890ghij"))
        XCTAssertTrue(hits.contains(where: { $0.kind == .jwt }))
        XCTAssertTrue(texts.contains("ops.team+alert@example.org"))
        XCTAssertTrue(texts.contains("13812345678"))
        XCTAssertTrue(texts.contains("192.168.10.25"))
        // Luhn valid card detected, Luhn-invalid digits ignored
        XCTAssertTrue(texts.contains("4532 0151 1283 0366"))
        XCTAssertFalse(texts.contains("4532 0151 1283 0367"))

        XCTAssertTrue(SensitiveDataDetector.detect(in: "OmniKit v2.3.0 release notes with 0 secrets").isEmpty)
    }

    func testBeautifierEngineRenderDimensionsAspectRatioAndPreviewCap() throws {
        let src = try makeTestImage(width: 400, height: 240)

        var autoCfg = BeautifyConfig(
            preset: .midnightIndigo,
            padding: 40,
            cornerRadius: 12,
            shadowRadius: 20,
            aspectRatio: .auto,
            showWindowChrome: false
        )
        let autoImg = try XCTUnwrap(ScreenshotBeautifierEngine.render(cgImage: src, config: autoCfg))
        // width < 900 => baseScale 1.0, so 400 + 80 = 480, 240 + 80 = 320
        XCTAssertEqual(autoImg.width, 480)
        XCTAssertEqual(autoImg.height, 320)

        // Window chrome adds vertical header height
        autoCfg.showWindowChrome = true
        let chromeImg = try XCTUnwrap(ScreenshotBeautifierEngine.render(cgImage: src, config: autoCfg))
        XCTAssertEqual(chromeImg.width, 480)
        XCTAssertGreaterThan(chromeImg.height, 320)

        // Square 1:1 ratio pads narrower side to match wider side
        var squareCfg = autoCfg
        squareCfg.aspectRatio = .ratio1x1
        let squareImg = try XCTUnwrap(ScreenshotBeautifierEngine.render(cgImage: src, config: squareCfg))
        XCTAssertEqual(squareImg.width, squareImg.height)

        // Large image preview cap respects maxOutputDimension
        let large = try makeTestImage(width: 2400, height: 1400)
        let preview = try XCTUnwrap(ScreenshotBeautifierEngine.render(cgImage: large, config: BeautifyConfig(), maxOutputDimension: 800))
        XCTAssertLessThanOrEqual(max(preview.width, preview.height), 820)
    }
}
