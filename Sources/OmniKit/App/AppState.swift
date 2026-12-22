import AppKit
import Foundation
import Observation
import OmniKitCore
import SwiftUI

enum WorkspaceDestination: Hashable, Identifiable {
    case dashboard
    case module(ModuleID)
    case settings

    var id: String {
        switch self {
        case .dashboard: return "dashboard"
        case .module(let id): return "module_\(id.rawValue)"
        case .settings: return "settings"
        }
    }
}

struct MetricPoint: Identifiable, Equatable {
    let id = UUID()
    let timestamp: Date
    let cpuPercent: Double
    let gpuPercent: Double
    let memoryPercent: Double
    let downloadBps: Double
    let uploadBps: Double
    let diskReadBps: Double
    let diskWriteBps: Double
}

@Observable
@MainActor
final class AppState {
    final class ProcessSamplerBox: @unchecked Sendable {
        let sampler = ProcessTelemetrySampler()
    }

    final class MetricsSamplerBox: @unchecked Sendable {
        let sampler = SystemMetricsSampler()
    }

    // MARK: - Storage
    let appSupportDirectory: URL

    // MARK: - Core Services & Stores
    let permissionManager = PermissionManager()
    let hotkeyManager = HotkeyManager()
    let keepAwake = KeepAwakeService()
    let windowManager = WindowManagerService()
    let screenshotService: ScreenshotService
    let regionWatchTranslateService = RegionWatchTranslateService()
    let trafficService = NetworkTrafficService()
    let packetCaptureService = PacketCaptureService()
    let clipboardService: ClipboardMonitorService
    let colorPickerService: ColorPickerService
    let hostsStore: HostsStore
    let snippetStore: SnippetStore
    let tunnelService: TunnelManagerService
    let translationService: TranslationService
    let rightClickConfigStore: RightClickConfigStore
    let focusTimerService: FocusTimerService
    let scratchpadStore: ScratchpadStore
    let lanShareService = LANShareService()
    let screenRecorderService = ScreenRecorderService()
    let inputPeripheralsService: InputPeripheralsService
    let privacyGuardService: PrivacyGuardService
    let windowWorkspaceStore: WindowWorkspaceStore
    let commandFrecencyStore: CommandFrecencyStore
    let meetingReminderService: MeetingReminderService
    let aiService: AIAssistantService
    let focusModeService = FocusModeService()
    let pipelineStore: WorkflowPipelineStore
    let pipelineRunner = WorkflowPipelineRunner()
    let gitIdentityStore: GitIdentityStore
    let automationService: AutomationTriggerService

    // MARK: - Live Telemetry
    @ObservationIgnored let metricsSamplerBox = MetricsSamplerBox()
    @ObservationIgnored let metricsSampleQueue = DispatchQueue(label: "com.omnikit.metricstelemetry", qos: .utility)
    @ObservationIgnored var isSamplingMetrics = false
    @ObservationIgnored let processSamplerBox = ProcessSamplerBox()
    @ObservationIgnored let processSampleQueue = DispatchQueue(label: "com.omnikit.processtelemetry", qos: .utility)
    @ObservationIgnored var isSamplingProcesses = false
    var monitorTimer: Timer?
    var monitorTickCount = 0
    var metrics: SystemMetricsSnapshot = .empty
    var metricHistory: [MetricPoint] = []
    var topCPUProcesses: [ProcessResourceSample] = []
    var topMemoryProcesses: [ProcessResourceSample] = []
    var processCatalog: [ProcessResourceSample] = []

    // MARK: - Ports
    var listeningPorts: [PortEntry] = []
    var isScanningPorts: Bool = false

    // MARK: - Hosts, Snippets & Right-Click Reactive Snapshots
    var hostsProfiles: [HostsProfile] = []
    var snippets: [SnippetItem] = []
    var rightClickConfig: RightClickHelperConfig = RightClickHelperConfig()
    var scratchpadNotes: [ScratchpadNote] = []
    var customScripts: [CustomScriptCommand] = []
    var installedExtensions: [InstalledOmniExtension] = []
    var runningExtensionIDs: Set<String> = []
    var windowWorkspaces: [WindowWorkspacePreset] = []
    var workflowPipelines: [WorkflowPipeline] = []
    var gitProfiles: [GitIdentityProfile] = []
    var pinnedProjectPaths: [String] = [] {
        didSet {
            UserDefaults.standard.set(pinnedProjectPaths, forKey: Keys.pinnedProjectPaths)
        }
    }
    var discoveredProjectCommands: [ProjectQuickCommand] = []
    var isPowerPaused: Bool = false
    @ObservationIgnored var sleepObservers: [NSObjectProtocol] = []
    @ObservationIgnored var aiQuickHUDController: AIQuickHUDController?

