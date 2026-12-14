import Foundation
@testable import OmniKitCore
import XCTest

final class SecurityAndAuditRegressionTests: XCTestCase {
    // MARK: - 1. SafeProcessRunner

    func testSafeProcessRunnerTimeoutAndTruncationCaps() {
        let fast = SafeProcessRunner.run(
            executable: "/bin/echo",
            arguments: ["hello-omnikit"],
            timeoutSeconds: 2.0,
            maxOutputBytes: 4096
        )
        XCTAssertFalse(fast.timedOut)
        XCTAssertEqual(fast.exitCode, 0)
        XCTAssertTrue(fast.stdoutString.contains("hello-omnikit"))

        let slow = SafeProcessRunner.run(
            executable: "/bin/sleep",
            arguments: ["5"],
            timeoutSeconds: 0.25,
            maxOutputBytes: 4096
        )
        XCTAssertTrue(slow.timedOut)
    }

    // MARK: - 2. LANShareEngine

    func testLANShareEngineGuardsMalformedMultipartHeadersAndHTML() {
        // Malformed body with <2 bytes before closing boundary (no \r\n) must not trap on range inversion
        let boundary = "----OmniBoundary"
        let malformed = Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"a.txt\"\r\n\r\nx--\(boundary)--".utf8)
        let files = LANShareEngine.extractMultipartFiles(body: malformed, contentType: "multipart/form-data; boundary=\(boundary)")
        XCTAssertEqual(files.first?.data, Data("x".utf8))

        // Path traversal / control character / CRLF neutralization
        XCTAssertFalse(LANShareEngine.sanitizeFileName("../../etc/passwd\r\nEvil: 1").contains("/"))
        XCTAssertFalse(LANShareEngine.sanitizeFileName("../../etc/passwd\r\nEvil: 1").contains("\r"))

