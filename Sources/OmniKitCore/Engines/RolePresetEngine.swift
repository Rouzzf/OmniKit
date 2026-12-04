import Foundation

public enum RolePresetKind: String, CaseIterable, Identifiable, Codable, Sendable {
    case minimalDaily
    case fullStackDev
    case designerVisual
    case allInOne

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .minimalDaily: return "日常精简"
        case .fullStackDev: return "全栈开发"
        case .designerVisual: return "设计视觉"
        case .allInOne: return "全能旗舰"
        }
    }

    public var tagline: String {
        switch self {
        case .minimalDaily: return "轻巧低耗，保留截图、翻译、日历、便签与清理"
        case .fullStackDev: return "抓包、API 调试、端口、服务、Hosts 与开发百宝箱"
        case .designerVisual: return "截图录屏、取色、像素标尺、图床压图与批量改名"
        case .allInOne: return "启用全部核心模块，覆盖所有效率与硬件场景"
        }
    }

    public var sfSymbol: String {
        switch self {
        case .minimalDaily: return "leaf.fill"
        case .fullStackDev: return "terminal.fill"
        case .designerVisual: return "paintbrush.pointed.fill"
        case .allInOne: return "square.grid.2x2.fill"
        }
    }

    public var accentHex: String {
        switch self {
        case .minimalDaily: return "#10B981"
        case .fullStackDev: return "#3B82F6"
        case .designerVisual: return "#EC4899"
        case .allInOne: return "#6366F1"
        }
    }
}

public struct RolePresetSpec: Identifiable, Sendable {
    public var id: RolePresetKind { kind }
    public let kind: RolePresetKind
    public let enabledModules: Set<ModuleID>
    public let popoverTiles: [PopoverTileID]
    public let showCPU: Bool
    public let showGPU: Bool
    public let showMemory: Bool
    public let showNet: Bool
    public let showBattery: Bool
}

/// Curated role-based module & popover presets so OmniKit adapts to any user workflow in 1 click.
public enum RolePresetEngine {
    public static func spec(for kind: RolePresetKind) -> RolePresetSpec {
        switch kind {
        case .minimalDaily:
            return RolePresetSpec(
                kind: .minimalDaily,
                enabledModules: [
                    .systemMonitor, .screenshot, .translator, .clipboard,
                    .windowManager, .keepAwake, .scratchpad, .focusTimer,
                    .systemCleaner, .appUninstaller, .pdfTools, .lanShare,
                    .miniCalendar, .diskLens, .aiAssistant
                ],
                popoverTiles: [
                    .screenshot, .screenshotTranslate, .translateSelection, .clipboard,
                    .focusTimer, .scratchpad, .pdfTools, .lanShare
                ],
                showCPU: true,
                showGPU: false,
                showMemory: true,
                showNet: false,
                showBattery: false
            )

        case .fullStackDev:
            return RolePresetSpec(
                kind: .fullStackDev,
                enabledModules: [
                    .systemMonitor, .trafficMonitor, .packetCapture, .portManager,
                    .hostsManager, .devTools, .tunnelManager, .apiClient,
                    .localServices, .screenshot, .clipboard, .windowManager,
                    .snippets, .rightClickHelper, .translator, .appUpdater,
                    .inputPeripherals, .miniCalendar, .usbInspector, .aiAssistant
                ],
                popoverTiles: [
                    .screenshot, .clipboard, .devJSON, .portManager,
                    .packetCapture, .apiClient, .tunnelManager, .localServices
                ],
                showCPU: true,
                showGPU: false,
                showMemory: true,
                showNet: true,
                showBattery: false
            )

        case .designerVisual:
            return RolePresetSpec(
                kind: .designerVisual,
                enabledModules: [
                    .systemMonitor, .screenshot, .screenRecorder, .colorPicker,
                    .imageOptimizer, .pdfTools, .batchRename, .dropShelf,
                    .clipboard, .windowManager, .scratchpad, .translator,
                    .lanShare, .miniCalendar, .diskLens, .aiAssistant
                ],
                popoverTiles: [
                    .screenshot, .screenRecorder, .colorPicker, .screenRuler,
                    .clipboard, .dropShelf, .pdfTools, .batchRename
                ],
                showCPU: true,
                showGPU: true,
                showMemory: true,
                showNet: false,
                showBattery: false
            )

        case .allInOne:
            return RolePresetSpec(
                kind: .allInOne,
                enabledModules: Set(ModuleID.allCases),
                popoverTiles: PopoverTileID.defaultEight,
                showCPU: true,
                showGPU: false,
                showMemory: true,
                showNet: false,
                showBattery: false
            )
        }
    }
}
