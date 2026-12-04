import AppKit
import OmniKitCore
import SwiftUI

struct AIAssistantView: View {
    @Environment(\.colorScheme) private var colorScheme
    let appState: AppState
    var initialInput: String? = nil

    @State private var showProviderSettings = false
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
                                        .padding(7)
                                        .background(
                                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                                .fill(OmniPalette.subtleSurface(colorScheme))
                                        )
                                    }
                                    .buttonStyle(.plain)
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
            VStack(spacing: 12) {
                // Top Action Strip
                HStack(spacing: 8) {
                    OmniActionButton(title: OmniL10n.loc("粘贴剪贴板"), systemImage: "clipboard", role: .secondary, height: 28) {
                        if let text = NSPasteboard.general.string(forType: .string), !text.isEmpty {
                            bindableAI.draftInput = text
                        }
                    }

                    OmniActionButton(title: OmniL10n.loc("截图 OCR 总结"), systemImage: "text.viewfinder", role: .secondary, height: 28) {
                        appState.triggerOCRToAI()
                    }

                    OmniPillToggle(
                        title: OmniL10n.loc("模型与端点"),
                        isOn: $showProviderSettings,
                        systemImage: "slider.horizontal.3"
                    )

                    Spacer()

                    if ai.isRunning {
                        OmniActionButton(title: OmniL10n.loc("停止生成"), systemImage: "stop.fill", role: .destructive, height: 28) {
                            ai.cancelCurrentRun()
                        }
                    } else {
                        OmniActionButton(title: OmniL10n.loc("发送给 AI"), systemImage: "sparkles", role: .primary, height: 28) {
                            ai.startRun(lang: appState.appLanguage)
                        }
                        .disabled(ai.draftInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }

                if showProviderSettings {
                    providerSettingsCard
                }

                // Input Editor
                OmniCard(padding: 10) {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text("\(ai.selectedAction.title) · \(ai.config.model)")
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(.secondary)
                            Spacer()
                            Text("⌘↩ \(OmniL10n.loc("发送"))")
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(.tertiary)
                        }

                        TextEditor(text: $bindableAI.draftInput)
                            .font(.system(size: 13))
                            .frame(minHeight: 110, maxHeight: 150)
                            .scrollContentBackground(.hidden)
                    }
                }

                // Error Banner
                if let err = ai.errorMessage, !err.isEmpty {
                    OmniCard(padding: 10, highlightBorder: Color.red.opacity(0.45)) {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.red)
                            Text(err)
                                .font(.system(size: 12))
                                .foregroundStyle(.primary)
                                .textSelection(.enabled)
                            Spacer()
                        }
                    }
                }

                // Output Card
                OmniCard(padding: 12) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            OmniBadge(
                                text: ai.isRunning ? OmniL10n.loc("正在流式生成…") : OmniL10n.loc("AI 输出"),
                                color: ai.isRunning ? .blue : .purple,
                                showDot: ai.isRunning
                            )
                            Spacer()
                            if !ai.currentOutput.isEmpty {
                                CopyActionButton(title: OmniL10n.loc("复制结果"), valueToCopy: ai.currentOutput)
                            }
                        }

                        Divider().opacity(0.4)

                        if ai.currentOutput.isEmpty {
                            OmniEmptyState(
                                icon: "sparkles",
                                title: OmniL10n.loc("本地 Ollama / 自带 API Key 智能助手"),
                                subtitle: OmniL10n.loc("支持本机 Ollama 零费用运行，或接入 OpenAI / DeepSeek / OpenRouter 端点处理文本、代码、报错与截图 OCR")
                            )
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                        } else {
                            ScrollView {
                                Text(ai.currentOutput)
                                    .font(.system(size: 13))
                                    .textSelection(.enabled)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.vertical, 4)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .onAppear {
            apiKeyDraft = ai.config.apiKey
            if !hasAppliedInitialInput, let initialInput, !initialInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                hasAppliedInitialInput = true
                ai.draftInput = initialInput
            }
        }
        .task {
            if ai.config.provider == .ollama {
                _ = await ai.detectLocalOllamaModels()
            }
        }
    }

    private var providerSettingsCard: some View {
        OmniCard(padding: 12) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    Picker(OmniL10n.loc("提供商"), selection: Binding(
                        get: { ai.config.provider },
                        set: { ai.applyProviderPreset($0) }
                    )) {
                        ForEach(AIProviderPreset.allCases) { p in
                            Text(p.title).tag(p)
                        }
                    }
                    .frame(width: 210)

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
                        title: OmniL10n.loc("复用翻译器配置"),
                        systemImage: "arrow.triangle.2.circlepath",
                        role: .secondary,
                        height: 26
                    ) {
                        ai.syncFromTranslatorConfig(appState.translationService.customAPI)
                        apiKeyDraft = ai.config.apiKey
                    }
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
