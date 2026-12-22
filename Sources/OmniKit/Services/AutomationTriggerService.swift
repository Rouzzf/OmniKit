import AppKit
import Foundation
import IOKit.ps
import Observation
import OmniKitCore

@Observable
@MainActor
final class AutomationTriggerService {
    private let store: AutomationTriggerStore
    private(set) var scenes: [WorkspaceScene] = []
    private(set) var rules: [AutomationRule] = []
    private(set) var recentLogs: [AutomationExecutionLog] = []
    var activeSceneID: UUID?

    @ObservationIgnored var onActivateScene: ((WorkspaceScene) -> Void)?
    @ObservationIgnored var onRunWorkflow: ((UUID) -> Void)?
    @ObservationIgnored var onSetFocusMode: ((Bool) -> Void)?
    @ObservationIgnored var onSetKeepAwake: ((Bool) -> Void)?
    @ObservationIgnored var onSetMenuBarCollapsed: ((Bool) -> Void)?
    @ObservationIgnored var onOpenTool: ((String) -> Void)?
    @ObservationIgnored var onShowToast: ((String) -> Void)?

    @ObservationIgnored private let observerBag = AutomationObserverBag()
    @ObservationIgnored private var lastFiredAt: [UUID: Date] = [:]
    @ObservationIgnored private var lastDisplayCount: Int = NSScreen.screens.count
    @ObservationIgnored private var lastOnAC: Bool?
    @ObservationIgnored private var lastPowerSampleAt: Date?
    @ObservationIgnored private var isPausedForSleep = false
    @ObservationIgnored private var isStarted = false

    init(storageDirectory: URL?) {
        self.store = AutomationTriggerStore(storageDirectory: storageDirectory)
        self.scenes = store.scenes
        self.rules = store.rules
    }

    func start() {
        guard !isStarted else { return }
        isStarted = true
        lastDisplayCount = NSScreen.screens.count
        installObservers()
        startClockTimer()
    }

    func stop() {
        isStarted = false
        stopClockTimer()
        observerBag.removeAll()
    }

    func pauseForSleep() {
        isPausedForSleep = true
        stopClockTimer()
    }

    func resumeAfterWake() {
        isPausedForSleep = false
        let nextCount = NSScreen.screens.count
        let prev = lastDisplayCount
        lastDisplayCount = nextCount
        if isStarted {
            startClockTimer()
            if prev != nextCount {
                dispatchEvent(.displayChanged(previousCount: prev, currentCount: nextCount))
            }
        }
    }

    // MARK: - Scene CRUD

    func addScene(_ scene: WorkspaceScene) {
        store.addScene(scene)
        scenes = store.scenes
    }

    func updateScene(_ scene: WorkspaceScene) {
        store.updateScene(scene)
        scenes = store.scenes
    }

    func deleteScene(id: UUID) {
        store.deleteScene(id: id)
        scenes = store.scenes
        if activeSceneID == id {
            activeSceneID = nil
        }
    }

    func resetScenes() {
        store.resetScenes()
        scenes = store.scenes
    }

    // MARK: - Rule CRUD

    func addRule(_ rule: AutomationRule) {
        store.addRule(rule)
        rules = store.rules
    }

    func updateRule(_ rule: AutomationRule) {
        store.updateRule(rule)
        rules = store.rules
        lastFiredAt.removeValue(forKey: rule.id)
    }

    func toggleRule(id: UUID) {
        store.toggleRule(id: id)
        rules = store.rules
    }

    func deleteRule(id: UUID) {
        store.deleteRule(id: id)
        rules = store.rules
        lastFiredAt.removeValue(forKey: id)
    }

    func resetRules() {
        store.resetRules()
        rules = store.rules
        lastFiredAt.removeAll()
    }

    // MARK: - Runtime Evaluation

    func handlePowerSample(percent: Int, isCharging: Bool, onAC: Bool) {
        guard isStarted, !isPausedForSleep else { return }
        lastPowerSampleAt = Date()
        if let prevAC = lastOnAC, prevAC != onAC {
            dispatchEvent(.powerSourceChanged(wasOnAC: prevAC, isOnAC: onAC))
        }
        lastOnAC = onAC
        if percent > 0 {
            dispatchEvent(.batteryLevel(percent: percent, isCharging: isCharging, onAC: onAC))
        }
    }

