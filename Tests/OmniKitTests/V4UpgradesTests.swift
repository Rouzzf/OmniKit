import Foundation
@testable import OmniKitCore
import XCTest

final class V4UpgradesTests: XCTestCase {
    // MARK: - Deep AppUninstallerEngine

    func testDeepUninstallerMatchesGroupContainerAndDotfiles() throws {
        let fakeHome = FileManager.default.temporaryDirectory
            .appendingPathComponent("OmniKitV4Uninst_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: fakeHome) }

        let groupDir = fakeHome.appendingPathComponent("Library/Group Containers/ABCD123456.com.acme.superapp.shared", isDirectory: true)
        let dotConfigDir = fakeHome.appendingPathComponent(".config/superapp", isDirectory: true)
        let dotHomeDir = fakeHome.appendingPathComponent(".superapp", isDirectory: true)
        try FileManager.default.createDirectory(at: groupDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: dotConfigDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: dotHomeDir, withIntermediateDirectories: true)

        try Data(repeating: 1, count: 2048).write(to: groupDir.appendingPathComponent("group.db"))
        try Data("cfg".utf8).write(to: dotConfigDir.appendingPathComponent("settings.toml"))
        try Data("state".utf8).write(to: dotHomeDir.appendingPathComponent("cache"))

        let app = InstalledAppInfo(
            name: "SuperApp",
            bundleIdentifier: "com.acme.superapp",
            version: "2.0",
            appURL: fakeHome.appendingPathComponent("Applications/SuperApp.app"),
            bundleSizeBytes: 4096
        )

        let files = AppUninstallerEngine.findAssociatedFiles(for: app, homeDirectory: fakeHome, includeSystemLibrary: false)
        let paths = Set(files.map { $0.url.lastPathComponent })
        XCTAssertTrue(paths.contains("ABCD123456.com.acme.superapp.shared"))
        XCTAssertTrue(paths.contains("superapp"))
        XCTAssertTrue(paths.contains(".superapp"))
    }

    func testOrphanedLeftoversAndResetAppData() throws {
        let fakeHome = FileManager.default.temporaryDirectory
            .appendingPathComponent("OmniKitV4Orphan_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: fakeHome) }

        let installedAppDir = fakeHome.appendingPathComponent("Applications/KeepMe.app", isDirectory: true)
        try FileManager.default.createDirectory(at: installedAppDir, withIntermediateDirectories: true)

        let keepSupport = fakeHome.appendingPathComponent("Library/Application Support/com.vendor.KeepMe", isDirectory: true)
        let appleSafe = fakeHome.appendingPathComponent("Library/Caches/com.apple.Safari", isDirectory: true)
        let orphanCache = fakeHome.appendingPathComponent("Library/Caches/com.removed.OldApp", isDirectory: true)
        try FileManager.default.createDirectory(at: keepSupport, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: appleSafe, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: orphanCache, withIntermediateDirectories: true)
        try Data(repeating: 9, count: 1024).write(to: orphanCache.appendingPathComponent("blob.dat"))

        let installed = [
            InstalledAppInfo(name: "KeepMe", bundleIdentifier: "com.vendor.KeepMe", version: "1.0", appURL: installedAppDir, bundleSizeBytes: 500)
        ]

        let orphans = AppUninstallerEngine.scanOrphanedLeftovers(installedApps: installed, homeDirectory: fakeHome, includeSystemApps: false)
        XCTAssertEqual(orphans.count, 1)
        XCTAssertEqual(orphans.first?.name, "com.removed.OldApp")

        // Reset app data preserves .app bundle while removing selected leftovers
        let reset = AppUninstallerEngine.resetAppData(selectedFiles: [orphanCache], moveToTrash: false)
        XCTAssertEqual(reset.trashedCount, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: orphanCache.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: installedAppDir.path))
    }

    // MARK: - DevEnvironmentCleanerEngine

    func testDevRuntimesProjectJunkAndLargeFiles() throws {
        let fakeHome = FileManager.default.temporaryDirectory
            .appendingPathComponent("OmniKitV4Dev_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: fakeHome) }

        // Mock nvm + default alias + pyenv + brew multi-version Cellar
        let nvm18 = fakeHome.appendingPathComponent(".nvm/versions/node/v18.19.0", isDirectory: true)
        let nvm20 = fakeHome.appendingPathComponent(".nvm/versions/node/v20.11.0", isDirectory: true)
        let nvmAlias = fakeHome.appendingPathComponent(".nvm/alias", isDirectory: true)
        try FileManager.default.createDirectory(at: nvm18, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: nvm20, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: nvmAlias, withIntermediateDirectories: true)
        try "v20.11.0".write(to: nvmAlias.appendingPathComponent("default"), atomically: true, encoding: .utf8)
        try Data(repeating: 1, count: 4096).write(to: nvm18.appendingPathComponent("node"))

        let py311 = fakeHome.appendingPathComponent(".pyenv/versions/3.11.6", isDirectory: true)
        try FileManager.default.createDirectory(at: py311, withIntermediateDirectories: true)
        try Data(repeating: 2, count: 2048).write(to: py311.appendingPathComponent("python"))

        let brewRoot = fakeHome.appendingPathComponent("brew", isDirectory: true)
        let cellarV1 = brewRoot.appendingPathComponent("Cellar/python/3.11", isDirectory: true)
        let cellarV2 = brewRoot.appendingPathComponent("Cellar/python/3.12", isDirectory: true)
        let optDir = brewRoot.appendingPathComponent("opt", isDirectory: true)
        try FileManager.default.createDirectory(at: cellarV1, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: cellarV2, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: optDir, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: optDir.appendingPathComponent("python"), withDestinationURL: cellarV2)

        let runtimes = DevEnvironmentCleanerEngine.scanDevRuntimes(
            homeDirectory: fakeHome,
            homebrewRoots: [brewRoot],
            systemJVMDirectories: []
        )
        XCTAssertTrue(runtimes.contains { $0.ecosystem == .node && $0.version == "v20.11.0" && $0.isActiveOrDefault })
        XCTAssertTrue(runtimes.contains { $0.ecosystem == .node && $0.version == "v18.19.0" && !$0.isActiveOrDefault })
        XCTAssertTrue(runtimes.contains { $0.ecosystem == .python && $0.manager == "pyenv" })
        XCTAssertTrue(runtimes.contains { $0.ecosystem == .homebrew && $0.version == "3.12" && $0.isActiveOrDefault })
        XCTAssertTrue(runtimes.contains { $0.ecosystem == .homebrew && $0.version == "3.11" && !$0.isActiveOrDefault })

        // Project junk: node_modules + nested node_modules ignored + Cargo target
        let workspace = fakeHome.appendingPathComponent("Projects", isDirectory: true)
        let outerNM = workspace.appendingPathComponent("web-app/node_modules", isDirectory: true)
        let nestedNM = outerNM.appendingPathComponent("pkg/node_modules", isDirectory: true)
        let rustTarget = workspace.appendingPathComponent("rust-cli/target", isDirectory: true)
        let rustCargo = workspace.appendingPathComponent("rust-cli/Cargo.toml")
        try FileManager.default.createDirectory(at: nestedNM, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: rustTarget, withIntermediateDirectories: true)
        try "[package]".write(to: rustCargo, atomically: true, encoding: .utf8)
        try Data(repeating: 3, count: 1024).write(to: outerNM.appendingPathComponent("bundle.js"))

        let junk = DevEnvironmentCleanerEngine.scanProjectJunk(in: [workspace])
        XCTAssertEqual(junk.filter { $0.artifactKind.contains("node_modules") }.count, 1)
        XCTAssertTrue(junk.contains { $0.artifactKind.contains("Rust") && $0.projectName == "rust-cli" })

        // Large files threshold
        let bigFile = workspace.appendingPathComponent("archive.dmg")
        let smallFile = workspace.appendingPathComponent("readme.txt")
        try Data(repeating: 4, count: 5000).write(to: bigFile)
        try Data(repeating: 5, count: 100).write(to: smallFile)
        let foundLarge = DevEnvironmentCleanerEngine.scanLargeFiles(in: [workspace], minBytes: 4000)
        XCTAssertEqual(foundLarge.map(\.name), ["archive.dmg"])
    }

    func testSystemCleanerSubItemSelectiveClean() throws {
        let fakeHome = FileManager.default.temporaryDirectory
            .appendingPathComponent("OmniKitV4Clean_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: fakeHome) }

        let caches = fakeHome.appendingPathComponent("Library/Caches", isDirectory: true)
        try FileManager.default.createDirectory(at: caches, withIntermediateDirectories: true)
        let keepFile = caches.appendingPathComponent("keep.bin")
        let dropFile = caches.appendingPathComponent("drop.bin")
        try Data(repeating: 1, count: 1000).write(to: keepFile)
        try Data(repeating: 2, count: 2000).write(to: dropFile)

        var categories = SystemCleanerEngine.scanCategories(homeDirectory: fakeHome)
        guard let idx = categories.firstIndex(where: { $0.id == "user_caches" }) else {
            return XCTFail("Missing user_caches category")
        }
        for subIdx in categories[idx].subItems.indices {
            if categories[idx].subItems[subIdx].name == "keep.bin" {
                categories[idx].subItems[subIdx].isSelected = false
            }
        }

        let res = SystemCleanerEngine.cleanCategories(categories)
        XCTAssertEqual(res.freedBytes, 2000)
        XCTAssertTrue(FileManager.default.fileExists(atPath: keepFile.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: dropFile.path))
    }

    // MARK: - Unit & Timezone Intent Detection & PopoverTileID

    func testUnitConversionTimezoneAndPopoverTiles() {
        let storageMatch = ClipboardIntentDetector.detect(from: "2gb to mb").first(where: { $0.kind == .unitConversion })
        XCTAssertEqual(storageMatch?.instantCopyValue, "2048 MB")

        let tempMatch = ClipboardIntentDetector.detect(from: "37c to f").first(where: { $0.kind == .unitConversion })
        XCTAssertEqual(tempMatch?.instantCopyValue, "98.6 °F")

        let cssMatch = ClipboardIntentDetector.detect(from: "32px to rem").first(where: { $0.kind == .unitConversion })
        XCTAssertEqual(cssMatch?.instantCopyValue, "2 rem")

        let tzMatch = ClipboardIntentDetector.detect(from: "tokyo time").first(where: { $0.kind == .timezone })
        XCTAssertNotNil(tzMatch)

        XCTAssertEqual(PopoverTileID.defaultEight.count, 8)
        XCTAssertEqual(Set(PopoverTileID.defaultEight).count, 8)
    }

    // MARK: - V4 Audit Regressions (Sampler Spike & Fast App Size)

    func testBackToBackCPUSampleDoesNotSpikeTo100AndAppBundleSizeCountsPackage() throws {
        let sampler = SystemMetricsSampler()
        let first = sampler.sample()
        let secondImmediate = sampler.sample()
        // Immediate back-to-back calls within <80ms must not emit a bogus 100% spike
        XCTAssertLessThan(secondImmediate.cpuTotal, 0.99)
        XCTAssertGreaterThanOrEqual(first.memoryPressureRatio, 0)
        XCTAssertLessThanOrEqual(first.memoryPressureRatio, 1.0)

        let fakeAppsDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("OmniKitV4AppBundle_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: fakeAppsDir) }

        let macOSDir = fakeAppsDir.appendingPathComponent("PkgApp.app/Contents/MacOS", isDirectory: true)
        try FileManager.default.createDirectory(at: macOSDir, withIntermediateDirectories: true)
        try Data(repeating: 0xAB, count: 8192).write(to: macOSDir.appendingPathComponent("PkgApp"))

        let fastList = AppUninstallerEngine.scanInstalledApps(searchDirectories: [fakeAppsDir], computeSizes: false)
        XCTAssertEqual(fastList.count, 1)
        XCTAssertEqual(fastList.first?.bundleSizeBytes, 0)

        let sizedList = AppUninstallerEngine.scanInstalledApps(searchDirectories: [fakeAppsDir], computeSizes: true)
        XCTAssertEqual(sizedList.count, 1)
        XCTAssertGreaterThanOrEqual(sizedList.first?.bundleSizeBytes ?? 0, 8192)
    }
}
