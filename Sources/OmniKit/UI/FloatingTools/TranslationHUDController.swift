import AppKit
import OmniKitCore
import SwiftUI

private final class HUDMonitorBag {
    var localKeyMonitor: Any?
    var localMouseDownMonitor: Any?
    var globalMouseDownMonitor: Any?
    var globalKeyDownMonitor: Any?

    deinit {
        if let localKeyMonitor { NSEvent.removeMonitor(localKeyMonitor) }
        if let localMouseDownMonitor { NSEvent.removeMonitor(localMouseDownMonitor) }
        if let globalMouseDownMonitor { NSEvent.removeMonitor(globalMouseDownMonitor) }
        if let globalKeyDownMonitor { NSEvent.removeMonitor(globalKeyDownMonitor) }
    }
}

@Observable
@MainActor
private final class TranslationHUDState {
    var sourceText: String = ""
    var sourceBadge: String = OmniL10n.loc("划词")
    var result: TranslationResult?
    var isLoading: Bool = false
    var isPinned: Bool = false
    var targetLanguage: TranslationLanguage = .zhHans
    var activeTargetLanguage: TranslationLanguage = .zhHans
}

@MainActor
final class TranslationHUDController: NSObject, NSWindowDelegate {
    private let appState: AppState
    private let hudState = TranslationHUDState()
    private let monitorBag = HUDMonitorBag()
    private var hudWindow: NSPanel?
    private var badgeWindow: NSWindow?
    private var pendingBadgeText: String = ""
    private var badgeAutoHideTask: Task<Void, Never>?
    private var translationTask: Task<Void, Never>?
    private var activeRequestID: Int = 0
    private var previousExternalApp: NSRunningApplication?

    init(appState: AppState) {
        self.appState = appState
        self.hudState.targetLanguage = appState.translationService.targetLanguage
        self.hudState.activeTargetLanguage = appState.translationService.targetLanguage
        super.init()
    }

    func translateCurrentSelection(at anchorPoint: NSPoint? = nil) {
        hideSelectionBadge()
        let externalApp = appState.windowManager.lastExternalApplication
        Task { @MainActor in
            let grabbed = await appState.translationService.captureSelectedText(
                targetApp: externalApp,
                clipboardMonitor: appState.clipboardService
            )
            let fallbackClip = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let targetText = grabbed ?? (fallbackClip?.isEmpty == false ? fallbackClip : nil)

            guard let text = targetText, !text.isEmpty else {
                appState.openStandaloneTool(.translator, initialInput: nil)
                let msg = AXIsProcessTrusted()
                    ? OmniL10n.loc("未获取到选中文本，已打开完整翻译窗口")
                    : OmniL10n.loc("需要「辅助功能」权限以读取选中文本，已打开翻译窗口")
                ToastHUDController.shared.show(message: msg, symbol: "character.book.closed", accent: .indigo)
                return
            }

            let axMissing = (grabbed == nil) && !AXIsProcessTrusted()
            if axMissing {
                ToastHUDController.shared.show(message: OmniL10n.loc("未开启「辅助功能」权限无法划词取词，已回退翻译剪贴板"), symbol: "hand.raised.fill", accent: .orange)
            }
            let sourceLabel = grabbed != nil ? OmniL10n.loc("划词取词") : (axMissing ? OmniL10n.loc("剪贴板(缺权限)") : OmniL10n.loc("剪贴板"))
            presentHUD(for: text, at: anchorPoint ?? NSEvent.mouseLocation, sourceLabel: sourceLabel)
        }
    }

