import XCTest
@testable import OmniKitCore

final class V220Batch2BTests: XCTestCase {
    func testTrailingAppSuffixStrippingPreservesLeadingAppNames() {
        // Simulates anchored+backwards suffix stripping in LocalSearchEngine
        func stripAppSuffix(_ raw: String) -> String {
            raw.replacingOccurrences(of: ".app", with: "", options: [.caseInsensitive, .anchored, .backwards])
        }

        XCTAssertEqual(stripAppSuffix("App Store.app"), "App Store")
        XCTAssertEqual(stripAppSuffix("Apple Music.APP"), "Apple Music")
        XCTAssertEqual(stripAppSuffix("Visual Studio Code.app"), "Visual Studio Code")
    }

    func testLANSharePortalHTMLIncludesHTTPFallbackCopyAndLocalization() {
        let htmlZh = LANShareEngine.renderMobilePortalHTML(
            sharedFiles: [(id: "uuid-1", name: "notes.txt", sizeLabel: "1.2 KB")],
            sharedText: "hello token",
            allowUpload: true,
            pinQuery: "",
            lang: .zhHans
        )
        XCTAssertTrue(htmlZh.contains("<html lang=\"zh-Hans\">"))
        XCTAssertTrue(htmlZh.contains("/download/uuid-1"))
        XCTAssertTrue(htmlZh.contains("fallbackCopy("))
        XCTAssertTrue(htmlZh.contains("execCommand('copy')"))
        XCTAssertTrue(htmlZh.contains("copySharedText(this)"))

        let htmlEn = LANShareEngine.renderMobilePortalHTML(
            sharedFiles: [(id: "uuid-2", name: "archive.zip", sizeLabel: "4.5 MB")],
            sharedText: "sample clipboard text",
            allowUpload: true,
            pinQuery: "",
            lang: .en
        )
        XCTAssertTrue(htmlEn.contains("<html lang=\"en\">"))
        XCTAssertTrue(htmlEn.contains("/download/uuid-2"))
        XCTAssertFalse(htmlEn.contains("发送文件到 Mac"))
        XCTAssertFalse(htmlEn.contains("复制文本"))
    }

    func testLANSharePINPromptHTMLRespectsLocale() {
        let htmlEn = LANShareEngine.renderPINPromptHTML(invalidAttempt: true, lang: .en)
        XCTAssertTrue(htmlEn.contains("<html lang=\"en\">"))
        XCTAssertTrue(htmlEn.contains("action=\"/auth\""))
        XCTAssertFalse(htmlEn.contains("输入 Mac 屏幕上的 4 位 PIN"))
    }

    func testInspectExtensionFolderReadsManifestWithoutInstalling() throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("omnikit-ext-inspect-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)

        let manifestJSON = """
        {
          "id": "sample-inspect",
          "name": "Sample Inspect",
          "version": "1.0.0",
          "author": "Tester",
          "description": "Inspect test",
          "entryScript": "run.sh",
          "outputMode": "toast",
          "permissions": ["clipboard"]
        }
        """
        try Data(manifestJSON.utf8).write(to: tempRoot.appendingPathComponent("omnikit-extension.json"))
        try Data("#!/bin/sh\necho ok\n".utf8).write(to: tempRoot.appendingPathComponent("run.sh"))

        let preview = try ExtensionManifestEngine.inspectExtensionFolder(at: tempRoot)
        XCTAssertEqual(preview.id, "sample-inspect")
        XCTAssertTrue(preview.scriptSourcePreview.contains("echo ok"))
        XCTAssertTrue(preview.manifest.permissions.contains("clipboard"))

        let badDir = tempRoot.appendingPathComponent("missing", isDirectory: true)
        XCTAssertThrowsError(try ExtensionManifestEngine.inspectExtensionFolder(at: badDir))
    }
}
