import Foundation
@testable import OmniKitCore
import XCTest

final class V300EcosystemAndGovernanceTests: XCTestCase {
    // MARK: - Git Dormancy / Zombie Project Detection

    func testReadLastGitCommitDaysAndZombieThreshold() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("OmniKitGitTest_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)

        // Non-git folder -> nil
        XCTAssertNil(DevEnvironmentCleanerEngine.readLastGitCommitDays(projectDir: tmp))

        // Git folder with reflog commit 45 days ago
        let logsDir = tmp.appendingPathComponent(".git/logs", isDirectory: true)
        try FileManager.default.createDirectory(at: logsDir, withIntermediateDirectories: true)
        let now = Date(timeIntervalSince1970: 1_790_000_000)
        let oldTS = Int(now.timeIntervalSince1970 - 45 * 86_400)
        let reflog = "0000000000000000000000000000000000000000 1111111111111111111111111111111111111111 Dev <dev@example.com> \(oldTS) +0800\tcommit (initial): init\n"
        try Data(reflog.utf8).write(to: logsDir.appendingPathComponent("HEAD"))

        let days = DevEnvironmentCleanerEngine.readLastGitCommitDays(projectDir: tmp, now: now)
        XCTAssertEqual(days, 45)

        let zombieItem = ProjectJunkItem(
            projectName: "OldApp",
            artifactKind: "Node (node_modules)",
            path: tmp.appendingPathComponent("node_modules"),
            sizeBytes: 1024,
            daysSinceModified: 5,
            gitDaysSinceCommit: days
        )
        XCTAssertTrue(zombieItem.isZombieProject)

        let activeItem = ProjectJunkItem(
            projectName: "NewApp",
            artifactKind: "Swift (.build)",
            path: tmp.appendingPathComponent(".build"),
            sizeBytes: 1024,
            daysSinceModified: 60,
            gitDaysSinceCommit: 2
        )
        XCTAssertFalse(activeItem.isZombieProject)
    }

    // MARK: - Community Extension Catalog

    func testBuiltInCatalogStagesThroughSecurityInspectionAndRejectsBadEntries() throws {
        let catalog = CommunityExtensionCatalogEngine.builtInCatalog
        XCTAssertGreaterThanOrEqual(catalog.count, 5)
        for listing in catalog {
            let staged = try CommunityExtensionCatalogEngine.stageForReview(listing)
            defer { try? FileManager.default.removeItem(at: staged.tempRoot) }
            XCTAssertEqual(staged.preview.id, listing.id)
            XCTAssertEqual(staged.preview.manifest.permissions, listing.permissions)
        }

        let badJSON = """
        [
          {
            "id": "bad.interp",
            "name": "Bad",
            "version": "1.0.0",
            "author": "x",
            "category": "Dev",
            "summary": "s",
            "trigger": "bad",
            "outputMode": "preview",
            "permissions": [],
            "entryScript": "run.sh",
            "interpreter": "/tmp/evil-shell",
            "scriptSource": "echo hi"
          },
          {
            "id": "bad.traversal",
            "name": "Bad2",
            "version": "1.0.0",
            "author": "x",
            "category": "Dev",
            "summary": "s",
            "trigger": "bad2",
            "outputMode": "preview",
            "permissions": [],
            "entryScript": "../escape.sh",
            "interpreter": "/bin/zsh",
            "scriptSource": "echo hi"
          }
        ]
        """
        let parsed = try CommunityExtensionCatalogEngine.parseCatalogJSON(Data(badJSON.utf8))
        XCTAssertTrue(parsed.isEmpty)
    }

    // MARK: - ProjectContextEngine

    func testProjectContextDiscoveryAndShellQuoting() throws {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("OmniKitProjTest_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tmp) }
        try FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)

        try Data("{\"scripts\":{\"dev\":\"vite\",\"build\":\"vite build\"}}".utf8)
            .write(to: tmp.appendingPathComponent("package.json"))
        try Data().write(to: tmp.appendingPathComponent("pnpm-lock.yaml"))
        try Data(".PHONY: all\nall:\n\techo ok\nlint:\n\techo lint\n".utf8)
            .write(to: tmp.appendingPathComponent("Makefile"))
        try Data("services:\n".utf8).write(to: tmp.appendingPathComponent("compose.yaml"))
        try Data("// swift-tools-version: 5.10\n".utf8).write(to: tmp.appendingPathComponent("Package.swift"))
        try Data("[package]\n".utf8).write(to: tmp.appendingPathComponent("Cargo.toml"))

        let cmds = ProjectContextEngine.discoverCommands(in: tmp, maxPerProject: 20)
        let titles = Set(cmds.map(\.title))
        XCTAssertTrue(titles.contains("pnpm run dev"))
        XCTAssertTrue(titles.contains("pnpm run build"))
        XCTAssertTrue(titles.contains("make all"))
        XCTAssertTrue(titles.contains("make lint"))
        XCTAssertTrue(titles.contains("docker compose up -d"))
        XCTAssertTrue(titles.contains("swift test"))
        XCTAssertTrue(titles.contains("cargo test"))

        XCTAssertEqual(ProjectContextEngine.shellQuoted("/Users/a b/c'd"), "'/Users/a b/c'\\''d'")
    }

