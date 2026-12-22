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

    func testAuditRegressionsClipboardCursorUUIDAndAutomationEdges() {
        // Clipboard containing literal {{cursor}} must NOT be stripped or move the caret
        let clipOut = TextExpanderEngine.expandTemplate(
            "prefix [{{cursor}}] {{clipboard}}",
            clipboardText: "literal {{cursor}} text"
        )
        XCTAssertEqual(clipOut.text, "prefix [] literal {{cursor}} text")
        XCTAssertEqual(clipOut.cursorOffsetFromEnd, "] literal {{cursor}} text".count)

        // Multiple {{uuid}} tokens without explicit uuidString must be distinct lowercase UUIDs
        let uuidOut = TextExpanderEngine.expandTemplate("{{uuid}}|{{uuid}}")
        let parts = uuidOut.text.split(separator: "|").map(String.init)
        XCTAssertEqual(parts.count, 2)
        XCTAssertNotEqual(parts[0], parts[1])
        XCTAssertEqual(parts[0], parts[0].lowercased())

        // externalDisplayConnected matches 0->1 and 2->3
        let dispRule = AutomationRule(
            name: "Display",
            isEnabled: true,
            trigger: .externalDisplayConnected,
            action: .showToast("connected")
        )
        XCTAssertEqual(AutomationTriggerEngine.evaluate(event: .displayChanged(previousCount: 0, currentCount: 1), rules: [dispRule], lastFiredAt: [:]).count, 1)
        XCTAssertEqual(AutomationTriggerEngine.evaluate(event: .displayChanged(previousCount: 2, currentCount: 3), rules: [dispRule], lastFiredAt: [:]).count, 1)

        // batteryLow suppressed when onAC == true (e.g. Optimized Battery Charging hold)
        let batRule = AutomationRule(
            name: "Low",
            isEnabled: true,
            trigger: .batteryLow(threshold: 20),
            action: .showToast("low")
        )
        XCTAssertTrue(AutomationTriggerEngine.evaluate(event: .batteryLevel(percent: 15, isCharging: false, onAC: true), rules: [batRule], lastFiredAt: [:]).isEmpty)
        XCTAssertEqual(AutomationTriggerEngine.evaluate(event: .batteryLevel(percent: 15, isCharging: false, onAC: false), rules: [batRule], lastFiredAt: [:]).count, 1)
    }
}
