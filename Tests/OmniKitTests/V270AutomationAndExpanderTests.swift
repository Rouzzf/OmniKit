import Foundation
@testable import OmniKitCore
import XCTest

final class V270AutomationAndExpanderTests: XCTestCase {
    // MARK: - TextExpanderEngine

    func testTextExpanderTemplateVariablesAndCursorPosition() {
        var comps = DateComponents()
        comps.year = 2026
        comps.month = 12
        comps.day = 22
        comps.hour = 14
        comps.minute = 30
        comps.timeZone = TimeZone.current
        let date = Calendar.current.date(from: comps)!

        let out = TextExpanderEngine.expandTemplate(
            "Hi {{clipboard}} ({{date}} {{time}}) [{{cursor}}] {{uuid}}",
            now: date,
            clipboardText: "Alice",
            uuidString: "TEST-UUID"
        )
        XCTAssertEqual(out.text, "Hi Alice (2026-12-22 14:30) [] TEST-UUID")
        // Characters after {{cursor}} are "] TEST-UUID" (11 chars)
        XCTAssertEqual(out.cursorOffsetFromEnd, 11)
    }

    func testTextExpanderTriggerBoundaryAndLongestMatch() {
        let snippets = [
            SnippetItem(title: "Mail", keyword: "mail", content: "me@example.com"),
            SnippetItem(title: "Mail Work", keyword: "mailw", content: "work@example.com"),
            SnippetItem(title: "Explicit", keyword: "//sig", content: "Best regards")
        ]

        // Start of buffer
        XCTAssertEqual(
            TextExpanderEngine.matchTrigger(in: ";mail", snippets: snippets, defaultPrefix: ";")?.snippet.title,
            "Mail"
        )
        // Word boundary (space)
        XCTAssertEqual(
            TextExpanderEngine.matchTrigger(in: "contact ;mailw", snippets: snippets, defaultPrefix: ";")?.snippet.title,
            "Mail Work"
        )
        // Attached to preceding word character -> must NOT trigger
        XCTAssertNil(
            TextExpanderEngine.matchTrigger(in: "abc;mail", snippets: snippets, defaultPrefix: ";")
        )
        // Explicit prefix bypasses defaultPrefix
        XCTAssertEqual(
            TextExpanderEngine.matchTrigger(in: "hello //sig", snippets: snippets, defaultPrefix: ";")?.snippet.title,
            "Explicit"
        )
    }

    // MARK: - AutomationTriggerEngine & Store

    func testAutomationTriggerEvaluationCooldownAndDailyDedupe() {
        let sceneID = AutomationTriggerEngine.deepCodingSceneID
        let displayRule = AutomationRule(
            id: UUID(),
            name: "Display",
            isEnabled: true,
            trigger: .externalDisplayConnected,
            action: .activateScene(sceneID),
            cooldownSeconds: 60
        )
        let disabledRule = AutomationRule(
            id: UUID(),
            name: "Disabled",
            isEnabled: false,
            trigger: .externalDisplayConnected,
            action: .setFocusMode(true)
        )
        let dailyRule = AutomationRule(
            id: UUID(),
            name: "Daily",
            isEnabled: true,
            trigger: .dailyTime(hour: 9, minute: 0),
            action: .showToast("Morning"),
            cooldownSeconds: 60
        )

        let now = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: 9, minute: 0))!
        let fired1 = AutomationTriggerEngine.evaluate(
            event: .displayChanged(previousCount: 1, currentCount: 2),
            rules: [displayRule, disabledRule],
            lastFiredAt: [:],
            now: now
        )
        XCTAssertEqual(fired1.map(\.id), [displayRule.id])

        // Within cooldown -> suppressed
        let firedCooldown = AutomationTriggerEngine.evaluate(
            event: .displayChanged(previousCount: 1, currentCount: 2),
            rules: [displayRule],
            lastFiredAt: [displayRule.id: now.addingTimeInterval(-10)],
            now: now
        )
        XCTAssertTrue(firedCooldown.isEmpty)

        // Daily rule fires once per day
        let dailyFirst = AutomationTriggerEngine.evaluate(
            event: .clockTick(date: now),
            rules: [dailyRule],
            lastFiredAt: [:],
            now: now
        )
        XCTAssertEqual(dailyFirst.count, 1)

        let dailySecondSameDay = AutomationTriggerEngine.evaluate(
            event: .clockTick(date: now),
            rules: [dailyRule],
            lastFiredAt: [dailyRule.id: now.addingTimeInterval(-120)],
            now: now
        )
        XCTAssertTrue(dailySecondSameDay.isEmpty)
    }

    func testAutomationTriggerStorePersistenceAndCorruptBackup() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("OmniKitAutoTest_\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        try Data("{not json".utf8).write(to: dir.appendingPathComponent("automation_rules.json"))
        let store = AutomationTriggerStore(storageDirectory: dir)
        XCTAssertFalse(store.scenes.isEmpty)
        XCTAssertFalse(store.rules.isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: dir.appendingPathComponent("automation_rules.corrupt.json").path))

        let custom = WorkspaceScene(name: "Writing", focusModeEnabled: true, keepAwakeEnabled: false, menuBarCollapsed: true)
        store.addScene(custom)
        let reloaded = AutomationTriggerStore(storageDirectory: dir)
        XCTAssertTrue(reloaded.scenes.contains(where: { $0.id == custom.id && $0.name == "Writing" }))
    }

    // MARK: - OmniURLSchemeEngine

    func testOmniURLSchemeRoundTripAndRejection() {
        let sampleID = UUID(uuidString: "5C000001-0000-4000-8000-000000000001")!
        let cases: [OmniDeepLinkAction] = [
            .capture(mode: "long"),
            .translate(text: "Hello world"),
            .focus(state: "toggle"),
            .keepAwake(state: "on"),
            .scene(id: sampleID, name: nil),
            .workflow(id: nil, name: "OCR"),
            .tool(name: "devJSON", input: "{\"a\":1}"),
            .palette(query: "clip"),
            .menuBar(state: "collapse")
        ]
        for action in cases {
            let str = OmniURLSchemeEngine.urlString(for: action)
            let url = URL(string: str)!
            XCTAssertEqual(OmniURLSchemeEngine.parse(url), action, "Round-trip failed for \(str)")
        }

        XCTAssertNil(OmniURLSchemeEngine.parse(URL(string: "https://example.com/capture?mode=region")!))
        XCTAssertNil(OmniURLSchemeEngine.parse(URL(string: "omnikit://capture?mode=invalid")!))
        XCTAssertNil(OmniURLSchemeEngine.parse(URL(string: "omnikit://unknown")!))
        XCTAssertNil(OmniURLSchemeEngine.parse(URL(string: "omnikit://workflow")!))
    }
}
