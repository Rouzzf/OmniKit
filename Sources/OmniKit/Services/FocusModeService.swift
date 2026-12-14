import AppKit
import Foundation
import Observation
import OmniKitCore
import SwiftUI

/// One-click distraction-free Focus Mode coordinator (desktop icons, menu bar collapse, translation overlay DND, optional timer).
/// Captures exact prior user state on entry and restores it cleanly on exit or termination.
@Observable
@MainActor
final class FocusModeService {
    private enum Keys {
        static let hideDesktopIcons = "omnikit.focusMode.hideDesktopIcons"
        static let collapseMenuBar = "omnikit.focusMode.collapseMenuBar"
        static let pauseTranslation = "omnikit.focusMode.pauseTranslation"
        static let startFocusTimer = "omnikit.focusMode.startFocusTimer"
        static let pendingDesktopRestore = "omnikit.focusMode.pendingDesktopRestore"
    }

    private(set) var isActive: Bool = false

    var hideDesktopIcons: Bool {
        didSet { UserDefaults.standard.set(hideDesktopIcons, forKey: Keys.hideDesktopIcons) }
    }
    var collapseMenuBar: Bool {
        didSet { UserDefaults.standard.set(collapseMenuBar, forKey: Keys.collapseMenuBar) }
    }
    var pauseTranslationOverlays: Bool {
        didSet { UserDefaults.standard.set(pauseTranslationOverlays, forKey: Keys.pauseTranslation) }
    }
    var startFocusTimer: Bool {
        didSet { UserDefaults.standard.set(startFocusTimer, forKey: Keys.startFocusTimer) }
    }

    @ObservationIgnored private let desktopQueue = DispatchQueue(label: "com.omnikit.focusMode.desktop", qos: .userInitiated)
    @ObservationIgnored private var sessionGeneration: Int = 0
    @ObservationIgnored private var desiredDesktopHidden = false
    @ObservationIgnored private var didHideDesktopIcons = false
    @ObservationIgnored private var priorMenuBarCollapsed = false
    @ObservationIgnored private var didModifyMenuBar = false
    @ObservationIgnored private var didPauseTranslation = false
    @ObservationIgnored private var didStartTimer = false

    init() {
        let d = UserDefaults.standard
        self.hideDesktopIcons = d.object(forKey: Keys.hideDesktopIcons) as? Bool ?? false
        self.collapseMenuBar = d.object(forKey: Keys.collapseMenuBar) as? Bool ?? true
        self.pauseTranslationOverlays = d.object(forKey: Keys.pauseTranslation) as? Bool ?? true
        self.startFocusTimer = d.object(forKey: Keys.startFocusTimer) as? Bool ?? false
    }

    /// Restores desktop icons if a previous Focus Mode session terminated uncleanly (crash / force-quit).
    func cleanupOrphanedStateIfNeeded() {
        guard UserDefaults.standard.bool(forKey: Keys.pendingDesktopRestore) else { return }
        desktopQueue.async {
            if !Self.readCreateDesktopSetting() {
                Self.performCreateDesktopUpdate(visible: true)
            }
            UserDefaults.standard.removeObject(forKey: Keys.pendingDesktopRestore)
        }
    }

    func toggle(appState: AppState) {
        if isActive {
            exit(appState: appState)
        } else {
            enter(appState: appState)
        }
    }

    func enter(appState: AppState) {
        guard !isActive else { return }
        isActive = true
        sessionGeneration &+= 1
        let gen = sessionGeneration
        desiredDesktopHidden = hideDesktopIcons
        didHideDesktopIcons = false

        if hideDesktopIcons {
            let ownedPending = UserDefaults.standard.bool(forKey: Keys.pendingDesktopRestore)
            desktopQueue.async { [weak self] in
                guard ownedPending || Self.readCreateDesktopSetting() else { return }
                UserDefaults.standard.set(true, forKey: Keys.pendingDesktopRestore)
                Self.performCreateDesktopUpdate(visible: false)
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if self.desiredDesktopHidden && self.isActive && self.sessionGeneration == gen {
                        self.didHideDesktopIcons = true
                    } else if !self.desiredDesktopHidden {
                        self.desktopQueue.async {
                            Self.performCreateDesktopUpdate(visible: true)
                            UserDefaults.standard.removeObject(forKey: Keys.pendingDesktopRestore)
                        }
                    }
                }
            }
        }

        if collapseMenuBar && appState.enableMenuBarCollapse {
            priorMenuBarCollapsed = appState.isMenuBarCollapsedProvider?() ?? false
            didModifyMenuBar = true
            appState.onSetMenuBarCollapsed?(true)
        } else {
            didModifyMenuBar = false
        }

