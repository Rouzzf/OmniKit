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
    @State private var newTemplateName = ""
    @State private var newTemplatePrompt = ""
    @State private var newTemplateAction: AIQuickActionKind = .ask
    @State private var apiKeyDraft = ""
    @State private var hasAppliedInitialInput = false

    private var ai: AIAssistantService {
        appState.aiService
    }

    var body: some View {
        @Bindable var bindableAI = appState.aiService

        HStack(spacing: 0) {
            // Left Sidebar: Actions + History
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    OmniBadge(
                        text: ai.config.isReadyToRun ? ai.config.provider.title : OmniL10n.loc("待配置 API Key"),
                        color: ai.config.isReadyToRun ? .green : .orange,
                        showDot: true
                    )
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
                                ai.clearHistory()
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
                HStack(spacing: 6) {
                    OmniActionButton(title: OmniL10n.loc("新建对话"), systemImage: "square.and.pencil", role: .secondary, height: 28) {
                        ai.startNewConversation()
                    }

                    OmniActionButton(title: OmniL10n.loc("截图 OCR 总结"), systemImage: "text.viewfinder", role: .secondary, height: 28) {
                        appState.triggerOCRToAI()
                    }

                    OmniActionButton(title: OmniL10n.loc("截图识图"), systemImage: "photo.badge.sparkles", role: .secondary, height: 28) {
                        appState.triggerVisionToAI()
                    }

                    OmniPillToggle(
                        title: OmniL10n.loc("自定义模板"),
                        isOn: $showTemplatesBar,
                        systemImage: "text.badge.star"
                    )

                    OmniPillToggle(
                        title: OmniL10n.loc("模型与端点"),
                        isOn: $showProviderSettings,
                        systemImage: "slider.horizontal.3"
                    )

                    Spacer(minLength: 4)

                    if ai.isRunning {
                        OmniActionButton(title: OmniL10n.loc("停止生成"), systemImage: "stop.fill", role: .destructive, height: 28) {
                            ai.cancelCurrentRun()
                        }
                    } else {
                        OmniActionButton(title: OmniL10n.loc("发送给 AI"), systemImage: "sparkles", role: .primary, height: 28) {
                            ai.startRun(lang: appState.appLanguage)
                        }
                        .keyboardShortcut(.return, modifiers: .command)
                        .disabled(ai.draftInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && ai.pendingImageBase64 == nil)
                    }
                }

                if showTemplatesBar {
                    templatesCard
                }

                if showProviderSettings {
                    providerSettingsCard
                }

                // Error Banner
                if let err = ai.errorMessage, !err.isEmpty {
                    OmniCard(padding: 9, highlightBorder: Color.red.opacity(0.45)) {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.red)
                            Text(err)
                                .font(.system(size: 12))
                                .foregroundStyle(.primary)
                                .textSelection(.enabled)
                            Spacer()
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
                            Spacer()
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
                            OmniEmptyState(
                                icon: "sparkles",
                                title: OmniL10n.loc("本地 Ollama / 自带 API Key 智能助手"),
                                subtitle: OmniL10n.loc("支持多轮追问、Markdown 代码高亮复制、截图 OCR/识图，以及本机 Ollama 或 OpenAI/DeepSeek 接口")
                            )
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        } else {
                            ScrollViewReader { proxy in
                                ScrollView {
                                    LazyVStack(alignment: .leading, spacing: 10) {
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
            if !hasAppliedInitialInput, let initialInput, !initialInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                hasAppliedInitialInput = true
                if ai.activeMessages.isEmpty && !ai.isRunning && ai.draftInput.isEmpty {
                    ai.draftInput = initialInput
                }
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
            if ai.config.provider == .ollama && ai.detectedOllamaModels.isEmpty {
                _ = await ai.detectLocalOllamaModels()
            }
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

    private var providerSettingsCard: some View {
        OmniCard(padding: 12) {
            VStack(alignment: .leading, spacing: 9) {
                HStack(spacing: 10) {
                    Picker(OmniL10n.loc("提供商"), selection: Binding(
                        get: { ai.config.provider },
                        set: { ai.applyProviderPreset($0) }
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

                    OmniActionButton(
                        title: ai.isProbingOllama ? OmniL10n.loc("探测中…") : OmniL10n.loc("探测本机 Ollama"),
                        systemImage: "waveform.path.ecg",
                        role: .secondary,
                        height: 26
                    ) {
                        Task { _ = await ai.detectLocalOllamaModels() }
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

                    Menu {
                        Button(OmniL10n.loc("从翻译器导入配置")) {
                            ai.syncFromTranslatorConfig(appState.translationService.customAPI)
                            apiKeyDraft = ai.config.apiKey
                        }
                        Button(OmniL10n.loc("同步当前 AI 配置给翻译器")) {
                            appState.translationService.customAPI = ai.buildTranslatorConfig()
                            ToastHUDController.shared.show(message: OmniL10n.loc("已同步端点与模型至划词翻译器"), symbol: "checkmark.circle.fill", accent: .green)
                        }
                    } label: {
                        Label(OmniL10n.loc("翻译器同步"), systemImage: "arrow.triangle.2.circlepath")
                            .font(.system(size: 11))
                    }
                    .menuStyle(.borderlessButton)
                    .fixedSize()
                }

                if let status = ai.connectionTestStatus, !status.isEmpty {
                    Text(status)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                }

                if !ai.detectedOllamaModels.isEmpty {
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
