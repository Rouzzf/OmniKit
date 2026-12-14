import AppKit
import OmniKitCore
import SwiftUI

struct AIAssistantView: View {
    @Environment(\.colorScheme) private var colorScheme
    let appState: AppState
    var initialInput: String? = nil

    @State private var showProviderSettings = false
    @State private var showTemplatesBar = false
    @State private var showAddTemplateSheet = false
    @State private var showClearHistoryConfirm = false
    @State private var showSaveProfileSheet = false
    @State private var newProfileName = ""
    @State private var showReasoningDisclosure = false
    @State private var newTemplateName = ""
    @State private var newTemplatePrompt = ""
    @State private var newTemplateAction: AIQuickActionKind = .ask
    @State private var apiKeyDraft = ""
    @State private var hasAppliedInitialInput = false

    private var ai: AIAssistantService {
        appState.aiService
    }

    private var readinessBadgeConfig: (text: String, color: Color) {
        switch ai.readiness {
        case .ready(let provider, let model):
            return ("\(provider.title) · \(model)", .green)
        case .probing:
            return (OmniL10n.loc("正在检测本机 AI…"), .blue)
        case .missingAPIKey(let provider):
            return ("\(provider.title) · \(OmniL10n.loc("待填 Key"))", .orange)
        case .localOffline(let provider, _):
            return ("\(provider.title) · \(OmniL10n.loc("未启动"))", .orange)
        case .unconfigured:
            return (OmniL10n.loc("待配置 AI"), .orange)
        }
    }

