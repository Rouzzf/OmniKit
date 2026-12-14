import AppKit
import OmniKitCore
import SwiftUI

@MainActor
final class ShortcutCheatsheetController: NSObject {
    private let appState: AppState
    private var panel: NSPanel?
    private var keyMonitor: Any?
    private var model = ShortcutCheatsheetModel()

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

    private var fetchGeneration: Int = 0

    func show() {
        let lastExternal = appState.windowManager.lastExternalApplication
        let resolvedLast = (lastExternal?.isTerminated == false) ? lastExternal : nil
        let targetApp = resolvedLast ?? NSWorkspace.shared.frontmostApplication
        let pid = targetApp?.processIdentifier ?? ProcessInfo.processInfo.processIdentifier
        let appName = targetApp?.localizedName ?? OmniL10n.loc("当前应用")

        fetchGeneration &+= 1
        let gen = fetchGeneration

        model.appName = appName
        model.appIcon = targetApp?.icon
        model.query = ""
        model.hasAccessibility = AXIsProcessTrusted()
        model.groups = []

        if panel == nil {
            let view = ShortcutCheatsheetHUDView(model: model, appState: appState) { [weak self] in
                self?.dismiss()
            }
            let p = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: 780, height: 520),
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
            p.contentViewController = NSHostingController(rootView: view)
            panel = p
        }

        guard let panel else { return }
        panel.appearance = appState.appearanceMode.nsAppearance
        if let screen = NSScreen.main ?? NSScreen.screens.first {
            let vf = screen.visibleFrame
            panel.setFrame(NSRect(x: vf.midX - 390, y: vf.midY - 260, width: 780, height: 520), display: true)
        }
        panel.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        installKeyMonitor()

        if model.hasAccessibility {
            Task { @MainActor [weak self] in
                let groups = await Task.detached(priority: .userInitiated) {
                    ShortcutCheatsheetEngine.extractMenuShortcuts(for: pid)
                }.value
                guard let self, self.fetchGeneration == gen else { return }
                self.model.groups = groups
            }
        }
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
            if event.keyCode == 53 {
                self.dismiss()
                return nil
            }
            return event
        }
    }
}

@Observable
@MainActor
private final class ShortcutCheatsheetModel {
    var appName: String = ""
    var appIcon: NSImage?
    var query: String = ""
    var hasAccessibility: Bool = false
    var groups: [AppMenuShortcutGroup] = []

    var filteredGroups: [AppMenuShortcutGroup] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return groups }
        return groups.compactMap { grp in
            let matches = grp.items.filter {
                $0.title.lowercased().contains(q)
                    || $0.shortcut.lowercased().contains(q)
                    || grp.menuTitle.lowercased().contains(q)
            }
            return matches.isEmpty ? nil : AppMenuShortcutGroup(menuTitle: grp.menuTitle, items: matches)
        }
    }
}

private struct ShortcutCheatsheetHUDView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Bindable var model: ShortcutCheatsheetModel
    let appState: AppState
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                if let icon = model.appIcon {
                    Image(nsImage: icon).resizable().frame(width: 24, height: 24)
                }
                Text(OmniL10n.locf("%@ 快捷键速查", "\(model.appName)"))
                    .font(.system(size: 14, weight: .semibold))
                OmniSearchField(placeholder: OmniL10n.loc("过滤菜单快捷键名或按键… (Esc 关闭)"), text: $model.query)
                Button {
                    onClose()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            .padding(14)

            Divider().opacity(0.5)

            if !model.hasAccessibility {
                OmniEmptyState(
                    icon: "hand.raised.fill",
                    title: OmniL10n.loc("需要「辅助功能」权限以读取应用菜单快捷键"),
                    subtitle: OmniL10n.loc("授权后可在任意软件中按下快捷键实时速查完整菜单键位")
                )
            } else if model.filteredGroups.isEmpty {
                OmniEmptyState(
                    icon: "command",
                    title: OmniL10n.loc("未读取到匹配的菜单快捷键"),
                    subtitle: OmniL10n.loc("部分跨平台自绘界面软件可能不暴露标准 macOS AX 菜单树")
                )
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 220, maximum: 260), spacing: 12, alignment: .top)], spacing: 12) {
                        ForEach(model.filteredGroups) { grp in
                            OmniCard(padding: 10) {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(grp.menuTitle)
                                        .font(.system(size: 12.5, weight: .bold))
                                        .foregroundStyle(Color.accentColor)
                                    Divider().opacity(0.4)
                                    ForEach(grp.items.prefix(24)) { item in
                                        HStack(spacing: 6) {
                                            Text(item.title)
                                                .font(.system(size: 11.5))
                                                .lineLimit(1)
                                            Spacer(minLength: 4)
                                            ShortcutBadge(text: item.shortcut)
                                        }
                                    }
                                }
                            }
                        }
                    }
                    .padding(14)
                }
            }
        }
        .background(OmniPalette.windowBackground(colorScheme))
        .preferredColorScheme(appState.appearanceMode.colorScheme)
    }
}
