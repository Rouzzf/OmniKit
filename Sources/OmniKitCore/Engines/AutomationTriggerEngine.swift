import Foundation

public struct WorkspaceScene: Identifiable, Codable, Sendable, Equatable {
    public let id: UUID
    public var name: String
    public var sfSymbol: String
    public var windowWorkspaceID: UUID?
    public var focusModeEnabled: Bool?
    public var keepAwakeEnabled: Bool?
    public var menuBarCollapsed: Bool?
    public var gitProfileID: UUID?
    public var aiProfileID: UUID?
    public var workflowPipelineID: UUID?
    public var isBuiltIn: Bool

    public init(
        id: UUID = UUID(),
        name: String,
        sfSymbol: String = "sparkles.rectangle.stack",
        windowWorkspaceID: UUID? = nil,
        focusModeEnabled: Bool? = nil,
        keepAwakeEnabled: Bool? = nil,
        menuBarCollapsed: Bool? = nil,
        gitProfileID: UUID? = nil,
        aiProfileID: UUID? = nil,
        workflowPipelineID: UUID? = nil,
        isBuiltIn: Bool = false
    ) {
        self.id = id
        self.name = name
        self.sfSymbol = sfSymbol
        self.windowWorkspaceID = windowWorkspaceID
        self.focusModeEnabled = focusModeEnabled
        self.keepAwakeEnabled = keepAwakeEnabled
        self.menuBarCollapsed = menuBarCollapsed
        self.gitProfileID = gitProfileID
        self.aiProfileID = aiProfileID
        self.workflowPipelineID = workflowPipelineID
        self.isBuiltIn = isBuiltIn
    }
}

public enum AutomationTriggerKind: Codable, Sendable, Equatable, Hashable {
    case externalDisplayConnected
    case externalDisplayDisconnected
    case powerAdapterConnected
    case batteryPowerSwitched
    case batteryLow(threshold: Int)
    case volumeMounted(nameContains: String)
    case appActivated(bundleID: String)
    case dailyTime(hour: Int, minute: Int)

    public var title: String {
        switch self {
        case .externalDisplayConnected: return OmniL10n.loc("外接显示器连接")
        case .externalDisplayDisconnected: return OmniL10n.loc("外接显示器断开")
        case .powerAdapterConnected: return OmniL10n.loc("接入电源适配器")
        case .batteryPowerSwitched: return OmniL10n.loc("切换为电池供电")
        case .batteryLow(let threshold): return OmniL10n.locf("电量低于 %@%%", "\(threshold)")
        case .volumeMounted(let name):
            return name.isEmpty ? OmniL10n.loc("挂载任意外部磁盘") : OmniL10n.locf("挂载磁盘含「%@」", name)
        case .appActivated(let bundleID): return OmniL10n.locf("切换到应用 %@", bundleID)
        case .dailyTime(let hour, let minute):
            return OmniL10n.locf("每天 %02d:%02d", hour, minute)
        }
    }

    public var sfSymbol: String {
        switch self {
        case .externalDisplayConnected, .externalDisplayDisconnected: return "display.2"
        case .powerAdapterConnected: return "bolt.fill"
        case .batteryPowerSwitched: return "battery.50percent"
        case .batteryLow: return "battery.25percent"
        case .volumeMounted: return "externaldrive.fill"
        case .appActivated: return "app.badge"
        case .dailyTime: return "clock.fill"
        }
    }
}

public enum AutomationActionKind: Codable, Sendable, Equatable, Hashable {
    case activateScene(UUID)
    case runWorkflow(UUID)
    case setFocusMode(Bool)
    case setKeepAwake(Bool)
    case setMenuBarCollapsed(Bool)
    case openTool(String)
    case showToast(String)

    public var title: String {
        switch self {
        case .activateScene: return OmniL10n.loc("切换工作场景")
        case .runWorkflow: return OmniL10n.loc("执行工作流")
        case .setFocusMode(let on): return on ? OmniL10n.loc("开启专注模式") : OmniL10n.loc("退出专注模式")
        case .setKeepAwake(let on): return on ? OmniL10n.loc("开启保持唤醒") : OmniL10n.loc("关闭保持唤醒")
        case .setMenuBarCollapsed(let collapsed): return collapsed ? OmniL10n.loc("收起菜单栏折叠区") : OmniL10n.loc("展开菜单栏折叠区")
        case .openTool(let name): return OmniL10n.locf("打开工具：%@", name)
        case .showToast(let msg): return OmniL10n.locf("提示：%@", msg)
        }
    }

    public var sfSymbol: String {
        switch self {
        case .activateScene: return "sparkles.rectangle.stack"
        case .runWorkflow: return "arrow.triangle.branch"
        case .setFocusMode: return "moon.stars.fill"
        case .setKeepAwake: return "cup.and.saucer.fill"
        case .setMenuBarCollapsed: return "menubar.rectangle"
        case .openTool: return "macwindow"
        case .showToast: return "bell.badge.fill"
        }
    }
}

