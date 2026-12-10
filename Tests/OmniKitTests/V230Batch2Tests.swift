import XCTest
@testable import OmniKitCore

final class V230Batch2Tests: XCTestCase {
    func testClipboardItemLegacyDecodeAndOCRTextSearch() throws {
        // Legacy v2.2.0 JSON without "ocrText" field should decode cleanly.
        let legacyID = UUID()
        let legacyJSON = """
        [
          {
            "id": "\(legacyID.uuidString)",
            "kind": "image",
            "imageFileName": "clip_legacy.png",
            "sourceApp": "Preview",
            "createdAt": "2026-01-01T00:00:00Z",
            "isPinned": false
          }
        ]
        """
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("omnikit-clip-ocr-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        try Data(legacyJSON.utf8).write(to: tempDir.appendingPathComponent("clipboard_history.json"))

        let store = ClipboardStore(maxItems: 50, storageDirectory: tempDir)
        XCTAssertEqual(store.items.count, 1)
        XCTAssertNil(store.items.first?.ocrText)

        store.updateOCRText("ERROR: ECONNREFUSED 127.0.0.1:5432", for: legacyID)
        XCTAssertEqual(store.filtered(query: "econnrefused").map(\.id), [legacyID])
        XCTAssertEqual(store.filtered(query: "5432", kind: .image).map(\.id), [legacyID])
        XCTAssertTrue(store.filtered(query: "nonexistent_token").isEmpty)
    }

    func testTranslationVocabularyStoreToggleSearchAndCSVExport() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("omnikit-vocab-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)

        let store = TranslationVocabularyStore(storageDirectory: tempDir)
        XCTAssertTrue(store.toggle(
            sourceText: "idempotent, \"retry\"",
            translatedText: "幂等重试",
            phonetic: "aɪˈdɛmpətənt",
            sourceLanguage: "en",
            targetLanguage: "zh-CN"
        ))
        XCTAssertTrue(store.contains(sourceText: "  IDEMPOTENT, \"retry\" ", targetLanguage: "zh-cn"))
        XCTAssertEqual(store.filtered(query: "幂等").count, 1)

        let csv = store.exportCSV()
        XCTAssertTrue(csv.hasPrefix("\u{FEFF}Source,Translation,Phonetic,SourceLang,TargetLang,SavedAt"))
        XCTAssertTrue(csv.contains("\"idempotent, \"\"retry\"\"\",幂等重试"))

        // Second toggle removes existing entry
        XCTAssertFalse(store.toggle(
            sourceText: "idempotent, \"retry\"",
            translatedText: "幂等重试",
            phonetic: nil,
            sourceLanguage: "en",
            targetLanguage: "zh-CN"
        ))
        XCTAssertTrue(store.entries.isEmpty)
    }

    func testReleaseUpdateCheckerParsesChecksumsAssetAndVerifiesSHA256() throws {
        let releaseJSON = """
        {
          "tag_name": "v9.9.0",
          "body": "Faster OmniKit",
          "html_url": "https://github.com/Rouzzf/OmniKit/releases/tag/v9.9.0",
          "assets": [
            {
              "name": "OmniKit-v9.9.0-universal.dmg",
              "browser_download_url": "https://github.com/Rouzzf/OmniKit/releases/download/v9.9.0/OmniKit-v9.9.0-universal.dmg"
            },
            {
              "name": "SHA256SUMS.txt",
              "browser_download_url": "https://github.com/Rouzzf/OmniKit/releases/download/v9.9.0/SHA256SUMS.txt"
            }
          ]
        }
        """
        let info = try XCTUnwrap(ReleaseUpdateChecker.parseLatestRelease(from: Data(releaseJSON.utf8), currentVersion: "2.3.0"))
        XCTAssertTrue(info.isUpdateAvailable)
        XCTAssertEqual(info.checksumsURL?.lastPathComponent, "SHA256SUMS.txt")

        let payload = Data("omnikit-dmg-test-bytes".utf8)
        let digest = ReleaseUpdateChecker.sha256Hex(of: payload)
        let sums = """
        \(digest.uppercased())  OmniKit-v9.9.0-universal.dmg
        0000000000000000000000000000000000000000000000000000000000000000 *other.zip
        """
        XCTAssertEqual(
            ReleaseUpdateChecker.parseSHA256(from: sums, matchingFileName: "OmniKit-v9.9.0-universal.dmg"),
            digest
        )
        XCTAssertNil(ReleaseUpdateChecker.parseSHA256(from: sums, matchingFileName: "missing.dmg"))
    }

    func testReleaseUpdateCheckerHardensHTTPSAssetSelectionAndFilenameSanitization() throws {
        // 1. Insecure HTTP links are rejected; exact SHA256SUMS.txt beats earlier sha256 asset;
        //    invalid path-traversal filename returns nil dmgAssetName.
        let releaseJSON = """
        {
          "tag_name": "v9.9.1",
          "body": "Security polish",
          "html_url": "https://github.com/Rouzzf/OmniKit/releases/tag/v9.9.1",
          "assets": [
            {
              "name": "other-sha256.zip",
              "browser_download_url": "https://github.com/Rouzzf/OmniKit/releases/download/v9.9.1/other-sha256.zip"
            },
            {
              "name": "SHA256SUMS.txt",
              "browser_download_url": "https://github.com/Rouzzf/OmniKit/releases/download/v9.9.1/SHA256SUMS.txt"
            },
            {
              "name": "OmniKit-v9.9.1-universal.dmg",
              "browser_download_url": "http://insecure.example.com/OmniKit-v9.9.1-universal.dmg"
            }
          ]
        }
        """
        let info = try XCTUnwrap(ReleaseUpdateChecker.parseLatestRelease(from: Data(releaseJSON.utf8), currentVersion: "2.3.0"))
        XCTAssertNil(info.dmgDownloadURL) // HTTP rejected
        XCTAssertEqual(info.checksumsURL?.lastPathComponent, "SHA256SUMS.txt")

        XCTAssertNil(ReleaseUpdateChecker.sanitizedDMGFileName("../evil.dmg"))
        XCTAssertNil(ReleaseUpdateChecker.sanitizedDMGFileName("sub/evil.dmg"))
        XCTAssertNil(ReleaseUpdateChecker.sanitizedDMGFileName("installer.pkg"))
        XCTAssertEqual(
            ReleaseUpdateChecker.sanitizedDMGFileName("OmniKit-v2.3.0-universal.dmg"),
            "OmniKit-v2.3.0-universal.dmg"
        )

        // Streaming file SHA-256 matches in-memory hash
        let tempFile = FileManager.default.temporaryDirectory.appendingPathComponent("omnikit-hash-\(UUID().uuidString).dmg")
        defer { try? FileManager.default.removeItem(at: tempFile) }
        let sampleData = Data(repeating: 0xAB, count: 1_500_000)
        try sampleData.write(to: tempFile)
        XCTAssertEqual(
            try ReleaseUpdateChecker.sha256Hex(fileURL: tempFile),
            ReleaseUpdateChecker.sha256Hex(of: sampleData)
        )
    }
}
