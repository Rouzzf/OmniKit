import AppKit
import OmniKitCore
import SwiftUI

struct ClipboardHistoryView: View {
    let appState: AppState
    @State private var query = ""
    @State private var selectedKind: ClipboardKind? = nil
    @State private var pinnedOnly = false
    @State private var selectedItemID: UUID?
    @State private var showClearUnpinnedConfirm = false
    @State private var showPrivacyPopover = false
    @State private var newExcludedBundleInput = ""
    @State private var decodedImage: NSImage?
    @State private var decodedCGImage: CGImage?
    @State private var decodedRichText: AttributedString?
    @State private var primaryDetectedMatch: SmartMatchResult?

    private var filteredItems: [ClipboardItem] {
        _ = appState.clipboardService.items.count
        return appState.clipboardService.filtered(query: query, kind: selectedKind, pinnedOnly: pinnedOnly)
    }

    private var selectedItem: ClipboardItem? {
        filteredItems.first(where: { $0.id == selectedItemID }) ?? filteredItems.first
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                OmniSearchField(placeholder: OmniL10n.loc("搜索剪贴记录、图片内文字、来源应用或色值…"), text: $query)

                OmniSegmentedControl(
                    options: [(ClipboardKind?.none, appState.t("全部", "All"))] + ClipboardKind.allCases.map { (ClipboardKind?.some($0), $0.title) },
                    selection: $selectedKind
                )

                OmniPillToggle(title: appState.t("仅看置顶", "Pinned"), isOn: $pinnedOnly, systemImage: "pin")

                OmniActionButton(title: appState.t("悬浮拾取器", "Floating Picker"), systemImage: "rectangle.stack", role: .secondary) {
                    appState.onToggleClipboardPicker?()
                }

                OmniActionButton(title: appState.t("隐私排除", "Privacy"), systemImage: "hand.raised.shield", role: .secondary) {
                    showPrivacyPopover.toggle()
                }
                .popover(isPresented: $showPrivacyPopover, arrowEdge: .bottom) {
                    privacyExclusionsPopover
                }

                OmniActionButton(title: appState.t("清空未置顶", "Clear Unpinned"), systemImage: "trash", role: .destructive) {
                    showClearUnpinnedConfirm = true
                }
                .disabled(!appState.clipboardService.items.contains(where: { !$0.isPinned }))
            }
            .padding(16)

            Divider().opacity(0.5)

