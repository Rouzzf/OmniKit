import Foundation
import XCTest
@testable import OmniKitCore

final class ClipboardIntentDetectorTests: XCTestCase {
    func testMathExpressionDetection() {
        let matches1 = ClipboardIntentDetector.detect(from: "1024 * 64")
        XCTAssertEqual(matches1.first?.kind, .mathExpression)
        XCTAssertEqual(matches1.first?.instantCopyValue, "65536")

        let matches2 = ClipboardIntentDetector.detect(from: "(1920 - 240) / 2")
        XCTAssertEqual(matches2.first?.kind, .mathExpression)
        XCTAssertEqual(matches2.first?.instantCopyValue, "840")

        // Plain integer should NOT trigger math calculator
        XCTAssertTrue(ClipboardIntentDetector.detect(from: "42").isEmpty)
        // Unsafe/invalid expression should return nil safely
        XCTAssertNil(ClipboardIntentDetector.evaluateArithmetic("10 / 0"))
        XCTAssertNil(ClipboardIntentDetector.evaluateArithmetic("print(1)"))
    }

    func testTimestampAndJSONDetection() {
        let utc = TimeZone(secondsFromGMT: 0)!
        let tsMatches = ClipboardIntentDetector.detect(from: "1700000000", timeZone: utc)
        XCTAssertEqual(tsMatches.first?.kind, .timestamp)
        XCTAssertEqual(tsMatches.first?.toolPayload, "tool:timestamp")
        XCTAssertEqual(tsMatches.first?.instantCopyValue, "2023-11-14 22:13:20")

        let tsMsMatches = ClipboardIntentDetector.detect(from: "1700000000000", timeZone: utc)
        XCTAssertEqual(tsMsMatches.first?.kind, .timestamp)

        let jsonMatches = ClipboardIntentDetector.detect(from: "{\"hello\": \"omnikit\", \"count\": 2}")
        XCTAssertEqual(jsonMatches.first?.kind, .json)
        XCTAssertEqual(jsonMatches.first?.toolPayload, "tool:json")
    }

    func testJWTAndCronAndColorDetection() {
        let jwt = "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJzdWIiOiIxMjM0NTYifQ.sig"
        let jwtMatches = ClipboardIntentDetector.detect(from: jwt)
        XCTAssertEqual(jwtMatches.first?.kind, .jwt)
        XCTAssertEqual(jwtMatches.first?.toolPayload, "tool:jwt")

        let cronMatches = ClipboardIntentDetector.detect(from: "*/15 9-18 * * 1-5")
        XCTAssertEqual(cronMatches.first?.kind, .cron)
        XCTAssertEqual(cronMatches.first?.toolPayload, "tool:cron")

        let colorMatches = ClipboardIntentDetector.detect(from: "#0A84FF")
        XCTAssertEqual(colorMatches.first?.kind, .hexColor)
        XCTAssertEqual(colorMatches.first?.instantCopyValue, "#0A84FF")
    }

    func testURLEncodedAndBase64Detection() {
        let urlEnc = ClipboardIntentDetector.detect(from: "hello%20world%21")
        XCTAssertEqual(urlEnc.first?.kind, .urlEncoded)
        XCTAssertEqual(urlEnc.first?.instantCopyValue, "hello world!")

        let b64 = Data("OmniKit Developer Suite".utf8).base64EncodedString()
        let b64Matches = ClipboardIntentDetector.detect(from: b64)
        XCTAssertEqual(b64Matches.first?.kind, .base64)
        XCTAssertEqual(b64Matches.first?.instantCopyValue, "OmniKit Developer Suite")
    }
}