    var scriptsDirectory: URL {
        appSupportDirectory.appendingPathComponent("Scripts", isDirectory: true)
    }

    var extensionsDirectory: URL {
        appSupportDirectory.appendingPathComponent("Extensions", isDirectory: true)
    }

    var disabledExtensionIDs: Set<String> {
        didSet {
            UserDefaults.standard.set(Array(disabledExtensionIDs).sorted(), forKey: Keys.disabledExtensions)
        }
    }

    func t(_ zh: String, _ en: String) -> String {
        OmniL10n.tr(zh, en, lang: appLanguage)
    }

    // MARK: - Drop Shelf & Non-Destructive Tool Handoff Bus
    var dropShelfURLs: [URL] = []
    var pendingImageOptimizerURLs: [URL] = []
    var pendingPDFToolURLs: [URL] = []
    var pendingBatchRenameURLs: [URL] = []
    var lastBatchRenameUndoJournal: [BatchRenameUndoEntry] = []
    var toolInboxRevisions: [StandaloneToolID: Int] = [:]
    var toolInboxPayloads: [StandaloneToolID: String] = [:]
    @ObservationIgnored var isApplyingPreset = false

    func deliverToolInput(_ payload: String, to tool: StandaloneToolID) {
        toolInboxPayloads[tool] = payload
        toolInboxRevisions[tool, default: 0] &+= 1
    }

    func toolInboxRevision(for tool: StandaloneToolID) -> Int {
        toolInboxRevisions[tool] ?? 0
    }

    func latestToolInput(for tool: StandaloneToolID) -> String? {
        toolInboxPayloads.removeValue(forKey: tool)
    }

    func clearToolInput(for tool: StandaloneToolID) {
        toolInboxPayloads.removeValue(forKey: tool)
    }

    var isAIReady: Bool {
        isEnabled(.aiAssistant) && aiService.isEffectivelyReady
    }

    // MARK: - Navigation & Preferences
    var selectedDestination: WorkspaceDestination = .dashboard
    var selectedSettingsTab: Int = 0
    var systemMonitorTab: Int = 0
    var requestedLocalServicesSection: Int? = nil
    var requestedDropShelfTab: Int? = nil
    var inspectedProcessPID: Int32? = nil
    var isRecordingHotkey: Bool = false
    var languageRevision: Int = 0

    var appearanceMode: AppAppearanceMode {
        didSet {
            UserDefaults.standard.set(appearanceMode.rawValue, forKey: Keys.appearanceMode)
            NSApp?.appearance = appearanceMode.nsAppearance
            onAppearanceChanged?(appearanceMode)
        }
    }

    var defaultPanelsPinned: Bool {
        didSet { UserDefaults.standard.set(defaultPanelsPinned, forKey: Keys.defaultPanelsPinned) }
    }

    var enableDropShelfShake: Bool {
        didSet { UserDefaults.standard.set(enableDropShelfShake, forKey: Keys.enableDropShelfShake) }
    }

    var autoCloseQuickPanelsOnBlur: Bool {
        didSet { UserDefaults.standard.set(autoCloseQuickPanelsOnBlur, forKey: Keys.autoCloseQuickPanelsOnBlur) }
    }

    var dragSnapEnabled: Bool {
        didSet {
            UserDefaults.standard.set(dragSnapEnabled, forKey: Keys.dragSnapEnabled)
            refreshDragSnapWiring()
        }
    }

    var enabledModules: Set<ModuleID> {
        didSet {
            saveEnabledModules()
            syncServicesWithModules()
        }
    }

