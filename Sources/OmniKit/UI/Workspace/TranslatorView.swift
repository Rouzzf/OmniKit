import AppKit
import OmniKitCore
import SwiftUI

struct TranslatorView: View {
    @Environment(\.colorScheme) private var colorScheme
    let appState: AppState
    var initialInput: String? = nil

    @State private var inputText = ""
    @State private var result: TranslationResult?
    @State private var isTranslating = false
    @State private var showAPISettings = false
    @State private var customBaseURL = ""
    @State private var customAPIKey = ""
    @State private var customModel = ""
    @State private var fontSize: CGFloat = 14
    @State private var translationTask: Task<Void, Never>?
    @State private var suppressNextTargetChange = false
    @State private var showClearHistoryConfirm = false

    private var service: TranslationService {
        appState.translationService
    }

    var body: some View {
        HStack(spacing: 0) {
            // Left Main Translation Area
            VStack(spacing: 12) {
                // Top Control Strip
                HStack(spacing: 8) {
                    Picker(OmniL10n.loc("源语言"), selection: Bindable(service).sourceLanguage) {
                        ForEach(TranslationLanguage.allCases) { lang in
                            Text(lang.title).tag(lang)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 94)

                    OmniActionButton(title: appState.t("互换", "Swap"), systemImage: "arrow.left.arrow.right", role: .secondary, height: 28) {
                        if let currentOut = result?.translatedText, !currentOut.isEmpty {
                            inputText = currentOut
                        }
                        suppressNextTargetChange = true
                        if service.sourceLanguage != .auto {
                            let prevSource = service.sourceLanguage
                            service.sourceLanguage = service.targetLanguage
                            service.targetLanguage = prevSource
                        } else {
                            let prevTarget = service.targetLanguage
                            service.sourceLanguage = prevTarget
                            service.targetLanguage = (prevTarget == .zhHans) ? .en : .zhHans
                        }
                        runTranslate()
                    }

                    Picker(OmniL10n.loc("目标语言"), selection: Bindable(service).targetLanguage) {
                        ForEach(TranslationLanguage.targetCases) { lang in
                            Text(lang.title).tag(lang)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 94)
                    .onChange(of: service.targetLanguage) { _, _ in
                        if suppressNextTargetChange {
                            suppressNextTargetChange = false
                            return
                        }
                        if !inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            runTranslate()
                        }
                    }

                    Spacer(minLength: 4)

                    OmniActionButton(title: appState.t("截图直译", "OCR Translate"), systemImage: "text.viewfinder", role: .secondary, height: 28) {
                        appState.triggerScreenshot(mode: .ocrTranslate)
                    }

                    OmniPillToggle(
                        title: appState.t("自定义 AI", "Custom AI"),
                        isOn: $showAPISettings,
                        systemImage: "sparkles"
                    )

                    OmniActionButton(title: isTranslating ? appState.t("翻译中…", "Translating…") : appState.t("立即翻译", "Translate"), systemImage: "character.book.closed.fill", role: .primary, height: 28) {
                        runTranslate()
                    }
                    .disabled(isTranslating || inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }

                // Passive Feature Toggles Strip
                OmniCard(padding: 10) {
                    HStack(spacing: 8) {
                        OmniPillToggle(
                            title: OmniL10n.loc("划词「译」气泡"),
                            isOn: Bindable(service).enableSelectionBadge,
                            systemImage: "cursorarrow.click"
                        )

                        OmniPillToggle(
                            title: OmniL10n.loc("悬停取词"),
                            isOn: Bindable(service).enableHoverTranslate,
                            systemImage: "option"
                        )

                        OmniPillToggle(
                            title: OmniL10n.loc("不可选 App OCR 兜底"),
                            isOn: Bindable(service).enableVisualOCRHover,
                            systemImage: "eye"
                        )

                        Spacer(minLength: 4)

                        Text(OmniL10n.locf("%@ 划词 · %@ 截图直译", "\(appState.hotkeyManager.displayLabel(for: .translateSelection))", "\(appState.hotkeyManager.displayLabel(for: .screenshotTranslate))"))
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                if showAPISettings {
                    OmniCard(padding: 12) {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text(OmniL10n.loc("自定义大模型翻译 API（OpenAI 兼容格式，留空则使用免费多引擎）"))
                                    .font(OmniFont.secondaryMedium)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                if service.customAPI.isConfigured {
                                    OmniBadge(text: OmniL10n.loc("已启用 AI 翻译"), color: .indigo, showDot: true)
                                }
                            }
                            HStack(spacing: 10) {
                                OmniTextField(placeholder: OmniL10n.loc("API Base URL（如 https://api.openai.com/v1）"), text: $customBaseURL)
                                OmniTextField(placeholder: OmniL10n.loc("Model（如 gpt-4o-mini / deepseek-chat）"), text: $customModel)
                                    .frame(width: 210)
                            }
                            HStack(spacing: 10) {
                                SecureField(OmniL10n.loc("API Key（sk-... 留空即停用）"), text: $customAPIKey)
                                    .textFieldStyle(.plain)
                                    .font(.system(size: 12.5, design: .monospaced))
                                    .padding(.horizontal, 10)
                                    .frame(height: 30)
                                    .background(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .fill(OmniPalette.insetFill(colorScheme))
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .strokeBorder(OmniPalette.borderColor(colorScheme), lineWidth: 0.75)
                                    )
                                OmniActionButton(title: OmniL10n.loc("保存 API 配置"), role: .primary) {
                                    service.customAPI = CustomTranslateAPIConfig(
                                        baseURL: customBaseURL,
                                        apiKey: customAPIKey,
                                        model: customModel
                                    )
                                    ToastHUDController.shared.show(message: OmniL10n.loc("已更新自定义翻译 API 配置"), symbol: "checkmark.circle.fill", accent: .green)
                                }
                            }
                        }
                    }
                }

                // Dual Soft-Wrap Source <-> Translation Panes
                HStack(spacing: 12) {
                    VStack(spacing: 8) {
                        OmniCard(padding: 0) {
                            VStack(spacing: 0) {
                                HStack(spacing: 8) {
                                    Text(OmniL10n.loc("原文输入（自动换行）"))
                                        .font(OmniFont.secondaryMedium)
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    OmniActionButton(title: OmniL10n.loc("粘贴"), systemImage: "doc.on.clipboard", role: .secondary, height: 22) {
                                        if let str = NSPasteboard.general.string(forType: .string) {
                                            inputText = str
                                        }
                                    }
                                    OmniActionButton(title: OmniL10n.loc("清空"), role: .secondary, height: 22) {
                                        inputText = ""
                                        result = nil
                                    }
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(Color.primary.opacity(0.03))

                                Divider().opacity(0.45)

                                TextEditor(text: $inputText)
                                    .font(.system(size: fontSize))
                                    .scrollContentBackground(.hidden)
                                    .padding(10)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                            }
                        }

                        HStack {
                            Text(OmniL10n.locf("%@ 字符", "\(inputText.count)"))
                                .font(.system(size: 11))
                                .foregroundStyle(.tertiary)
                                .monospacedDigit()
                            Button { fontSize = max(12, fontSize - 1) } label: {
                                Text("A-").font(.system(size: 11, weight: .medium))
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(.secondary)
                            Button { fontSize = min(18, fontSize + 1) } label: {
                                Text("A+").font(.system(size: 11, weight: .medium))
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(.secondary)
                            Spacer()
                            OmniActionButton(title: OmniL10n.loc("朗读原文"), systemImage: "speaker.wave.2", role: .secondary, height: 26) {
                                let langCode = result.flatMap { $0.sourceLanguage == "auto" ? nil : $0.sourceLanguage }
                                    ?? (service.sourceLanguage == .auto ? nil : service.sourceLanguage.googleCode)
                                service.speak(inputText, languageCode: langCode)
                            }
                            .disabled(inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }

                    VStack(spacing: 8) {
                        OmniCard(padding: 0) {
                            VStack(spacing: 0) {
                                HStack(spacing: 8) {
                                    Text(result.map { OmniL10n.locf("译文 · %@", "\($0.engineName)") } ?? OmniL10n.loc("译文结果"))
                                        .font(OmniFont.secondaryMedium)
                                        .foregroundStyle(.indigo)
                                    if let ms = result?.latencyMs, ms > 0 {
                                        Text("\(ms)ms")
                                            .font(.system(size: 10.5, design: .monospaced))
                                            .foregroundStyle(.tertiary)
                                    }
                                    Spacer()
                                    if let translated = result?.translatedText, !translated.isEmpty {
                                        CopyActionButton(title: OmniL10n.loc("复制译文"), valueToCopy: translated, toastMessage: OmniL10n.loc("已复制译文"), compact: true)
                                    }
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(Color.primary.opacity(0.03))

                                Divider().opacity(0.45)

                                ScrollView {
                                    VStack(alignment: .leading, spacing: 8) {
                                        if isTranslating {
                                            HStack(spacing: 8) {
                                                ProgressView().controlSize(.small)
                                                Text(OmniL10n.loc("正在翻译…"))
                                                    .font(OmniFont.secondary)
                                                    .foregroundStyle(.secondary)
                                            }
                                            .padding(.top, 8)
                                        } else if let err = result?.errorMessage, !err.isEmpty {
                                            Text(err)
                                                .font(.system(size: fontSize))
                                                .foregroundStyle(.orange)
                                                .textSelection(.enabled)
                                        } else if let translated = result?.translatedText, !translated.isEmpty {
                                            Text(translated)
                                                .font(.system(size: fontSize, weight: .medium))
                                                .lineSpacing(4)
                                                .textSelection(.enabled)
                                                .frame(maxWidth: .infinity, alignment: .leading)
                                        } else {
                                            Text(OmniL10n.locf("在左侧输入或粘贴内容，按右侧「立即翻译」或使用全局快捷键 %@ / %@", "\(appState.hotkeyManager.displayLabel(for: .translateSelection))", "\(appState.hotkeyManager.displayLabel(for: .screenshotTranslate))"))
                                                .font(.system(size: 13))
                                                .foregroundStyle(.tertiary)
                                        }
                                    }
                                    .padding(12)
                                }
                                .frame(maxWidth: .infinity, maxHeight: .infinity)
                            }
                        }

                        HStack {
                            if let phonetic = result?.phonetic, !phonetic.isEmpty {
                                Text(OmniL10n.locf("音标/转写: [%@]", "\(phonetic)"))
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            Spacer()
                            if let translated = result?.translatedText, !translated.isEmpty {
                                OmniActionButton(title: OmniL10n.loc("朗读译文"), systemImage: "speaker.wave.2", role: .secondary, height: 26) {
                                    service.speak(translated, languageCode: service.targetLanguage.googleCode)
                                }
                            }
                        }
                    }
                }

                if let dict = result?.dictionaryDefinitions, !dict.isEmpty {
                    OmniCard(padding: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Label(OmniL10n.loc("macOS 原生词典离线释义"), systemImage: "book.closed.fill")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(.indigo)
                                Spacer()
                                CopyActionButton(title: OmniL10n.loc("复制释义"), valueToCopy: dict)
                            }
                            Text(dict)
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                                .lineLimit(4)
                                .textSelection(.enabled)
                        }
                    }
                }
            }
            .padding(16)

            Divider().opacity(0.5)

            // Right Translation History Sidebar
            VStack(spacing: 0) {
                HStack {
                    Text(OmniL10n.locf("翻译记录 (%@)", "\(service.history.count)"))
                        .font(OmniFont.secondaryMedium)
                    Spacer()
                    if !service.history.isEmpty {
                        OmniActionButton(title: OmniL10n.loc("清空"), role: .destructive, height: 24) {
                            showClearHistoryConfirm = true
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 10)

                Divider().opacity(0.45)

                if service.history.isEmpty {
                    OmniEmptyState(
                        icon: "clock.arrow.circlepath",
                        title: OmniL10n.loc("暂无翻译历史"),
                        subtitle: OmniL10n.loc("翻译过的词汇与段落将自动归档到这里")
                    )
                } else {
                    ScrollView {
                        LazyVStack(spacing: 6) {
                            ForEach(service.history) { item in
                                OmniCard(padding: 9, cornerRadius: 9) {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(item.sourceText)
                                            .font(.system(size: 12, weight: .semibold))
                                            .lineLimit(2)
                                        Text(item.translatedText)
                                            .font(.system(size: 11.5))
                                            .foregroundStyle(.secondary)
                                            .lineLimit(2)
                                        HStack {
                                            OmniBadge(text: item.engineName, color: .indigo)
                                            Spacer()
                                            Text(item.createdAt, style: .time)
                                                .font(.system(size: 10))
                                                .foregroundStyle(.tertiary)
                                        }
                                    }
                                }
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    inputText = item.sourceText
                                    result = item
                                }
                            }
                        }
                        .padding(10)
                    }
                }
            }
            .frame(width: 240)
            .background(OmniPalette.subtleSurface(colorScheme))
        }
        .onAppear {
            customBaseURL = service.customAPI.baseURL
            customAPIKey = service.customAPI.apiKey
            customModel = service.customAPI.model
            if let initialInput, !initialInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                inputText = initialInput
                runTranslate()
            } else if let latest = service.latestResult, inputText.isEmpty {
                inputText = latest.sourceText
                result = latest
            }
        }
        .onDisappear {
            translationTask?.cancel()
            translationTask = nil
        }
        .alert(OmniL10n.loc("确认清空所有翻译记录？"), isPresented: $showClearHistoryConfirm) {
            Button(OmniL10n.loc("取消"), role: .cancel) {}
            Button(OmniL10n.loc("清空记录"), role: .destructive) {
                service.clearHistory()
            }
        } message: {
            Text(OmniL10n.loc("历史翻译记录将全部清除。"))
        }
    }

    private func runTranslate() {
        let text = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        translationTask?.cancel()
        isTranslating = true
        translationTask = Task {
            let res = await service.translate(text)
            guard !Task.isCancelled else { return }
            result = res
            isTranslating = false
        }
    }
}
