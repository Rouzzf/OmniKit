import Foundation
import XCTest
@testable import OmniKitCore

final class V110ReleaseTests: XCTestCase {
    private func makeTempDir() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("OmniKitV110Tests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        addTeardownBlock {
            try? FileManager.default.removeItem(at: dir)
        }
        return dir
    }

    func testVersionMetadataMatchesV110() {
        XCTAssertEqual(OmniKitMetadata.defaultRepoSlug, "Rouzzf/OmniKit")
        XCTAssertEqual(OmniKitMetadata.version, "1.3.0")
    }

    func testSafeRelativeEntryScriptValidation() {
        XCTAssertTrue(ExtensionManifestEngine.isSafeRelativeEntryScript("run.sh"))
        XCTAssertTrue(ExtensionManifestEngine.isSafeRelativeEntryScript("scripts/main.py"))

        XCTAssertFalse(ExtensionManifestEngine.isSafeRelativeEntryScript(""))
        XCTAssertFalse(ExtensionManifestEngine.isSafeRelativeEntryScript("/bin/sh"))
        XCTAssertFalse(ExtensionManifestEngine.isSafeRelativeEntryScript("~/evil.sh"))
        XCTAssertFalse(ExtensionManifestEngine.isSafeRelativeEntryScript("../escape.sh"))
        XCTAssertFalse(ExtensionManifestEngine.isSafeRelativeEntryScript("sub/../escape.sh"))
        XCTAssertFalse(ExtensionManifestEngine.isSafeRelativeEntryScript("sub\\win.bat"))
    }

    func testParseManifestRejectsInvalidAndUnsafeManifests() throws {
        let validJSON = """
        {
          "id": "hello-world",
          "name": "Hello World",
          "version": "1.1.0",
          "description": "Prints greeting",
          "entryScript": "run.sh",
          "interpreter": "/bin/bash",
          "trigger": "hello",
          "keywords": ["hi"],
          "outputMode": "preview"
        }
        """.data(using: .utf8)!
        let parsed = try ExtensionManifestEngine.parseManifest(from: validJSON)
        XCTAssertEqual(parsed.id, "hello-world")
        XCTAssertEqual(parsed.trigger, "hello")
        XCTAssertEqual(parsed.outputMode, .preview)

        let unsafeJSON = """
        {
          "id": "bad-ext",
          "name": "Bad Ext",
          "description": "Escape path",
          "entryScript": "../../etc/passwd"
        }
        """.data(using: .utf8)!
        XCTAssertThrowsError(try ExtensionManifestEngine.parseManifest(from: unsafeJSON)) { err in
            XCTAssertEqual(err as? ExtensionManifestError, .unsafeEntryScript("../../etc/passwd"))
        }

        let emptyIDJSON = """
        {
          "id": " ",
          "name": "No ID",
          "description": "Invalid",
          "entryScript": "run.sh"
        }
        """.data(using: .utf8)!
        XCTAssertThrowsError(try ExtensionManifestEngine.parseManifest(from: emptyIDJSON))
    }

    func testDiscoverSeedsDefaultExamplesWhenDirectoryEmpty() throws {
        let root = try makeTempDir()
        let firstLoad = ExtensionManifestEngine.discoverExtensions(
            in: root,
            disabledIDs: ["port-health-check"],
            seedExamplesIfEmpty: true
        )
        let ids = Set(firstLoad.map(\.id))
        XCTAssertTrue(ids.isSuperset(of: ["git-repo-pulse", "port-health-check", "url-slugify"]))

        let disabledExt = firstLoad.first(where: { $0.id == "port-health-check" })
        XCTAssertEqual(disabledExt?.isEnabled, false)
        let enabledExt = firstLoad.first(where: { $0.id == "url-slugify" })
        XCTAssertEqual(enabledExt?.isEnabled, true)
    }

    func testInstallRunAndUninstallExtensionLifecycle() throws {
        let srcDir = try makeTempDir()
        let rootDir = try makeTempDir()

        let manifestJSON = """
        {
          "id": "echo-arg-ext",
          "name": "Echo Arg",
          "version": "1.0.0",
          "author": "OmniKit Test",
          "description": "Echoes argument",
          "entryScript": "run.sh",
          "interpreter": "/bin/sh",
          "trigger": "echoarg",
          "outputMode": "clipboard"
        }
        """
        let script = """
        #!/bin/sh
        echo "ARG=$OMNIKIT_ARG|$1"
        """
        try manifestJSON.write(to: srcDir.appendingPathComponent("omnikit-extension.json"), atomically: true, encoding: .utf8)
        try script.write(to: srcDir.appendingPathComponent("run.sh"), atomically: true, encoding: .utf8)

        let installed = try ExtensionManifestEngine.installExtension(from: srcDir, into: rootDir)
        XCTAssertEqual(installed.id, "echo-arg-ext")
        XCTAssertTrue(installed.scriptSourcePreview.contains("OMNIKIT_ARG"))

        let result = ExtensionManifestEngine.runExtension(installed, argument: "v1.1.0-test")
        XCTAssertEqual(result.exitCode, 0)
        XCTAssertEqual(result.stdout, "ARG=v1.1.0-test|v1.1.0-test")
        XCTAssertEqual(result.outputMode, .clipboard)

        try ExtensionManifestEngine.uninstallExtension(id: "echo-arg-ext", in: rootDir)
        let after = ExtensionManifestEngine.discoverExtensions(in: rootDir, seedExamplesIfEmpty: false)
        XCTAssertTrue(after.isEmpty)
    }

    func testShippedRepoExampleExtensionsValidateCleanly() throws {
        let testFileURL = URL(fileURLWithPath: #filePath)
        let repoRoot = testFileURL
            .deletingLastPathComponent() // OmniKitTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // Repo Root
        let examplesDir = repoRoot.appendingPathComponent("examples/extensions", isDirectory: true)
        guard FileManager.default.fileExists(atPath: examplesDir.path) else {
            XCTFail("Expected examples/extensions directory at \(examplesDir.path)")
            return
        }

        let loaded = ExtensionManifestEngine.discoverExtensions(in: examplesDir, seedExamplesIfEmpty: false)
        XCTAssertTrue(Set(loaded.map(\.id)).isSuperset(of: ["git-repo-pulse", "port-health-check", "url-slugify"]))

        if let slugify = loaded.first(where: { $0.id == "url-slugify" }) {
            let run = ExtensionManifestEngine.runExtension(slugify, argument: "Hello OmniKit v1.1 Release!")
            XCTAssertEqual(run.exitCode, 0)
            XCTAssertEqual(run.stdout, "hello-omnikit-v1-1-release")
            XCTAssertEqual(run.outputMode, .clipboard)
        } else {
            XCTFail("Missing url-slugify example extension")
        }
    }

    func testBilingualLocalizationAndCalendarCountdownHelpers() {
        XCTAssertEqual(OmniL10n.appearanceTitle("dark", lang: .zhHans), "深色")
        XCTAssertEqual(OmniL10n.appearanceTitle("dark", lang: .en), "Dark")
        XCTAssertEqual(OmniL10n.appearanceTitle("system", lang: .en), "System")

        XCTAssertEqual(OmniL10n.recordingFormatTitle(.mp4, lang: .en), "MP4 Video")
        XCTAssertEqual(OmniL10n.recordingFormatTitle(.gif, lang: .en), "GIF")

        XCTAssertEqual(
            OmniL10n.standaloneTitle(key: "miniCalendar", fallbackZh: "极简日历", lang: .en),
            "Mini Calendar & Meet"
        )
        XCTAssertEqual(
            OmniL10n.standaloneTitle(key: "miniCalendar", fallbackZh: "极简日历", lang: .zhHans),
            "极简日历"
        )

        let now = Date(timeIntervalSince1970: 1_700_000_000)
        XCTAssertEqual(
            CalendarMeetingEngine.relativeCountdownLabel(
                to: now.addingTimeInterval(25 * 60),
                now: now,
                lang: .en
            ),
            "in 25m"
        )
        XCTAssertEqual(
            CalendarMeetingEngine.relativeCountdownLabel(
                to: now.addingTimeInterval(90 * 60),
                now: now,
                lang: .en
            ),
            "in 1h 30m"
        )
        XCTAssertEqual(
            CalendarMeetingEngine.relativeCountdownLabel(
                to: now.addingTimeInterval(-60),
                endDate: now.addingTimeInterval(600),
                now: now,
                lang: .en
            ),
            "In progress"
        )
    }
}