            HStack(spacing: 0) {
                if filteredItems.isEmpty {
                    OmniEmptyState(
                        icon: "clipboard",
                        title: appState.t("没有匹配的剪贴板记录", "No Matching Clipboard Items"),
                        subtitle: appState.t("在任意应用中复制文本、链接、颜色代码或图片后将自动记录到这里", "Copy text, URLs, colors, or images anywhere to see them here")
                    )
                    .frame(width: 340)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 4) {
                            ForEach(filteredItems) { item in
                                ClipboardHistoryRow(
                                    item: item,
                                    isSelected: (selectedItemID ?? filteredItems.first?.id) == item.id,
                                    onSelect: { selectedItemID = item.id },
                                    onCopy: { appState.clipboardService.copyToPasteboard(item, autoPaste: false) },
                                    onTogglePin: { appState.clipboardService.togglePin(id: item.id) },
                                    onDelete: { appState.clipboardService.delete(id: item.id) }
                                )
                            }
                        }
                        .padding(10)
                    }
                    .frame(width: 340)
                }

                Divider().opacity(0.5)

                if let current = selectedItem {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack {
                            OmniBadge(text: current.kind.title, color: .green)
                            if let app = current.sourceApp {
                                Text(OmniL10n.locf("来自 %@", "\(app)"))
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            OmniActionButton(
                                title: current.isPinned ? OmniL10n.loc("取消置顶") : OmniL10n.loc("置顶"),
                                systemImage: current.isPinned ? "pin.slash" : "pin",
                                role: .secondary,
                                height: 26
                            ) {
                                appState.clipboardService.togglePin(id: current.id)
                            }

                            if current.kind == .richText, let plain = current.text {
                                OmniActionButton(title: OmniL10n.loc("复制纯文本"), role: .secondary, height: 26) {
                                    appState.clipboardService.copyPlainText(plain, toastMessage: OmniL10n.loc("已复制纯文本"))
                                }
                            }

                            OmniActionButton(title: OmniL10n.loc("删除"), systemImage: "trash", role: .destructive, height: 26) {
                                appState.clipboardService.delete(id: current.id)
                            }
                        }

                        if current.kind == .image {
                            VStack(alignment: .leading, spacing: 8) {
                                OmniCard(padding: 12) {
                                    if let img = decodedImage {
                                        Image(nsImage: img)
                                            .resizable()
                                            .aspectRatio(contentMode: .fit)
                                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                                            .clipShape(RoundedRectangle(cornerRadius: 8))
                                    } else {
                                        ProgressView(OmniL10n.loc("正在加载图片预览…"))
                                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                                    }
                                }
                                if let ocr = current.ocrText, !ocr.isEmpty {
                                    OmniCard(padding: 10) {
                                        HStack(alignment: .top, spacing: 8) {
                                            OmniBadge(text: "OCR", color: .indigo)
                                            Text(ocr)
                                                .font(.system(size: 11.5))
                                                .foregroundStyle(.secondary)
                                                .textSelection(.enabled)
                                                .lineLimit(3)
                                                .frame(maxWidth: .infinity, alignment: .leading)
                                            CopyActionButton(title: OmniL10n.loc("复制图中文字"), valueToCopy: ocr)
                                        }
                                    }
                                }
                            }
                        } else if current.kind == .file {
                            OmniCard(padding: 12) {
                                ClipboardFilePathsPreview(paths: current.filePaths, compact: false)
                            }
                        } else if current.kind == .richText,
                                  let attr = decodedRichText {
                            OmniCard(padding: 12) {
                                ScrollView {
                                    Text(attr)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .textSelection(.enabled)
                                }
                            }
                        } else {
                            if current.kind == .color, let hex = current.hexColor {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(Color(hex: hex))
                                    .frame(height: 76)
                                    .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))
                            }
                            OmniCodeViewer(title: OmniL10n.loc("完整内容"), text: current.text ?? "")
                        }

                        HStack {
                            if let txt = current.text {
                                let lines = max(1, txt.components(separatedBy: .newlines).count)
                                Text(OmniL10n.locf("%@ 字符 · %@ 行 · %@ 字节 · %@", "\(txt.count)", "\(lines)", "\(txt.utf8.count)", "\(current.createdAt.formatted(date: .abbreviated, time: .standard))"))
                                    .font(.system(size: 11))
                                    .foregroundStyle(.tertiary)
                                    .monospacedDigit()
                            } else {
                                Text(current.createdAt.formatted(date: .abbreviated, time: .standard))
                                    .font(.system(size: 11))
                                    .foregroundStyle(.tertiary)
                            }
                            Spacer()

                            if current.kind == .image, let cg = decodedCGImage {
                                if appState.isAIReady {
                                    OmniActionButton(title: OmniL10n.loc("AI 识图"), systemImage: "sparkles", role: .secondary) {
                                        appState.aiService.cancelCurrentRun()
                                        appState.aiService.archiveCurrentConversationIfNeeded()
                                        appState.openAIAssistant(action: .ask, initialInput: "", autoRun: false)
                                        appState.aiService.attachImage(cgImage: cg)
                                    }
                                }
                                OmniActionButton(title: OmniL10n.loc("OCR 识字"), systemImage: "text.viewfinder", role: .secondary) {
                                    appState.screenshotService.performOCR(on: cg)
                                }
                                OmniActionButton(title: OmniL10n.loc("识字并翻译"), systemImage: "character.book.closed.fill", role: .secondary) {
                                    appState.screenshotService.performOCRTranslate(on: cg)
                                }
                            } else if let txt = current.text, !txt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                if current.kind == .url,
                                   let rawURL = URL(string: txt.trimmingCharacters(in: .whitespacesAndNewlines)),
                                   rawURL.scheme == "http" || rawURL.scheme == "https" {
                                    OmniActionButton(title: OmniL10n.loc("打开链接"), systemImage: "safari", role: .secondary, height: 28) {
                                        NSWorkspace.shared.open(rawURL)
                                    }
                                }
                                if let instant = primaryDetectedMatch?.instantCopyValue, !instant.isEmpty {
                                    CopyActionButton(title: "= \(instant)", valueToCopy: instant, toastMessage: OmniL10n.locf("已复制 %@", instant), compact: true)
                                }
                                if appState.isAIReady {
                                    let isTrace = ClipboardIntentDetector.looksLikeErrorOrStackTrace(txt)
                                    OmniActionButton(
                                        title: isTrace ? OmniL10n.loc("AI 排错") : OmniL10n.loc("交给 AI"),
                                        systemImage: "sparkles",
                                        role: .secondary,
                                        height: 28
                                    ) {
                                        appState.openAIAssistant(
                                            action: isTrace ? .explainError : .ask,
                                            initialInput: txt,
                                            autoRun: isTrace
                                        )
                                    }
                                    .keyboardShortcut("i", modifiers: .command)
                                }
                            }

                            if let match = primaryDetectedMatch,
                               let targetTool = standaloneTool(for: match.kind) {
                                OmniActionButton(title: OmniL10n.locf("用 %@ 打开", "\(match.badge)"), systemImage: match.sfSymbol, role: .secondary, height: 28) {
                                    appState.openStandaloneTool(targetTool, initialInput: match.initialInput)
                                }
                            }

                            if let plain = current.text ?? current.hexColor {
                                OmniActionButton(title: OmniL10n.loc("纯文本复制"), role: .secondary) {
                                    appState.clipboardService.copyPlainText(plain, toastMessage: OmniL10n.loc("已复制纯文本"))
                                }
                            }

                            OmniActionButton(title: OmniL10n.loc("复制此项"), systemImage: "doc.on.doc", role: .primary) {
                                appState.clipboardService.copyToPasteboard(current, autoPaste: false)
                            }
                        }
                    }
                    .padding(16)
                    .frame(minWidth: 300)
                } else {
                    OmniEmptyState(icon: "doc.text.magnifyingglass", title: OmniL10n.loc("选择一条记录"), subtitle: OmniL10n.loc("在左侧列表点击条目以查看完整内容与元数据"))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
        .task(id: selectedItem?.id) {
            decodedImage = nil
            decodedCGImage = nil
            decodedRichText = nil
            primaryDetectedMatch = nil
            guard let item = selectedItem else { return }
            if item.kind == .image, let imageURL = appState.clipboardService.imageURL(for: item) {
                let data: Data? = await Task.detached(priority: .userInitiated) { () -> Data? in
                    try? Data(contentsOf: imageURL)
                }.value
                guard !Task.isCancelled else { return }
                let loaded = data.flatMap { NSImage(data: $0) }
                decodedImage = loaded
                decodedCGImage = loaded?.cgImage(forProposedRect: nil, context: nil, hints: nil)
            } else if item.kind == .richText, let rtfURL = appState.clipboardService.richTextURL(for: item) {
                let rawData: Data? = await Task.detached(priority: .userInitiated) {
                    try? Data(contentsOf: rtfURL)
                }.value
                guard !Task.isCancelled else { return }
                if let rawData,
                   let nsAttr = try? NSAttributedString(
                       data: rawData,
                       options: [.documentType: NSAttributedString.DocumentType.rtf],
                       documentAttributes: nil
                   ) {
                    decodedRichText = AttributedString(nsAttr)
                }
            } else if let text = item.text {
                let match = await Task.detached(priority: .userInitiated) {
                    ClipboardIntentDetector.detect(from: text).first
                }.value
                guard !Task.isCancelled else { return }
                primaryDetectedMatch = match
            }
        }
        .alert(OmniL10n.loc("确认清空所有未置顶记录？"), isPresented: $showClearUnpinnedConfirm) {
            Button(OmniL10n.loc("取消"), role: .cancel) {}
            Button(OmniL10n.loc("清空未置顶"), role: .destructive) {
                appState.clipboardService.clearUnpinned()
            }
        } message: {
            Text(OmniL10n.loc("置顶的剪贴板记录将被保留，其余历史记录与图片缓存将被移除。"))
        }
    }

    private var privacyExclusionsPopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(OmniL10n.loc("自定义隐私排除应用 (Bundle ID)"))
                .font(.system(size: 13, weight: .semibold))
            Text(OmniL10n.loc("内置已排除主流密码管理器；下方可追加任意应用或终端标识符，记录时将自动跳过"))
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            HStack(spacing: 6) {
                TextField("com.example.secretapp", text: $newExcludedBundleInput)
                    .textFieldStyle(.roundedBorder)
                OmniActionButton(title: OmniL10n.loc("添加"), role: .primary, height: 24) {
                    appState.clipboardService.addExcludedBundleID(newExcludedBundleInput)
                    newExcludedBundleInput = ""
                }
            }
            if appState.clipboardService.customExcludedBundleIDs.isEmpty {
                Text(OmniL10n.loc("暂无自定义排除项"))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.tertiary)
                    .padding(.vertical, 4)
            } else {
                ScrollView {
                    VStack(spacing: 4) {
                        ForEach(appState.clipboardService.customExcludedBundleIDs, id: \.self) { bid in
                            HStack {
                                Text(bid)
                                    .font(.system(size: 11.5, design: .monospaced))
                                Spacer()
                                Button {
                                    appState.clipboardService.removeExcludedBundleID(bid)
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.05)))
                        }
                    }
                }
                .frame(maxHeight: 140)
            }
        }
        .padding(14)
        .frame(width: 320)
    }

    private func standaloneTool(for kind: DetectedIntentKind) -> StandaloneToolID? {
        switch kind {
        case .json: return .devJSON
        case .timestamp, .dateString: return .devTimestamp
        case .numberBase: return .devNumberBase
        case .jwt: return .devJWT
        case .cron: return .devCron
        case .hexColor: return .devColorLab
        case .urlEncoded, .base64: return .devEncoder
        case .timezone: return .devTimestamp
        default: return nil
        }
    }
}

