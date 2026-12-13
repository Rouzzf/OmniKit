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
        XCTAssertFalse(images[0].isDangling)
        XCTAssertTrue(images[1].isDangling)

        let volumesRaw = """
        pg_data\tlocal
        redis_cache\tlocal
        """
        let volumes = LocalServicesEngine.parseDockerVolumesOutput(volumesRaw)
        XCTAssertEqual(volumes.map(\.name), ["pg_data", "redis_cache"])

        // Reject shell injection metacharacters in container names
        if LocalServicesEngine.discoverDockerExecutable() != nil {
            XCTAssertNotNil(LocalServicesEngine.shellCommand(forContainerName: "omni_redis-1"))
            XCTAssertNil(LocalServicesEngine.shellCommand(forContainerName: "bad;rm -rf /"))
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
    }

    func testSystemCleanerIncludesXcodeDeviceSupportAndMetricsSnapshotPowerFields() throws {
        let categories = SystemCleanerEngine.defaultCategories()
        let deviceSupport = try XCTUnwrap(categories.first(where: { $0.id == "xcode_device_support" }))
        XCTAssertFalse(deviceSupport.isSelected)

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
