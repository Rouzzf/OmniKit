import AppKit
import Foundation
import Observation
import OmniKitCore

@Observable
@MainActor
final class FocusTimerService {
    private let store: FocusSessionStore
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var lastTickDate: Date?

    var preset: FocusPreset = .pomodoro25
    var activeLabel: String = OmniL10n.loc("深度编码")
    var customMinutes: Int = 15
    var totalSeconds: TimeInterval = 25 * 60
    var remainingSeconds: TimeInterval = 25 * 60
    var elapsedSeconds: TimeInterval = 0
    var laps: [TimeInterval] = []
    var isRunning: Bool = false
    var isPaused: Bool = false
    var autoKeepAwake: Bool {
        didSet {
            UserDefaults.standard.set(autoKeepAwake, forKey: Keys.autoKeepAwake)
        }
    }
    var pauseTranslatorOverlays: Bool {
        didSet {
            UserDefaults.standard.set(pauseTranslatorOverlays, forKey: Keys.pauseTranslatorOverlays)
            if isRunning {
                translationService?.setFocusDND(pauseTranslatorOverlays, source: .focusTimer)
            }
        }
    }

    private(set) var sessions: [FocusSessionRecord] = []
    private(set) var todayCompletedCount: Int = 0
    private(set) var todayTotalSeconds: TimeInterval = 0

    weak var keepAwakeService: KeepAwakeService?
    weak var translationService: TranslationService?

    @ObservationIgnored private var didActivateKeepAwakeForSession = false

    private enum Keys {
        static let autoKeepAwake = "omnikit.focus.autoKeepAwake"
        static let pauseTranslatorOverlays = "omnikit.focus.pauseTranslatorOverlays"
    }

    init(storageDirectory: URL) {
        self.store = FocusSessionStore(storageDirectory: storageDirectory)
        self.autoKeepAwake = UserDefaults.standard.object(forKey: Keys.autoKeepAwake) as? Bool ?? true
        self.pauseTranslatorOverlays = UserDefaults.standard.object(forKey: Keys.pauseTranslatorOverlays) as? Bool ?? false
        refreshStats()
    }

    var progress: Double {
        if preset == .stopwatch {
            let cycle = elapsedSeconds.truncatingRemainder(dividingBy: 60.0)
            return cycle / 60.0
        }
        guard totalSeconds > 0 else { return 0 }
        return max(0, min(1, 1.0 - (remainingSeconds / totalSeconds)))
    }

    var menuBarLabel: String {
        if preset == .stopwatch {
            return SystemMetricsFormatter.formatCountdown(elapsedSeconds)
        }
        return SystemMetricsFormatter.formatCountdown(remainingSeconds)
    }

    func selectPreset(_ newPreset: FocusPreset) {
        stop()
        preset = newPreset
        laps.removeAll()
        elapsedSeconds = 0
        if newPreset == .custom {
            let secs = TimeInterval(max(1, min(180, customMinutes)) * 60)
            totalSeconds = secs
            remainingSeconds = secs
        } else if newPreset == .stopwatch {
            totalSeconds = 0
            remainingSeconds = 0
        } else {
            totalSeconds = newPreset.defaultDurationSeconds
            remainingSeconds = newPreset.defaultDurationSeconds
        }
    }

    func startCountdown(minutes: Int? = nil, label: String? = nil) {
        if let label, !label.isEmpty {
            activeLabel = label
        }
        if let minutes, minutes > 0 {
            stop()
            preset = .custom
            customMinutes = min(180, minutes)
            totalSeconds = TimeInterval(customMinutes * 60)
            remainingSeconds = totalSeconds
        } else if preset == .stopwatch {
            start()
            return
        } else if !isPaused && remainingSeconds <= 0 {
            totalSeconds = preset == .custom ? TimeInterval(max(1, customMinutes) * 60) : preset.defaultDurationSeconds
            remainingSeconds = totalSeconds
        }
        start()
    }

    func start() {
        guard !isRunning else { return }
        if preset != .stopwatch && remainingSeconds <= 0 {
            let secs = preset == .custom ? TimeInterval(max(1, customMinutes) * 60) : preset.defaultDurationSeconds
            totalSeconds = secs
            remainingSeconds = secs
        }
        isRunning = true
        isPaused = false
        lastTickDate = Date()

        if autoKeepAwake, let keepAwakeService, !keepAwakeService.isActive {
            keepAwakeService.activate(preset: .indefinite)
            didActivateKeepAwakeForSession = keepAwakeService.isActive
        }
        if pauseTranslatorOverlays {
            translationService?.setFocusDND(true, source: .focusTimer)
        }

        timer?.invalidate()
        let interval: TimeInterval = (preset == .stopwatch) ? 0.1 : 0.5
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.tick()
            }
        }
    }

    private func releaseSessionKeepAwakeIfOwned() {
        guard didActivateKeepAwakeForSession else { return }
        didActivateKeepAwakeForSession = false
        keepAwakeService?.deactivate(showToast: false)
    }

    func pause() {
        guard isRunning else { return }
        tick()
        timer?.invalidate()
        timer = nil
        isRunning = false
        isPaused = true
        translationService?.setFocusDND(false, source: .focusTimer)
        releaseSessionKeepAwakeIfOwned()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        isRunning = false
        isPaused = false
        translationService?.setFocusDND(false, source: .focusTimer)
        releaseSessionKeepAwakeIfOwned()
        elapsedSeconds = 0
        laps.removeAll()
        if preset == .stopwatch {
            totalSeconds = 0
            remainingSeconds = 0
        } else {
            let secs = preset == .custom ? TimeInterval(max(1, customMinutes) * 60) : preset.defaultDurationSeconds
            totalSeconds = secs
            remainingSeconds = secs
        }
    }

    func recordLap() {
        guard preset == .stopwatch, isRunning || elapsedSeconds > 0 else { return }
        laps.insert(elapsedSeconds, at: 0)
    }

    func finishEarlyAndLog() {
        let recordedDuration = preset == .stopwatch ? elapsedSeconds : max(0, totalSeconds - remainingSeconds)
        guard recordedDuration >= 5 else {
            stop()
            return
        }
        logCompletion(duration: recordedDuration)
        stop()
    }

    func clearHistory() {
        store.clearAll()
        refreshStats()
    }

    private func tick() {
        let now = Date()
        let dt = max(0, now.timeIntervalSince(lastTickDate ?? now))
        lastTickDate = now

        if preset == .stopwatch {
            elapsedSeconds += dt
        } else {
            remainingSeconds = max(0, remainingSeconds - dt)
            if remainingSeconds <= 0 {
                let completedDuration = totalSeconds
                stop()
                logCompletion(duration: completedDuration)
                NSSound(named: "Glass")?.play()
                ToastHUDController.shared.show(
                    message: preset.isBreak ? OmniL10n.loc("休息结束，准备开始下一轮专注！") : OmniL10n.locf("专注完成：「%@」", "\(activeLabel.isEmpty ? preset.title : activeLabel)"),
                    symbol: "checkmark.seal.fill",
                    accent: .green
                )
            }
        }
    }

    private func logCompletion(duration: TimeInterval) {
        let cleanLabel = activeLabel.trimmingCharacters(in: .whitespacesAndNewlines)
        store.append(FocusSessionRecord(
            label: cleanLabel.isEmpty ? preset.title : cleanLabel,
            durationSeconds: duration,
            completedAt: Date(),
            mode: preset
        ))
        refreshStats()
    }

    private func refreshStats() {
        sessions = store.sessions
        todayCompletedCount = store.todayCompletedCount()
        todayTotalSeconds = store.todayTotalSeconds()
    }
}
