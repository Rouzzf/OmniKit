import AppKit
import Carbon.HIToolbox
import Observation
import SwiftUI
import OmniKitCore

private struct KeystrokeToken: Identifiable, Equatable {
    let id = UUID()
    let text: String
    let timestamp: Date
}

@Observable
@MainActor
final class KeystrokeHUDController {
    private(set) var isEnabled: Bool = false
    fileprivate private(set) var tokens: [KeystrokeToken] = []

    @ObservationIgnored private var panel: NSPanel?
    @ObservationIgnored private var globalMonitor: Any?
    @ObservationIgnored private var localMonitor: Any?
    @ObservationIgnored private var hideTimer: Timer?
    @ObservationIgnored weak var preferredScreen: NSScreen?

    var panelWindowID: CGWindowID? {
        guard let panel, panel.isVisible else { return nil }
        return CGWindowID(panel.windowNumber)
    }

    func toggle() {
        setEnabled(!isEnabled)
    }

    func setEnabled(_ enabled: Bool, showToast: Bool = true) {
        if enabled == isEnabled { return }
        isEnabled = enabled
        if enabled {
            installMonitors()
            if showToast {
                ToastHUDController.shared.show(message: OmniL10n.loc("已开启屏幕按键回显 (KeyCastr)"), symbol: "keyboard.badge.eye", accent: .cyan)
            }
        } else {
            removeMonitors()
            hidePanel()
            if showToast {
                ToastHUDController.shared.show(message: OmniL10n.loc("已关闭屏幕按键回显"), symbol: "keyboard", accent: .secondary)
            }
        }
    }

    func shutdown() {
        removeMonitors()
        hidePanel()
        isEnabled = false
    }

    private func installMonitors() {
        removeMonitors()
        globalMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            Task { @MainActor [weak self] in
                self?.record(event: event)
            }
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            Task { @MainActor [weak self] in
                self?.record(event: event)
            }
            return event
        }
    }

    private func removeMonitors() {
        if let globalMonitor {
            NSEvent.removeMonitor(globalMonitor)
            self.globalMonitor = nil
        }
        if let localMonitor {
            NSEvent.removeMonitor(localMonitor)
            self.localMonitor = nil
        }
        hideTimer?.invalidate()
        hideTimer = nil
    }

    private func record(event: NSEvent) {
        guard isEnabled, !event.isARepeat else { return }
        guard let label = formatKeyEvent(event) else { return }

        tokens.append(KeystrokeToken(text: label, timestamp: Date()))
        if tokens.count > 4 {
            tokens.removeFirst(tokens.count - 4)
        }
        presentOrUpdatePanel()

        hideTimer?.invalidate()
        hideTimer = Timer.scheduledTimer(withTimeInterval: 1.8, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.tokens.removeAll()
                self?.hidePanel()
            }
        }
    }

    private func formatKeyEvent(_ event: NSEvent) -> String? {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        var mods = ""
        if flags.contains(.control) { mods += "⌃" }
        if flags.contains(.option) { mods += "⌥" }
        if flags.contains(.shift) { mods += "⇧" }
        if flags.contains(.command) { mods += "⌘" }

        let keyName: String
        switch Int(event.keyCode) {
        case kVK_Space: keyName = "␣"
        case kVK_Return: keyName = "↩"
        case kVK_Tab: keyName = "⇥"
        case kVK_Delete: keyName = "⌫"
        case kVK_Escape: keyName = "Esc"
        case kVK_LeftArrow: keyName = "←"
        case kVK_RightArrow: keyName = "→"
        case kVK_UpArrow: keyName = "↑"
        case kVK_DownArrow: keyName = "↓"
        default:
            let ch = event.charactersIgnoringModifiers?.uppercased() ?? ""
            if ch.isEmpty || ch.unicodeScalars.first.map({ $0.value < 0x20 }) == true {
                return mods.isEmpty ? nil : mods
            }
            keyName = ch
        }

        // Only echo shortcuts, special keys, or when modifiers are held so regular typing stays readable cleanly
        let isSpecialKey = mods.isEmpty == false || keyName.count > 1 || ["␣", "↩", "⇥", "⌫", "←", "→", "↑", "↓"].contains(keyName)
        return isSpecialKey ? "\(mods)\(keyName)" : "\(keyName)"
    }

    private func presentOrUpdatePanel() {
        guard let screen = preferredScreen ?? NSScreen.main ?? NSScreen.screens.first else { return }
        if panel == nil {
            let p = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: 420, height: 64),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            p.level = .statusBar
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = false
            p.ignoresMouseEvents = true
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
            p.isReleasedWhenClosed = false
            p.contentViewController = NSHostingController(rootView: KeystrokeHUDView(controller: self))
            panel = p
        }

        guard let panel else { return }
        let vf = screen.visibleFrame
        let size = NSSize(width: 440, height: 68)
        let origin = NSPoint(x: vf.midX - size.width / 2, y: vf.minY + 34)
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
        panel.orderFrontRegardless()
    }

    private func hidePanel() {
        panel?.orderOut(nil)
    }
}

private struct KeystrokeHUDView: View {
    let controller: KeystrokeHUDController

    var body: some View {
        HStack(spacing: 8) {
            ForEach(controller.tokens) { tok in
                Text(tok.text)
                    .font(.system(size: 16, weight: .bold, design: .monospaced))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color.black.opacity(0.82))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.22), lineWidth: 1)
                    )
                    .shadow(color: .black.opacity(0.25), radius: 8, y: 4)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.clear)
    }
}
