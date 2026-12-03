import AppKit
import Foundation
import PDFKit
import XCTest
@testable import OmniKitCore

final class ScenarioExpansionTests: XCTestCase {
    func testHTTPClientEngineCurlParsingAndCodegen() throws {
        let curl = """
        curl -X POST 'https://api.omnikit.dev/v1/jobs' \\
          -H 'Authorization: Bearer tok_123' \\
          -H 'Content-Type: application/json' \\
          -d '{"task":"sync","count":3}'
        """
        let draft = try XCTUnwrap(HTTPClientEngine.parseCurlCommand(curl))
        XCTAssertEqual(draft.method, "POST")
        XCTAssertEqual(draft.url, "https://api.omnikit.dev/v1/jobs")
        XCTAssertTrue(draft.headersText.contains("Authorization: Bearer tok_123"))
        XCTAssertEqual(draft.body, "{\"task\":\"sync\",\"count\":3}")

        let swift = HTTPClientEngine.buildCodeSnippet(from: draft, language: .swift)
        XCTAssertTrue(swift.contains("URLRequest(url: url)"))
        XCTAssertTrue(swift.contains("request.httpMethod = \"POST\""))

        let py = HTTPClientEngine.buildCodeSnippet(from: draft, language: .python)
        XCTAssertTrue(py.contains("import requests"))
        XCTAssertTrue(py.contains("requests.request(\"POST\""))

        let js = HTTPClientEngine.buildCodeSnippet(from: draft, language: .javascript)
        XCTAssertTrue(js.contains("await fetch("))

        let go = HTTPClientEngine.buildCodeSnippet(from: draft, language: .go)
        XCTAssertTrue(go.contains("http.NewRequest(\"POST\""))
    }