    var showCPUInMenuBar: Bool {
        didSet { UserDefaults.standard.set(showCPUInMenuBar, forKey: Keys.showCPU) }
    }
    var showGPUInMenuBar: Bool {
        didSet { UserDefaults.standard.set(showGPUInMenuBar, forKey: Keys.showGPU) }
    }
    var showMemoryInMenuBar: Bool {
        didSet { UserDefaults.standard.set(showMemoryInMenuBar, forKey: Keys.showMem) }
    }
    var showNetInMenuBar: Bool {
        didSet { UserDefaults.standard.set(showNetInMenuBar, forKey: Keys.showNet) }
    }
    var showDiskIOInMenuBar: Bool {
        didSet { UserDefaults.standard.set(showDiskIOInMenuBar, forKey: Keys.showDiskIO) }
    }
    var showBatteryInMenuBar: Bool {
        didSet { UserDefaults.standard.set(showBatteryInMenuBar, forKey: Keys.showBattery) }
    }
    var showPowerInMenuBar: Bool {
        didSet { UserDefaults.standard.set(showPowerInMenuBar, forKey: Keys.showPower) }
    }
    var showDockIcon: Bool {
        didSet {
            UserDefaults.standard.set(showDockIcon, forKey: Keys.showDock)
            NSApp.setActivationPolicy(showDockIcon ? .regular : .accessory)
        }
    }
    var enableMenuBarCollapse: Bool {
        didSet {
            UserDefaults.standard.set(enableMenuBarCollapse, forKey: Keys.enableMenuBarCollapse)
            onMenuBarCollapseChanged?()
        }
    }
    var enableMenuBarHoverExpand: Bool {
        didSet {
            UserDefaults.standard.set(enableMenuBarHoverExpand, forKey: Keys.enableMenuBarHoverExpand)
            onMenuBarCollapseChanged?()
        }
    }
    var menuBarAutoRehideSeconds: Int {
        didSet {
            UserDefaults.standard.set(menuBarAutoRehideSeconds, forKey: Keys.menuBarAutoRehideSeconds)
            onMenuBarCollapseChanged?()
        }
    }
    var menuBarDividerStyle: String {
        didSet {
            UserDefaults.standard.set(menuBarDividerStyle, forKey: Keys.menuBarDividerStyle)
            onMenuBarCollapseChanged?()
        }
    }
    var enableOmniNotch: Bool {
        didSet {
            UserDefaults.standard.set(enableOmniNotch, forKey: Keys.enableOmniNotch)
            onOmniNotchChanged?(enableOmniNotch)
        }
    }
    var showScreenshotQuickAccess: Bool {
        didSet {
            UserDefaults.standard.set(showScreenshotQuickAccess, forKey: Keys.showScreenshotQuickAccess)
        }
    }
    var batteryChargeAlertEnabled: Bool {
        didSet {
            UserDefaults.standard.set(batteryChargeAlertEnabled, forKey: Keys.batteryChargeAlert80)
        }
    }
    @ObservationIgnored var didAlertBattery80 = false
    var activeRolePreset: RolePresetKind? {
        didSet {
            if let activeRolePreset {
                UserDefaults.standard.set(activeRolePreset.rawValue, forKey: Keys.activeRolePreset)
            } else {
                UserDefaults.standard.removeObject(forKey: Keys.activeRolePreset)
            }
        }
    }
    var hasCompletedOnboarding: Bool {
        didSet {
            UserDefaults.standard.set(hasCompletedOnboarding, forKey: Keys.hasCompletedOnboarding)
        }
    }
    var appLanguage: AppLanguage {
        didSet {
            UserDefaults.standard.set(appLanguage.rawValue, forKey: Keys.appLanguage)
            OmniL10n.setActiveLanguage(appLanguage)
            languageRevision &+= 1
            onLanguageChanged?(appLanguage)
        }
    }
    var showNextMeetingInMenuBar: Bool {
        didSet {
            UserDefaults.standard.set(showNextMeetingInMenuBar, forKey: Keys.showNextMeetingInMenuBar)
        }
    }
    var syncDirectoryPath: String {
        didSet {
            UserDefaults.standard.set(syncDirectoryPath, forKey: Keys.syncDirectoryPath)
        }
    }
    var latestUpdateInfo: ReleaseUpdateInfo?
    var isCheckingUpdates: Bool = false
    var isDownloadingUpdate: Bool = false
    var updateCheckError: String?

    // MARK: - UI Navigation Callbacks (Wired by AppDelegate)
    var onOpenWorkspace: (() -> Void)?
    var onOpenStandaloneTool: ((StandaloneToolID, String?) -> Void)?
    var onToggleCommandPalette: (() -> Void)?
    var onOpenCommandPaletteWithQuery: ((String) -> Void)?
    var onToggleClipboardPicker: (() -> Void)?
    var onToggleDropShelf: (() -> Void)?
    var onShowDropShelf: (() -> Void)?
    var onClosePopover: (() -> Void)?
    var onTriggerTranslateSelection: (() -> Void)?
    var onPresentTranslationText: ((String, String) -> Void)?
    var onShowExtensionListResults: ((String, [ExtensionListItem]) -> Void)?
    var onTriggerRightClickMenu: (() -> Void)?
    var onToggleScreenRuler: (() -> Void)?
    var onToggleWindowSwitcher: (() -> Void)?
    var onToggleShortcutCheatsheet: (() -> Void)?
    var onToggleKeystrokeHUD: (() -> Void)?
    var onToggleMenuBarCollapse: (() -> Void)?
    var onMenuBarCollapseChanged: (() -> Void)?
    var onSetMenuBarCollapsed: ((Bool) -> Void)?
    var isMenuBarCollapsedProvider: (() -> Bool)?
    var onOmniNotchChanged: ((Bool) -> Void)?
    var onPowerSleepChanged: ((Bool) -> Void)?
    var onShowOnboarding: (() -> Void)?
    var onAppearanceChanged: ((AppAppearanceMode) -> Void)?
    var onLanguageChanged: ((AppLanguage) -> Void)?

