import Foundation
@testable import OmniKitCore
import XCTest

final class UserRequestedFeaturesTests: XCTestCase {
    // MARK: - 1. Stabilized GPU & Per-Process GPU Attribution

    func testComputeStabilizedGPUTrimmedMeanEliminatesSpike() {
        let samples = [1, 0, 2, 45, 1, 0, 2, 1, 0, 1].map {
            SystemMetricsSampler.GPUSample(device: Double($0), renderer: Double($0) * 0.8, tiler: Double($0) * 0.5)
        }
        let stabilized = SystemMetricsSampler.computeStabilizedGPU(samples: samples, previousSmoothed: nil)
        XCTAssertLessThan(stabilized.device, 3.0)
        XCTAssertGreaterThan(stabilized.device, 0.5)

        let sustained = Array(repeating: SystemMetricsSampler.GPUSample(device: 25, renderer: 20, tiler: 12), count: 10)
        let smoothed = SystemMetricsSampler.computeStabilizedGPU(
            samples: sustained,
            previousSmoothed: SystemMetricsSampler.GPUSample(device: 25, renderer: 20, tiler: 12)
        )
        XCTAssertEqual(smoothed.device, 25.0, accuracy: 0.01)
        XCTAssertEqual(smoothed.renderer, 20.0, accuracy: 0.01)
        XCTAssertEqual(smoothed.tiler, 12.0, accuracy: 0.01)

        // Single-sample cold start
        let cold = SystemMetricsSampler.computeStabilizedGPU(
            samples: [SystemMetricsSampler.GPUSample(device: 18, renderer: 10, tiler: 5)],
            previousSmoothed: nil
        )
        XCTAssertEqual(cold.device, 18.0, accuracy: 0.01)

        // EMA blend
        let blended = SystemMetricsSampler.computeStabilizedGPU(
            samples: [SystemMetricsSampler.GPUSample(device: 20, renderer: 20, tiler: 20)],
            previousSmoothed: SystemMetricsSampler.GPUSample(device: 10, renderer: 10, tiler: 10)
        )
        XCTAssertEqual(blended.device, 16.5, accuracy: 0.01)
    }

    func testComputeAccumulatedGPUTimePercentAndParseCreatorPID() {
        // 250ms accumulated GPU time over 1.0s => 25%
        XCTAssertEqual(
            SystemMetricsSampler.computeAccumulatedGPUTimePercent(deltaNs: 250_000_000, elapsedSeconds: 1.0),
            25.0,
            accuracy: 0.01
        )
        XCTAssertEqual(
            SystemMetricsSampler.computeAccumulatedGPUTimePercent(deltaNs: 100_000, elapsedSeconds: 0.01),
            0.0
        )

        XCTAssertEqual(ProcessTelemetrySampler.parseCreatorPID("pid 412, WindowServer"), 412)
        XCTAssertEqual(ProcessTelemetrySampler.parseCreatorPID("PID 9999"), 9999)
        XCTAssertNil(ProcessTelemetrySampler.parseCreatorPID("WindowServer"))
        XCTAssertNil(ProcessTelemetrySampler.parseCreatorPID("pid -5, invalid"))
    }

    // MARK: - 2. LocalSearchEngine

    func testLocalSearchQueryParsingAndEscaping() {
        XCTAssertEqual(LocalSearchEngine.parseQuery("~/Downloads/test"), .directPath("~/Downloads/test"))
        XCTAssertEqual(LocalSearchEngine.parseQuery("/Applications"), .directPath("/Applications"))
        XCTAssertEqual(LocalSearchEngine.parseQuery("f readme"), .filesOnly("readme"))
        XCTAssertEqual(LocalSearchEngine.parseQuery("文件 合同"), .filesOnly("合同"))
        XCTAssertEqual(LocalSearchEngine.parseQuery("app sublime"), .appsOnly("sublime"))
        XCTAssertEqual(LocalSearchEngine.parseQuery("应用 终端"), .appsOnly("终端"))
        XCTAssertEqual(LocalSearchEngine.parseQuery("json"), .mixed("json"))

        let escaped = LocalSearchEngine.escapeMdfindValue("foo\"bar'baz*\\")
        XCTAssertFalse(escaped.contains("\n"))
        XCTAssertTrue(escaped.contains("\\\""))
        XCTAssertTrue(escaped.contains("\\'"))
        XCTAssertTrue(escaped.contains("\\*"))
    }

