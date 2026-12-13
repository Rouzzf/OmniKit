import AppKit
import ImageIO
import OmniKitCore
import SwiftUI
import UniformTypeIdentifiers

struct TranslatorView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.omniOpenTool) private var omniOpenTool
    let appState: AppState
    var initialInput: String? = nil

    @State private var inputText = ""
    @State private var result: TranslationResult?
    @State private var isTranslating = false
    @State private var fontSize: CGFloat = 14
    @State private var translationTask: Task<Void, Never>?
    @State private var suppressNextTargetChange = false
    @State private var showClearHistoryConfirm = false
    @State private var sidebarTab = 0 // 0 = History, 1 = Vocabulary, 2 = Glossary
    @State private var vocabQuery = ""
    @State private var newGlossarySource = ""
    @State private var newGlossaryTarget = ""
    @State private var isImageDropTargeted = false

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
                        let newSource: TranslationLanguage
                        let newTarget: TranslationLanguage
                        if service.sourceLanguage != .auto {
                            newSource = service.targetLanguage
                            newTarget = service.sourceLanguage
                        } else if let detectedRaw = result?.sourceLanguage,
                                  let detectedLang = TranslationLanguage.targetCases.first(where: { $0.googleCode == detectedRaw || detectedRaw.hasPrefix($0.googleCode) }) {
                            newSource = service.targetLanguage
                            newTarget = detectedLang
                        } else {
                            newSource = service.targetLanguage
                            newTarget = (service.targetLanguage == .zhHans) ? .en : .zhHans
                        }
                        if service.targetLanguage != newTarget {
                            suppressNextTargetChange = true
                        }
                        service.sourceLanguage = newSource
                        service.targetLanguage = newTarget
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

                    OmniSegmentedControl(
                        options: [
                            (TranslationBackendMode.freeEngines, OmniL10n.loc("免费引擎")),
                            (TranslationBackendMode.unifiedOmniAI, OmniL10n.loc("AI 引擎"))
                        ],
                        selection: Bindable(service).backendMode
                    )

                    OmniActionButton(title: isTranslating ? appState.t("翻译中…", "Translating…") : appState.t("立即翻译", "Translate"), systemImage: "character.book.closed.fill", role: .primary, height: 28) {
                        runTranslate()
                    }
                    .keyboardShortcut(.return, modifiers: .command)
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

                        OmniActionButton(title: appState.t("截图直译", "OCR Translate"), systemImage: "text.viewfinder", role: .secondary, height: 26) {
                            appState.triggerScreenshot(mode: .ocrTranslate)
                        }
                        .help({
                            let a = appState.hotkeyManager.activeDisplayLabel(for: .translateSelection)
                            let b = appState.hotkeyManager.activeDisplayLabel(for: .screenshotTranslate)
                            if let a, let b {
                                return OmniL10n.locf("%@ 划词 · %@ 截图直译", "\(a)", "\(b)")
                            }
                            return OmniL10n.loc("框选屏幕上无法复制的图片/字幕/外文区域，直接 OCR 并弹出译文")
                        }())

                        OmniActionButton(title: appState.t("区域持续翻译", "Watch Region"), systemImage: "captions.bubble", role: .secondary, height: 26) {
                            appState.triggerRegionWatchTranslate()
                        }
                        .help(OmniL10n.loc("框选视频字幕等区域，内容变化时自动 OCR 并翻译，译文显示在区域下方"))
                    }
                }

                if service.backendMode == .unifiedOmniAI {
                    OmniCard(padding: 10) {
                        HStack(spacing: 10) {
                            if appState.isAIReady {
                                OmniBadge(
                                    text: "\(appState.aiService.config.provider.title) · \(appState.aiService.config.model)",
                                    color: .purple,
                                    showDot: true
                                )
                            } else {
                                OmniBadge(
                                    text: OmniL10n.loc("AI 尚未配置（将共用 AI 服务设置）"),
                                    color: .orange,
                                    showDot: true
                                )
                            }

                            Toggle(OmniL10n.loc("AI 失败时自动回退免费引擎"), isOn: Bindable(service).fallbackToFreeOnAIError)
                                .toggleStyle(.switch)
                                .controlSize(.small)

                            Spacer()

                            OmniActionButton(
                                title: appState.isAIReady ? OmniL10n.loc("切换模型…") : OmniL10n.loc("去配置 AI 服务…"),
                                systemImage: "slider.horizontal.3",
                                role: appState.isAIReady ? .secondary : .primary,
                                height: 26
                            ) {
                                omniOpenTool?(.settings(1), nil)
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
                                    if let translated = result?.translatedText, !translated.isEmpty, let res = result {
                                        let isSaved = service.isInVocabulary(res)
                                        Button {
                                            let added = service.toggleVocabulary(res)
                                            ToastHUDController.shared.show(
                                                message: added ? OmniL10n.loc("已加入生词本") : OmniL10n.loc("已从生词本移除"),
                                                symbol: added ? "star.fill" : "star.slash",
                                                accent: .yellow
                                            )
                                        } label: {
                                            Image(systemName: isSaved ? "star.fill" : "star")
                                                .font(.system(size: 13))
                                                .foregroundStyle(isSaved ? Color.yellow : Color.secondary)
                                        }
                                        .buttonStyle(.plain)
                                        .help(isSaved ? OmniL10n.loc("移出生词本") : OmniL10n.loc("收藏到生词本"))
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
                                            let a = appState.hotkeyManager.activeDisplayLabel(for: .translateSelection)
                                            let b = appState.hotkeyManager.activeDisplayLabel(for: .screenshotTranslate)
                                            let placeholder = (a != nil && b != nil)
                                                ? OmniL10n.locf("在左侧输入或粘贴内容，按右侧「立即翻译」或使用全局快捷键 %@ / %@", "\(a!)", "\(b!)")
                                                : OmniL10n.loc("在左侧输入或粘贴内容，按右侧「立即翻译」开始翻译")
                                            Text(placeholder)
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
                                    service.speak(translated, languageCode: result?.targetLanguage ?? service.targetLanguage.googleCode)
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
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(
                        isImageDropTargeted ? Color.indigo : Color.clear,
                        style: StrokeStyle(lineWidth: 2, dash: [6, 4])
                    )
                    .padding(6)
            )
            .onDrop(of: [.fileURL], isTargeted: $isImageDropTargeted) { providers in
                handleImageFileDrop(providers)
            }

            Divider().opacity(0.5)

            // Right Sidebar: History, Vocabulary Wordbook & Personal Glossary
            VStack(spacing: 0) {
                HStack(spacing: 4) {
                    OmniSegmentedControl(
                        options: [
                            (0, OmniL10n.loc("记录")),
                            (1, OmniL10n.loc("生词本")),
                            (2, OmniL10n.loc("术语库"))
                        ],
                        selection: $sidebarTab
                    )
                }
                .padding(.horizontal, 10)
                .padding(.top, 10)
                .padding(.bottom, 8)

                HStack {
                    if sidebarTab == 0 {
                        Text(OmniL10n.locf("翻译记录 (%@)", "\(service.history.count)"))
                            .font(OmniFont.secondaryMedium)
                        Spacer()
                        if !service.history.isEmpty {
                            OmniActionButton(title: OmniL10n.loc("清空"), role: .destructive, height: 22) {
                                showClearHistoryConfirm = true
                            }
                        }
                    } else if sidebarTab == 1 {
                        Text(OmniL10n.locf("生词本 (%@)", "\(service.vocabulary.count)"))
                            .font(OmniFont.secondaryMedium)
                        Spacer()
                        if !service.vocabulary.isEmpty {
                            OmniActionButton(title: OmniL10n.loc("导出 CSV"), systemImage: "square.and.arrow.down", role: .secondary, height: 22) {
                                exportVocabularyCSVPanel()
                            }
                        }
                    } else {
                        Text(OmniL10n.locf("个人术语库 (%@)", "\(service.glossary.count)"))
                            .font(OmniFont.secondaryMedium)
                        Spacer()
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 8)

                Divider().opacity(0.45)

                if sidebarTab == 0 {
                    if service.history.isEmpty {
                        OmniEmptyState(
                            icon: "clock.arrow.circlepath",
                            title: OmniL10n.loc("暂无翻译历史"),
                            subtitle: OmniL10n.loc("翻译过的词汇与段落将自动归档到这里（支持拖入图片直接 OCR 翻译）")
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
                } else if sidebarTab == 1 {
                    OmniSearchField(placeholder: OmniL10n.loc("筛选生词本…"), text: $vocabQuery)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 8)

                    let vocabItems: [VocabularyEntry] = {
                        let q = vocabQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                        guard !q.isEmpty else { return service.vocabulary }
                        return service.vocabulary.filter {
                            $0.sourceText.lowercased().contains(q)
                                || $0.translatedText.lowercased().contains(q)
                                || ($0.phonetic?.lowercased().contains(q) ?? false)
                        }
                    }()

                    if vocabItems.isEmpty {
                        OmniEmptyState(
                            icon: "star.circle",
                            title: OmniL10n.loc("暂无收藏生词"),
                            subtitle: OmniL10n.loc("在划词弹窗或翻译结果右上角点星标即可加入生词本")
                        )
                    } else {
                        ScrollView {
                            LazyVStack(spacing: 6) {
                                ForEach(vocabItems) { entry in
                                    OmniCard(padding: 9, cornerRadius: 9) {
                                        VStack(alignment: .leading, spacing: 3) {
                                            HStack(spacing: 6) {
                                                Text(entry.sourceText)
                                                    .font(.system(size: 12, weight: .semibold))
                                                    .lineLimit(2)
                                                Spacer()
                                                Button {
                                                    service.removeVocabulary(id: entry.id)
                                                } label: {
                                                    Image(systemName: "trash")
                                                        .font(.system(size: 10))
                                                        .foregroundStyle(.tertiary)
                                                }
                                                .buttonStyle(.plain)
                                            }
                                            Text(entry.translatedText)
                                                .font(.system(size: 11.5))
                                                .foregroundStyle(.secondary)
                                                .lineLimit(2)
                                            if let ph = entry.phonetic, !ph.isEmpty {
                                                Text("[\(ph)]")
                                                    .font(.system(size: 10, design: .monospaced))
                                                    .foregroundStyle(.tertiary)
                                            }
                                        }
                                    }
                                    .contentShape(Rectangle())
                                    .onTapGesture {
                                        inputText = entry.sourceText
                                        runTranslate()
                                    }
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.bottom, 10)
                        }
                    }
                } else {
                    VStack(spacing: 6) {
                        TextField(OmniL10n.loc("原文术语（如 OmniKit / Kubernetes）"), text: $newGlossarySource)
                            .textFieldStyle(.roundedBorder)
                            .font(.system(size: 11.5))
                        HStack(spacing: 6) {
                            TextField(OmniL10n.loc("固定译法（保留原文或指定翻译）"), text: $newGlossaryTarget)
                                .textFieldStyle(.roundedBorder)
                                .font(.system(size: 11.5))
                            OmniActionButton(title: OmniL10n.loc("添加"), systemImage: "plus", role: .primary, height: 24) {
                                if service.addGlossaryTerm(sourceTerm: newGlossarySource, targetTerm: newGlossaryTarget) != nil {
                                    newGlossarySource = ""
                                    newGlossaryTarget = ""
                                    OmniHaptics.alignment()
                                }
                            }
                            .disabled(newGlossarySource.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                || newGlossaryTarget.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                    }
                    .padding(10)

                    Divider().opacity(0.45)

                    if service.glossary.isEmpty {
                        OmniEmptyState(
                            icon: "text.badge.checkmark",
                            title: OmniL10n.loc("暂无自定义术语"),
                            subtitle: OmniL10n.loc("添加专有名词或固定译法后，翻译结果将优先遵守个人术语库")
                        )
                    } else {
                        ScrollView {
                            LazyVStack(spacing: 6) {
                                ForEach(service.glossary) { term in
                                    OmniCard(padding: 9, cornerRadius: 9) {
                                        HStack(spacing: 6) {
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(term.sourceTerm)
                                                    .font(.system(size: 12, weight: .semibold))
                                                    .lineLimit(1)
                                                Text("→ \(term.targetTerm)")
                                                    .font(.system(size: 11.5))
                                                    .foregroundStyle(.indigo)
                                                    .lineLimit(1)
                                            }
                                            Spacer()
                                            Button {
                                                service.removeGlossaryTerm(id: term.id)
                                            } label: {
                                                Image(systemName: "trash")
                                                    .font(.system(size: 10))
                                                    .foregroundStyle(.tertiary)
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                }
                            }
                            .padding(10)
                        }
                    }
                }
            }
            .frame(width: 264)
            .background(OmniPalette.subtleSurface(colorScheme))
        }
        .onAppear {
            if let initialInput, !initialInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                appState.clearToolInput(for: .translator)
                inputText = initialInput
                runTranslate()
            } else if let pending = appState.latestToolInput(for: .translator),
                      !pending.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                inputText = pending
                runTranslate()
            } else if let latest = service.latestResult, inputText.isEmpty {
                inputText = latest.sourceText
                result = latest
            }
        }
        .onChange(of: appState.toolInboxRevision(for: .translator)) { _, _ in
            if let nextText = appState.latestToolInput(for: .translator),
               !nextText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                inputText = nextText
                runTranslate()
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

    private func exportVocabularyCSVPanel() {
        let csv = service.exportVocabularyCSV()
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = "OmniKit_Vocabulary.csv"
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try Data(csv.utf8).write(to: url, options: .atomic)
                ToastHUDController.shared.show(message: OmniL10n.locf("已导出生词本至 %@", url.lastPathComponent), symbol: "square.and.arrow.down", accent: .green)
            } catch {
                ToastHUDController.shared.show(message: OmniL10n.locf("导出失败：%@", error.localizedDescription), symbol: "exclamationmark.triangle.fill", accent: .red)
            }
        }
    }

    private func handleImageFileDrop(_ providers: [NSItemProvider]) -> Bool {
        let typeId = UTType.fileURL.identifier
        guard let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(typeId) }) else {
            ToastHUDController.shared.show(
                message: OmniL10n.loc("仅支持拖入常见图片文件（PNG / JPG / HEIC / WebP / TIFF）"),
                symbol: "photo.badge.exclamationmark",
                accent: .orange
            )
            return false
        }
        let allowedExts: Set<String> = ["png", "jpg", "jpeg", "webp", "tiff", "tif", "heic", "heif", "bmp", "gif"]
        provider.loadItem(forTypeIdentifier: typeId, options: nil) { item, _ in
            var rawURL: URL?
            if let data = item as? Data {
                rawURL = URL(dataRepresentation: data, relativeTo: nil)
            } else if let url = item as? URL {
                rawURL = url
            }
            guard let resolved = rawURL.map({ ($0 as NSURL).filePathURL ?? $0.standardizedFileURL }) else {
                Task { @MainActor in
                    ToastHUDController.shared.show(
                        message: OmniL10n.loc("仅支持拖入常见图片文件（PNG / JPG / HEIC / WebP / TIFF）"),
                        symbol: "photo.badge.exclamationmark",
                        accent: .orange
                    )
                }
                return
            }
            guard allowedExts.contains(resolved.pathExtension.lowercased()) else {
                Task { @MainActor in
                    ToastHUDController.shared.show(
                        message: OmniL10n.loc("仅支持拖入常见图片文件（PNG / JPG / HEIC / WebP / TIFF）"),
                        symbol: "photo.badge.exclamationmark",
                        accent: .orange
                    )
                }
                return
            }
            let scoped = resolved.startAccessingSecurityScopedResource()
            defer { if scoped { resolved.stopAccessingSecurityScopedResource() } }
            let thumbOpts: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 8192
            ]
            guard let src = CGImageSourceCreateWithURL(resolved as CFURL, nil),
                  let cgImg = CGImageSourceCreateThumbnailAtIndex(src, 0, thumbOpts as CFDictionary)
                    ?? CGImageSourceCreateImageAtIndex(src, 0, nil) else {
                Task { @MainActor in
                    ToastHUDController.shared.show(
                        message: OmniL10n.loc("仅支持拖入常见图片文件（PNG / JPG / HEIC / WebP / TIFF）"),
                        symbol: "photo.badge.exclamationmark",
                        accent: .orange
                    )
                }
                return
            }
            Task { @MainActor in
                appState.screenshotService.performOCRTranslate(on: cgImg)
            }
        }
        return true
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