    var popoverTileIDs: [PopoverTileID] {
        didSet {
            UserDefaults.standard.set(popoverTileIDs.map(\.rawValue), forKey: Keys.popoverTiles)
        }
    }

    var pinnedHubToolIDs: [String] {
        didSet {
            UserDefaults.standard.set(pinnedHubToolIDs, forKey: Keys.pinnedHubTools)
        }
    }

    var recentHubToolIDs: [String] {
        didSet {
            UserDefaults.standard.set(recentHubToolIDs, forKey: Keys.recentHubTools)
        }
    }

    enum Keys {
        static let enabledModules = "omnikit.enabledModules"
        static let showCPU = "omnikit.menuBar.showCPU"
        static let showGPU = "omnikit.menuBar.showGPU"
        static let showMem = "omnikit.menuBar.showMem"
        static let showNet = "omnikit.menuBar.showNet"
        static let showDiskIO = "omnikit.menuBar.showDiskIO"
        static let showBattery = "omnikit.menuBar.showBattery"
        static let showPower = "omnikit.menuBar.showPower"
        static let showDock = "omnikit.showDockIcon"
        static let appearanceMode = "omnikit.appearanceMode"
        static let defaultPanelsPinned = "omnikit.defaultPanelsPinned"
        static let enableDropShelfShake = "omnikit.enableDropShelfShake"
        static let autoCloseQuickPanelsOnBlur = "omnikit.autoCloseQuickPanelsOnBlur"
        static let popoverTiles = "omnikit.popover.tiles"
        static let pinnedHubTools = "omnikit.hub.pinned"
        static let recentHubTools = "omnikit.hub.recent"
        static let enableMenuBarCollapse = "omnikit.menuBar.collapse"
        static let enableMenuBarHoverExpand = "omnikit.menuBar.hoverExpand"
        static let menuBarAutoRehideSeconds = "omnikit.menuBar.rehideSeconds"
        static let menuBarDividerStyle = "omnikit.menuBar.dividerStyle"
        static let enableOmniNotch = "omnikit.enableOmniNotch"
        static let showScreenshotQuickAccess = "omnikit.screenshot.quickAccess"
        static let batteryChargeAlert80 = "omnikit.battery.chargeAlert80"
        static let activeRolePreset = "omnikit.rolePreset"
        static let hasCompletedOnboarding = "omnikit.hasCompletedOnboarding"
        static let appLanguage = "omnikit.appLanguage"
        static let showNextMeetingInMenuBar = "omnikit.menuBar.showNextMeeting"
        static let syncDirectoryPath = "omnikit.syncDirectoryPath"
        static let disabledExtensions = "omnikit.disabledExtensions"
        static let didSeedExampleExtensions = "omnikit.extensions.didSeedExamples"
        static let dragSnapEnabled = "omnikit.windowManager.dragSnap"
        static let pinnedProjectPaths = "omnikit.projects.pinnedPaths"
    }

    init(smokeTestMode: Bool = false) {
        let baseSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let supportDir = baseSupport.appendingPathComponent("OmniKit", isDirectory: true)
        try? FileManager.default.createDirectory(at: supportDir, withIntermediateDirectories: true)
        self.appSupportDirectory = supportDir

        let defaults = UserDefaults.standard
        let initialLanguage = defaults.string(forKey: Keys.appLanguage).flatMap(AppLanguage.init(rawValue:)) ?? .system
        self.appLanguage = initialLanguage
        OmniL10n.setActiveLanguage(initialLanguage)

        self.clipboardService = ClipboardMonitorService(storageDirectory: supportDir)
        self.screenshotService = ScreenshotService(storageDirectory: supportDir)
        self.colorPickerService = ColorPickerService(storageDirectory: supportDir)
        self.hostsStore = HostsStore(storageDirectory: supportDir)
        self.snippetStore = SnippetStore(storageDirectory: supportDir)
        self.tunnelService = TunnelManagerService(storageDirectory: supportDir)
        self.translationService = TranslationService(storageDirectory: supportDir)
        self.rightClickConfigStore = RightClickConfigStore(storageDirectory: supportDir)
        self.focusTimerService = FocusTimerService(storageDirectory: supportDir)
        self.scratchpadStore = ScratchpadStore(storageDirectory: supportDir)
        self.inputPeripheralsService = InputPeripheralsService(storageDirectory: supportDir, smokeTestMode: smokeTestMode)
        self.privacyGuardService = PrivacyGuardService(smokeTestMode: smokeTestMode)
        self.windowWorkspaceStore = WindowWorkspaceStore(storageDirectory: supportDir)
        self.commandFrecencyStore = CommandFrecencyStore(storageURL: supportDir.appendingPathComponent("command_frecency.json"))
        self.meetingReminderService = MeetingReminderService(smokeTestMode: smokeTestMode)
        self.aiService = AIAssistantService(storageDirectory: supportDir)
        self.pipelineStore = WorkflowPipelineStore(storageDirectory: supportDir)
        self.gitIdentityStore = GitIdentityStore(storageDirectory: supportDir)
        self.automationService = AutomationTriggerService(storageDirectory: supportDir)
        if !translationService.customAPI.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && aiService.config.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            aiService.syncFromTranslatorConfig(translationService.customAPI)
        }
        self.hostsProfiles = hostsStore.profiles
        self.snippets = snippetStore.snippets
        self.rightClickConfig = rightClickConfigStore.loadOrDiscover()
        self.scratchpadNotes = scratchpadStore.notes
        self.windowWorkspaces = windowWorkspaceStore.presets
        self.workflowPipelines = pipelineStore.pipelines
        self.gitProfiles = gitIdentityStore.profiles
        self.focusTimerService.keepAwakeService = self.keepAwake
        self.focusTimerService.translationService = self.translationService

