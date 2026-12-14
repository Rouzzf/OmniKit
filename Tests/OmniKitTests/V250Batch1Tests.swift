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
        try "3.12.2\n3.11.9\n".write(to: tempHome.appendingPathComponent(".pyenv/version"), atomically: true, encoding: .utf8)
        let rustupDir = tempHome.appendingPathComponent(".rustup/toolchains/stable-aarch64-apple-darwin", isDirectory: true)
        try fm.createDirectory(at: rustupDir, withIntermediateDirectories: true)
        try "default_toolchain = \"stable-aarch64-apple-darwin\" # comment\n".write(
            to: tempHome.appendingPathComponent(".rustup/settings.toml"),
            atomically: true,
            encoding: .utf8
        )

        let toolchains = DevEnvironmentManagerEngine.scanToolchains(homeDirectory: tempHome, env: [:])
        let nvm = try XCTUnwrap(toolchains.first(where: { $0.managerName == "nvm" }))
        XCTAssertEqual(nvm.activeVersion, "v20.11.0")
        XCTAssertTrue(nvm.installedVersions.contains("v22.2.0"))

        // Major-version nvm alias ("20") resolves v20.11.0 and NOT v2.0.0
        try fm.createDirectory(at: tempHome.appendingPathComponent(".nvm/versions/node/v2.0.0/bin", isDirectory: true), withIntermediateDirectories: true)
        try "20\n".write(to: tempHome.appendingPathComponent(".nvm/alias/default"), atomically: true, encoding: .utf8)
        let majorResolved = DevEnvironmentManagerEngine.scanToolchains(homeDirectory: tempHome, env: [:]).first(where: { $0.managerName == "nvm" })
        XCTAssertEqual(majorResolved?.activeVersion, "v20.11.0")

        // Multiline pyenv version selects first active entry; rustup strips # comments
        let pyenvInfo = try XCTUnwrap(toolchains.first(where: { $0.managerName == "pyenv" }))
        XCTAssertEqual(pyenvInfo.activeVersion, "3.12.2")
        let rustupInfo = try XCTUnwrap(toolchains.first(where: { $0.managerName == "rustup" }))
        XCTAssertEqual(rustupInfo.activeVersion, "stable-aarch64-apple-darwin")

        // Safe switch succeeds; traversal/flag/missing fail
        XCTAssertTrue(DevEnvironmentManagerEngine.switchDefaultVersion(managerName: "nvm", version: "v22.2.0", homeDirectory: tempHome).ok)
        let updatedAlias = try String(contentsOf: tempHome.appendingPathComponent(".nvm/alias/default"), encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        XCTAssertEqual(updatedAlias, "v22.2.0")

        XCTAssertTrue(DevEnvironmentManagerEngine.switchDefaultVersion(managerName: "pyenv", version: "3.12.2", homeDirectory: tempHome).ok)
        XCTAssertFalse(DevEnvironmentManagerEngine.switchDefaultVersion(managerName: "nvm", version: "../evil", homeDirectory: tempHome).ok)
        XCTAssertFalse(DevEnvironmentManagerEngine.switchDefaultVersion(managerName: "nvm", version: "-rf", homeDirectory: tempHome).ok)
        XCTAssertFalse(DevEnvironmentManagerEngine.switchDefaultVersion(managerName: "nvm", version: "v99.0.0", homeDirectory: tempHome).ok)

        // PATH Audit (duplicate trailing-slash normalization + directory named binary exclusion)
        let fakeBinParent = tempHome.appendingPathComponent("pathdir", isDirectory: true)
        let fakeGitDir = fakeBinParent.appendingPathComponent("git", isDirectory: true)
        try fm.createDirectory(at: fakeGitDir, withIntermediateDirectories: true)
        let audit = DevEnvironmentManagerEngine.auditPATH(
            "/opt/homebrew/bin:/usr/local/bin:/opt/homebrew/bin/:/missing/dir:\(fakeBinParent.path)",
            directoryExists: { $0 != "/missing/dir" },
            executableExists: { path in
                if path == fakeGitDir.path {
                    var isDir: ObjCBool = false
                    return fm.fileExists(atPath: path, isDirectory: &isDir) && !isDir.boolValue && fm.isExecutableFile(atPath: path)
                }
                return path == "/opt/homebrew/bin/node" || path == "/usr/local/bin/node"
            }
        )
        XCTAssertTrue(audit.issues.contains(where: { $0.kind == .duplicate && $0.entry == "/opt/homebrew/bin/" }))
        XCTAssertTrue(audit.issues.contains(where: { $0.kind == .missing && $0.entry == "/missing/dir" }))
        XCTAssertTrue(audit.issues.contains(where: { $0.kind == .shadowed && $0.entry == "node" }))
        XCTAssertFalse(audit.issues.contains(where: { $0.kind == .shadowed && $0.entry == "git" }))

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

        // Invalid: must start with input trigger; cannot pass image directly into translateText; cannot place trigger mid-chain
        XCTAssertNotNil(WorkflowPipelineEngine.validate(steps: []))
        XCTAssertNotNil(WorkflowPipelineEngine.validate(steps: [.translateText, .copyToClipboard]))
        XCTAssertNotNil(WorkflowPipelineEngine.validate(steps: [.captureScreenshot, .translateText]))
        XCTAssertNotNil(WorkflowPipelineEngine.validate(steps: [.readClipboard, .captureScreenshot, .copyToClipboard]))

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

        // Lossy decode: inject an unknown future step item into pipelines.json and verify valid items survive
        let jsonURL = dir.appendingPathComponent("pipelines.json")
        var rawArray = try JSONSerialization.jsonObject(with: Data(contentsOf: jsonURL)) as! [[String: Any]]
        rawArray.append([
            "id": UUID().uuidString,
            "name": "Future Workflow",
            "sfSymbol": "wand.and.stars",
            "steps": ["readClipboard", "futureUnknownStep"],
            "isBuiltIn": false
        ])
        let mutatedData = try JSONSerialization.data(withJSONObject: rawArray)
        try mutatedData.write(to: jsonURL, options: .atomic)
        let lossyReloaded = WorkflowPipelineStore(storageDirectory: dir)
        XCTAssertEqual(lossyReloaded.pipelines.count, 5)
        lossyReloaded.remove(id: custom.id)
        XCTAssertEqual(lossyReloaded.pipelines.count, 4)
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

        // Short generic English queries should NOT hijack exact app/tool matching
        XCTAssertTrue(CommandIntentRouter.matchNaturalLanguage(query: "git").isEmpty)
        XCTAssertTrue(CommandIntentRouter.matchNaturalLanguage(query: "text").isEmpty)
        XCTAssertTrue(CommandIntentRouter.matchNaturalLanguage(query: "mode").isEmpty)
        XCTAssertTrue(CommandIntentRouter.matchNaturalLanguage(query: "screen").isEmpty)

        // Exact phrase match achieves max score 260 even if an earlier phrase was substring-only
        let exactDark = CommandIntentRouter.matchNaturalLanguage(query: "dark mode")
        XCTAssertEqual(exactDark.first?.actionID, "cmd.sys.dark")
        XCTAssertEqual(exactDark.first?.score, 260)
    }
}
