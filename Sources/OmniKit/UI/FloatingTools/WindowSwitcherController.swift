import AppKit
import OmniKitCore
import SwiftUI

@MainActor
final class WindowSwitcherController: NSObject {
    private let appState: AppState
    private var panel: NSPanel?
    private var keyMonitor: Any?
    private var model = WindowSwitcherModel()

    init(appState: AppState) {
        self.appState = appState
        super.init()
    }

    func toggle() {
        if let panel, panel.isVisible {
            dismiss()
        } else {
            show()
        }
    }

    func show() {
        let ownPID = ProcessInfo.processInfo.processIdentifier
        model.allWindows = WindowSwitcherEngine.enumerateWindows(excludingPID: ownPID)
        model.query = ""
        model.selectedIndex = 0

        if panel == nil {
            let contentView = WindowSwitcherHUDView(model: model, appState: appState) { [weak self] item in
                self?.focusAndDismiss(item)
            } onClose: { [weak self] in
                self?.dismiss()
            }
            let p = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: 640, height: 420),
                styleMask: [.titled, .fullSizeContentView, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            p.titleVisibility = .hidden
            p.titlebarAppearsTransparent = true
            p.level = .floating
            p.isFloatingPanel = true
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            p.isMovableByWindowBackground = true
            p.isReleasedWhenClosed = false
            p.contentViewController = NSHostingController(rootView: contentView)
            panel = p
        }

        guard let panel else { return }
        panel.appearance = appState.appearanceMode.nsAppearance
        if let screen = NSScreen.main ?? NSScreen.screens.first {
            let vf = screen.visibleFrame
            let frame = NSRect(x: vf.midX - 320, y: vf.midY - 210, width: 640, height: 420)
            panel.setFrame(frame, display: true)
        }
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        installKeyMonitor()
    }

    func dismiss() {
        panel?.orderOut(nil)
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
    }

    private func installKeyMonitor() {
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let panel = self.panel, panel.isVisible, event.window === panel else {
                return event
            }
            switch event.keyCode {
            case 53: // Esc
                self.dismiss()
                return nil
            case 125, 48: // Down or Tab
                self.model.moveSelection(delta: 1)
                return nil
            case 126: // Up
                self.model.moveSelection(delta: -1)
                return nil
            case 36, 76: // Return or Numpad Enter
                if let item = self.model.selectedItem {
                    self.focusAndDismiss(item)
                }
                return nil
            default:
                return event
            }
        }
    }

    private func focusAndDismiss(_ item: SwitchableWindowItem) {
        dismiss()
        if let running = NSRunningApplication(processIdentifier: item.pid) {
            running.activate(options: [.activateAllWindows])
        }
        let appElem = AXUIElementCreateApplication(item.pid)
        var windowsRef: CFTypeRef?
        if AXUIElementCopyAttributeValue(appElem, kAXWindowsAttribute as CFString, &windowsRef) == .success,
           let axWindows = windowsRef as? [AXUIElement] {
            for win in axWindows {
                var titleRef: CFTypeRef?
                AXUIElementCopyAttributeValue(win, kAXTitleAttribute as CFString, &titleRef)
                let title = (titleRef as? String) ?? ""
                if title == item.windowTitle || axWindows.count == 1 {
                    AXUIElementPerformAction(win, kAXRaiseAction as CFString)
                    break
                }
            }
        }
    }
}

@Observable
@MainActor
private final class WindowSwitcherModel {
    var allWindows: [SwitchableWindowItem] = []
    var query: String = "" {
        didSet { selectedIndex = 0 }
    }
    var selectedIndex: Int = 0

    var filtered: [SwitchableWindowItem] {
        WindowSwitcherEngine.filterWindows(allWindows, query: query)
    }

    var selectedItem: SwitchableWindowItem? {
        let items = filtered
        guard !items.isEmpty else { return nil }
        return items[min(max(0, selectedIndex), items.count - 1)]
    }

    func moveSelection(delta: Int) {
        let count = filtered.count
        guard count > 0 else { return }
        selectedIndex = (selectedIndex + delta + count) % count
    }
}

private struct WindowSwitcherHUDView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Bindable var model: WindowSwitcherModel
    let appState: AppState
    let onSelect: (SwitchableWindowItem) -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "rectangle.stack")
                    .foregroundStyle(Color.accentColor)
                OmniSearchField(placeholder: OmniL10n.loc("搜索打开的应用与窗口标题（↑↓ 选择，↩ 切换，Esc 退出）…"), text: $model.query)
                OmniBadge(text: OmniL10n.locf("%@ 窗口", "\(model.filtered.count)"), color: .secondary)
            }
            .padding(14)

            Divider().opacity(0.5)

            if model.filtered.isEmpty {
                OmniEmptyState(
                    icon: "macwindow",
                    title: OmniL10n.loc("未找到匹配的运行窗口"),
                    subtitle: OmniL10n.loc("按 Esc 关闭切换器")
                )
            } else {
                ScrollView {
                    VStack(spacing: 6) {
                        ForEach(Array(model.filtered.enumerated()), id: \.element.id) { idx, item in
                            let selected = idx == model.selectedIndex
                            Button {
                                onSelect(item)
                            } label: {
                                HStack(spacing: 10) {
                                    if let icon = NSRunningApplication(processIdentifier: item.pid)?.icon {
                                        Image(nsImage: icon)
                                            .resizable()
                                            .frame(width: 24, height: 24)
                                    } else {
                                        Image(systemName: "macwindow")
                                            .frame(width: 24, height: 24)
                                    }

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.windowTitle)
                                            .font(.system(size: 13, weight: selected ? .semibold : .medium))
                                            .lineLimit(1)
                                        Text(item.appName)
                                            .font(OmniFont.caption)
                                            .foregroundStyle(.secondary)
                                    }

                                    Spacer()

                                    Text("\(item.width)×\(item.height)")
                                        .font(.system(size: 10.5, design: .monospaced))
                                        .foregroundStyle(.tertiary)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 8)
                                .background(
                                    RoundedRectangle(cornerRadius: 8)
                                        .fill(selected ? Color.accentColor.opacity(0.18) : OmniPalette.subtleSurface(colorScheme))
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8)
                                        .strokeBorder(selected ? Color.accentColor.opacity(0.6) : Color.clear, lineWidth: 1)
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(12)
                }
            }
        }
        .background(OmniPalette.windowBackground(colorScheme))
        .preferredColorScheme(appState.appearanceMode.colorScheme)
    }
}