public struct AutomationRule: Identifiable, Codable, Sendable, Equatable {
    public let id: UUID
    public var name: String
    public var isEnabled: Bool
    public var trigger: AutomationTriggerKind
    public var action: AutomationActionKind
    public var cooldownSeconds: Int

    public init(
        id: UUID = UUID(),
        name: String,
        isEnabled: Bool = true,
        trigger: AutomationTriggerKind,
        action: AutomationActionKind,
        cooldownSeconds: Int = 60
    ) {
        self.id = id
        self.name = name
        self.isEnabled = isEnabled
        self.trigger = trigger
        self.action = action
        self.cooldownSeconds = max(0, cooldownSeconds)
    }
}

public struct AutomationExecutionLog: Identifiable, Codable, Sendable, Equatable {
    public let id: UUID
    public let ruleName: String
    public let detail: String
    public let timestamp: Date

    public init(id: UUID = UUID(), ruleName: String, detail: String, timestamp: Date = Date()) {
        self.id = id
        self.ruleName = ruleName
        self.detail = detail
        self.timestamp = timestamp
    }
}

public enum AutomationRuntimeEvent: Sendable, Equatable {
    case displayChanged(previousCount: Int, currentCount: Int)
    case powerSourceChanged(wasOnAC: Bool, isOnAC: Bool)
    case batteryLevel(percent: Int, isCharging: Bool, onAC: Bool = false)
    case volumeMounted(volumeName: String)
    case appActivated(bundleID: String)
    case clockTick(date: Date)
}

public enum AutomationTriggerEngine {
    public static let deepCodingSceneID = UUID(uuidString: "5C000001-0000-4000-8000-000000000001")!
    public static let meetingDemoSceneID = UUID(uuidString: "5C000001-0000-4000-8000-000000000002")!
    public static let normalModeSceneID = UUID(uuidString: "5C000001-0000-4000-8000-000000000003")!

    public static var defaultScenes: [WorkspaceScene] {
        [
            WorkspaceScene(
                id: deepCodingSceneID,
                name: OmniL10n.loc("深度编码"),
                sfSymbol: "chevron.left.forwardslash.chevron.right",
                focusModeEnabled: true,
                keepAwakeEnabled: true,
                menuBarCollapsed: true,
                isBuiltIn: true
            ),
            WorkspaceScene(
                id: meetingDemoSceneID,
                name: OmniL10n.loc("会议演示"),
                sfSymbol: "video.fill",
                focusModeEnabled: true,
                keepAwakeEnabled: true,
                menuBarCollapsed: true,
                isBuiltIn: true
            ),
            WorkspaceScene(
                id: normalModeSceneID,
                name: OmniL10n.loc("还原常规"),
                sfSymbol: "arrow.uturn.backward.circle",
                focusModeEnabled: false,
                keepAwakeEnabled: false,
                menuBarCollapsed: false,
                isBuiltIn: true
            )
        ]
    }

    public static var defaultRules: [AutomationRule] {
        [
            AutomationRule(
                id: UUID(uuidString: "A2000001-0000-4000-8000-000000000001")!,
                name: OmniL10n.loc("外接显示器时切到深度编码"),
                isEnabled: false,
                trigger: .externalDisplayConnected,
                action: .activateScene(deepCodingSceneID),
                cooldownSeconds: 30
            ),
            AutomationRule(
                id: UUID(uuidString: "A2000001-0000-4000-8000-000000000002")!,
                name: OmniL10n.loc("电池低于 20% 提醒省电"),
                isEnabled: false,
                trigger: .batteryLow(threshold: 20),
                action: .showToast(OmniL10n.loc("电量低于 20%，建议接入电源或关闭高耗电任务")),
                cooldownSeconds: 600
            )
        ]
    }

