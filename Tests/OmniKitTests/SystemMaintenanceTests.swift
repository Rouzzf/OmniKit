import Foundation
import XCTest
@testable import OmniKitCore

final class SystemMaintenanceTests: XCTestCase {
    func testAppUninstallerAssociatedFilesScan() throws {
        let fakeHome = FileManager.default.temporaryDirectory
            .appendingPathComponent("OmniKitFakeHome_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: fakeHome) }

        let supportDir = fakeHome.appendingPathComponent("Library/Application Support/com.example.DemoApp", isDirectory: true)
        let cachesDir = fakeHome.appendingPathComponent("Library/Caches/com.example.DemoApp", isDirectory: true)
        let prefsDir = fakeHome.appendingPathComponent("Library/Preferences", isDirectory: true)
        try FileManager.default.createDirectory(at: supportDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: cachesDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: prefsDir, withIntermediateDirectories: true)

        try Data(repeating: 0x41, count: 1024).write(to: supportDir.appendingPathComponent("data.bin"))
        try Data(repeating: 0x42, count: 512).write(to: cachesDir.appendingPathComponent("cache.db"))
        try Data("plist".utf8).write(to: prefsDir.appendingPathComponent("com.example.DemoApp.plist"))

        let appInfo = InstalledAppInfo(
            name: "DemoApp",
            bundleIdentifier: "com.example.DemoApp",
            version: "1.0.0",
            appURL: fakeHome.appendingPathComponent("Applications/DemoApp.app"),
            bundleSizeBytes: 2048
        )

        let associated = AppUninstallerEngine.findAssociatedFiles(for: appInfo, homeDirectory: fakeHome)
        XCTAssertEqual(associated.count, 3)
        let totalExtra = associated.reduce(0) { $0 + $1.sizeBytes }
        XCTAssertGreaterThanOrEqual(totalExtra, 1536)
    }

    func testSystemCleanerScanAndClean() throws {
        let fakeHome = FileManager.default.temporaryDirectory
            .appendingPathComponent("OmniKitCleanerHome_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: fakeHome) }

        let userCaches = fakeHome.appendingPathComponent("Library/Caches/AppCache", isDirectory: true)
        let logs = fakeHome.appendingPathComponent("Library/Logs/AppLogs", isDirectory: true)
        try FileManager.default.createDirectory(at: userCaches, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: logs, withIntermediateDirectories: true)

        try Data(repeating: 0x55, count: 4096).write(to: userCaches.appendingPathComponent("blob.tmp"))
        try Data(repeating: 0x66, count: 2048).write(to: logs.appendingPathComponent("app.log"))

        let scanned = SystemCleanerEngine.scanCategories(homeDirectory: fakeHome)
        let cacheCat = try XCTUnwrap(scanned.first(where: { $0.id == "user_caches" }))
        let logCat = try XCTUnwrap(scanned.first(where: { $0.id == "user_logs" }))
        XCTAssertEqual(cacheCat.totalBytes, 4096)
        XCTAssertEqual(logCat.totalBytes, 2048)

        let result = SystemCleanerEngine.cleanCategories(scanned)
        XCTAssertEqual(result.freedBytes, 6144)
        XCTAssertEqual(result.removedItems, 2)
        XCTAssertEqual(result.skippedItems, 0)

        let afterScan = SystemCleanerEngine.scanCategories(homeDirectory: fakeHome)
        XCTAssertEqual(afterScan.first(where: { $0.id == "user_caches" })?.totalBytes, 0)
    }
}