    func testPDFToolsEngineMergeExtractAndPageRange() throws {
        let pages = try PDFToolsEngine.parsePageRange("1-3, 5, 2", pageCount: 6)
        XCTAssertEqual(pages, [1, 2, 3, 5, 2])
        XCTAssertThrowsError(try PDFToolsEngine.parsePageRange("1-9", pageCount: 4))

        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("omnikit_pdf_test_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let imgURL1 = tmpDir.appendingPathComponent("a.png")
        let imgURL2 = tmpDir.appendingPathComponent("b.png")
        try makeSolidPNG(color: .systemBlue).write(to: imgURL1)
        try makeSolidPNG(color: .systemGreen).write(to: imgURL2)

        let pdfA = tmpDir.appendingPathComponent("a.pdf")
        let pdfB = tmpDir.appendingPathComponent("b.pdf")
        XCTAssertEqual(try PDFToolsEngine.imagesToPDF(imageURLs: [imgURL1, imgURL2], outputURL: pdfA), 2)
        XCTAssertEqual(try PDFToolsEngine.imagesToPDF(imageURLs: [imgURL1], outputURL: pdfB), 1)

        let mergedURL = tmpDir.appendingPathComponent("merged.pdf")
        let totalMerged = try PDFToolsEngine.mergePDFs(urls: [pdfA, pdfB], outputURL: mergedURL)
        XCTAssertEqual(totalMerged, 3)

        let extractedURL = tmpDir.appendingPathComponent("extracted.pdf")
        let extractedCount = try PDFToolsEngine.extractPages(from: mergedURL, pageRange: "2-3", outputURL: extractedURL)
        XCTAssertEqual(extractedCount, 2)
        XCTAssertEqual(PDFToolsEngine.inspectPDF(url: extractedURL)?.pageCount, 2)
    }

    func testBatchRenameEnginePreviewApplySwapAndUndo() throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("omnikit_rename_test_\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: tmpDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let f1 = tmpDir.appendingPathComponent("Draft One.txt")
        let f2 = tmpDir.appendingPathComponent("Draft Two.txt")
        try "1".write(to: f1, atomically: true, encoding: .utf8)
        try "2".write(to: f2, atomically: true, encoding: .utf8)

        var rule = BatchRenameRule()
        rule.findText = "Draft "
        rule.replaceText = ""
        rule.caseMode = .snakeCase
        rule.addNumbering = true
        rule.numberStart = 1
        rule.numberPadding = 2

        let preview = BatchRenameEngine.preview(urls: [f1, f2], rule: rule)
        XCTAssertEqual(preview.map(\.newName), ["one_01.txt", "two_02.txt"])
        XCTAssertFalse(preview.contains { $0.hasCollision })

        let res = BatchRenameEngine.apply(items: preview)
        XCTAssertEqual(res.renamedCount, 2)
        XCTAssertTrue(FileManager.default.fileExists(atPath: tmpDir.appendingPathComponent("one_01.txt").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: f1.path))

        let undone = BatchRenameEngine.undo(journal: res.undoJournal)
        XCTAssertEqual(undone, 2)
        XCTAssertTrue(FileManager.default.fileExists(atPath: f1.path))
    }

    func testLANShareEngineHTTPMultipartAndSanitize() throws {
        XCTAssertEqual(LANShareEngine.sanitizeFileName("../../etc/passwd"), "passwd")

        let reqRaw = Data("GET /?pin=1234 HTTP/1.1\r\nHost: localhost\r\n\r\n".utf8)
        let req = try XCTUnwrap(LANShareEngine.parseHTTPRequest(reqRaw))
        XCTAssertEqual(req.method, "GET")
        XCTAssertEqual(req.path, "/")
        XCTAssertEqual(req.queryItems["pin"], "1234")

        let boundary = "----OmniKitBoundary"
        let multipartBody = Data((
            "--\(boundary)\r\n" +
            "Content-Disposition: form-data; name=\"files\"; filename=\"hello.txt\"\r\n" +
            "Content-Type: text/plain\r\n\r\n" +
            "Hello LAN Share!\r\n" +
            "--\(boundary)--\r\n"
        ).utf8)
        let uploaded = LANShareEngine.extractMultipartFiles(
            body: multipartBody,
            contentType: "multipart/form-data; boundary=\(boundary)"
        )
        XCTAssertEqual(uploaded.count, 1)
        XCTAssertEqual(uploaded[0].fileName, "hello.txt")
        XCTAssertEqual(String(data: uploaded[0].data, encoding: .utf8), "Hello LAN Share!")
    }

    func testLocalServicesParsers() {
        let brewOutput = """
        Name       Status  User   File
        redis      started demo ~/Library/LaunchAgents/homebrew.mxcl.redis.plist
        postgresql@16 stopped demo
        """
        let brew = LocalServicesEngine.parseBrewServicesList(brewOutput)
        XCTAssertEqual(brew.count, 2)
        XCTAssertEqual(brew[0].name, "redis")
        XCTAssertTrue(brew[0].isRunning)
        XCTAssertFalse(brew[1].isRunning)

        let dockerOutput = "a1b2c3d4e5f6\tmy-pg\tpostgres:16\tUp 2 hours\t0.0.0.0:5432->5432/tcp"
        let docker = LocalServicesEngine.parseDockerPSOutput(dockerOutput)
        XCTAssertEqual(docker.count, 1)
        XCTAssertEqual(docker[0].name, "my-pg")
        XCTAssertTrue(docker[0].isRunning)
        XCTAssertEqual(docker[0].ports, "0.0.0.0:5432->5432/tcp")
    }

    func testJSONPathAndCertificateOutputParser() throws {
        let sample = """
        {
          "services": [
            {"name": "gateway", "port": 8080, "ok": true},
            {"name": "auth", "port": 7001, "ok": false}
          ]
        }
        """
        let filtered = try DevToolsExtrasEngine.evaluateJSONPath(json: sample, path: "$.services[?(@.port>=8000)]")
        XCTAssertEqual(filtered.matchesCount, 1)
        XCTAssertTrue(filtered.formattedJSON.contains("\"gateway\""))

        let deepNames = try DevToolsExtrasEngine.evaluateJSONPath(json: sample, path: "$..name")
        XCTAssertEqual(deepNames.matchesCount, 2)
        XCTAssertTrue(deepNames.formattedJSON.contains("\"auth\""))

        let openSSLText = """
        subject=CN = example.com
        issuer=C = US, O = Let's Encrypt, CN = R10
        notBefore=Jan  1 00:00:00 2026 GMT
        notAfter=Dec 31 23:59:59 2030 GMT
        sha256 Fingerprint=AA:BB:CC:DD
        X509v3 Subject Alternative Name:
            DNS:example.com, DNS:*.example.com
        """
        let cert = DevToolsExtrasEngine.parseCertificateOpenSSLOutput(openSSLText, now: Date(timeIntervalSince1970: 1_767_225_600))
        XCTAssertEqual(cert.subject, "CN = example.com")
        XCTAssertFalse(cert.isExpired)
        XCTAssertEqual(cert.sanDomains, ["example.com", "*.example.com"])
        XCTAssertEqual(cert.sha256Fingerprint, "AA:BB:CC:DD")
    }

    func testConfigBackupAndScriptCommandEngine() throws {
        let backup = OmniKitConfigBackup(
            enabledModules: ["systemMonitor", "apiClient"],
            appearanceMode: "dark",
            showCPUInMenuBar: true,
            showGPUInMenuBar: true,
            showMemoryInMenuBar: false,
            showNetInMenuBar: false,
            showDiskIOInMenuBar: false,
            showBatteryInMenuBar: false,
            popoverTileIDs: ["screenshot", "apiClient"],
            hostsProfiles: [HostsProfile(name: "Local", content: "127.0.0.1 demo.test", isEnabled: true)],
            snippets: [SnippetItem(title: "Git", keyword: "gs", category: "Git", content: "git status")],
            scratchpadNotes: [ScratchpadNote(title: "Memo", content: "hi", accentHex: "#3B82F6")],
            rightClickConfig: RightClickHelperConfig()
        )
        let encoded = try ConfigBackupEngine.encode(backup)
        let decoded = try ConfigBackupEngine.decode(encoded)
        XCTAssertEqual(decoded.enabledModules, ["systemMonitor", "apiClient"])
        XCTAssertEqual(decoded.hostsProfiles.first?.name, "Local")

        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("omnikit_script_test_\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmpDir) }
        let scripts = ScriptCommandEngine.discoverScripts(in: tmpDir, seedSamplesIfEmpty: true)
        XCTAssertEqual(scripts.count, 2)
        XCTAssertTrue(scripts.contains { $0.title.contains("内网") || $0.title.contains("环境") })
    }

    private func makeSolidPNG(color: NSColor) -> Data {
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: 32,
            pixelsHigh: 32,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        )!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        color.setFill()
        NSRect(x: 0, y: 0, width: 32, height: 32).fill()
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .png, properties: [:])!
    }
}
