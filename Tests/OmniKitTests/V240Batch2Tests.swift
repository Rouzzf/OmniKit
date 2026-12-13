import XCTest
@testable import OmniKitCore

final class V240Batch2Tests: XCTestCase {
    func testLocalServicesEngineParsesDockerStatsImagesVolumesAndSafeShell() throws {
        let statsRaw = """
        abc123def456\t1.42%\t48.2MiB / 7.77GiB
        7890fedcba12\t0.05%\t12.1MiB / 7.77GiB
        """
        let stats = LocalServicesEngine.parseDockerStatsOutput(statsRaw)
        XCTAssertEqual(stats["abc123def456"]?.cpuPercent, "1.42%")
        XCTAssertEqual(stats["7890fedcba12"]?.memUsage, "12.1MiB / 7.77GiB")

        let imagesRaw = """
        sha256:111\tredis\t7-alpine\t41.2MB\t2 weeks ago
        sha256:222\t<none>\t<none>\t180MB\t3 months ago
        """
        let images = LocalServicesEngine.parseDockerImagesOutput(imagesRaw)
        XCTAssertEqual(images.count, 2)
        XCTAssertEqual(images[0].imageID, "sha256:111")
        XCTAssertEqual(images[0].removalTarget, "redis:7-alpine")
        XCTAssertFalse(images[0].isDangling)
        XCTAssertEqual(images[1].imageID, "sha256:222")
        XCTAssertEqual(images[1].removalTarget, "sha256:222")
        XCTAssertTrue(images[1].isDangling)

        let volumesRaw = """
        pg_data\tlocal
        redis_cache\tlocal
        """
        let volumes = LocalServicesEngine.parseDockerVolumesOutput(volumesRaw)
        XCTAssertEqual(volumes.map(\.name), ["pg_data", "redis_cache"])

        // Reject shell injection metacharacters, leading flags, and non-ASCII in container names
        if LocalServicesEngine.discoverDockerExecutable() != nil {
            let cmd = try XCTUnwrap(LocalServicesEngine.shellCommand(forContainerName: "omni_redis-1"))
            XCTAssertTrue(cmd.hasPrefix("'"))
            XCTAssertNil(LocalServicesEngine.shellCommand(forContainerName: "bad;rm -rf /"))
            XCTAssertNil(LocalServicesEngine.shellCommand(forContainerName: "--privileged"))
            XCTAssertNil(LocalServicesEngine.shellCommand(forContainerName: "容器"))
        }
    }

