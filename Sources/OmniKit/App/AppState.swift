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
    private final class ProcessSamplerBox: @unchecked Sendable {
        let sampler = ProcessTelemetrySampler()
    }

    private final class MetricsSamplerBox: @unchecked Sendable {
        let sampler = SystemMetricsSampler()
    }

    // MARK: - Storage
    let appSupportDirectory: URL

    // MARK: - Core Services & Stores
    let permissionManager = PermissionManager()
    let hotkeyManager = HotkeyManager()
    let keepAwake = KeepAwakeService()
    let windowManager = WindowManagerService()
    let screenshotService = ScreenshotService()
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

    // MARK: - Live Telemetry
    @ObservationIgnored private let metricsSamplerBox = MetricsSamplerBox()
    @ObservationIgnored private let metricsSampleQueue = DispatchQueue(label: "com.omnikit.metricstelemetry", qos: .utility)
    @ObservationIgnored private var isSamplingMetrics = false
    @ObservationIgnored private let processSamplerBox = ProcessSamplerBox()
    @ObservationIgnored private let processSampleQueue = DispatchQueue(label: "com.omnikit.processtelemetry", qos: .utility)
    @ObservationIgnored private var isSamplingProcesses = false
    private var monitorTimer: Timer?
    private var monitorTickCount = 0
    private(set) var metrics: SystemMetricsSnapshot = .empty
    private(set) var metricHistory: [MetricPoint] = []
    private(set) var topCPUProcesses: [ProcessResourceSample] = []
    private(set) var topMemoryProcesses: [ProcessResourceSample] = []
    private(set) var processCatalog: [ProcessResourceSample] = []

    // MARK: - Ports
    private(set) var listeningPorts: [PortEntry] = []
    private(set) var isScanningPorts: Bool = false

    // MARK: - Hosts, Snippets & Right-Click Reactive Snapshots
    var hostsProfiles: [HostsProfile] = []
    var snippets: [SnippetItem] = []
    private(set) var rightClickConfig: RightClickHelperConfig = RightClickHelperConfig()
    var scratchpadNotes: [ScratchpadNote] = []
    var customScripts: [CustomScriptCommand] = []
    var installedExtensions: [InstalledOmniExtension] = []
    var runningExtensionIDs: Set<String> = []
    private(set) var windowWorkspaces: [WindowWorkspacePreset] = []
    var workflowPipelines: [WorkflowPipeline] = []
    var gitProfiles: [GitIdentityProfile] = []
    private(set) var isPowerPaused: Bool = false
    @ObservationIgnored private var sleepObservers: [NSObjectProtocol] = []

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
    @ObservationIgnored private var isApplyingPreset = false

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
    @ObservationIgnored private var didAlertBattery80 = false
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
    }

    init(smokeTestMode: Bool = false) {
        let baseSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let supportDir = baseSupport.appendingPathComponent("OmniKit", isDirectory: true)
        try? FileManager.default.createDirectory(at: supportDir, withIntermediateDirectories: true)
        self.appSupportDirectory = supportDir

        self.clipboardService = ClipboardMonitorService(storageDirectory: supportDir)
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

        let defaults = UserDefaults.standard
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
        self.enableOmniNotch = defaults.object(forKey: Keys.enableOmniNotch) as? Bool ?? false
        self.showScreenshotQuickAccess = defaults.object(forKey: Keys.showScreenshotQuickAccess) as? Bool ?? true
        self.batteryChargeAlertEnabled = defaults.object(forKey: Keys.batteryChargeAlert80) as? Bool ?? false
        self.activeRolePreset = defaults.string(forKey: Keys.activeRolePreset).flatMap(RolePresetKind.init(rawValue:))
        self.hasCompletedOnboarding = defaults.object(forKey: Keys.hasCompletedOnboarding) as? Bool ?? false
        let initialLanguage = defaults.string(forKey: Keys.appLanguage).flatMap(AppLanguage.init(rawValue:)) ?? .system
        self.appLanguage = initialLanguage
        OmniL10n.setActiveLanguage(initialLanguage)
        self.showNextMeetingInMenuBar = defaults.object(forKey: Keys.showNextMeetingInMenuBar) as? Bool ?? true
        self.syncDirectoryPath = defaults.string(forKey: Keys.syncDirectoryPath) ?? ""
        self.disabledExtensionIDs = Set(defaults.stringArray(forKey: Keys.disabledExtensions) ?? [])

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
            installSleepWakeObservers()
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

    private func syncServicesWithModules() {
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

    // MARK: - Telemetry Sampling

    private func startMonitorTimer() {
        guard monitorTimer == nil else { return }
        metricsSamplerBox.sampler.startGPUSubSampling()
        sampleOnce()
        // Immediate 0.35s follow-up tick populates delta-based CPU% & per-process CPU right at launch
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            self?.sampleOnce()
            self?.refreshProcessTopLists()
        }
        monitorTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.sampleOnce()
            }
        }
    }

    private func stopMonitorTimer() {
        monitorTimer?.invalidate()
        monitorTimer = nil
        metricsSamplerBox.sampler.stopGPUSubSampling()
    }

    func sampleOnce(sync: Bool = false) {
        if sync {
            let snap = metricsSampleQueue.sync {
                metricsSamplerBox.sampler.sample()
            }
            applySampledMetrics(snap)
            return
        }
        guard !isSamplingMetrics else { return }
        isSamplingMetrics = true
        let samplerBox = metricsSamplerBox
        metricsSampleQueue.async { [weak self] in
            let snap = samplerBox.sampler.sample()
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isSamplingMetrics = false
                self.applySampledMetrics(snap)
            }
        }
    }

    private func applySampledMetrics(_ snap: SystemMetricsSnapshot) {
        metrics = snap
        let point = MetricPoint(
            timestamp: snap.timestamp,
            cpuPercent: snap.cpuTotal * 100.0,
            gpuPercent: snap.gpuUtilizationPercent,
            memoryPercent: snap.memoryPressureRatio * 100.0,
            downloadBps: snap.netDownloadBps,
            uploadBps: snap.netUploadBps,
            diskReadBps: snap.diskReadBps,
            diskWriteBps: snap.diskWriteBps
        )
        metricHistory.append(point)
        if metricHistory.count > 60 {
            metricHistory.removeFirst(metricHistory.count - 60)
        }

        monitorTickCount += 1
        if monitorTickCount == 1 || monitorTickCount % 2 == 0 {
            refreshProcessTopLists()
        }

        if keepAwake.isActive && keepAwake.autoDisableOnLowBattery,
           snap.hasBattery && !snap.isPluggedIn && snap.batteryPercent > 0 && snap.batteryPercent < 20 {
            keepAwake.deactivate(showToast: false)
            ToastHUDController.shared.show(
                message: OmniL10n.loc("电量低于 20%，已自动暂停防休眠以节省电量"),
                symbol: "battery.25",
                accent: .orange
            )
        }

        if batteryChargeAlertEnabled && snap.hasBattery {
            if !snap.isPluggedIn || snap.batteryPercent < 75 {
                didAlertBattery80 = false
            } else if snap.isPluggedIn && snap.isCharging && snap.batteryPercent >= 80 && !didAlertBattery80 {
                didAlertBattery80 = true
                ToastHUDController.shared.show(
                    message: OmniL10n.locf("电池已充至 %.0f%%，建议拔除电源以延长寿命", snap.batteryPercent),
                    symbol: "battery.75",
                    accent: .green
                )
            }
        }
    }

    func applySanitizedPreviewNetwork(
        localIP: String = "192.168.1.100",
        primaryInterface: String = "en0",
        vpnInterface: String? = "utun0",
        vpnIP: String? = "198.18.0.1"
    ) {
        metrics.localIPAddress = localIP
        metrics.primaryInterface = primaryInterface
        metrics.vpnInterface = vpnInterface
        metrics.vpnIPAddress = vpnIP
    }

    func refreshProcessTopLists() {
        guard !isSamplingProcesses else { return }
        isSamplingProcesses = true
        let samplerBox = processSamplerBox
        processSampleQueue.async { [weak self] in
            let snap = samplerBox.sampler.sampleSnapshots(topLimit: 10, catalogLimit: 400)
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.topCPUProcesses = snap.byCPU
                self.topMemoryProcesses = snap.byMemory
                self.processCatalog = snap.catalog
                self.isSamplingProcesses = false
            }
        }
    }

    func openProcessInspector(pid: Int32) {
        inspectedProcessPID = pid
        systemMonitorTab = 1
        refreshProcessTopLists()
        Task {
            await trafficService.refreshProcessesAndConnections()
            await refreshPorts()
        }
        openStandaloneTool(.systemMonitor)
    }

    func killAnyProcess(pid: Int32, name: String, force: Bool = false) {
        let ok = PortScanner.killProcess(pid: pid, force: force)
        if ok {
            ToastHUDController.shared.show(
                message: OmniL10n.locf("已终止进程 %@ (PID %@)", "\(name)", "\(pid)"),
                symbol: "xmark.circle.fill",
                accent: .red
            )
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                self?.refreshProcessTopLists()
            }
        } else {
            ToastHUDController.shared.show(
                message: OmniL10n.loc("终止失败，可能需要更高权限"),
                symbol: "exclamationmark.triangle.fill",
                accent: .orange
            )
        }
    }

    // MARK: - Hotkey & Tool Triggers

    func handleHotkey(_ action: HotkeyAction) {
        switch action {
        case .commandPalette:
            onToggleCommandPalette?()
        case .screenshotInteractive:
            triggerScreenshot(mode: .interactive)
        case .screenshotOCR:
            triggerScreenshot(mode: .ocrOnly)
        case .clipboardPicker:
            onToggleClipboardPicker?()
        case .colorPicker:
            triggerColorPicker()
        case .dropShelf:
            onToggleDropShelf?()
        case .trafficMonitor:
            openStandaloneTool(.trafficMonitor)
        case .packetCapture:
            openStandaloneTool(.packetCapture)
        case .translateSelection:
            onTriggerTranslateSelection?()
        case .screenshotTranslate:
            triggerScreenshot(mode: .ocrTranslate)
        case .rightClickMenu:
            onTriggerRightClickMenu?()
        case .tunnelManager:
            openStandaloneTool(.tunnelManager)
        case .scratchpad:
            openStandaloneTool(.scratchpad)
        case .focusTimer:
            openStandaloneTool(.focusTimer)
        case .screenRuler:
            onClosePopover?()
            onToggleScreenRuler?()
        case .windowSwitcher:
            onClosePopover?()
            onToggleWindowSwitcher?()
        case .shortcutCheatsheet:
            onClosePopover?()
            onToggleShortcutCheatsheet?()
        case .screenRecorder:
            if screenRecorderService.isRecording {
                screenRecorderService.stopRecording()
            } else {
                onClosePopover?()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
                    guard let self else { return }
                    self.screenshotService.startUnifiedRegionRecording(permissionManager: self.permissionManager)
                }
            }
        case .toggleKeystrokeHUD:
            onToggleKeystrokeHUD?()
        case .miniCalendar:
            openStandaloneTool(.miniCalendar)
        case .aiAssistant:
            openAIAssistant(openSetup: !isAIReady)
        case .scrollingCapture:
            triggerScrollingScreenshot()
        case .regionWatchTranslate:
            triggerRegionWatchTranslate()
        case .inPlaceTranslate:
            triggerInPlaceTranslation()
        case .windowLeftHalf:
            triggerWindowSnap(.leftHalf)
        case .windowRightHalf:
            triggerWindowSnap(.rightHalf)
        case .windowTopHalf:
            triggerWindowSnap(.topHalf)
        case .windowBottomHalf:
            triggerWindowSnap(.bottomHalf)
        case .windowMaximize:
            triggerWindowSnap(.maximize)
        case .windowCenter:
            triggerWindowSnap(.center)
        }
    }

    func presentTranslation(text: String, sourceLabel: String = OmniL10n.loc("划词")) {
        onClosePopover?()
        if let onPresentTranslationText {
            onPresentTranslationText(text, sourceLabel)
        } else {
            openStandaloneTool(.translator, initialInput: text)
        }
    }

    func togglePopoverTile(_ tile: PopoverTileID) {
        if let idx = popoverTileIDs.firstIndex(of: tile) {
            if popoverTileIDs.count > 1 {
                popoverTileIDs.remove(at: idx)
            }
        } else if popoverTileIDs.count < 8 {
            popoverTileIDs.append(tile)
        } else {
            ToastHUDController.shared.show(message: OmniL10n.loc("托盘快捷宫格最多保留 8 项，请先取消一项再添加"), symbol: "square.grid.2x2", accent: .orange)
        }
    }

    func recordRecentHubTool(_ id: String) {
        recentHubToolIDs.removeAll { $0 == id }
        recentHubToolIDs.insert(id, at: 0)
        if recentHubToolIDs.count > 8 {
            recentHubToolIDs = Array(recentHubToolIDs.prefix(8))
        }
    }

    func togglePinnedHubTool(_ id: String) {
        if let idx = pinnedHubToolIDs.firstIndex(of: id) {
            pinnedHubToolIDs.remove(at: idx)
        } else {
            pinnedHubToolIDs.append(id)
        }
    }

    func triggerPopoverTile(_ tile: PopoverTileID) {
        switch tile {
        case .screenshot: triggerScreenshot(mode: .interactive)
        case .screenshotOCR: triggerScreenshot(mode: .ocrOnly)
        case .screenshotTranslate: triggerScreenshot(mode: .ocrTranslate)
        case .translateSelection: onTriggerTranslateSelection?()
        case .tunnelManager: openStandaloneTool(.tunnelManager)
        case .rightClickMenu: onTriggerRightClickMenu?()
        case .colorPicker: triggerColorPicker()
        case .clipboard: onToggleClipboardPicker?()
        case .devJSON: openStandaloneTool(.devJSON)
        case .devTimestamp: openStandaloneTool(.devTimestamp)
        case .portManager: openStandaloneTool(.portManager)
        case .packetCapture: openStandaloneTool(.packetCapture)
        case .trafficMonitor: openStandaloneTool(.trafficMonitor)
        case .appUninstaller: openStandaloneTool(.appUninstaller)
        case .systemCleaner: openStandaloneTool(.systemCleaner)
        case .dropShelf: onToggleDropShelf?()
        case .focusTimer: openStandaloneTool(.focusTimer)
        case .scratchpad: openStandaloneTool(.scratchpad)
        case .appUpdater: openStandaloneTool(.appUpdater)
        case .screenRuler: onClosePopover?(); onToggleScreenRuler?()
        case .apiClient: openStandaloneTool(.apiClient)
        case .pdfTools: openStandaloneTool(.pdfTools)
        case .batchRename: openStandaloneTool(.batchRename)
        case .lanShare: openStandaloneTool(.lanShare)
        case .localServices: openStandaloneTool(.localServices)
        case .screenRecorder: openStandaloneTool(.screenRecorder)
        case .windowSwitcher: onClosePopover?(); onToggleWindowSwitcher?()
        case .shortcutCheatsheet: onClosePopover?(); onToggleShortcutCheatsheet?()
        case .inputPeripherals: openStandaloneTool(.inputPeripherals)
        case .usbInspector: openStandaloneTool(.usbInspector)
        case .diskLens: openStandaloneTool(.diskLens)
        case .miniCalendar: openStandaloneTool(.miniCalendar)
        case .aiAssistant: openAIAssistant(openSetup: !isAIReady)
        case .scrollingCapture: triggerScrollingScreenshot()
        case .regionWatchTranslate: triggerRegionWatchTranslate()
        }
    }

    @ObservationIgnored private var aiQuickHUDController: AIQuickHUDController?

    func presentAIQuickHUD(action: AIQuickActionKind, prompt: String, cgImage: CGImage? = nil, anchorPoint: NSPoint = NSEvent.mouseLocation) {
        onClosePopover?()
        let ctrl = aiQuickHUDController ?? AIQuickHUDController(appState: self)
        aiQuickHUDController = ctrl
        ctrl.present(action: action, prompt: prompt, cgImage: cgImage, anchorPoint: anchorPoint)
    }

    func confirmAndQuit() {
        let hasLiveTask = screenRecorderService.isRecording
            || packetCaptureService.isRunning
            || tunnelService.activeTunnelCount > 0
            || lanShareService.isRunning
            || regionWatchTranslateService.isActive
        guard hasLiveTask else {
            NSApp.terminate(nil)
            return
        }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = OmniL10n.loc("当前有进行中的录屏、抓包、穿透或快传任务，确定退出 OmniKit？")
        alert.addButton(withTitle: OmniL10n.loc("退出"))
        alert.addButton(withTitle: OmniL10n.loc("取消"))
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            NSApp.terminate(nil)
        }
    }

    func openAIAssistant(
        action: AIQuickActionKind? = nil,
        initialInput: String? = nil,
        autoRun: Bool = false,
        openSetup: Bool = false
    ) {
        let hasSeedInput = initialInput.map { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } ?? false
        if hasSeedInput {
            aiService.cancelCurrentRun()
            aiService.archiveCurrentConversationIfNeeded()
        }
        if let action {
            aiService.selectedAction = action
        }
        if let initialInput {
            aiService.draftInput = initialInput
        }
        if openSetup {
            aiService.requestExpandSetup = true
        }
        openStandaloneTool(.aiAssistant, initialInput: nil)
        if autoRun {
            aiService.startRun(action: aiService.selectedAction, input: aiService.draftInput, lang: appLanguage, resetThread: hasSeedInput)
        }
    }

    func triggerOCRToAI() {
        guard isAIReady else {
            openAIAssistant(openSetup: true)
            return
        }
        triggerScreenshot(mode: .ocrToAI)
    }

    func triggerVisionToAI() {
        guard isAIReady else {
            openAIAssistant(openSetup: true)
            return
        }
        triggerScreenshot(mode: .visionToAI)
    }

    func askAIEnvironmentHandler() -> (@MainActor @Sendable (AIQuickActionKind, String) -> Void)? {
        guard isAIReady else { return nil }
        return { [weak self] action, input in
            self?.openAIAssistant(action: action, initialInput: input, autoRun: true)
        }
    }

    func shortcutLabel(for tile: PopoverTileID) -> String? {
        switch tile {
        case .screenshot: return hotkeyManager.activeDisplayLabel(for: .screenshotInteractive)
        case .screenshotOCR: return hotkeyManager.activeDisplayLabel(for: .screenshotOCR)
        case .screenshotTranslate: return hotkeyManager.activeDisplayLabel(for: .screenshotTranslate)
        case .translateSelection: return hotkeyManager.activeDisplayLabel(for: .translateSelection)
        case .tunnelManager: return hotkeyManager.activeDisplayLabel(for: .tunnelManager)
        case .rightClickMenu: return hotkeyManager.activeDisplayLabel(for: .rightClickMenu)
        case .colorPicker: return hotkeyManager.activeDisplayLabel(for: .colorPicker)
        case .clipboard: return hotkeyManager.activeDisplayLabel(for: .clipboardPicker)
        case .packetCapture: return hotkeyManager.activeDisplayLabel(for: .packetCapture)
        case .trafficMonitor: return hotkeyManager.activeDisplayLabel(for: .trafficMonitor)
        case .dropShelf: return hotkeyManager.activeDisplayLabel(for: .dropShelf)
        case .focusTimer: return hotkeyManager.activeDisplayLabel(for: .focusTimer)
        case .scratchpad: return hotkeyManager.activeDisplayLabel(for: .scratchpad)
        case .screenRuler: return hotkeyManager.activeDisplayLabel(for: .screenRuler)
        case .screenRecorder: return hotkeyManager.activeDisplayLabel(for: .screenRecorder)
        case .windowSwitcher: return hotkeyManager.activeDisplayLabel(for: .windowSwitcher)
        case .shortcutCheatsheet: return hotkeyManager.activeDisplayLabel(for: .shortcutCheatsheet)
        case .aiAssistant: return hotkeyManager.activeDisplayLabel(for: .aiAssistant)
        case .miniCalendar: return hotkeyManager.activeDisplayLabel(for: .miniCalendar)
        case .scrollingCapture: return hotkeyManager.activeDisplayLabel(for: .scrollingCapture)
        case .regionWatchTranslate: return hotkeyManager.activeDisplayLabel(for: .regionWatchTranslate)
        case .portManager: return t("快查", "Quick")
        default: return t("独立窗", "Window")
        }
    }

    func openStandaloneTool(_ tool: StandaloneToolID, initialInput: String? = nil) {
        onClosePopover?()
        onOpenStandaloneTool?(tool, initialInput)
    }

    func openWorkspace(destination: WorkspaceDestination) {
        onClosePopover?()
        switch destination {
        case .dashboard:
            selectedDestination = .dashboard
            onOpenWorkspace?()
        case .settings:
            openStandaloneTool(.settings(selectedSettingsTab))
        case .module(let id):
            if id == .aiAssistant {
                openAIAssistant(openSetup: !isAIReady)
            } else if let tool = StandaloneToolID.from(moduleID: id) {
                openStandaloneTool(tool)
            } else if id == .dropShelf {
                onToggleDropShelf?()
            }
        }
    }

    func openSettings(tab: Int = 0) {
        selectedSettingsTab = tab
        onClosePopover?()
        openStandaloneTool(.settings(tab))
    }

    func triggerScreenshot(mode: ScreenshotCaptureMode = .interactive, delaySeconds: Int = 0) {
        onClosePopover?()
        let delay = Double(max(0, delaySeconds)) + 0.12
        if delaySeconds > 0 {
            ToastHUDController.shared.show(
                message: OmniL10n.locf("将在 %@ 秒后冻结屏幕截图…", "\(delaySeconds)"),
                symbol: "timer",
                accent: .pink
            )
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self else { return }
            self.screenshotService.startCapture(mode: mode, permissionManager: self.permissionManager)
        }
    }

    func triggerRegionWatchTranslate() {
        onClosePopover?()
        if regionWatchTranslateService.isActive {
            regionWatchTranslateService.stop()
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
            guard let self else { return }
            self.screenshotService.startUnifiedRegionWatchTranslate(permissionManager: self.permissionManager)
        }
    }

    func triggerInPlaceTranslation() {
        onClosePopover?()
        let front = NSWorkspace.shared.frontmostApplication
        let targetApp = (front?.bundleIdentifier != Bundle.main.bundleIdentifier)
            ? front
            : windowManager.lastExternalApplication
        translationService.performInPlaceInputTranslation(
            targetApp: targetApp,
            clipboardMonitor: clipboardService
        )
    }

    func triggerScrollingScreenshot() {
        onClosePopover?()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
            guard let self else { return }
            self.screenshotService.startScrollingCapture(permissionManager: self.permissionManager)
        }
    }

    func triggerColorPicker() {
        onClosePopover?()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
            guard let self else { return }
            self.colorPickerService.pickColor(clipboard: self.clipboardService)
        }
    }

    func triggerWindowSnap(_ action: WindowSnapAction) {
        onClosePopover?()
        windowManager.snapFrontmostWindow(action, permissionManager: permissionManager)
    }

    func triggerWindowUndo() {
        onClosePopover?()
        windowManager.undoLastSnap(permissionManager: permissionManager)
    }

    // MARK: - Ports

    func refreshPorts() async {
        guard !isScanningPorts else { return }
        isScanningPorts = true
        defer { isScanningPorts = false }
        listeningPorts = await PortScanner.scanListeningPorts()
    }

    func killPortProcess(_ entry: PortEntry, force: Bool = false) async {
        let ok = PortScanner.killProcess(pid: entry.pid, force: force)
        if ok {
            ToastHUDController.shared.show(
                message: OmniL10n.locf("已终止 %@ (PID %@)", "\(entry.processName)", "\(entry.pid)"),
                symbol: "xmark.circle.fill",
                accent: .red
            )
            try? await Task.sleep(for: .milliseconds(250))
            await refreshPorts()
        } else {
            ToastHUDController.shared.show(
                message: OmniL10n.loc("终止失败，可能需要更高权限"),
                symbol: "exclamationmark.triangle.fill",
                accent: .orange
            )
        }
    }

    // MARK: - Hosts CRUD

    func addHostsProfile(name: String) {
        _ = hostsStore.addProfile(name: name)
        hostsProfiles = hostsStore.profiles
    }

    func updateHostsProfile(_ profile: HostsProfile) {
        hostsStore.updateProfile(profile)
        hostsProfiles = hostsStore.profiles
    }

    func toggleHostsProfile(id: UUID) {
        hostsStore.toggleProfile(id: id)
        hostsProfiles = hostsStore.profiles
    }

    func deleteHostsProfile(id: UUID) {
        hostsStore.deleteProfile(id: id)
        hostsProfiles = hostsStore.profiles
    }

    // MARK: - Snippets CRUD

    func addSnippet(title: String, keyword: String, category: String, content: String) {
        _ = snippetStore.add(title: title, keyword: keyword, category: category, content: content)
        snippets = snippetStore.snippets
    }

    func updateSnippet(_ item: SnippetItem) {
        snippetStore.update(item)
        snippets = snippetStore.snippets
    }

    func deleteSnippet(id: UUID) {
        snippetStore.delete(id: id)
        snippets = snippetStore.snippets
    }

    // MARK: - Right-Click Helper Config CRUD

    func updateRightClickConfig(_ config: RightClickHelperConfig) {
        rightClickConfig = config
        rightClickConfigStore.save(config)
    }

    func addRightClickApp(_ app: RightClickManagedApp) {
        var next = rightClickConfig
        if let existingIdx = next.apps.firstIndex(where: { $0.appPath == app.appPath }) {
            next.apps[existingIdx] = app
        } else {
            next.apps.append(app)
        }
        updateRightClickConfig(next)
    }

    func removeRightClickApp(id: UUID) {
        var next = rightClickConfig
        next.apps.removeAll { $0.id == id }
        updateRightClickConfig(next)
    }

    func moveRightClickApp(id: UUID, direction: Int) {
        var next = rightClickConfig
        guard let idx = next.apps.firstIndex(where: { $0.id == id }) else { return }
        let targetIdx = idx + direction
        guard targetIdx >= 0 && targetIdx < next.apps.count else { return }
        next.apps.swapAt(idx, targetIdx)
        updateRightClickConfig(next)
    }

    @discardableResult
    func rediscoverRightClickApps() -> Int {
        let merged = RightClickHelperEngine.rediscoverMerge(existing: rightClickConfig)
        if merged.addedCount > 0 {
            updateRightClickConfig(merged.config)
        }
        return merged.addedCount
    }

    func addCustomNewFileTemplate(_ template: CustomNewFileTemplate) {
        var next = rightClickConfig
        next.templates.append(template)
        updateRightClickConfig(next)
    }

    func removeCustomNewFileTemplate(id: String) {
        var next = rightClickConfig
        next.templates.removeAll { $0.id == id }
        updateRightClickConfig(next)
    }

    // MARK: - Scratchpad CRUD

    func updateScratchpadNote(_ note: ScratchpadNote) {
        scratchpadStore.update(note, immediate: false)
        scratchpadNotes = scratchpadStore.notes
    }

    func addScratchpadNote(title: String, content: String = "", accentHex: String = "#3B82F6") -> ScratchpadNote {
        let created = scratchpadStore.add(title: title, content: content, accentHex: accentHex)
        scratchpadNotes = scratchpadStore.notes
        return created
    }

    func deleteScratchpadNote(id: UUID) {
        scratchpadStore.delete(id: id)
        scratchpadNotes = scratchpadStore.notes
    }

    // MARK: - Drop Shelf

    func addDropShelfURLs(_ urls: [URL]) {
        for url in urls where !dropShelfURLs.contains(url) {
            dropShelfURLs.append(url)
        }
    }

    func removeDropShelfURL(_ url: URL) {
        dropShelfURLs.removeAll { $0 == url }
    }

    func clearDropShelf() {
        dropShelfURLs.removeAll()
    }

    // MARK: - Window Workspace Presets

    func saveCurrentWindowWorkspace(name: String) {
        let entries = windowManager.captureCurrentWorkspaceEntries()
        guard !entries.isEmpty else {
            ToastHUDController.shared.show(message: OmniL10n.loc("未检测到可保存的外部应用窗口（需辅助功能权限）"), symbol: "macwindow", accent: .orange)
            return
        }
        _ = windowWorkspaceStore.savePreset(name: name, entries: entries)
        windowWorkspaces = windowWorkspaceStore.presets
        ToastHUDController.shared.show(message: OmniL10n.locf("已保存工作区「%@」（共 %@ 个窗口）", "\(name)", "\(entries.count)"), symbol: "checkmark.circle.fill", accent: .green)
    }

    func applyWindowWorkspace(_ preset: WindowWorkspacePreset) {
        onClosePopover?()
        let result = windowManager.applyWorkspace(preset, permissionManager: permissionManager)
        let msg: String
        if result.skippedApps.isEmpty {
            msg = OmniL10n.locf("已恢复工作区「%@」（对齐 %@ 个窗口）", "\(preset.name)", "\(result.restored)")
        } else {
            msg = OmniL10n.locf("已恢复工作区「%@」（对齐 %@ 个窗口 · %@ 个未运行已跳过）", "\(preset.name)", "\(result.restored)", "\(result.skippedApps.count)")
        }
        ToastHUDController.shared.show(message: msg, symbol: "macwindow.on.rectangle", accent: result.restored > 0 ? .indigo : .orange)
    }

    func deleteWindowWorkspace(id: UUID) {
        windowWorkspaceStore.delete(id: id)
        windowWorkspaces = windowWorkspaceStore.presets
    }

    // MARK: - Focus Mode, Workflows, Git Profiles & Diagnostics

    func toggleFocusMode() {
        focusModeService.toggle(appState: self)
    }

    func runWorkflowPipeline(_ pipeline: WorkflowPipeline) {
        pipelineRunner.run(pipeline, appState: self)
    }

    @discardableResult
    func saveWorkflowPipeline(_ pipeline: WorkflowPipeline) -> Bool {
        let ok = pipelineStore.addOrUpdate(pipeline)
        workflowPipelines = pipelineStore.pipelines
        return ok
    }

    func removeWorkflowPipeline(id: UUID) {
        pipelineStore.remove(id: id)
        workflowPipelines = pipelineStore.pipelines
    }

    func resetDefaultWorkflowPipelines() {
        pipelineStore.resetDefaults()
        workflowPipelines = pipelineStore.pipelines
    }

    @discardableResult
    func saveGitIdentityProfile(name: String, userName: String, userEmail: String, signingKey: String? = nil) -> Bool {
        let created = gitIdentityStore.addOrUpdate(name: name, userName: userName, userEmail: userEmail, signingKey: signingKey)
        gitProfiles = gitIdentityStore.profiles
        return created != nil
    }

    func removeGitIdentityProfile(id: UUID) {
        gitIdentityStore.remove(id: id)
        gitProfiles = gitIdentityStore.profiles
    }

    func generateDiagnosticReport(extraNotes: String = "") -> String {
        let arch: String = {
            #if arch(arm64)
            return "arm64"
            #elseif arch(x86_64)
            return "x86_64"
            #else
            return "unknown"
            #endif
        }()
        let aiCategory: String = {
            guard isEnabled(.aiAssistant) else { return "Disabled" }
            if aiService.config.provider == .ollama || aiService.config.provider == .lmStudio || aiService.config.isLocalEndpoint {
                return "Local / LAN Endpoint"
            }
            return "Remote / Cloud HTTPS Endpoint"
        }()
        let permList = SystemPermission.allCases.map { perm in
            (title: perm.title, granted: permissionManager.isGranted(perm))
        }
        let ctx = DiagnosticReportContext(
            appVersion: OmniKitMetadata.version,
            buildNumber: OmniKitMetadata.buildNumber,
            osVersion: ProcessInfo.processInfo.operatingSystemVersionString,
            architecture: arch,
            enabledModuleCount: enabledModules.count,
            totalModuleCount: ModuleID.allCases.count,
            permissionSummary: permList,
            aiEndpointCategory: aiCategory,
            installedExtensionCount: installedExtensions.count,
            workflowPipelineCount: workflowPipelines.count
        )
        return DiagnosticBundleEngine.generateSanitizedReport(ctx, extraNotes: extraNotes)
    }

    // MARK: - Role Presets & Sleep-Aware Power Management

    func applyRolePreset(_ kind: RolePresetKind) {
        let spec = RolePresetEngine.spec(for: kind)
        isApplyingPreset = true
        activeRolePreset = kind
        enabledModules = spec.enabledModules
        isApplyingPreset = false
        popoverTileIDs = spec.popoverTiles
        showCPUInMenuBar = spec.showCPU
        showGPUInMenuBar = spec.showGPU
        showMemoryInMenuBar = spec.showMemory
        showNetInMenuBar = spec.showNet
        showBatteryInMenuBar = spec.showBattery
        ToastHUDController.shared.show(
            message: OmniL10n.locf("已应用「%@」预设（已启用 %@ 个模块）", "\(OmniL10n.presetTitle(kind, lang: appLanguage))", "\(spec.enabledModules.count)"),
            symbol: kind.sfSymbol,
            accent: Color(hex: kind.accentHex)
        )
    }

    func installSleepWakeObservers() {
        shutdownPowerObservers()
        let nc = NSWorkspace.shared.notificationCenter
        let sleepNames: [NSNotification.Name] = [NSWorkspace.screensDidSleepNotification, NSWorkspace.willSleepNotification]
        let wakeNames: [NSNotification.Name] = [NSWorkspace.screensDidWakeNotification, NSWorkspace.didWakeNotification]

        for name in sleepNames {
            let obs = nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.pauseBackgroundTelemetryForSleep()
                }
            }
            sleepObservers.append(obs)
        }
        for name in wakeNames {
            let obs = nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.resumeBackgroundTelemetryAfterWake()
                }
            }
            sleepObservers.append(obs)
        }
    }

    func shutdownPowerObservers() {
        let nc = NSWorkspace.shared.notificationCenter
        for obs in sleepObservers {
            nc.removeObserver(obs)
        }
        sleepObservers.removeAll()
    }

    private func pauseBackgroundTelemetryForSleep() {
        guard !isPowerPaused else { return }
        isPowerPaused = true
        stopMonitorTimer()
        trafficService.stopPolling()
        privacyGuardService.pauseForSleep()
        clipboardService.stopMonitoring()
        meetingReminderService.pauseForSleep()
        windowManager.setDragSnapEnabled(false, permissionManager: permissionManager)
        regionWatchTranslateService.stop()
        onPowerSleepChanged?(true)
    }

    private func resumeBackgroundTelemetryAfterWake() {
        guard isPowerPaused else { return }
        isPowerPaused = false
        syncServicesWithModules()
        privacyGuardService.resumeFromSleep()
        meetingReminderService.resumeFromSleep()
        onPowerSleepChanged?(false)
    }

}