    func presentHUD(for text: String, at anchorPoint: NSPoint = NSEvent.mouseLocation, sourceLabel: String = OmniL10n.loc("划词")) {
        hideSelectionBadge()
        translationTask?.cancel()
        activeRequestID &+= 1
        let reqID = activeRequestID

        let initialTarget = appState.translationService.targetLanguage
        if let front = NSWorkspace.shared.frontmostApplication,
           front.bundleIdentifier != Bundle.main.bundleIdentifier {
            previousExternalApp = front
        } else if let ext = appState.windowManager.lastExternalApplication, !ext.isTerminated {
            previousExternalApp = ext
        }

        hudState.sourceText = text
        hudState.sourceBadge = sourceLabel
        hudState.activeTargetLanguage = initialTarget
        hudState.targetLanguage = initialTarget
        hudState.result = nil
        hudState.isLoading = true

        let hudHeight: CGFloat = text.count <= 50 ? 236 : 320
        ensureHUDWindow()
        positionWindow(hudWindow, near: anchorPoint, width: 416, height: hudHeight)
        if let hudWindow {
            let finalFrame = hudWindow.frame
            let reducedMotion = OmniMotion.isReducedMotionEnabled
            if !reducedMotion {
                hudWindow.setFrame(finalFrame.offsetBy(dx: 0, dy: -8), display: false)
            }
            hudWindow.alphaValue = 0
            hudWindow.orderFrontRegardless()
            installHUDMonitors()
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = reducedMotion ? 0.12 : 0.16
                ctx.timingFunction = OmniMotion.appleEaseOut
                ctx.allowsImplicitAnimation = true
                hudWindow.animator().alphaValue = 1
                if !reducedMotion {
                    hudWindow.animator().setFrame(finalFrame, display: true)
                }
            }
        }

        translationTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let res = await self.appState.translationService.translate(
                text,
                target: initialTarget
            )
            guard !Task.isCancelled, self.activeRequestID == reqID else { return }
            self.hudState.result = res
            self.hudState.isLoading = false
        }
    }

    func hideHUD() {
        translationTask?.cancel()
        translationTask = nil
        activeRequestID &+= 1
        removeAllMonitors()
        hudWindow?.orderOut(nil)
        appState.translationService.resetLastHoverWord()
        if NSWorkspace.shared.frontmostApplication?.bundleIdentifier == Bundle.main.bundleIdentifier,
           let prev = previousExternalApp,
           !prev.isTerminated {
            prev.activate(options: [])
        }
        previousExternalApp = nil
    }

    private func removeAllMonitors() {
        if let m = monitorBag.localKeyMonitor {
            NSEvent.removeMonitor(m)
            monitorBag.localKeyMonitor = nil
        }
        if let m = monitorBag.localMouseDownMonitor {
            NSEvent.removeMonitor(m)
            monitorBag.localMouseDownMonitor = nil
        }
        if let m = monitorBag.globalMouseDownMonitor {
            NSEvent.removeMonitor(m)
            monitorBag.globalMouseDownMonitor = nil
        }
        if let m = monitorBag.globalKeyDownMonitor {
            NSEvent.removeMonitor(m)
            monitorBag.globalKeyDownMonitor = nil
        }
    }

    private func installHUDMonitors() {
        removeAllMonitors()
        monitorBag.localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let win = self.hudWindow, win.isVisible else {
                return event
            }
            if event.keyCode == 53 && !self.hudState.isPinned {
                self.hideHUD()
                return nil
            }
            return event
        }

        monitorBag.localMouseDownMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard let self, let win = self.hudWindow, win.isVisible, !self.hudState.isPinned else {
                return event
            }
            if event.window === win || event.window === self.badgeWindow {
                return event
            }
            if let otherWin = event.window, otherWin.level.rawValue >= NSWindow.Level.popUpMenu.rawValue {
                return event
            }
            self.hideHUD()
            return event
        }

        monitorBag.globalMouseDownMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let win = self.hudWindow, win.isVisible, !self.hudState.isPinned else {
                    return
                }
                let loc = NSEvent.mouseLocation
                // Do not auto-hide when clicking inside the HUD's own open Picker/NSMenu popup window
                let clickedAppPopup = NSApp.windows.contains { otherWin in
                    otherWin !== win
                        && otherWin.isVisible
                        && otherWin.level.rawValue >= NSWindow.Level.popUpMenu.rawValue
                        && otherWin.frame.contains(loc)
                }
                if !win.frame.contains(loc) && !clickedAppPopup {
                    self.hideHUD()
                }
            }
        }

        monitorBag.globalKeyDownMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == 53 else { return }
            Task { @MainActor [weak self] in
                guard let self,
                      let win = self.hudWindow,
                      win.isVisible,
                      !self.hudState.isPinned else {
                    return
                }
                self.hideHUD()
            }
        }
    }

    func showSelectionBadge(at point: NSPoint, text: String) {
        guard !(hudWindow?.isVisible ?? false) else { return }
        pendingBadgeText = text
        badgeAutoHideTask?.cancel()

        let showAI = appState.isAIReady
        let pill = SelectionActionPillView(
            showAI: showAI,
            onTranslate: { [weak self] in
                guard let self else { return }
                let captured = self.pendingBadgeText
                let loc = NSEvent.mouseLocation
                self.presentHUD(for: captured, at: loc, sourceLabel: OmniL10n.loc("划词气泡"))
            },
            onAIExplain: { [weak self] in
                guard let self else { return }
                let captured = self.pendingBadgeText
                let loc = NSEvent.mouseLocation
                self.hideSelectionBadge()
                self.appState.presentAIQuickHUD(action: .explainError, prompt: captured, anchorPoint: loc)
            },
            onAIPolish: { [weak self] in
                guard let self else { return }
                let captured = self.pendingBadgeText
                let loc = NSEvent.mouseLocation
                self.hideSelectionBadge()
                self.appState.presentAIQuickHUD(action: .polish, prompt: captured, anchorPoint: loc)
            },
            onCopyPlain: { [weak self] in
                guard let self else { return }
                let captured = self.pendingBadgeText
                self.hideSelectionBadge()
                self.appState.clipboardService.copyPlainText(captured, toastMessage: OmniL10n.loc("已复制纯文本"))
                OmniHaptics.alignment()
            }
        )

        let hosting = NSHostingController(rootView: pill)
        let badgeHeight: CGFloat = 28
        let measuredWidth = ceil(hosting.view.fittingSize.width)
        let badgeWidth: CGFloat = max(showAI ? 136 : 84, measuredWidth)

        if badgeWindow == nil {
            let win = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: badgeWidth, height: badgeHeight),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            win.isOpaque = false
            win.backgroundColor = .clear
            win.level = .floating
            win.hidesOnDeactivate = false
            win.hasShadow = true
            win.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            badgeWindow = win
        }
        badgeWindow?.appearance = appState.appearanceMode.nsAppearance
        badgeWindow?.contentViewController = hosting

        positionWindow(badgeWindow, near: point, width: badgeWidth, height: badgeHeight)
        badgeWindow?.orderFrontRegardless()

        badgeAutoHideTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(4.5))
            guard !Task.isCancelled else { return }
            self?.hideSelectionBadge()
        }
    }

    func hideSelectionBadge() {
        badgeAutoHideTask?.cancel()
        badgeWindow?.orderOut(nil)
    }

    private func ensureHUDWindow() {
        if let hudWindow {
            hudWindow.appearance = appState.appearanceMode.nsAppearance
            return
        }

        let content = TranslationHUDView(
            appState: appState,
            state: hudState,
            onRetranslate: { [weak self] in
                guard let self else { return }
                self.translationTask?.cancel()
                self.activeRequestID &+= 1
                let reqID = self.activeRequestID
                self.hudState.isLoading = true
                let text = self.hudState.sourceText
                let target = self.hudState.targetLanguage
                self.translationTask = Task { @MainActor [weak self] in
                    guard let self else { return }
                    let res = await self.appState.translationService.translate(text, target: target)
                    guard !Task.isCancelled, self.activeRequestID == reqID else { return }
                    self.hudState.result = res
                    self.hudState.isLoading = false
                }
            },
            onTogglePin: { [weak self] in
                guard let self else { return }
                self.hudState.isPinned.toggle()
                self.hudWindow?.level = self.hudState.isPinned ? .statusBar : .floating
            },
            onOpenFullWindow: { [weak self] in
                guard let self else { return }
                let src = self.hudState.sourceText
                self.hideHUD()
                self.appState.openStandaloneTool(.translator, initialInput: src)
            },
            onClose: { [weak self] in
                self?.hideHUD()
            }
        )

        let panel = KeyablePanel(
            contentRect: NSRect(x: 0, y: 0, width: 416, height: 320),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = hudState.isPinned ? .statusBar : .floating
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.appearance = appState.appearanceMode.nsAppearance
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        panel.contentViewController = NSHostingController(rootView: content)
        hudWindow = panel
    }

    func windowDidResignKey(_ notification: Notification) {
        guard !hudState.isPinned,
              appState.autoCloseQuickPanelsOnBlur,
              let win = hudWindow,
              !win.isKeyWindow else {
            return
        }
        hideHUD()
    }

    private func positionWindow(_ window: NSWindow?, near point: NSPoint, width: CGFloat, height: CGFloat) {
        guard let window else { return }
        let screenFrame = NSScreen.screens.first(where: { $0.frame.contains(point) })?.visibleFrame
            ?? NSScreen.main?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1200, height: 800)

        var x = point.x + 12
        var y = point.y - height - 10
        x = max(screenFrame.minX + 12, min(screenFrame.maxX - width - 12, x))
        if y < screenFrame.minY + 12 {
            y = point.y + 18
        }
        y = max(screenFrame.minY + 12, min(screenFrame.maxY - height - 12, y))
        window.setFrame(NSRect(x: x, y: y, width: width, height: height), display: true)
    }
}