    private func pollPowerSourceLightlyIfStale() {
        if let last = lastPowerSampleAt, Date().timeIntervalSince(last) < 45 {
            return
        }
        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
                  let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else {
                return
            }
            var foundPercent = 0
            var isCharging = false
            var onAC = false
            for ps in list {
                guard let desc = IOPSGetPowerSourceDescription(info, ps)?.takeUnretainedValue() as? [String: Any] else { continue }
                if let type = desc[kIOPSTypeKey] as? String, type == kIOPSInternalBatteryType {
                    if let cur = desc[kIOPSCurrentCapacityKey] as? Int,
                       let maxCap = desc[kIOPSMaxCapacityKey] as? Int, maxCap > 0 {
                        foundPercent = Int((Double(cur) / Double(maxCap) * 100.0).rounded())
                    }
                    isCharging = (desc[kIOPSIsChargingKey] as? Bool) ?? false
                    if let state = desc[kIOPSPowerSourceStateKey] as? String {
                        onAC = (state == kIOPSACPowerValue)
                    }
                    break
                }
            }
            guard foundPercent > 0 else { return }
            Task { @MainActor [weak self] in
                self?.handlePowerSample(percent: foundPercent, isCharging: isCharging, onAC: onAC)
            }
        }
    }

    func testExecuteRule(_ rule: AutomationRule) {
        executeAction(rule.action, ruleName: rule.name, reason: OmniL10n.loc("手动测试触发"))
    }

    private func dispatchEvent(_ event: AutomationRuntimeEvent) {
        guard isStarted, !isPausedForSleep else { return }
        let now = Date()
        let fired = AutomationTriggerEngine.evaluate(
            event: event,
            rules: rules,
            lastFiredAt: lastFiredAt,
            now: now
        )
        for rule in fired {
            lastFiredAt[rule.id] = now
            executeAction(rule.action, ruleName: rule.name, reason: rule.trigger.title)
        }
    }

    private func executeAction(_ action: AutomationActionKind, ruleName: String, reason: String) {
        switch action {
        case .activateScene(let id):
            guard let scene = scenes.first(where: { $0.id == id }) else {
                return
            }
            activeSceneID = scene.id
            onActivateScene?(scene)
        case .runWorkflow(let id):
            onRunWorkflow?(id)
        case .setFocusMode(let on):
            onSetFocusMode?(on)
        case .setKeepAwake(let on):
            onSetKeepAwake?(on)
        case .setMenuBarCollapsed(let collapsed):
            onSetMenuBarCollapsed?(collapsed)
        case .openTool(let name):
            onOpenTool?(name)
        case .showToast(let msg):
            onShowToast?(msg)
        }

        let log = AutomationExecutionLog(ruleName: ruleName, detail: "\(reason) → \(action.title)")
        recentLogs.insert(log, at: 0)
        if recentLogs.count > 30 {
            recentLogs.removeLast(recentLogs.count - 30)
        }
    }

    private func installObservers() {
        observerBag.removeAll()
        let screenObs = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isStarted, !self.isPausedForSleep else { return }
                let nextCount = NSScreen.screens.count
                let prev = self.lastDisplayCount
                self.lastDisplayCount = nextCount
                if prev != nextCount {
                    self.dispatchEvent(.displayChanged(previousCount: prev, currentCount: nextCount))
                }
            }
        }
        let mountObs = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didMountNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let url = note.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL
            let name = url?.lastPathComponent ?? ""
            Task { @MainActor [weak self] in
                self?.dispatchEvent(.volumeMounted(volumeName: name))
            }
        }
        let appObs = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let bundleID = app?.bundleIdentifier ?? ""
            guard !bundleID.isEmpty, bundleID != Bundle.main.bundleIdentifier else { return }
            Task { @MainActor [weak self] in
                self?.dispatchEvent(.appActivated(bundleID: bundleID))
            }
        }
        observerBag.store(screen: screenObs, mount: mountObs, app: appObs)
    }

    private func startClockTimer() {
        observerBag.startClockTimer { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.isStarted, !self.isPausedForSleep else { return }
                self.dispatchEvent(.clockTick(date: Date()))
                self.pollPowerSourceLightlyIfStale()
            }
        }
    }

    private func stopClockTimer() {
        observerBag.stopClockTimer()
    }

    deinit {
        observerBag.removeAll()
    }
}

private final class AutomationObserverBag: @unchecked Sendable {
    private let lock = NSLock()
    private var screenObs: NSObjectProtocol?
    private var mountObs: NSObjectProtocol?
    private var appObs: NSObjectProtocol?
    private var clockTimer: DispatchSourceTimer?

    func store(screen: NSObjectProtocol?, mount: NSObjectProtocol?, app: NSObjectProtocol?) {
        lock.lock()
        screenObs = screen
        mountObs = mount
        appObs = app
        lock.unlock()
    }

    func startClockTimer(handler: @escaping @Sendable () -> Void) {
        lock.lock()
        if clockTimer != nil {
            lock.unlock()
            return
        }
        let timer = DispatchSource.makeTimerSource(queue: DispatchQueue.global(qos: .utility))
        timer.schedule(deadline: .now() + 30, repeating: 30, leeway: .seconds(2))
        timer.setEventHandler(handler: handler)
        timer.resume()
        clockTimer = timer
        lock.unlock()
    }

    func stopClockTimer() {
        lock.lock()
        let timer = clockTimer
        clockTimer = nil
        lock.unlock()
        timer?.cancel()
    }

    func removeAll() {
        lock.lock()
        let s = screenObs
        let m = mountObs
        let a = appObs
        let timer = clockTimer
        screenObs = nil
        mountObs = nil
        appObs = nil
        clockTimer = nil
        lock.unlock()

        timer?.cancel()
        if let s { NotificationCenter.default.removeObserver(s) }
        if let m { NSWorkspace.shared.notificationCenter.removeObserver(m) }
        if let a { NSWorkspace.shared.notificationCenter.removeObserver(a) }
    }

    deinit {
        removeAll()
    }
}
