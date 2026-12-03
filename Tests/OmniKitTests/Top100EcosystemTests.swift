import AppKit
import Foundation
import XCTest
@testable import OmniKitCore

final class Top100EcosystemTests: XCTestCase {
    func testScreenRecorderEngineResizeAndGIFEncoding() throws {
        let img1 = makeSolidCGImage(width: 101, height: 61, color: .systemRed)
        let resized = ScreenRecorderEngine.resizeCGImage(img1, maxWidth: 80)
        XCTAssertEqual(resized.width % 2, 0)
        XCTAssertEqual(resized.height % 2, 0)
        XCTAssertEqual(resized.width, 80)

        let img2 = ScreenRecorderEngine.resizeCGImage(makeSolidCGImage(width: 101, height: 61, color: .systemBlue), maxWidth: 80)
        let tmpGIF = FileManager.default.temporaryDirectory.appendingPathComponent("omnikit_test_\(UUID().uuidString).gif")
        defer { try? FileManager.default.removeItem(at: tmpGIF) }

        try ScreenRecorderEngine.encodeGIF(frames: [resized, img2], fps: 10, outputURL: tmpGIF)
        let data = try Data(contentsOf: tmpGIF)
        XCTAssertGreaterThan(data.count, 50)
        let header = String(data: data.prefix(6), encoding: .ascii)
        XCTAssertTrue(header == "GIF89a" || header == "GIF87a")
    }

    func testWindowSwitcherFuzzyFiltering() {
        let windows = [
            SwitchableWindowItem(windowID: 1, pid: 100, appName: "Visual Studio Code", windowTitle: "AppState.swift — OmniKit", width: 1200, height: 800, isOnScreen: true),
            SwitchableWindowItem(windowID: 2, pid: 101, appName: "Safari", windowTitle: "GitHub - awesome-mac", width: 1100, height: 760, isOnScreen: true),
            SwitchableWindowItem(windowID: 3, pid: 102, appName: "iTerm2", windowTitle: "zsh ~/workspace", width: 900, height: 600, isOnScreen: true)
        ]

        let hitTitle = WindowSwitcherEngine.filterWindows(windows, query: "awesome")
        XCTAssertEqual(hitTitle.first?.appName, "Safari")

        let hitApp = WindowSwitcherEngine.filterWindows(windows, query: "iterm")
        XCTAssertEqual(hitApp.first?.appName, "iTerm2")
    }

    func testMouseScrollEngineLeavesTrackpadAloneAndFlipsExternalMouse() {
        let cfg = MouseScrollConfig(enabled: true, reverseExternalWheelY: true, reverseExternalWheelX: false, speedMultiplier: 2.0)

        let trackpad = MouseScrollEngine.transformWheelDelta(deltaY: 5.0, deltaX: 1.0, isContinuous: true, config: cfg)
        XCTAssertFalse(trackpad.modified)
        XCTAssertEqual(trackpad.y, 5.0)

        let mouse = MouseScrollEngine.transformWheelDelta(deltaY: 3.0, deltaX: 1.0, isContinuous: false, config: cfg)
        XCTAssertTrue(mouse.modified)
        XCTAssertEqual(mouse.y, -6.0, accuracy: 0.001)
        XCTAssertEqual(mouse.x, 2.0, accuracy: 0.001)
    }

    func testTextExpanderEngineMacrosAndTriggerMatching() {
        let fixedDate = Date(timeIntervalSince1970: 1_700_000_000)
        let rules = [
            TextExpansionRule(trigger: ";ts", expansion: "TS={{timestamp}} CLIP={{clipboard}}", note: "test", isEnabled: true),
            TextExpansionRule(trigger: ";off", expansion: "disabled", note: "off", isEnabled: false)
        ]

        let match = TextExpanderEngine.matchSuffix(buffer: "hello ;ts", rules: rules, now: fixedDate, clipboardText: "ABC")
        XCTAssertNotNil(match)
        XCTAssertEqual(match?.expanded, "TS=1700000000 CLIP=ABC")

        let noMatch = TextExpanderEngine.matchSuffix(buffer: "hello ;off", rules: rules, now: fixedDate)
        XCTAssertNil(noMatch)

        let uuidExpanded = TextExpanderEngine.resolveMacros(in: "{{uuid}}", uuidProvider: { "mock-uuid-123" })
        XCTAssertEqual(uuidExpanded, "mock-uuid-123")
    }

