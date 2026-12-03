import XCTest
@testable import OmniKitCore

final class OpenSourceV1Tests: XCTestCase {
    func testOmniL10nRuntimeBilingualSwitching() {
        XCTAssertEqual(OmniL10n.resolvedLanguage(for: .en), .en)
        XCTAssertEqual(OmniL10n.resolvedLanguage(for: .zhHans), .zhHans)
        XCTAssertEqual(OmniL10n.tr("设置", "Settings", lang: .en), "Settings")
        XCTAssertEqual(OmniL10n.tr("设置", "Settings", lang: .zhHans), "设置")
        XCTAssertEqual(OmniL10n.resolvedLanguage(for: .system, preferredLanguages: ["en-US"]), .en)
        XCTAssertEqual(OmniL10n.resolvedLanguage(for: .system, preferredLanguages: ["zh-Hans-CN"]), .zhHans)

        for mod in OmniModuleDescriptor.all {
            XCTAssertFalse(OmniL10n.moduleName(mod, lang: .en).isEmpty)
            XCTAssertFalse(OmniL10n.moduleSubtitle(mod, lang: .en).isEmpty)
        }
        for tile in PopoverTileID.allCases {
            XCTAssertFalse(OmniL10n.tileTitle(tile, lang: .en).isEmpty)
        }
        for perm in SystemPermission.allCases {
            XCTAssertFalse(OmniL10n.permissionTitle(perm, lang: .en).isEmpty)
            XCTAssertFalse(OmniL10n.permissionReason(perm, lang: .en).isEmpty)
        }
    }

    func testCommandFrecencyStoreOrderingAndDecay() {
        let store = CommandFrecencyStore(defaultsKey: nil)
        let now = Date(timeIntervalSince1970: 1_750_000_000)

        store.recordUse(id: "tool.old", now: now.addingTimeInterval(-10 * 86_400))
        store.recordUse(id: "tool.recent", now: now.addingTimeInterval(-120))
        store.recordUse(id: "tool.recent", now: now.addingTimeInterval(-30))

        XCTAssertGreaterThan(
            store.frecencyBoost(for: "tool.recent", now: now),
            store.frecencyBoost(for: "tool.old", now: now)
        )
        XCTAssertEqual(store.topIDs(limit: 2, now: now), ["tool.recent", "tool.old"])
    }

    func testLunarCalendarFestivalAndGridPopulation() {
        // 2026-02-17 is Chinese New Year (正月初一)
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Shanghai") ?? .current
        let cnyComps = DateComponents(year: 2026, month: 2, day: 17, hour: 12)
        if let cnyDate = cal.date(from: cnyComps) {
            let sub = CalendarMeetingEngine.lunarSubtitle(for: cnyDate)
            XCTAssertEqual(sub.text, "春节")
            XCTAssertTrue(sub.isFestival)
        }

        // 2026-10-01 is National Day (国庆)
        let natComps = DateComponents(year: 2026, month: 10, day: 1, hour: 12)
        if let natDate = cal.date(from: natComps) {
            let sub = CalendarMeetingEngine.lunarSubtitle(for: natDate)
            XCTAssertEqual(sub.text, "国庆")
            XCTAssertTrue(sub.isFestival)
        }

        let grid = CalendarMeetingEngine.buildMonthGrid(year: 2026, month: 12)
        XCTAssertEqual(grid.count, 42)
        XCTAssertTrue(grid.allSatisfy { !$0.lunarLabel.isEmpty })
    }

