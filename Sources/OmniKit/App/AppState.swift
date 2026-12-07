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
    private(set) var hostsProfiles: [HostsProfile] = []
    private(set) var snippets: [SnippetItem] = []
    private(set) var rightClickConfig: RightClickHelperConfig = RightClickHelperConfig()
    private(set) var scratchpadNotes: [ScratchpadNote] = []
    private(set) var customScripts: [CustomScriptCommand] = []
    private(set) var installedExtensions: [InstalledOmniExtension] = []
    private(set) var runningExtensionIDs: Set<String> = []
    private(set) var windowWorkspaces: [WindowWorkspacePreset] = []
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
    var menuBarAutoRehideSeconds: Int {
        didSet {
            UserDefaults.standard.set(menuBarAutoRehideSeconds, forKey: Keys.menuBarAutoRehideSeconds)
            onMenuBarCollapseChanged?()
        }
    }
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
    private(set) var latestUpdateInfo: ReleaseUpdateInfo?
    private(set) var isCheckingUpdates: Bool = false
    private(set) var updateCheckError: String?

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

    private enum Keys {
        static let enabledModules = "omnikit.enabledModules"
        static let showCPU = "omnikit.menuBar.showCPU"
        static let showGPU = "omnikit.menuBar.showGPU"
        static let showMem = "omnikit.menuBar.showMem"
        static let showNet = "omnikit.menuBar.showNet"
        static let showDiskIO = "omnikit.menuBar.showDiskIO"
        static let showBattery = "omnikit.menuBar.showBattery"
        static let showDock = "omnikit.showDockIcon"
        static let appearanceMode = "omnikit.appearanceMode"
        static let defaultPanelsPinned = "omnikit.defaultPanelsPinned"
        static let enableDropShelfShake = "omnikit.enableDropShelfShake"
        static let autoCloseQuickPanelsOnBlur = "omnikit.autoCloseQuickPanelsOnBlur"
        static let popoverTiles = "omnikit.popover.tiles"
        static let pinnedHubTools = "omnikit.hub.pinned"
        static let recentHubTools = "omnikit.hub.recent"
        static let enableMenuBarCollapse = "omnikit.menuBar.collapse"
        static let menuBarAutoRehideSeconds = "omnikit.menuBar.rehideSeconds"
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
        if !translationService.customAPI.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && aiService.config.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            aiService.syncFromTranslatorConfig(translationService.customAPI)
        }
        self.hostsProfiles = hostsStore.profiles
        self.snippets = snippetStore.snippets
        self.rightClickConfig = rightClickConfigStore.loadOrDiscover()
        self.scratchpadNotes = scratchpadStore.notes
        self.windowWorkspaces = windowWorkspaceStore.presets
        self.focusTimerService.keepAwakeService = self.keepAwake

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
        self.showDockIcon = defaults.object(forKey: Keys.showDock) as? Bool ?? false
        self.defaultPanelsPinned = defaults.object(forKey: Keys.defaultPanelsPinned) as? Bool ?? false
        self.enableDropShelfShake = defaults.object(forKey: Keys.enableDropShelfShake) as? Bool ?? true
        self.autoCloseQuickPanelsOnBlur = defaults.object(forKey: Keys.autoCloseQuickPanelsOnBlur) as? Bool ?? false
        self.dragSnapEnabled = defaults.object(forKey: Keys.dragSnapEnabled) as? Bool ?? false
        self.enableMenuBarCollapse = defaults.object(forKey: Keys.enableMenuBarCollapse) as? Bool ?? false
        self.menuBarAutoRehideSeconds = defaults.object(forKey: Keys.menuBarAutoRehideSeconds) as? Int ?? 8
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
            translationService.unifiedAIConfigProvider = { [weak self] in
                guard let self, self.isAIReady else { return nil }
                return self.aiService.config
            }
            inputPeripheralsService.clipboardMonitor = clipboardService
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
            openStandaloneTool(.screenRecorder)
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
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
            guard let self else { return }
            self.regionWatchTranslateService.start(permissionManager: self.permissionManager, translationService: self.translationService)
        }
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

    // MARK: - Command Palette Indexing (Flat 1-Click Standalone Panels)

    func buildCommandActions() -> [CommandAction] {
        var actions: [CommandAction] = []

        if isEnabled(.screenshot) {
            actions.append(CommandAction(
                id: "cmd.screenshot",
                title: OmniL10n.loc("区域截图与标注"),
                subtitle: OmniL10n.loc("冻结屏幕选区、标注（矩形/椭圆/荧光笔/序号）、可拖拽贴图"),
                category: OmniL10n.loc("快捷动作"),
                sfSymbol: "camera.viewfinder",
                shortcutLabel: hotkeyManager.activeDisplayLabel(for: .screenshotInteractive),
                keywords: ["screenshot", "ishot", "snipaste", "jietu", "capture"],
                payload: "action:screenshot"
            ))
            actions.append(CommandAction(
                id: "cmd.scrollingCapture",
                title: OmniL10n.loc("滚动长截图"),
                subtitle: OmniL10n.loc("框选长网页/对话区自动或手动滚动拼接，生成可预览长图"),
                category: OmniL10n.loc("快捷动作"),
                sfSymbol: "rectangle.expand.vertical",
                shortcutLabel: hotkeyManager.activeDisplayLabel(for: .scrollingCapture),
                keywords: ["long", "scroll", "stitch", "capture", "changjietu", "gundongjietu"],
                payload: "action:scrollingCapture"
            ))
            actions.append(CommandAction(
                id: "cmd.screenshotDelay3",
                title: OmniL10n.loc("延时 3 秒截图"),
                subtitle: OmniL10n.loc("倒计时 3 秒后冻结桌面（适合截取悬浮菜单/Tooltip）"),
                category: OmniL10n.loc("快捷动作"),
                sfSymbol: "timer",
                keywords: ["delay", "countdown", "yanshi", "screenshot"],
                payload: "action:screenshotDelay3"
            ))
            actions.append(CommandAction(
                id: "cmd.ocr",
                title: OmniL10n.loc("截屏文字识别 (OCR)"),
                subtitle: OmniL10n.loc("框选区域立即识别中英文并复制到剪贴板"),
                category: OmniL10n.loc("快捷动作"),
                sfSymbol: "text.viewfinder",
                shortcutLabel: hotkeyManager.activeDisplayLabel(for: .screenshotOCR),
                keywords: ["ocr", "text", "recognize", "wenzi"],
                payload: "action:ocr"
            ))
        }

        if isEnabled(.colorPicker) {
            actions.append(CommandAction(
                id: "cmd.colorpicker",
                title: OmniL10n.loc("屏幕取色器"),
                subtitle: OmniL10n.locf("拾取屏幕任意像素颜色并复制 %@", "\(colorPickerService.preferredFormat.rawValue)"),
                category: OmniL10n.loc("快捷动作"),
                sfSymbol: "eyedropper.halffull",
                shortcutLabel: hotkeyManager.activeDisplayLabel(for: .colorPicker),
                keywords: ["color", "eyedropper", "hex", "rgb", "quse"],
                payload: "action:colorPicker"
            ))
        }

        actions.append(CommandAction(
            id: "cmd.screenRuler",
            title: OmniL10n.loc("屏幕像素标尺"),
            subtitle: OmniL10n.loc("全屏十字准线与拖拽测量 W×H 像素尺寸（无需录屏权限）"),
            category: OmniL10n.loc("快捷动作"),
            sfSymbol: "ruler",
            shortcutLabel: hotkeyManager.activeDisplayLabel(for: .screenRuler),
            keywords: ["ruler", "measure", "px", "pixel", "biaochi", "celiang", "xscope"],
            payload: "action:screenRuler"
        ))

        if isEnabled(.clipboard) {
            actions.append(CommandAction(
                id: "cmd.clipboardPicker",
                title: OmniL10n.loc("剪贴板快速拾取"),
                subtitle: OmniL10n.loc("搜索最近复制的文本、链接、颜色和图片 (⌘1~9 秒贴)"),
                category: OmniL10n.loc("快捷动作"),
                sfSymbol: "clipboard",
                shortcutLabel: hotkeyManager.activeDisplayLabel(for: .clipboardPicker),
                keywords: ["clipboard", "paste", "maccy", "jiantieban"],
                payload: "action:clipboardPicker"
            ))
        }

        if isEnabled(.packetCapture) {
            actions.append(CommandAction(
                id: "cmd.togglePacketCapture",
                title: packetCaptureService.isRunning ? OmniL10n.loc("停止代理抓包") : OmniL10n.locf("启动 HTTP/HTTPS 代理抓包 (:%@)", "\(packetCaptureService.port)"),
                subtitle: OmniL10n.loc("一键启停本地抓包代理并捕获请求"),
                category: OmniL10n.loc("快捷动作"),
                sfSymbol: "dot.radiowaves.left.and.right",
                shortcutLabel: hotkeyManager.activeDisplayLabel(for: .packetCapture),
                keywords: ["proxy", "charles", "proxyman", "http", "capture", "zhuabao"],
                payload: "action:togglePacketCapture"
            ))
            actions.append(CommandAction(
                id: "cmd.copyProxyEnv",
                title: OmniL10n.loc("复制终端抓包代理环境变量"),
                subtitle: packetCaptureService.terminalExportCommand,
                category: OmniL10n.loc("快捷动作"),
                sfSymbol: "terminal",
                keywords: ["export", "http_proxy", "https_proxy", "curl", "proxy"],
                payload: "action:copyProxyEnv"
            ))
        }

        if isEnabled(.dropShelf) {
            actions.append(CommandAction(
                id: "cmd.dropShelf",
                title: OmniL10n.loc("文件拖拽中转站"),
                subtitle: OmniL10n.loc("悬浮窗口暂存文件并跨应用拖出"),
                category: OmniL10n.loc("快捷动作"),
                sfSymbol: "tray.and.arrow.down.fill",
                shortcutLabel: hotkeyManager.activeDisplayLabel(for: .dropShelf),
                keywords: ["drop", "shelf", "yoink", "dropover", "file"],
                payload: "action:dropShelf"
            ))
        }

        if isEnabled(.keepAwake) {
            actions.append(CommandAction(
                id: "cmd.keepAwakeToggle",
                title: keepAwake.isActive ? OmniL10n.loc("关闭防休眠") : OmniL10n.loc("开启防休眠（1 小时）"),
                subtitle: OmniL10n.loc("阻止显示器与系统自动休眠 (Amphetamine)"),
                category: OmniL10n.loc("快捷动作"),
                sfSymbol: "cup.and.saucer.fill",
                keywords: ["awake", "caffeinate", "amphetamine", "sleep", "xiulian"],
                payload: "action:toggleKeepAwake"
            ))
        }

        if isEnabled(.translator) {
            actions.append(CommandAction(
                id: "cmd.translateSelection",
                title: OmniL10n.loc("划词即时翻译"),
                subtitle: OmniL10n.loc("读取当前选中文本或剪贴板并弹出迷你翻译卡片"),
                category: OmniL10n.loc("快捷动作"),
                sfSymbol: "character.book.closed.fill",
                shortcutLabel: hotkeyManager.activeDisplayLabel(for: .translateSelection),
                keywords: ["translate", "fanyi", "dict", "bob", "english", "chinese", "ocr"],
                payload: "action:translateSelection"
            ))
            actions.append(CommandAction(
                id: "cmd.screenshotTranslate",
                title: OmniL10n.loc("一步截图直译"),
                subtitle: OmniL10n.loc("框选屏幕上无法复制的图片/字幕/外文区域，直接 OCR 并弹出译文"),
                category: OmniL10n.loc("快捷动作"),
                sfSymbol: "text.viewfinder",
                shortcutLabel: hotkeyManager.activeDisplayLabel(for: .screenshotTranslate),
                keywords: ["ocr", "translate", "screenshot", "jietufanyi", "bob"],
                payload: "action:screenshotTranslate"
            ))
            actions.append(CommandAction(
                id: "cmd.regionWatchTranslate",
                title: regionWatchTranslateService.isActive ? OmniL10n.loc("停止区域持续翻译") : OmniL10n.loc("区域持续翻译（字幕实时追翻）"),
                subtitle: OmniL10n.loc("框选视频字幕等固定区域，文字变化自动实时翻译"),
                category: OmniL10n.loc("快捷动作"),
                sfSymbol: "captions.bubble",
                shortcutLabel: hotkeyManager.activeDisplayLabel(for: .regionWatchTranslate),
                keywords: ["region", "watch", "subtitle", "translate", "quyufanyi", "zimufanyi"],
                payload: "action:regionWatchTranslate"
            ))
        }

        if isEnabled(.rightClickHelper) {
            actions.append(CommandAction(
                id: "cmd.rightClickMenu",
                title: OmniL10n.loc("弹出访达超级右键菜单"),
                subtitle: OmniL10n.loc("在当前 Finder 目录快速新建文件、打开终端 / VS Code / 拷贝路径"),
                category: OmniL10n.loc("快捷动作"),
                sfSymbol: "cursorarrow.click.2",
                shortcutLabel: hotkeyManager.activeDisplayLabel(for: .rightClickMenu),
                keywords: ["finder", "rightclick", "newfile", "terminal", "vscode", "youjian"],
                payload: "action:rightClickMenu"
            ))
        }

        if isEnabled(.tunnelManager) {
            actions.append(CommandAction(
                id: "cmd.tunnelManager",
                title: OmniL10n.loc("内网穿透与 SSH 隧道"),
                subtitle: OmniL10n.loc("管理 SSH 反向/正向/SOCKS 端口转发及 Cloudflare Tunnel 临时公网域名"),
                category: OmniL10n.loc("快捷动作"),
                sfSymbol: "point.3.filled.connected.trianglepath.dotted",
                shortcutLabel: hotkeyManager.activeDisplayLabel(for: .tunnelManager),
                keywords: ["tunnel", "ssh", "frp", "cloudflare", "nat", "chuantou", "forward"],
                payload: "action:tunnelManager"
            ))
        }

        // Flat Standalone DevTools (20 tools)
        if isEnabled(.devTools) {
            let devEntries: [(id: String, title: String, sub: String, icon: String, kw: [String])] = [
                ("json", OmniL10n.loc("JSON 格式化与校验"), OmniL10n.loc("格式化、压缩、转义与语法检查"), "curlybraces", ["json", "format", "pretty", "minify"]),
                ("timestamp", OmniL10n.loc("时间戳转换"), OmniL10n.loc("Unix 秒/毫秒时间戳与相对时间互转"), "clock.arrow.2.circlepath", ["timestamp", "unix", "time", "date", "shijianchuo"]),
                ("encoder", OmniL10n.loc("编码转换 (Base64 / URL / HTML / Unicode)"), OmniL10n.loc("Base64、URL、HTML 实体与 Unicode 转义"), "arrow.left.arrow.right.square", ["base64", "url", "html", "unicode", "encode", "decode"]),
                ("jwt", OmniL10n.loc("JWT 解码器"), OmniL10n.loc("解析 Token Header、Payload 与过期时间"), "key.viewfinder", ["jwt", "token", "auth"]),
                ("generator", OmniL10n.loc("UUID / NanoID / 强密码生成"), OmniL10n.loc("批量生成 UUID v4、NanoID 与密码强度评估"), "die.face.5", ["uuid", "nanoid", "password", "gen", "random"]),
                ("hash", OmniL10n.loc("Hash 摘要 & HMAC / 文件校验"), OmniL10n.loc("MD5 / SHA-1 / SHA-256 / SHA-512 / HMAC 与文件校验"), "number.square", ["hash", "md5", "sha256", "hmac", "checksum"]),
                ("regex", OmniL10n.loc("正则表达式测试与替换"), OmniL10n.loc("常用预设、实时匹配捕获组与文本替换"), "asterisk.circle", ["regex", "regexp", "replace", "zhengze"]),
                ("diff", OmniL10n.loc("文本 Diff 对比"), OmniL10n.loc("行级文本差异对比（支持忽略空白）"), "square.split.2x1", ["diff", "compare", "duibi"]),
                ("cron", OmniL10n.loc("Cron 表达式解析"), OmniL10n.loc("解析规则与未来 5 次执行时间"), "clock.badge.checkmark", ["cron", "schedule", "crontab"]),
                ("numberBase", OmniL10n.loc("进制转换器 (2/8/10/16)"), OmniL10n.loc("二进制、八进制、十进制、十六进制与 ASCII 互转"), "number", ["hex", "binary", "octal", "decimal", "jinzhi"]),
                ("formatConvert", OmniL10n.loc("格式转换 (JSON ↔ YAML ↔ Properties)"), OmniL10n.loc("配置文件格式双向无损转换"), "doc.text.magnifyingglass", ["yaml", "json", "properties", "config", "convert"]),
                ("qrCode", OmniL10n.loc("二维码生成与识别"), OmniL10n.loc("文本/URL 转高清二维码，支持拖图离线解码"), "qrcode", ["qr", "qrcode", "erweima"]),
                ("colorLab", OmniL10n.loc("调色板与色阶生成"), OmniL10n.loc("HEX/RGB/HSL/SwiftUI 互转、9 阶明暗色阶与 WCAG 对比度"), "swatchpalette", ["color", "tailwind", "wcag", "palette", "contrast"]),
                ("textInspector", OmniL10n.loc("文本统计与命名转换"), OmniL10n.loc("字数/字节统计、camelCase/snake_case 互转、去重排序"), "textformat.abc", ["text", "word", "count", "camel", "snake", "sort"]),
                ("subnet", OmniL10n.loc("CIDR 子网计算器"), OmniL10n.loc("IPv4 网段、掩码、可用主机范围与二进制解析"), "network.badge.shield.half.filled", ["cidr", "subnet", "ip", "mask", "ziwang"]),
                ("chmod", OmniL10n.loc("Unix 权限计算器 (chmod)"), OmniL10n.loc("rwx 八进制与符号权限可视化双向换算"), "lock.doc", ["chmod", "permission", "unix", "rwx", "quanxian"]),
                ("sql", OmniL10n.loc("SQL 格式化与压缩"), OmniL10n.loc("SQL 语句智能排版缩进与单行压缩"), "cylinder.split.1x2", ["sql", "format", "minify", "query"]),
                ("mockData", OmniL10n.loc("测试假数据生成器"), OmniL10n.loc("生成含 GB 身份证与 Luhn 银行卡的批量测试数据"), "person.text.rectangle", ["mock", "faker", "test", "idcard", "phone", "bank", "qa", "jiashuju"]),
                ("jsonPath", OmniL10n.loc("JSONPath 查询提取"), OmniL10n.loc("用 $.items[*] / $..key / 过滤表达式快速抽取字段"), "curlybraces.square", ["jsonpath", "query", "filter", "extract", "json"]),
                ("certInspector", OmniL10n.loc("SSL / PEM 证书解析"), OmniL10n.loc("探测网站 HTTPS 证书有效期、SAN 域名与指纹"), "lock.shield", ["ssl", "tls", "cert", "x509", "pem", "https", "zhengshu"])
            ]
            for entry in devEntries {
                actions.append(CommandAction(
                    id: "tool.\(entry.id)",
                    title: entry.title,
                    subtitle: entry.sub,
                    category: OmniL10n.loc("独立工具"),
                    sfSymbol: entry.icon,
                    keywords: entry.kw,
                    payload: "tool:\(entry.id)"
                ))
            }
        }

        // Other Modules as Standalone Panels (deduplicating modules already covered cleanly by quick actions above)
        let deduplicatedQuickModules: Set<ModuleID> = [.dropShelf, .tunnelManager, .aiAssistant, .rightClickHelper]
        for desc in OmniModuleDescriptor.all where isEnabled(desc.id) && desc.id != .devTools && !deduplicatedQuickModules.contains(desc.id) {
            let locName = OmniL10n.moduleName(desc, lang: appLanguage)
            let locSub = OmniL10n.moduleSubtitle(desc, lang: appLanguage)
            let enName = OmniL10n.moduleName(desc, lang: .en)
            let catTitle = OmniL10n.categoryTitle(desc.category, lang: appLanguage)
            actions.append(CommandAction(
                id: "module.\(desc.id.rawValue)",
                title: locName,
                subtitle: locSub,
                category: OmniL10n.loc("工具面板", lang: appLanguage),
                sfSymbol: desc.sfSymbol,
                shortcutLabel: shortcutLabel(for: desc),
                keywords: [locName, enName, desc.name, desc.id.rawValue, catTitle],
                payload: "module:\(desc.id.rawValue)"
            ))
        }

        if isEnabled(.windowManager) {
            actions.append(CommandAction(
                id: "cmd.windowUndo",
                title: OmniL10n.loc("撤销上次窗口分屏"),
                subtitle: OmniL10n.loc("恢复窗口在最近一次分屏/吸附前的位置与尺寸"),
                category: OmniL10n.loc("窗口管理"),
                sfSymbol: "arrow.uturn.backward",
                keywords: ["window", "undo", "restore", "chexiao", "chuangkou"],
                payload: "action:windowUndo"
            ))
            for snap in WindowSnapAction.allCases {
                actions.append(CommandAction(
                    id: "snap.\(snap.rawValue)",
                    title: OmniL10n.locf("窗口：%@", "\(snap.title)"),
                    subtitle: OmniL10n.loc("调整当前活动窗口位置与尺寸"),
                    category: OmniL10n.loc("窗口管理"),
                    sfSymbol: snap.sfSymbol,
                    shortcutLabel: shortcutLabel(for: snap),
                    keywords: ["window", "snap", "rectangle", snap.rawValue, snap.title],
                    payload: "snap:\(snap.rawValue)"
                ))
            }
        }

        if isEnabled(.snippets) {
            for snippet in snippets.prefix(15) {
                actions.append(CommandAction(
                    id: "snippet.\(snippet.id.uuidString)",
                    title: OmniL10n.locf("复制片段：%@", "\(snippet.title)"),
                    subtitle: snippet.content.replacingOccurrences(of: "\n", with: " "),
                    category: OmniL10n.loc("代码片段"),
                    sfSymbol: "text.badge.star",
                    shortcutLabel: snippet.keyword,
                    keywords: [snippet.keyword, snippet.category, snippet.title],
                    payload: "snippet:\(snippet.id.uuidString)"
                ))
            }
        }

        if isEnabled(.clipboard) {
            for item in clipboardService.items.prefix(10) where item.kind != .image {
                actions.append(CommandAction(
                    id: "clip.\(item.id.uuidString)",
                    title: OmniL10n.locf("剪贴板：%@", "\(item.previewTitle)"),
                    subtitle: item.sourceApp ?? item.kind.title,
                    category: OmniL10n.loc("最近剪贴"),
                    sfSymbol: item.kind.sfSymbol,
                    keywords: [item.previewTitle, item.kind.title],
                    payload: "clip:\(item.id.uuidString)"
                ))
            }
        }

        if isEnabled(.aiAssistant) {
            let aiReadyNow = isAIReady
            actions.append(CommandAction(
                id: "cmd.aiAssistant",
                title: aiReadyNow ? OmniL10n.loc("打开 AI 智能助手", lang: appLanguage) : OmniL10n.loc("配置 AI 智能助手", lang: appLanguage),
                subtitle: OmniL10n.loc("接入 Ollama 本地模型或自带 API Key 问答、排错与总结", lang: appLanguage),
                category: OmniL10n.loc("AI 助手", lang: appLanguage),
                sfSymbol: "sparkles",
                shortcutLabel: hotkeyManager.activeDisplayLabel(for: .aiAssistant),
                keywords: ["ai", "ollama", "gpt", "deepseek", "llm", "chat", "ask", "assistant"],
                payload: "module:aiAssistant"
            ))

            if aiReadyNow {
                actions.append(CommandAction(
                    id: "cmd.aiOCR",
                    title: OmniL10n.loc("截图 OCR 并发送给 AI 总结", lang: appLanguage),
                    subtitle: OmniL10n.loc("框选屏幕文本，离线 OCR 后自动由 AI 梳理重点", lang: appLanguage),
                    category: OmniL10n.loc("AI 助手", lang: appLanguage),
                    sfSymbol: "text.viewfinder",
                    keywords: ["ai", "ocr", "screenshot", "digest", "summarize"],
                    payload: "action:ocrToAI"
                ))

                actions.append(CommandAction(
                    id: "cmd.aiVision",
                    title: OmniL10n.loc("截图直接发图给多模态 AI 识图", lang: appLanguage),
                    subtitle: OmniL10n.loc("将屏幕选区截图直接传给支持视觉的模型分析架构图/报错", lang: appLanguage),
                    category: OmniL10n.loc("AI 助手", lang: appLanguage),
                    sfSymbol: "sparkle.magnifyingglass",
                    keywords: ["ai", "vision", "image", "screenshot", "multimodal"],
                    payload: "action:visionToAI"
                ))

                for tpl in aiService.customTemplates {
                    actions.append(CommandAction(
                        id: "cmd.aitpl.\(tpl.id)",
                        title: "AI: \(tpl.name)",
                        subtitle: tpl.prompt.replacingOccurrences(of: "\n", with: " "),
                        category: OmniL10n.loc("AI 模板", lang: appLanguage),
                        sfSymbol: tpl.sfSymbol,
                        keywords: ["ai", "template", "prompt", tpl.name],
                        payload: "aitpl:\(tpl.id)"
                    ))
                }
            }
        }

        actions.append(CommandAction(
            id: "cmd.sys.dark",
            title: OmniL10n.loc("切换系统深色 / 浅色模式"),
            subtitle: OmniL10n.loc("立即切换 macOS 全局外观深浅色主题"),
            category: OmniL10n.loc("系统快捷操作"),
            sfSymbol: "circle.lefthalf.filled",
            keywords: ["dark", "light", "appearance", "theme", "shense", "qianse"],
            payload: "sys:toggleDark"
        ))

        actions.append(CommandAction(
            id: "cmd.sys.mute",
            title: OmniL10n.loc("切换系统静音"),
            subtitle: OmniL10n.loc("开启或取消 macOS 输出音量静音"),
            category: OmniL10n.loc("系统快捷操作"),
            sfSymbol: "speaker.slash.fill",
            keywords: ["mute", "sound", "volume", "audio", "jingyin"],
            payload: "sys:toggleMute"
        ))

        actions.append(CommandAction(
            id: "cmd.sys.lock",
            title: OmniL10n.loc("锁屏 / 关闭显示器"),
            subtitle: OmniL10n.loc("立即锁定屏幕或休眠显示器 (pmset displaysleepnow)"),
            category: OmniL10n.loc("系统快捷操作"),
            sfSymbol: "lock.display",
            keywords: ["lock", "screen", "suoping", "displaysleep"],
            payload: "sys:lockScreen"
        ))

        actions.append(CommandAction(
            id: "cmd.sys.sleep",
            title: OmniL10n.loc("立即休眠 Mac"),
            subtitle: OmniL10n.loc("弹窗确认后令整机进入睡眠状态"),
            category: OmniL10n.loc("系统快捷操作"),
            sfSymbol: "moon.zzz.fill",
            keywords: ["sleep", "xiumian", "pmset"],
            payload: "sys:sleepMac"
        ))

        actions.append(CommandAction(
            id: "cmd.sys.finder",
            title: OmniL10n.loc("重启访达 (Finder)"),
            subtitle: OmniL10n.loc("当访达卡顿或右键扩展刷新后快速重启 Finder"),
            category: OmniL10n.loc("系统快捷操作"),
            sfSymbol: "macwindow.badge.plus",
            keywords: ["finder", "relaunch", "restart", "fangda"],
            payload: "sys:relaunchFinder"
        ))

        actions.append(CommandAction(
            id: "cmd.sys.trash",
            title: OmniL10n.loc("清空废纸篓"),
            subtitle: OmniL10n.loc("弹窗二次确认后安全清空系统废纸篓"),
            category: OmniL10n.loc("系统快捷操作"),
            sfSymbol: "trash.fill",
            keywords: ["trash", "empty", "bin", "feizhilou"],
            payload: "sys:emptyTrash"
        ))

        for ext in installedExtensions where ext.isEnabled {
            let argSuffix = ext.manifest.argument.map { " [\($0.placeholder.isEmpty ? $0.name : $0.placeholder)]" } ?? ""
            actions.append(CommandAction(
                id: "ext.\(ext.id)",
                title: "\(t("扩展", "Ext")): \(ext.manifest.name)\(argSuffix)",
                subtitle: ext.manifest.description,
                category: t("社区扩展", "Extensions"),
                sfSymbol: ext.manifest.sfSymbol ?? "puzzlepiece.extension.fill",
                shortcutLabel: ext.manifest.trigger,
                keywords: ext.manifest.keywords + [ext.manifest.name, ext.manifest.trigger ?? ""],
                payload: "ext:\(ext.id)::"
            ))
        }

        for script in customScripts {
            actions.append(CommandAction(
                id: script.id,
                title: OmniL10n.locf("脚本：%@", "\(script.title)"),
                subtitle: script.subtitle,
                category: OmniL10n.loc("自定义脚本"),
                sfSymbol: "terminal.fill",
                keywords: script.keywords,
                payload: "script:\(script.filePath)"
            ))
        }

        actions.append(CommandAction(
            id: "cmd.windowSwitcher",
            title: OmniL10n.loc("窗口级切换器 (AltTab)"),
            subtitle: OmniL10n.loc("跨多开应用精准检索并切换到任意独立窗口"),
            category: OmniL10n.loc("快捷动作"),
            sfSymbol: "rectangle.stack",
            shortcutLabel: hotkeyManager.activeDisplayLabel(for: .windowSwitcher),
            keywords: ["alttab", "window", "switch", "chuangkou"],
            payload: "action:windowSwitcher"
        ))

        actions.append(CommandAction(
            id: "cmd.shortcutCheatsheet",
            title: OmniL10n.loc("当前 App 快捷键速查 (KeyClu)"),
            subtitle: OmniL10n.loc("扫描当前活动软件的全部菜单快捷键并支持检索"),
            category: OmniL10n.loc("快捷动作"),
            sfSymbol: "command",
            shortcutLabel: hotkeyManager.activeDisplayLabel(for: .shortcutCheatsheet),
            keywords: ["keyclu", "cheatsheet", "shortcut", "menu", "kuaijiejian"],
            payload: "action:shortcutCheatsheet"
        ))

        actions.append(CommandAction(
            id: "cmd.keystrokeHUD",
            title: OmniL10n.loc("开关屏幕按键回显 HUD (KeyCastr)"),
            subtitle: OmniL10n.loc("录屏或投屏演示时实时浮现按键组合"),
            category: OmniL10n.loc("快捷动作"),
            sfSymbol: "keyboard.badge.eye",
            shortcutLabel: hotkeyManager.activeDisplayLabel(for: .toggleKeystrokeHUD),
            keywords: ["keycastr", "keystroke", "hud", "anjin"],
            payload: "action:keystrokeHUD"
        ))

        actions.append(CommandAction(
            id: "cmd.menuBarCollapse",
            title: OmniL10n.loc("展开 / 折叠顶部菜单栏图标"),
            subtitle: OmniL10n.loc("一键切换菜单栏收纳区显示状态 (Ice / Hidden Bar)"),
            category: OmniL10n.loc("快捷动作"),
            sfSymbol: "menubar.rectangle",
            keywords: ["ice", "hidden", "menubar", "collapse", "caidanlan"],
            payload: "action:menuBarCollapse"
        ))

        for preset in windowWorkspaces {
            actions.append(CommandAction(
                id: "ws_\(preset.id.uuidString)",
                title: OmniL10n.locf("恢复窗口布局：%@", "\(preset.name)"),
                subtitle: OmniL10n.locf("一键还原 %@ 个应用的桌面窗口位置", "\(preset.entries.count)"),
                category: OmniL10n.loc("窗口管理"),
                sfSymbol: "macwindow.on.rectangle",
                keywords: ["workspace", "layout", preset.name],
                payload: "workspace:\(preset.id.uuidString)"
            ))
        }

        actions.append(CommandAction(
            id: "cmd.hub",
            title: OmniL10n.loc("全部工具中心"),
            subtitle: OmniL10n.loc("平铺浏览所有模块与快捷入口"),
            category: OmniL10n.loc("系统"),
            sfSymbol: "square.grid.2x2.fill",
            keywords: ["all", "tools", "hub", "home", "dashboard"],
            payload: "action:hub"
        ))

        actions.append(CommandAction(
            id: "cmd.settings",
            title: OmniL10n.loc("OmniKit 设置"),
            subtitle: OmniL10n.loc("模块开关、菜单栏指标定制、自定义快捷键与权限中心"),
            category: OmniL10n.loc("系统"),
            sfSymbol: "gearshape.fill",
            shortcutLabel: "⌘,",
            keywords: ["settings", "preferences", "permissions", "shezhi", "theme", "hotkey"],
            payload: "action:settings"
        ))

        return actions
    }

    func shortcutLabel(for snap: WindowSnapAction) -> String? {
        switch snap {
        case .leftHalf: return hotkeyManager.activeDisplayLabel(for: .windowLeftHalf)
        case .rightHalf: return hotkeyManager.activeDisplayLabel(for: .windowRightHalf)
        case .topHalf: return hotkeyManager.activeDisplayLabel(for: .windowTopHalf)
        case .bottomHalf: return hotkeyManager.activeDisplayLabel(for: .windowBottomHalf)
        case .maximize: return hotkeyManager.activeDisplayLabel(for: .windowMaximize)
        case .center: return hotkeyManager.activeDisplayLabel(for: .windowCenter)
        default: return snap.defaultShortcutLabel
        }
    }

    func shortcutLabel(for desc: OmniModuleDescriptor) -> String? {
        switch desc.id {
        case .aiAssistant: return hotkeyManager.activeDisplayLabel(for: .aiAssistant)
        case .screenshot: return hotkeyManager.activeDisplayLabel(for: .screenshotInteractive)
        case .colorPicker: return hotkeyManager.activeDisplayLabel(for: .colorPicker)
        case .clipboard: return hotkeyManager.activeDisplayLabel(for: .clipboardPicker)
        case .dropShelf: return hotkeyManager.activeDisplayLabel(for: .dropShelf)
        case .trafficMonitor: return hotkeyManager.activeDisplayLabel(for: .trafficMonitor)
        case .packetCapture: return hotkeyManager.activeDisplayLabel(for: .packetCapture)
        case .tunnelManager: return hotkeyManager.activeDisplayLabel(for: .tunnelManager)
        case .translator: return hotkeyManager.activeDisplayLabel(for: .translateSelection)
        case .rightClickHelper: return hotkeyManager.activeDisplayLabel(for: .rightClickMenu)
        case .scratchpad: return hotkeyManager.activeDisplayLabel(for: .scratchpad)
        case .focusTimer: return hotkeyManager.activeDisplayLabel(for: .focusTimer)
        case .miniCalendar: return hotkeyManager.activeDisplayLabel(for: .miniCalendar)
        case .screenRecorder: return hotkeyManager.activeDisplayLabel(for: .screenRecorder)
        default: return desc.defaultShortcutLabel
        }
    }

    func executeCommandAction(_ action: CommandAction) {
        let payload = action.payload
        if payload.hasPrefix("copy:") {
            let value = action.instantCopyValue ?? String(payload.dropFirst("copy:".count))
            clipboardService.copyPlainText(value, toastMessage: OmniL10n.locf("已复制结果：%@", "\(value)"))
        } else if payload.hasPrefix("tool:") {
            let toolKey = String(payload.dropFirst("tool:".count))
            let input = action.initialInput
            switch toolKey {
            case "json": openStandaloneTool(.devJSON, initialInput: input)
            case "encoder": openStandaloneTool(.devEncoder, initialInput: input)
            case "jwt": openStandaloneTool(.devJWT, initialInput: input)
            case "timestamp": openStandaloneTool(.devTimestamp, initialInput: input)
            case "generator": openStandaloneTool(.devGenerator, initialInput: input)
            case "hash": openStandaloneTool(.devHash, initialInput: input)
            case "regex": openStandaloneTool(.devRegex, initialInput: input)
            case "diff": openStandaloneTool(.devDiff, initialInput: input)
            case "cron": openStandaloneTool(.devCron, initialInput: input)
            case "numberBase": openStandaloneTool(.devNumberBase, initialInput: input)
            case "formatConvert": openStandaloneTool(.devFormatConvert, initialInput: input)
            case "qrCode": openStandaloneTool(.devQRCode, initialInput: input)
            case "colorLab": openStandaloneTool(.devColorLab, initialInput: input)
            case "textInspector": openStandaloneTool(.devTextInspector, initialInput: input)
            case "subnet": openStandaloneTool(.devSubnet, initialInput: input)
            case "chmod": openStandaloneTool(.devChmod, initialInput: input)
            case "sql": openStandaloneTool(.devSQL, initialInput: input)
            case "mockData": openStandaloneTool(.devMockData, initialInput: input)
            case "jsonPath": openStandaloneTool(.devJSONPath, initialInput: input)
            case "certInspector": openStandaloneTool(.devCertInspector, initialInput: input)
            case "colorPicker": openStandaloneTool(.colorPicker, initialInput: input)
            default: break
            }
        } else if payload.hasPrefix("killport:") {
            let comps = payload.dropFirst("killport:".count).split(separator: ":", maxSplits: 2).map(String.init)
            if comps.count >= 3, let pid = Int32(comps[0]) {
                killAnyProcess(pid: pid, name: "\(comps[2]) (:\(comps[1]))", force: false)
                Task {
                    try? await Task.sleep(for: .milliseconds(250))
                    await refreshPorts()
                }
            }
        } else if payload == "action:screenshot" {
            triggerScreenshot(mode: .interactive)
        } else if payload == "action:scrollingCapture" {
            triggerScrollingScreenshot()
        } else if payload == "action:screenshotDelay3" {
            triggerScreenshot(mode: .interactive, delaySeconds: 3)
        } else if payload == "action:ocr" {
            triggerScreenshot(mode: .ocrOnly)
        } else if payload == "action:colorPicker" {
            triggerColorPicker()
        } else if payload == "action:screenRuler" {
            onClosePopover?()
            onToggleScreenRuler?()
        } else if payload == "action:clipboardPicker" {
            onToggleClipboardPicker?()
        } else if payload == "action:dropShelf" {
            onToggleDropShelf?()
        } else if payload == "action:toggleKeepAwake" {
            keepAwake.toggle(preset: .hour1)
        } else if payload == "action:togglePacketCapture" {
            packetCaptureService.toggle()
        } else if payload == "action:copyProxyEnv" {
            clipboardService.copyPlainText(packetCaptureService.terminalExportCommand, toastMessage: OmniL10n.loc("已复制终端代理变量"))
        } else if payload == "action:translateSelection" {
            onTriggerTranslateSelection?()
        } else if payload == "action:screenshotTranslate" {
            triggerScreenshot(mode: .ocrTranslate)
        } else if payload == "action:regionWatchTranslate" {
            if regionWatchTranslateService.isActive {
                regionWatchTranslateService.stop()
            } else {
                triggerRegionWatchTranslate()
            }
        } else if payload == "action:rightClickMenu" {
            onTriggerRightClickMenu?()
        } else if payload.hasPrefix("openapp:") {
            let path = String(payload.dropFirst("openapp:".count))
            let url = URL(fileURLWithPath: path)
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { _, _ in }
        } else if payload.hasPrefix("openfile:") {
            let path = String(payload.dropFirst("openfile:".count))
            NSWorkspace.shared.open(URL(fileURLWithPath: path))
        } else if payload.hasPrefix("revealfile:") {
            let path = String(payload.dropFirst("revealfile:".count))
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
        } else if payload.hasPrefix("action:startFocus:") {
            let minsStr = String(payload.dropFirst("action:startFocus:".count))
            let mins = Int(minsStr) ?? 25
            focusTimerService.startCountdown(minutes: mins)
            openStandaloneTool(.focusTimer)
        } else if payload == "action:tunnelManager" {
            openStandaloneTool(.tunnelManager)
        } else if payload == "action:hub" {
            openWorkspace(destination: .dashboard)
        } else if payload == "sys:toggleDark" {
            runAppleScriptAsync("tell application \"System Events\" to tell appearance preferences to set dark mode to not dark mode", toast: OmniL10n.loc("已切换系统深浅色模式"), symbol: "circle.lefthalf.filled")
        } else if payload == "sys:toggleMute" {
            runAppleScriptAsync("set curMute to output muted of (get volume settings)\nset volume output muted (not curMute)", toast: OmniL10n.loc("已切换系统静音状态"), symbol: "speaker.slash.fill")
        } else if payload == "sys:lockScreen" {
            runProcessAsync(executable: "/usr/bin/pmset", arguments: ["displaysleepnow"])
        } else if payload == "sys:sleepMac" {
            confirmSystemAction(title: OmniL10n.loc("确认休眠 Mac？"), message: OmniL10n.loc("当前运行的连接与任务可能会暂停。")) { [weak self] in
                self?.runProcessAsync(executable: "/usr/bin/pmset", arguments: ["sleepnow"])
            }
        } else if payload == "sys:relaunchFinder" {
            runProcessAsync(executable: "/usr/bin/killall", arguments: ["Finder"], toast: OmniL10n.loc("正在重启访达 (Finder)…"), symbol: "arrow.clockwise")
        } else if payload == "sys:emptyTrash" {
            confirmSystemAction(title: OmniL10n.loc("确认清空废纸篓？"), message: OmniL10n.loc("清空后文件将无法直接从废纸篓恢复。")) { [weak self] in
                self?.runAppleScriptAsync("tell application \"Finder\" to empty trash", toast: OmniL10n.loc("正在清空废纸篓…"), symbol: "trash.fill")
            }
        } else if payload.hasPrefix("ai:") {
            let rest = String(payload.dropFirst("ai:".count))
            let parts = rest.components(separatedBy: "::")
            let actionKind = AIQuickActionKind(rawValue: parts.first ?? "ask") ?? .ask
            let promptText = parts.count > 1 ? parts.dropFirst().joined(separator: "::") : ""
            openAIAssistant(action: actionKind, initialInput: promptText, autoRun: !promptText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        } else if payload == "action:ocrToAI" {
            triggerOCRToAI()
        } else if payload == "action:visionToAI" {
            triggerVisionToAI()
        } else if payload.hasPrefix("aitpl:") {
            let tplID = String(payload.dropFirst("aitpl:".count))
            if let tpl = aiService.customTemplates.first(where: { $0.id == tplID }) {
                let clip = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let rendered = tpl.render(input: clip, clipboard: clip)
                openAIAssistant(action: tpl.action, initialInput: rendered, autoRun: !rendered.isEmpty)
            }
        } else if payload == "action:settings" {
            openSettings(tab: 0)
        } else if payload.hasPrefix("module:") {
            let raw = String(payload.dropFirst("module:".count))
            if let moduleId = ModuleID(rawValue: raw) {
                if moduleId == .aiAssistant, let initInput = action.initialInput, !initInput.isEmpty {
                    openAIAssistant(action: .explainError, initialInput: initInput, autoRun: true, openSetup: !isAIReady)
                } else {
                    openWorkspace(destination: .module(moduleId))
                }
            }
        } else if payload == "action:windowUndo" {
            triggerWindowUndo()
        } else if payload.hasPrefix("snap:") {
            let raw = String(payload.dropFirst("snap:".count))
            if let snap = WindowSnapAction(rawValue: raw) {
                triggerWindowSnap(snap)
            }
        } else if payload.hasPrefix("snippet:") {
            let raw = String(payload.dropFirst("snippet:".count))
            if let uuid = UUID(uuidString: raw), let item = snippets.first(where: { $0.id == uuid }) {
                clipboardService.copyPlainText(item.content, toastMessage: OmniL10n.locf("已复制片段「%@」", "\(item.title)"))
            }
        } else if payload.hasPrefix("ext:") {
            let rest = String(payload.dropFirst("ext:".count))
            let parts = rest.components(separatedBy: "::")
            let extID = parts.first ?? rest
            let arg = parts.count > 1 ? parts.dropFirst().joined(separator: "::") : ""
            runExtension(id: extID, argument: arg)
        } else if payload.hasPrefix("script:") {
            let path = String(payload.dropFirst("script:".count))
            runCustomScript(path: path)
        } else if payload == "action:windowSwitcher" {
            onClosePopover?()
            onToggleWindowSwitcher?()
        } else if payload == "action:shortcutCheatsheet" {
            onClosePopover?()
            onToggleShortcutCheatsheet?()
        } else if payload == "action:keystrokeHUD" {
            onToggleKeystrokeHUD?()
        } else if payload == "action:menuBarCollapse" {
            onToggleMenuBarCollapse?()
        } else if payload.hasPrefix("workspace:") {
            let raw = String(payload.dropFirst("workspace:".count))
            if let uuid = UUID(uuidString: raw), let preset = windowWorkspaces.first(where: { $0.id == uuid }) {
                applyWindowWorkspace(preset)
            }
        } else if payload.hasPrefix("clip:") {
            let raw = String(payload.dropFirst("clip:".count))
            if let uuid = UUID(uuidString: raw), let item = clipboardService.items.first(where: { $0.id == uuid }) {
                clipboardService.copyToPasteboard(item, autoPaste: true, targetApp: windowManager.lastExternalApplication)
            }
        }
    }

    // MARK: - Custom Scripts & Config Backup

    func reloadCustomScripts() {
        customScripts = ScriptCommandEngine.discoverScripts(in: scriptsDirectory, seedSamplesIfEmpty: true)
    }

    func reloadExtensions() {
        let shouldSeed = !UserDefaults.standard.bool(forKey: Keys.didSeedExampleExtensions)
        installedExtensions = ExtensionManifestEngine.discoverExtensions(
            in: extensionsDirectory,
            disabledIDs: disabledExtensionIDs,
            seedExamplesIfEmpty: shouldSeed
        )
        if shouldSeed {
            UserDefaults.standard.set(true, forKey: Keys.didSeedExampleExtensions)
        }
    }

    func toggleExtension(id: String) {
        if disabledExtensionIDs.contains(id) {
            disabledExtensionIDs.remove(id)
        } else {
            disabledExtensionIDs.insert(id)
        }
        reloadExtensions()
    }

    @discardableResult
    func installExtension(from folderURL: URL) -> Result<InstalledOmniExtension, Error> {
        do {
            let installed = try ExtensionManifestEngine.installExtension(from: folderURL, into: extensionsDirectory)
            disabledExtensionIDs.remove(installed.id)
            reloadExtensions()
            ToastHUDController.shared.show(
                message: OmniL10n.locf("已安装扩展「%@」", "\(installed.manifest.name)"),
                symbol: "puzzlepiece.extension.fill",
                accent: .green
            )
            return .success(installed)
        } catch {
            ToastHUDController.shared.show(message: error.localizedDescription, symbol: "exclamationmark.triangle", accent: .red)
            return .failure(error)
        }
    }

    func uninstallExtension(id: String) {
        try? ExtensionManifestEngine.uninstallExtension(id: id, in: extensionsDirectory)
        disabledExtensionIDs.remove(id)
        reloadExtensions()
    }

    func runExtension(id: String, argument: String = "") {
        guard !runningExtensionIDs.contains(id) else { return }
        guard let ext = installedExtensions.first(where: { $0.id == id }) else { return }
        guard ext.isEnabled else {
            ToastHUDController.shared.show(
                message: OmniL10n.loc("请先启用此扩展再运行", lang: appLanguage),
                symbol: "pause.circle",
                accent: .orange
            )
            return
        }
        let extSnapshot = ext
        let argCopy = argument
        runningExtensionIDs.insert(id)
        Task { @MainActor [weak self] in
            defer { self?.runningExtensionIDs.remove(id) }
            let res: ExtensionRunResult = await Task.detached(priority: .userInitiated) {
                ExtensionManifestEngine.runExtension(extSnapshot, argument: argCopy)
            }.value
            guard let self else { return }
            let combined = res.stdout.isEmpty ? res.stderr : res.stdout
            switch res.outputMode {
            case .clipboard:
                if !combined.isEmpty {
                    self.clipboardService.copyPlainText(
                        combined,
                        toastMessage: OmniL10n.locf("扩展已复制结果：%@", "\(combined.replacingOccurrences(of: "\n", with: " "))")
                    )
                } else {
                    ToastHUDController.shared.show(
                        message: OmniL10n.locf("扩展「%@」执行完成", "\(extSnapshot.manifest.name)"),
                        symbol: "puzzlepiece.extension.fill",
                        accent: .green
                    )
                }
            case .toast:
                ToastHUDController.shared.show(
                    message: combined.isEmpty ? OmniL10n.locf("扩展执行完成 (Exit %@)", "\(res.exitCode)") : combined,
                    symbol: res.exitCode == 0 ? "puzzlepiece.extension.fill" : "exclamationmark.triangle",
                    accent: res.exitCode == 0 ? .cyan : .orange
                )
            case .openURL:
                if let url = URL(string: combined),
                   let scheme = url.scheme?.lowercased(),
                   scheme == "http" || scheme == "https" {
                    NSWorkspace.shared.open(url)
                } else {
                    ExtensionResultPanelController.shared.show(
                        title: extSnapshot.manifest.name,
                        output: combined,
                        exitCode: res.exitCode,
                        lang: self.appLanguage
                    )
                }
            case .preview:
                ExtensionResultPanelController.shared.show(
                    title: extSnapshot.manifest.name,
                    output: combined,
                    exitCode: res.exitCode,
                    lang: self.appLanguage
                )
            case .list:
                let listItems = ExtensionManifestEngine.parseListOutput(from: res.stdout)
                if listItems.isEmpty {
                    ExtensionResultPanelController.shared.show(
                        title: extSnapshot.manifest.name,
                        output: combined.isEmpty ? OmniL10n.loc("列表输出为空", lang: self.appLanguage) : combined,
                        exitCode: res.exitCode,
                        lang: self.appLanguage
                    )
                } else {
                    self.onShowExtensionListResults?(extSnapshot.manifest.name, listItems)
                }
            }
        }
    }

    func runCustomScript(path: String) {
        guard let script = customScripts.first(where: { $0.filePath == path }) else { return }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let res = ScriptCommandEngine.runScript(script)
            Task { @MainActor [weak self] in
                if res.output.isEmpty {
                    ToastHUDController.shared.show(
                        message: res.exitCode == 0 ? OmniL10n.locf("脚本「%@」执行完成", "\(script.title)") : OmniL10n.locf("脚本退出码 %@", "\(res.exitCode)"),
                        symbol: "terminal.fill",
                        accent: res.exitCode == 0 ? .green : .orange
                    )
                } else {
                    self?.clipboardService.copyPlainText(
                        res.output,
                        toastMessage: OmniL10n.locf("脚本完成，输出已复制：%@", "\(res.output.replacingOccurrences(of: "\n", with: " "))")
                    )
                }
            }
        }
    }

    func buildConfigBackup() -> OmniKitConfigBackup {
        let (hotkeyEntries, disabledKeys) = hotkeyManager.exportBackupEntries()
        return OmniKitConfigBackup(
            enabledModules: enabledModules.map(\.rawValue).sorted(),
            appearanceMode: appearanceMode.rawValue,
            showCPUInMenuBar: showCPUInMenuBar,
            showGPUInMenuBar: showGPUInMenuBar,
            showMemoryInMenuBar: showMemoryInMenuBar,
            showNetInMenuBar: showNetInMenuBar,
            showDiskIOInMenuBar: showDiskIOInMenuBar,
            showBatteryInMenuBar: showBatteryInMenuBar,
            popoverTileIDs: popoverTileIDs.map(\.rawValue),
            hostsProfiles: hostsProfiles,
            snippets: snippets,
            scratchpadNotes: scratchpadNotes,
            rightClickConfig: rightClickConfig,
            activeRolePreset: activeRolePreset?.rawValue,
            appLanguage: appLanguage.rawValue,
            enableMenuBarCollapse: enableMenuBarCollapse,
            menuBarAutoRehideSeconds: menuBarAutoRehideSeconds,
            showNextMeetingInMenuBar: showNextMeetingInMenuBar,
            hotkeyOverrides: hotkeyEntries,
            disabledHotkeys: disabledKeys,
            textExpanderEnabled: inputPeripheralsService.textExpanderEnabled,
            textExpanderRules: inputPeripheralsService.textRules,
            aiProvider: aiService.config.provider.rawValue,
            aiBaseURL: aiService.config.baseURL,
            aiModel: aiService.config.model,
            aiTemperature: aiService.config.temperature,
            aiCustomSystemPrompt: aiService.config.customSystemPrompt,
            aiPromptTemplates: aiService.customTemplates
        )
    }

    func applyConfigBackup(_ backup: OmniKitConfigBackup) {
        let modules = Set(backup.enabledModules.compactMap(ModuleID.init(rawValue:)))
        if !modules.isEmpty { enabledModules = modules }
        if let mode = AppAppearanceMode(rawValue: backup.appearanceMode) {
            appearanceMode = mode
        }
        showCPUInMenuBar = backup.showCPUInMenuBar
        showGPUInMenuBar = backup.showGPUInMenuBar
        showMemoryInMenuBar = backup.showMemoryInMenuBar
        showNetInMenuBar = backup.showNetInMenuBar
        showDiskIOInMenuBar = backup.showDiskIOInMenuBar
        showBatteryInMenuBar = backup.showBatteryInMenuBar

        let tiles = backup.popoverTileIDs.compactMap(PopoverTileID.init(rawValue:))
        if !tiles.isEmpty {
            popoverTileIDs = Array(tiles.prefix(8))
        }

        if let presetRaw = backup.activeRolePreset, let preset = RolePresetKind(rawValue: presetRaw) {
            activeRolePreset = preset
        }
        if let langRaw = backup.appLanguage, let lang = AppLanguage(rawValue: langRaw) {
            appLanguage = lang
        }
        if let collapse = backup.enableMenuBarCollapse {
            enableMenuBarCollapse = collapse
        }
        if let rehide = backup.menuBarAutoRehideSeconds {
            menuBarAutoRehideSeconds = rehide
        }
        if let showMeeting = backup.showNextMeetingInMenuBar {
            showNextMeetingInMenuBar = showMeeting
        }

        hostsStore.replaceAll(backup.hostsProfiles)
        hostsProfiles = hostsStore.profiles
        snippetStore.replaceAll(backup.snippets)
        snippets = snippetStore.snippets
        scratchpadStore.replaceAll(backup.scratchpadNotes)
        scratchpadNotes = scratchpadStore.notes
        updateRightClickConfig(backup.rightClickConfig)
        hotkeyManager.applyBackupEntries(backup.hotkeyOverrides, disabled: backup.disabledHotkeys) { [weak self] mod in
            self?.isEnabled(mod) ?? false
        }
        if let textRules = backup.textExpanderRules {
            inputPeripheralsService.replaceTextRules(textRules)
        }
        if let textEnabled = backup.textExpanderEnabled {
            inputPeripheralsService.textExpanderEnabled = textEnabled
        }
        if let aiProvRaw = backup.aiProvider, let prov = AIProviderPreset(rawValue: aiProvRaw) {
            aiService.applyBackupConfig(
                provider: prov,
                baseURL: backup.aiBaseURL,
                model: backup.aiModel,
                temperature: backup.aiTemperature,
                customSystemPrompt: backup.aiCustomSystemPrompt
            )
        }
        if let aiTpls = backup.aiPromptTemplates, !aiTpls.isEmpty {
            aiService.replaceTemplates(aiTpls)
        }
    }

    func resolvedDefaultICloudSyncURL() -> URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs/OmniKitSync", isDirectory: true)
    }

    @discardableResult
    func syncConfigToFolder() -> Bool {
        let dirPath = syncDirectoryPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !dirPath.isEmpty else { return false }
        let dirURL = URL(fileURLWithPath: dirPath, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
            let data = try ConfigBackupEngine.encode(buildConfigBackup())
            try data.write(to: dirURL.appendingPathComponent("omnikit-sync.json"), options: .atomic)
            ToastHUDController.shared.show(message: OmniL10n.tr("已同步配置到云盘/本地目录", "Saved sync snapshot to folder", lang: appLanguage), symbol: "icloud.and.arrow.up", accent: .green)
            return true
        } catch {
            ToastHUDController.shared.show(message: error.localizedDescription, symbol: "exclamationmark.triangle", accent: .red)
            return false
        }
    }

    @discardableResult
    func pullConfigFromFolder() -> Bool {
        let dirPath = syncDirectoryPath.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !dirPath.isEmpty else { return false }
        let fileURL = URL(fileURLWithPath: dirPath, isDirectory: true).appendingPathComponent("omnikit-sync.json")
        do {
            let data = try Data(contentsOf: fileURL)
            let backup = try ConfigBackupEngine.decode(data)
            applyConfigBackup(backup)
            ToastHUDController.shared.show(message: OmniL10n.tr("已从同步目录恢复配置", "Restored configuration from sync folder", lang: appLanguage), symbol: "icloud.and.arrow.down", accent: .green)
            return true
        } catch {
            ToastHUDController.shared.show(message: OmniL10n.tr("未找到有效同步文件 omnikit-sync.json", "No valid omnikit-sync.json found", lang: appLanguage), symbol: "exclamationmark.triangle", accent: .orange)
            return false
        }
    }

    func checkForUpdates() {
        guard !isCheckingUpdates else { return }
        isCheckingUpdates = true
        updateCheckError = nil
        Task { @MainActor [weak self] in
            guard let self else { return }
            defer { self.isCheckingUpdates = false }
            do {
                let info = try await ReleaseUpdateChecker.checkLatestRelease()
                self.latestUpdateInfo = info
                if info.isUpdateAvailable {
                    ToastHUDController.shared.show(
                        message: OmniL10n.locf("发现新版本 v%@", lang: self.appLanguage, "\(info.latestVersion)"),
                        symbol: "arrow.down.circle.fill",
                        accent: .blue
                    )
                } else {
                    ToastHUDController.shared.show(
                        message: OmniL10n.locf("已是最新版本 v%@", lang: self.appLanguage, "\(info.currentVersion)"),
                        symbol: "checkmark.circle.fill",
                        accent: .green
                    )
                }
            } catch {
                self.updateCheckError = error.localizedDescription
            }
        }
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
        let count = windowManager.applyWorkspace(preset, permissionManager: permissionManager)
        ToastHUDController.shared.show(message: OmniL10n.locf("已恢复工作区「%@」（对齐 %@ 个窗口）", "\(preset.name)", "\(count)"), symbol: "macwindow.on.rectangle", accent: .indigo)
    }

    func deleteWindowWorkspace(id: UUID) {
        windowWorkspaceStore.delete(id: id)
        windowWorkspaces = windowWorkspaceStore.presets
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
    }

    private func resumeBackgroundTelemetryAfterWake() {
        guard isPowerPaused else { return }
        isPowerPaused = false
        syncServicesWithModules()
        privacyGuardService.resumeFromSleep()
        meetingReminderService.resumeFromSleep()
    }

    private func confirmSystemAction(title: String, message: String, onConfirm: @escaping () -> Void) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: OmniL10n.loc("确认执行"))
        alert.addButton(withTitle: OmniL10n.loc("取消"))
        if alert.runModal() == .alertFirstButtonReturn {
            onConfirm()
        }
    }

    private func runProcessAsync(executable: String, arguments: [String], toast: String? = nil, symbol: String = "terminal") {
        DispatchQueue.global(qos: .userInitiated).async {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: executable)
            proc.arguments = arguments
            proc.standardOutput = FileHandle.nullDevice
            proc.standardError = FileHandle.nullDevice
            do {
                try proc.run()
                proc.waitUntilExit()
                guard proc.terminationStatus == 0 else { return }
                if let toast {
                    Task { @MainActor in
                        ToastHUDController.shared.show(message: toast, symbol: symbol, accent: .accentColor)
                    }
                }
            } catch {
                // ignore launch failure without crashing
            }
        }
    }

    private func runAppleScriptAsync(_ script: String, toast: String, symbol: String) {
        DispatchQueue.global(qos: .userInitiated).async {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            proc.arguments = ["-e", script]
            proc.standardOutput = FileHandle.nullDevice
            proc.standardError = FileHandle.nullDevice
            do {
                try proc.run()
                proc.waitUntilExit()
                guard proc.terminationStatus == 0 else { return }
                Task { @MainActor in
                    ToastHUDController.shared.show(message: toast, symbol: symbol, accent: .accentColor)
                }
            } catch {
                // ignore launch failure without crashing
            }
        }
    }
}
