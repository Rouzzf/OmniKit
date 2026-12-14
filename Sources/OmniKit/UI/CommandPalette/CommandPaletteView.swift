import OmniKitCore
import SwiftUI

struct CommandPaletteView: View {
    @Bindable var state: CommandPaletteState
    var aiService: AIAssistantService
    let onExecute: (CommandAction) -> Void
    let onCopyValue: (String) -> Void
    let onOpenTool: (CommandAction) -> Void
    let onConfigureAI: () -> Void
    let onRevealFile: (String) -> Void
    let onQuickLookFile: (String) -> Void
    let onAddToDropShelf: (String) -> Void
    var onKillPort: ((CommandAction) -> Void)? = nil
    let onQueryOrScopeChanged: () -> Void
    let onSelectionChanged: () -> Void

    @FocusState private var searchFocused: Bool
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Namespace private var scopeNS

    var body: some View {
        let results = state.filteredActions
        let selected = state.selectedAction
        let hasPreview = selected?.previewContent != nil || selected?.previewLanguage == "ai_inline"

        VStack(spacing: 0) {
            // Search Bar
            HStack(spacing: 12) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(.secondary)

                TextField(OmniL10n.tr("搜索应用、文件 (~ /)、工具、:端口、算式或 ? 问 AI…", "Search apps, files (~ /), tools, :port, math or ? AI…", lang: state.appLanguage), text: $state.query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 16))
                    .focused($searchFocused)
                    .onChange(of: state.query) { _, _ in
                        onQueryOrScopeChanged()
                    }
                    .onChange(of: state.selectedIndex) { _, _ in
                        onSelectionChanged()
                    }

                if state.isSearchingFiles {
                    ProgressView()
                        .controlSize(.small)
                }

                if !state.query.isEmpty {
                    Button {
                        state.query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }

                ShortcutBadge(text: "ESC")
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)

            // Scope Switcher Strip (or Active Extension List Mode Banner)
            if let extTitle = state.extensionListTitle {
                HStack(spacing: 8) {
                    OmniBadge(text: extTitle, color: .purple, showDot: true)
                    Text(OmniL10n.loc("输入关键词实时过滤 · ↩ 执行 · Esc 返回", lang: state.appLanguage))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(OmniL10n.loc("返回搜索", lang: state.appLanguage)) {
                        state.extensionListTitle = nil
                        state.extensionListItems = []
                        state.query = ""
                        state.selectedIndex = 0
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 8)
            } else {
                HStack(spacing: 6) {
                    ForEach(CommandPaletteState.SearchScope.allCases) { item in
                        let active = state.scope == item
                        Button {
                            withAnimation(OmniMotion.animation(OmniMotion.snappy, reducedMotion: reduceMotion)) {
                                state.scope = item
                            }
                            OmniHaptics.alignment()
                            onQueryOrScopeChanged()
                        } label: {
                            Text(item.localizedTitle(for: state.appLanguage))
                                .font(.system(size: 11, weight: active ? .semibold : .medium))
                                .padding(.horizontal, 10)
                                .frame(height: 22)
                                .background {
                                    if active {
                                        Capsule()
                                            .fill(Color.accentColor)
                                            .matchedGeometryEffect(id: "paletteScopePill", in: scopeNS)
                                    } else {
                                        Capsule()
                                            .fill(Color.primary.opacity(0.065))
                                    }
                                }
                                .foregroundStyle(active ? .white : .secondary)
                        }
                        .buttonStyle(OmniInteractiveButtonStyle())
                    }

                    Spacer()

                    Text(OmniL10n.tr("Tab 范围 · ? 问 AI · ~ / 路径 · f 文件", "Tab scope · ? AI · ~ / path · f files", lang: state.appLanguage))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 18)
                .padding(.bottom, 8)
            }

            // Smart Clipboard Strip
            if state.query.isEmpty && (state.scope == .all || state.scope == .tools),
               let clipPreview = state.clipboardPreviewText, !state.clipboardMatches.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.orange)
                    Text(OmniL10n.loc("自动匹配剪贴板："))
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)
                    Text(clipPreview)
                        .font(.system(size: 11.5, design: .monospaced))
                        .lineLimit(1)
                        .foregroundStyle(.primary)
                    Spacer()
                    Button {
                        state.clipboardMatches.removeAll()
                        state.clipboardPreviewText = nil
                        state.selectedIndex = 0
                        onSelectionChanged()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help(OmniL10n.loc("忽略此次剪贴板识别"))
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 6.5)
                .background(Color.orange.opacity(0.10))
            }

            // Contextual Recommendations Strip (idle + active app/clipboard awareness)
            if !state.recommendedActions.isEmpty {
                HStack(spacing: 6) {
                    Label(OmniL10n.loc("场景推荐"), systemImage: "wand.and.rays")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.indigo)
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(state.recommendedActions) { rec in
                                Button {
                                    onExecute(rec)
                                } label: {
                                    HStack(spacing: 4) {
                                        Image(systemName: rec.sfSymbol)
                                            .font(.system(size: 10.5))
                                        Text(rec.title)
                                            .font(.system(size: 11, weight: .medium))
                                            .lineLimit(1)
                                    }
                                    .padding(.horizontal, 8)
                                    .frame(height: 22)
                                    .background(Capsule().fill(Color.indigo.opacity(0.12)))
                                    .foregroundStyle(.primary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 5)
                .background(Color.indigo.opacity(0.05))
            }

            Divider().opacity(0.55)

            // Results Area (1-column or 2-column with Inline Preview)
            if results.isEmpty {
                OmniEmptyState(
                    icon: "sparkle.magnifyingglass",
                    title: state.query.isEmpty ? OmniL10n.loc("暂无可显示项") : OmniL10n.locf("没有匹配「%@」的结果", "\(state.query)"),
                    subtitle: OmniL10n.loc("可输入应用名（如 Chrome / Sublime）、文件名、~/Downloads 路径、工具拼音或 :3000")
                )
            } else {
                HStack(spacing: 0) {
                    resultsScrollList(results: results)
                        .frame(width: hasPreview ? 310 : nil)
                        .frame(maxWidth: hasPreview ? 310 : .infinity, maxHeight: .infinity)

                    if hasPreview, let selected {
                        Divider().opacity(0.55)

                        inlinePreviewPane(for: selected)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }
            }

            Divider().opacity(0.55)

            // Dynamic Bottom Action Bar
            bottomActionBar(for: selected, totalCount: results.count)
        }
        .frame(width: 700)
        .frame(maxHeight: .infinity)
        .background {
            if reduceTransparency {
                OmniPalette.windowBackground(colorScheme)
            } else {
                VisualEffectView(material: .hudWindow, blendingMode: .behindWindow)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .strokeBorder(
                    contrast == .increased
                        ? OmniPalette.borderColor(colorScheme, increasedContrast: true)
                        : Color.primary.opacity(0.14),
                    lineWidth: contrast == .increased ? 1.25 : 0.9
                )
        )
        .preferredColorScheme(state.appearanceMode.colorScheme)
        .environment(\.omniLanguage, state.appLanguage)
        .onAppear {
            searchFocused = true
        }
        .onChange(of: state.focusToken) { _, _ in
            searchFocused = true
        }
    }

    private func resultsScrollList(results: [CommandAction]) -> some View {
        let highlightTerm = LocalSearchEngine.parseQuery(state.query.trimmingCharacters(in: .whitespacesAndNewlines)).effectiveTerm
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 2.5) {
                    ForEach(Array(results.enumerated()), id: \.element.id) { index, action in
                        CommandRow(action: action, index: index, isSelected: index == state.selectedIndex, query: highlightTerm)
                            .id(action.id)
                            .contentShape(Rectangle())
                            .onTapGesture(count: 2) {
                                onExecute(action)
                            }
                            .onTapGesture {
                                if state.selectedIndex == index {
                                    onExecute(action)
                                } else {
                                    state.selectedIndex = index
                                }
                            }
                    }
                }
                .padding(8)
            }
            .onChange(of: state.selectedIndex) { _, newIndex in
                if newIndex < results.count {
                    if reduceMotion {
                        proxy.scrollTo(results[newIndex].id, anchor: .center)
                    } else {
                        withAnimation(.easeOut(duration: 0.08)) {
                            proxy.scrollTo(results[newIndex].id, anchor: .center)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func inlinePreviewPane(for action: CommandAction) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let filePath = action.filePath, (action.previewLanguage == "file" || action.previewLanguage == "app") {
                HStack(spacing: 12) {
                    FileIconView(path: filePath, size: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(action.title.replacingOccurrences(of: OmniL10n.loc("打开应用："), with: ""))
                            .font(.system(size: 14, weight: .bold))
                            .lineLimit(1)
                        Text(action.subtitle)
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer()
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        OmniActionButton(title: OmniL10n.loc("打开 ↩"), systemImage: "arrow.up.forward.app", role: .primary, height: 24) {
                            onExecute(action)
                        }
                        OmniActionButton(title: OmniL10n.loc("访达显示"), systemImage: "folder", role: .secondary, height: 24) {
                            onRevealFile(filePath)
                        }
                        OmniActionButton(title: OmniL10n.loc("复制路径"), systemImage: "doc.on.doc", role: .secondary, height: 24) {
                            onCopyValue(filePath)
                        }
                        if action.previewLanguage == "file" {
                            OmniActionButton(title: OmniL10n.loc("预览 ⌘Y"), systemImage: "eye", role: .secondary, height: 24) {
                                onQuickLookFile(filePath)
                            }
                            OmniActionButton(title: OmniL10n.loc("中转站"), systemImage: "tray.and.arrow.down", role: .secondary, height: 24) {
                                onAddToDropShelf(filePath)
                            }
                        }
                    }
                }
            } else {
                HStack(spacing: 8) {
                    OmniBadge(text: action.previewTitle ?? action.category, color: .orange, showDot: true)
                    Spacer()
                    if action.previewLanguage == "ai_inline" {
                        let promptText = action.previewContent ?? ""
                        let hasCurrentAnswer = (aiService.inlinePrompt == promptText) && !aiService.inlineOutput.isEmpty
                        if !aiService.isEffectivelyReady {
                            OmniActionButton(title: OmniL10n.loc("去配置 AI ↩"), systemImage: "slider.horizontal.3", role: .primary, height: 22) {
                                onConfigureAI()
                            }
                        } else if hasCurrentAnswer && !aiService.inlineIsRunning {
                            OmniActionButton(title: OmniL10n.loc("重问"), systemImage: "arrow.clockwise", role: .secondary, height: 22) {
                                aiService.runInlinePaletteQuery(promptText, lang: state.appLanguage)
                            }
                            OmniActionButton(title: OmniL10n.loc("复制回答"), systemImage: "doc.on.doc", role: .primary, height: 22) {
                                onCopyValue(aiService.inlineOutput)
                            }
                        } else if aiService.inlineIsRunning {
                            OmniActionButton(title: OmniL10n.loc("停止"), systemImage: "stop.fill", role: .destructive, height: 22) {
                                aiService.cancelInlinePaletteQuery()
                            }
                        } else {
                            OmniActionButton(title: OmniL10n.loc("立即回答 ↩"), systemImage: "sparkles", role: .primary, height: 22) {
                                onExecute(action)
                            }
                        }
                    } else if action.payload.hasPrefix("killport:") {
                        OmniActionButton(title: OmniL10n.loc("复制 URL"), systemImage: "doc.on.doc", role: .secondary, height: 22) {
                            if let copyVal = action.instantCopyValue {
                                onCopyValue(copyVal)
                            }
                        }
                        OmniActionButton(title: OmniL10n.loc("结束进程 ⌘⌫"), systemImage: "xmark.circle.fill", role: .destructive, height: 22) {
                            onKillPort?(action)
                        }
                    } else if let copyVal = action.instantCopyValue {
                        OmniActionButton(title: OmniL10n.loc("复制结果"), systemImage: "doc.on.doc", role: .primary, height: 22) {
                            onCopyValue(copyVal)
                        }
                    }
                    if (action.secondaryToolPayload != nil || action.payload.hasPrefix("tool:") || action.payload.hasPrefix("module:"))
                        && !(action.previewLanguage == "ai_inline" && !aiService.isEffectivelyReady) {
                        OmniActionButton(title: OmniL10n.loc("独立窗 ⌘O"), systemImage: "macwindow", role: .secondary, height: 22) {
                            onOpenTool(action)
                        }
                    }
                }
            }

            if action.previewLanguage == "color", let hex = action.initialInput ?? action.instantCopyValue {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color(hex: hex))
                    .frame(height: 76)
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.9)
                    )
                    .overlay(
                        Text(hex)
                            .font(.system(size: 14, weight: .bold, design: .monospaced))
                            .foregroundStyle(OmniContrast.swatchForeground(forHex: hex))
                    )
            }

            if action.previewLanguage == "ai_inline" {
                let promptText = action.previewContent ?? ""
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack(spacing: 6) {
                                OmniBadge(
                                    text: aiService.isEffectivelyReady ? "\(aiService.config.provider.title) · \(aiService.config.model)" : OmniL10n.loc("尚未配置 AI 模型"),
                                    color: aiService.isEffectivelyReady ? .purple : .orange,
                                    showDot: aiService.inlineIsRunning || !aiService.isEffectivelyReady
                                )
                                Spacer()
                                if aiService.inlineIsRunning {
                                    Text(OmniL10n.loc("正在流式回答…"))
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)
                                }
                            }

                            if !aiService.isEffectivelyReady {
                                VStack(alignment: .leading, spacing: 8) {
                                    Text(OmniL10n.loc("尚未检测到可用本机 Ollama 或云端 API Key"))
                                        .font(.system(size: 12.5, weight: .semibold))
                                    Text(OmniL10n.loc("请先在「设置 → AI 服务」配置本机 Ollama（零费用）或粘贴云端 API Key，配置完成后按 `? + 问题` 即可直接在此内联流式回答。"))
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(.secondary)
                                    HStack(spacing: 8) {
                                        OmniActionButton(title: OmniL10n.loc("打开 AI 配置向导"), systemImage: "sparkles", role: .primary, height: 24) {
                                            onConfigureAI()
                                        }
                                    }
                                }
                            } else if aiService.inlinePrompt == promptText, let err = aiService.inlineError, !err.isEmpty {
                                Text(err)
                                    .font(.system(size: 12))
                                    .foregroundStyle(.red)
                                    .textSelection(.enabled)
                            } else if aiService.inlinePrompt == promptText && (!aiService.inlineOutput.isEmpty || aiService.inlineIsRunning) {
                                OmniMarkdownView(markdown: aiService.inlineOutput.isEmpty ? "…" : aiService.inlineOutput, appLanguage: state.appLanguage)
                            } else {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(promptText)
                                        .font(.system(size: 13, weight: .medium))
                                        .foregroundStyle(.primary)
                                    Text(OmniL10n.loc("按 ↩ 直接在此面板内流式获取回答；按 ⌘O 可将本次对话带入 AI 助手独立窗口继续追问。"))
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(.secondary)
                                }
                            }

                            Color.clear
                                .frame(height: 1)
                                .id("ai-inline-bottom")
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                    }
                    .onChange(of: aiService.inlineOutput) { _, _ in
                        proxy.scrollTo("ai-inline-bottom", anchor: .bottom)
                    }
                }
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.primary.opacity(0.045))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color.purple.opacity(0.20), lineWidth: 0.8)
                )
            } else if action.previewLanguage == "json" {
                OmniCodeViewer(
                    title: OmniL10n.loc("格式化预览"),
                    text: action.previewContent ?? "",
                    language: .json,
                    showLineNumbers: true
                )
            } else {
                ScrollView {
                    Text(action.previewContent ?? "")
                        .font(.system(size: 12.5, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                        .padding(12)
                }
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.primary.opacity(0.045))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.75)
                )
            }
        }
        .padding(12)
    }

    private func bottomActionBar(for selected: CommandAction?, totalCount: Int) -> some View {
        HStack(spacing: 14) {
            if let selected, selected.previewLanguage == "ai_inline" {
                if !aiService.isEffectivelyReady {
                    Label(OmniL10n.loc("↩ 打开 AI 配置"), systemImage: "slider.horizontal.3")
                        .foregroundStyle(.orange)
                } else if aiService.inlineIsRunning {
                    Label(OmniL10n.loc("Esc 停止生成"), systemImage: "stop.circle")
                        .foregroundStyle(.red)
                } else if aiService.inlinePrompt == (selected.previewContent ?? "") && !aiService.inlineOutput.isEmpty {
                    Label(OmniL10n.loc("↩ 复制回答"), systemImage: "return")
                        .foregroundStyle(Color.accentColor)
                    Label(OmniL10n.loc("⌘O 转入多轮追问"), systemImage: "macwindow")
                } else {
                    Label(OmniL10n.loc("↩ 立即提问"), systemImage: "sparkles")
                        .foregroundStyle(.purple)
                    Label(OmniL10n.loc("⌘O 独立窗提问"), systemImage: "macwindow")
                }
            } else if let selected, selected.filePath != nil {
                Label(OmniL10n.loc("↩ 打开"), systemImage: "return")
                    .foregroundStyle(Color.accentColor)
                Label(OmniL10n.loc("⌘R 访达显示"), systemImage: "folder")
                Label(OmniL10n.loc("⌥↩ 复制路径"), systemImage: "doc.on.doc")
                if selected.previewLanguage == "file" {
                    Label(OmniL10n.loc("⌘Y 预览"), systemImage: "eye")
                    Label(OmniL10n.loc("⌘D 中转站"), systemImage: "tray.and.arrow.down")
                } else {
                    Label(OmniL10n.loc("Tab 切换范围"), systemImage: "line.3.horizontal.decrease.circle")
                }
            } else if let selected, selected.instantCopyValue != nil && (selected.id.hasPrefix("smart.") || selected.id.hasPrefix("live.")) {
                if selected.payload.hasPrefix("killport:") {
                    Label(OmniL10n.loc("↩ 端口管理"), systemImage: "return")
                        .foregroundStyle(Color.accentColor)
                    Label(OmniL10n.loc("⌥↩ 复制 URL"), systemImage: "doc.on.doc")
                    Label(OmniL10n.loc("⌘⌫ 结束进程"), systemImage: "xmark.circle")
                        .foregroundStyle(.red)
                } else if selected.payload.hasPrefix("clip:") {
                    Label(OmniL10n.loc("↩ 粘贴到当前应用"), systemImage: "return")
                        .foregroundStyle(Color.accentColor)
                    Label(OmniL10n.loc("⌥↩ 仅复制文本"), systemImage: "doc.on.doc")
                } else {
                    Label(OmniL10n.loc("↩ 复制结果"), systemImage: "return")
                        .foregroundStyle(Color.accentColor)
                    Label(OmniL10n.loc("⌥↩ 粘贴到当前应用"), systemImage: "doc.on.clipboard")
                }
                if selected.secondaryToolPayload != nil {
                    Label(OmniL10n.loc("⌘O 打开工具窗"), systemImage: "macwindow")
                }
            } else {
                Label(OmniL10n.loc("↑↓ 选择"), systemImage: "arrow.up.arrow.down")
                Label(OmniL10n.loc("↩ 立即打开"), systemImage: "return")
                Label(OmniL10n.loc("⌘1~9 直达"), systemImage: "command")
                Label(OmniL10n.loc("Tab 范围"), systemImage: "line.3.horizontal.decrease.circle")
            }
            Spacer()
            Text("\(totalCount) " + OmniL10n.tr("项", "items", lang: state.appLanguage))
                .monospacedDigit()
        }
        .font(.system(size: 11, weight: .medium))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }
}

