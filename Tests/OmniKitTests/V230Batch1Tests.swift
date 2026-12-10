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

    func testSensitiveDataDetectorRejectsFalsePositivesAndCoversModernSecrets() {
        let falsePositives = """
        icon@2x.png hero@3x.webp banner@2x.jpg
        task-manager-controller disk-usage-statistics flask-sqlalchemy-tutorial
        V2.3.0.1 oid=1.3.6.1.4.1 table 200 1024 8080
        EMPTY=0000 0000 0000 0000 RAND=1234 5678 9012 3456
        """
        XCTAssertTrue(SensitiveDataDetector.detect(in: falsePositives).isEmpty)

        // Construct fake test tokens dynamically so static secret scanners do not flag unit tests
        let fakePAT = ["github", "pat", "11ABCDEF0123456789_abcdefghijklmnop"].joined(separator: "_")
        let fakeSTS = "ASIA" + "IOSFODNN7EXAMPLE"
        let fakeStripe = ["sk", "live", "MockToken1234567890AbCdEf"].joined(separator: "_")
        let modernSecrets = """
        PAT=\(fakePAT)
        STS=\(fakeSTS)
        STRIPE=\(fakeStripe)
        HDR=bearer token_value_1234567890_abcdef
        INTL=+8613812345678
        AMEX=3782 822463 10005
        """
        let hits = SensitiveDataDetector.detect(in: modernSecrets)
        let texts = Set(hits.map(\.matchedText))
        XCTAssertTrue(texts.contains(fakePAT))
        XCTAssertTrue(texts.contains(fakeSTS))
        XCTAssertTrue(texts.contains(fakeStripe))
        XCTAssertTrue(texts.contains("token_value_1234567890_abcdef"))
        XCTAssertTrue(texts.contains("+8613812345678"))
        XCTAssertTrue(texts.contains("3782 822463 10005"))
    }

    func testBeautifierEngineThinStripAndTallAspectRatioCapsDoNotCrashOrOverflow() throws {
        // 1. Thin Retina banner strip with maximum corner radius (historically risked CGPath crash)
        let strip = try makeTestImage(width: 1200, height: 32)
        let maxRadiusCfg = BeautifyConfig(
            preset: .sunsetPeach,
            padding: 32,
            cornerRadius: 32,
            shadowRadius: 16,
            aspectRatio: .auto,
            showWindowChrome: false
        )
        let stripImg = try XCTUnwrap(
            ScreenshotBeautifierEngine.render(cgImage: strip, config: maxRadiusCfg, displayScale: 2.0)
        )
        XCTAssertGreaterThan(stripImg.width, 1200)
        XCTAssertGreaterThan(stripImg.height, 32)

        // 2. Tiny crop + high corner radius + window chrome
        let tiny = try makeTestImage(width: 16, height: 16)
        let tinyCfg = BeautifyConfig(cornerRadius: 32, showWindowChrome: true)
        let tinyImg = try XCTUnwrap(ScreenshotBeautifierEngine.render(cgImage: tiny, config: tinyCfg))
        XCTAssertGreaterThanOrEqual(tinyImg.width, 16)

        // 3. Tall capture + fixed 16:9 aspect ratio must respect maxOutputDimension
        let tall = try makeTestImage(width: 800, height: 6000)
        let preview16x9 = try XCTUnwrap(
            ScreenshotBeautifierEngine.render(
                cgImage: tall,
                config: BeautifyConfig(aspectRatio: .ratio16x9, showWindowChrome: true),
                maxOutputDimension: 900,
                displayScale: 2.0
            )
        )
        XCTAssertLessThanOrEqual(max(preview16x9.width, preview16x9.height), 900)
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