    func testLaunchAgentInspectorDetectsOrphanAndFiltersAppleSystemAgents() throws {
        let appleDict: [String: Any] = [
            "Label": "com.apple.FinderHelper",
            "Program": "/System/Library/CoreServices/Finder.app",
            "RunAtLoad": true
        ]
        let appleData = try PropertyListSerialization.data(fromPropertyList: appleDict, format: .xml, options: 0)
        XCTAssertNil(LaunchAgentInspectorEngine.parsePlist(
            data: appleData,
            plistPath: "/Library/LaunchAgents/com.apple.FinderHelper.plist",
            scope: .global
        ))

        let thirdPartyDict: [String: Any] = [
            "Label": "com.example.ghosthelper",
            "ProgramArguments": ["/Applications/MissingApp.app/Contents/MacOS/Helper", "--bg"],
            "RunAtLoad": true,
            "Disabled": false
        ]
        let thirdPartyData = try PropertyListSerialization.data(fromPropertyList: thirdPartyDict, format: .xml, options: 0)
        let entry = try XCTUnwrap(LaunchAgentInspectorEngine.parsePlist(
            data: thirdPartyData,
            plistPath: "/Users/test/Library/LaunchAgents/com.example.ghosthelper.plist",
            scope: .user,
            fileExists: { _ in false }
        ))
        XCTAssertEqual(entry.label, "com.example.ghosthelper")
        XCTAssertTrue(entry.isOrphaned)
        XCTAssertTrue(entry.runAtLoad)
        XCTAssertFalse(entry.isDisabled)

        // Never trash global-scope LaunchAgents even if requested
        let globalEntry = LaunchAgentEntry(
            id: "global:x",
            label: "com.example.global",
            plistPath: "/Library/LaunchAgents/com.example.global.plist",
            executablePath: "/usr/local/bin/daemon",
            runAtLoad: true,
            isDisabled: false,
            isOrphaned: true,
            scope: .global
        )
        XCTAssertFalse(LaunchAgentInspectorEngine.trashUserAgent(globalEntry))

        // Label validation & symlink/directory protection
        XCTAssertFalse(LaunchAgentInspectorEngine.isValidUserAgentLabel(""))
        XCTAssertFalse(LaunchAgentInspectorEngine.isValidUserAgentLabel("com.apple.foo"))
        XCTAssertFalse(LaunchAgentInspectorEngine.isValidUserAgentLabel("COM.APPLE.bar"))
        XCTAssertFalse(LaunchAgentInspectorEngine.isValidUserAgentLabel("a/b"))
        XCTAssertFalse(LaunchAgentInspectorEngine.isValidUserAgentLabel("-flag"))
        XCTAssertTrue(LaunchAgentInspectorEngine.isValidUserAgentLabel("com.example.valid"))

        let sandboxHome = FileManager.default.temporaryDirectory
            .appendingPathComponent("omnikit-agent-test-\(UUID().uuidString)", isDirectory: true)
        let agentsDir = sandboxHome.appendingPathComponent("Library/LaunchAgents", isDirectory: true)
        let outsidePlist = sandboxHome.appendingPathComponent("outside.plist")
        let symlinkPlist = agentsDir.appendingPathComponent("symlink.plist")
        let dirPlist = agentsDir.appendingPathComponent("dir.plist")
        try FileManager.default.createDirectory(at: agentsDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: dirPlist, withIntermediateDirectories: true)
        try Data("test".utf8).write(to: outsidePlist)
        try FileManager.default.createSymbolicLink(at: symlinkPlist, withDestinationURL: outsidePlist)
        defer { try? FileManager.default.removeItem(at: sandboxHome) }

        let symlinkEntry = LaunchAgentEntry(
            id: "u:sym",
            label: "com.example.sym",
            plistPath: symlinkPlist.path,
            executablePath: nil,
            runAtLoad: false,
            isDisabled: false,
            isOrphaned: false,
            scope: .user
        )
        XCTAssertFalse(LaunchAgentInspectorEngine.trashUserAgent(symlinkEntry, homeDirectory: sandboxHome))

        let dirEntry = LaunchAgentEntry(
            id: "u:dir",
            label: "com.example.dir",
            plistPath: dirPlist.path,
            executablePath: nil,
            runAtLoad: false,
            isDisabled: false,
            isOrphaned: false,
            scope: .user
        )
        XCTAssertFalse(LaunchAgentInspectorEngine.trashUserAgent(dirEntry, homeDirectory: sandboxHome))
    }

    func testSystemCleanerIncludesXcodeDeviceSupportAndMetricsSnapshotPowerFields() throws {
        let categories = SystemCleanerEngine.defaultCategories()
        let deviceSupport = try XCTUnwrap(categories.first(where: { $0.id == "xcode_device_support" }))
        XCTAssertFalse(deviceSupport.isSelected)
        XCTAssertEqual(deviceSupport.safetyLevel, .caution)

        let snap = SystemMetricsSnapshot(
            systemPowerWatts: 18.4,
            adapterWatts: 96,
            socCPUPowerWatts: 6.2,
            socGPUPowerWatts: 3.1,
            socANEPowerWatts: 0.4
        )
        XCTAssertEqual(snap.systemPowerWatts, 18.4)
        XCTAssertEqual(snap.adapterWatts, 96)
        XCTAssertEqual(snap.socCPUPowerWatts, 6.2)
    }
}
