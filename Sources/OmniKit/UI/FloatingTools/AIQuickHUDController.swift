import AppKit
import OmniKitCore
import SwiftUI

/// Non-destructive floating AI Quick Action HUD backed by `AIAssistantService`'s Quick HUD state.
/// Keeps the user's active conversation thread intact until explicitly promoted into the full window.
@MainActor
final class AIQuickHUDController: NSObject, NSWindowDelegate {
    private let appState: AppState
    private var panel: NSPanel?
    private var escMonitor: Any?
    private var previousExternalApp: NSRunningApplication?
    private var currentSourceText: String = ""

    deinit {
        if let escMonitor {
            NSEvent.removeMonitor(escMonitor)
        }
    }

    init(appState: AppState) {
        self.appState = appState
        super.init()
    }

    func present(action: AIQuickActionKind, prompt: String, cgImage: CGImage? = nil, anchorPoint: NSPoint = NSEvent.mouseLocation) {
        guard appState.isAIReady else {
            appState.openAIAssistant(action: action, initialInput: prompt, autoRun: false, openSetup: true)
            return
        }

        if let front = NSWorkspace.shared.frontmostApplication {
            if front.bundleIdentifier != Bundle.main.bundleIdentifier {
                previousExternalApp = front
            } else {
                previousExternalApp = nil
            }
        } else {
            previousExternalApp = nil
        }

        currentSourceText = (cgImage == nil) ? prompt : ""
        let p = ensurePanel()
        p.appearance = appState.appearanceMode.nsAppearance
        positionPanel(p, near: anchorPoint, width: 520, height: 360)

        let finalFrame = p.frame
        let reducedMotion = OmniMotion.isReducedMotionEnabled
        if !reducedMotion {
            p.setFrame(finalFrame.offsetBy(dx: 0, dy: -8), display: false)
        }
        p.alphaValue = 0
        p.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        installEscMonitor()

        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = reducedMotion ? 0.12 : 0.16
            ctx.timingFunction = OmniMotion.appleEaseOut
            ctx.allowsImplicitAnimation = true
            p.animator().alphaValue = 1
            if !reducedMotion {
                p.animator().setFrame(finalFrame, display: true)
            }
        }