private struct TranslationHUDView: View {
    @Environment(\.colorScheme) private var colorScheme
    let appState: AppState
    @Bindable var state: TranslationHUDState
    let onRetranslate: () -> Void
    let onTogglePin: () -> Void
    let onOpenFullWindow: () -> Void
    let onClose: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            // Sleek borderless draggable header
            HStack(spacing: 7) {
                OmniBadge(text: state.sourceBadge, color: state.sourceBadge.contains("OCR") ? .orange : .cyan)
                OmniBadge(text: state.result?.engineName ?? OmniL10n.loc("翻译中"), color: .indigo)

                Spacer()

                Picker("", selection: $state.targetLanguage) {
                    ForEach(TranslationLanguage.targetCases) { lang in
                        Text(lang.title).tag(lang)
                    }
                }
                .labelsHidden()
                .frame(width: 88)
                .onChange(of: state.targetLanguage) { _, newLang in
                    guard state.activeTargetLanguage != newLang else { return }
                    state.activeTargetLanguage = newLang
                    appState.translationService.targetLanguage = newLang
                    onRetranslate()
                }

                Button(action: onTogglePin) {
                    Image(systemName: state.isPinned ? "pin.fill" : "pin")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(state.isPinned ? .orange : .secondary)
                        .frame(width: 24, height: 24)
                        .background(Circle().fill(Color.primary.opacity(state.isPinned ? 0.14 : 0.06)))
                }
                .buttonStyle(.plain)
                .help(state.isPinned ? OmniL10n.loc("取消置顶") : OmniL10n.loc("置顶固定卡片"))

                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 10.5, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 24, height: 24)
                        .background(Circle().fill(Color.primary.opacity(0.06)))
                }
                .buttonStyle(.plain)
                .help(OmniL10n.loc("关闭 (Esc)"))
            }
            .padding(.horizontal, 12)
            .frame(height: 40)
            .background(Color.primary.opacity(colorScheme == .dark ? 0.04 : 0.03))

            Divider().opacity(0.45)

            ScrollView {
                VStack(alignment: .leading, spacing: 9) {
                    OmniCard(padding: 10) {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(OmniL10n.loc("原文"))
                                    .font(.system(size: 11, weight: .semibold))
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Button {
                                    appState.translationService.speak(
                                        state.sourceText,
                                        languageCode: state.result.flatMap { $0.sourceLanguage == "auto" ? nil : $0.sourceLanguage }
                                    )
                                } label: {
                                    Image(systemName: "speaker.wave.2")
                                        .font(.system(size: 11))
                                }
                                .buttonStyle(.plain)
                                .help(OmniL10n.loc("朗读原文"))
                            }
                            Text(state.sourceText)
                                .font(.system(size: 12.5))
                                .textSelection(.enabled)
                                .lineLimit(6)
                        }
                    }

                    OmniCard(padding: 11) {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(OmniL10n.loc("译文"))
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .foregroundStyle(.indigo)
                                if let phonetic = state.result?.phonetic, !phonetic.isEmpty {
                                    Text("[\(phonetic)]")
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if let ms = state.result?.latencyMs, ms > 0 {
                                    Text("\(ms)ms")
                                        .font(.system(size: 10, design: .monospaced))
                                        .foregroundStyle(.tertiary)
                                }
                                if let text = state.result?.translatedText, !text.isEmpty, let res = state.result {
                                    let isSaved = appState.translationService.isInVocabulary(res)
                                    Button {
                                        let added = appState.translationService.toggleVocabulary(res)
                                        ToastHUDController.shared.show(
                                            message: added ? OmniL10n.loc("已加入生词本") : OmniL10n.loc("已从生词本移除"),
                                            symbol: added ? "star.fill" : "star.slash",
                                            accent: .yellow
                                        )
                                    } label: {
                                        Image(systemName: isSaved ? "star.fill" : "star")
                                            .font(.system(size: 11))
                                            .foregroundStyle(isSaved ? Color.yellow : Color.secondary)
                                    }
                                    .buttonStyle(.plain)
                                    .help(isSaved ? OmniL10n.loc("移出生词本") : OmniL10n.loc("收藏到生词本"))

                                    Button {
                                        appState.translationService.speak(
                                            text,
                                            languageCode: state.result?.targetLanguage ?? state.targetLanguage.googleCode
                                        )
                                    } label: {
                                        Image(systemName: "speaker.wave.2")
                                            .font(.system(size: 11))
                                    }
                                    .buttonStyle(.plain)
                                    .help(OmniL10n.loc("朗读译文"))
                                }
                            }

                            if state.isLoading {
                                HStack(spacing: 8) {
                                    ProgressView().controlSize(.small)
                                    Text(OmniL10n.loc("正在识别与翻译…"))
                                        .font(OmniFont.secondary)
                                        .foregroundStyle(.secondary)
                                }
                                .padding(.vertical, 8)
                            } else if let err = state.result?.errorMessage {
                                Text(err)
                                    .font(OmniFont.secondary)
                                    .foregroundStyle(.orange)
                            } else if let translated = state.result?.translatedText {
                                Text(translated)
                                    .font(.system(size: 13.5, weight: .medium))
                                    .textSelection(.enabled)
                            }

                            if let dict = state.result?.dictionaryDefinitions,
                               dict != state.result?.translatedText {
                                Divider().opacity(0.4)
                                Text(OmniL10n.locf("系统词典：%@", "\(dict)"))
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                            }
                        }
                    }
                }
                .padding(11)
            }

            Divider().opacity(0.45)

            HStack(spacing: 8) {
                OmniActionButton(title: OmniL10n.loc("完整窗口"), systemImage: "macwindow", role: .secondary, height: 24, action: onOpenFullWindow)
                if appState.isAIReady, !state.sourceText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    OmniActionButton(title: OmniL10n.loc("AI 润色"), systemImage: "sparkles", role: .secondary, height: 24) {
                        let source = state.sourceText
                        onClose()
                        appState.openAIAssistant(action: .polish, initialInput: source, autoRun: true)
                    }
                }
                Spacer()
                if let translated = state.result?.translatedText, !translated.isEmpty {
                    CopyActionButton(title: OmniL10n.loc("复制译文"), valueToCopy: translated, toastMessage: OmniL10n.loc("已复制译文"), compact: true)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Color.primary.opacity(colorScheme == .dark ? 0.035 : 0.025))
        }
        .background(VisualEffectView(material: .hudWindow, blendingMode: .behindWindow))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(colorScheme == .dark ? 0.16 : 0.12), lineWidth: 0.9)
        )
        .preferredColorScheme(appState.appearanceMode.colorScheme)
        .environment(\.omniLanguage, appState.appLanguage)
    }
}