        let savedPresetKind = UserDefaults.standard.string(forKey: Keys.activeRolePreset).flatMap(RolePresetKind.init(rawValue:))
        let hasCompletedWelcome = UserDefaults.standard.bool(forKey: Keys.hasCompletedOnboarding)
        if let saved = UserDefaults.standard.stringArray(forKey: Keys.enabledModules) {
            var loaded = Set(saved.compactMap(ModuleID.init(rawValue:)))
            let allowAutoInsertNewModules = (savedPresetKind == nil || savedPresetKind == .allInOne)
            var didMigrate = false
            if !UserDefaults.standard.bool(forKey: "omnikit.migrated.v2") {
                if allowAutoInsertNewModules {
                    loaded.insert(.trafficMonitor)
                    loaded.insert(.packetCapture)
                    didMigrate = true
                }
                UserDefaults.standard.set(true, forKey: "omnikit.migrated.v2")
            }
            if !UserDefaults.standard.bool(forKey: "omnikit.migrated.v3") {
                if allowAutoInsertNewModules {
                    loaded.insert(.appUninstaller)
                    loaded.insert(.systemCleaner)
                    didMigrate = true
                }
                UserDefaults.standard.set(true, forKey: "omnikit.migrated.v3")
            }
            if !UserDefaults.standard.bool(forKey: "omnikit.migrated.v4") {
                if allowAutoInsertNewModules {
                    loaded.insert(.tunnelManager)
                    loaded.insert(.translator)
                    loaded.insert(.rightClickHelper)
                    didMigrate = true
                }
                UserDefaults.standard.set(true, forKey: "omnikit.migrated.v4")
            }
            if !UserDefaults.standard.bool(forKey: "omnikit.migrated.v5") {
                if allowAutoInsertNewModules {
                    loaded.insert(.focusTimer)
                    loaded.insert(.scratchpad)
                    loaded.insert(.appUpdater)
                    didMigrate = true
                }
                UserDefaults.standard.set(true, forKey: "omnikit.migrated.v5")
            }
            if !UserDefaults.standard.bool(forKey: "omnikit.migrated.v6") {
                if allowAutoInsertNewModules {
                    loaded.insert(.apiClient)
                    loaded.insert(.pdfTools)
                    loaded.insert(.batchRename)
                    loaded.insert(.lanShare)
                    loaded.insert(.localServices)
                    didMigrate = true
                }
                UserDefaults.standard.set(true, forKey: "omnikit.migrated.v6")
            }
            if !UserDefaults.standard.bool(forKey: "omnikit.migrated.v7") {
                if allowAutoInsertNewModules {
                    loaded.insert(.screenRecorder)
                    loaded.insert(.inputPeripherals)
                    loaded.insert(.usbInspector)
                    loaded.insert(.diskLens)
                    loaded.insert(.privacyGuard)
                    didMigrate = true
                }
                UserDefaults.standard.set(true, forKey: "omnikit.migrated.v7")
            }
            if !UserDefaults.standard.bool(forKey: "omnikit.migrated.v8") {
                if allowAutoInsertNewModules {
                    loaded.insert(.miniCalendar)
                    didMigrate = true
                }
                UserDefaults.standard.set(true, forKey: "omnikit.migrated.v8")
            }
            if !UserDefaults.standard.bool(forKey: "omnikit.migrated.v9") {
                if allowAutoInsertNewModules {
                    loaded.insert(.aiAssistant)
                    didMigrate = true
                }
                UserDefaults.standard.set(true, forKey: "omnikit.migrated.v9")
            }
            self.enabledModules = loaded
            if didMigrate {
                UserDefaults.standard.set(loaded.map(\.rawValue), forKey: Keys.enabledModules)
            }
        } else {
            let initialModules = hasCompletedWelcome
                ? Set(ModuleID.allCases)
                : RolePresetEngine.spec(for: .minimalDaily).enabledModules
            self.enabledModules = initialModules
            UserDefaults.standard.set(true, forKey: "omnikit.migrated.v2")
            UserDefaults.standard.set(true, forKey: "omnikit.migrated.v3")
            UserDefaults.standard.set(true, forKey: "omnikit.migrated.v4")
            UserDefaults.standard.set(true, forKey: "omnikit.migrated.v5")
            UserDefaults.standard.set(true, forKey: "omnikit.migrated.v6")
            UserDefaults.standard.set(true, forKey: "omnikit.migrated.v7")
            UserDefaults.standard.set(true, forKey: "omnikit.migrated.v8")
            UserDefaults.standard.set(true, forKey: "omnikit.migrated.v9")
            UserDefaults.standard.set(initialModules.map(\.rawValue), forKey: Keys.enabledModules)
        }

