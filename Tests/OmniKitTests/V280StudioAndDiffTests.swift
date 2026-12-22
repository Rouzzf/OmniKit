import CoreGraphics
import Foundation
@testable import OmniKitCore
import XCTest

final class V280StudioAndDiffTests: XCTestCase {
    // MARK: - ScreenshotHistoryStore

    func testScreenshotHistoryStorePersistenceEvictionAndCorruptBackup() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("OmniKitShotHist_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let histDir = tmp.appendingPathComponent("ScreenshotHistory", isDirectory: true)
        try FileManager.default.createDirectory(at: histDir, withIntermediateDirectories: true)

        try Data("{bad json".utf8).write(to: histDir.appendingPathComponent("index.json"))
        let store = ScreenshotHistoryStore(storageDirectory: tmp, maxEntries: 3)
        XCTAssertTrue(store.entries.isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: histDir.appendingPathComponent("index.corrupt.json").path))

        let fakePNG = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        let e1 = store.record(pngData: fakePNG, width: 100, height: 100, label: "1", sourceMode: "region")!
        let e2 = store.record(pngData: fakePNG, width: 200, height: 100, label: "2", sourceMode: "region")!
        let e3 = store.record(pngData: fakePNG, width: 300, height: 100, label: "3", sourceMode: "region")!
        let e4 = store.record(pngData: fakePNG, width: 400, height: 100, label: "4", sourceMode: "long")!

        XCTAssertEqual(store.entries.map(\.id), [e4.id, e3.id, e2.id])
        XCTAssertNil(store.imageURL(for: e1))
        XCTAssertNotNil(store.imageURL(for: e4))

        let reloaded = ScreenshotHistoryStore(storageDirectory: tmp, maxEntries: 3)
        XCTAssertEqual(reloaded.entries.map(\.id), [e4.id, e3.id, e2.id])

        reloaded.delete(id: e3.id)
        XCTAssertEqual(reloaded.entries.map(\.id), [e4.id, e2.id])

        reloaded.clearAll()
        XCTAssertTrue(reloaded.entries.isEmpty)
    }

    // MARK: - InlineDiffEngine

    func testInlineDiffEnglishAndCJK() {
        let eng = InlineDiffEngine.diff(original: "Hello world today", revised: "Hello Swift today")
        XCTAssertEqual(eng.filter { $0.op == .delete }.map(\.text), ["world"])
        XCTAssertEqual(eng.filter { $0.op == .insert }.map(\.text), ["Swift"])
        XCTAssertTrue(InlineDiffEngine.hasMeaningfulDiff(original: "Hello world", revised: "Hello Swift"))
        XCTAssertFalse(InlineDiffEngine.hasMeaningfulDiff(original: "  same  ", revised: "same"))

        let cjk = InlineDiffEngine.diff(original: "今天天气很好", revised: "今天心情很好")
        XCTAssertEqual(cjk.filter { $0.op == .delete }.map(\.text), ["天气"])
        XCTAssertEqual(cjk.filter { $0.op == .insert }.map(\.text), ["心情"])
    }

    // MARK: - RecordingCameraMotionEngine

    func testRecordingCameraMotionSmoothZoomAndClamping() {
        let clicks = [RecordingClickEvent(timeSeconds: 2.0, normX: 0.05, normY: 0.95)]
        let cfg = RecordingStudioConfig(zoomScale: 2.0, backdrop: .midnight, zoomHoldSeconds: 1.0, zoomTransitionSeconds: 0.4)

        // Well before click -> unzoomed full frame
        let before = RecordingCameraMotionEngine.viewport(at: 0.2, clicks: clicks, config: cfg)
        XCTAssertEqual(before.scale, 1.0, accuracy: 0.001)

        // During hold -> zoomed 2.0x and safely clamped inside [0.25, 0.75]
        let peak = RecordingCameraMotionEngine.viewport(at: 2.5, clicks: clicks, config: cfg)
        XCTAssertEqual(peak.scale, 2.0, accuracy: 0.001)
        XCTAssertEqual(peak.centerX, 0.25, accuracy: 0.001)
        XCTAssertEqual(peak.centerY, 0.75, accuracy: 0.001)

        let crop = RecordingCameraMotionEngine.cropRect(for: CGSize(width: 1000, height: 600), state: peak)
        XCTAssertEqual(crop.width, 500, accuracy: 0.5)
        XCTAssertEqual(crop.height, 300, accuracy: 0.5)
        XCTAssertGreaterThanOrEqual(crop.minX, 0)
        XCTAssertLessThanOrEqual(crop.maxX, 1000)
        XCTAssertGreaterThanOrEqual(crop.minY, 0)
        XCTAssertLessThanOrEqual(crop.maxY, 600)

        // Well after hold + exit transition -> back to 1.0x
        let after = RecordingCameraMotionEngine.viewport(at: 5.0, clicks: clicks, config: cfg)
        XCTAssertEqual(after.scale, 1.0, accuracy: 0.001)
    }

    func testAuditRegressionsCRLFDiffAndHistoryPathTraversal() throws {
        // Large CRLF input (>600 tokens) must still split lines properly
        let baseLines = (0..<220).map { "line_\($0) alpha beta" }
        let orig = baseLines.joined(separator: "\r\n")
        var modLines = baseLines
        modLines[100] = "line_100 gamma delta"
        let rev = modLines.joined(separator: "\r\n")
        let diff = InlineDiffEngine.diff(original: orig, revised: rev)
        XCTAssertEqual(diff.filter { $0.op == .delete }.map(\.text), ["line_100 alpha beta\r\n"])
        XCTAssertEqual(diff.filter { $0.op == .insert }.map(\.text), ["line_100 gamma delta\r\n"])

        // Path traversal fileName in index.json must be rejected
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("OmniKitShotTrav_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        let histDir = tmp.appendingPathComponent("ScreenshotHistory", isDirectory: true)
        try FileManager.default.createDirectory(at: histDir, withIntermediateDirectories: true)
        let secret = tmp.appendingPathComponent("secret.png")
        try Data("secret".utf8).write(to: secret)

        let maliciousIndex = """
        [{"id":"00000000-0000-4000-8000-000000000001","createdAt":"2026-12-22T00:00:00Z","width":10,"height":10,"fileName":"../secret.png","label":"evil","sourceMode":"region"}]
        """
        try Data(maliciousIndex.utf8).write(to: histDir.appendingPathComponent("index.json"))
        let store = ScreenshotHistoryStore(storageDirectory: tmp, maxEntries: 5)
        XCTAssertTrue(store.entries.isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: secret.path))
    }
}
