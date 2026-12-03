import Foundation
@testable import OmniKitCore
import XCTest

final class AuditAndNewToolsTests: XCTestCase {
    // MARK: - 1. APFS Disk Capacity Fix

    func testComputeDiskCapacityFallsBackPastZeroImportantUsage() {
        // Reproduces macOS APFS volume returning 0 for importantAvailable while standardAvailable is real (~233 GB)
        let cap = SystemMetricsSampler.computeDiskCapacity(
            total: 994_662_584_320,
            importantAvailable: 0,
            opportunisticAvailable: 0,
            standardAvailable: 233_062_400_000
        )
        XCTAssertEqual(cap.total, 994_662_584_320)
        XCTAssertEqual(cap.used, 761_600_184_320)

        // When importantAvailable is non-zero (>0), prefer it
        let impCap = SystemMetricsSampler.computeDiskCapacity(
            total: 1_000_000_000,
            importantAvailable: 400_000_000,
            opportunisticAvailable: 300_000_000,
            standardAvailable: 200_000_000
        )
        XCTAssertEqual(impCap.used, 600_000_000)
        XCTAssertEqual(impCap.total, 1_000_000_000)

        // Guard against available > total
        let clamped = SystemMetricsSampler.computeDiskCapacity(
            total: 100,
            importantAvailable: 250,
            opportunisticAvailable: nil,
            standardAvailable: nil
        )
        XCTAssertEqual(clamped.used, 0)
        XCTAssertEqual(clamped.total, 100)
    }

    // MARK: - 2. FocusTimerEngine & FocusSessionStore

    func testFocusTimerFormattingAndSessionStoreStats() {
        XCTAssertEqual(FocusTimerEngine.formatStopwatch(0), "00:00.0")
        XCTAssertEqual(FocusTimerEngine.formatStopwatch(65.49), "01:05.4")
        XCTAssertEqual(FocusTimerEngine.formatStopwatch(3661.2), "1:01:01")
        XCTAssertEqual(FocusTimerEngine.formatStopwatch(-5), "00:00.0")

        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("OmniKitFocusTest_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let now = Date()
        let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: now) ?? now.addingTimeInterval(-86400)

        let store = FocusSessionStore(storageDirectory: dir)
        store.append(FocusSessionRecord(label: "API Coding", durationSeconds: 1500, completedAt: now, mode: .pomodoro25))
        store.append(FocusSessionRecord(label: "Break", durationSeconds: 300, completedAt: now, mode: .shortBreak5))
        store.append(FocusSessionRecord(label: "Yesterday Work", durationSeconds: 3000, completedAt: yesterday, mode: .deepWork50))

        // Only non-break sessions from today count toward today's focus stats
        XCTAssertEqual(store.todayCompletedCount(now: now), 1)
        XCTAssertEqual(store.todayTotalSeconds(now: now), 1500, accuracy: 0.1)

        let reloaded = FocusSessionStore(storageDirectory: dir)
        XCTAssertEqual(reloaded.sessions.count, 3)
    }

    // MARK: - 3. ScratchpadStore