        self.activeRolePreset = defaults.string(forKey: Keys.activeRolePreset).flatMap(RolePresetKind.init(rawValue:))
        self.hasCompletedOnboarding = defaults.object(forKey: Keys.hasCompletedOnboarding) as? Bool ?? false
        self.showNextMeetingInMenuBar = defaults.object(forKey: Keys.showNextMeetingInMenuBar) as? Bool ?? true
        self.showCPUInMenuBar = defaults.object(forKey: Keys.showCPU) as? Bool ?? true
        self.showGPUInMenuBar = defaults.object(forKey: Keys.showGPU) as? Bool ?? false
        self.showMemoryInMenuBar = defaults.object(forKey: Keys.showMem) as? Bool ?? true
        self.showNetInMenuBar = defaults.object(forKey: Keys.showNet) as? Bool ?? false
        self.showDiskIOInMenuBar = defaults.object(forKey: Keys.showDiskIO) as? Bool ?? false
        self.showBatteryInMenuBar = defaults.object(forKey: Keys.showBattery) as? Bool ?? false
        self.showPowerInMenuBar = defaults.object(forKey: Keys.showPower) as? Bool ?? false
        self.showDockIcon = defaults.object(forKey: Keys.showDock) as? Bool ?? false
        self.defaultPanelsPinned = defaults.object(forKey: Keys.defaultPanelsPinned) as? Bool ?? false
        self.enableDropShelfShake = defaults.object(forKey: Keys.enableDropShelfShake) as? Bool ?? true
        self.autoCloseQuickPanelsOnBlur = defaults.object(forKey: Keys.autoCloseQuickPanelsOnBlur) as? Bool ?? false
        self.dragSnapEnabled = defaults.object(forKey: Keys.dragSnapEnabled) as? Bool ?? false
        self.enableMenuBarCollapse = defaults.object(forKey: Keys.enableMenuBarCollapse) as? Bool ?? false
        self.enableMenuBarHoverExpand = defaults.object(forKey: Keys.enableMenuBarHoverExpand) as? Bool ?? true
        self.menuBarAutoRehideSeconds = defaults.object(forKey: Keys.menuBarAutoRehideSeconds) as? Int ?? 8
        self.menuBarDividerStyle = defaults.string(forKey: Keys.menuBarDividerStyle) ?? "|"
        self.enableOmniNotch = defaults.object(forKey: Keys.enableOmniNotch) as? Bool ?? false
        self.showScreenshotQuickAccess = defaults.object(forKey: Keys.showScreenshotQuickAccess) as? Bool ?? true
        self.batteryChargeAlertEnabled = defaults.object(forKey: Keys.batteryChargeAlert80) as? Bool ?? false
        self.activeRolePreset = defaults.string(forKey: Keys.activeRolePreset).flatMap(RolePresetKind.init(rawValue:))
        self.hasCompletedOnboarding = defaults.object(forKey: Keys.hasCompletedOnboarding) as? Bool ?? false
        self.showNextMeetingInMenuBar = defaults.object(forKey: Keys.showNextMeetingInMenuBar) as? Bool ?? true
        self.syncDirectoryPath = defaults.string(forKey: Keys.syncDirectoryPath) ?? ""
        self.disabledExtensionIDs = Set(defaults.stringArray(forKey: Keys.disabledExtensions) ?? [])
        self.pinnedProjectPaths = defaults.stringArray(forKey: Keys.pinnedProjectPaths) ?? []