private struct CommandRow: View {
    let action: CommandAction
    let index: Int
    let isSelected: Bool
    let query: String

    @State private var isHovered = false

    /// Title with the matched query characters visually highlighted (substring first, subsequence fallback).
    private var highlightedTitle: AttributedString {
        var attributed = AttributedString(action.title)
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard q.count >= 1, q.count <= 24,
              !q.hasPrefix(":"), !q.hasPrefix("~"), !q.hasPrefix("/"),
              !(q.lowercased().hasPrefix("ai ") || q == "?") else {
            return attributed
        }
        let title = action.title
        let lowerTitle = title.lowercased()
        let lowerQuery = q.lowercased()
        var matchedOffsets: Set<Int> = []
        if let range = lowerTitle.range(of: lowerQuery) {
            let start = lowerTitle.distance(from: lowerTitle.startIndex, to: range.lowerBound)
            let len = lowerTitle.distance(from: range.lowerBound, to: range.upperBound)
            for i in 0..<len { matchedOffsets.insert(start + i) }
        } else {
            // Subsequence match (fuzzy / pinyin initials typed as latin letters)
            var qi = lowerQuery.startIndex
            for (idx, ch) in lowerTitle.enumerated() {
                guard qi < lowerQuery.endIndex else { break }
                if ch == lowerQuery[qi] {
                    matchedOffsets.insert(idx)
                    qi = lowerQuery.index(after: qi)
                }
            }
            if qi < lowerQuery.endIndex { matchedOffsets.removeAll() }
        }
        guard !matchedOffsets.isEmpty else { return attributed }
        for (idx, _) in title.enumerated() where matchedOffsets.contains(idx) {
            let start = attributed.index(attributed.startIndex, offsetByCharacters: idx)
            let end = attributed.index(start, offsetByCharacters: 1)
            attributed[start..<end].foregroundColor = .accentColor
            attributed[start..<end].font = .system(size: 13, weight: .bold)
            if isSelected {
                attributed[start..<end].underlineStyle = .single
            }
        }
        return attributed
    }