private struct ClipboardHistoryRow: View {
    let item: ClipboardItem
    let isSelected: Bool
    let onSelect: () -> Void
    let onCopy: () -> Void
    let onTogglePin: () -> Void
    let onDelete: () -> Void

    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 10) {
            if item.kind == .color, let hex = item.hexColor {
                RoundedRectangle(cornerRadius: 5)
                    .fill(Color(hex: hex))
                    .frame(width: 20, height: 20)
                    .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Color.primary.opacity(0.15), lineWidth: 0.7))
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color.primary.opacity(0.06))
                        .frame(width: 24, height: 24)
                    Image(systemName: item.kind.sfSymbol)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(item.previewTitle)
                    .font(.system(size: 12.5, weight: isSelected ? .semibold : .regular))
                    .lineLimit(1)
                HStack(spacing: 6) {
                    if let app = item.sourceApp {
                        Text(app)
                    }
                    Text(item.createdAt, style: .time)
                }
                .font(.system(size: 10.5))
                .foregroundStyle(.tertiary)
            }

            Spacer()

            if isHovered {
                HStack(spacing: 4) {
                    Button(action: onCopy) {
                        Image(systemName: "doc.on.doc")
                            .font(.system(size: 11))
                    }
                    .buttonStyle(.plain)
                    .help(OmniL10n.loc("复制"))

                    Button(action: onTogglePin) {
                        Image(systemName: item.isPinned ? "pin.slash" : "pin")
                            .font(.system(size: 11))
                            .foregroundStyle(item.isPinned ? .orange : .secondary)
                    }
                    .buttonStyle(.plain)
                    .help(OmniL10n.loc("置顶/取消置顶"))

                    Button(action: onDelete) {
                        Image(systemName: "trash")
                            .font(.system(size: 11))
                            .foregroundStyle(.red)
                    }
                    .buttonStyle(.plain)
                    .help(OmniL10n.loc("删除"))
                }
            } else if item.isPinned {
                Image(systemName: "pin.fill")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.orange)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(isSelected ? Color.accentColor.opacity(0.16) : (isHovered ? Color.primary.opacity(0.05) : Color.clear))
        )
        .contentShape(Rectangle())
        .onTapGesture(count: 2, perform: onCopy)
        .onTapGesture(perform: onSelect)
        .onHover { isHovered = $0 }
    }
}