        if pauseTranslationOverlays {
            didPauseTranslation = true
            appState.translationService.setFocusDND(true, source: .focusMode)
        } else {
            didPauseTranslation = false
        }

        if startFocusTimer
            && appState.isEnabled(.focusTimer)
            && !appState.focusTimerService.isRunning
            && !appState.focusTimerService.isPaused {
            appState.focusTimerService.startCountdown(minutes: 25)
            didStartTimer = true
        } else {
            didStartTimer = false
        }

        OmniHaptics.alignment()
        var activeEffects: [String] = []
        if hideDesktopIcons { activeEffects.append(OmniL10n.loc("桌面图标已隐藏")) }
        if didModifyMenuBar { activeEffects.append(OmniL10n.loc("菜单栏已收起")) }
        if didPauseTranslation { activeEffects.append(OmniL10n.loc("翻译浮窗已暂停")) }
        if didStartTimer { activeEffects.append(OmniL10n.loc("番茄钟已开始")) }
        let msg = activeEffects.isEmpty
            ? OmniL10n.loc("已进入专注模式")
            : OmniL10n.locf("已进入专注模式（%@）", activeEffects.joined(separator: " · "))
        ToastHUDController.shared.show(
            message: msg,
            symbol: "moon.stars.fill",
            accent: .indigo
        )
    }

    func exit(appState: AppState, showToast: Bool = true) {
        guard isActive else { return }
        isActive = false
        sessionGeneration &+= 1
        desiredDesktopHidden = false

        if didHideDesktopIcons || UserDefaults.standard.bool(forKey: Keys.pendingDesktopRestore) {
            didHideDesktopIcons = false
            desktopQueue.async {
                Self.performCreateDesktopUpdate(visible: true)
                UserDefaults.standard.removeObject(forKey: Keys.pendingDesktopRestore)
            }
        }

        if didModifyMenuBar {
            didModifyMenuBar = false
            if appState.enableMenuBarCollapse {
                appState.onSetMenuBarCollapsed?(priorMenuBarCollapsed)
            }
        }

        if didPauseTranslation {
            didPauseTranslation = false
            appState.translationService.setFocusDND(false, source: .focusMode)
        }

        if didStartTimer {
            didStartTimer = false
            if appState.focusTimerService.isRunning {
                appState.focusTimerService.pause()
            }
        }

        if showToast {
            OmniHaptics.alignment()
            ToastHUDController.shared.show(
                message: OmniL10n.loc("已退出专注模式并恢复工作区状态"),
                symbol: "sun.max.fill",
                accent: .green
            )
        }
    }

    func shutdown(appState: AppState) {
        desiredDesktopHidden = false
        sessionGeneration &+= 1
        let needsDesktopRestore = didHideDesktopIcons || UserDefaults.standard.bool(forKey: Keys.pendingDesktopRestore)
        if needsDesktopRestore {
            didHideDesktopIcons = false
            desktopQueue.sync {
                Self.performCreateDesktopUpdate(visible: true)
                UserDefaults.standard.removeObject(forKey: Keys.pendingDesktopRestore)
            }
        }
        guard isActive else { return }
        exit(appState: appState, showToast: false)
    }

    nonisolated private static func readCreateDesktopSetting() -> Bool {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
        proc.arguments = ["read", "com.apple.finder", "CreateDesktop"]
        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        proc.standardOutput = stdoutPipe
        proc.standardError = stderrPipe
        guard (try? proc.run()) != nil else { return true }
        var stderrData = Data()
        let group = DispatchGroup()
        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            stderrData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }
        let stdoutData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
        group.wait()
        proc.waitUntilExit()
        _ = stderrData
        if proc.terminationStatus != 0 {
            return true // macOS default when key unset
        }
        let val = (String(data: stdoutData, encoding: .utf8) ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return val != "0" && val != "false"
    }

    nonisolated private static func performCreateDesktopUpdate(visible: Bool) {
        let writeProc = Process()
        writeProc.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
        writeProc.arguments = ["write", "com.apple.finder", "CreateDesktop", "-bool", visible ? "true" : "false"]
        writeProc.standardOutput = FileHandle.nullDevice
        writeProc.standardError = FileHandle.nullDevice
        if (try? writeProc.run()) != nil {
            writeProc.waitUntilExit()
        }

        let killProc = Process()
        killProc.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        killProc.arguments = ["Finder"]
        killProc.standardOutput = FileHandle.nullDevice
        killProc.standardError = FileHandle.nullDevice
        if (try? killProc.run()) != nil {
            killProc.waitUntilExit()
        }
    }
}