    public static func evaluate(
        event: AutomationRuntimeEvent,
        rules: [AutomationRule],
        lastFiredAt: [UUID: Date],
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [AutomationRule] {
        rules.filter { rule in
            guard rule.isEnabled else { return false }
            guard matches(trigger: rule.trigger, event: event, calendar: calendar) else { return false }
            if let last = lastFiredAt[rule.id] {
                if case .dailyTime = rule.trigger {
                    if calendar.isDate(last, inSameDayAs: now) {
                        return false
                    }
                } else if now.timeIntervalSince(last) < Double(rule.cooldownSeconds) {
                    return false
                }
            }
            return true
        }
    }

    private static func matches(
        trigger: AutomationTriggerKind,
        event: AutomationRuntimeEvent,
        calendar: Calendar
    ) -> Bool {
        switch (trigger, event) {
        case (.externalDisplayConnected, .displayChanged(let prev, let cur)):
            return cur > prev
        case (.externalDisplayDisconnected, .displayChanged(let prev, let cur)):
            return cur < prev
        case (.powerAdapterConnected, .powerSourceChanged(let wasOnAC, let isOnAC)):
            return !wasOnAC && isOnAC
        case (.batteryPowerSwitched, .powerSourceChanged(let wasOnAC, let isOnAC)):
            return wasOnAC && !isOnAC
        case (.batteryLow(let threshold), .batteryLevel(let percent, let isCharging, let onAC)):
            return !isCharging && !onAC && percent > 0 && percent <= threshold
        case (.volumeMounted(let needle), .volumeMounted(let volumeName)):
            let trimmed = needle.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { return true }
            return volumeName.localizedCaseInsensitiveContains(trimmed)
        case (.appActivated(let targetID), .appActivated(let activeID)):
            return !targetID.isEmpty && targetID.caseInsensitiveCompare(activeID) == .orderedSame
        case (.dailyTime(let hour, let minute), .clockTick(let date)):
            let comps = calendar.dateComponents([.hour, .minute], from: date)
            return comps.hour == hour && comps.minute == minute
        default:
            return false
        }
    }
}

public final class AutomationTriggerStore {
    public private(set) var scenes: [WorkspaceScene] = []
    public private(set) var rules: [AutomationRule] = []
    public let storageDirectory: URL?
    private let scenesFileName = "workspace_scenes.json"
    private let rulesFileName = "automation_rules.json"

    public init(storageDirectory: URL? = nil) {
        self.storageDirectory = storageDirectory
        loadScenes()
        loadRules()
    }

    // MARK: - Scenes CRUD

    public func addScene(_ scene: WorkspaceScene) {
        scenes.append(scene)
        saveScenes()
    }

    public func updateScene(_ scene: WorkspaceScene) {
        guard let idx = scenes.firstIndex(where: { $0.id == scene.id }) else { return }
        scenes[idx] = scene
        saveScenes()
    }

    public func deleteScene(id: UUID) {
        scenes.removeAll { $0.id == id }
        saveScenes()
    }

    public func resetScenes() {
        scenes = AutomationTriggerEngine.defaultScenes
        saveScenes()
    }

    // MARK: - Rules CRUD

    public func addRule(_ rule: AutomationRule) {
        rules.insert(rule, at: 0)
        saveRules()
    }

    public func updateRule(_ rule: AutomationRule) {
        guard let idx = rules.firstIndex(where: { $0.id == rule.id }) else { return }
        rules[idx] = rule
        saveRules()
    }

    public func toggleRule(id: UUID) {
        guard let idx = rules.firstIndex(where: { $0.id == id }) else { return }
        rules[idx].isEnabled.toggle()
        saveRules()
    }

    public func deleteRule(id: UUID) {
        rules.removeAll { $0.id == id }
        saveRules()
    }

    public func resetRules() {
        rules = AutomationTriggerEngine.defaultRules
        saveRules()
    }

    // MARK: - Persistence

    private func loadScenes() {
        let url = storageDirectory?.appendingPathComponent(scenesFileName)
        if let url, FileManager.default.fileExists(atPath: url.path) {
            if let data = try? Data(contentsOf: url),
               let decoded = try? JSONDecoder.iso.decode([WorkspaceScene].self, from: data) {
                scenes = decoded
                return
            }
            backupCorruptFile(at: url)
        }
        scenes = AutomationTriggerEngine.defaultScenes
        if storageDirectory != nil {
            saveScenes()
        }
    }

    private func loadRules() {
        let url = storageDirectory?.appendingPathComponent(rulesFileName)
        if let url, FileManager.default.fileExists(atPath: url.path) {
            if let data = try? Data(contentsOf: url),
               let decoded = try? JSONDecoder.iso.decode([AutomationRule].self, from: data) {
                rules = decoded
                return
            }
            backupCorruptFile(at: url)
        }
        rules = AutomationTriggerEngine.defaultRules
        if storageDirectory != nil {
            saveRules()
        }
    }

    private func saveScenes() {
        guard let dir = storageDirectory else { return }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if let data = try? JSONEncoder.iso.encode(scenes) {
            try? data.write(to: dir.appendingPathComponent(scenesFileName), options: .atomic)
        }
    }

    private func saveRules() {
        guard let dir = storageDirectory else { return }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if let data = try? JSONEncoder.iso.encode(rules) {
            try? data.write(to: dir.appendingPathComponent(rulesFileName), options: .atomic)
        }
    }

    private func backupCorruptFile(at url: URL) {
        let backupURL = url.deletingPathExtension().appendingPathExtension("corrupt.json")
        if !FileManager.default.fileExists(atPath: backupURL.path) {
            try? FileManager.default.copyItem(at: url, to: backupURL)
        }
    }
}

private extension JSONEncoder {
    static var iso: JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        return e
    }
}

private extension JSONDecoder {
    static var iso: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }
}
