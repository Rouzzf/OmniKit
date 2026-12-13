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

    func testTranslationGlossarySinglePassCollisionAndCaseSensitivity() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("omnikit-glossary-sp-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let store = TranslationGlossaryStore(storageDirectory: tempDir)
        XCTAssertNotNil(store.addOrUpdate(sourceTerm: "OmniKit Pro", targetTerm: "OmniKit 专业版"))
        // Short terms that are substrings of OMNIGLOSS0X must not corrupt generated tokens
        XCTAssertNotNil(store.addOrUpdate(sourceTerm: "loss", targetTerm: "损失"))
        XCTAssertNotNil(store.addOrUpdate(sourceTerm: "omni", targetTerm: "全能"))
        XCTAssertNotNil(store.addOrUpdate(sourceTerm: "X", targetTerm: "叉"))
        // Case-sensitive distinct entries
        XCTAssertNotNil(store.addOrUpdate(sourceTerm: "Go", targetTerm: "Go语言", caseSensitive: true))
        XCTAssertNotNil(store.addOrUpdate(sourceTerm: "go", targetTerm: "前往", caseSensitive: true))
        XCTAssertEqual(store.entries.filter { $0.sourceTerm.lowercased() == "go" }.count, 2)

        let input = "Use OmniKit Pro to avoid loss with omni and X on Go vs go."
        let protected = store.protectTerms(in: input)
        XCTAssertFalse(protected.maskedText.contains("OmniKit Pro"))
        let restored = store.restoreTerms(in: protected.maskedText, replacements: protected.replacements)
        XCTAssertEqual(restored, "Use OmniKit 专业版 to avoid 损失 with 全能 and 叉 on Go语言 vs 前往.")

        // Literal "OMNIGLOSS0X" in input is preserved because prefix avoids colliding with source text
        let tempDir2 = FileManager.default.temporaryDirectory
            .appendingPathComponent("omnikit-glossary-sp2-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir2) }
        let store2 = TranslationGlossaryStore(storageDirectory: tempDir2)
        _ = store2.addOrUpdate(sourceTerm: "OmniKit", targetTerm: "OmniKit Pro")
        let protected2 = store2.protectTerms(in: "Use OmniKit with literal OMNIGLOSS0X.")
        XCTAssertTrue(protected2.maskedText.contains("OMNIGLOSS0X"))
        let restored2 = store2.restoreTerms(in: protected2.maskedText, replacements: protected2.replacements)
        XCTAssertEqual(restored2, "Use OmniKit Pro with literal OMNIGLOSS0X.")
    }

    func testBrewManagerTapQualifiedPackagesAndSafeIdentifierValidation() throws {
        let outdatedJSON = """
        {
          "formulae": [
            { "name": "oven-sh/bun/bun", "current_version": "1.1.9" }
          ],
          "casks": [
            { "name": "homebrew/cask-versions/firefox-beta", "current_version": "134.0b1" }
          ]
        }
        """
        let outdatedMap = BrewManagerEngine.parseOutdatedMap(Data(outdatedJSON.utf8))
        let installedJSON = """
        {
          "formulae": [
            {
              "name": "bun",
              "full_name": "oven-sh/bun/bun",
              "desc": "JS runtime",
              "versions": { "stable": "1.1.9" },
              "installed": [{ "version": "1.1.0" }],
              "outdated": true
            }
          ],
          "casks": [
            {
              "token": "firefox-beta",
              "full_token": "homebrew/cask-versions/firefox-beta",
              "name": ["Firefox Beta"],
              "version": "134.0b1",
              "installed": "133.0b9",
              "outdated": true
            }
          ]
        }
        """
        let items = BrewManagerEngine.parseInstalledJSON(Data(installedJSON.utf8), leaves: ["bun"], outdatedMap: outdatedMap)
        let bun = try XCTUnwrap(items.first(where: { $0.id == "formula:oven-sh/bun/bun" }))
        XCTAssertTrue(bun.isOutdated)
        XCTAssertEqual(bun.latestVersion, "1.1.9")

        let ff = try XCTUnwrap(items.first(where: { $0.id == "cask:homebrew/cask-versions/firefox-beta" }))
        XCTAssertTrue(ff.isOutdated)
        XCTAssertEqual(ff.fullName, "homebrew/cask-versions/firefox-beta")

        XCTAssertTrue(BrewManagerEngine.isValidPackageIdentifier("oven-sh/bun/bun@1.1"))
        XCTAssertFalse(BrewManagerEngine.isValidPackageIdentifier("-rf"))
        XCTAssertFalse(BrewManagerEngine.isValidPackageIdentifier("../evil"))
        XCTAssertFalse(BrewManagerEngine.isValidPackageIdentifier("bad pkg"))
    }
}
