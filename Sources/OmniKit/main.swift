import AppKit
import CoreGraphics
import Foundation
import OmniKitCore

signal(SIGPIPE, SIG_IGN)

if CommandLine.arguments.contains("--smoke-test") {
    let isHeadlessCI = (ProcessInfo.processInfo.environment["CI"] != nil)
        || (CGSessionCopyCurrentDictionary() == nil)
    if !isHeadlessCI {
        _ = NSApplication.shared
    }
    MainActor.assumeIsolated {
        let state = AppState(smokeTestMode: true)
        state.sampleOnce(sync: true)
        state.sampleOnce(sync: true)
        state.sampleOnce(sync: true)
        state.refreshProcessTopLists()
        state.trafficService.sampleInterfacesNow()
        if !isHeadlessCI {
            let menuBar = MenuBarController(appState: state)
            menuBar.syncStatusItemLength()
            guard let statusButton = menuBar.statusButton,
                  statusButton.frame.width >= 60,
                  statusButton.frame.height >= 20 else {
                fputs("Smoke test failed: invalid status bar button frame \(String(describing: menuBar.statusButton?.frame))\n", stderr)
                exit(1)
            }
            let popoverHeight = menuBar.debugPopover.contentViewController?.preferredContentSize.height ?? 0
            guard popoverHeight >= 560 else {
                fputs("Smoke test failed: invalid popover preferredContentSize.height \(popoverHeight)\n", stderr)
                exit(1)
            }
        }
        let reqData = Data("GET http://omnikit.local/test HTTP/1.1\r\nHost: omnikit.local\r\n\r\n".utf8)
        _ = HTTPPacketParser.parseRequestHead(reqData)
        _ = ClipboardIntentDetector.detect(from: "1700000000")
        _ = ClipboardIntentDetector.detect(from: "2026-11-29 21:30:00")
        _ = ClipboardIntentDetector.detect(from: "0xFF")
        _ = ClipboardIntentDetector.detect(from: "1024 * 64")
        _ = FuzzySearch.score(query: "sjc", candidate: OmniL10n.loc("时间戳转换"))
        _ = DevToolsExtrasEngine.convertNumberBase("255", fromBase: 10)
        _ = DevToolsExtrasEngine.generateQRCode(text: "https://omnikit.app")
        _ = SystemCleanerEngine.defaultCategories()
        _ = state.buildCommandActions()
        _ = OmniModuleDescriptor.all
        _ = RolePresetEngine.spec(for: .minimalDaily)
        print("OK")
    }
    exit(0)
}

if let idx = CommandLine.arguments.firstIndex(of: "--render-previews"),
   idx + 1 < CommandLine.arguments.count {
    let outDir = CommandLine.arguments[idx + 1]
    _ = NSApplication.shared
    MainActor.assumeIsolated {
        PreviewSnapshotRenderer.renderAll(to: outDir)
    }
    print("PREVIEWS_RENDERED")
    exit(0)
}

if let bundleID = Bundle.main.bundleIdentifier, !bundleID.isEmpty {
    let currentPID = ProcessInfo.processInfo.processIdentifier
    let runningPeers = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
        .filter { $0.processIdentifier != currentPID }
    if let existing = runningPeers.first {
        existing.activate(options: [])
        DistributedNotificationCenter.default().postNotificationName(
            Notification.Name("com.omnikit.app.reopen"),
            object: nil,
            userInfo: nil,
            deliverImmediately: true
        )
        exit(0)
    }
}

let app = NSApplication.shared
let delegate = MainActor.assumeIsolated { AppDelegate() }
app.delegate = delegate
app.run()