    var body: some View {
        @Bindable var bindableAI = appState.aiService

        HStack(spacing: 0) {
            // Left Sidebar: Actions + History
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    let badge = readinessBadgeConfig
                    Button {
                        showProviderSettings.toggle()
                    } label: {
                        OmniBadge(
                            text: badge.text,
                            color: badge.color,
                            showDot: true
                        )
                    }
                    .buttonStyle(.plain)
                    .help(OmniL10n.loc("点击配置模型或 API Key"))
                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.top, 12)

                VStack(alignment: .leading, spacing: 4) {
                    Text(OmniL10n.loc("快捷场景"))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 12)

                    ForEach(AIQuickActionKind.allCases) { kind in
                        let selected = ai.selectedAction == kind
                        Button {
                            bindableAI.selectedAction = kind
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: kind.sfSymbol)
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(selected ? Color.accentColor : .secondary)
                                    .frame(width: 16)
                                Text(kind.title)
                                    .font(.system(size: 12.5, weight: selected ? .semibold : .regular))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.85)
                                Spacer()
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(selected ? Color.accentColor.opacity(0.15) : Color.clear)
                            )
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal, 8)
                    }
                }

                Divider().opacity(0.45).padding(.horizontal, 10)

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(OmniL10n.loc("历史对话"))
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        if !ai.history.isEmpty {
                            Button(OmniL10n.loc("清空")) {
                                showClearHistoryConfirm = true
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.horizontal, 12)

                    if ai.history.isEmpty {
                        Text(OmniL10n.loc("暂无对话记录"))
                            .font(.system(size: 11.5))
                            .foregroundStyle(.tertiary)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                    } else {
                        ScrollView {
                            LazyVStack(spacing: 4) {
                                ForEach(ai.history) { record in
                                    HStack(alignment: .top, spacing: 4) {
                                        Button {
                                            ai.loadRecord(record)
                                        } label: {
                                            VStack(alignment: .leading, spacing: 2) {
                                                HStack(spacing: 4) {
                                                    Image(systemName: record.action.sfSymbol)
                                                        .font(.system(size: 10))
                                                        .foregroundStyle(Color.accentColor)
                                                    Text(record.action.title)
                                                        .font(.system(size: 10.5, weight: .semibold))
                                                        .foregroundStyle(.secondary)
                                                        .lineLimit(1)
                                                    Spacer()
                                                    Text(record.model)
                                                        .font(.system(size: 9.5, design: .monospaced))
                                                        .foregroundStyle(.tertiary)
                                                        .lineLimit(1)
                                                }
                                                Text(record.input)
                                                    .font(.system(size: 11.5))
                                                    .foregroundStyle(.primary)
                                                    .lineLimit(2)
                                                    .frame(maxWidth: .infinity, alignment: .leading)
                                            }
                                        }
                                        .buttonStyle(.plain)

                                        Button {
                                            ai.deleteHistoryRecord(id: record.id)
                                        } label: {
                                            Image(systemName: "xmark")
                                                .font(.system(size: 9, weight: .semibold))
                                                .foregroundStyle(.tertiary)
                                                .padding(3)
                                        }
                                        .buttonStyle(.plain)
                                        .help(OmniL10n.loc("删除此记录"))
                                    }
                                    .padding(7)
                                    .background(
                                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                                            .fill(ai.activeHistoryRecordID == record.id ? Color.accentColor.opacity(0.14) : OmniPalette.subtleSurface(colorScheme))
                                    )
                                }
                            }
                            .padding(.horizontal, 8)
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(width: 224)
            .background(OmniPalette.subtleSurface(colorScheme))

            Divider().opacity(0.5)

            // Right Main Panel
            VStack(spacing: 10) {
                // Top Action Strip
                let leftControlsRow = HStack(spacing: 6) {
                    OmniActionButton(title: OmniL10n.loc("新建对话"), systemImage: "square.and.pencil", role: .secondary, height: 28) {
                        ai.startNewConversation()
                    }
                    .keyboardShortcut("n", modifiers: .command)
                    .fixedSize()

                    Menu {
                        Button {
                            appState.triggerOCRToAI()
                        } label: {
                            Label(OmniL10n.loc("截图 OCR 总结"), systemImage: "text.viewfinder")
                        }
                        Button {
                            appState.triggerVisionToAI()
                        } label: {
                            Label(OmniL10n.loc("截图识图"), systemImage: "sparkle.magnifyingglass")
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "viewfinder")
                                .font(.system(size: 11))
                            Text(OmniL10n.loc("截图"))
                                .font(.system(size: 12, weight: .medium))
                        }
                        .padding(.horizontal, 9)
                        .frame(height: 28)
                        .background(Capsule().fill(OmniPalette.subtleSurface(colorScheme)))
                        .overlay(Capsule().strokeBorder(OmniPalette.borderColor(colorScheme), lineWidth: 0.75))
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()

                    OmniPillToggle(
                        title: OmniL10n.loc("自定义模板"),
                        isOn: $showTemplatesBar,
                        systemImage: "text.badge.star"
                    )
                    .fixedSize()

                    OmniPillToggle(
                        title: OmniL10n.loc("模型与端点"),
                        isOn: $showProviderSettings,
                        systemImage: "slider.horizontal.3"
                    )
                    .fixedSize()

                    Menu {
                        ForEach(ai.savedProfiles) { prof in
                            let isCurrent = ai.activeSavedProfileID == prof.id
                                || (ai.activeSavedProfileID == nil
                                    && prof.provider == ai.config.provider
                                    && prof.model == ai.config.model
                                    && prof.baseURL == ai.config.baseURL
                                    && prof.temperature == ai.config.temperature
                                    && prof.customSystemPrompt == ai.config.customSystemPrompt)
                            Button {
                                ai.activateSavedProfile(prof)
                            } label: {
                                if isCurrent {
                                    Label("\(prof.name) (\(prof.model))", systemImage: "checkmark")
                                } else {
                                    Text("\(prof.name) (\(prof.model))")
                                }
                            }
                        }
                        if !ai.savedProfiles.isEmpty {
                            Divider()
                        }
                        Button {
                            if ai.config.provider.requiresAPIKey {
                                let cleanDraft = apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                                if !cleanDraft.isEmpty && ai.config.apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                    ai.config.apiKey = cleanDraft
                                }
                            }
                            newProfileName = "\(ai.config.provider.title) · \(ai.config.model)"
                            showSaveProfileSheet = true
                        } label: {
                            Label(OmniL10n.loc("保存当前为配置档…"), systemImage: "plus.circle")
                        }
                        if !ai.savedProfiles.isEmpty {
                            Menu(OmniL10n.loc("删除配置档")) {
                                ForEach(ai.savedProfiles) { prof in
                                    Button(prof.name, role: .destructive) {
                                        ai.deleteSavedProfile(id: prof.id)
                                    }
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "person.crop.rectangle.stack")
                                .font(.system(size: 11))
                            Text(OmniL10n.loc("配置档"))
                                .font(.system(size: 12, weight: .medium))
                        }
                        .padding(.horizontal, 9)
                        .frame(height: 28)
                        .background(Capsule().fill(OmniPalette.subtleSurface(colorScheme)))
                        .overlay(Capsule().strokeBorder(OmniPalette.borderColor(colorScheme), lineWidth: 0.75))
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }

                HStack(spacing: 8) {
                    ViewThatFits(in: .horizontal) {
                        leftControlsRow
                        ScrollView(.horizontal, showsIndicators: false) {
                            leftControlsRow
                        }
                    }

                    Spacer(minLength: 4)

                    if ai.isRunning {
                        OmniActionButton(title: OmniL10n.loc("停止生成"), systemImage: "stop.fill", role: .destructive, height: 28) {
                            ai.cancelCurrentRun()
                        }
                        .keyboardShortcut(.escape, modifiers: [])
                        .fixedSize()
                    } else {
                        OmniActionButton(title: OmniL10n.loc("发送给 AI"), systemImage: "sparkles", role: .primary, height: 28) {
                            ai.startRun(lang: appState.appLanguage)
                        }
                        .keyboardShortcut(.return, modifiers: .command)
                        .disabled(ai.draftInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && ai.pendingImageBase64 == nil)
                        .fixedSize()
                    }
                }

                if showTemplatesBar {
                    templatesCard
                }

                if showProviderSettings {
                    providerSettingsCard
                }

                // Error Banner with Actionable Recovery
                if let err = ai.errorMessage, !err.isEmpty {
                    OmniCard(padding: 9, highlightBorder: Color.red.opacity(0.45)) {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.red)
                            Text(err)
                                .font(.system(size: 12))
                                .foregroundStyle(.primary)
                                .textSelection(.enabled)
                                .lineLimit(3)
                            Spacer()
                            OmniActionButton(title: OmniL10n.loc("配置模型"), role: .secondary, height: 22) {
                                showProviderSettings = true
                            }
                            if ai.activeMessages.contains(where: { $0.role == "user" }) && !ai.isRunning {
                                OmniActionButton(title: OmniL10n.loc("重试"), systemImage: "arrow.clockwise", role: .secondary, height: 22) {
                                    ai.regenerateLastReply(lang: appState.appLanguage)
                                }
                            }
                            Button {
                                ai.errorMessage = nil
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                // Multi-turn Conversation Transcript Area
                OmniCard(padding: 12) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            OmniBadge(
                                text: ai.isRunning ? OmniL10n.loc("正在流式生成…") : "\(ai.selectedAction.title) · \(ai.config.model)",
                                color: ai.isRunning ? .blue : .purple,
                                showDot: ai.isRunning
                            )
                            if let ms = ai.lastRunLatencyMs, !ai.isRunning, !ai.activeMessages.isEmpty {
                                Text("\(ms) ms")
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(.tertiary)
                            }
                            Spacer()
                            if ai.config.provider == .ollama && !ai.detectedOllamaModels.isEmpty {
                                Menu {
                                    ForEach(ai.detectedOllamaModels, id: \.self) { name in
                                        Button {
                                            ai.config.model = name
                                        } label: {
                                            if ai.config.model == name {
                                                Label(name, systemImage: "checkmark")
                                            } else {
                                                Text(name)
                                            }
                                        }
                                    }
                                } label: {
                                    Label(ai.config.model, systemImage: "cpu")
                                        .font(.system(size: 11, weight: .medium))
                                }
                                .menuStyle(.borderlessButton)
                                .fixedSize()
                            }
                            if !ai.activeMessages.isEmpty && !ai.isRunning {
                                OmniActionButton(title: OmniL10n.loc("重新生成"), systemImage: "arrow.clockwise", role: .secondary, height: 22) {
                                    ai.regenerateLastReply(lang: appState.appLanguage)
                                }
                            }
                            if let lastAssistant = ai.activeMessages.last(where: { $0.role == "assistant" && !$0.content.isEmpty }) {
                                CopyActionButton(title: OmniL10n.loc("复制结果"), valueToCopy: lastAssistant.content)
                            }
                        }

                        Divider().opacity(0.4)

                        if ai.activeMessages.isEmpty {
                            if !ai.isEffectivelyReady && !showProviderSettings {
                                guidedSetupCard
                            } else if !ai.isEffectivelyReady {
                                OmniEmptyState(
                                    icon: "slider.horizontal.3",
                                    title: OmniL10n.loc("请在上方完成模型配置"),
                                    subtitle: OmniL10n.loc("填写 API Key 或探测本机 Ollama 模型后即可开始对话")
                                )
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                            } else {
                                OmniEmptyState(
                                    icon: "sparkles",
                                    title: OmniL10n.loc("AI 已就绪 · 在下方输入问题或使用快捷模板"),
                                    subtitle: OmniL10n.loc("支持多轮追问、Markdown 代码高亮复制、截图 OCR/识图，以及统一翻译后端共享")
                                )
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                            }
                        } else {
                            ScrollViewReader { proxy in
                                ScrollView {
                                    LazyVStack(alignment: .leading, spacing: 10) {
                                        if !ai.currentReasoning.isEmpty {
                                            DisclosureGroup(
                                                isExpanded: $showReasoningDisclosure,
                                                content: {
                                                    Text(ai.currentReasoning)
                                                        .font(.system(size: 11.5))
                                                        .foregroundStyle(.secondary)
                                                        .textSelection(.enabled)
                                                        .padding(.top, 4)
                                                },
                                                label: {
                                                    Label(OmniL10n.loc("思考过程 (Reasoning)"), systemImage: "brain.head.profile")
                                                        .font(.system(size: 11, weight: .semibold))
                                                        .foregroundStyle(.secondary)
                                                }
                                            )
                                            .padding(8)
                                            .background(RoundedRectangle(cornerRadius: 8).fill(OmniPalette.subtleSurface(colorScheme)))
                                        }
                                        ForEach(ai.activeMessages) { msg in
                                            conversationBubble(msg)
                                                .id(msg.id)
                                        }
                                    }
                                    .padding(.vertical, 4)
                                }
                                .onChange(of: ai.activeMessages.count) { _, _ in
                                    if let lastID = ai.activeMessages.last?.id {
                                        proxy.scrollTo(lastID, anchor: .bottom)
                                    }
                                }
                                .onChange(of: ai.currentOutput) { _, _ in
                                    if let lastID = ai.activeMessages.last?.id {
                                        proxy.scrollTo(lastID, anchor: .bottom)
                                    }
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }

                // Bottom Input Composer
                OmniCard(padding: 10) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            if let previewImg = ai.pendingImagePreview {
                                HStack(spacing: 6) {
                                    Image(nsImage: previewImg)
                                        .resizable()
                                        .aspectRatio(contentMode: .fill)
                                        .frame(width: 28, height: 20)
                                        .clipShape(RoundedRectangle(cornerRadius: 4))
                                    Text(OmniL10n.loc("已附带截图"))
                                        .font(.system(size: 11, weight: .medium))
                                        .foregroundStyle(.purple)
                                    Button {
                                        ai.clearPendingImage()
                                    } label: {
                                        Image(systemName: "xmark.circle.fill")
                                            .font(.system(size: 11))
                                            .foregroundStyle(.secondary)
                                    }
                                    .buttonStyle(.plain)
                                }
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(Capsule().fill(Color.purple.opacity(0.14)))
                            }

                            Button {
                                if let text = NSPasteboard.general.string(forType: .string), !text.isEmpty {
                                    if bindableAI.draftInput.isEmpty {
                                        bindableAI.draftInput = text
                                    } else {
                                        bindableAI.draftInput += "\n" + text
                                    }
                                }
                            } label: {
                                Label(OmniL10n.loc("粘贴剪贴板"), systemImage: "clipboard")
                                    .font(.system(size: 11, weight: .medium))
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(.secondary)

                            Spacer()
                            Text("⌘↩ \(OmniL10n.loc("发送"))")
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(.tertiary)
                        }

                        TextEditor(text: $bindableAI.draftInput)
                            .font(.system(size: 13))
                            .frame(minHeight: 68, maxHeight: 110)
                            .scrollContentBackground(.hidden)
                    }
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear {
            apiKeyDraft = ai.config.apiKey
            if ai.requestExpandSetup {
                if ai.isEffectivelyReady || !ai.activeMessages.isEmpty {
                    showProviderSettings = true
                }
                ai.requestExpandSetup = false
            }
            if !hasAppliedInitialInput, let initialInput, !initialInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                hasAppliedInitialInput = true
                if ai.activeMessages.isEmpty && !ai.isRunning && ai.draftInput.isEmpty {
                    ai.draftInput = initialInput
                }
            }
        }
        .onChange(of: ai.requestExpandSetup) { _, want in
            if want {
                if ai.isEffectivelyReady || !ai.activeMessages.isEmpty {
                    showProviderSettings = true
                }
                ai.requestExpandSetup = false
            }
        }
        .onChange(of: ai.config.provider) { _, _ in
            apiKeyDraft = ai.config.apiKey
        }
        .onChange(of: ai.config.apiKey) { _, newKey in
            if apiKeyDraft != newKey {
                apiKeyDraft = newKey
            }
        }
        .task {
            if !ai.config.provider.requiresAPIKey && ai.detectedOllamaModels.isEmpty {
                _ = await ai.detectLocalModels(silent: true)
            }
        }
        .alert(OmniL10n.loc("清空 AI 对话历史？"), isPresented: $showClearHistoryConfirm) {
            Button(OmniL10n.loc("取消"), role: .cancel) {}
            Button(OmniL10n.loc("确认清空"), role: .destructive) {
                ai.clearHistory()
            }
        } message: {
            Text(OmniL10n.loc("将永久移除左侧全部历史会话记录，无法恢复。"))
        }
        .sheet(isPresented: $showAddTemplateSheet) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(OmniL10n.loc("新建自定义 Prompt 模板"))
                        .font(.system(size: 14, weight: .bold))
                    Spacer()
                    OmniActionButton(title: OmniL10n.loc("关闭"), role: .secondary, height: 24) {
                        showAddTemplateSheet = false
                    }
                }
                OmniTextField(placeholder: OmniL10n.loc("模板名称（如 周报润色）"), text: $newTemplateName)
                Picker(OmniL10n.loc("默认场景"), selection: $newTemplateAction) {
                    ForEach(AIQuickActionKind.allCases) { kind in
                        Text(kind.title).tag(kind)
                    }
                }
                .frame(width: 240)
                TextEditor(text: $newTemplatePrompt)
                    .font(.system(size: 12.5))
                    .frame(height: 110)
                    .padding(6)
                    .background(RoundedRectangle(cornerRadius: 8).fill(OmniPalette.subtleSurface(colorScheme)))
                Text(OmniL10n.loc("提示：支持 {{clipboard}} 与 {{input}} 变量占位符"))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                HStack {
                    Spacer()
                    OmniActionButton(title: OmniL10n.loc("保存模板"), role: .primary, height: 26) {
                        let name = newTemplateName.trimmingCharacters(in: .whitespacesAndNewlines)
                        let prompt = newTemplatePrompt.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !name.isEmpty, !prompt.isEmpty else { return }
                        ai.addTemplate(AIPromptTemplate(name: name, prompt: prompt, action: newTemplateAction))
                        showAddTemplateSheet = false
                    }
                }
            }
            .padding(16)
            .frame(width: 440, height: 310)
        }
        .sheet(isPresented: $showSaveProfileSheet) {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(OmniL10n.loc("保存 AI 模型配置档"))
                        .font(.system(size: 14, weight: .bold))
                    Spacer()
                    OmniActionButton(title: OmniL10n.loc("关闭"), role: .secondary, height: 24) {
                        showSaveProfileSheet = false
                    }
                }
                Text(OmniL10n.locf("将当前端点 %@ 与模型 %@ 存为一键切换配置档（API Key 存入钥匙串）", ai.config.baseURL, ai.config.model))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                OmniTextField(placeholder: OmniL10n.loc("配置档名称（如 本地隐私 / DeepSeek 编码）"), text: $newProfileName)
                HStack {
                    Spacer()
                    OmniActionButton(title: OmniL10n.loc("保存"), role: .primary, height: 26) {
                        let trimmed = newProfileName.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !trimmed.isEmpty else { return }
                        ai.saveCurrentAsProfile(name: trimmed)
                        showSaveProfileSheet = false
                        ToastHUDController.shared.show(message: OmniL10n.locf("已保存配置档：%@", trimmed), symbol: "checkmark.circle.fill", accent: .green)
                    }
                    .disabled(newProfileName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .padding(16)
            .frame(width: 420, height: 180)
        }
    }

    @ViewBuilder
    private func conversationBubble(_ msg: AIConversationMessage) -> some View {
        let isUser = msg.role == "user"
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: isUser ? "person.crop.circle.fill" : "sparkles")
                    .font(.system(size: 11.5))
                    .foregroundStyle(isUser ? Color.secondary : Color.purple)
                Text(isUser ? OmniL10n.loc("你") : "OmniKit AI")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(isUser ? Color.secondary : Color.purple)
                if msg.hasImageAttachment {
                    OmniBadge(text: OmniL10n.loc("含截图"), color: .purple)
                }
                Spacer()
                if !msg.content.isEmpty {
                    CopyActionButton(title: OmniL10n.loc("复制"), valueToCopy: msg.content)
                }
            }

            if let thumbB64 = msg.imageThumbnailBase64,
               let data = Data(base64Encoded: thumbB64),
               let nsImg = NSImage(data: data) {
                Image(nsImage: nsImg)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: 220, maxHeight: 140)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.75)
                    )
            }

            if !isUser, let reasoning = msg.reasoning, !reasoning.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                DisclosureGroup {
                    Text(reasoning)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, 4)
                } label: {
                    Label(OmniL10n.loc("查看思考过程"), systemImage: "brain.head.profile")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.purple)
                }
            }

            if isUser {
                Text(msg.content)
                    .font(.system(size: 13))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                OmniMarkdownView(markdown: msg.content, appLanguage: appState.appLanguage)
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(isUser ? Color.primary.opacity(colorScheme == .dark ? 0.06 : 0.04) : Color.purple.opacity(colorScheme == .dark ? 0.08 : 0.05))
        )
    }

    private var templatesCard: some View {
        OmniCard(padding: 10) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(OmniL10n.loc("Prompt 快捷模板（点击填入，支持 {{clipboard}}）"))
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    OmniActionButton(title: OmniL10n.loc("新增模板"), systemImage: "plus", role: .secondary, height: 22) {
                        newTemplateName = ""
                        newTemplatePrompt = ""
                        newTemplateAction = .ask
                        showAddTemplateSheet = true
                    }
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(ai.customTemplates) { tpl in
                            HStack(spacing: 5) {
                                Button {
                                    let clip = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                                    ai.selectedAction = tpl.action
                                    ai.draftInput = tpl.render(input: ai.draftInput, clipboard: clip)
                                } label: {
                                    Label(tpl.name, systemImage: tpl.sfSymbol)
                                        .font(.system(size: 11.5, weight: .medium))
                                }
                                .buttonStyle(.plain)

                                if !tpl.id.hasPrefix("preset.") {
                                    Button {
                                        ai.removeTemplate(id: tpl.id)
                                    } label: {
                                        Image(systemName: "xmark")
                                            .font(.system(size: 9))
                                            .foregroundStyle(.tertiary)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, 9)
                            .padding(.vertical, 5)
                            .background(Capsule().fill(OmniPalette.subtleSurface(colorScheme)))
                        }
                    }
                }
            }
        }
    }

    private var guidedSetupCard: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color.purple.opacity(0.16))
                            .frame(width: 36, height: 36)
                        Image(systemName: "sparkles")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.purple)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(OmniL10n.loc("30 秒配置你的 AI 助手"))
                            .font(.system(size: 14.5, weight: .bold))
                        Text(OmniL10n.loc("配好后，截图 OCR/识图、剪贴板、开发工具、批量重命名、系统排障等将自动激活深度 AI 能力（与翻译器共用配置）"))
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }

                HStack(alignment: .top, spacing: 12) {
                    // Route A: Cloud API (BYOK)
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 6) {
                            Image(systemName: "key.fill")
                                .foregroundStyle(.blue)
                            Text(OmniL10n.loc("方式一：云端 API Key（推荐）"))
                                .font(.system(size: 13, weight: .semibold))
                        }

                        HStack(spacing: 5) {
                            ForEach([AIProviderPreset.deepSeek, .openAI, .openRouter, .custom], id: \.rawValue) { preset in
                                let selected = ai.config.provider == preset
                                Button {
                                    ai.applyProviderPreset(preset)
                                    apiKeyDraft = ai.config.apiKey
                                } label: {
                                    Text(preset.title)
                                        .font(.system(size: 11, weight: selected ? .semibold : .medium))
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 4)
                                        .background(Capsule().fill(selected ? Color.accentColor : OmniPalette.subtleSurface(colorScheme)))
                                        .foregroundStyle(selected ? .white : .primary)
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        if ai.config.provider.requiresAPIKey {
                            OmniTextField(
                                placeholder: "Base URL",
                                text: Binding(
                                    get: { ai.config.baseURL },
                                    set: { ai.config.baseURL = $0 }
                                )
                            )
                            OmniTextField(
                                placeholder: OmniL10n.loc("模型名 (如 deepseek-chat / gpt-4o-mini)"),
                                text: Binding(
                                    get: { ai.config.model },
                                    set: { ai.config.model = $0 }
                                )
                            )
                            SecureField(OmniL10n.loc("粘贴 API Key (sk-...) · 加密存入 macOS 钥匙串"), text: $apiKeyDraft)
                                .textFieldStyle(.roundedBorder)
                                .onChange(of: apiKeyDraft) { _, newValue in
                                    let trimmed = newValue.trimmingCharacters(in: .whitespacesAndNewlines)
                                    if ai.config.apiKey != trimmed {
                                        ai.config.apiKey = trimmed
                                    }
                                }
                                .onSubmit {
                                    ai.config.apiKey = apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                                    ai.commitAPIKeyNow()
                                    Task {
                                        let ok = await ai.testConnection(lang: appState.appLanguage)
                                        if ok { showProviderSettings = false }
                                    }
                                }
                        } else {
                            Text(OmniL10n.loc("点击上方任意云端厂商（如 DeepSeek / OpenAI），输入 Key 即可立即开启。"))
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        }

                        HStack(spacing: 8) {
                            OmniActionButton(
                                title: ai.isTestingConnection ? OmniL10n.loc("验证中…") : OmniL10n.loc("测试连通性并启用"),
                                systemImage: "checkmark.seal.fill",
                                role: .primary,
                                height: 28
                            ) {
                                ai.config.apiKey = apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                                ai.commitAPIKeyNow()
                                Task {
                                    let ok = await ai.testConnection(lang: appState.appLanguage)
                                    if ok { showProviderSettings = false }
                                }
                            }
                            .disabled(!ai.config.provider.requiresAPIKey || (ai.config.effectivelyRequiresAPIKey && apiKeyDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty))
                        }

                        if ai.config.provider.requiresAPIKey,
                           let status = ai.connectionTestStatus,
                           !status.isEmpty {
                            Text(status)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(status.contains("ms") ? Color.green : Color.orange)
                        }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 10).fill(OmniPalette.subtleSurface(colorScheme)))

                    // Route B: Local Zero-Cost Ollama / LM Studio
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 6) {
                            Image(systemName: "desktopcomputer")
                                .foregroundStyle(.green)
                            Text(OmniL10n.loc("方式二：本机免费开源模型"))
                                .font(.system(size: 13, weight: .semibold))
                        }

                        HStack(spacing: 6) {
                            Button {
                                ai.applyProviderPreset(.ollama)
                            } label: {
                                Text("Ollama")
                                    .font(.system(size: 11, weight: ai.config.provider == .ollama ? .semibold : .medium))
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 4)
                                    .background(Capsule().fill(ai.config.provider == .ollama ? Color.green.opacity(0.22) : OmniPalette.subtleSurface(colorScheme)))
                                    .foregroundStyle(ai.config.provider == .ollama ? .green : .primary)
                            }
                            .buttonStyle(.plain)

                            Button {
                                ai.applyProviderPreset(.lmStudio)
                            } label: {
                                Text("LM Studio")
                                    .font(.system(size: 11, weight: ai.config.provider == .lmStudio ? .semibold : .medium))
                                    .padding(.horizontal, 9)
                                    .padding(.vertical, 4)
                                    .background(Capsule().fill(ai.config.provider == .lmStudio ? Color.green.opacity(0.22) : OmniPalette.subtleSurface(colorScheme)))
                                    .foregroundStyle(ai.config.provider == .lmStudio ? .green : .primary)
                            }
                            .buttonStyle(.plain)
                        }

                        Text(ai.config.provider == .lmStudio
                             ? OmniL10n.loc("确保 LM Studio Local Server 已在 1234 端口运行。")
                             : OmniL10n.loc("数据完全不离开本机、零 API 费用。首次使用可运行命令安装并拉取模型："))
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)

                        if ai.config.provider != .lmStudio {
                            HStack(spacing: 6) {
                                Text("brew install ollama && ollama pull qwen2.5:7b")
                                    .font(.system(size: 11, design: .monospaced))
                                    .textSelection(.enabled)
                                    .lineLimit(1)
                                Spacer()
                                CopyActionButton(title: OmniL10n.loc("复制"), valueToCopy: "brew install ollama && ollama pull qwen2.5:7b", compact: true)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 7).fill(Color.primary.opacity(0.05)))
                        }

                        HStack(spacing: 8) {
                            OmniActionButton(
                                title: ai.isProbingOllama ? OmniL10n.loc("探测中…") : OmniL10n.loc("重新探测本机服务"),
                                systemImage: "waveform.path.ecg",
                                role: .secondary,
                                height: 28
                            ) {
                                if ai.config.provider.requiresAPIKey {
                                    ai.applyProviderPreset(.ollama)
                                }
                                Task { _ = await ai.detectLocalModels() }
                            }
                            OmniActionButton(title: OmniL10n.loc("下载 Ollama"), systemImage: "safari", role: .secondary, height: 28) {
                                if let url = URL(string: "https://ollama.com/download") {
                                    NSWorkspace.shared.open(url)
                                }
                            }
                        }

                        if let status = ai.connectionTestStatus, !status.isEmpty {
                            Text(status)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 10).fill(OmniPalette.subtleSurface(colorScheme)))
                }
            }
            .padding(6)
        }
    }

    private var providerSettingsCard: some View {
        OmniCard(padding: 12) {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 10) {
                    Picker(OmniL10n.loc("提供商"), selection: Binding(
                        get: { ai.config.provider },
                        set: {
                            ai.applyProviderPreset($0)
                            apiKeyDraft = ai.config.apiKey
                        }
                    )) {
                        ForEach(AIProviderPreset.allCases) { p in
                            Text(p.title).tag(p)
                        }
                    }
                    .frame(width: 205)

                    OmniTextField(
                        placeholder: "Base URL (e.g. http://127.0.0.1:11434/v1)",
                        text: Binding(
                            get: { ai.config.baseURL },
                            set: { ai.config.baseURL = $0 }
                        )
                    )
                }

                HStack(spacing: 10) {
                    OmniTextField(
                        placeholder: OmniL10n.loc("模型名 (如 qwen2.5:7b / gpt-4o-mini)"),
                        text: Binding(
                            get: { ai.config.model },
                            set: { ai.config.model = $0 }
                        )
                    )

                    if ai.config.provider.requiresAPIKey {
                        SecureField("API Key (sk-...)", text: $apiKeyDraft)
                            .textFieldStyle(.roundedBorder)
                            .onChange(of: apiKeyDraft) { _, val in
                                ai.config.apiKey = val
                            }
                    }

                    if !ai.config.effectivelyRequiresAPIKey {
                        OmniActionButton(
                            title: ai.isProbingOllama ? OmniL10n.loc("探测中…") : OmniL10n.loc("探测本机模型"),
                            systemImage: "waveform.path.ecg",
                            role: .secondary,
                            height: 26
                        ) {
                            Task { _ = await ai.detectLocalModels() }
                        }
                    }

                    OmniActionButton(
                        title: ai.isTestingConnection ? OmniL10n.loc("测速中…") : OmniL10n.loc("测试连通性"),
                        systemImage: "bolt.horizontal.circle",
                        role: .secondary,
                        height: 26
                    ) {
                        Task { await ai.testConnection(lang: appState.appLanguage) }
                    }
                }

                HStack(spacing: 10) {
                    Text(OmniL10n.locf("随机性 (Temperature): %@", String(format: "%.1f", ai.config.temperature)))
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                        .frame(width: 175, alignment: .leading)

                    Slider(
                        value: Binding(
                            get: { ai.config.temperature },
                            set: { ai.config.temperature = $0 }
                        ),
                        in: 0.0...1.5,
                        step: 0.1
                    )
                    .frame(width: 120)

                    OmniTextField(
                        placeholder: OmniL10n.loc("自定义 System Prompt（留空则按场景默认）"),
                        text: Binding(
                            get: { ai.config.customSystemPrompt },
                            set: { ai.config.customSystemPrompt = $0 }
                        )
                    )

                    Toggle(OmniL10n.loc("翻译器默认使用统一 AI 引擎"), isOn: Binding(
                        get: { appState.translationService.backendMode == .unifiedOmniAI },
                        set: { appState.translationService.backendMode = $0 ? .unifiedOmniAI : .freeEngines }
                    ))
                    .toggleStyle(.switch)
                    .controlSize(.small)
                }

                if let status = ai.connectionTestStatus, !status.isEmpty {
                    Text(status)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }

                if !ai.config.effectivelyRequiresAPIKey && !ai.detectedOllamaModels.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            Text(OmniL10n.loc("本机模型:"))
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                            ForEach(ai.detectedOllamaModels, id: \.self) { name in
                                Button(name) {
                                    ai.config.model = name
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        }
                    }
                }
            }
        }
    }
}