        // CRLF header injection guard in HTTP response builder (no injected header lines starting after \r\n)
        let resp = LANShareEngine.buildHTTPResponse(
            status: 200,
            statusText: "OK\r\nX-Injected: bad",
            contentType: "text/plain\r\nSet-Cookie: pwn=1",
            extraHeaders: [("X-Custom", "ok\r\nEvil: header")],
            body: Data("ok".utf8)
        )
        let text = String(decoding: resp, as: UTF8.self)
        XCTAssertFalse(text.contains("\r\nX-Injected:"))
        XCTAssertFalse(text.contains("\r\nSet-Cookie:"))
        XCTAssertFalse(text.contains("\r\nEvil:"))
    }

    // MARK: - 3. ExtensionManifestEngine

    func testExtensionManifestEngineAllowlistAndSymlinkContainment() throws {
        XCTAssertTrue(ExtensionManifestEngine.isAllowedInterpreter("/bin/zsh"))
        XCTAssertTrue(ExtensionManifestEngine.isAllowedInterpreter("/usr/bin/python3"))
        XCTAssertFalse(ExtensionManifestEngine.isAllowedInterpreter("/tmp/evil-sh"))
        XCTAssertFalse(ExtensionManifestEngine.isAllowedInterpreter("/bin/zsh -c evil"))

        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("OmniKitExtTest_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)

        let escapedExt = tmp.appendingPathComponent("bad-ext", isDirectory: true)
        try FileManager.default.createDirectory(at: escapedExt, withIntermediateDirectories: true)
        let manifest = """
        {
          "id": "bad.ext",
          "name": "Bad",
          "version": "1.0.0",
          "author": "Tester",
          "description": "Test",
          "trigger": "bad",
          "entryScript": "run.sh",
          "permissions": []
        }
        """
        try Data(manifest.utf8).write(to: escapedExt.appendingPathComponent("omnikit-extension.json"))
        try FileManager.default.createSymbolicLink(
            at: escapedExt.appendingPathComponent("run.sh"),
            withDestinationURL: URL(fileURLWithPath: "/etc/hosts")
        )

        XCTAssertThrowsError(try ExtensionManifestEngine.inspectExtensionFolder(at: escapedExt))
    }

    // MARK: - 4. ArchivePeekEngine

    func testArchivePeekStrictParsingAndBracketEscaping() throws {
        let url = URL(fileURLWithPath: "/tmp/backup[1].zip")
        let arg = ArchivePeekEngine.infoZipArchiveArgument(for: url)
        XCTAssertTrue(arg.contains("[[]1]"))

        XCTAssertThrowsError(try ArchivePeekEngine.parseZipInfoOutputStrict("garbage non-zipinfo line\n"))
    }

    // MARK: - 5. ClipboardIntentDetector

    func testClipboardIntentDetectorNoInt64MinTrapOrDeepRecursion() {
        let minInt = String(Int64.min)
        _ = ClipboardIntentDetector.detect(from: minInt)

        let deepParens = String(repeating: "(", count: 220) + "1+2" + String(repeating: ")", count: 220)
        _ = ClipboardIntentDetector.detect(from: deepParens)
    }

    // MARK: - 6. LocalServicesEngine

    func testLocalServicesEngineValidation() {
        XCTAssertTrue(LocalServicesEngine.isValidServiceName("postgresql@16"))
        XCTAssertFalse(LocalServicesEngine.isValidServiceName("--help"))
        XCTAssertFalse(LocalServicesEngine.isValidServiceName("nginx; rm -rf /"))

        let bogus = LocalManagedService(
            id: "bad",
            name: "--bad",
            provider: .homebrew,
            status: "stopped",
            isRunning: false,
            detail: "",
            ports: ""
        )
        let res = LocalServicesEngine.controlService(bogus, action: "start")
        XCTAssertFalse(res.ok)
    }

    // MARK: - 7. BatchRenameEngine

    func testBatchRenameRejectsDotSegmentsAndControlChars() {
        let noExt = URL(fileURLWithPath: "/tmp/sample")
        let dotRule = BatchRenameRule(findText: "sample", replaceText: "..", customExtension: "")
        XCTAssertNotNil(BatchRenameEngine.preview(urls: [noExt], rule: dotRule).first?.errorMessage)

        let withExt = URL(fileURLWithPath: "/tmp/sample.txt")
        let slashRule = BatchRenameRule(findText: "sample", replaceText: "bad/name", customExtension: "")
        XCTAssertNotNil(BatchRenameEngine.preview(urls: [withExt], rule: slashRule).first?.errorMessage)

        let ctrlRule = BatchRenameRule(findText: "sample", replaceText: "bad\u{0007}name", customExtension: "")
        XCTAssertNotNil(BatchRenameEngine.preview(urls: [withExt], rule: ctrlRule).first?.errorMessage)
    }

    // MARK: - 8. ScratchpadStore

    func testScratchpadStoreBacksUpCorruptJSON() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("OmniKitScratch_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let padFile = dir.appendingPathComponent("scratchpad.json")
        try Data("{corrupt json".utf8).write(to: padFile)

        let store = ScratchpadStore(storageDirectory: dir)
        XCTAssertFalse(store.notes.isEmpty)
        let backupURL = dir.appendingPathComponent("scratchpad.corrupt.json")
        XCTAssertTrue(FileManager.default.fileExists(atPath: backupURL.path))
    }

    // MARK: - 9. AppUpdaterEngine

    func testAppUpdaterEngineSemverPrereleaseComparison() {
        XCTAssertEqual(AppUpdaterEngine.compareVersions("2.6.0-beta.1", "2.6.0"), .orderedAscending)
        XCTAssertEqual(AppUpdaterEngine.compareVersions("2.6.0", "2.6.0-beta.1"), .orderedDescending)
        XCTAssertEqual(AppUpdaterEngine.compareVersions("2.6.0", "2.6.0"), .orderedSame)
    }

    // MARK: - 10. JSONModelGenerator

    func testJSONModelGeneratorDeduplicatesCodingKeys() throws {
        let sample = """
        {
          "user-name": "Alice",
          "user_name": "Bob"
        }
        """
        let output = try JSONModelGenerator.generate(from: sample, rootName: "Profile", target: .swiftCodable)
        // Ensures CodingKeys doesn't emit duplicate raw Swift identifiers or duplicate cases
        let caseLines = output.components(separatedBy: .newlines).filter { $0.contains("case userName") || $0.contains("case userName2") }
        XCTAssertLessThanOrEqual(caseLines.count, 2)
        let keys = Set(output.components(separatedBy: .newlines).filter { $0.trimmingCharacters(in: .whitespaces).hasPrefix("case ") })
        let totalCaseLines = output.components(separatedBy: .newlines).filter { $0.trimmingCharacters(in: .whitespaces).hasPrefix("case ") }
        XCTAssertEqual(keys.count, totalCaseLines.count)
    }

    // MARK: - 11. AIAssistantEngine

    func testAIAssistantMessageBackwardsCompatibleDecodingAndReasoning() throws {
        let legacyJSON = """
        {
          "id": "11111111-1111-1111-1111-111111111111",
          "role": "assistant",
          "content": "Done",
          "hasImageAttachment": false,
          "createdAt": "2026-01-01T00:00:00Z"
        }
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let decoded = try decoder.decode(AIConversationMessage.self, from: Data(legacyJSON.utf8))
        XCTAssertEqual(decoded.content, "Done")
        XCTAssertNil(decoded.reasoning)
        XCTAssertNil(decoded.imageThumbnailBase64)
    }

    // MARK: - 12. NetworkConnectionEntry Geo/Route Localization

    func testLocalizeRouteLabelTranslatesCanonicalGeoFallbacks() {
        XCTAssertEqual(NetworkConnectionEntry.localizeRouteLabel("🌐 公网外连", lang: .en), "🌐 Public Internet")
        XCTAssertEqual(NetworkConnectionEntry.localizeRouteLabel("🏠 本机回环", lang: .en), "🏠 Loopback")
        XCTAssertEqual(NetworkConnectionEntry.localizeRouteLabel("🏢 局域网内网", lang: .en), "🏢 Local Network (LAN)")
        XCTAssertEqual(NetworkConnectionEntry.localizeRouteLabel("🛡️ 虚拟隧道 (TUN)", lang: .en), "🛡️ Virtual Tunnel (TUN)")
    }
}