    func testScratchpadStoreSeedingPersistenceAndInlineEval() {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("OmniKitScratchTest_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let store = ScratchpadStore(storageDirectory: dir)
        XCTAssertEqual(store.notes.count, 5)

        let added = store.add(title: "Custom", content: "Hello", accentHex: "#06B6D4")
        XCTAssertEqual(store.notes.count, 6)

        var updated = added
        updated.content = "Updated content"
        store.update(updated)

        let reloaded = ScratchpadStore(storageDirectory: dir)
        XCTAssertEqual(reloaded.notes.first(where: { $0.id == added.id })?.content, "Updated content")

        XCTAssertEqual(ScratchpadStore.evaluateInlineLine("128 * 24 ="), "3072")
        XCTAssertNotNil(ScratchpadStore.evaluateInlineLine("10 in to cm"))
        XCTAssertNil(ScratchpadStore.evaluateInlineLine("just plain markdown text"))
    }

    // MARK: - 4. AppUpdaterEngine

    func testVersionComparisonBrewJSONAndSparkleXML() {
        XCTAssertEqual(AppUpdaterEngine.compareVersions("1.10.2", "1.9.8"), .orderedDescending)
        XCTAssertEqual(AppUpdaterEngine.compareVersions("v2.0.0", "2.0.0"), .orderedSame)
        XCTAssertEqual(AppUpdaterEngine.compareVersions("1.2.0", "1.2.1"), .orderedAscending)

        let brewJSON = #"""
        {
          "formulae": [
            {"name": "ripgrep", "installed_versions": ["14.0.0"], "current_version": "14.1.1"}
          ],
          "casks": [
            {"name": "orbstack", "installed_versions": ["1.7.0"], "current_version": "1.8.1"}
          ]
        }
        """#.data(using: .utf8)!

        let brewItems = AppUpdaterEngine.parseBrewOutdatedJSON(brewJSON)
        XCTAssertEqual(brewItems.count, 2)
        XCTAssertEqual(brewItems.first(where: { $0.name == "ripgrep" })?.latestVersion, "14.1.1")
        XCTAssertEqual(brewItems.first(where: { $0.name == "orbstack" })?.source, .brewCask)

        let appcastXML = #"""
        <?xml version="1.0" encoding="utf-8"?>
        <rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
          <channel>
            <item>
              <title>Version 2.1.0</title>
              <enclosure url="https://example.com/App-2.1.0.dmg" sparkle:shortVersionString="2.1.0" sparkle:version="210" />
            </item>
            <item>
              <title>Version 2.4.1</title>
              <description>Bug fixes</description>
              <enclosure url="https://example.com/App-2.4.1.dmg" sparkle:shortVersionString="2.4.1" sparkle:version="241" />
            </item>
          </channel>
        </rss>
        """#.data(using: .utf8)!

        let parsed = AppUpdaterEngine.parseSparkleAppcastXML(appcastXML)
        XCTAssertEqual(parsed?.shortVersion, "2.4.1")
        XCTAssertEqual(parsed?.buildVersion, "241")
        XCTAssertEqual(parsed?.downloadURL, "https://example.com/App-2.4.1.dmg")
    }

    // MARK: - 5. DevToolsExtras (CIDR Subnet, Chmod, SQL)

    func testSubnetChmodAndSQLTools() throws {
        // CIDR /24
        let sub24 = try XCTUnwrap(DevToolsExtrasEngine.calculateIPv4Subnet("192.168.10.42/24"))
        XCTAssertEqual(sub24.networkAddress, "192.168.10.0")
        XCTAssertEqual(sub24.broadcastAddress, "192.168.10.255")
        XCTAssertEqual(sub24.netmask, "255.255.255.0")
        XCTAssertEqual(sub24.wildcardMask, "0.0.0.255")
        XCTAssertEqual(sub24.firstHost, "192.168.10.1")
        XCTAssertEqual(sub24.lastHost, "192.168.10.254")
        XCTAssertEqual(sub24.usableHosts, 254)
        XCTAssertTrue(sub24.isPrivate)

        // Mask format & /32
        let subMask = try XCTUnwrap(DevToolsExtrasEngine.calculateIPv4Subnet("10.0.0.5 255.255.255.252"))
        XCTAssertEqual(subMask.prefixLength, 30)
        XCTAssertEqual(subMask.usableHosts, 2)

        let sub32 = try XCTUnwrap(DevToolsExtrasEngine.calculateIPv4Subnet("8.8.8.8/32"))
        XCTAssertEqual(sub32.usableHosts, 1)
        XCTAssertFalse(sub32.isPrivate)

        // Chmod
        let c755 = try XCTUnwrap(DevToolsExtrasEngine.parseChmodOctal("755"))
        XCTAssertEqual(c755.symbolic, "-rwxr-xr-x")
        XCTAssertEqual(c755.command(for: "run.sh"), "chmod 755 run.sh")

        let c4755 = try XCTUnwrap(DevToolsExtrasEngine.parseChmodOctal("4750"))
        XCTAssertTrue(c4755.setUID)
        XCTAssertEqual(c4755.symbolic, "-rwsr-x---")
        XCTAssertNil(DevToolsExtrasEngine.parseChmodOctal("899"))

        // SQL Format & Minify preserving strings
        let rawSQL = "select id, 'from where' from users where active=1 and role='admin';"
        let formatted = DevToolsExtrasEngine.formatSQL(rawSQL, uppercaseKeywords: true)
        XCTAssertTrue(formatted.contains("SELECT"))
        XCTAssertTrue(formatted.contains("'from where'"))
        XCTAssertTrue(formatted.contains("\nFROM users"))
        XCTAssertTrue(formatted.contains("\nWHERE active"))

        let minified = DevToolsExtrasEngine.minifySQL(formatted)
        XCTAssertFalse(minified.contains("\n"))
        XCTAssertTrue(minified.contains("'from where'"))
    }
}