    private var isPriority: Bool {
        action.id.hasPrefix("smart.") || action.id.hasPrefix("live.")
    }

    var body: some View {
        HStack(spacing: 10) {
            if let filePath = action.filePath {
                FileIconView(path: filePath, size: 28)
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                        .fill(isSelected ? Color.accentColor : (isPriority ? Color.orange.opacity(0.16) : Color.primary.opacity(0.065)))
                        .frame(width: 28, height: 28)
                    Image(systemName: action.sfSymbol)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(isSelected ? .white : (isPriority ? .orange : .primary))
                }
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(highlightedTitle)
                    .font(.system(size: 13, weight: isSelected || isPriority ? .semibold : .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Text(action.subtitle)
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            if isSelected {
                if action.payload.hasPrefix("killport:") {
                    Text(OmniL10n.loc("⌘⌫ 结束"))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.red))
                } else {
                    Text(action.instantCopyValue != nil && isPriority ? OmniL10n.loc("↩ 复制") : "↩")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.accentColor))
                }
            } else {
                if let shortcut = action.shortcutLabel {
                    ShortcutBadge(text: shortcut)
                }
                if index < 9 {
                    Text("⌘\(index + 1)")
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 8.5, style: .continuous)
                .fill(isSelected ? Color.accentColor.opacity(0.22) : (isHovered ? Color.primary.opacity(0.06) : Color.clear))
        )
        .overlay(alignment: .leading) {
            if isSelected {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(Color.accentColor)
                    .frame(width: 3.5)
                    .padding(.vertical, 7)
                    .offset(x: -1)
            }
        }
        .onHover { isHovered = $0 }
    }
}