        appState.aiService.runQuickHUDAction(
            action: action,
            prompt: prompt,
            cgImage: cgImage,
            lang: appState.appLanguage
        )
    }

    func close(restoreFocus: Bool = true) {
        appState.aiService.cancelQuickHUDRun()
        if let escMonitor {
            NSEvent.removeMonitor(escMonitor)
            self.escMonitor = nil
        }
        panel?.orderOut(nil)
        if restoreFocus,
           NSWorkspace.shared.frontmostApplication?.bundleIdentifier == Bundle.main.bundleIdentifier,
           let prev = previousExternalApp,
           !prev.isTerminated {
            prev.activate(options: [])
        }
        previousExternalApp = nil
    }

    func windowWillClose(_ notification: Notification) {
        close()
    }

    private func installEscMonitor() {
        if let escMonitor {
            NSEvent.removeMonitor(escMonitor)
        }
        escMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, let p = self.panel, p.isVisible, event.window === p, event.keyCode == 53 else {
                return event
            }
            if self.appState.aiService.quickHUDIsRunning {
                self.appState.aiService.cancelQuickHUDRun()
            } else {
                self.close()
            }
            return nil
        }
    }

    private func ensurePanel() -> NSPanel {
        if let panel { return panel }
        let view = AIQuickHUDView(
            appState: appState,
            sourceTextProvider: { [weak self] in self?.currentSourceText ?? "" },
            canReplaceProvider: { [weak self] in
                guard let self else { return false }
                return self.previousExternalApp != nil && !self.currentSourceText.isEmpty
            },
            onReplaceOriginal: { [weak self] replacement in
                self?.replaceSelectionAndClose(with: replacement)
            },
            onPromote: { [weak self] in
                guard let self else { return }
                self.appState.aiService.promoteQuickHUDToMainThread()
                self.close(restoreFocus: false)
                self.appState.openStandaloneTool(.aiAssistant, initialInput: nil)
            },
            onClose: { [weak self] in
                self?.close()
            }
        )
        let p = KeyablePanel(
            contentRect: NSRect(x: 0, y: 0, width: 520, height: 360),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        p.level = .floating
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.isMovableByWindowBackground = true
        p.hidesOnDeactivate = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.isReleasedWhenClosed = false
        p.delegate = self
        p.contentViewController = NSHostingController(rootView: view)
        panel = p
        return p
    }

    private func replaceSelectionAndClose(with replacement: String) {
        guard !replacement.isEmpty else { return }
        let pb = NSPasteboard.general
        guard AXIsProcessTrusted() else {
            pb.clearContents()
            pb.setString(replacement, forType: .string)
            appState.clipboardService.syncChangeCount()
            ToastHUDController.shared.show(
                message: OmniL10n.loc("替换原文需要「辅助功能」权限，已将回答复制到剪贴板"),
                symbol: "hand.raised.fill",
                accent: .orange
            )
            return
        }
        guard let targetApp = previousExternalApp, !targetApp.isTerminated else {
            pb.clearContents()
            pb.setString(replacement, forType: .string)
            appState.clipboardService.syncChangeCount()
            ToastHUDController.shared.show(
                message: OmniL10n.loc("未检测到目标应用，已将回答复制到剪贴板"),
                symbol: "doc.on.doc",
                accent: .orange
            )
            return
        }
        let targetPID = targetApp.processIdentifier
        let hadExistingItems = !(pb.pasteboardItems ?? []).isEmpty
        let savedItems = Self.snapshotPasteboardItems(pb)
        let clipMonitor = appState.clipboardService
        clipMonitor.isSuppressed = true

        close(restoreFocus: false)
        targetApp.activate(options: [])

        pb.clearContents()
        pb.setString(replacement, forType: .string)
        let swapChangeCount = pb.changeCount

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak clipMonitor] in
            let currentPID = NSWorkspace.shared.frontmostApplication?.processIdentifier
            guard currentPID == targetPID else {
                clipMonitor?.syncChangeCount()
                clipMonitor?.isSuppressed = false
                ToastHUDController.shared.show(
                    message: OmniL10n.loc("窗口焦点已切换，已将回答保留在剪贴板"),
                    symbol: "doc.on.doc",
                    accent: .orange
                )
                return
            }
            let src = CGEventSource(stateID: .privateState)
            if let down = CGEvent(keyboardEventSource: src, virtualKey: 9, keyDown: true),
               let up = CGEvent(keyboardEventSource: src, virtualKey: 9, keyDown: false) {
                down.flags = .maskCommand
                up.flags = .maskCommand
                down.post(tap: .cghidEventTap)
                up.post(tap: .cghidEventTap)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.24) {
                if pb.changeCount == swapChangeCount && (!savedItems.isEmpty || !hadExistingItems) {
                    Self.restorePasteboardItems(savedItems, to: pb)
                }
                clipMonitor?.syncChangeCount()
                clipMonitor?.isSuppressed = false
            }
        }
    }

    private static func snapshotPasteboardItems(_ pasteboard: NSPasteboard) -> [[NSPasteboard.PasteboardType: Data]] {
        guard let items = pasteboard.pasteboardItems else { return [] }
        return items.compactMap { item in
            var dict: [NSPasteboard.PasteboardType: Data] = [:]
            for type in item.types {
                if let data = item.data(forType: type) {
                    dict[type] = data
                }
            }
            return dict.isEmpty ? nil : dict
        }
    }

    private static func restorePasteboardItems(_ snapshot: [[NSPasteboard.PasteboardType: Data]], to pasteboard: NSPasteboard) {
        pasteboard.clearContents()
        guard !snapshot.isEmpty else { return }
        let items: [NSPasteboardItem] = snapshot.map { dict in
            let item = NSPasteboardItem()
            for (type, data) in dict {
                item.setData(data, forType: type)
            }
            return item
        }
        pasteboard.writeObjects(items)
    }

    private func positionPanel(_ panel: NSPanel, near point: NSPoint, width: CGFloat, height: CGFloat) {
        let vf = NSScreen.screens.first(where: { $0.frame.contains(point) })?.visibleFrame
            ?? NSScreen.main?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        var x = point.x + 14
        var y = point.y - height - 14
        if x + width > vf.maxX - 12 { x = max(vf.minX + 12, point.x - width - 12) }
        if y < vf.minY + 12 { y = min(vf.maxY - height - 12, point.y + 18) }
        panel.setFrame(NSRect(x: x, y: y, width: width, height: height), display: false)
    }
}

private struct AIQuickHUDView: View {
    @Environment(\.colorScheme) private var colorScheme
    let appState: AppState
    let sourceTextProvider: () -> String
    let canReplaceProvider: () -> Bool
    let onReplaceOriginal: (String) -> Void
    let onPromote: () -> Void
    let onClose: () -> Void

    @State private var showReasoning = false
    @State private var showDiff = false
    @State private var cachedDiffSegments: [InlineDiffSegment]? = nil

