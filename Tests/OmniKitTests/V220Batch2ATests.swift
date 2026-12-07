import CoreGraphics
import Foundation
import ImageIO
import XCTest
@testable import OmniKitCore

final class V220Batch2ATests: XCTestCase {

    // MARK: - Timed GIF Encoding

    func testEncodeGIFWithTimedFramesPreservesPerFrameDelay() throws {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("OmniKitTimedGIF_\(UUID().uuidString).gif")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let img1 = try makeSolidImage(width: 32, height: 24, r: 220, g: 50, b: 50)
        let img2 = try makeSolidImage(width: 32, height: 24, r: 50, g: 180, b: 220)

        try ScreenRecorderEngine.encodeGIF(
            timedFrames: [(image: img1, delay: 0.75), (image: img2, delay: 0.25)],
            outputURL: tempURL
        )

        let src = try XCTUnwrap(CGImageSourceCreateWithURL(tempURL as CFURL, nil))
        XCTAssertEqual(CGImageSourceGetCount(src), 2)

        let props0 = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any]
        let gif0 = props0?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
        let delay0 = (gif0?[kCGImagePropertyGIFUnclampedDelayTime] as? Double)
            ?? (gif0?[kCGImagePropertyGIFDelayTime] as? Double)
            ?? 0
        XCTAssertEqual(delay0, 0.75, accuracy: 0.03)
    }

    // MARK: - ClipboardStore Integrity

    func testClipboardStoreAddTextDoesNotOverwriteRichTextOrFileItems() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("OmniKitClipV220_\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let store = ClipboardStore(maxItems: 20, storageDirectory: tempDir)

        let rtfPayload = Data("{\\rtf1 hello}".utf8)
        let rich = try XCTUnwrap(store.addRichText(plainText: "Styled Note", rtfData: rtfPayload))
        let file = try XCTUnwrap(store.addFiles(["/tmp/example.txt"]))

        // Copying the same plain text afterwards must not downgrade existing .richText or .file records.
        store.addText("Styled Note")
        store.addText("/tmp/example.txt")

        XCTAssertTrue(store.items.contains(where: { $0.id == rich.id && $0.kind == .richText && $0.richTextFileName != nil }))
        XCTAssertTrue(store.items.contains(where: { $0.id == file.id && $0.kind == .file }))
        XCTAssertNotNil(store.richTextURL(for: rich))
    }

    func testClipboardStoreFilteredDoesNotMatchImageUUIDFilename() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("OmniKitClipSearchV220_\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let store = ClipboardStore(maxItems: 20, storageDirectory: tempDir)

        let imgItem = try XCTUnwrap(store.addImageData(Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])))
        XCTAssertNotNil(imgItem.imageFileName)
        // Image filename starts with "clip_"; searching "clip_" must NOT match images without text/app metadata.
        XCTAssertTrue(store.filtered(query: "clip_").isEmpty)
    }

    // MARK: - WindowLayoutEntry Backwards-Compatible DisplayID

    func testWindowLayoutEntryCodableSupportsLegacyAndDisplayID() throws {
        let legacyJSON = """
        {
          "id": "11111111-1111-1111-1111-111111111111",
          "bundleID": "com.apple.Safari",
          "appName": "Safari",
          "relX": 0.0,
          "relY": 0.0,
          "relWidth": 0.5,
          "relHeight": 1.0
        }
        """
        let legacyDecoded = try JSONDecoder().decode(WindowLayoutEntry.self, from: Data(legacyJSON.utf8))
        XCTAssertNil(legacyDecoded.displayID)

        let modern = WindowLayoutEntry(
            bundleID: "com.apple.Terminal",
            appName: "Terminal",
            relX: 0.5,
            relY: 0.0,
            relWidth: 0.5,
            relHeight: 1.0,
            displayID: 4242
        )
        let data = try JSONEncoder().encode(modern)
        let decoded = try JSONDecoder().decode(WindowLayoutEntry.self, from: data)
        XCTAssertEqual(decoded.displayID, 4242)
    }

    private func makeSolidImage(width: Int, height: Int, r: UInt8, g: UInt8, b: UInt8) throws -> CGImage {
        let rowBytes = width * 4
        var bytes = [UInt8](repeating: 255, count: rowBytes * height)
        for i in stride(from: 0, to: bytes.count, by: 4) {
            bytes[i] = r
            bytes[i + 1] = g
            bytes[i + 2] = b
            bytes[i + 3] = 255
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
                throw NSError(domain: "V220Batch2ATests", code: 1)
            }
            return image
        }
    }
}