        if let savedTiles = defaults.stringArray(forKey: Keys.popoverTiles) {
            let decoded = savedTiles.compactMap(PopoverTileID.init(rawValue:))
            self.popoverTileIDs = decoded.isEmpty ? PopoverTileID.defaultEight : Array(decoded.prefix(8))
        } else {
            self.popoverTileIDs = hasCompletedWelcome
                ? PopoverTileID.defaultEight
                : RolePresetEngine.spec(for: .minimalDaily).popoverTiles
        }
        self.pinnedHubToolIDs = defaults.stringArray(forKey: Keys.pinnedHubTools) ?? []
        self.recentHubToolIDs = defaults.stringArray(forKey: Keys.recentHubTools) ?? []

        if let savedAppearance = defaults.string(forKey: Keys.appearanceMode),
           let mode = AppAppearanceMode(rawValue: savedAppearance) {
            self.appearanceMode = mode
        } else {
            self.appearanceMode = .system
        }

        if !smokeTestMode {
            NSApp?.appearance = appearanceMode.nsAppearance
            packetCaptureService.cleanupOrphanedSystemProxyIfNeeded()
            focusModeService.cleanupOrphanedStateIfNeeded()
            translationService.unifiedAIConfigProvider = { [weak self] in
                guard let self, self.isAIReady else { return nil }
                return self.aiService.config
            }
            inputPeripheralsService.clipboardMonitor = clipboardService
            screenshotService.shouldShowQuickAccess = { [weak self] in
                self?.showScreenshotQuickAccess ?? false
            }
            hotkeyManager.onTrigger = { [weak self] action in
                self?.handleHotkey(action)
            }
            syncServicesWithModules()
            if !isEnabled(.systemMonitor) {
                sampleOnce()
            }
            if isEnabled(.portManager) {
                Task { await refreshPorts() }
            }
            if hasCompletedOnboarding && isEnabled(.trafficMonitor) && trafficService.publicIPInfo == nil {
                Task { await trafficService.refreshPublicIP() }
            }
            reloadCustomScripts()
            reloadExtensions()
            refreshProjectCommands()
            installSleepWakeObservers()
            inputPeripheralsService.snippetsProvider = { [weak self] in
                self?.snippets ?? []
            }
            wireAutomationService()
            automationService.start()
        } else {
            sampleOnce(sync: true)
        }
    }

    func isEnabled(_ module: ModuleID) -> Bool {
        enabledModules.contains(module)
    }

    /// Re-applies drag-snap wiring after the user flips its dedicated toggle.
    func refreshDragSnapWiring() {
        windowManager.setDragSnapEnabled(isEnabled(.windowManager) && dragSnapEnabled, permissionManager: permissionManager)
    }

    func setModule(_ module: ModuleID, enabled: Bool) {
        if enabled {
            enabledModules.insert(module)
        } else {
            enabledModules.remove(module)
        }
        if !isApplyingPreset, let activeRolePreset,
           enabledModules != RolePresetEngine.spec(for: activeRolePreset).enabledModules {
            self.activeRolePreset = nil
        }
    }

    private func saveEnabledModules() {
        UserDefaults.standard.set(enabledModules.map(\.rawValue), forKey: Keys.enabledModules)
    }

    func syncServicesWithModules() {
        if isEnabled(.systemMonitor) {
            startMonitorTimer()
        } else {
            stopMonitorTimer()
        }

        if isEnabled(.trafficMonitor) {
            trafficService.startPolling()
        } else {
            trafficService.stopPolling()
        }

        if !isEnabled(.packetCapture) && packetCaptureService.isRunning {
            packetCaptureService.stop()
        }

        if isEnabled(.clipboard) {
            clipboardService.startMonitoring()
        } else {
            clipboardService.stopMonitoring()
        }

        if !isEnabled(.keepAwake) && keepAwake.isActive {
            keepAwake.deactivate(showToast: false)
        }

        if !isEnabled(.tunnelManager) && tunnelService.hasActiveOrConnectingTunnels {
            tunnelService.stopAll()
        }

        if !isEnabled(.focusTimer) && focusTimerService.isRunning {
            focusTimerService.pause()
        }

        privacyGuardService.setModuleEnabled(isEnabled(.privacyGuard))
        inputPeripheralsService.setModuleEnabled(isEnabled(.inputPeripherals))
        if !isEnabled(.lanShare) && lanShareService.isRunning {
            lanShareService.stop()
        }
        if !isEnabled(.screenRecorder) && screenRecorderService.isRecording {
            screenRecorderService.stopRecording()
        }

        meetingReminderService.setModuleEnabled(isEnabled(.miniCalendar))

        windowManager.setAXWarmupEnabled(isEnabled(.windowManager) || isEnabled(.translator))
        windowManager.setDragSnapEnabled(isEnabled(.windowManager) && dragSnapEnabled, permissionManager: permissionManager)
        translationService.setModuleEnabled(isEnabled(.translator))
        if !isEnabled(.translator) && regionWatchTranslateService.isActive {
            regionWatchTranslateService.stop()
        }
        screenshotService.onTranslateText = { [weak self] text, sourceLabel in
            self?.presentTranslation(text: text, sourceLabel: sourceLabel)
        }
        screenshotService.translateTextProvider = { [weak self] line in
            guard let self else { return nil }
            let result = await self.translationService.translate(line, recordHistory: false)
            return result.errorMessage == nil ? result.translatedText : nil
        }
        screenshotService.isAIEnabled = { [weak self] in
            self?.isAIReady ?? false
        }
        screenshotService.onOCRTextToAI = { [weak self] recognized, action in
            self?.openAIAssistant(action: action, initialInput: recognized, autoRun: true)
        }
        screenshotService.onImageToAI = { [weak self] cgImage in
            guard let self else { return }
            self.aiService.attachImage(cgImage: cgImage)
            self.openAIAssistant(
                action: .ask,
                initialInput: OmniL10n.loc("请分析这张截图的内容并给出关键结论或解决方案", lang: self.appLanguage),
                autoRun: true
            )
        }
        screenshotService.onStartRegionRecording = { [weak self] regionPoints, targetScreen in
            guard let self else { return }
            self.screenRecorderService.startWithRegion(regionPoints, on: targetScreen, permissionManager: self.permissionManager)
        }
        screenshotService.onStartRegionWatchTranslate = { [weak self] regionPoints, targetScreen in
            guard let self else { return }
            self.regionWatchTranslateService.start(
                withRegion: regionPoints,
                on: targetScreen,
                permissionManager: self.permissionManager,
                translationService: self.translationService
            )
        }
        screenshotService.onPickColorHex = { [weak self] hex in
            self?.colorPickerService.recordPickedHex(hex)
        }
        screenshotService.onSendURLToDropShelf = { [weak self] url in
            guard let self else { return }
            self.addDropShelfURLs([url])
            self.onToggleDropShelf?()
            ToastHUDController.shared.show(message: OmniL10n.loc("已加入隔空暂存柜"), symbol: "tray.and.arrow.down.fill", accent: .teal)
        }
        screenshotService.onOCRTextToScratchpad = { [weak self] text in
            guard let self else { return }
            _ = self.addScratchpadNote(title: OmniL10n.loc("OCR 识别"), content: text)
            self.openStandaloneTool(.scratchpad)
            ToastHUDController.shared.show(message: OmniL10n.loc("已保存到暂存便签"), symbol: "note.text.badge.plus", accent: .blue)
        }
        screenshotService.onOCRTextToSnippet = { [weak self] text in
            guard let self else { return }
            let preview = String(text.prefix(20)).replacingOccurrences(of: "\n", with: " ")
            self.addSnippet(
                title: preview.isEmpty ? OmniL10n.loc("OCR 片段") : preview,
                keyword: "ocr-\(Int(Date().timeIntervalSince1970) % 10000)",
                category: OmniL10n.loc("截图提取"),
                content: text
            )
            self.openStandaloneTool(.snippets)
            ToastHUDController.shared.show(message: OmniL10n.loc("已保存为常用文本片段"), symbol: "text.badge.plus", accent: .purple)
        }
        screenRecorderService.onExportReady = { [weak self] record, preferredScreen in
            guard let self else { return }
            Task { @MainActor [weak self] in
                let thumb = await ScreenRecorderService.generateThumbnail(for: record.url, format: record.format)
                guard let self else { return }
                self.screenshotService.showRecordingQuickAccess(
                    record: record,
                    thumbnail: thumb,
                    alreadyCopied: self.screenRecorderService.config.copyToClipboardOnFinish,
                    preferredScreen: preferredScreen,
                    onCopyFile: { rec in
                        let pb = NSPasteboard.general
                        pb.clearContents()
                        pb.writeObjects([rec.url as NSURL])
                        ToastHUDController.shared.show(message: OmniL10n.loc("已复制录屏文件"), symbol: "doc.on.doc", accent: .green)
                    },
                    onOpen: { rec in
                        NSWorkspace.shared.open(rec.url)
                    },
                    onReveal: { rec in
                        NSWorkspace.shared.activateFileViewerSelecting([rec.url])
                    },
                    onTrim: record.format == .mp4 ? { [weak self] _ in
                        self?.openStandaloneTool(.screenRecorder)
                    } : nil,
                    onShareLAN: { [weak self] rec in
                        guard let self else { return }
                        self.lanShareService.addSharedFiles([rec.url])
                        if !self.lanShareService.isRunning {
                            self.lanShareService.start()
                        }
                        self.openStandaloneTool(.lanShare)
                    }
                )
            }
        }

        hotkeyManager.syncRegistrations { [weak self] module in
            self?.isEnabled(module) ?? false
        }
    }

}