    private var ai: AIAssistantService { appState.aiService }
    private var sourceText: String { sourceTextProvider() }
    private var canShowDiff: Bool {
        !ai.quickHUDIsRunning
            && ai.quickHUDImagePreview == nil
            && !sourceText.isEmpty
            && !ai.quickHUDOutput.isEmpty
            && InlineDiffEngine.hasMeaningfulDiff(original: sourceText, revised: ai.quickHUDOutput)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "sparkles")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.purple)
                Text(ai.quickHUDAction.title)
                    .font(.system(size: 13, weight: .semibold))
                OmniBadge(text: ai.config.model, color: .purple, showDot: ai.quickHUDIsRunning)
                Spacer()
                if ai.quickHUDIsRunning {
                    Button {
                        ai.cancelQuickHUDRun()
                    } label: {
                        Label(OmniL10n.loc("停止"), systemImage: "stop.fill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.red)
                    }
                    .buttonStyle(.plain)
                }
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.secondary)
                        .frame(width: 22, height: 22)
                        .background(Circle().fill(Color.primary.opacity(0.08)))
                }
                .buttonStyle(.plain)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)

            Divider().opacity(0.5)

            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if let img = ai.quickHUDImagePreview {
                        HStack(spacing: 8) {
                            Image(nsImage: img)
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                                .frame(width: 44, height: 32)
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                            Text(ai.quickHUDPrompt.isEmpty ? OmniL10n.loc("图像分析请求") : ai.quickHUDPrompt)
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                    } else if !ai.quickHUDPrompt.isEmpty {
                        Text(ai.quickHUDPrompt)
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
                    }

                    if !ai.quickHUDReasoning.isEmpty {
                        DisclosureGroup(isExpanded: $showReasoning) {
                            Text(ai.quickHUDReasoning)
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .textSelection(.enabled)
                                .padding(.top, 4)
                        } label: {
                            Label(OmniL10n.loc("思考过程"), systemImage: "brain.head.profile")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(.purple)
                        }
                    }

                    if let err = ai.quickHUDError, !err.isEmpty {
                        Text(err)
                            .font(.system(size: 12.5))
                            .foregroundStyle(.red)
                    } else if ai.quickHUDOutput.isEmpty && ai.quickHUDIsRunning {
                        HStack(spacing: 8) {
                            ProgressView().controlSize(.small)
                            Text(OmniL10n.loc("正在流式生成…"))
                                .font(.system(size: 12.5))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 8)
                    } else if !ai.quickHUDOutput.isEmpty {
                        if showDiff && canShowDiff {
                            inlineDiffView(original: sourceText, revised: ai.quickHUDOutput)
                        } else {
                            OmniMarkdownView(markdown: ai.quickHUDOutput, appLanguage: appState.appLanguage)
                        }
                    }
                }
                .padding(14)
            }

            Divider().opacity(0.5)

            HStack(spacing: 8) {
                OmniActionButton(title: OmniL10n.loc("转入完整对话"), systemImage: "arrow.up.forward.app", role: .secondary, height: 26, action: onPromote)
                    .fixedSize()
                if canShowDiff {
                    OmniPillToggle(title: OmniL10n.loc("对比差异"), isOn: $showDiff, systemImage: "arrow.left.arrow.right")
                        .fixedSize()
                }
                Spacer(minLength: 4)
                if !ai.quickHUDOutput.isEmpty {
                    CopyActionButton(title: OmniL10n.loc("复制回答"), valueToCopy: ai.quickHUDOutput, toastMessage: OmniL10n.loc("已复制 AI 回答"), compact: true)
                        .fixedSize()
                }
                if canReplaceProvider() && !ai.quickHUDOutput.isEmpty && !ai.quickHUDIsRunning {
                    OmniActionButton(title: OmniL10n.loc("替换原文"), systemImage: "arrow.uturn.down.circle.fill", role: .primary, height: 26) {
                        onReplaceOriginal(ai.quickHUDOutput)
                    }
                    .fixedSize()
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 9)
            .background(Color.primary.opacity(colorScheme == .dark ? 0.04 : 0.025))
        }
        .frame(width: 520, height: 360)
        .omniGlassSurface(RoundedRectangle(cornerRadius: 15, style: .continuous), material: .regularMaterial)
        .preferredColorScheme(appState.appearanceMode.colorScheme)
        .environment(\.omniLanguage, appState.appLanguage)
        .onChange(of: ai.quickHUDRunID) { _, _ in
            showDiff = false
            showReasoning = false
            cachedDiffSegments = nil
        }
        .onChange(of: showDiff) { _, isOn in
            if isOn && cachedDiffSegments == nil && !ai.quickHUDIsRunning {
                cachedDiffSegments = InlineDiffEngine.diff(original: sourceText, revised: ai.quickHUDOutput)
            }
        }
    }

    @ViewBuilder
    private func inlineDiffView(original: String, revised: String) -> some View {
        let segments = cachedDiffSegments ?? InlineDiffEngine.diff(original: original, revised: revised)
        let combined: AttributedString = segments.reduce(into: AttributedString()) { acc, seg in
            var piece = AttributedString(seg.text)
            switch seg.op {
            case .equal:
                piece.foregroundColor = .primary
            case .delete:
                piece.foregroundColor = .red
                piece.backgroundColor = .red.opacity(0.16)
                piece.strikethroughStyle = .single
            case .insert:
                piece.foregroundColor = .green
                piece.backgroundColor = .green.opacity(0.16)
            }
            acc.append(piece)
        }
        Text(combined)
            .font(.system(size: 12.5))
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.04)))
    }
}
