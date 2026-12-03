import Foundation
import XCTest
@testable import OmniKitCore

final class V2SearchAndIntentTests: XCTestCase {
    func testFuzzySearchPinyinAndInitials() {
        let items = [
            "时间戳转换",
            "二维码生成与识别",
            "进制转换器",
            "软件彻底卸载",
            "系统缓存清理",
            "JSON 格式化"
        ]

        let tsMatch = FuzzySearch.filterAndRank(items, query: "sjc") { [$0] }
        XCTAssertEqual(tsMatch.first, "时间戳转换")

        let qrMatch = FuzzySearch.filterAndRank(items, query: "ewm") { [$0] }
        XCTAssertEqual(qrMatch.first, "二维码生成与识别")

        let baseMatch = FuzzySearch.filterAndRank(items, query: "jz") { [$0] }
        XCTAssertEqual(baseMatch.first, "进制转换器")

        let uninstallMatch = FuzzySearch.filterAndRank(items, query: "rjcdxz") { [$0] }
        XCTAssertEqual(uninstallMatch.first, "软件彻底卸载")

        let fullPinyin = FuzzySearch.filterAndRank(items, query: "shijianchuo") { [$0] }
        XCTAssertEqual(fullPinyin.first, "时间戳转换")
    }

    func testReverseDateStringAndNumberBaseAndHexMath() {
        let utc = TimeZone(secondsFromGMT: 0)!
        let dateMatches = ClipboardIntentDetector.detect(from: "2023-11-14 22:13:20", timeZone: utc)
        XCTAssertEqual(dateMatches.first?.kind, .dateString)
        XCTAssertEqual(dateMatches.first?.instantCopyValue, "1700000000")
        XCTAssertEqual(dateMatches.first?.toolPayload, "tool:timestamp")
        XCTAssertNotNil(dateMatches.first?.previewContent)

        let hexBaseMatches = ClipboardIntentDetector.detect(from: "0xFF")
        XCTAssertEqual(hexBaseMatches.first?.kind, .numberBase)
        XCTAssertEqual(hexBaseMatches.first?.instantCopyValue, "255")
        XCTAssertEqual(hexBaseMatches.first?.toolPayload, "tool:numberBase")
        XCTAssertTrue(hexBaseMatches.first?.previewContent?.contains("11111111") == true)

        let hexMath = ClipboardIntentDetector.detect(from: "0x10 + 8")
        XCTAssertEqual(hexMath.first?.kind, .mathExpression)
        XCTAssertEqual(hexMath.first?.instantCopyValue, "24")
        XCTAssertTrue(hexMath.first?.previewContent?.contains("0x18") == true)

        let jsonMatches = ClipboardIntentDetector.detect(from: "{\"a\":1}")
        XCTAssertEqual(jsonMatches.first?.previewLanguage, "json")
        XCTAssertNotNil(jsonMatches.first?.previewContent)

        let colorMatches = ClipboardIntentDetector.detect(from: "#0A84FF")
        XCTAssertEqual(colorMatches.first?.toolPayload, "tool:colorLab")
        XCTAssertEqual(colorMatches.first?.previewLanguage, "color")
    }
}