struct OmniMarkdownView: View {
    @Environment(\.colorScheme) private var colorScheme
    let markdown: String
    let appLanguage: AppLanguage
    var onToggleChecklistLine: ((Int) -> Void)? = nil

    private var blocks: [OmniMarkdownBlock] {
        OmniMarkdownParser.parse(markdown)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(blocks) { block in
                switch block {
                case .heading(_, let level, let text):
                    Text(inlineAttributed(text))
                        .font(.system(size: level == 1 ? 15 : (level == 2 ? 14 : 13.5), weight: .bold))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                case .bulletList(_, let items):
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                            HStack(alignment: .top, spacing: 6) {
                                Text("•")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundStyle(.purple)
                                Text(inlineAttributed(item))
                                    .font(.system(size: 13))
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                case .checklist(_, let items):
                    VStack(alignment: .leading, spacing: 5) {
                        ForEach(items) { item in
                            HStack(alignment: .top, spacing: 7) {
                                Button {
                                    onToggleChecklistLine?(item.lineIndex)
                                } label: {
                                    Image(systemName: item.isChecked ? "checkmark.square.fill" : "square")
                                        .font(.system(size: 13))
                                        .foregroundStyle(item.isChecked ? Color.green : Color.secondary)
                                }
                                .buttonStyle(.plain)
                                .disabled(onToggleChecklistLine == nil)

                                Text(inlineAttributed(item.text))
                                    .font(.system(size: 13))
                                    .strikethrough(item.isChecked)
                                    .foregroundStyle(item.isChecked ? .secondary : .primary)
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                case .blockquote(_, let text):
                    HStack(spacing: 8) {
                        RoundedRectangle(cornerRadius: 1.5)
                            .fill(Color.purple.opacity(0.65))
                            .frame(width: 3)
                        Text(inlineAttributed(text))
                            .font(.system(size: 12.5))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .padding(.vertical, 2)
                case .divider:
                    Divider().opacity(0.55)
                case .code(_, let lang, let code):
                    VStack(alignment: .leading, spacing: 0) {
                        HStack {
                            Text(lang.isEmpty ? "code" : lang)
                                .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                                .foregroundStyle(.secondary)
                            Spacer()
                            CopyActionButton(title: OmniL10n.loc("复制代码", lang: appLanguage), valueToCopy: code)
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(Color.primary.opacity(colorScheme == .dark ? 0.09 : 0.06))

                        ScrollView(.horizontal, showsIndicators: true) {
                            Text(code)
                                .font(.system(size: 12, design: .monospaced))
                                .textSelection(.enabled)
                                .padding(10)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(OmniPalette.subtleSurface(colorScheme))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.10), lineWidth: 0.7)
                    )
                case .paragraph(_, let text):
                    Text(inlineAttributed(text))
                        .font(.system(size: 13))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private func inlineAttributed(_ raw: String) -> AttributedString {
        if let attr = try? AttributedString(markdown: raw, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)) {
            return attr
        }
        return AttributedString(raw)
    }
}
