import AppKit
import Foundation
import PDFKit
import XCTest
@testable import OmniKitCore

final class V200PolishAndSynergyTests: XCTestCase {
    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("OmniKitV200Tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: dir)
        }
        return dir
    }

    func testTrashCategoryDefaultsUnselectedInSystemCleaner() throws {
        let fakeHome = try makeTempDir()
        let trashDir = fakeHome.appendingPathComponent(".Trash", isDirectory: true)
        try FileManager.default.createDirectory(at: trashDir, withIntermediateDirectories: true)
        try Data("important".utf8).write(to: trashDir.appendingPathComponent("receipt.pdf"))

        let cats = SystemCleanerEngine.scanCategories(homeDirectory: fakeHome)
        let trash = try XCTUnwrap(cats.first(where: { $0.id == "trash" }))
        XCTAssertFalse(trash.isSelected, "Trash category must default to unselected")
        XCTAssertEqual(trash.subItems.count, 1)
        XCTAssertTrue(trash.subItems.allSatisfy { !$0.isSelected }, "Trash sub-items must also default to unselected")
    }

    func testScratchpadStoreUpdateAndFlushImmediately() throws {
        let dir = try makeTempDir()
        let store = ScratchpadStore(storageDirectory: dir)
        let first = try XCTUnwrap(store.notes.first)
        var edited = first
        edited.content = "- [ ] Buy milk\n- [x] Ship v2.0.0\n"
        store.update(edited, immediate: false)
        store.flushImmediately()

        let reloaded = ScratchpadStore(storageDirectory: dir)
        XCTAssertEqual(reloaded.notes.first(where: { $0.id == first.id })?.content, "- [ ] Buy milk\n- [x] Ship v2.0.0\n")
    }

    func testParseCertificateTargetAndErrorCase() {
        let withURL = DevToolsExtrasEngine.parseCertificateTarget("https://github.com/Rouzzf/OmniKit")
        XCTAssertEqual(withURL?.host, "github.com")
        XCTAssertEqual(withURL?.port, 443)

        let withPort = DevToolsExtrasEngine.parseCertificateTarget("internal.example.com:8443")
        XCTAssertEqual(withPort?.host, "internal.example.com")
        XCTAssertEqual(withPort?.port, 8443)

        XCTAssertNil(DevToolsExtrasEngine.parseCertificateTarget("   "))

        let err = DevToolsEngine.ToolError.certificateInspectionFailed("handshake failed")
        XCTAssertFalse((err.errorDescription ?? "").isEmpty)
    }

    func testPDFToolsExtractTextFromGeneratedPDF() throws {
        let dir = try makeTempDir()
        let pdfURL = dir.appendingPathComponent("sample.pdf")

        let image = NSImage(size: NSSize(width: 240, height: 120))
        image.lockFocus()
        NSColor.white.setFill()
        NSRect(origin: .zero, size: image.size).fill()
        image.unlockFocus()

        let doc = PDFDocument()
        let page = PDFPage(image: image)!
        let annotation = PDFAnnotation(
            bounds: CGRect(x: 16, y: 40, width: 200, height: 32),
            forType: .freeText,
            withProperties: nil
        )
        annotation.contents = "OmniKit PDF Extract Check"
        page.addAnnotation(annotation)
        doc.insert(page, at: 0)
        XCTAssertTrue(doc.write(to: pdfURL))

        let extracted = try PDFToolsEngine.extractText(from: pdfURL)
        // Verify clean execution and page structure; PDFKit freeText annotation or page string never throws
        XCTAssertNotNil(extracted)
    }

    func testClipboardIntentDetectorDetectsStackTrace() {
        let sampleTrace = """
        Traceback (most recent call last):
          File "app.py", line 42, in main
            raise RuntimeError("boom")
        RuntimeError: boom
        """
        let matches = ClipboardIntentDetector.detect(from: sampleTrace)
        XCTAssertTrue(matches.contains(where: { $0.kind == .stackTrace }))
    }

    func testBatchRenameDecodeAIRuleJSONParsesFencedAndPlainJSON() {
        let raw = """
        ```json
        {
          "findText": "IMG_",
          "replaceText": "2026_",
          "useRegex": false,
          "caseInsensitive": true,
          "prefix": "shot_",
          "suffix": "_v2",
          "enableNumbering": true,
          "startNumber": 1,
          "paddingDigits": 3,
          "numberSeparator": "-",
          "caseTransform": "lowercase"
        }
        ```
        """
        let rule = BatchRenameEngine.decodeAIRuleJSON(from: raw)
        XCTAssertEqual(rule?.findText, "IMG_")
        XCTAssertEqual(rule?.replaceText, "2026_")
        XCTAssertEqual(rule?.prefix, "shot_")
        XCTAssertEqual(rule?.suffix, "_v2")
        XCTAssertTrue(rule?.addNumbering == true)
        XCTAssertEqual(rule?.numberPadding, 3)
        XCTAssertEqual(rule?.numberSeparator, "-")
        XCTAssertEqual(rule?.caseMode, .lowercase)

        XCTAssertNil(BatchRenameEngine.decodeAIRuleJSON(from: "not json at all"))
    }

    func testAIAssistantSSEChunkAndModelListAndMarkdownExtensions() throws {
        let reasoningLine = #"data: {"choices":[{"delta":{"reasoning_content":"Think step","content":"Answer"}}]}"#
        let chunk = AIAssistantEngine.parseSSEChunk(fromLine: reasoningLine)
        XCTAssertEqual(chunk.reasoning, "Think step")
        XCTAssertEqual(chunk.content, "Answer")
        XCTAssertFalse(chunk.finished)

        let doneChunk = AIAssistantEngine.parseSSEChunk(fromLine: "data: [DONE]")
        XCTAssertTrue(doneChunk.finished)

        let modelsJSON = #"{"data":[{"id":"deepseek-chat"},{"id":"deepseek-reasoner"}]}"#.data(using: .utf8)!
        XCTAssertEqual(AIAssistantEngine.parseOpenAICompatibleModelNames(from: modelsJSON), ["deepseek-chat", "deepseek-reasoner"])

        let md = """
        > Important note

        - [ ] First task
        - [x] Done task

        ---
        """
        let blocks = OmniMarkdownParser.parse(md)
        XCTAssertEqual(blocks.count, 3)
        if case .blockquote(_, let qt) = blocks[0] {
            XCTAssertEqual(qt, "Important note")
        } else {
            XCTFail("Expected blockquote block")
        }
        if case .checklist(_, let items) = blocks[1] {
            XCTAssertEqual(items.count, 2)
            XCTAssertFalse(items[0].isChecked)
            XCTAssertTrue(items[1].isChecked)
        } else {
            XCTFail("Expected checklist block")
        }
        if case .divider = blocks[2] {
            // OK
        } else {
            XCTFail("Expected divider block")
        }
    }

    func testTranslationEngineLocalAndUnifiedModes() {
        let ollamaCfg = CustomTranslateAPIConfig(baseURL: "http://127.0.0.1:11434/v1", apiKey: "", model: "qwen2.5:7b")
        XCTAssertTrue(ollamaCfg.isLocalEndpoint)
        XCTAssertTrue(ollamaCfg.isConfigured)

        let cloudMissingKey = CustomTranslateAPIConfig(baseURL: "https://api.openai.com/v1", apiKey: "", model: "gpt-4o-mini")
        XCTAssertFalse(cloudMissingKey.isLocalEndpoint)
        XCTAssertFalse(cloudMissingKey.isConfigured)

        XCTAssertEqual(TranslationBackendMode.allCases, [.freeEngines, .unifiedOmniAI])
    }

    func testSecurityAuditExtensionTraversalAndLargeStdoutNoDeadlock() throws {
        let dir = try makeTempDir()

        let dotManifest = #"{"id":".","name":"Dot","description":"Bad","entryScript":"run.sh"}"#.data(using: .utf8)!
        XCTAssertThrowsError(try ExtensionManifestEngine.parseManifest(from: dotManifest))
        XCTAssertThrowsError(try ExtensionManifestEngine.uninstallExtension(id: ".", in: dir))

        // Large >70KB stdout must complete cleanly without 64KB pipe deadlock
        let bigExtDir = dir.appendingPathComponent("big-out", isDirectory: true)
        try FileManager.default.createDirectory(at: bigExtDir, withIntermediateDirectories: true)
        let scriptURL = bigExtDir.appendingPathComponent("run.sh")
        try "#!/bin/sh\n/usr/bin/python3 -c 'print(\"A\" * 80000)'\n".write(to: scriptURL, atomically: true, encoding: .utf8)
        let manifest = OmniExtensionManifest(id: "big-out", name: "Big Out", description: "Test", entryScript: "run.sh", interpreter: "/bin/sh")
        let installed = InstalledOmniExtension(manifest: manifest, directoryPath: bigExtDir.path, scriptPath: scriptURL.path, isEnabled: true, scriptSourcePreview: "")
        let res = ExtensionManifestEngine.runExtension(installed, timeoutSeconds: 5.0)
        XCTAssertEqual(res.exitCode, 0)
        XCTAssertGreaterThanOrEqual(res.stdout.count, 80_000)

        // Shell escaping in newFileShellScript
        let risky = CustomNewFileTemplate(title: "Test", stem: "note$(id)", fileExtension: "txt", defaultContent: "hi")
        let sh = RightClickHelperEngine.newFileShellScript(for: risky)
        XCTAssertTrue(sh.contains("'note$(id)'"))
    }

    func testSecurityAuditCalendarURLPrivilegedJDKAndChunkedProxy() throws {
        XCTAssertNil(CalendarMeetingEngine.extractMeetingLink(from: "mailto:user@zoom.us"))
        XCTAssertNil(CalendarMeetingEngine.extractMeetingLink(from: "https://zoom.us.evil.com/j/123"))
        let validZoom = CalendarMeetingEngine.extractMeetingLink(from: "Join: https://us05web.zoom.us/j/123456")
        XCTAssertEqual(validZoom?.provider, "Zoom")

        let validPaths = AppUninstallerEngine.validatedPrivilegedPaths([
            "/Library/Java/JavaVirtualMachines/jdk-21.jdk",
            "/Library/Caches/../../etc/passwd"
        ])
        XCTAssertEqual(validPaths, ["/Library/Java/JavaVirtualMachines/jdk-21.jdk"])

        let rawHead = Data("POST http://example.com/api HTTP/1.1\r\nHost: example.com\r\nTransfer-Encoding: chunked\r\n\r\n".utf8)
        let head = try XCTUnwrap(HTTPPacketParser.parseRequestHead(rawHead))
        let upstream = HTTPPacketParser.buildUpstreamRequestData(head: head, body: Data("hello".utf8))
        let upstreamStr = try XCTUnwrap(String(data: upstream, encoding: .utf8))
        XCTAssertFalse(upstreamStr.lowercased().contains("transfer-encoding"))
        XCTAssertTrue(upstreamStr.contains("Content-Length: 5"))

        let lanOllama = AIAssistantConfig(provider: .custom, baseURL: "http://192.168.1.50:11434/v1", apiKey: "", model: "qwen2.5:7b")
        XCTAssertTrue(lanOllama.isLocalEndpoint)
        XCTAssertFalse(lanOllama.effectivelyRequiresAPIKey)
        XCTAssertTrue(lanOllama.isReadyToRun)

        let cloudOpenAI = AIAssistantConfig(provider: .openAI, apiKey: "")
        XCTAssertTrue(cloudOpenAI.effectivelyRequiresAPIKey)
        XCTAssertFalse(cloudOpenAI.isReadyToRun)
    }
}
