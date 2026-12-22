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
}