struct WindowManagerView: View {
    let appState: AppState
    @State private var workspaceName = ""

    private let layoutGroups: [(title: String, actions: [WindowSnapAction])] = [
        (OmniL10n.loc("二分屏与全屏"), [.leftHalf, .rightHalf, .topHalf, .bottomHalf, .maximize, .almostMaximize, .center]),
        (OmniL10n.loc("四象限分屏"), [.topLeft, .topRight, .bottomLeft, .bottomRight]),
        (OmniL10n.loc("三分屏与跨显示器"), [.leftThird, .centerThird, .rightThird, .nextDisplay, .previousDisplay])
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 10) {
                    Text(OmniL10n.loc("兼容 Rectangle 全局快捷键，支持单窗分屏与多窗口工作区一键保存恢复"))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    Spacer()
                    OmniActionButton(title: OmniL10n.loc("撤销分屏"), systemImage: "arrow.uturn.backward", role: .secondary, height: 26) {
                        appState.triggerWindowUndo()
                    }
                    OmniActionButton(title: OmniL10n.loc("窗口切换器"), systemImage: "rectangle.stack", role: .secondary, height: 26) {
                        appState.onToggleWindowSwitcher?()
                    }
                    OmniActionButton(title: OmniL10n.loc("App 快捷键"), systemImage: "command", role: .secondary, height: 26) {
                        appState.onToggleShortcutCheatsheet?()
                    }
                }