private struct SelectionActionPillView: View {
    @Environment(\.colorScheme) private var colorScheme
    let showAI: Bool
    let onTranslate: () -> Void
    let onAIExplain: () -> Void
    let onAIPolish: () -> Void
    let onCopyPlain: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            Button(action: onTranslate) {
                HStack(spacing: 3) {
                    Image(systemName: "character.book.closed.fill")
                        .font(.system(size: 11, weight: .semibold))
                    Text(OmniL10n.loc("译"))
                        .font(.system(size: 11.5, weight: .bold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 7)
                .frame(height: 22)
                .background(Capsule().fill(Color.indigo))
            }
            .buttonStyle(.plain)
            .help(OmniL10n.loc("翻译选中文本"))

            if showAI {
                pillIcon("questionmark.bubble", tint: .purple, help: OmniL10n.loc("AI 解释"), action: onAIExplain)
                pillIcon("wand.and.stars", tint: .purple, help: OmniL10n.loc("AI 润色"), action: onAIPolish)
            }
            pillIcon("doc.on.doc", tint: .secondary, help: OmniL10n.loc("纯文本复制"), action: onCopyPlain)
        }
        .padding(.horizontal, 5)
        .padding(.vertical, 3)
        .frame(height: 28)
        .fixedSize()
        .background(Capsule().fill(.ultraThinMaterial))
        .overlay(Capsule().strokeBorder(OmniPalette.topSpecularBorder(colorScheme), lineWidth: 0.75))
    }

    private func pillIcon(_ icon: String, tint: Color, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(tint)
                .frame(width: 22, height: 22)
                .background(Circle().fill(Color.primary.opacity(0.08)))
        }
        .buttonStyle(.plain)
        .help(help)
    }
}
