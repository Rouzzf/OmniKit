import AppKit
import OmniKitCore
import SwiftUI

@MainActor
enum PreviewSnapshotRenderer {
    static func renderAll(to directoryPath: String) {
        let outDir = URL(fileURLWithPath: directoryPath, isDirectory: true)
        try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

        let appState = AppState(smokeTestMode: true)
        let savedAppearance = appState.appearanceMode
        let savedLanguage = appState.appLanguage
        defer {
            appState.appearanceMode = savedAppearance
            appState.appLanguage = savedLanguage
        }
        appState.appLanguage = .zhHans
        appState.sampleOnce(sync: true)
        appState.sampleOnce(sync: true)
        appState.sampleOnce(sync: true)
        appState.applySanitizedPreviewNetwork()
        appState.refreshProcessTopLists()
        appState.trafficService.sampleInterfacesNow()

        let previewPorts = [
            PortEntry(pid: appState.topCPUProcesses.first?.pid ?? 1001, processName: appState.topCPUProcesses.first?.name ?? "proxy-daemon", user: "demo", port: 7897, address: "127.0.0.1", protocolName: "TCP", ipVersion: "IPv4"),
            PortEntry(pid: 3002, processName: "node", user: "demo", port: 3000, address: "*", protocolName: "TCP", ipVersion: "IPv4")
        ]
        let topPID = appState.topCPUProcesses.first?.pid ?? ProcessInfo.processInfo.processIdentifier
        let topName = appState.topCPUProcesses.first?.name ?? "OmniKit"
        let previewConns = [
            NetworkConnectionEntry(pid: topPID, processName: topName, protocolName: "TCP", ipVersion: "IPv4", localEndpoint: "192.168.1.100:54120", remoteEndpoint: "203.0.113.42:443", state: "ESTABLISHED", routeBadge: "🌐 公网外连"),
            NetworkConnectionEntry(pid: topPID, processName: topName, protocolName: "TCP", ipVersion: "IPv4", localEndpoint: "127.0.0.1:58454", remoteEndpoint: "127.0.0.1:7897", state: "ESTABLISHED", routeBadge: "代理 -> proxy-daemon:7897")
        ]
        let previewTrafficProcs = [
            ProcessTrafficInfo(pid: topPID, processName: topName, downloadBps: 185_400, uploadBps: 24_800, totalBytesIn: 14_500_000, totalBytesOut: 2_300_000, connectionCount: 2, listeningPorts: [7897], protocols: ["TCP"], remoteEndpointsPreview: ["203.0.113.42:443", "127.0.0.1:7897"])
        ]
        appState.trafficService.applyPreviewData(
            publicIP: PublicIPInfo(ip: "203.0.113.42", country: "瑞士", countryCode: "CH", region: "苏黎世", city: "苏黎世", isp: "Example Transit", asn: "AS64512", timezone: "Europe/Zurich", latencyMs: 68),
            domesticIP: PublicIPInfo(ip: "198.51.100.18", country: "中国", countryCode: "CN", region: "示例省", city: "示例城市", isp: "Example Telecom", latencyMs: 18),
            gateway: "192.168.1.1",
            dns: ["223.5.5.5", "192.168.1.1"],
            processes: previewTrafficProcs,
            connections: previewConns,
            ports: previewPorts,
            geoLabels: ["203.0.113.42": "🇨🇭 瑞士 · 苏黎世 · Example Transit"]
        )

        // 0. Real NSStatusBarButton Menu Bar captures (Dark & Light)
        let savedCPU = appState.showCPUInMenuBar
        let savedGPU = appState.showGPUInMenuBar
        let savedMem = appState.showMemoryInMenuBar
        let savedNet = appState.showNetInMenuBar
        let savedDisk = appState.showDiskIOInMenuBar
        let savedBattery = appState.showBatteryInMenuBar

        let menuBar = MenuBarController(appState: appState)
        appState.showCPUInMenuBar = true
        appState.showMemoryInMenuBar = true
        appState.showGPUInMenuBar = false
        appState.showNetInMenuBar = false
        appState.showDiskIOInMenuBar = false
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        menuBar.syncStatusItemLength()
        captureStatusBarButton(
            menuBar.statusButton,
            appState: appState,
            backgroundHex: "#1C1C20",
            appearance: NSAppearance(named: .darkAqua),
            to: outDir.appendingPathComponent("00_menubar_default_dark.png")
        )

        appState.showGPUInMenuBar = true
        appState.showNetInMenuBar = true
        appState.showDiskIOInMenuBar = true
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        menuBar.syncStatusItemLength()
        captureStatusBarButton(
            menuBar.statusButton,
            appState: appState,
            backgroundHex: "#EAECEF",
            appearance: NSAppearance(named: .aqua),
            to: outDir.appendingPathComponent("00_menubar_full_light.png")
        )

        appState.showCPUInMenuBar = savedCPU
        appState.showGPUInMenuBar = savedGPU
        appState.showMemoryInMenuBar = savedMem
        appState.showNetInMenuBar = savedNet
        appState.showDiskIOInMenuBar = savedDisk
        appState.showBatteryInMenuBar = savedBattery

        // 1. Real NSPopoverFrame captures (Dark & Light)
        captureRealPopover(
            appState: appState,
            appearanceMode: .dark,
            to: outDir.appendingPathComponent("01_popover_dark.png")
        )

        captureRealPopover(
            appState: appState,
            appearanceMode: .light,
            to: outDir.appendingPathComponent("02_popover_light.png")
        )

        // 2. Command Palette with Inline JSON Preview
        appState.appearanceMode = .dark
        let paletteState = CommandPaletteState()
        paletteState.appearanceMode = .dark
        paletteState.actions = appState.buildCommandActions()
        paletteState.clipboardMatches = ClipboardIntentDetector.detect(from: #"{"name":"OmniKit","version":"2.0","features":["JSON","Raycast","Screenshot"],"port":8888}"#)
        paletteState.clipboardPreviewText = #"{"name":"OmniKit","version":"2.0",...}"#
        renderHostingView(
            CommandPaletteView(
                state: paletteState,
                aiService: appState.aiService,
                onExecute: { _ in },
                onCopyValue: { _ in },
                onOpenTool: { _ in },
                onConfigureAI: {},
                onRevealFile: { _ in },
                onQuickLookFile: { _ in },
                onAddToDropShelf: { _ in },
                onQueryOrScopeChanged: {},
                onSelectionChanged: {}
            )
            .frame(width: 700, height: 468),
            size: NSSize(width: 700, height: 468),
            appearance: NSAppearance(named: .darkAqua),
            to: outDir.appendingPathComponent("03_palette_preview_dark.png")
        )

        // 3. Real StandaloneToolWindow captures (including NSThemeFrame traffic lights!)
        renderStandaloneWindow(
            tool: .devJSON,
            initialInput: #"{"service":"OmniKit","status":"ok","metrics":{"cpu":14.2,"mem":"8.4 GB"}}"#,
            appState: appState,
            size: NSSize(width: 880, height: 560),
            appearance: .dark,
            pinned: true,
            to: outDir.appendingPathComponent("04_json_window_dark.png")
        )

        appState.systemMonitorTab = 0
        renderStandaloneWindow(
            tool: .systemMonitor,
            initialInput: nil,
            appState: appState,
            size: NSSize(width: 980, height: 640),
            appearance: .dark,
            pinned: false,
            to: outDir.appendingPathComponent("05_sysmon_window_dark.png")
        )

        appState.systemMonitorTab = 1
        renderStandaloneWindow(
            tool: .systemMonitor,
            initialInput: nil,
            appState: appState,
            size: NSSize(width: 1060, height: 640),
            appearance: .dark,
            pinned: false,
            to: outDir.appendingPathComponent("09_sysmon_processes_dark.png")
        )
        appState.systemMonitorTab = 0

        renderStandaloneWindow(
            tool: .trafficMonitor,
            initialInput: nil,
            appState: appState,
            size: NSSize(width: 1020, height: 640),
            appearance: .dark,
            pinned: false,
            to: outDir.appendingPathComponent("10_traffic_window_dark.png")
        )

        renderStandaloneWindow(
            tool: .packetCapture,
            initialInput: nil,
            appState: appState,
            size: NSSize(width: 980, height: 620),
            appearance: .dark,
            pinned: false,
            to: outDir.appendingPathComponent("06_packet_window_dark.png")
        )

        renderStandaloneWindow(
            tool: .settings(2),
            initialInput: nil,
            appState: appState,
            size: NSSize(width: 860, height: 560),
            appearance: .light,
            pinned: false,
            to: outDir.appendingPathComponent("07_settings_window_light.png")
        )

        renderStandaloneWindow(
            tool: .tunnelManager,
            initialInput: nil,
            appState: appState,
            size: NSSize(width: 1020, height: 640),
            appearance: .dark,
            pinned: false,
            to: outDir.appendingPathComponent("11_tunnel_window_dark.png")
        )

        renderStandaloneWindow(
            tool: .translator,
            initialInput: "OmniKit is a native macOS developer utility suite.",
            appState: appState,
            size: NSSize(width: 880, height: 600),
            appearance: .dark,
            pinned: false,
            to: outDir.appendingPathComponent("12_translator_window_dark.png")
        )

        renderStandaloneWindow(
            tool: .rightClickHelper,
            initialInput: nil,
            appState: appState,
            size: NSSize(width: 880, height: 600),
            appearance: .dark,
            pinned: false,
            to: outDir.appendingPathComponent("13_rightclick_window_dark.png")
        )

        renderStandaloneWindow(
            tool: .appUninstaller,
            initialInput: nil,
            appState: appState,
            size: NSSize(width: 980, height: 640),
            appearance: .dark,
            pinned: false,
            to: outDir.appendingPathComponent("14_uninstaller_window_dark.png")
        )

        renderStandaloneWindow(
            tool: .systemCleaner,
            initialInput: nil,
            appState: appState,
            size: NSSize(width: 920, height: 620),
            appearance: .dark,
            pinned: false,
            to: outDir.appendingPathComponent("15_cleaner_window_dark.png")
        )

        renderStandaloneWindow(
            tool: .focusTimer,
            initialInput: nil,
            appState: appState,
            size: NSSize(width: 740, height: 560),
            appearance: .dark,
            pinned: false,
            to: outDir.appendingPathComponent("16_focus_window_dark.png")
        )

        renderStandaloneWindow(
            tool: .scratchpad,
            initialInput: nil,
            appState: appState,
            size: NSSize(width: 760, height: 560),
            appearance: .dark,
            pinned: false,
            to: outDir.appendingPathComponent("17_scratchpad_window_dark.png")
        )

        renderStandaloneWindow(
            tool: .appUpdater,
            initialInput: nil,
            appState: appState,
            size: NSSize(width: 880, height: 600),
            appearance: .dark,
            pinned: false,
            to: outDir.appendingPathComponent("18_updater_window_dark.png")
        )

        renderStandaloneWindow(
            tool: .devMockData,
            initialInput: nil,
            appState: appState,
            size: NSSize(width: 900, height: 600),
            appearance: .dark,
            pinned: false,
            to: outDir.appendingPathComponent("19_mockdata_window_dark.png")
        )

        renderStandaloneWindow(
            tool: .apiClient,
            initialInput: "curl -X POST 'https://api.omnikit.dev/v1/deploy' -H 'Authorization: Bearer demo-token' -d '{\"env\":\"staging\",\"replicas\":3}'",
            appState: appState,
            size: NSSize(width: 980, height: 620),
            appearance: .dark,
            pinned: false,
            to: outDir.appendingPathComponent("20_apiclient_window_dark.png")
        )

        renderStandaloneWindow(
            tool: .pdfTools,
            initialInput: nil,
            appState: appState,
            size: NSSize(width: 860, height: 580),
            appearance: .dark,
            pinned: false,
            to: outDir.appendingPathComponent("21_pdftools_window_dark.png")
        )

        renderStandaloneWindow(
            tool: .lanShare,
            initialInput: nil,
            appState: appState,
            size: NSSize(width: 900, height: 600),
            appearance: .dark,
            pinned: false,
            to: outDir.appendingPathComponent("22_lanshare_window_dark.png")
        )

        renderStandaloneWindow(
            tool: .batchRename,
            initialInput: nil,
            appState: appState,
            size: NSSize(width: 900, height: 580),
            appearance: .dark,
            pinned: false,
            to: outDir.appendingPathComponent("23_batchrename_window_dark.png")
        )

        renderStandaloneWindow(
            tool: .screenRecorder,
            initialInput: nil,
            appState: appState,
            size: NSSize(width: 880, height: 580),
            appearance: .dark,
            pinned: false,
            to: outDir.appendingPathComponent("24_recorder_window_dark.png")
        )

        renderStandaloneWindow(
            tool: .inputPeripherals,
            initialInput: nil,
            appState: appState,
            size: NSSize(width: 880, height: 580),
            appearance: .dark,
            pinned: false,
            to: outDir.appendingPathComponent("25_inputperipherals_window_dark.png")
        )

        renderStandaloneWindow(
            tool: .usbInspector,
            initialInput: nil,
            appState: appState,
            size: NSSize(width: 880, height: 580),
            appearance: .dark,
            pinned: false,
            to: outDir.appendingPathComponent("26_usbinspector_window_dark.png")
        )

        renderStandaloneWindow(
            tool: .diskLens,
            initialInput: nil,
            appState: appState,
            size: NSSize(width: 880, height: 580),
            appearance: .dark,
            pinned: false,
            to: outDir.appendingPathComponent("27_disklens_window_dark.png")
        )

        renderStandaloneWindow(
            tool: .miniCalendar,
            initialInput: nil,
            appState: appState,
            size: NSSize(width: 860, height: 560),
            appearance: .dark,
            pinned: false,
            to: outDir.appendingPathComponent("28_calendar_window_dark.png")
        )

        renderStandaloneWindow(
            tool: .settings(0),
            initialInput: nil,
            appState: appState,
            size: NSSize(width: 880, height: 600),
            appearance: .light,
            pinned: false,
            to: outDir.appendingPathComponent("30_settings_modules_light.png")
        )

        appState.appearanceMode = .dark
        let onboardingWin = StandaloneToolWindow(
            contentRect: NSRect(x: 0, y: 0, width: 720, height: 560),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        onboardingWin.isReleasedWhenClosed = false
        onboardingWin.titleVisibility = .hidden
        onboardingWin.titlebarAppearsTransparent = true
        onboardingWin.appearance = NSAppearance(named: .darkAqua)
        onboardingWin.contentViewController = NSHostingController(rootView: OnboardingView(appState: appState, onComplete: {}))
        onboardingWin.setFrame(NSRect(x: 0, y: 0, width: 720, height: 560), display: true)
        captureWindowFrame(onboardingWin, to: outDir.appendingPathComponent("29_onboarding_window_dark.png"))
        onboardingWin.close()

        // 4. Hub Window
        let hubWindow = StandaloneToolWindow(
            contentRect: NSRect(x: 0, y: 0, width: 920, height: 620),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        hubWindow.isReleasedWhenClosed = false
        let hubToolbar = NSToolbar(identifier: "OmniKit.Preview.Hub")
        hubToolbar.showsBaselineSeparator = false
        hubWindow.toolbar = hubToolbar
        hubWindow.toolbarStyle = .unified
        hubWindow.titlebarAppearsTransparent = true
        hubWindow.titleVisibility = .hidden
        hubWindow.appearance = NSAppearance(named: .darkAqua)
        hubWindow.contentViewController = NSHostingController(rootView: MainWorkspaceView(appState: appState))
        hubWindow.setFrame(NSRect(x: 0, y: 0, width: 920, height: 620), display: true)
        captureWindowFrame(hubWindow, to: outDir.appendingPathComponent("08_hub_window_dark.png"))
        hubWindow.close()

        // 5. Bilingual (English) Previews
        appState.appLanguage = .en
        captureRealPopover(
            appState: appState,
            appearanceMode: .dark,
            to: outDir.appendingPathComponent("32_popover_en_dark.png")
        )

        renderStandaloneWindow(
            tool: .settings(4),
            initialInput: nil,
            appState: appState,
            size: NSSize(width: 880, height: 600),
            appearance: .dark,
            pinned: false,
            to: outDir.appendingPathComponent("33_settings_general_en_dark.png")
        )

        let hubWindowEN = StandaloneToolWindow(
            contentRect: NSRect(x: 0, y: 0, width: 920, height: 620),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        hubWindowEN.isReleasedWhenClosed = false
        let hubToolbarEN = NSToolbar(identifier: "OmniKit.Preview.HubEN")
        hubToolbarEN.showsBaselineSeparator = false
        hubWindowEN.toolbar = hubToolbarEN
        hubWindowEN.toolbarStyle = .unified
        hubWindowEN.titlebarAppearsTransparent = true
        hubWindowEN.titleVisibility = .hidden
        hubWindowEN.appearance = NSAppearance(named: .darkAqua)
        hubWindowEN.contentViewController = NSHostingController(rootView: MainWorkspaceView(appState: appState))
        hubWindowEN.setFrame(NSRect(x: 0, y: 0, width: 920, height: 620), display: true)
        captureWindowFrame(hubWindowEN, to: outDir.appendingPathComponent("31_hub_window_en_dark.png"))
        hubWindowEN.close()

        // 6. v1.3.0 AI Assistant 2.0 (Markdown + Code Blocks + Multi-turn) & 6-Language Previews
        appState.aiService.activeMessages = [
            AIConversationMessage(
                role: "user",
                content: "Explain Swift 6 strict concurrency and how to pass image data across tasks safely."
            ),
            AIConversationMessage(
                role: "assistant",
                content: """
                ### Swift 6 Sendable Rules for AppKit / CoreGraphics

                - Do not return non-`Sendable` `NSImage` instances from `Task.detached`.
                - Encode `CGImage` or load `Data` inside the background task, then construct `NSImage` on `@MainActor`.

                ```swift
                let imageData = try await Task.detached(priority: .userInitiated) {
                    try Data(contentsOf: url)
                }.value
                let image = NSImage(data: imageData)
                ```
                """
            )
        ]
        renderStandaloneWindow(
            tool: .aiAssistant,
            initialInput: "Give me a quick regex to match semantic version tags.",
            appState: appState,
            size: NSSize(width: 980, height: 660),
            appearance: .dark,
            pinned: false,
            to: outDir.appendingPathComponent("34_ai_assistant_dark.png")
        )
        appState.aiService.activeMessages = []

        appState.appLanguage = .ja
        renderHubWindow(appState: appState, identifier: "OmniKit.Preview.HubJA", to: outDir.appendingPathComponent("35_hub_ja_dark.png"))

        appState.appLanguage = .ko
        renderHubWindow(appState: appState, identifier: "OmniKit.Preview.HubKO", to: outDir.appendingPathComponent("36_hub_ko_dark.png"))

        appState.appLanguage = .es
        captureRealPopover(
            appState: appState,
            appearanceMode: .dark,
            to: outDir.appendingPathComponent("37_popover_es_dark.png")
        )

        appState.appLanguage = .zhHant
        renderStandaloneWindow(
            tool: .settings(4),
            initialInput: nil,
            appState: appState,
            size: NSSize(width: 880, height: 600),
            appearance: .dark,
            pinned: false,
            to: outDir.appendingPathComponent("38_settings_zh_hant_dark.png")
        )

        appState.appLanguage = .zhHans
        appState.aiService.activeMessages = []
        renderStandaloneWindow(
            tool: .aiAssistant,
            initialInput: nil,
            appState: appState,
            size: NSSize(width: 980, height: 660),
            appearance: .dark,
            pinned: false,
            to: outDir.appendingPathComponent("39_ai_setup_dark.png")
        )
        renderStandaloneWindow(
            tool: .settings(1),
            initialInput: nil,
            appState: appState,
            size: NSSize(width: 880, height: 600),
            appearance: .dark,
            pinned: false,
            to: outDir.appendingPathComponent("40_settings_ai_dark.png")
        )
    }

    private static func renderHubWindow(appState: AppState, identifier: String, to url: URL) {
        let w = StandaloneToolWindow(
            contentRect: NSRect(x: 0, y: 0, width: 920, height: 620),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        w.isReleasedWhenClosed = false
        let toolbar = NSToolbar(identifier: identifier)
        toolbar.showsBaselineSeparator = false
        w.toolbar = toolbar
        w.toolbarStyle = .unified
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        w.appearance = NSAppearance(named: .darkAqua)
        w.contentViewController = NSHostingController(rootView: MainWorkspaceView(appState: appState))
        w.setFrame(NSRect(x: 0, y: 0, width: 920, height: 620), display: true)
        captureWindowFrame(w, to: url)
        w.close()
    }

    private static func renderStandaloneWindow(
        tool: StandaloneToolID,
        initialInput: String?,
        appState: AppState,
        size: NSSize,
        appearance: AppAppearanceMode,
        pinned: Bool,
        to url: URL
    ) {
        appState.appearanceMode = appearance
        if case .settings(let tab) = tool {
            appState.selectedSettingsTab = tab
        }
        let chromeState = StandaloneChromeState(isPinned: pinned)
        let w = StandaloneToolWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        w.isReleasedWhenClosed = false
        let toolbar = NSToolbar(identifier: "OmniKit.Preview.\(tool.autosaveKey)")
        toolbar.showsBaselineSeparator = false
        w.toolbar = toolbar
        w.toolbarStyle = .unified
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        w.appearance = appearance.nsAppearance

        let chrome = StandaloneToolChromeView(
            tool: tool,
            chromeState: chromeState,
            appState: appState,
            onTogglePin: {}
        ) {
            StandaloneToolBodyFactory.makeBody(tool: tool, initialInput: initialInput, appState: appState)
        }
        w.contentViewController = NSHostingController(rootView: chrome)
        w.setFrame(NSRect(origin: .zero, size: size), display: true)
        captureWindowFrame(w, to: url)
        w.close()
    }

    private static func captureRealPopover(
        appState: AppState,
        appearanceMode: AppAppearanceMode,
        to url: URL
    ) {
        let screenTop = NSScreen.main?.frame.maxY ?? 900
        let anchorWin = NSWindow(
            contentRect: NSRect(x: 380, y: screenTop - 24, width: 100, height: 24),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        anchorWin.isReleasedWhenClosed = false
        let btn = NSButton(frame: NSRect(x: 0, y: 0, width: 100, height: 24))
        anchorWin.contentView?.addSubview(btn)
        anchorWin.orderFront(nil)

        appState.appearanceMode = appearanceMode
        let hc = NSHostingController(rootView: MenuBarPopoverView(appState: appState))
        hc.sizingOptions = [.preferredContentSize]
        let pop = NSPopover()
        pop.appearance = appearanceMode.nsAppearance
        pop.behavior = .applicationDefined
        pop.animates = false
        pop.contentViewController = hc
        pop.show(relativeTo: btn.bounds, of: btn, preferredEdge: .minY)
        RunLoop.current.run(until: Date().addingTimeInterval(0.12))

        if let popWin = hc.view.window {
            let popHeight = popWin.frame.height
            precondition(
                hc.view.frame.height >= 560 && popHeight >= hc.view.frame.height + 20,
                "Invalid popover geometry: hc.view.frame=\(hc.view.frame), popWin.frame=\(popWin.frame)"
            )
            captureWindowFrame(popWin, to: url)
        }
        pop.performClose(nil)
        anchorWin.close()
    }

    private static func captureStatusBarButton(
        _ button: NSStatusBarButton?,
        appState: AppState,
        backgroundHex: String,
        appearance: NSAppearance?,
        to url: URL
    ) {
        guard let button else { return }
        button.window?.layoutIfNeeded()
        button.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        button.layoutSubtreeIfNeeded()
        precondition(button.frame.width > 60 && button.frame.height >= 22, "Invalid status button frame: \(button.frame)")

        let stripWidth = max(ceil(button.bounds.width) + 24, 140)
        let stripHeight: CGFloat = 32
        let stripView = ZStack {
            Color(hex: backgroundHex)
            MenuBarStatusLabelView(appState: appState)
                .frame(width: button.bounds.width, height: button.bounds.height)
        }
        renderHostingView(
            stripView,
            size: NSSize(width: stripWidth, height: stripHeight),
            appearance: appearance,
            to: url
        )
    }

    private static func captureWindowFrame(_ window: NSWindow, to url: URL) {
        let targetView = window.contentView?.superview ?? window.contentView
        guard let targetView else { return }
        targetView.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.08))
        targetView.layoutSubtreeIfNeeded()
        guard let rep = targetView.bitmapImageRepForCachingDisplay(in: targetView.bounds) else { return }
        targetView.cacheDisplay(in: targetView.bounds, to: rep)
        if let png = rep.representation(using: .png, properties: [:]) {
            try? png.write(to: url, options: .atomic)
        }
    }

    private static func renderHostingView<V: View>(
        _ view: V,
        size: NSSize,
        appearance: NSAppearance?,
        to url: URL
    ) {
        let host = NSHostingView(rootView: view)
        host.appearance = appearance
        host.frame = NSRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        host.layoutSubtreeIfNeeded()
        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        if let png = rep.representation(using: .png, properties: [:]) {
            try? png.write(to: url, options: .atomic)
        }
    }
}
