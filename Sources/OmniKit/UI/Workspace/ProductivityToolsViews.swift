import AppKit
import OmniKitCore
import SwiftUI
import UniformTypeIdentifiers

// MARK: - 1. Focus Timer & Stopwatch (Flow / Be Focused inspired)

struct FocusTimerView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Bindable var appState: AppState
    @State private var showClearConfirm = false

    private static let historyDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm"
        return f
    }()

    private var timer: FocusTimerService {
        appState.focusTimerService
    }

    private var accentColor: Color {
        timer.preset.isBreak ? .green : Color(hex: "#F43F5E")
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                // Mode Preset Bar + Today Stats
                HStack(spacing: 10) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(FocusPreset.allCases) { item in
                                let active = timer.preset == item
                                Button {
                                    timer.selectPreset(item)
                                } label: {
                                    Text(item.title)
                                        .font(.system(size: 11.5, weight: active ? .semibold : .medium))
                                        .padding(.horizontal, 11)
                                        .frame(height: 28)
                                        .background(Capsule().fill(active ? accentColor : OmniPalette.subtleSurface(colorScheme)))
                                        .foregroundStyle(active ? Color.white : Color.primary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    Spacer()

                    OmniBadge(
                        text: OmniL10n.locf("今日已完成 %@ 轮 · %@ 分钟", "\(timer.todayCompletedCount)", "\(Int(timer.todayTotalSeconds / 60))"),
                        color: accentColor,
                        showDot: timer.isRunning
                    )
                }

                // Hero Ring Card
                OmniCard(padding: 20, highlightBorder: timer.isRunning ? accentColor.opacity(0.40) : nil) {
                    HStack(spacing: 24) {
                        ZStack {
                            Circle()
                                .stroke(Color.primary.opacity(0.08), lineWidth: 12)
                            Circle()
                                .trim(from: 0, to: timer.progress)
                                .stroke(accentColor, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                                .animation(.easeInOut(duration: 0.3), value: timer.progress)

                            VStack(spacing: 3) {
                                Text(timer.preset == .stopwatch
                                    ? FocusTimerEngine.formatStopwatch(timer.elapsedSeconds)
                                    : SystemMetricsFormatter.formatCountdown(timer.remainingSeconds))
                                    .font(.system(size: 32, weight: .bold, design: .rounded))
                                    .monospacedDigit()
                                Text(timer.isRunning
                                    ? (timer.preset.isBreak ? appState.t("休息中", "Break") : appState.t("专注中", "Focusing"))
                                    : (timer.isPaused ? appState.t("已暂停", "Paused") : timer.preset.title))
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .frame(width: 164, height: 164)

                        VStack(alignment: .leading, spacing: 12) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(OmniL10n.loc("当前专注任务"))
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(.secondary)
                                OmniTextField(
                                    placeholder: OmniL10n.loc("例如：完成架构评审 / 联调支付接口…"),
                                    text: Bindable(timer).activeLabel,
                                    monospaced: false
                                )
                            }

                            if timer.preset == .custom {
                                HStack(spacing: 10) {
                                    Text(OmniL10n.locf("自定义时长：%@ 分钟", "\(timer.customMinutes)"))
                                        .font(.system(size: 12, weight: .medium))
                                        .monospacedDigit()
                                    Stepper("", value: Binding(
                                        get: { timer.customMinutes },
                                        set: { val in
                                            timer.customMinutes = max(1, min(180, val))
                                            if !timer.isRunning {
                                                timer.selectPreset(.custom)
                                            }
                                        }
                                    ), in: 1...180, step: 5)
                                    .labelsHidden()
                                }
                            }

                            Toggle(OmniL10n.loc("专注计时期间自动开启防休眠 (KeepAwake)"), isOn: Bindable(timer).autoKeepAwake)
                                .font(.system(size: 12))

                            Toggle(OmniL10n.loc("专注期间暂停划词/悬停翻译浮窗免打扰"), isOn: Bindable(timer).pauseTranslatorOverlays)
                                .font(.system(size: 12))

                            HStack(spacing: 10) {
                                if timer.isRunning {
                                    OmniActionButton(title: OmniL10n.loc("暂停"), systemImage: "pause.fill", role: .secondary, height: 32) {
                                        timer.pause()
                                    }
                                    if timer.preset == .stopwatch {
                                        OmniActionButton(title: OmniL10n.loc("计圈"), systemImage: "flag.fill", role: .primary, tint: .blue, height: 32) {
                                            timer.recordLap()
                                        }
                                    } else {
                                        OmniActionButton(title: OmniL10n.loc("提前完成并记录"), systemImage: "checkmark.circle", role: .secondary, height: 32) {
                                            timer.finishEarlyAndLog()
                                        }
                                    }
                                    OmniActionButton(title: OmniL10n.loc("重置"), systemImage: "arrow.counterclockwise", role: .destructive, height: 32) {
                                        timer.stop()
                                    }
                                } else {
                                    OmniActionButton(
                                        title: timer.isPaused ? OmniL10n.loc("继续") : OmniL10n.loc("开始专注"),
                                        systemImage: "play.fill",
                                        role: .primary,
                                        tint: accentColor,
                                        height: 32
                                    ) {
                                        timer.start()
                                    }
                                    if timer.isPaused {
                                        OmniActionButton(title: OmniL10n.loc("完成记录"), systemImage: "checkmark", role: .secondary, height: 32) {
                                            timer.finishEarlyAndLog()
                                        }
                                        OmniActionButton(title: OmniL10n.loc("重置"), systemImage: "arrow.counterclockwise", role: .destructive, height: 32) {
                                            timer.stop()
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // Stopwatch Laps (if any)
                if timer.preset == .stopwatch && !timer.laps.isEmpty {
                    OmniCard(padding: 13) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(OmniL10n.locf("计圈记录 (%@)", "\(timer.laps.count)"))
                                .font(OmniFont.cardTitle)
                            ForEach(Array(timer.laps.enumerated()), id: \.offset) { idx, lap in
                                HStack {
                                    Text("Lap \(timer.laps.count - idx)")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    Text(FocusTimerEngine.formatStopwatch(lap))
                                        .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                                }
                                .padding(.vertical, 3)
                            }
                        }
                    }
                }

                // Focus History Log
                OmniCard(padding: 14) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Label(OmniL10n.locf("专注历史记录 (%@)", "\(timer.sessions.count)"), systemImage: "clock.arrow.circlepath")
                                .font(OmniFont.cardTitle)
                            Spacer()
                            if !timer.sessions.isEmpty {
                                OmniActionButton(title: OmniL10n.loc("清空记录"), role: .destructive, height: 24) {
                                    showClearConfirm = true
                                }
                            }
                        }

                        if timer.sessions.isEmpty {
                            Text(OmniL10n.loc("完成一轮番茄专注或提前结束记录后，将在此累计统计每天的专注时长。"))
                                .font(.system(size: 12))
                                .foregroundStyle(.tertiary)
                                .padding(.vertical, 8)
                        } else {
                            VStack(spacing: 6) {
                                ForEach(timer.sessions.prefix(15)) { rec in
                                    HStack(spacing: 10) {
                                        Circle()
                                            .fill(rec.mode.isBreak ? Color.green : Color(hex: "#F43F5E"))
                                            .frame(width: 7, height: 7)
                                        Text(rec.label)
                                            .font(.system(size: 12.5, weight: .medium))
                                        OmniBadge(text: rec.mode.title, color: rec.mode.isBreak ? .green : .pink)
                                        Spacer()
                                        Text(OmniL10n.locf("%@ 分钟", "\(max(1, Int(rec.durationSeconds / 60)))"))
                                            .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                            .foregroundStyle(.secondary)
                                        Text(Self.historyDateFormatter.string(from: rec.completedAt))
                                            .font(.system(size: 11, design: .monospaced))
                                            .foregroundStyle(.tertiary)
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(RoundedRectangle(cornerRadius: 7).fill(OmniPalette.subtleSurface(colorScheme)))
                                }
                            }
                        }
                    }
                }
            }
            .padding(16)
        }
        .alert(OmniL10n.loc("确认清空所有专注记录？"), isPresented: $showClearConfirm) {
            Button(OmniL10n.loc("取消"), role: .cancel) {}
            Button(OmniL10n.loc("清空"), role: .destructive) {
                timer.clearHistory()
            }
        } message: {
            Text(OmniL10n.loc("所有历史专注统计数据将被清除。"))
        }
    }
}

// MARK: - 2. Floating Markdown Scratchpad (Tot / Antinote inspired)

struct ScratchpadView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.omniAskAI) private var omniAskAI
    let appState: AppState

    @State private var selectedNoteID: UUID?
    @State private var viewMode = 0 // 0: 纯编辑, 1: 分栏预览, 2: 纯预览
    @State private var inlineEvalOutput: String?
    @State private var lastConsumedInboxRev = 0
    @State private var showNewNoteSheet = false
    @State private var newNoteTitle = ""
    @State private var newNoteHex = "#3B82F6"
    @State private var showEditNoteSheet = false
    @State private var editNoteTitle = ""
    @State private var editNoteHex = "#3B82F6"
    @State private var pendingDeleteNote: ScratchpadNote?

    private let paletteColors = ["#3B82F6", "#10B981", "#F59E0B", "#8B5CF6", "#EC4899", "#06B6D4"]

    private var activeNote: ScratchpadNote? {
        appState.scratchpadNotes.first(where: { $0.id == selectedNoteID }) ?? appState.scratchpadNotes.first
    }

    var body: some View {
        VStack(spacing: 0) {
            // Color-dot Tab Strip
            HStack(spacing: 8) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(appState.scratchpadNotes) { note in
                            let selected = note.id == activeNote?.id
                            Button {
                                selectedNoteID = note.id
                                inlineEvalOutput = nil
                            } label: {
                                HStack(spacing: 6) {
                                    Circle()
                                        .fill(Color(hex: note.accentHex))
                                        .frame(width: 8, height: 8)
                                    Text(note.title)
                                        .font(.system(size: 12, weight: selected ? .semibold : .medium))
                                        .lineLimit(1)
                                }
                                .padding(.horizontal, 11)
                                .frame(height: 28)
                                .background(
                                    Capsule().fill(selected ? Color(hex: note.accentHex).opacity(0.18) : OmniPalette.subtleSurface(colorScheme))
                                )
                                .overlay(
                                    Capsule().strokeBorder(selected ? Color(hex: note.accentHex).opacity(0.55) : OmniPalette.borderColor(colorScheme), lineWidth: 0.75)
                                )
                                .foregroundStyle(.primary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                Button {
                    newNoteTitle = ""
                    newNoteHex = paletteColors[appState.scratchpadNotes.count % paletteColors.count]
                    showNewNoteSheet = true
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 11.5, weight: .bold))
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(OmniPalette.subtleSurface(colorScheme)))
                }
                .buttonStyle(.plain)
                .help(OmniL10n.loc("新建标签页"))

                if let note = activeNote {
                    Button {
                        editNoteTitle = note.title
                        editNoteHex = note.accentHex
                        showEditNoteSheet = true
                    } label: {
                        Image(systemName: "pencil")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 26, height: 26)
                            .background(Circle().fill(OmniPalette.subtleSurface(colorScheme)))
                    }
                    .buttonStyle(.plain)
                    .help(OmniL10n.loc("重命名与配色"))
                }

                if appState.scratchpadNotes.count > 1, let note = activeNote {
                    Button {
                        pendingDeleteNote = note
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 11))
                            .foregroundStyle(.red)
                            .frame(width: 26, height: 26)
                            .background(Circle().fill(Color.red.opacity(0.10)))
                    }
                    .buttonStyle(.plain)
                    .help(OmniL10n.loc("删除当前便签"))
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            Divider().opacity(0.5)

            if let note = activeNote {
                let noteID = note.id
                let contentBinding = Binding<String>(
                    get: { appState.scratchpadNotes.first(where: { $0.id == noteID })?.content ?? "" },
                    set: { updated in
                        guard var target = appState.scratchpadNotes.first(where: { $0.id == noteID }) else { return }
                        target.content = updated
                        appState.updateScratchpadNote(target)
                    }
                )

                // Toolbar
                HStack(spacing: 8) {
                    OmniSegmentedControl(
                        options: [(0, OmniL10n.loc("编辑")), (1, OmniL10n.loc("分栏预览")), (2, "Markdown")],
                        selection: $viewMode
                    )

                    OmniActionButton(title: OmniL10n.loc("行内算式计算"), systemImage: "function", role: .secondary, height: 26) {
                        evaluateLastNonEmptyLine(in: contentBinding)
                    }
                    .keyboardShortcut("e", modifiers: .command)
                    .help(OmniL10n.loc("计算最后一行算式/单位换算 (⌘E)"))

                    if let evalResult = inlineEvalOutput {
                        OmniBadge(text: "= \(evalResult)", color: .orange, showDot: true)
                    }

                    Spacer()

                    if appState.isAIReady && !contentBinding.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Menu {
                            Button(OmniL10n.loc("AI 整理为结构化 Markdown")) {
                                omniAskAI?(.polish, OmniL10n.locf("请将以下草稿整理为结构清晰的 Markdown（保留全部要点与数字，合理使用标题与列表）：\n%@", contentBinding.wrappedValue))
                            }
                            Button(OmniL10n.loc("AI 提炼核心摘要")) {
                                omniAskAI?(.summarize, contentBinding.wrappedValue)
                            }
                            Button(OmniL10n.loc("AI 提取待办清单 (- [ ])")) {
                                omniAskAI?(.summarize, OmniL10n.locf("请从以下内容中提取可执行的 Markdown 待办清单（每行以 - [ ] 开头）：\n%@", contentBinding.wrappedValue))
                            }
                            Button(OmniL10n.loc("AI 文本润色")) {
                                omniAskAI?(.polish, contentBinding.wrappedValue)
                            }
                        } label: {
                            HStack(spacing: 4) {
                                Image(systemName: "sparkles")
                                    .font(.system(size: 11, weight: .semibold))
                                Text("AI")
                                    .font(.system(size: 11.5, weight: .semibold))
                            }
                            .padding(.horizontal, 9)
                            .frame(height: 24)
                            .background(RoundedRectangle(cornerRadius: 6).fill(Color.accentColor.opacity(0.14)))
                            .foregroundStyle(Color.accentColor)
                        }
                        .menuStyle(.borderlessButton)
                        .fixedSize()
                    }

                    CopyActionButton(title: OmniL10n.loc("复制全文"), valueToCopy: contentBinding.wrappedValue, compact: true)

                    OmniActionButton(title: OmniL10n.loc("导出 .md"), systemImage: "square.and.arrow.up", role: .secondary, height: 24) {
                        exportMarkdown(note: note)
                    }

                    OmniActionButton(title: OmniL10n.loc("送去翻译"), systemImage: "character.book.closed", role: .secondary, height: 24) {
                        appState.openStandaloneTool(.translator, initialInput: contentBinding.wrappedValue)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                .background(OmniPalette.subtleSurface(colorScheme))

                Divider().opacity(0.4)

                // Editor / Markdown Preview Body
                Group {
                    switch viewMode {
                    case 0:
                        OmniCodeEditor(title: note.title, text: contentBinding, showPasteClear: false, language: .plain)
                            .padding(14)
                    case 1:
                        HStack(spacing: 12) {
                            OmniCodeEditor(title: OmniL10n.loc("Markdown 源码"), text: contentBinding, showPasteClear: false, language: .plain)
                            markdownPreviewCard(contentBinding.wrappedValue, contentBinding: contentBinding)
                        }
                        .padding(14)
                    default:
                        markdownPreviewCard(contentBinding.wrappedValue, contentBinding: contentBinding)
                            .padding(14)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                Divider().opacity(0.45)

                // Status Bar
                let textVal = contentBinding.wrappedValue
                let linesCount = max(1, textVal.components(separatedBy: .newlines).count)
                let wordsCount = textVal.split { $0.isWhitespace || $0.isNewline }.count
                HStack(spacing: 16) {
                    Text(OmniL10n.locf("%@ 行 · %@ 词 · %@ 字符", "\(linesCount)", "\(wordsCount)", "\(textVal.count)"))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                    Spacer()
                    if let shortcut = appState.hotkeyManager.activeDisplayLabel(for: .scratchpad) {
                        Text(OmniL10n.locf("自动本地持久化 · 快捷键 %@", "\(shortcut)"))
                            .font(.system(size: 10.5))
                            .foregroundStyle(.tertiary)
                    } else {
                        Text(OmniL10n.loc("自动本地持久化"))
                            .font(.system(size: 10.5))
                            .foregroundStyle(.tertiary)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 7)
            }
        }
        .onAppear {
            if selectedNoteID == nil {
                selectedNoteID = appState.scratchpadNotes.first?.id
            }
            consumeInboxIfNeeded()
        }
        .onChange(of: appState.toolInboxRevision(for: .scratchpad)) { _, _ in
            consumeInboxIfNeeded()
        }
        .onDisappear {
            appState.scratchpadStore.flushImmediately()
        }
        .sheet(isPresented: $showNewNoteSheet) {
            VStack(alignment: .leading, spacing: 12) {
                Text(OmniL10n.loc("新建灵感便签页"))
                    .font(.system(size: 15, weight: .bold))
                OmniTextField(placeholder: OmniL10n.loc("例如：Docker 命令备忘"), text: $newNoteTitle, monospaced: false)
                HStack(spacing: 8) {
                    Text(OmniL10n.loc("标签颜色"))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    ForEach(paletteColors, id: \.self) { hex in
                        Button {
                            newNoteHex = hex
                        } label: {
                            Circle()
                                .fill(Color(hex: hex))
                                .frame(width: 22, height: 22)
                                .overlay(
                                    Circle().strokeBorder(Color.white, lineWidth: newNoteHex == hex ? 2.5 : 0)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                HStack {
                    Spacer()
                    OmniActionButton(title: OmniL10n.loc("取消"), role: .secondary) { showNewNoteSheet = false }
                    OmniActionButton(title: OmniL10n.loc("创建"), role: .primary) {
                        let cleanTitle = newNoteTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                        let created = appState.addScratchpadNote(
                            title: cleanTitle.isEmpty ? OmniL10n.locf("便签 %@", "\(appState.scratchpadNotes.count + 1)") : cleanTitle,
                            content: "",
                            accentHex: newNoteHex
                        )
                        selectedNoteID = created.id
                        showNewNoteSheet = false
                    }
                }
            }
            .padding(18)
            .frame(width: 380)
        }
        .sheet(isPresented: $showEditNoteSheet) {
            VStack(alignment: .leading, spacing: 12) {
                Text(OmniL10n.loc("编辑便签标签"))
                    .font(.system(size: 15, weight: .bold))
                OmniTextField(placeholder: OmniL10n.loc("标签标题"), text: $editNoteTitle, monospaced: false)
                HStack(spacing: 8) {
                    Text(OmniL10n.loc("标签颜色"))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    ForEach(paletteColors, id: \.self) { hex in
                        Button {
                            editNoteHex = hex
                        } label: {
                            Circle()
                                .fill(Color(hex: hex))
                                .frame(width: 22, height: 22)
                                .overlay(
                                    Circle().strokeBorder(Color.white, lineWidth: editNoteHex == hex ? 2.5 : 0)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                HStack {
                    Spacer()
                    OmniActionButton(title: OmniL10n.loc("取消"), role: .secondary) { showEditNoteSheet = false }
                    OmniActionButton(title: OmniL10n.loc("保存"), role: .primary) {
                        if var target = activeNote {
                            let cleanTitle = editNoteTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                            if !cleanTitle.isEmpty {
                                target.title = cleanTitle
                            }
                            target.accentHex = editNoteHex
                            appState.updateScratchpadNote(target)
                        }
                        showEditNoteSheet = false
                    }
                }
            }
            .padding(18)
            .frame(width: 380)
        }
        .alert(
            OmniL10n.locf("确认删除便签「%@」？", "\(pendingDeleteNote?.title ?? "")"),
            isPresented: Binding(
                get: { pendingDeleteNote != nil },
                set: { if !$0 { pendingDeleteNote = nil } }
            )
        ) {
            Button(OmniL10n.loc("取消"), role: .cancel) { pendingDeleteNote = nil }
            Button(OmniL10n.loc("删除"), role: .destructive) {
                if let target = pendingDeleteNote {
                    appState.deleteScratchpadNote(id: target.id)
                    selectedNoteID = appState.scratchpadNotes.first?.id
                    pendingDeleteNote = nil
                }
            }
        } message: {
            Text(OmniL10n.loc("该便签内容将从本地存储永久移除。"))
        }
    }

    private func consumeInboxIfNeeded() {
        let rev = appState.toolInboxRevision(for: .scratchpad)
        guard rev != lastConsumedInboxRev else { return }
        lastConsumedInboxRev = rev
        guard let incoming = appState.latestToolInput(for: .scratchpad),
              !incoming.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        if var active = activeNote, active.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            active.content = incoming
            appState.updateScratchpadNote(active)
        } else if activeNote?.content != incoming {
            let created = appState.addScratchpadNote(
                title: OmniL10n.locf("传入文本 %@", "\(appState.scratchpadNotes.count + 1)"),
                content: incoming,
                accentHex: paletteColors[appState.scratchpadNotes.count % paletteColors.count]
            )
            selectedNoteID = created.id
        }
    }

    private func toggleChecklistLine(_ lineIndex: Int, in contentBinding: Binding<String>) {
        var lines = contentBinding.wrappedValue.components(separatedBy: .newlines)
        guard lines.indices.contains(lineIndex) else { return }
        let line = lines[lineIndex]
        if let range = line.range(of: "- [ ] ") {
            lines[lineIndex] = line.replacingCharacters(in: range, with: "- [x] ")
        } else if let range = line.range(of: "- [x] ", options: [.caseInsensitive]) {
            lines[lineIndex] = line.replacingCharacters(in: range, with: "- [ ] ")
        }
        contentBinding.wrappedValue = lines.joined(separator: "\n")
    }

    private func markdownPreviewCard(_ raw: String, contentBinding: Binding<String>) -> some View {
        ScrollView {
            OmniMarkdownView(
                markdown: raw,
                appLanguage: appState.appLanguage,
                onToggleChecklistLine: { lineIdx in
                    toggleChecklistLine(lineIdx, in: contentBinding)
                }
            )
            .padding(14)
        }
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(OmniPalette.cardFill(colorScheme))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(OmniPalette.borderColor(colorScheme), lineWidth: 0.75)
        )
    }

    private func evaluateLastNonEmptyLine(in contentBinding: Binding<String>) {
        let lines = contentBinding.wrappedValue.components(separatedBy: .newlines)
        guard let targetIdx = lines.lastIndex(where: { ScratchpadStore.evaluateInlineLine($0) != nil }),
              let value = ScratchpadStore.evaluateInlineLine(lines[targetIdx]) else {
            ToastHUDController.shared.show(message: OmniL10n.loc("未识别到可计算的算式或单位换算行"), symbol: "function", accent: .orange)
            return
        }
        inlineEvalOutput = value
        var mutableLines = lines
        let lineTrimmed = mutableLines[targetIdx].trimmingCharacters(in: .whitespaces)
        if lineTrimmed.hasSuffix("=") {
            mutableLines[targetIdx] = "\(lineTrimmed) \(value)"
        } else {
            mutableLines[targetIdx] = "\(lineTrimmed) = \(value)"
        }
        contentBinding.wrappedValue = mutableLines.joined(separator: "\n")
        ToastHUDController.shared.show(message: OmniL10n.locf("已计算：%@", "\(value)"), symbol: "checkmark.circle.fill", accent: .green)
    }

    private func exportMarkdown(note: ScratchpadNote) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.plainText]
        panel.nameFieldStringValue = "\(note.title).md"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try note.content.write(to: url, atomically: true, encoding: .utf8)
            ToastHUDController.shared.show(message: OmniL10n.locf("已导出 %@", "\(url.lastPathComponent)"), symbol: "checkmark.circle.fill", accent: .green)
        } catch {
            ToastHUDController.shared.show(message: OmniL10n.locf("导出失败：%@", "\(error.localizedDescription)"), symbol: "exclamationmark.triangle.fill", accent: .red)
        }
    }
}

// MARK: - 3. App & Homebrew Updater Center (Latest / Cork inspired)

struct AppUpdaterView: View {
    @Environment(\.colorScheme) private var colorScheme
    let appState: AppState

    enum FilterMode: String, CaseIterable, Identifiable {
        case all = "全部"
        case brew = "Homebrew"
        case sparkle = "Sparkle 应用"

        var id: String { rawValue }
        var localizedTitle: String { OmniL10n.loc(rawValue) }
    }

    @State private var candidates: [AppUpdateCandidate] = []
    @State private var brewAvailable: Bool = AppUpdaterEngine.findBrewExecutable() != nil
    @State private var filter: FilterMode = .all
    @State private var isScanning = false
    @State private var hasScanned = false
    @State private var isUpgrading = false
    @State private var upgradeProcess: Process?
    @State private var upgradeLog = ""
    @State private var showLog = false
    @State private var errorMessage: String?

    private var filteredCandidates: [AppUpdateCandidate] {
        candidates.filter { item in
            switch filter {
            case .all: return true
            case .brew: return item.source == .brewFormula || item.source == .brewCask
            case .sparkle: return item.source == .sparkleApp
            }
        }
    }

    private var brewCandidates: [AppUpdateCandidate] {
        candidates.filter { $0.source == .brewFormula || $0.source == .brewCask }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                // Hero Status Card
                OmniCard(padding: 16) {
                    HStack(spacing: 14) {
                        ZStack {
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .fill(Color(hex: "#10B981").opacity(0.16))
                                .frame(width: 44, height: 44)
                            Image(systemName: "arrow.down.app.fill")
                                .font(.system(size: 19, weight: .semibold))
                                .foregroundStyle(Color(hex: "#10B981"))
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 8) {
                                Text(OmniL10n.loc("应用与 Homebrew 更新中心"))
                                    .font(.system(size: 16, weight: .bold))
                                if hasScanned {
                                    OmniBadge(
                                        text: candidates.isEmpty ? OmniL10n.loc("全部为最新版") : OmniL10n.locf("发现 %@ 项可更新", "\(candidates.count)"),
                                        color: candidates.isEmpty ? .green : .orange,
                                        showDot: true
                                    )
                                }
                                if !brewAvailable {
                                    OmniBadge(text: OmniL10n.loc("未检测到 Homebrew"), color: .secondary)
                                }
                            }
                            Text(OmniL10n.loc("并发检查本机 Homebrew Formula/Cask（brew outdated）与安装应用的 Sparkle Appcast 更新源，支持一键升级 Brew 软件包。"))
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        }

                        Spacer()

                        HStack(spacing: 8) {
                            if isUpgrading {
                                OmniActionButton(
                                    title: OmniL10n.loc("取消升级"),
                                    systemImage: "stop.circle",
                                    role: .destructive,
                                    height: 28
                                ) {
                                    upgradeProcess?.terminate()
                                }
                            } else if !brewCandidates.isEmpty {
                                OmniActionButton(
                                    title: OmniL10n.locf("一键升级 Brew (%@)", "\(brewCandidates.count)"),
                                    systemImage: "bolt.fill",
                                    role: .secondary,
                                    height: 28
                                ) {
                                    upgradeAllBrew()
                                }
                                .disabled(isScanning)
                            }

                            OmniActionButton(
                                title: isScanning ? OmniL10n.loc("扫描中…") : OmniL10n.loc("扫描全部更新"),
                                systemImage: "arrow.clockwise",
                                role: .primary,
                                tint: Color(hex: "#10B981"),
                                height: 28
                            ) {
                                scanUpdates()
                            }
                            .disabled(isScanning || isUpgrading)
                        }
                    }
                }

                // Filter Strip
                HStack(spacing: 8) {
                    ForEach(FilterMode.allCases) { mode in
                        let active = filter == mode
                        Button {
                            filter = mode
                        } label: {
                            Text(mode.localizedTitle)
                                .font(.system(size: 11.5, weight: active ? .semibold : .medium))
                                .padding(.horizontal, 12)
                                .frame(height: 26)
                                .background(Capsule().fill(active ? Color.accentColor : OmniPalette.subtleSurface(colorScheme)))
                                .foregroundStyle(active ? Color.white : Color.primary)
                        }
                        .buttonStyle(.plain)
                    }

                    Spacer()

                    if !upgradeLog.isEmpty {
                        OmniPillToggle(title: showLog ? OmniL10n.loc("隐藏升级日志") : OmniL10n.loc("查看升级日志"), isOn: $showLog, systemImage: "terminal")
                    }
                }

                if let errorMessage {
                    OmniCard(padding: 12, highlightBorder: .orange.opacity(0.45)) {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                            Text(errorMessage)
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        }
                    }
                }

                if showLog && !upgradeLog.isEmpty {
                    OmniCodeViewer(title: OmniL10n.loc("Homebrew 升级执行输出"), text: upgradeLog, language: .plain)
                        .frame(height: 200)
                }

                if !hasScanned && !isScanning {
                    OmniEmptyState(
                        icon: "arrow.down.circle",
                        title: OmniL10n.loc("准备检查本机软件与包更新"),
                        subtitle: OmniL10n.loc("点击「扫描全部更新」即可检测 Homebrew 过期包与本机桌面应用新版"),
                        actionTitle: OmniL10n.loc("立即扫描")
                    ) {
                        scanUpdates()
                    }
                } else if isScanning && candidates.isEmpty {
                    OmniCard(padding: 32) {
                        HStack(spacing: 12) {
                            ProgressView()
                            Text(OmniL10n.loc("正在检测 Homebrew 包与 Sparkle 应用 Appcast 更新源…"))
                                .font(.system(size: 13))
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                    }
                } else if filteredCandidates.isEmpty {
                    OmniEmptyState(
                        icon: "checkmark.seal.fill",
                        title: OmniL10n.loc("当前分类下所有软件均已最新"),
                        subtitle: OmniL10n.loc("如刚安装或升级过软件，可再次点击右上角重新扫描")
                    )
                } else {
                    VStack(spacing: 8) {
                        ForEach(filteredCandidates) { item in
                            updateCandidateRow(item)
                        }
                    }
                }
            }
            .padding(16)
        }
    }

    private func updateCandidateRow(_ item: AppUpdateCandidate) -> some View {
        OmniCard(padding: 13) {
            HStack(spacing: 12) {
                if let appPath = item.appPath {
                    FileIconView(path: appPath, size: 32)
                } else {
                    ZStack {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color.orange.opacity(0.15))
                            .frame(width: 32, height: 32)
                        Image(systemName: item.source == .brewCask ? "macwindow.badge.plus" : "shippingbox.fill")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.orange)
                    }
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(item.name)
                            .font(.system(size: 13.5, weight: .semibold))
                        OmniBadge(
                            text: item.source.badgeTitle,
                            color: item.source == .sparkleApp ? .blue : .orange
                        )
                    }
                    HStack(spacing: 6) {
                        Text(item.currentVersion)
                            .foregroundStyle(.secondary)
                        Image(systemName: "arrow.right")
                            .font(.system(size: 9))
                            .foregroundStyle(.tertiary)
                        Text(item.latestVersion)
                            .fontWeight(.semibold)
                            .foregroundStyle(.green)
                    }
                    .font(.system(size: 11.5, design: .monospaced))
                }

                Spacer()

                if item.source == .brewFormula || item.source == .brewCask, let token = item.upgradeToken {
                    let cmd = item.source == .brewCask ? "brew upgrade --cask \(token)" : "brew upgrade \(token)"
                    CopyActionButton(title: OmniL10n.loc("命令"), valueToCopy: cmd, compact: true)
                    OmniActionButton(title: OmniL10n.loc("升级"), systemImage: "arrow.down.circle.fill", role: .primary, height: 26) {
                        upgradeSingleBrew(item)
                    }
                    .disabled(isUpgrading)
                } else if let dl = item.downloadURL ?? item.homepageURL, let url = URL(string: dl) {
                    OmniActionButton(title: OmniL10n.loc("下载/详情"), systemImage: "safari", role: .primary, height: 26) {
                        NSWorkspace.shared.open(url)
                    }
                }
            }
        }
    }

    private func scanUpdates() {
        isScanning = true
        errorMessage = nil
        Task {
            async let brewResult = AppUpdaterEngine.checkBrewUpdates()
            async let sparkleResult = AppUpdaterEngine.checkSparkleUpdates()
            let (brew, sparkle) = await (brewResult, sparkleResult)

            brewAvailable = brew.brewAvailable
            errorMessage = brew.error
            candidates = (brew.candidates + sparkle).sorted {
                $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
            hasScanned = true
            isScanning = false
        }
    }

    private func upgradeSingleBrew(_ item: AppUpdateCandidate) {
        guard let brewPath = AppUpdaterEngine.findBrewExecutable(), let token = item.upgradeToken else { return }
        let args = item.source == .brewCask ? ["upgrade", "--cask", token] : ["upgrade", token]
        runBrewUpgrade(brewPath: brewPath, arguments: args, label: item.name)
    }

    private func upgradeAllBrew() {
        guard let brewPath = AppUpdaterEngine.findBrewExecutable() else { return }
        runBrewUpgrade(brewPath: brewPath, arguments: ["upgrade"], label: OmniL10n.loc("全部 Homebrew 包"))
    }

    private func runBrewUpgrade(brewPath: String, arguments: [String], label: String) {
        guard !isUpgrading else { return }
        isUpgrading = true
        showLog = true
        upgradeLog += "==> \(brewPath) \(arguments.joined(separator: " "))\n"

        let p = Process()
        p.executableURL = URL(fileURLWithPath: brewPath)
        p.arguments = arguments
        var env = ProcessInfo.processInfo.environment
        env["HOMEBREW_NO_AUTO_UPDATE"] = "1"
        p.environment = env
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        upgradeProcess = p

        pipe.fileHandleForReading.readabilityHandler = { handle in
            let chunk = handle.availableData
            if chunk.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            guard let str = String(data: chunk, encoding: .utf8) else { return }
            Task { @MainActor in
                upgradeLog += str
            }
        }

        Task.detached(priority: .userInitiated) {
            do {
                try p.run()
                p.waitUntilExit()
                pipe.fileHandleForReading.readabilityHandler = nil
                let remaining = pipe.fileHandleForReading.readDataToEndOfFile()
                let tail = String(data: remaining, encoding: .utf8) ?? ""
                let exitCode = p.terminationStatus
                await MainActor.run {
                    if !tail.isEmpty {
                        upgradeLog += tail
                    }
                    upgradeLog += "\n"
                    upgradeProcess = nil
                    isUpgrading = false
                    if exitCode == 0 {
                        ToastHUDController.shared.show(message: OmniL10n.locf("已完成「%@」升级", "\(label)"), symbol: "checkmark.seal.fill", accent: .green)
                    } else {
                        ToastHUDController.shared.show(message: OmniL10n.locf("「%@」升级退出异常（状态码 %@）", "\(label)", "\(exitCode)"), symbol: "exclamationmark.triangle.fill", accent: .red)
                    }
                    scanUpdates()
                }
            } catch {
                pipe.fileHandleForReading.readabilityHandler = nil
                await MainActor.run {
                    upgradeLog += OmniL10n.locf("执行失败：%@\n", "\(error.localizedDescription)")
                    upgradeProcess = nil
                    isUpgrading = false
                    ToastHUDController.shared.show(message: OmniL10n.locf("升级失败：%@", error.localizedDescription), symbol: "exclamationmark.triangle.fill", accent: .red)
                }
            }
        }
    }
}
