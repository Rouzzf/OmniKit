import AppKit
import OmniKitCore
import SwiftUI

@Observable
@MainActor
final class ClipboardPickerState {
    var query: String = ""
    var selectedFilter: FilterOption = .all
    var selectedIndex: Int = 0
    var focusToken: Int = 0

    enum FilterOption: String, CaseIterable, Identifiable {
        case all = "全部"
        case text = "文本"
        case url = "链接"
        case color = "颜色"
        case image = "图片"
        case file = "文件"
        case pinned = "置顶"

        var id: String { rawValue }
        var localizedTitle: String { OmniL10n.loc(rawValue) }
    }
}

@MainActor
final class ClipboardPickerController: NSObject, NSWindowDelegate {
    private let appState: AppState
    private let state = ClipboardPickerState()
    private var panel: NSPanel?
    private var keyMonitor: Any?
    private var previousExternalApp: NSRunningApplication?

    init(appState: AppState) {
        self.appState = appState
        super.init()
    }

    func toggle() {
        if let panel, panel.isVisible {
            hide()
        } else {
            show()
        }
    }

    func show() {
        if let front = NSWorkspace.shared.frontmostApplication,
           front.bundleIdentifier != Bundle.main.bundleIdentifier {
            previousExternalApp = front
        } else if let ext = appState.windowManager.lastExternalApplication, !ext.isTerminated {
            previousExternalApp = ext
        } else {
            previousExternalApp = nil
        }

        state.query = ""
        state.selectedIndex = 0
        state.focusToken &+= 1
        let p = ensurePanel()
        p.appearance = appState.appearanceMode.nsAppearance
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main {
            let vf = screen.visibleFrame
            let x = vf.midX - 300
            let y = vf.midY - 220
            let targetFrame = NSRect(x: x, y: y, width: 600, height: 440)
            let reducedMotion = OmniMotion.isReducedMotionEnabled
            p.setFrame(reducedMotion ? targetFrame : targetFrame.offsetBy(dx: 0, dy: -8), display: true)
            p.alphaValue = 0
            NSApp.activate(ignoringOtherApps: true)
            p.makeKeyAndOrderFront(nil)
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = reducedMotion ? 0.12 : 0.15
                ctx.timingFunction = OmniMotion.appleEaseOut
                ctx.allowsImplicitAnimation = true
                p.animator().alphaValue = 1
                if !reducedMotion {
                    p.animator().setFrame(targetFrame, display: true)
                }
            }
        } else {
            NSApp.activate(ignoringOtherApps: true)
            p.makeKeyAndOrderFront(nil)
        }
        installKeyMonitor()
    }

    func hide(restoreFocus: Bool = true) {
        removeKeyMonitor()
        panel?.orderOut(nil)
        if restoreFocus,
           NSWorkspace.shared.frontmostApplication?.bundleIdentifier == Bundle.main.bundleIdentifier,
           let prev = previousExternalApp,
           !prev.isTerminated {
            prev.activate(options: [])
        }
        previousExternalApp = nil
    }

    func windowDidResignKey(_ notification: Notification) {
        hide(restoreFocus: false)
    }

    private func filteredItems() -> [ClipboardItem] {
        switch state.selectedFilter {
        case .all:
            return appState.clipboardService.filtered(query: state.query)
        case .text:
            return appState.clipboardService.filtered(query: state.query).filter { $0.kind == .text || $0.kind == .richText }
        case .url:
            return appState.clipboardService.filtered(query: state.query, kind: .url)
        case .color:
            return appState.clipboardService.filtered(query: state.query, kind: .color)
        case .image:
            return appState.clipboardService.filtered(query: state.query, kind: .image)
        case .file:
            return appState.clipboardService.filtered(query: state.query, kind: .file)
        case .pinned:
            return appState.clipboardService.filtered(query: state.query, pinnedOnly: true)
        }
    }

    private func ensurePanel() -> NSPanel {
        if let panel { return panel }

        let view = ClipboardPickerView(
            appState: appState,
            state: state,
            onPaste: { [weak self] item in
                guard let self else { return }
                let targetApp = self.previousExternalApp ?? self.appState.windowManager.lastExternalApplication
                self.hide(restoreFocus: false)
                self.appState.clipboardService.copyToPasteboard(item, autoPaste: true, targetApp: targetApp)
            },
            onPastePlain: { [weak self] item in
                guard let self else { return }
                let targetApp = self.previousExternalApp ?? self.appState.windowManager.lastExternalApplication
                self.hide(restoreFocus: false)
                if let plain = item.text ?? item.hexColor {
                    self.appState.clipboardService.copyAndAutoPastePlainText(plain, targetApp: targetApp)
                }
            },
            onClose: { [weak self] in
                self?.hide(restoreFocus: false)
            }
        )

        let p = KeyablePanel(
            contentRect: NSRect(x: 0, y: 0, width: 600, height: 440),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.level = .floating
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.collectionBehavior = [.canJoinAllSpaces, .transient, .fullScreenAuxiliary]
        p.delegate = self
        p.contentView = NSHostingView(rootView: view)
        panel = p
        return p
    }

    private func installKeyMonitor() {
        removeKeyMonitor()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let panel = self.panel, panel.isVisible else { return event }
            if let textInput = panel.firstResponder as? NSTextInputClient, textInput.hasMarkedText() {
                return event
            }
            let list = self.filteredItems()
            if self.state.selectedIndex >= list.count {
                self.state.selectedIndex = max(0, list.count - 1)
            }

            if event.modifierFlags.contains(.command),
               let chars = event.charactersIgnoringModifiers?.lowercased() {
                if let digit = Int(chars), digit >= 1 && digit <= 9 {
                    let targetIdx = digit - 1
                    if targetIdx < list.count {
                        let chosen = list[targetIdx]
                        let targetApp = self.previousExternalApp ?? self.appState.windowManager.lastExternalApplication
                        self.hide(restoreFocus: false)
                        self.appState.clipboardService.copyToPasteboard(chosen, autoPaste: true, targetApp: targetApp)
                        return nil
                    }
                }
                if self.state.selectedIndex < list.count {
                    let chosen = list[self.state.selectedIndex]
                    switch chars {
                    case "p":
                        self.appState.clipboardService.togglePin(id: chosen.id)
                        return nil
                    case "c":
                        if let tv = panel.firstResponder as? NSTextView, tv.selectedRange().length > 0 {
                            return event
                        }
                        self.appState.clipboardService.copyToPasteboard(chosen, autoPaste: false)
                        return nil
                    case "i":
                        if self.appState.isAIReady {
                            self.openChosenInAI(chosen)
                            return nil
                        }
                    default:
                        break
                    }
                }
            }

            if event.modifierFlags.contains(.option), event.keyCode == 51, self.state.selectedIndex < list.count {
                let chosen = list[self.state.selectedIndex]
                self.appState.clipboardService.delete(id: chosen.id)
                return nil
            }

            switch event.keyCode {
            case 48: // Tab / Shift+Tab switches filter categories
                let all = ClipboardPickerState.FilterOption.allCases
                if let curIdx = all.firstIndex(of: self.state.selectedFilter) {
                    let delta = event.modifierFlags.contains(.shift) ? -1 : 1
                    let nextIdx = (curIdx + delta + all.count) % all.count
                    self.state.selectedFilter = all[nextIdx]
                    self.state.selectedIndex = 0
                }
                return nil
            case 53: // Esc
                self.hide()
                return nil
            case 125: // Down
                if !list.isEmpty {
                    self.state.selectedIndex = (self.state.selectedIndex + 1) % list.count
                }
                return nil
            case 126: // Up
                if !list.isEmpty {
                    self.state.selectedIndex = (self.state.selectedIndex - 1 + list.count) % list.count
                }
                return nil
            case 36, 76: // Return or Numpad Enter (Shift+Return pastes as plain text)
                if self.state.selectedIndex < list.count {
                    let chosen = list[self.state.selectedIndex]
                    let targetApp = self.previousExternalApp ?? self.appState.windowManager.lastExternalApplication
                    let plainMode = event.modifierFlags.contains(.shift)
                    self.hide(restoreFocus: false)
                    if plainMode, let plain = chosen.text ?? chosen.hexColor {
                        self.appState.clipboardService.copyAndAutoPastePlainText(plain, targetApp: targetApp)
                    } else {
                        self.appState.clipboardService.copyToPasteboard(chosen, autoPaste: true, targetApp: targetApp)
                    }
                    return nil
                }
                return event
            default:
                return event
            }
        }
    }

    private func removeKeyMonitor() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
    }

    private func openChosenInAI(_ chosen: ClipboardItem) {
        if chosen.kind == .image, let url = appState.clipboardService.imageURL(for: chosen) {
            hide()
            Task.detached(priority: .userInitiated) {
                guard let data = try? Data(contentsOf: url) else { return }
                await MainActor.run {
                    guard let nsImg = NSImage(data: data),
                          let cg = nsImg.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
                    self.appState.aiService.cancelCurrentRun()
                    self.appState.aiService.archiveCurrentConversationIfNeeded()
                    self.appState.openAIAssistant(action: .ask, initialInput: "", autoRun: false)
                    self.appState.aiService.attachImage(cgImage: cg)
                }
            }
        } else if let txt = chosen.text, !txt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            hide()
            let isTrace = ClipboardIntentDetector.looksLikeErrorOrStackTrace(txt)
            appState.openAIAssistant(action: isTrace ? .explainError : .ask, initialInput: txt, autoRun: isTrace)
        }
    }
}
