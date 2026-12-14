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
        -rw-r--r--  0 user   staff     120 Dec 13 18:06 ./foo -> bar.txt
        lrwxr-xr-x  0 user   staff       0 Dec 13 18:07 ./sym -> /etc/passwd
        """
        let tarEntries = ArchivePeekEngine.parseTarVerboseOutput(tarOut)
        XCTAssertEqual(tarEntries.first?.path, "notes.md")
        XCTAssertEqual(tarEntries.first?.sizeBytes, 256)
        let arrowRegular = try XCTUnwrap(tarEntries.first(where: { $0.path == "foo -> bar.txt" }))
        XCTAssertFalse(arrowRegular.isSymbolicLink)
        let tarSymlink = try XCTUnwrap(tarEntries.first(where: { $0.path == "sym" }))
        XCTAssertTrue(tarSymlink.isSymbolicLink)

        // Python zipfile (`?rw-------` perms without S_IFREG) + wildcard archive filename `backup[1].zip`
        let pyZipOut = """
        Archive:  py.zip
        ?rw-------  2.0 unx       42 b-       30 defN 20261214.090000 pkg/mod.py
        1 file, 42 bytes uncompressed, 30 bytes compressed: 28.6%
        """
        let pyZipEntries = ArchivePeekEngine.parseZipInfoOutput(pyZipOut)
        XCTAssertEqual(pyZipEntries.count, 1)
        XCTAssertEqual(pyZipEntries.first?.path, "pkg/mod.py")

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

        // Place decoy `backup1.zip` next to `backup[1].zip` to verify Info-ZIP char-class escaping never globs
        let decoyZipURL = tempDir.appendingPathComponent("backup1.zip")
        let decoySrc = tempDir.appendingPathComponent("decoy_src", isDirectory: true)
        try fm.createDirectory(at: decoySrc, withIntermediateDirectories: true)
        try "WRONG DECOY".write(to: decoySrc.appendingPathComponent("decoy.txt"), atomically: true, encoding: .utf8)
        let decoyProc = Process()
        decoyProc.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        decoyProc.arguments = ["-c", "-k", "--norsrc", "--keepParent", decoySrc.path, decoyZipURL.path]
        try decoyProc.run()
        decoyProc.waitUntilExit()

        let bracketZipURL = tempDir.appendingPathComponent("backup[1].zip")
        try fm.copyItem(at: zipURL, to: bracketZipURL)
        let bracketListed = try ArchivePeekEngine.listEntries(archiveURL: bracketZipURL).get()
        XCTAssertFalse(bracketListed.contains(where: { $0.fileName == "decoy.txt" }))
        let bracketEntry = try XCTUnwrap(bracketListed.first(where: { $0.fileName == "hello.md" }))
        let bracketData = try ArchivePeekEngine.readEntryData(archiveURL: bracketZipURL, entryPath: bracketEntry.path).get()
        XCTAssertEqual(String(data: bracketData, encoding: .utf8), "# Hello ArchivePeek\nLine 2")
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

        // Zip Bomb entry-count cap (> 500 entries rejected prior to ditto extraction)
        let bombZip = tempDir.appendingPathComponent("bomb.omnikitext")
        let pyBomb = Process()
        pyBomb.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
        pyBomb.arguments = [
            "-c",
            "import zipfile, sys; z = zipfile.ZipFile(sys.argv[1], 'w'); [z.writestr(f'f{i}.txt', 'x') for i in range(505)]; z.close()",
            bombZip.path
        ]
        try pyBomb.run()
        pyBomb.waitUntilExit()
        XCTAssertThrowsError(try ExtensionManifestEngine.inspectExtensionArchive(at: bombZip))
    }

    func testDiagnosticBundleRedactionAndDocumentTranslationEngine() throws {
        let redacted = DiagnosticBundleEngine.redactSensitiveText(
            "Home=/Users/alice/Secrets Alt=/users/Bob/work key=sk-abc1234567890 gh=github_pat_1234567890abcdefghij aws=ASIA1234567890ABCDEF proxy=http://alice:supersecret@127.0.0.1:7890 jwt=eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxMjM0NTY3OCJ9.SflKxwRJSMeKKF2QT4fwpMeJf36POk6yJV_adQssw5c Bearer topsecret+token/99== -----BEGIN PRIVATE KEY-----\nMIIEvQIBADANBg\n-----END PRIVATE KEY-----",
            homePath: "/Users/alice/"
        )
        XCTAssertFalse(redacted.contains("/Users/alice"))
        XCTAssertFalse(redacted.contains("/users/Bob"))
        XCTAssertFalse(redacted.contains("sk-abc1234567890"))
        XCTAssertFalse(redacted.contains("github_pat_1234567890abcdefghij"))
        XCTAssertFalse(redacted.contains("ASIA1234567890ABCDEF"))
        XCTAssertFalse(redacted.contains("supersecret"))
        XCTAssertFalse(redacted.contains("SflKxwRJSMeKKF2QT4fwpMeJf36POk6yJV_adQssw5c"))
        XCTAssertFalse(redacted.contains("topsecret+token/99=="))
        XCTAssertFalse(redacted.contains("MIIEvQIBADANBg"))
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

        // Regression: multiline bilingual quote prefixing, CRLF normalization, 4-backtick & ~~~ fences, whitespace blank lines, and CJK splitting
        XCTAssertTrue(bilingual.contains("> # 标题\n> \n> 第一段文档。"))
        let complexMd = """
        第一句中文内容很长需要按句号切分。这里还有第二句。\n   \n第二段。\n
        ````markdown
        ```swift
        let nested = true
        ```
        ````

        ~~~python
        print("tilde fence")
        ~~~

        After tilde paragraph.
        """
        var complexBlocks = DocumentTranslationEngine.splitIntoBlocks(complexMd, maxChunkChars: 1200)
        XCTAssertEqual(complexBlocks.filter { $0.kind == .codeFence }.count, 2)
        XCTAssertEqual(complexBlocks.last?.kind, .prose)
        XCTAssertEqual(complexBlocks.last?.originalText, "After tilde paragraph.")
        complexBlocks[0].translatedText = "Line 1\r\nLine 2"
        let crlfOut = DocumentTranslationEngine.renderOutput(blocks: complexBlocks, bilingual: true)
        XCTAssertFalse(crlfOut.contains("\r"))
        XCTAssertTrue(crlfOut.contains("> Line 1\n> Line 2"))

        let unspaced = String(repeating: "A", count: 2500)
        let splitBig = DocumentTranslationEngine.splitIntoBlocks(unspaced, maxChunkChars: 1000)
        XCTAssertGreaterThanOrEqual(splitBig.count, 3)
        XCTAssertEqual(splitBig.map(\.originalText).joined(), unspaced)
    }
}
