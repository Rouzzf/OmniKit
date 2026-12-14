import XCTest
@testable import OmniKitCore

final class V250Batch2Tests: XCTestCase {
    func testArchivePeekParsersSafetyAndZipRoundTrip() throws {
        // Zip-Slip path guards
        XCTAssertTrue(ArchivePeekEngine.isSafeEntryPath("docs/README.md"))
        XCTAssertFalse(ArchivePeekEngine.isSafeEntryPath("/etc/passwd"))
        XCTAssertFalse(ArchivePeekEngine.isSafeEntryPath("../escape.sh"))
        XCTAssertFalse(ArchivePeekEngine.isSafeEntryPath("sub/../../evil"))
        XCTAssertFalse(ArchivePeekEngine.isSafeEntryPath("~/.ssh/id_rsa"))
        XCTAssertFalse(ArchivePeekEngine.isSafeEntryPath("-rf"))
        XCTAssertFalse(ArchivePeekEngine.isSafeEntryPath("win\\path.txt"))

        let zipOut = """
        Archive:  sample.zip
        Zip file size: 320 bytes, number of entries: 2
        -rw-r--r--  3.0 unx      128 tx       64 defN 20261213.180000 folder/hello.txt
        drwxr-xr-x  3.0 unx        0 bx        0 stor 20261213.180000 folder/
        """
        let zipEntries = ArchivePeekEngine.parseZipInfoOutput(zipOut)
        XCTAssertEqual(zipEntries.count, 2)
        XCTAssertEqual(zipEntries.first?.path, "folder/hello.txt")
        XCTAssertEqual(zipEntries.first?.sizeBytes, 128)
        XCTAssertEqual(zipEntries.last?.isDirectory, true)

        let tarOut = """
        -rw-r--r--  0 user   staff     256 Dec 13 18:05 ./notes.md
        """
        let tarEntries = ArchivePeekEngine.parseTarVerboseOutput(tarOut)
        XCTAssertEqual(tarEntries.first?.path, "notes.md")
        XCTAssertEqual(tarEntries.first?.sizeBytes, 256)

        // End-to-end real .zip via ditto
        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory.appendingPathComponent("omnikit-archive-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: tempDir) }
        let srcDir = tempDir.appendingPathComponent("src", isDirectory: true)
        try fm.createDirectory(at: srcDir, withIntermediateDirectories: true)
        let noteURL = srcDir.appendingPathComponent("hello.md")
        try "# Hello ArchivePeek\nLine 2".write(to: noteURL, atomically: true, encoding: .utf8)

        let zipURL = tempDir.appendingPathComponent("test.zip")
        let ditto = Process()
        ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        ditto.arguments = ["-c", "-k", "--norsrc", "--keepParent", srcDir.path, zipURL.path]
        try ditto.run()
        ditto.waitUntilExit()
        XCTAssertEqual(ditto.terminationStatus, 0)

        let listed = try ArchivePeekEngine.listEntries(archiveURL: zipURL).get()
        let entry = try XCTUnwrap(listed.first(where: { $0.fileName == "hello.md" }))
        let data = try ArchivePeekEngine.readEntryData(archiveURL: zipURL, entryPath: entry.path).get()
        XCTAssertEqual(String(data: data, encoding: .utf8), "# Hello ArchivePeek\nLine 2")

        let extractedURL = tempDir.appendingPathComponent("extracted.md")
        _ = try ArchivePeekEngine.extractSingleEntry(archiveURL: zipURL, entryPath: entry.path, to: extractedURL).get()
        XCTAssertEqual(try String(contentsOf: extractedURL, encoding: .utf8), "# Hello ArchivePeek\nLine 2")
    }

    func testExtensionPackageExportImportAndZipSlipProtection() throws {
        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory.appendingPathComponent("omnikit-extpkg-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: tempDir) }

        let created = try ExtensionManifestEngine.createExtensionTemplate(
            id: "share-demo",
            name: "Share Demo",
            trigger: "sdemo",
            outputMode: .toast,
            usePython: false,
            in: tempDir
        )
        let packageURL = tempDir.appendingPathComponent("share-demo.omnikitext")
        try ExtensionManifestEngine.exportExtensionArchive(
            extensionDirectory: URL(fileURLWithPath: created.directoryPath),
            to: packageURL
        )
        XCTAssertTrue(fm.fileExists(atPath: packageURL.path))

        let inspected = try ExtensionManifestEngine.inspectExtensionArchive(at: packageURL)
        defer { try? fm.removeItem(at: inspected.tempRoot) }
        XCTAssertEqual(inspected.extensionInfo.id, "share-demo")
        XCTAssertEqual(inspected.extensionInfo.manifest.name, "Share Demo")

        // Craft a Zip-Slip malicious archive via python3 zipfile
        let evilZip = tempDir.appendingPathComponent("evil.omnikitext")
        let py = Process()
        py.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        py.arguments = ["-c", "import zipfile, sys; z = zipfile.ZipFile(sys.argv[1], 'w'); z.writestr('../pwned.sh', 'echo bad'); z.close()", evilZip.path]
        try py.run()
        py.waitUntilExit()
        XCTAssertThrowsError(try ExtensionManifestEngine.inspectExtensionArchive(at: evilZip))

        let symZip = tempDir.appendingPathComponent("symlink.omnikitext")
        let pySym = Process()
        pySym.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        pySym.arguments = [
            "-c",
            "import zipfile, sys; z = zipfile.ZipFile(sys.argv[1], 'w'); zi = zipfile.ZipInfo('run.sh'); zi.create_system = 3; zi.external_attr = 0o120777 << 16; z.writestr(zi, '/etc/passwd'); z.close()",
            symZip.path
        ]
        try pySym.run()
        pySym.waitUntilExit()
        XCTAssertThrowsError(try ExtensionManifestEngine.inspectExtensionArchive(at: symZip))
    }

    func testDiagnosticBundleRedactionAndDocumentTranslationEngine() throws {
        let redacted = DiagnosticBundleEngine.redactSensitiveText(
            "Home=/Users/alice/Secrets key=sk-abc1234567890 token=ghp_1234567890abcdef Bearer topsecret_token_999",
            homePath: "/Users/alice"
        )
        XCTAssertFalse(redacted.contains("/Users/alice"))
        XCTAssertFalse(redacted.contains("sk-abc1234567890"))
        XCTAssertFalse(redacted.contains("ghp_1234567890abcdef"))
        XCTAssertFalse(redacted.contains("topsecret_token_999"))
        XCTAssertTrue(redacted.contains("[REDACTED]"))

        let report = DiagnosticBundleEngine.generateSanitizedReport(DiagnosticReportContext(
            appVersion: "2.5.0",
            buildNumber: "1",
            osVersion: "macOS 15",
            architecture: "arm64",
            enabledModuleCount: 25,
            totalModuleCount: 30,
            permissionSummary: [(title: "Accessibility", granted: true)],
            aiEndpointCategory: "Local / LAN Endpoint",
            installedExtensionCount: 4,
            workflowPipelineCount: 4,
            homeDirectoryPath: "/Users/alice"
        ))
        XCTAssertTrue(report.contains("2.5.0"))
        XCTAssertTrue(report.contains("Local / LAN Endpoint"))

        let md = """
        # Title

        First paragraph of documentation.

        ```swift
        let apiKey = "keep-code-untouched"
        ```

        Second paragraph.
        """
        var blocks = DocumentTranslationEngine.splitIntoBlocks(md, maxChunkChars: 500)
        XCTAssertEqual(blocks.count, 3)
        XCTAssertEqual(blocks[0].kind, .prose)
        XCTAssertEqual(blocks[1].kind, .codeFence)
        XCTAssertEqual(blocks[2].kind, .prose)

        blocks[0].translatedText = "# 标题\n\n第一段文档。"
        blocks[2].translatedText = "第二段。"
        let bilingual = DocumentTranslationEngine.renderOutput(blocks: blocks, bilingual: true)
        XCTAssertTrue(bilingual.contains("First paragraph"))
        XCTAssertTrue(bilingual.contains("第一段文档"))
        XCTAssertTrue(bilingual.contains("let apiKey = \"keep-code-untouched\""))

        let translatedOnly = DocumentTranslationEngine.renderOutput(blocks: blocks, bilingual: false)
        XCTAssertFalse(translatedOnly.contains("First paragraph"))
        XCTAssertTrue(translatedOnly.contains("let apiKey = \"keep-code-untouched\""))

        // Regression: multiline bilingual quote prefixing and unspaced huge paragraph termination
        XCTAssertTrue(bilingual.contains("> # 标题\n> \n> 第一段文档。"))
        let unspaced = String(repeating: "A", count: 2500)
        let splitBig = DocumentTranslationEngine.splitIntoBlocks(unspaced, maxChunkChars: 1000)
        XCTAssertGreaterThanOrEqual(splitBig.count, 3)
        XCTAssertEqual(splitBig.map(\.originalText).joined(), unspaced)
    }
}
