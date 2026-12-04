import AppKit
import OmniKitCore
import SwiftUI

struct BatchRenameView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.omniAskAI) private var omniAskAI
    let appState: AppState

    @State private var fileURLs: [URL] = []
    @State private var rule = BatchRenameRule()
    @State private var previewItems: [BatchRenamePreviewItem] = []
    @State private var undoJournal: [BatchRenameUndoEntry] = []
    @State private var isDropTargeted = false
    @State private var isProcessing = false
    @State private var showApplyConfirm = false
    @State private var aiPrompt = ""
    @State private var isGeneratingAI = false
    @State private var aiError: String?

    private struct PreviewTrigger: Equatable {
        let urls: [URL]
        let rule: BatchRenameRule
    }

    private var hasCollisions: Bool {
        previewItems.contains { $0.hasCollision || $0.errorMessage != nil }
    }

    private var changedCount: Int {
        previewItems.filter { $0.isChanged && !$0.hasCollision && $0.errorMessage == nil }.count
    }

    private var activeUndoJournal: [BatchRenameUndoEntry] {
        undoJournal.isEmpty ? appState.lastBatchRenameUndoJournal : undoJournal
    }

    var body: some View {
        HStack(spacing: 0) {
            // Left Rules Sidebar
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    OmniCard(padding: 12) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(OmniL10n.loc("查找与替换"))
                                .font(.system(size: 12.5, weight: .semibold))
                            OmniTextField(placeholder: OmniL10n.loc("查找内容（支持正则）"), text: $rule.findText)
                            OmniTextField(placeholder: OmniL10n.loc("替换为（可留空删除）"), text: $rule.replaceText)
                            HStack(spacing: 12) {
                                Toggle(OmniL10n.loc("正则模式"), isOn: $rule.useRegex)
                                Toggle(OmniL10n.loc("忽略大小写"), isOn: $rule.caseInsensitive)
                            }
                            .font(.system(size: 11.5))
                        }
                    }

                    OmniCard(padding: 12) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(OmniL10n.loc("前后缀与扩展名"))
                                .font(.system(size: 12.5, weight: .semibold))
                            OmniTextField(placeholder: OmniL10n.loc("添加前缀（如 2026_）"), text: $rule.prefix)
                            OmniTextField(placeholder: OmniL10n.loc("添加后缀（如 _final）"), text: $rule.suffix)
                            OmniTextField(placeholder: OmniL10n.loc("统一修改扩展名（留空保持）"), text: $rule.customExtension)
                        }
                    }

                    OmniCard(padding: 12) {
                        VStack(alignment: .leading, spacing: 8) {
                            Toggle(OmniL10n.loc("自动递增编号"), isOn: $rule.addNumbering)
                                .font(.system(size: 12.5, weight: .semibold))

                            if rule.addNumbering {
                                HStack(spacing: 8) {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(OmniL10n.loc("起始")).font(OmniFont.caption).foregroundStyle(.secondary)
                                        TextField("", value: $rule.numberStart, format: .number)
                                            .textFieldStyle(.roundedBorder)
                                    }
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(OmniL10n.loc("步长")).font(OmniFont.caption).foregroundStyle(.secondary)
                                        TextField("", value: $rule.numberStep, format: .number)
                                            .textFieldStyle(.roundedBorder)
                                    }
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(OmniL10n.loc("位数")).font(OmniFont.caption).foregroundStyle(.secondary)
                                        TextField("", value: $rule.numberPadding, format: .number)
                                            .textFieldStyle(.roundedBorder)
                                    }
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(OmniL10n.loc("分隔符")).font(OmniFont.caption).foregroundStyle(.secondary)
                                        TextField("_", text: $rule.numberSeparator)
                                            .textFieldStyle(.roundedBorder)
                                    }
                                }
                                OmniSegmentedControl(
                                    options: RenameNumberPosition.allCases.map { ($0, $0.title) },
                                    selection: $rule.numberPosition
                                )
                            }
                        }
                    }

                    OmniCard(padding: 12) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(OmniL10n.loc("大小写与命名风格"))
                                .font(.system(size: 12.5, weight: .semibold))
                            Picker(OmniL10n.loc("命名风格"), selection: $rule.caseMode) {
                                ForEach(RenameCaseMode.allCases) { m in
                                    Text(m.title).tag(m)
                                }
                            }
                            .labelsHidden()
                        }
                    }

                    OmniActionButton(title: OmniL10n.loc("重置全部规则"), systemImage: "arrow.counterclockwise", role: .secondary) {
                        rule = BatchRenameRule()
                        aiError = nil
                    }
                    .frame(maxWidth: .infinity)
                }
                .padding(14)
            }
            .frame(width: 290)
            .background(OmniPalette.subtleSurface(colorScheme))

            Divider().opacity(0.5)

            // Right Preview & Action Table
            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    OmniActionButton(title: appState.t("添加文件…", "Add Files…"), systemImage: "plus", role: .secondary) {
                        let panel = NSOpenPanel()
                        panel.canChooseFiles = true
                        panel.canChooseDirectories = false
                        panel.allowsMultipleSelection = true
                        if panel.runModal() == .OK {
                            for url in panel.urls where !fileURLs.contains(url) {
                                fileURLs.append(url)
                            }
                        }
                    }

                    if !fileURLs.isEmpty {
                        OmniActionButton(title: appState.t("清空列表", "Clear"), role: .secondary) {
                            fileURLs.removeAll()
                        }
                    }

                    if !activeUndoJournal.isEmpty {
                        OmniActionButton(title: appState.t("撤销上次重命名", "Undo Rename"), systemImage: "arrow.uturn.backward", role: .secondary) {
                            undoRename()
                        }
                        .disabled(isProcessing)
                    }

                    Spacer()

                    if isProcessing {
                        ProgressView().controlSize(.small)
                    } else if hasCollisions {
                        OmniBadge(text: appState.t("存在重名冲突", "Name Conflict"), color: .red, showDot: true)
                    } else {
                        OmniBadge(text: OmniL10n.locf("待修改 %@ / %@", "\(changedCount)", "\(previewItems.count)"), color: changedCount > 0 ? .green : .secondary)
                    }

                    OmniActionButton(title: appState.t("执行重命名", "Apply Rename"), systemImage: "checkmark.circle.fill", role: .primary) {
                        showApplyConfirm = true
                    }
                    .disabled(changedCount == 0 || hasCollisions || isProcessing)
                }
                .padding(14)

                if appState.isAIReady {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 8) {
                            Image(systemName: "sparkles")
                                .foregroundStyle(Color.accentColor)
                            OmniTextField(
                                placeholder: OmniL10n.loc("用自然语言描述规则（如：把 IMG_ 改成 2026_ 并统一小写加两位序号）"),
                                text: $aiPrompt,
                                monospaced: false
                            )
                            .onSubmit { generateAIRule() }
                            OmniActionButton(
                                title: isGeneratingAI ? OmniL10n.loc("生成中…") : OmniL10n.loc("AI 生成规则"),
                                systemImage: "sparkles",
                                role: .secondary,
                                height: 28
                            ) {
                                generateAIRule()
                            }
                            .disabled(aiPrompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isGeneratingAI)
                        }
                        if let aiError {
                            Text(aiError)
                                .font(.system(size: 11))
                                .foregroundStyle(.red)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.bottom, 10)
                }

                Divider().opacity(0.45)

                if fileURLs.isEmpty {
                    OmniEmptyState(
                        icon: "pencil.and.list.clipboard",
                        title: appState.t("拖入文件到此开始批量重命名", "Drop Files Here to Batch Rename"),
                        subtitle: appState.t("支持正则查找替换、递增序号、前缀后缀、命名风格转换，以及安全的防冲突执行与一键撤销", "Regex find & replace, counters, case conversion, conflict checks, and one-click undo")
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(
                                isDropTargeted ? Color.accentColor : Color.clear,
                                style: StrokeStyle(lineWidth: 2, dash: [6, 4])
                            )
                            .padding(14)
                    )
                } else {
                    ScrollView {
                        LazyVStack(spacing: 6) {
                            ForEach(Array(previewItems.enumerated()), id: \.element.id) { idx, item in
                                HStack(spacing: 10) {
                                    Text(item.originalName)
                                        .font(.system(size: 12, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .frame(maxWidth: .infinity, alignment: .leading)

                                    Image(systemName: "arrow.right")
                                        .font(.system(size: 10, weight: .bold))
                                        .foregroundStyle(item.isChanged ? Color.accentColor : Color.secondary.opacity(0.4))

                                    HStack(spacing: 6) {
                                        Text(item.newName)
                                            .font(.system(size: 12, weight: item.isChanged ? .semibold : .regular, design: .monospaced))
                                            .foregroundStyle(item.hasCollision || item.errorMessage != nil ? Color.red : (item.isChanged ? Color.green : Color.primary))
                                            .lineLimit(1)
                                        if let err = item.errorMessage {
                                            OmniBadge(text: err, color: .red)
                                        }
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)

                                    HStack(spacing: 4) {
                                        Button {
                                            if idx > 0 { fileURLs.swapAt(idx, idx - 1) }
                                        } label: {
                                            Image(systemName: "arrow.up")
                                                .font(.system(size: 10.5))
                                        }
                                        .buttonStyle(.plain)
                                        .disabled(idx == 0)

                                        Button {
                                            if idx + 1 < fileURLs.count { fileURLs.swapAt(idx, idx + 1) }
                                        } label: {
                                            Image(systemName: "arrow.down")
                                                .font(.system(size: 10.5))
                                        }
                                        .buttonStyle(.plain)
                                        .disabled(idx + 1 >= fileURLs.count)

                                        Button {
                                            fileURLs.removeAll { $0 == item.sourceURL }
                                        } label: {
                                            Image(systemName: "xmark.circle.fill")
                                                .foregroundStyle(.secondary)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(
                                    RoundedRectangle(cornerRadius: 7)
                                        .fill(OmniPalette.subtleSurface(colorScheme))
                                )
                            }
                        }
                        .padding(14)
                    }
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(
                                isDropTargeted ? Color.accentColor : Color.clear,
                                style: StrokeStyle(lineWidth: 2, dash: [6, 4])
                            )
                            .padding(8)
                    )
                }
            }
            .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
                for provider in providers {
                    _ = provider.loadObject(ofClass: URL.self) { url, _ in
                        guard let url else { return }
                        Task { @MainActor in
                            if !fileURLs.contains(url) {
                                fileURLs.append(url)
                            }
                        }
                    }
                }
                return true
            }
        }
        .onAppear {
            consumePendingURLs()
            previewItems = BatchRenameEngine.preview(urls: fileURLs, rule: rule)
        }
        .onChange(of: appState.pendingBatchRenameURLs.count) { _, _ in
            consumePendingURLs()
        }
        .task(id: PreviewTrigger(urls: fileURLs, rule: rule)) {
            let snapshotURLs = fileURLs
            let snapshotRule = rule
            try? await Task.sleep(for: .milliseconds(60))
            guard !Task.isCancelled else { return }
            let computed = await Task.detached(priority: .userInitiated) {
                BatchRenameEngine.preview(urls: snapshotURLs, rule: snapshotRule)
            }.value
            guard !Task.isCancelled else { return }
            previewItems = computed
        }
        .alert(
            OmniL10n.locf("确认重命名 %@ 个文件？", "\(changedCount)"),
            isPresented: $showApplyConfirm
        ) {
            Button(OmniL10n.loc("取消"), role: .cancel) {}
            Button(OmniL10n.loc("执行重命名"), role: .destructive) {
                applyRename()
            }
        } message: {
            let samples = previewItems
                .filter { $0.isChanged && !$0.hasCollision && $0.errorMessage == nil }
                .prefix(3)
                .map { "\($0.originalName) -> \($0.newName)" }
                .joined(separator: "\n")
            Text(samples.isEmpty ? OmniL10n.loc("执行后可通过「撤销上次重命名」一键恢复原文件名。") : samples)
        }
    }

    private func consumePendingURLs() {
        guard !appState.pendingBatchRenameURLs.isEmpty else { return }
        let incoming = appState.pendingBatchRenameURLs
        appState.pendingBatchRenameURLs.removeAll()
        for url in incoming where !fileURLs.contains(url) {
            fileURLs.append(url)
        }
    }

    private func applyRename() {
        let itemsSnapshot = previewItems
        guard changedCount > 0, !hasCollisions, !isProcessing else { return }
        isProcessing = true
        Task.detached(priority: .userInitiated) {
            let result = BatchRenameEngine.apply(items: itemsSnapshot)
            await MainActor.run {
                self.isProcessing = false
                if result.renamedCount > 0 {
                    let renamedMap = Dictionary(
                        result.undoJournal.map { ($0.from, $0.to) },
                        uniquingKeysWith: { _, latest in latest }
                    )
                    self.fileURLs = self.fileURLs.map { renamedMap[$0] ?? $0 }
                    self.undoJournal = result.undoJournal
                    self.appState.lastBatchRenameUndoJournal = result.undoJournal
                    self.previewItems = BatchRenameEngine.preview(urls: self.fileURLs, rule: self.rule)
                    ToastHUDController.shared.show(
                        message: OmniL10n.locf("已完成 %@ 个文件重命名", "\(result.renamedCount)"),
                        symbol: "checkmark.circle.fill",
                        accent: .green
                    )
                }
                if let firstErr = result.errors.first {
                    ToastHUDController.shared.show(
                        message: firstErr,
                        symbol: "exclamationmark.triangle",
                        accent: .red
                    )
                }
            }
        }
    }

    private func undoRename() {
        let journal = activeUndoJournal
        guard !journal.isEmpty, !isProcessing else { return }
        isProcessing = true
        Task.detached(priority: .userInitiated) {
            let reverted = BatchRenameEngine.undo(journal: journal)
            await MainActor.run {
                self.isProcessing = false
                let reverseMap = Dictionary(
                    journal.map { ($0.to, $0.from) },
                    uniquingKeysWith: { _, latest in latest }
                )
                self.fileURLs = self.fileURLs.map { reverseMap[$0] ?? $0 }
                self.undoJournal.removeAll()
                self.appState.lastBatchRenameUndoJournal.removeAll()
                self.previewItems = BatchRenameEngine.preview(urls: self.fileURLs, rule: self.rule)
                ToastHUDController.shared.show(
                    message: OmniL10n.locf("已还原 %@ 个文件名", "\(reverted)"),
                    symbol: "arrow.uturn.backward",
                    accent: .green
                )
            }
        }
    }

    private func generateAIRule() {
        let desc = aiPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !desc.isEmpty, !isGeneratingAI, appState.isAIReady else { return }
        isGeneratingAI = true
        aiError = nil
        let sampleNames = fileURLs.prefix(5).map(\.lastPathComponent).joined(separator: ", ")
        let systemPrompt = """
        Convert the user's batch rename request into a JSON object matching ONLY these optional fields:
        {"findText":string,"replaceText":string,"useRegex":bool,"caseInsensitive":bool,"prefix":string,"suffix":string,"addNumbering":bool,"numberStart":int,"numberStep":int,"numberPadding":int,"numberSeparator":string,"numberPosition":"prefix"|"suffix","caseMode":"unchanged"|"lowercase"|"uppercase"|"titleCase"|"snakeCase"|"kebabCase","customExtension":string}
        Respond with raw JSON only. No markdown fences or prose.
        """
        let userPrompt = sampleNames.isEmpty ? desc : "Sample files: \(sampleNames)\nRequest: \(desc)"
        Task {
            do {
                let raw = try await appState.aiService.runStructuredPrompt(
                    systemPrompt: systemPrompt,
                    userPrompt: userPrompt,
                    temperature: 0.1
                )
                await MainActor.run {
                    self.isGeneratingAI = false
                    if let parsed = BatchRenameEngine.decodeAIRuleJSON(from: raw) {
                        self.rule = parsed
                        ToastHUDController.shared.show(message: OmniL10n.loc("已生成并应用重命名规则"), symbol: "sparkles", accent: .green)
                    } else {
                        self.aiError = OmniL10n.loc("AI 返回的规则格式无法解析，请重试或精简描述")
                    }
                }
            } catch {
                await MainActor.run {
                    self.isGeneratingAI = false
                    self.aiError = error.localizedDescription
                }
            }
        }
    }
}
