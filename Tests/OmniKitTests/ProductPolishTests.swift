import XCTest
@testable import OmniKitCore

final class ProductPolishTests: XCTestCase {
    func testRolePresetsContainExpectedModulesAndOrdering() {
        let minimal = RolePresetEngine.spec(for: .minimalDaily)
        let dev = RolePresetEngine.spec(for: .fullStackDev)
        let designer = RolePresetEngine.spec(for: .designerVisual)
        let all = RolePresetEngine.spec(for: .allInOne)

        XCTAssertFalse(minimal.enabledModules.isEmpty)
        XCTAssertFalse(dev.enabledModules.isEmpty)
        XCTAssertFalse(designer.enabledModules.isEmpty)
        XCTAssertEqual(all.enabledModules.count, ModuleID.allCases.count)

        XCTAssertTrue(minimal.enabledModules.contains(.miniCalendar))
        XCTAssertTrue(dev.enabledModules.contains(.miniCalendar))
        XCTAssertTrue(all.enabledModules.contains(.miniCalendar))
        XCTAssertLessThan(minimal.enabledModules.count, all.enabledModules.count)

        for kind in RolePresetKind.allCases {
            let spec = RolePresetEngine.spec(for: kind)
            XCTAssertFalse(kind.title.isEmpty)
            XCTAssertFalse(spec.popoverTiles.isEmpty)
        }
    }

    func testCalendarMeetingLinkExtraction() {
        let samples: [(String, String)] = [
            ("Join Zoom: https://us02web.zoom.us/j/123456789?pwd=xyz", "zoom.us"),
            ("Google Meet link https://meet.google.com/abc-defg-hij please join", "meet.google.com"),
            ("Teams: https://teams.microsoft.com/l/meetup-join/19%3ameeting_abc", "teams.microsoft.com"),
            ("腾讯会议：https://meeting.tencent.com/dm/AbCdEfGh1234", "meeting.tencent.com"),
            ("飞书会议 https://vc.feishu.cn/j/123456789", "vc.feishu.cn")
        ]

        for (text, expectedHost) in samples {
            let extracted = CalendarMeetingEngine.extractMeetingLink(from: text)
            XCTAssertNotNil(extracted, "Expected meeting link for \(expectedHost)")
            XCTAssertFalse(extracted?.provider.isEmpty ?? true)
            XCTAssertTrue(extracted?.url.absoluteString.contains(expectedHost) ?? false)
        }

        XCTAssertNil(CalendarMeetingEngine.extractMeetingLink(from: "No link here https://example.com/docs"))
    }

    func testBuildMonthGridContains42CellsAndTodayMarker() {
        var comps = DateComponents()
        comps.year = 2026
        comps.month = 5
        comps.day = 15
        comps.hour = 12
        let calendar = Calendar(identifier: .gregorian)
        guard let refToday = calendar.date(from: comps) else {
            XCTFail("Failed to construct reference date")
            return
        }

        let grid = CalendarMeetingEngine.buildMonthGrid(year: 2026, month: 5, referenceToday: refToday)
        XCTAssertEqual(grid.count, 42)

        let inMonthCells = grid.filter { $0.isInCurrentMonth }
        XCTAssertEqual(inMonthCells.count, 31)
        XCTAssertEqual(inMonthCells.first?.dayNumber, 1)
        XCTAssertEqual(inMonthCells.last?.dayNumber, 31)

        let todayCells = grid.filter { $0.isToday }
        XCTAssertEqual(todayCells.count, 1)
        XCTAssertEqual(todayCells.first?.dayNumber, 15)
    }

    func testRelativeCountdownLabels() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let upcoming = now.addingTimeInterval(15 * 60)
        let ongoingStart = now.addingTimeInterval(-10 * 60)
        let ongoingEnd = now.addingTimeInterval(20 * 60)
        let endedStart = now.addingTimeInterval(-90 * 60)
        let endedEnd = now.addingTimeInterval(-30 * 60)

        let upcomingLabel = CalendarMeetingEngine.relativeCountdownLabel(to: upcoming, endDate: nil, now: now)
        let ongoingLabel = CalendarMeetingEngine.relativeCountdownLabel(to: ongoingStart, endDate: ongoingEnd, now: now)
        let endedLabel = CalendarMeetingEngine.relativeCountdownLabel(to: endedStart, endDate: endedEnd, now: now)

        XCTAssertFalse(upcomingLabel.isEmpty)
        XCTAssertFalse(ongoingLabel.isEmpty)
        XCTAssertFalse(endedLabel.isEmpty)
        XCTAssertNotEqual(upcomingLabel, ongoingLabel)
    }

    func testScreenRecordingConfigCodableRoundTripWithSystemAudio() throws {
        var config = ScreenRecordingConfig()
        config.recordSystemAudio = false
        config.fps = 60
        config.showKeystrokes = true

        let data = try JSONEncoder().encode(config)
        let decoded = try JSONDecoder().decode(ScreenRecordingConfig.self, from: data)
        XCTAssertEqual(decoded, config)
        XCTAssertFalse(decoded.recordSystemAudio)
        XCTAssertEqual(decoded.fps, 60)
        XCTAssertTrue(decoded.showKeystrokes)
    }
}
