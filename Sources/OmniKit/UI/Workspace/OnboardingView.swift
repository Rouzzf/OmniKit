import AppKit
import OmniKitCore
import SwiftUI

@MainActor
final class OnboardingWindowController: NSObject, NSWindowDelegate {
    private let appState: AppState
    private var window: NSWindow?

    init(appState: AppState) {
        self.appState = appState
        super.init()
    }

    func show() {
        if let window {
            window.appearance = appState.appearanceMode.nsAppearance
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }

        let view = OnboardingView(appState: appState) { [weak self] in
            self?.dismiss()
        }
        let win = StandaloneToolWindow(
            contentRect: NSRect(x: 0, y: 0, width: 720, height: 560),
            styleMask: [.titled, .closable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        win.titleVisibility = .hidden
        win.titlebarAppearsTransparent = true
        win.isMovableByWindowBackground = true
        win.isReleasedWhenClosed = false
        win.appearance = appState.appearanceMode.nsAppearance
        win.delegate = self
        win.contentViewController = NSHostingController(rootView: view)
        win.center()
        win.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        window = win
    }

    func syncAppearance(_ mode: AppAppearanceMode) {
        window?.appearance = mode.nsAppearance
    }

    func dismiss() {
        appState.hasCompletedOnboarding = true
        window?.close()
        window = nil
    }

    func windowWillClose(_ notification: Notification) {
        appState.hasCompletedOnboarding = true
        window = nil
    }
}

struct OnboardingView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Bindable var appState: AppState
    let onComplete: () -> Void

    @State private var step = 0 // 0: 场景角色预设, 1: 权限体检与高频入口
    @State private var selectedPreset: RolePresetKind = .allInOne

    private var lang: AppLanguage { appState.appLanguage }

    var body: some View {
        VStack(spacing: 0) {
            // Top-right Language Switch + Hero Banner
            ZStack(alignment: .topTrailing) {
                VStack(spacing: 9) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(LinearGradient(colors: [Color(hex: "#3B82F6"), Color(hex: "#6366F1")], startPoint: .topLeading, endPoint: .bottomTrailing))
                            .frame(width: 52, height: 52)
                        Image(systemName: "square.grid.2x2.fill")
                            .font(.system(size: 23, weight: .semibold))
                            .foregroundStyle(.white)
                    }

                    Text(step == 0
                         ? OmniL10n.tr("欢迎使用 OmniKit", "Welcome to OmniKit", lang: lang)
                         : OmniL10n.tr("3 个高频入口与系统权限体检", "Essential Shortcuts & Permissions", lang: lang))
                        .font(.system(size: 21, weight: .bold))

                    Text(step == 0
                         ? OmniL10n.tr("挑选最贴合你工作流的角色预设（随时可在「设置」自由开关全部 56 项能力）",
                                       "Pick a role preset tailored to your workflow (toggle all 56 tools anytime in Settings).",
                                       lang: lang)
                         : OmniL10n.tr("已配置「\(OmniL10n.presetTitle(selectedPreset, lang: lang))」托盘面板，点击下方授权即可开箱即用",
                                       "Configured「\(OmniL10n.presetTitle(selectedPreset, lang: lang))」preset. Grant optional permissions below.",
                                       lang: lang))
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 26)
                .padding(.bottom, 18)
                .padding(.horizontal, 28)

                OmniSegmentedControl(
                    options: [(AppLanguage.zhHans, "中文"), (AppLanguage.en, "EN")],
                    selection: Binding(
                        get: { OmniL10n.resolvedLanguage(for: appState.appLanguage) },
                        set: { appState.appLanguage = $0 }
                    )
                )
                .padding(.top, 14)
                .padding(.trailing, 18)
            }

            Divider().opacity(0.45)

            if step == 0 {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    ForEach(RolePresetKind.allCases) { kind in
                        let spec = RolePresetEngine.spec(for: kind)
                        let selected = selectedPreset == kind
                        Button {
                            selectedPreset = kind
                        } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack(spacing: 8) {
                                    ZStack {
                                        RoundedRectangle(cornerRadius: 8)
                                            .fill(Color(hex: kind.accentHex).opacity(0.18))
                                            .frame(width: 30, height: 30)
                                        Image(systemName: kind.sfSymbol)
                                            .font(.system(size: 14, weight: .semibold))
                                            .foregroundStyle(Color(hex: kind.accentHex))
                                    }
                                    Text(OmniL10n.presetTitle(kind, lang: lang))
                                        .font(.system(size: 14.5, weight: .semibold))
                                    Spacer()
                                    OmniBadge(
                                        text: OmniL10n.tr("\(spec.enabledModules.count) 模块", "\(spec.enabledModules.count) modules", lang: lang),
                                        color: Color(hex: kind.accentHex)
                                    )
                                }

                                Text(OmniL10n.presetTagline(kind, lang: lang))
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .padding(14)
                            .background(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(selected ? Color(hex: kind.accentHex).opacity(0.12) : OmniPalette.subtleSurface(colorScheme))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(selected ? Color(hex: kind.accentHex) : OmniPalette.borderColor(colorScheme), lineWidth: selected ? 1.5 : 0.75)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(22)
            } else {
                ScrollView {
                    VStack(spacing: 10) {
                        quickTipCard(
                            icon: "magnifyingglass",
                            accent: "#3B82F6",
                            shortcut: appState.hotkeyManager.displayLabel(for: .commandPalette),
                            title: OmniL10n.tr("智能命令面板（带常用记忆）", "Command Palette (with Frecency)", lang: lang),
                            detail: OmniL10n.tr("搜索工具、本地应用/文件、算式计算与剪贴板意图，越用排位越精准",
                                                "Search apps, files, tools, calculations & clipboard intents with adaptive ranking.",
                                                lang: lang)
                        )
                        quickTipCard(
                            icon: "camera.viewfinder",
                            accent: "#EC4899",
                            shortcut: appState.hotkeyManager.displayLabel(for: .screenshotInteractive),
                            title: OmniL10n.tr("截图 · 录屏内录 · 悬停翻译", "Screenshot, MP4 Recorder & Translate", lang: lang),
                            detail: OmniL10n.tr("框选冻结桌面贴图、MP4 系统声音录制、⌥D/悬停即时翻译",
                                                "Pin screenshots, stream MP4/GIF with system audio, or translate on hover.",
                                                lang: lang)
                        )
                        quickTipCard(
                            icon: "menubar.rectangle",
                            accent: "#10B981",
                            shortcut: OmniL10n.tr("顶部状态栏", "Menu Bar", lang: lang),
                            title: OmniL10n.tr("双行遥测 · 日历议程 · 8 宫格", "Live Telemetry, Calendar & Bento Grid", lang: lang),
                            detail: OmniL10n.tr("支持农历节日与一键入会、CPU/GPU/网速遥测，点击右下「重新打开引导」可随时调整",
                                                "Lunar calendar & 1-click meeting join alongside CPU/GPU/Network sensors.",
                                                lang: lang)
                        )

                        OmniCard(padding: 12) {
                            VStack(alignment: .leading, spacing: 8) {
                                HStack {
                                    Text(OmniL10n.tr("核心系统权限快速授权（按需开启）", "Permissions Checklist (Optional, on-demand)", lang: lang))
                                        .font(.system(size: 12.5, weight: .semibold))
                                    Spacer()
                                    Button(OmniL10n.tr("刷新状态", "Refresh", lang: lang)) {
                                        appState.permissionManager.refresh()
                                    }
                                    .buttonStyle(.plain)
                                    .font(.system(size: 11))
                                    .foregroundStyle(Color.accentColor)
                                }

                                HStack(spacing: 8) {
                                    ForEach(SystemPermission.allCases, id: \.self) { perm in
                                        let granted = appState.permissionManager.isGranted(perm)
                                        HStack(spacing: 6) {
                                            Image(systemName: granted ? "checkmark.circle.fill" : "exclamationmark.circle")
                                                .foregroundStyle(granted ? .green : .orange)
                                            Text(OmniL10n.permissionTitle(perm, lang: lang))
                                                .font(.system(size: 11.5, weight: .medium))
                                                .lineLimit(1)
                                            Spacer(minLength: 4)
                                            if !granted {
                                                Button(OmniL10n.tr("授权", "Grant", lang: lang)) {
                                                    appState.permissionManager.request(perm)
                                                }
                                                .buttonStyle(.bordered)
                                                .controlSize(.mini)
                                            }
                                        }
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 6)
                                        .frame(maxWidth: .infinity)
                                        .background(RoundedRectangle(cornerRadius: 8).fill(OmniPalette.subtleSurface(colorScheme)))
                                    }
                                }
                            }
                        }
                    }
                    .padding(.horizontal, 22)
                    .padding(.vertical, 14)
                }
            }

            Spacer(minLength: 0)
            Divider().opacity(0.45)

            HStack {
                if step == 1 {
                    OmniActionButton(title: OmniL10n.tr("上一步", "Back", lang: lang), role: .secondary) { step = 0 }
                } else {
                    Button(OmniL10n.tr("跳过引导", "Skip", lang: lang)) {
                        appState.hasCompletedOnboarding = true
                        onComplete()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 12.5))
                    .foregroundStyle(.secondary)
                }

                Spacer()

                if step == 0 {
                    OmniActionButton(
                        title: OmniL10n.tr("应用「\(OmniL10n.presetTitle(selectedPreset, lang: lang))」并继续",
                                           "Apply \"\(OmniL10n.presetTitle(selectedPreset, lang: lang))\" & Continue",
                                           lang: lang),
                        systemImage: "arrow.right",
                        role: .primary
                    ) {
                        appState.applyRolePreset(selectedPreset)
                        step = 1
                    }
                } else {
                    OmniActionButton(title: OmniL10n.tr("开始使用 OmniKit", "Get Started", lang: lang), systemImage: "checkmark.circle.fill", role: .primary) {
                        appState.hasCompletedOnboarding = true
                        onComplete()
                    }
                }
            }
            .padding(16)
        }
        .frame(width: 720, height: 560)
        .background(OmniPalette.windowBackground(colorScheme))
        .preferredColorScheme(appState.appearanceMode.colorScheme)
    }

    private func quickTipCard(icon: String, accent: String, shortcut: String, title: String, detail: String) -> some View {
        OmniCard(padding: 12) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9)
                        .fill(Color(hex: accent).opacity(0.16))
                        .frame(width: 34, height: 34)
                    Image(systemName: icon)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(Color(hex: accent))
                }

                VStack(alignment: .leading, spacing: 2.5) {
                    HStack(spacing: 8) {
                        Text(title)
                            .font(.system(size: 13.5, weight: .semibold))
                        ShortcutBadge(text: shortcut)
                    }
                    Text(detail)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
        }
    }
}