                if !appState.permissionManager.hasAccessibility {
                    OmniCard(highlightBorder: .orange.opacity(0.5)) {
                        HStack {
                            Image(systemName: "hand.raised.fill")
                                .font(.title2)
                                .foregroundStyle(.orange)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(OmniL10n.loc("需要「辅助功能」权限以移动与调整其他应用窗口"))
                                    .font(.system(size: 13, weight: .semibold))
                                Text(OmniL10n.loc("授权后即可在任意应用中使用 ⌃⌥←/→/↑/↓/↩/C 全局控制窗口"))
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            OmniActionButton(title: OmniL10n.loc("前往授权"), systemImage: "hand.raised.fill", role: .primary) {
                                appState.permissionManager.request(.accessibility)
                            }
                        }
                    }
                }

                OmniCard {
                    VStack(alignment: .leading, spacing: 8) {
                        Toggle(OmniL10n.loc("拖拽吸附分屏"), isOn: Binding(
                            get: { appState.dragSnapEnabled },
                            set: { appState.dragSnapEnabled = $0 }
                        ))
                        .font(.system(size: 13, weight: .semibold))
                        .toggleStyle(.switch)
                        .tint(.green)
                        Text(OmniL10n.loc("默认关闭以避免与 macOS 原生拖边平铺冲突；开启后可拖动标题栏到边缘快速半屏/全屏/四分之一屏（拖动浏览器标签页不会误触）"))
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                }

                OmniCard {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(OmniL10n.loc("多窗口工作区布局预设（保存当前各软件窗口位置，一键切换工作流）"))
                            .font(.system(size: 13.5, weight: .semibold))

                        HStack(spacing: 8) {
                            OmniTextField(placeholder: OmniL10n.loc("例如：开发联调布局 / 写文档双屏"), text: $workspaceName)
                            OmniActionButton(title: OmniL10n.loc("保存当前桌面布局"), systemImage: "macwindow.badge.plus", role: .primary) {
                                let name = workspaceName.trimmingCharacters(in: .whitespacesAndNewlines)
                                appState.saveCurrentWindowWorkspace(name: name.isEmpty ? OmniL10n.locf("工作区 %@", "\(appState.windowWorkspaces.count + 1)") : name)
                                workspaceName = ""
                            }
                        }

                        if !appState.windowWorkspaces.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 8) {
                                    ForEach(appState.windowWorkspaces) { preset in
                                        HStack(spacing: 6) {
                                            Button {
                                                appState.applyWindowWorkspace(preset)
                                            } label: {
                                                HStack(spacing: 5) {
                                                    Image(systemName: "macwindow.on.rectangle")
                                                        .font(.system(size: 11))
                                                    Text(OmniL10n.locf("%@ (%@ 窗)", "\(preset.name)", "\(preset.entries.count)"))
                                                        .font(.system(size: 12, weight: .medium))
                                                }
                                            }
                                            .buttonStyle(.plain)

                                            Button {
                                                appState.deleteWindowWorkspace(id: preset.id)
                                            } label: {
                                                Image(systemName: "xmark.circle.fill")
                                                    .font(.system(size: 11))
                                                    .foregroundStyle(.secondary)
                                            }
                                            .buttonStyle(.plain)
                                        }
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .background(Capsule().fill(Color.indigo.opacity(0.14)))
                                    }
                                }
                            }
                        }
                    }
                }

                ForEach(layoutGroups, id: \.title) { group in
                    OmniCard {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(group.title)
                                .font(.system(size: 13.5, weight: .semibold))

                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 148, maximum: 190), spacing: 10)], spacing: 10) {
                                ForEach(group.actions) { action in
                                    WindowSnapTile(
                                        action: action,
                                        shortcutLabel: appState.shortcutLabel(for: action)
                                    ) {
                                        appState.triggerWindowSnap(action)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .padding(16)
        }
        .onAppear {
            appState.permissionManager.refresh()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            appState.permissionManager.refresh()
        }
    }
}

