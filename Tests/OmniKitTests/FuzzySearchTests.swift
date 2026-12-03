import XCTest
@testable import OmniKitCore

final class FuzzySearchTests: XCTestCase {
    func testFuzzyRanking() {
        let items = [
            "系统监控与网速",
            "截图贴图与 OCR",
            "窗口左半屏",
            "JSON 格式化"
        ]

        let jsonRanked = FuzzySearch.filterAndRank(items, query: "json") { [$0] }
        XCTAssertEqual(jsonRanked.first, "JSON 格式化")

        let ocrRanked = FuzzySearch.filterAndRank(items, query: "ocr") { [$0] }
        XCTAssertEqual(ocrRanked.first, "截图贴图与 OCR")

        let empty = FuzzySearch.filterAndRank(items, query: "zzzzzz") { [$0] }
        XCTAssertTrue(empty.isEmpty)
    }
}