    func testAuditRegressionsCatalogTraversalProjectControlCharsAndGitWorktree() throws {
        // 1. Catalog rejects traversal ID, manifest overwrite, ".", and empty interpreter
        let badCatalog = """
        [
          {"id":"../escape","name":"Bad","version":"1.0","author":"x","category":"dev","summary":"s","trigger":"b1","outputMode":"preview","permissions":[],"entryScript":"run.sh","interpreter":"/bin/zsh","scriptSource":"echo 1"},
          {"id":"good.id","name":"Bad","version":"1.0","author":"x","category":"dev","summary":"s","trigger":"b2","outputMode":"preview","permissions":[],"entryScript":"omnikit-extension.json","interpreter":"/bin/zsh","scriptSource":"{}"},
          {"id":"good.id2","name":"Bad","version":"1.0","author":"x","category":"dev","summary":"s","trigger":"b3","outputMode":"preview","permissions":[],"entryScript":".","interpreter":"/bin/zsh","scriptSource":"x"},
          {"id":"good.id3","name":"Bad","version":"1.0","author":"x","category":"dev","summary":"s","trigger":"b4","outputMode":"preview","permissions":[],"entryScript":"run.sh","interpreter":"","scriptSource":"x"}
        ]
        """
        XCTAssertTrue(try CommunityExtensionCatalogEngine.parseCatalogJSON(Data(badCatalog.utf8)).isEmpty)

        // 2. ProjectContextEngine rejects control chars & leading-dash Makefile targets, uses "--", and avoids same-basename ID collisions
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("OmniKitSecProj_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let webA = root.appendingPathComponent("a/web", isDirectory: true)
        let webB = root.appendingPathComponent("b/web", isDirectory: true)
        try FileManager.default.createDirectory(at: webA, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: webB, withIntermediateDirectories: true)
        try Data("{\"scripts\":{\"dev\":\"vite\",\"bad\\u0003cmd\":\"id\",\"bad\\nline\":\"id\"}}".utf8)
            .write(to: webA.appendingPathComponent("package.json"))
        try Data("{\"scripts\":{\"dev\":\"vite\"}}".utf8)
            .write(to: webB.appendingPathComponent("package.json"))
        try Data("-evil:\n\techo x\nsafe:\n\techo ok\n".utf8)
            .write(to: webA.appendingPathComponent("Makefile"))

        let cmdsA = ProjectContextEngine.discoverCommands(in: webA, maxPerProject: 20)
        let cmdsB = ProjectContextEngine.discoverCommands(in: webB, maxPerProject: 20)
        XCTAssertTrue(cmdsA.contains(where: { $0.title == "npm run dev" && $0.shellCommand == "npm run -- 'dev'" }))
        XCTAssertFalse(cmdsA.contains(where: { $0.title.contains("bad") }))
        XCTAssertTrue(cmdsA.contains(where: { $0.title == "make safe" && $0.shellCommand == "make -- 'safe'" }))
        XCTAssertFalse(cmdsA.contains(where: { $0.title == "make -evil" }))
        let devA = cmdsA.first(where: { $0.title == "npm run dev" })!
        let devB = cmdsB.first(where: { $0.title == "npm run dev" })!
        XCTAssertNotEqual(devA.id, devB.id)

        // 3. Git worktree .git file resolution & non-finite timestamp rejection
        let wtDir = root.appendingPathComponent("worktree", isDirectory: true)
        let realGit = root.appendingPathComponent("realgit/worktrees/wt", isDirectory: true)
        try FileManager.default.createDirectory(at: wtDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: realGit.appendingPathComponent("logs", isDirectory: true), withIntermediateDirectories: true)
        try Data("gitdir: \(realGit.path)\n".utf8).write(to: wtDir.appendingPathComponent(".git"))
        let now = Date(timeIntervalSince1970: 1_790_000_000)
        let oldTS = Int(now.timeIntervalSince1970 - 12 * 86_400)
        try Data("0000 1111 Dev <d@e.com> \(oldTS) +0000\tcommit: ok\n".utf8)
            .write(to: realGit.appendingPathComponent("logs/HEAD"))
        XCTAssertEqual(DevEnvironmentCleanerEngine.readLastGitCommitDays(projectDir: wtDir, now: now), 12)

        // Non-finite timestamp ("inf") is rejected (returns nil when no fallback HEAD/index exists)
        try Data("0000 1111 Dev <d@e.com> inf +0000\tcommit: bad\n".utf8)
            .write(to: realGit.appendingPathComponent("logs/HEAD"))
        XCTAssertNil(DevEnvironmentCleanerEngine.readLastGitCommitDays(projectDir: wtDir, now: now))

        // With a fallback HEAD file present, safely falls back to its mtime
        try Data("ref: refs/heads/main\n".utf8).write(to: realGit.appendingPathComponent("HEAD"))
        let fallbackDays = DevEnvironmentCleanerEngine.readLastGitCommitDays(projectDir: wtDir, now: now)
        XCTAssertNotNil(fallbackDays)
    }
}
