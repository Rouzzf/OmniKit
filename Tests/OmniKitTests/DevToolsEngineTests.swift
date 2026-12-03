import Foundation
import XCTest
@testable import OmniKitCore

final class DevToolsEngineTests: XCTestCase {
    func testJSONFormatAndMinify() throws {
        let raw = "{\"b\":1,\"a\":[2,3]}"
        let formatted = try DevToolsEngine.formatJSON(raw, indentSpaces: 2, sortedKeys: true)
        XCTAssertTrue(formatted.contains("\n"))
        XCTAssertTrue(formatted.contains("\"a\""))

        let minified = try DevToolsEngine.minifyJSON(formatted)
        XCTAssertFalse(minified.contains("\n"))
        XCTAssertEqual(minified, "{\"a\":[2,3],\"b\":1}")

        XCTAssertThrowsError(try DevToolsEngine.formatJSON("{invalid}"))
    }

    func testBase64AndURL() throws {
        let sample = "Hello OmniKit! 你好&参数=1"
        let b64 = DevToolsEngine.base64Encode(sample)
        XCTAssertEqual(try DevToolsEngine.base64Decode(b64), sample)

        let urlSafe = DevToolsEngine.base64Encode("a+b/c==", urlSafe: true)
        XCTAssertFalse(urlSafe.contains("+"))
        XCTAssertFalse(urlSafe.contains("/"))
        XCTAssertFalse(urlSafe.contains("="))
        XCTAssertEqual(try DevToolsEngine.base64Decode(urlSafe), "a+b/c==")

        let encoded = DevToolsEngine.urlEncode("a=1&b=hello world")
        XCTAssertFalse(encoded.contains("&"))
        XCTAssertEqual(try DevToolsEngine.urlDecode(encoded), "a=1&b=hello world")
    }

    func testJWTDecode() throws {
        let token = "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJzdWIiOiIxMjM0NTY3ODkwIiwibmFtZSI6Ik9tbmlLaXQiLCJleHAiOjE3MDAwMDAwMDB9.sig"
        let decoded = try DevToolsEngine.decodeJWT(token)
        XCTAssertTrue(decoded.headerJSON.contains("HS256"))
        XCTAssertTrue(decoded.payloadJSON.contains("OmniKit"))
        XCTAssertEqual(decoded.signature, "sig")
        XCTAssertEqual(decoded.isExpired, true)

        XCTAssertThrowsError(try DevToolsEngine.decodeJWT("not.a.valid.jwt.token"))
    }

    func testTimestampConversion() throws {
        let tsSeconds = try DevToolsEngine.timestampToDate("1700000000", timeZone: TimeZone(secondsFromGMT: 0)!)
        XCTAssertEqual(tsSeconds.seconds, 1_700_000_000)
        XCTAssertEqual(tsSeconds.milliseconds, 1_700_000_000_000)
        XCTAssertEqual(tsSeconds.iso8601UTC, "2023-11-14T22:13:20Z")

        let tsMillis = try DevToolsEngine.timestampToDate("1700000000000", timeZone: TimeZone(secondsFromGMT: 0)!)
        XCTAssertEqual(tsMillis.seconds, 1_700_000_000)

        let fromDate = try DevToolsEngine.dateToTimestamp("2023-11-14 22:13:20", timeZone: TimeZone(secondsFromGMT: 0)!)
        XCTAssertEqual(fromDate.seconds, 1_700_000_000)
    }

    func testUUIDAndPasswordGenerators() {
        let uuids = DevToolsEngine.generateUUIDs(count: 3, uppercase: true)
        XCTAssertEqual(uuids.count, 3)
        XCTAssertTrue(uuids.allSatisfy { $0 == $0.uppercased() && UUID(uuidString: $0) != nil })

        let pwd = DevToolsEngine.generatePassword(length: 24, includeUppercase: true, includeLowercase: true, includeDigits: true, includeSymbols: true)
        XCTAssertEqual(pwd.count, 24)
    }

    func testHashDigests() {
        let digests = DevToolsEngine.computeHashes("abc")
        XCTAssertEqual(digests.md5, "900150983cd24fb0d6963f7d28e17f72")
        XCTAssertEqual(digests.sha1, "a9993e364706816aba3e25717850c26c9cd0d89d")
        XCTAssertEqual(digests.sha256, "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }

    func testRegexEvaluation() throws {
        let matches = try DevToolsEngine.evaluateRegex(pattern: #"(\w+)=(\d+)"#, text: "a=10, b=20")
        XCTAssertEqual(matches.count, 2)
        XCTAssertEqual(matches[0].fullMatch, "a=10")
        XCTAssertEqual(matches[0].groups, ["a", "10"])
        XCTAssertEqual(matches[1].groups, ["b", "20"])
    }

    func testDiffLines() {
        let diff = DevToolsEngine.diffLines(left: "line1\nline2\nline3", right: "line1\nline2_mod\nline3")
        XCTAssertTrue(diff.contains { $0.kind == .unchanged && $0.content == "line1" })
        XCTAssertTrue(diff.contains { $0.kind == .removed && $0.content == "line2" })
        XCTAssertTrue(diff.contains { $0.kind == .added && $0.content == "line2_mod" })
    }

    func testCronExplanation() throws {
        let exp = try DevToolsEngine.explainCron("*/15 9-18 * * 1-5", from: Date(timeIntervalSince1970: 1_700_000_000), count: 5)
        XCTAssertEqual(exp.nextRuns.count, 5)
        XCTAssertTrue(exp.nextRuns[1] > exp.nextRuns[0])
        XCTAssertThrowsError(try DevToolsEngine.explainCron("* * *"))
    }
}
