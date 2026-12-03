import Foundation
import XCTest
@testable import OmniKitCore

final class MultiPerspectiveUpgradesTests: XCTestCase {
    func testExactPrecisionJSONFormattingPreservesDecimalsAndCleanColon() throws {
        let input = "{\"cpu\":14.2,\"ratio\":0.1,\"big\":9007199254740993,\"sci\":1e-5,\"z\":true}"
        let formatted = try DevToolsEngine.formatJSON(input, indentSpaces: 2, sortedKeys: true)

        XCTAssertTrue(formatted.contains("\"cpu\": 14.2"))
        XCTAssertTrue(formatted.contains("\"ratio\": 0.1"))
        XCTAssertTrue(formatted.contains("\"big\": 9007199254740993"))
        XCTAssertTrue(formatted.contains("\"sci\": 1e-5"))
        XCTAssertFalse(formatted.contains("14.1999999"))
        XCTAssertFalse(formatted.contains("\" : "))

        let preservedOrder = try DevToolsEngine.formatJSON("{\"second\":2,\"first\":1}", indentSpaces: 4, sortedKeys: false)
        let firstRange = preservedOrder.range(of: "\"first\"")
        let secondRange = preservedOrder.range(of: "\"second\"")
        XCTAssertNotNil(firstRange)
        XCTAssertNotNil(secondRange)
        if let f = firstRange, let s = secondRange {
            XCTAssertTrue(s.lowerBound < f.lowerBound)
        }
        XCTAssertTrue(preservedOrder.contains("    \"second\": 2"))

        let minified = try DevToolsEngine.minifyJSON(formatted)
        XCTAssertTrue(minified.contains("\"cpu\":14.2"))
        XCTAssertFalse(minified.contains("\n"))

        XCTAssertThrowsError(try DevToolsEngine.formatJSON("{\"bad\": 01}"))
        XCTAssertThrowsError(try DevToolsEngine.formatJSON("{\"a\": 1} trailing"))
    }

    func testJSONModelGeneratorOutputsSwiftTypeScriptAndGo() throws {
        let sample = """
        {
          "user_id": 1001,
          "cpu_usage": 14.2,
          "is_active": true,
          "profile": {
            "nick_name": "Omni",
            "tags": ["dev", "qa"]
          }
        }
        """

        let swiftCode = try JSONModelGenerator.generate(from: sample, rootName: "MetricsPayload", target: .swiftCodable)
        XCTAssertTrue(swiftCode.contains("struct MetricsPayload: Codable, Sendable"))
        XCTAssertTrue(swiftCode.contains("let userId: Int"))
        XCTAssertTrue(swiftCode.contains("let cpuUsage: Double"))
        XCTAssertTrue(swiftCode.contains("enum CodingKeys: String, CodingKey"))
        XCTAssertTrue(swiftCode.contains("case userId = \"user_id\""))
        XCTAssertTrue(swiftCode.contains("struct Profile: Codable, Sendable"))

        let tsCode = try JSONModelGenerator.generate(from: sample, rootName: "MetricsPayload", target: .typescript)
        XCTAssertTrue(tsCode.contains("export interface MetricsPayload"))
        XCTAssertTrue(tsCode.contains("user_id: number;"))
        XCTAssertTrue(tsCode.contains("tags: string[];"))
        XCTAssertTrue(tsCode.contains("export interface Profile"))

        let goCode = try JSONModelGenerator.generate(from: sample, rootName: "MetricsPayload", target: .goStruct)
        XCTAssertTrue(goCode.contains("type MetricsPayload struct"))
        XCTAssertTrue(goCode.contains("UserId int64 `json:\"user_id\"`"))
        XCTAssertTrue(goCode.contains("CpuUsage float64 `json:\"cpu_usage\"`"))
        XCTAssertTrue(goCode.contains("type Profile struct"))
    }

    func testMockDataEngineChecksumsAndBatchExporters() throws {
        let batchA = MockDataEngine.generateRecords(count: 20, seed: 42)
        let batchB = MockDataEngine.generateRecords(count: 20, seed: 42)
        XCTAssertEqual(batchA.count, 20)
        XCTAssertEqual(batchA, batchB)

        for rec in batchA {
            XCTAssertTrue(rec.phone.hasPrefix("1"))
            XCTAssertEqual(rec.phone.count, 11)
            XCTAssertTrue(MockDataEngine.isValidChineseIDCard(rec.idCard), "Invalid ID: \(rec.idCard)")
            XCTAssertTrue(MockDataEngine.isValidLuhn(rec.bankCard), "Invalid Luhn card: \(rec.bankCard)")
            XCTAssertTrue(rec.email.contains("@"))
        }

        let jsonStr = MockDataEngine.exportJSON(records: batchA)
        let jsonData = try XCTUnwrap(jsonStr.data(using: .utf8))
        let decoded = try JSONDecoder().decode([MockPersonRecord].self, from: jsonData)
        XCTAssertEqual(decoded.count, 20)

        let csvStr = MockDataEngine.exportCSV(records: batchA)
        let lines = csvStr.components(separatedBy: "\n").filter { !$0.isEmpty }
        XCTAssertEqual(lines.count, 21)

        // Negative checksum checks
        let validID = batchA[0].idCard
        let lastChar = validID.last == "X" ? "0" : "X"
        let brokenID = String(validID.dropLast()) + lastChar
        XCTAssertFalse(MockDataEngine.isValidChineseIDCard(brokenID))

        let validCard = batchA[0].bankCard
        let wrongLast = validCard.last == "9" ? "8" : "9"
        let brokenCard = String(validCard.dropLast()) + wrongLast
        XCTAssertFalse(MockDataEngine.isValidLuhn(brokenCard))
    }
}
