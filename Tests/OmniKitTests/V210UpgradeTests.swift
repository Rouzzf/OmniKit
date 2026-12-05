import Foundation
import XCTest
@testable import OmniKitCore

/// Regression coverage for the v2.1.0 upgrade surface that lives in OmniKitCore:
/// extension permission declarations, the richer clipboard history, the added
/// translation languages, and the microphone permission.
final class V210UpgradeTests: XCTestCase {

    // MARK: - Extension permission declarations

    func testExtensionManifestDecodesPermissions() throws {
        let json = """
        {
          "id": "demo",
          "name": "Demo",
          "description": "demo extension",
          "entryScript": "run.sh",
          "permissions": ["filesystem", "shell"]
        }
        """
        let manifest = try JSONDecoder().decode(OmniExtensionManifest.self, from: Data(json.utf8))
        XCTAssertEqual(manifest.permissions, ["filesystem", "shell"])
        XCTAssertTrue(manifest.permissionDisclosure.contains("filesystem"))
    }

    func testExtensionManifestWithoutPermissionsDefaultsToEmptyAndWarns() throws {
        let json = """
        {
          "id": "demo",
          "name": "Demo",
          "description": "demo extension",
          "entryScript": "run.sh"
        }
        """
        let manifest = try JSONDecoder().decode(OmniExtensionManifest.self, from: Data(json.utf8))
        XCTAssertEqual(manifest.permissions, [])
        XCTAssertFalse(manifest.permissionDisclosure.isEmpty)
    }

    func testBundledExampleManifestsDeclarePermissions() throws {
        // The four bundled examples must all declare what they use.
        let examples = ["dev-cheatsheet", "git-repo-pulse", "port-health-check", "url-slugify"]
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // OmniKitTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // repo root
        for name in examples {
            let url = repoRoot
                .appendingPathComponent("examples/extensions/\(name)/omnikit-extension.json")
            let data = try Data(contentsOf: url)
            let manifest = try JSONDecoder().decode(OmniExtensionManifest.self, from: data)
            XCTAssertFalse(manifest.permissions.isEmpty, "\(name) should declare permissions")
        }
    }

    // MARK: - Clipboard: files & rich text

    func testClipboardFileItemPathsAndPreview() {
        let item = ClipboardItem(
            kind: .file,
            text: "/tmp/a.txt\n/Users/rouzzf/Desktop/b.png"
        )
        XCTAssertEqual(item.filePaths, ["/tmp/a.txt", "/Users/rouzzf/Desktop/b.png"])
        XCTAssertTrue(item.previewTitle.contains("2"))
        XCTAssertEqual(ClipboardKind.file.title.isEmpty, false)
        XCTAssertEqual(ClipboardKind.richText.sfSymbol, "doc.richtext")
    }

    func testClipboardStoreRecordsFilesAndRichText() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("OmniKitClipV210_\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let store = ClipboardStore(maxItems: 10, storageDirectory: tempDir)

        let fileItem = store.addFiles(["/tmp/report.pdf", "/tmp/photo.jpg"])
        XCTAssertEqual(fileItem?.kind, .file)
        XCTAssertEqual(fileItem?.filePaths.count, 2)

        let rtf = Data("rich text payload".utf8)
        let richItem = store.addRichText(plainText: "hello rich", rtfData: rtf)
        XCTAssertEqual(richItem?.kind, .richText)
        XCTAssertEqual(richItem?.text, "hello rich")
        XCTAssertNotNil(richItem?.richTextFileName)
        let payloadURL = store.richTextURL(for: richItem!)
        XCTAssertNotNil(payloadURL)
        XCTAssertEqual(try Data(contentsOf: payloadURL!), rtf)

        // Deleting the rich-text item removes its payload file.
        store.delete(id: richItem!.id)
        XCTAssertNil(store.richTextURL(for: richItem!))
    }

    func testClipboardItemCodableRoundTripPreservesRichTextFileName() throws {
        let item = ClipboardItem(kind: .richText, text: "abc", richTextFileName: "payload.rtf")
        let data = try JSONEncoder().encode(item)
        let decoded = try JSONDecoder().decode(ClipboardItem.self, from: data)
        XCTAssertEqual(decoded, item)
        XCTAssertEqual(decoded.richTextFileName, "payload.rtf")
    }

    // MARK: - Translation languages added in v2.1.0

    func testNewTranslationLanguagesHaveEngineCodes() {
        XCTAssertEqual(TranslationLanguage.zhHant.googleCode, "zh-TW")
        XCTAssertEqual(TranslationLanguage.zhHant.myMemoryCode, "zh-TW")
        XCTAssertEqual(TranslationLanguage.es.googleCode, "es")
        XCTAssertEqual(TranslationLanguage.ru.googleCode, "ru")
        XCTAssertEqual(TranslationLanguage.pt.googleCode, "pt")
        XCTAssertEqual(TranslationLanguage.it.googleCode, "it")
        XCTAssertEqual(TranslationLanguage.allCases.count, 12)
        for lang in TranslationLanguage.allCases {
            XCTAssertFalse(lang.title.isEmpty, "\(lang) should have a title")
            XCTAssertFalse(lang.googleCode.isEmpty)
            XCTAssertFalse(lang.myMemoryCode.isEmpty)
        }
    }

    // MARK: - Permissions

    func testMicrophonePermissionIsModelled() {
        XCTAssertTrue(SystemPermission.allCases.contains(.microphone))
        XCTAssertFalse(OmniL10n.permissionTitle(.microphone, lang: .en).isEmpty)
        XCTAssertFalse(OmniL10n.permissionReason(.microphone, lang: .en).isEmpty)
    }

    // MARK: - Batch In-Place OCR Translation & LAN Share POST Auth

    func testAlignBatchLinesMapsExactAndTrailingNewlinesSafely() {
        let originals = ["Line one", "Line two", "Line three"]
        XCTAssertEqual(
            TranslationEngine.alignBatchLines(originals: originals, translatedBlock: "第一行\n第二行\n第三行\n"),
            ["第一行", "第二行", "第三行"]
        )
        // Collapsed line breaks return nil so caller safely falls back.
        XCTAssertNil(TranslationEngine.alignBatchLines(originals: originals, translatedBlock: "第一行 第二行"))
    }

    func testLANSharePINFormPostsToAuthWithoutGETQuery() {
        let html = LANShareEngine.renderPINPromptHTML(invalidAttempt: true)
        XCTAssertTrue(html.contains("action=\"/auth\""))
        XCTAssertTrue(html.contains("method=\"post\""))
        XCTAssertFalse(html.contains("method=\"get\""))
    }
}