private struct WindowSnapTile: View {
    let action: WindowSnapAction
    let shortcutLabel: String?
    let onTrigger: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: onTrigger) {
            VStack(spacing: 8) {
                MiniScreenWireframe(action: action, isHovered: isHovered)

                HStack(spacing: 4) {
                    Text(action.title)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Spacer()
                    if let shortcutLabel {
                        ShortcutBadge(text: shortcutLabel)
                    }
                }
            }
            .padding(10)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.primary.opacity(isHovered ? 0.08 : 0.04))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(isHovered ? Color.indigo.opacity(0.5) : Color.primary.opacity(0.06), lineWidth: 1)
            )
        }
        .buttonStyle(OmniInteractiveButtonStyle())
        .onHover { isHovered = $0 }
    }
}

private struct MiniScreenWireframe: View {
    let action: WindowSnapAction
    let isHovered: Bool

    var body: some View {
        let virtualFrame = CGRect(x: 0, y: 0, width: 1000, height: 600)
        let snapRect = WindowSnapGeometry.targetRect(
            for: action,
            in: virtualFrame,
            currentWindowSize: CGSize(width: 600, height: 420),
            gap: 20
        )
        let scale: CGFloat = 0.1
        let scaledW = max(8, snapRect.width * scale)
        let scaledH = max(8, snapRect.height * scale)
        let scaledX = snapRect.minX * scale
        // Convert bottom-left AppKit rect into top-left SwiftUI offset
        let swiftUIY = (virtualFrame.height - snapRect.maxY) * scale

        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(Color.primary.opacity(0.06))
                .overlay(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.15), lineWidth: 1)
                )

            if action == .nextDisplay || action == .previousDisplay {
                HStack(spacing: 6) {
                    Image(systemName: action == .nextDisplay ? "arrow.right.circle.fill" : "arrow.left.circle.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(isHovered ? Color.indigo : Color.indigo.opacity(0.75))
                }
                .frame(width: 100, height: 60)
            } else {
                RoundedRectangle(cornerRadius: 3.5, style: .continuous)
                    .fill(isHovered ? Color.indigo : Color.indigo.opacity(0.7))
                    .frame(width: scaledW, height: scaledH)
                    .offset(x: scaledX, y: swiftUIY)
            }
        }
        .frame(width: 100, height: 60)
        .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
    }
}
