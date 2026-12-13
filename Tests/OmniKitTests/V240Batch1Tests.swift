import XCTest
@testable import OmniKitCore

final class V240Batch1Tests: XCTestCase {
    func testTranslationGlossaryStorePersistencePromptAndMasking() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("omnikit-glossary-\(UUID().uuidString)", isDirectory: true)
        let nestedDir = tempDir.appendingPathComponent("nested", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = TranslationGlossaryStore(storageDirectory: nestedDir)
        XCTAssertNotNil(store.addOrUpdate(sourceTerm: "OmniKit", targetTerm: "OmniKit"))
        XCTAssertNotNil(store.addOrUpdate(sourceTerm: "Drop Shelf", targetTerm: "文件中转站"))
        XCTAssertNil(store.addOrUpdate(sourceTerm: "   ", targetTerm: "bad"))

        // Reload verifies persistence
        let reloaded = TranslationGlossaryStore(storageDirectory: nestedDir)
        XCTAssertEqual(reloaded.entries.count, 2)

        let sample = "Drag files into OmniKit Drop Shelf to share."
        let prompt = try XCTUnwrap(reloaded.promptInstruction(for: sample))
        XCTAssertTrue(prompt.contains("\"Drop Shelf\" -> \"文件中转站\""))
        XCTAssertTrue(prompt.contains("\"OmniKit\" -> \"OmniKit\""))

        let protected = reloaded.protectTerms(in: sample)
        XCTAssertFalse(protected.maskedText.contains("Drop Shelf"))
        let restored = reloaded.restoreTerms(
            in: protected.maskedText.replacingOccurrences(of: "OMNIGLOSS", with: "omnigloss"),
            replacements: protected.replacements
        )
        XCTAssertTrue(restored.contains("OmniKit"))
        XCTAssertTrue(restored.contains("文件中转站"))
    }

    func testBrewManagerEngineParsesInstalledJSONLeavesAndOutdated() throws {
        let leavesRaw = """
        homebrew/core/ripgrep
        jq
        """
        let leaves = BrewManagerEngine.parseLeavesOutput(leavesRaw)
        XCTAssertEqual(leaves, ["ripgrep", "jq"])

        let outdatedJSON = """
        {
          "formulae": [
            { "name": "ripgrep", "current_version": "14.1.1" }
          ],
          "casks": [
            { "name": "raycast", "current_version": "1.88.0" }
          ]
        }
        """
        let outdatedMap = BrewManagerEngine.parseOutdatedMap(Data(outdatedJSON.utf8))
        XCTAssertEqual(outdatedMap["formula:ripgrep"], "14.1.1")
        XCTAssertEqual(outdatedMap["cask:raycast"], "1.88.0")

        let installedJSON = """
        {
          "formulae": [
            {
              "name": "ripgrep",
              "full_name": "ripgrep",
              "desc": "Fast line search tool",
              "homepage": "https://example.org",
              "versions": { "stable": "14.1.1" },
              "installed": [{ "version": "14.0.0" }],
              "outdated": true,
              "pinned": false,
              "dependencies": ["pcre2"]
            },
            {
              "name": "pcre2",
              "full_name": "pcre2",
              "desc": "Perl regex library",
              "versions": { "stable": "10.44" },
              "installed": [{ "version": "10.44" }],
              "outdated": false,
              "pinned": true,
              "dependencies": []
            }
          ],
          "casks": [
            {
              "token": "raycast",
              "name": ["Raycast"],
              "desc": "Spotlight replacement",
              "version": "1.88.0",
              "installed": "1.87.0",
              "outdated": true
            }
          ]
        }
        """
        let items = BrewManagerEngine.parseInstalledJSON(
            Data(installedJSON.utf8),
            leaves: leaves,
            outdatedMap: outdatedMap
        )
        XCTAssertEqual(items.count, 3)
        let rg = try XCTUnwrap(items.first(where: { $0.id == "formula:ripgrep" }))
        XCTAssertTrue(rg.isLeaf)
        XCTAssertTrue(rg.isOutdated)
        XCTAssertEqual(rg.latestVersion, "14.1.1")
        XCTAssertEqual(rg.dependencies, ["pcre2"])

        let pcre = try XCTUnwrap(items.first(where: { $0.id == "formula:pcre2" }))
        XCTAssertFalse(pcre.isLeaf)
        XCTAssertTrue(pcre.isPinned)

        let raycast = try XCTUnwrap(items.first(where: { $0.id == "cask:raycast" }))
        XCTAssertTrue(raycast.isCask)
        XCTAssertTrue(raycast.isOutdated)
        XCTAssertEqual(raycast.version, "1.87.0")
    }
}
