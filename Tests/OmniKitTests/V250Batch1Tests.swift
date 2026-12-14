import XCTest
@testable import OmniKitCore

final class V250Batch1Tests: XCTestCase {
    func testDevEnvironmentManagerToolchainsSwitchPATHAuditSSHAndGitStore() throws {
        let fm = FileManager.default
        let tempHome = fm.temporaryDirectory.appendingPathComponent("omnikit-devenv-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: tempHome) }

        // Seed fake nvm & pyenv installations
        let nvmV20 = tempHome.appendingPathComponent(".nvm/versions/node/v20.11.0/bin", isDirectory: true)
        let nvmV22 = tempHome.appendingPathComponent(".nvm/versions/node/v22.2.0/bin", isDirectory: true)
        let py312 = tempHome.appendingPathComponent(".pyenv/versions/3.12.2/bin", isDirectory: true)
        try fm.createDirectory(at: nvmV20, withIntermediateDirectories: true)
        try fm.createDirectory(at: nvmV22, withIntermediateDirectories: true)
        try fm.createDirectory(at: tempHome.appendingPathComponent(".nvm/alias", isDirectory: true), withIntermediateDirectories: true)
        try fm.createDirectory(at: py312, withIntermediateDirectories: true)
        try "v20.11.0\n".write(to: tempHome.appendingPathComponent(".nvm/alias/default"), atomically: true, encoding: .utf8)

        let toolchains = DevEnvironmentManagerEngine.scanToolchains(homeDirectory: tempHome, env: [:])
        let nvm = try XCTUnwrap(toolchains.first(where: { $0.managerName == "nvm" }))
        XCTAssertEqual(nvm.activeVersion, "v20.11.0")
        XCTAssertTrue(nvm.installedVersions.contains("v22.2.0"))

        // Safe switch succeeds; traversal/flag/missing fail
        XCTAssertTrue(DevEnvironmentManagerEngine.switchDefaultVersion(managerName: "nvm", version: "v22.2.0", homeDirectory: tempHome).ok)
        let updatedAlias = try String(contentsOf: tempHome.appendingPathComponent(".nvm/alias/default"), encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        XCTAssertEqual(updatedAlias, "v22.2.0")

        XCTAssertTrue(DevEnvironmentManagerEngine.switchDefaultVersion(managerName: "pyenv", version: "3.12.2", homeDirectory: tempHome).ok)
        XCTAssertFalse(DevEnvironmentManagerEngine.switchDefaultVersion(managerName: "nvm", version: "../evil", homeDirectory: tempHome).ok)
        XCTAssertFalse(DevEnvironmentManagerEngine.switchDefaultVersion(managerName: "nvm", version: "-rf", homeDirectory: tempHome).ok)
        XCTAssertFalse(DevEnvironmentManagerEngine.switchDefaultVersion(managerName: "nvm", version: "v99.0.0", homeDirectory: tempHome).ok)

        // PATH Audit
        let audit = DevEnvironmentManagerEngine.auditPATH(
            "/opt/homebrew/bin:/usr/local/bin:/opt/homebrew/bin:/missing/dir",
            directoryExists: { $0 != "/missing/dir" },
            executableExists: { $0 == "/opt/homebrew/bin/node" || $0 == "/usr/local/bin/node" }
        )
        XCTAssertTrue(audit.issues.contains(where: { $0.kind == .duplicate && $0.entry == "/opt/homebrew/bin" }))
        XCTAssertTrue(audit.issues.contains(where: { $0.kind == .missing && $0.entry == "/missing/dir" }))
        XCTAssertTrue(audit.issues.contains(where: { $0.kind == .shadowed && $0.entry == "node" }))

        // SSH alias command quoting & safety
        XCTAssertEqual(DevEnvironmentManagerEngine.sshTerminalCommand(forAlias: "prod-web_01"), "ssh -- 'prod-web_01'")
        XCTAssertNil(DevEnvironmentManagerEngine.sshTerminalCommand(forAlias: "-oProxyCommand=id"))
        XCTAssertNil(DevEnvironmentManagerEngine.sshTerminalCommand(forAlias: "host;rm -rf /"))

        // Git identity store persistence
        let gitStore = GitIdentityStore(storageDirectory: tempHome.appendingPathComponent("store"))
        let work = try XCTUnwrap(gitStore.addOrUpdate(name: "Work", userName: "Alice", userEmail: "alice@corp.com"))
        let reloaded = GitIdentityStore(storageDirectory: tempHome.appendingPathComponent("store"))
        XCTAssertEqual(reloaded.profiles.first?.userEmail, "alice@corp.com")
        reloaded.remove(id: work.id)
        XCTAssertTrue(reloaded.profiles.isEmpty)
    }

    func testWorkflowPipelineValidationAndStorePersistence() throws {
        for builtin in WorkflowPipelineEngine.defaultPipelines {
            XCTAssertNil(WorkflowPipelineEngine.validate(steps: builtin.steps))
        }

        // Valid chain: Capture -> OCR -> Format JSON -> Copy
        XCTAssertNil(WorkflowPipelineEngine.validate(steps: [.captureScreenshot, .ocrImage, .formatJSON, .copyToClipboard]))

        // Invalid: must start with input trigger; cannot pass image directly into translateText
        XCTAssertNotNil(WorkflowPipelineEngine.validate(steps: []))
        XCTAssertNotNil(WorkflowPipelineEngine.validate(steps: [.translateText, .copyToClipboard]))
        XCTAssertNotNil(WorkflowPipelineEngine.validate(steps: [.captureScreenshot, .translateText]))

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("omnikit-wf-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = WorkflowPipelineStore(storageDirectory: dir)
        XCTAssertEqual(store.pipelines.count, 4)

        let custom = WorkflowPipeline(
            name: "Clipboard JSON Pretty",
            steps: [.readClipboard, .formatJSON, .copyToClipboard],
            isBuiltIn: false
        )
        XCTAssertTrue(store.addOrUpdate(custom))
        let reloaded = WorkflowPipelineStore(storageDirectory: dir)
        XCTAssertEqual(reloaded.pipelines.count, 5)
        reloaded.remove(id: custom.id)
        XCTAssertEqual(reloaded.pipelines.count, 4)
    }

    func testCommandIntentRouterNaturalLanguageAndContextualRecommendations() throws {
        let zhTranslate = CommandIntentRouter.matchNaturalLanguage(query: "把这段话翻成英文")
        XCTAssertEqual(zhTranslate.first?.actionID, "cmd.translateSelection")

        let ocrMatch = CommandIntentRouter.matchNaturalLanguage(query: "图片转文字")
        XCTAssertEqual(ocrMatch.first?.actionID, "cmd.ocr")

        let enClean = CommandIntentRouter.matchNaturalLanguage(query: "clean cache")
        XCTAssertEqual(enClean.first?.actionID, "module.systemCleaner")

        let devRecs = CommandIntentRouter.contextualRecommendations(
            frontmostBundleID: "com.apple.dt.Xcode",
            latestClipboardKind: .text,
            latestClipboardText: "Fatal error: Index out of range\nStack trace:\n0 libswiftCore"
        )
        XCTAssertTrue(devRecs.contains("cmd.aiAssistant"))
        XCTAssertTrue(devRecs.contains("cmd.devEnvHub"))

        let imgRecs = CommandIntentRouter.contextualRecommendations(
            frontmostBundleID: "com.apple.Safari",
            latestClipboardKind: .image,
            latestClipboardText: nil
        )
        XCTAssertEqual(imgRecs.first, "cmd.ocr")

        let urlRecs = CommandIntentRouter.contextualRecommendations(
            frontmostBundleID: "com.apple.Safari",
            latestClipboardKind: .url,
            latestClipboardText: nil
        )
        XCTAssertEqual(urlRecs.first, "tool.qrCode")

        let xcodeRecs = CommandIntentRouter.contextualRecommendations(
            frontmostBundleID: "com.apple.dt.Xcode",
            latestClipboardKind: nil,
            latestClipboardText: nil
        )
        XCTAssertTrue(xcodeRecs.contains("tool.json"))
    }
}