    func testConfigBackupV1CompatibilityAndV2RoundTrip() throws {
        // v1 JSON without any v2 optional fields
        let rcData = try JSONEncoder().encode(RightClickHelperConfig())
        let rcJSON = String(data: rcData, encoding: .utf8) ?? "{}"
        let v1JSON = """
        {
          "schemaVersion": 1,
          "exportedAt": "2026-11-30T10:00:00Z",
          "enabledModules": ["systemMonitor", "screenshot"],
          "appearanceMode": "dark",
          "showCPUInMenuBar": true,
          "showGPUInMenuBar": false,
          "showMemoryInMenuBar": true,
          "showNetInMenuBar": true,
          "showDiskIOInMenuBar": false,
          "showBatteryInMenuBar": true,
          "popoverTileIDs": ["screenshot", "clipboard"],
          "hostsProfiles": [],
          "snippets": [],
          "scratchpadNotes": [],
          "rightClickConfig": \(rcJSON)
        }
        """
        let decodedV1 = try ConfigBackupEngine.decode(Data(v1JSON.utf8))
        XCTAssertEqual(decodedV1.schemaVersion, 1)
        XCTAssertNil(decodedV1.hotkeyOverrides)
        XCTAssertNil(decodedV1.appLanguage)

        // v2 full round-trip
        let v2 = OmniKitConfigBackup(
            enabledModules: ["systemMonitor", "miniCalendar"],
            appearanceMode: "system",
            showCPUInMenuBar: true,
            showGPUInMenuBar: true,
            showMemoryInMenuBar: true,
            showNetInMenuBar: false,
            showDiskIOInMenuBar: false,
            showBatteryInMenuBar: false,
            popoverTileIDs: ["miniCalendar"],
            hostsProfiles: [],
            snippets: [],
            scratchpadNotes: [],
            rightClickConfig: RightClickHelperConfig(),
            activeRolePreset: "minimalDaily",
            appLanguage: "en",
            enableMenuBarCollapse: true,
            menuBarAutoRehideSeconds: 15,
            showNextMeetingInMenuBar: true,
            hotkeyOverrides: [HotkeyBackupEntry(actionRawValue: 27, keyCode: 8, carbonModifiers: 2304)],
            disabledHotkeys: [26],
            textExpanderEnabled: true,
            textExpanderRules: [TextExpansionRule(trigger: ";sig", expansion: "Best, OmniKit")]
        )
        let encoded = try ConfigBackupEngine.encode(v2)
        let decodedV2 = try ConfigBackupEngine.decode(encoded)
        XCTAssertEqual(decodedV2.schemaVersion, 2)
        XCTAssertEqual(decodedV2.appLanguage, "en")
        XCTAssertEqual(decodedV2.hotkeyOverrides?.first?.actionRawValue, 27)
        XCTAssertEqual(decodedV2.disabledHotkeys, [26])
        XCTAssertEqual(decodedV2.textExpanderEnabled, true)
        XCTAssertEqual(decodedV2.textExpanderRules?.first?.trigger, ";sig")
    }

    func testReleaseUpdateCheckerParsing() {
        let payload = """
        {
          "tag_name": "v1.2.0",
          "body": "Performance & localization polish",
          "html_url": "https://github.com/Rouzzf/OmniKit/releases/tag/v1.2.0",
          "assets": [
            {
              "name": "SHA256SUMS.txt",
              "browser_download_url": "https://github.com/Rouzzf/OmniKit/releases/download/v1.2.0/SHA256SUMS.txt"
            },
            {
              "name": "OmniKit-v1.2.0-universal.dmg",
              "browser_download_url": "https://github.com/Rouzzf/OmniKit/releases/download/v1.2.0/OmniKit-v1.2.0-universal.dmg"
            }
          ]
        }
        """
        let updateInfo = ReleaseUpdateChecker.parseLatestRelease(from: Data(payload.utf8), currentVersion: "1.0.0")
        XCTAssertNotNil(updateInfo)
        XCTAssertEqual(updateInfo?.latestVersion, "1.2.0")
        XCTAssertTrue(updateInfo?.isUpdateAvailable ?? false)
        XCTAssertEqual(updateInfo?.dmgDownloadURL?.lastPathComponent, "OmniKit-v1.2.0-universal.dmg")

        let upToDate = ReleaseUpdateChecker.parseLatestRelease(from: Data(payload.utf8), currentVersion: "1.2.0")
        XCTAssertFalse(upToDate?.isUpdateAvailable ?? true)
    }

    func testScreenRecordingConfigCountdownAndMicBackwardCompat() throws {
        let legacyJSON = """
        {"format":"mp4","fps":24,"maxWidth":1280,"showKeystrokes":false,"recordSystemAudio":true,"copyToClipboardOnFinish":true}
        """
        let decodedLegacy = try JSONDecoder().decode(ScreenRecordingConfig.self, from: Data(legacyJSON.utf8))
        XCTAssertEqual(decodedLegacy.countdownSeconds, 0)
        XCTAssertFalse(decodedLegacy.recordMicrophone)

        var cfg = ScreenRecordingConfig()
        cfg.countdownSeconds = 3
        cfg.recordMicrophone = true
        let roundTrip = try JSONDecoder().decode(ScreenRecordingConfig.self, from: JSONEncoder().encode(cfg))
        XCTAssertEqual(roundTrip.countdownSeconds, 3)
        XCTAssertTrue(roundTrip.recordMicrophone)
    }
}