    func testShortcutCheatsheetBitmaskFormatting() {
        XCTAssertEqual(ShortcutCheatsheetEngine.formatMenuShortcut(cmdChar: "c", modifiers: 0), "⌘C")
        XCTAssertEqual(ShortcutCheatsheetEngine.formatMenuShortcut(cmdChar: "a", modifiers: 1), "⇧⌘A")
        XCTAssertEqual(ShortcutCheatsheetEngine.formatMenuShortcut(cmdChar: "s", modifiers: 2), "⌥⌘S")
        // Bit 3 (8) = NO Command key
        XCTAssertEqual(ShortcutCheatsheetEngine.formatMenuShortcut(cmdChar: "k", modifiers: 4 | 8), "⌃K")
        XCTAssertNil(ShortcutCheatsheetEngine.formatMenuShortcut(cmdChar: "k", modifiers: 8))
    }

    func testWindowWorkspaceStorePersistence() throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("omnikit_ws_\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        let store = WindowWorkspaceStore(storageDirectory: tmpDir)
        store.savePreset(name: "Coding", entries: [
            WindowLayoutEntry(bundleID: "com.microsoft.VSCode", appName: "VS Code", relX: 0, relY: 0, relWidth: 0.6, relHeight: 1.0)
        ])

        let reloaded = WindowWorkspaceStore(storageDirectory: tmpDir)
        XCTAssertEqual(reloaded.presets.count, 1)
        XCTAssertEqual(reloaded.presets[0].name, "Coding")
        XCTAssertEqual(reloaded.presets[0].entries.first?.relWidth ?? 0, 0.6, accuracy: 0.001)
    }

    func testUSBInspectorEngineParsesSpeedsAndPowerAdapter() throws {
        let sampleJSON: [String: Any] = [
            "SPUSBDataType": [
                [
                    "_name": "USB31Bus",
                    "_items": [
                        [
                            "_name": "USB 2.0 Hub",
                            "manufacturer": "Generic",
                            "device_speed": "up_to_480 Mb/s",
                            "_items": [
                                [
                                    "_name": "NVMe SSD Enclosure",
                                    "manufacturer": "Samsung",
                                    "device_speed": "10 Gb/s"
                                ]
                            ]
                        ]
                    ]
                ]
            ],
            "SPThunderboltDataType": [
                [
                    "_name": "Apple Thunderbolt Bus 1",
                    "speed_key": "40 Gb/s"
                ]
            ],
            "SPPowerDataType": [
                [
                    "_name": "sppower_ac_charger_information",
                    "sppower_ac_charger_connected": "TRUE",
                    "sppower_ac_charger_watts": 96
                ]
            ]
        ]

        let data = try JSONSerialization.data(withJSONObject: sampleJSON)
        let snap = USBInspectorEngine.parseSystemProfilerJSON(usbData: data, thunderboltData: data, powerData: data)

        XCTAssertEqual(snap.usbDevices.count, 2)
        XCTAssertTrue(snap.usbDevices[0].speedTierLabel.contains("480 Mbps"))
        XCTAssertTrue(snap.usbDevices[1].speedTierLabel.contains("10 Gbps"))
        XCTAssertEqual(snap.thunderboltDevices.count, 1)
        XCTAssertTrue(snap.powerAdapter.isConnected)
        XCTAssertEqual(snap.powerAdapter.watts, 96)
    }

    func testDiskLensEngineScansNestedSizesDescending() throws {
        let tmpDir = FileManager.default.temporaryDirectory.appendingPathComponent("omnikit_disklens_\(UUID().uuidString)")
        let subDir = tmpDir.appendingPathComponent("big_folder")
        try FileManager.default.createDirectory(at: subDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmpDir) }

        try Data(repeating: 0xAA, count: 1024).write(to: tmpDir.appendingPathComponent("small.bin"))
        try Data(repeating: 0xBB, count: 8192).write(to: subDir.appendingPathComponent("large.bin"))

        let tree = DiskLensEngine.scanDirectory(tmpDir, maxDepth: 2)
        XCTAssertEqual(tree.children.count, 2)
        XCTAssertEqual(tree.children[0].name, "big_folder")
        XCTAssertGreaterThanOrEqual(tree.children[0].sizeBytes, 8192)
        XCTAssertGreaterThanOrEqual(tree.sizeBytes, 9216)
    }

    private func makeSolidCGImage(width: Int, height: Int, color: NSColor) -> CGImage {
        let cs = CGColorSpaceCreateDeviceRGB()
        let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: cs,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        ctx.setFillColor(color.cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return ctx.makeImage()!
    }
}