    func testLocalSearchDirectPathAndFallbackSearch() throws {
        let fakeHome = FileManager.default.temporaryDirectory
            .appendingPathComponent("OmniKitSearchTest_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: fakeHome) }

        let downloads = fakeHome.appendingPathComponent("Downloads", isDirectory: true)
        let projectDir = downloads.appendingPathComponent("OmniReport", isDirectory: true)
        try FileManager.default.createDirectory(at: projectDir, withIntermediateDirectories: true)
        try Data("hello".utf8).write(to: downloads.appendingPathComponent("quarterly-budget.pdf"))
        try Data("notes".utf8).write(to: projectDir.appendingPathComponent("architecture-notes.md"))

        // Direct path listing inside fakeHome/Downloads
        let direct = LocalSearchEngine.searchLocalFiles(
            query: downloads.path,
            homeDirectory: fakeHome,
            limit: 10,
            enableSpotlight: false
        )
        let directNames = Set(direct.map(\.name))
        XCTAssertTrue(directNames.contains("quarterly-budget.pdf"))
        XCTAssertTrue(directNames.contains("OmniReport"))

        // Partial path match
        let partial = LocalSearchEngine.searchLocalFiles(
            query: downloads.appendingPathComponent("quart").path,
            homeDirectory: fakeHome,
            limit: 10,
            enableSpotlight: false
        )
        XCTAssertEqual(partial.first?.name, "quarterly-budget.pdf")

        // Fallback bounded local scan when Spotlight is disabled
        let fallback = LocalSearchEngine.searchLocalFiles(
            query: "architecture",
            homeDirectory: fakeHome,
            limit: 10,
            enableSpotlight: false
        )
        XCTAssertEqual(fallback.first?.name, "architecture-notes.md")
    }

    // MARK: - 3. Configurable RightClickHelperEngine

    func testLaunchArgumentsAndSafeCustomTemplates() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("OmniKitCustomTmpl_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let tempFile = tempDir.appendingPathComponent("some file.txt")
        try Data("x".utf8).write(to: tempFile)

        let terminalLaunch = RightClickHelperEngine.launchArguments(
            for: "/System/Applications/Utilities/Terminal.app",
            mode: .enterDirectoryInTerminal,
            targetPaths: [tempFile.path]
        )
        XCTAssertEqual(terminalLaunch.executable, "/usr/bin/open")
        XCTAssertEqual(terminalLaunch.arguments, ["-a", "/System/Applications/Utilities/Terminal.app", tempDir.path])

        let wezLaunch = RightClickHelperEngine.launchArguments(
            for: "/Applications/WezTerm.app",
            mode: .enterDirectoryInTerminal,
            targetPaths: ["/tmp/dir"]
        )
        XCTAssertEqual(wezLaunch.arguments, ["-na", "/Applications/WezTerm.app", "--args", "start", "--cwd", "/tmp/dir"])

        let alacrittyLaunch = RightClickHelperEngine.launchArguments(
            for: "/Applications/Alacritty.app",
            mode: .enterDirectoryInTerminal,
            targetPaths: ["/tmp/dir"]
        )
        XCTAssertEqual(alacrittyLaunch.arguments, ["-na", "/Applications/Alacritty.app", "--args", "--working-directory", "/tmp/dir"])

        let sublimeSelected = RightClickHelperEngine.launchArguments(
            for: "/Applications/Sublime Text.app",
            mode: .openSelectedFiles,
            targetPaths: ["/tmp/a.swift", "/tmp/b.swift"]
        )
        XCTAssertEqual(sublimeSelected.arguments, ["-a", "/Applications/Sublime Text.app", "/tmp/a.swift", "/tmp/b.swift"])

        // Safe template creation & shell script escaping

        let customTmpl = CustomNewFileTemplate(
            title: "新建 YAML",
            stem: "../deploy:prod",
            fileExtension: ".yaml",
            defaultContent: "cmd: $(rm -rf /)\nprice: $100\n",
            isExecutable: true
        )
        let created = try RightClickHelperEngine.createNewFile(in: tempDir, customTemplate: customTmpl)
        XCTAssertEqual(created.deletingLastPathComponent().standardizedFileURL, tempDir.standardizedFileURL)
        XCTAssertTrue(created.lastPathComponent.hasSuffix(".yaml"))
        let content = try String(contentsOf: created, encoding: .utf8)
        XCTAssertEqual(content, "cmd: $(rm -rf /)\nprice: $100\n")

        let previewScript = RightClickHelperEngine.newFileShellScript(for: customTmpl)
        XCTAssertTrue(previewScript.contains("/usr/bin/printf '%s' 'cmd: $(rm -rf /)"))
        XCTAssertTrue(previewScript.contains("/bin/chmod +x"))
    }

    func testConfigStoreDiscoverySyncAndStaleCleanup() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("OmniKitRightClickSync_\(UUID().uuidString)", isDirectory: true)
        let servicesDir = tempDir.appendingPathComponent("Services", isDirectory: true)
        let fakeAppsDir = tempDir.appendingPathComponent("Apps", isDirectory: true)
        try FileManager.default.createDirectory(at: servicesDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: fakeAppsDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let sublimeApp = fakeAppsDir.appendingPathComponent("Sublime Text.app", isDirectory: true)
        try FileManager.default.createDirectory(at: sublimeApp, withIntermediateDirectories: true)

        let discovered = [
            DiscoveredApp(
                path: sublimeApp.path,
                displayName: "Sublime Text",
                bundleName: "Sublime Text",
                bundleIdentifier: "com.sublimetext.4",
                keywords: ["Sublime Text", "subl"]
            )
        ]

        let store = RightClickConfigStore(storageDirectory: tempDir)
        let initial = store.loadOrDiscover(installedApps: discovered)
        XCTAssertEqual(initial.apps.count, 1)
        XCTAssertEqual(initial.apps.first?.appName, "Sublime Text")
        XCTAssertTrue(initial.apps.first?.enableOpenSelectedFiles == true)
        XCTAssertTrue(initial.apps.first?.enableOpenCurrentDirectory == true)
        XCTAssertFalse(initial.apps.first?.enableEnterTerminal == true)

        // Create a stale OmniKit workflow and ensure sync cleans it up and installs active ones
        let staleWorkflow = servicesDir.appendingPathComponent("OmniKit - StaleAction.workflow", isDirectory: true)
        try FileManager.default.createDirectory(at: staleWorkflow, withIntermediateDirectories: true)
        // Non-OmniKit user workflow must NOT be touched
        let userWorkflow = servicesDir.appendingPathComponent("MyOwnAction.workflow", isDirectory: true)
        try FileManager.default.createDirectory(at: userWorkflow, withIntermediateDirectories: true)

        let syncResult = RightClickHelperEngine.syncInstalledWorkflows(for: initial, servicesDirectory: servicesDir)
        XCTAssertEqual(syncResult.failed, 0)
        XCTAssertGreaterThan(syncResult.installed, 0)
        XCTAssertEqual(syncResult.removed, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: staleWorkflow.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: userWorkflow.path))
    }
}
