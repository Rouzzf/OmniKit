import Foundation
import XCTest
@testable import OmniKitCore

final class ClipboardStoreTests: XCTestCase {
    func testKindAndColorDetection() {
        XCTAssertEqual(ClipboardStore.detectTextKindAndColor(from: "#ff5500").kind, .color)
        XCTAssertEqual(ClipboardStore.detectTextKindAndColor(from: "#abc").hexColor, "#AABBCC")
        XCTAssertEqual(ClipboardStore.detectTextKindAndColor(from: "https://apple.com/mac").kind, .url)
        XCTAssertEqual(ClipboardStore.detectTextKindAndColor(from: "plain text").kind, .text)
    }

    func testConcealedTypesFiltered() {
        XCTAssertTrue(ClipboardStore.shouldIgnorePasteboardTypes(["public.utf8-plain-text", "org.nspasteboard.ConcealedType"]))
        XCTAssertTrue(ClipboardStore.shouldIgnorePasteboardTypes(["org.nspasteboard.TransientType"]))
        XCTAssertFalse(ClipboardStore.shouldIgnorePasteboardTypes(["public.utf8-plain-text"]))
    }

    func testDedupPinAndCapacityEviction() throws {
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("OmniKitClipTest_\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = ClipboardStore(maxItems: 10, storageDirectory: tempDir)
        let baseDate = Date(timeIntervalSince1970: 1_700_000_000)

        let pinned = store.addText("secret-pinned", date: baseDate)!
        store.togglePin(id: pinned.id)

        for i in 1...12 {
            store.addText("item-\(i)", date: baseDate.addingTimeInterval(TimeInterval(i)))
        }

        XCTAssertEqual(store.items.count, 10)
        XCTAssertTrue(store.items.contains(where: { $0.id == pinned.id && $0.isPinned }))

        // Duplicate item moves to top of unpinned without creating duplicate
        store.addText("item-10", date: baseDate.addingTimeInterval(99))
        XCTAssertEqual(store.items.filter { $0.text == "item-10" }.count, 1)

        // Verify persistence reloads cleanly
        let reloaded = ClipboardStore(maxItems: 10, storageDirectory: tempDir)
        XCTAssertEqual(reloaded.items.count, 10)
        XCTAssertTrue(reloaded.items.first?.isPinned == true)
    }
}
