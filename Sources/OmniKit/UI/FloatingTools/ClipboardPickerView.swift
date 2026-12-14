import AppKit
import OmniKitCore
import SwiftUI

struct ClipboardPickerView: View {
    let appState: AppState
    @Bindable var state: ClipboardPickerState
    let onPaste: (ClipboardItem) -> Void
    let onPastePlain: (ClipboardItem) -> Void
    let onClose: () -> Void

    @FocusState private var searchFocused: Bool
    @State private var loadedRichTextItemID: UUID?
    @State private var loadedRichText: AttributedString?

    private var filtered: [ClipboardItem] {
        switch state.selectedFilter {
        case .all:
            return appState.clipboardService.filtered(query: state.query)
        case .text:
            return appState.clipboardService.filtered(query: state.query).filter { $0.kind == .text || $0.kind == .richText }
        case .url:
            return appState.clipboardService.filtered(query: state.query, kind: .url)
        case .color:
            return appState.clipboardService.filtered(query: state.query, kind: .color)
        case .image:
            return appState.clipboardService.filtered(query: state.query, kind: .image)
        case .file:
            return appState.clipboardService.filtered(query: state.query, kind: .file)
        case .pinned:
            return appState.clipboardService.filtered(query: state.query, pinnedOnly: true)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: "clipboard")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.green)

                TextField(OmniL10n.loc("搜索剪贴板历史（支持搜图片内文字）…"), text: $state.query)
                    .textFieldStyle(.plain)
                    .font(.system(size: 15))
                    .focused($searchFocused)
                    .onChange(of: state.query) { _, _ in
                        state.selectedIndex = 0
                    }

                ShortcutBadge(text: "ESC")
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 12)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(ClipboardPickerState.FilterOption.allCases) { option in
                        let selected = state.selectedFilter == option
                        Button {
                            state.selectedFilter = option
                            state.selectedIndex = 0
                        } label: {
                            Text(option.localizedTitle)
                                .font(.system(size: 11.5, weight: selected ? .semibold : .regular))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(
                                    Capsule()
                                        .fill(selected ? Color.accentColor : Color.primary.opacity(0.06))
                                )
                                .foregroundStyle(selected ? .white : .primary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 9)
            }

            Divider().opacity(0.6)

            if filtered.isEmpty {
                OmniEmptyState(icon: "tray", title: OmniL10n.loc("没有符合条件的剪贴记录"), subtitle: OmniL10n.loc("复制任意内容后将自动出现在这里"))
            } else {
                HStack(spacing: 0) {
                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVStack(spacing: 3) {
                                ForEach(Array(filtered.enumerated()), id: \.element.id) { index, item in
                                    ClipboardPickerRow(
                                        appState: appState,
                                        item: item,
                                        index: index,
                                        isSelected: index == state.selectedIndex,
                                        onQuickPaste: { onPaste(item) }
                                    )
                                    .id(item.id)
                                    .contentShape(Rectangle())
                                    .onTapGesture(count: 2) {
                                        onPaste(item)
                                    }
                                    .onTapGesture {
                                        state.selectedIndex = index
                                    }
                                }
                            }
                            .padding(8)
                        }
                        .onChange(of: state.selectedIndex) { _, newVal in
                            if newVal < filtered.count {
                                proxy.scrollTo(filtered[newVal].id, anchor: .center)
                            }
                        }
                    }
                    .frame(width: 295)

                    Divider().opacity(0.5)

                    previewPane(for: state.selectedIndex < filtered.count ? filtered[state.selectedIndex] : nil)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }

            Divider().opacity(0.6)

            HStack {
                Text(OmniL10n.locf("⌘1~9 秒贴 · ↩ 粘贴 · ⇧↩ 纯文本 · ⌘P 置顶 · ⌥⌫ 删除 · ⇥ 切类 · 共 %@ 条", "\(filtered.count)"))
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Spacer()
                Button(OmniL10n.loc("完整历史")) {
                    onClose()
                    appState.openWorkspace(destination: .module(.clipboard))
                }
                .font(.system(size: 11, weight: .medium))
                .buttonStyle(.plain)
                .foregroundStyle(Color.accentColor)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
        }
        .frame(width: 600, height: 440)
        .background(VisualEffectView(material: .hudWindow, blendingMode: .behindWindow))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.14), lineWidth: 1)
        )
        .preferredColorScheme(appState.appearanceMode.colorScheme)
        .onAppear {
            searchFocused = true
        }
        .onChange(of: state.focusToken) { _, _ in
            searchFocused = true
        }
        .onChange(of: filtered.map(\.id)) { _, ids in
            if state.selectedIndex >= ids.count {
                state.selectedIndex = max(0, ids.count - 1)
            }
        }
        .task(id: state.selectedIndex < filtered.count ? filtered[state.selectedIndex].id : nil) {
            let current = state.selectedIndex < filtered.count ? filtered[state.selectedIndex] : nil
            loadedRichTextItemID = nil
            loadedRichText = nil
            guard let current, current.kind == .richText,
                  let rtfURL = appState.clipboardService.richTextURL(for: current) else { return }
            let rawData: Data? = await Task.detached(priority: .userInitiated) {
                try? Data(contentsOf: rtfURL)
            }.value
            guard !Task.isCancelled, let rawData else { return }
            if let nsAttr = try? NSAttributedString(
                data: rawData,
                options: [.documentType: NSAttributedString.DocumentType.rtf],
                documentAttributes: nil
            ) {
                loadedRichTextItemID = current.id
                loadedRichText = AttributedString(nsAttr)
            }
        }
    }

    @ViewBuilder
    private func previewPane(for item: ClipboardItem?) -> some View {
        if let item {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    OmniBadge(text: item.kind.title, color: .green)
                    if item.kind == .image, let ocr = item.ocrText, !ocr.isEmpty {
                        OmniBadge(text: "OCR", color: .indigo)
                    }
                    Spacer()
                    Button {
                        appState.clipboardService.togglePin(id: item.id)
                    } label: {
                        Image(systemName: item.isPinned ? "pin.fill" : "pin")
                            .foregroundStyle(item.isPinned ? .orange : .secondary)
                    }
                    .buttonStyle(.plain)
                    .help(OmniL10n.loc("置顶/取消置顶"))

                    if let txt = item.text, !txt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        Button {
                            let title = String(txt.prefix(20)).replacingOccurrences(of: "\n", with: " ")
                            appState.addSnippet(
                                title: title,
                                keyword: "clip-\(Int(Date().timeIntervalSince1970) % 10000)",
                                category: OmniL10n.loc("剪贴板"),
                                content: txt
                            )
                            ToastHUDController.shared.show(message: OmniL10n.loc("已保存为代码片段"), symbol: "text.badge.plus", accent: .yellow)
                        } label: {
                            Image(systemName: "text.badge.plus")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .help(OmniL10n.loc("存为常用片段"))
                    }

                    Button {
                        appState.clipboardService.delete(id: item.id)
                    } label: {
                        Image(systemName: "trash")
                            .foregroundStyle(.red.opacity(0.85))
                    }
                    .buttonStyle(.plain)
                    .help(OmniL10n.loc("删除 (⌥⌫)"))
                }

                if item.kind == .color, let hex = item.hexColor {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color(hex: hex))
                        .frame(height: 84)
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.12), lineWidth: 1)
                        )
                    Text(hex)
                        .font(.system(size: 15, weight: .semibold, design: .monospaced))
                    Spacer()
                } else if item.kind == .image, let url = appState.clipboardService.imageURL(for: item) {
                    VStack(alignment: .leading, spacing: 6) {
                        CachedClipboardImageView(cacheKey: "\(item.id.uuidString)_preview", url: url, contentMode: .fit)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                        if let ocr = item.ocrText, !ocr.isEmpty {
                            HStack(spacing: 6) {
                                Text(ocr.replacingOccurrences(of: "\n", with: " "))
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                                Spacer(minLength: 4)
                                OmniActionButton(title: OmniL10n.loc("复制图中文字"), role: .secondary, height: 22) {
                                    appState.clipboardService.copyPlainText(ocr)
                                }
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.05)))
                        }
                    }
                } else if item.kind == .file {
                    ClipboardFilePathsPreview(paths: item.filePaths, compact: true)
                } else if item.kind == .richText,
                          loadedRichTextItemID == item.id,
                          let attr = loadedRichText {
                    ScrollView {
                        Text(attr)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                } else {
                    ScrollView {
                        Text(item.text ?? "")
                            .font(.system(size: 12, design: .monospaced))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                }

                HStack(spacing: 8) {
                    if let app = item.sourceApp {
                        Text(app)
                            .font(.system(size: 10.5))
                            .foregroundStyle(.tertiary)
                    }
                    Spacer()
                    if appState.isAIReady {
                        if item.kind == .image, let url = appState.clipboardService.imageURL(for: item) {
                            OmniActionButton(title: OmniL10n.loc("AI 识图"), systemImage: "sparkles", role: .secondary, height: 26) {
                                sendImageToAI(url: url)
                            }
                            .keyboardShortcut("i", modifiers: .command)
                        } else if let txt = item.text, !txt.isEmpty {
                            let isTrace = ClipboardIntentDetector.looksLikeErrorOrStackTrace(txt)
                            OmniActionButton(
                                title: isTrace ? OmniL10n.loc("AI 排错") : OmniL10n.loc("交给 AI"),
                                systemImage: "sparkles",
                                role: .secondary,
                                height: 26
                            ) {
                                onClose()
                                appState.openAIAssistant(action: isTrace ? .explainError : .ask, initialInput: txt, autoRun: isTrace)
                            }
                            .keyboardShortcut("i", modifiers: .command)
                        }
                    }
                    if item.text != nil || item.hexColor != nil {
                        OmniActionButton(title: OmniL10n.loc("纯文本"), role: .secondary, height: 26) {
                            onPastePlain(item)
                        }
                    }
                    OmniActionButton(title: OmniL10n.loc("粘贴"), systemImage: "doc.on.clipboard", role: .primary, height: 26) {
                        onPaste(item)
                    }
                }
            }
            .padding(12)
        } else {
            Spacer()
        }
    }

    private func sendImageToAI(url: URL) {
        onClose()
        Task.detached(priority: .userInitiated) {
            guard let data = try? Data(contentsOf: url) else { return }
            await MainActor.run {
                guard let nsImg = NSImage(data: data),
                      let cg = nsImg.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return }
                appState.aiService.cancelCurrentRun()
                appState.aiService.archiveCurrentConversationIfNeeded()
                appState.openAIAssistant(action: .ask, initialInput: "", autoRun: false)
                appState.aiService.attachImage(cgImage: cg)
            }
        }
    }
}

private struct ClipboardPickerRow: View {
    let appState: AppState
    let item: ClipboardItem
    let index: Int
    let isSelected: Bool
    let onQuickPaste: () -> Void
    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 8) {
            if item.kind == .color, let hex = item.hexColor {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(Color(hex: hex))
                    .frame(width: 18, height: 18)
                    .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.primary.opacity(0.2), lineWidth: 0.5))
            } else if item.kind == .image,
                      let url = appState.clipboardService.imageURL(for: item) {
                CachedClipboardImageView(cacheKey: "\(item.id.uuidString)_thumb", url: url, contentMode: .fill)
                    .frame(width: 24, height: 24)
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
            } else {
                Image(systemName: item.kind.sfSymbol)
                    .font(.system(size: 12))
                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                    .frame(width: 18)
            }

            Text(item.previewTitle)
                .font(.system(size: 12.5))
                .lineLimit(1)
                .foregroundStyle(.primary)

            Spacer()

            if isHovered {
                OmniActionButton(title: OmniL10n.loc("粘贴"), role: .secondary, height: 22, action: onQuickPaste)
            } else if item.isPinned {
                Image(systemName: "pin.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(.orange)
            } else if index < 9 {
                Text("⌘\(index + 1)")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5.5)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(isSelected ? Color.accentColor.opacity(0.18) : (isHovered ? Color.primary.opacity(0.05) : Color.clear))
        )
        .onHover { isHovered = $0 }
    }
}

private enum ClipboardPreviewCache {
    static let shared: NSCache<NSString, NSImage> = {
        let cache = NSCache<NSString, NSImage>()
        cache.countLimit = 80
        return cache
    }()
}

private struct CachedClipboardImageView: View {
    let cacheKey: String
    let url: URL
    let contentMode: ContentMode

    @State private var loadedImage: NSImage?

    var body: some View {
        Group {
            if let img = loadedImage ?? ClipboardPreviewCache.shared.object(forKey: cacheKey as NSString) {
                Image(nsImage: img)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
            } else {
                ProgressView()
                    .controlSize(.small)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task(id: cacheKey) {
            if let cached = ClipboardPreviewCache.shared.object(forKey: cacheKey as NSString) {
                loadedImage = cached
                return
            }
            let targetURL = url
            let key = cacheKey
            let data: Data? = await Task.detached(priority: .userInitiated) { () -> Data? in
                try? Data(contentsOf: targetURL)
            }.value
            if let data, let img = NSImage(data: data) {
                ClipboardPreviewCache.shared.setObject(img, forKey: key as NSString)
                loadedImage = img
            }
        }
    }
}

enum ClipboardRichTextHelper {
    static func attributedString(from url: URL) -> AttributedString? {
        guard let data = try? Data(contentsOf: url),
              let nsAttr = try? NSAttributedString(
                data: data,
                options: [.documentType: NSAttributedString.DocumentType.rtf],
                documentAttributes: nil
              ) else {
            return nil
        }
        return try? AttributedString(nsAttr, including: \.appKit)
    }
}

struct ClipboardFilePathsPreview: View {
    let paths: [String]
    let compact: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: compact ? 6 : 8) {
                ForEach(paths, id: \.self) { path in
                    ClipboardFileRowItem(path: path, compact: compact)
                }
            }
        }
    }
}

private struct ClipboardFileRowItem: View {
    let path: String
    let compact: Bool

    var body: some View {
        let exists = FileManager.default.fileExists(atPath: path)
        let url = URL(fileURLWithPath: path)
        let attrs = (!compact && exists) ? (try? FileManager.default.attributesOfItem(atPath: path)) : nil
        let size = (attrs?[.size] as? NSNumber)?.uint64Value ?? 0

        HStack(spacing: compact ? 8 : 10) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: path))
                .resizable()
                .frame(width: compact ? 22 : 28, height: compact ? 22 : 28)
            VStack(alignment: .leading, spacing: compact ? 1 : 2) {
                Text(url.lastPathComponent)
                    .font(.system(size: compact ? 12 : 13, weight: compact ? .medium : .semibold))
                    .lineLimit(1)
                Text(exists ? (compact ? path : "\(path) · \(SystemMetricsFormatter.formatBytes(size))") : OmniL10n.loc("文件已移动或删除"))
                    .font(.system(size: compact ? 10.5 : 11))
                    .foregroundStyle(exists ? Color.secondary : Color.orange)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
            if exists {
                if compact {
                    Button {
                        NSWorkspace.shared.activateFileViewerSelecting([url])
                    } label: {
                        Image(systemName: "folder")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help(OmniL10n.loc("在访达中显示"))
                } else {
                    OmniActionButton(title: OmniL10n.loc("访达定位"), systemImage: "folder", role: .secondary, height: 24) {
                        NSWorkspace.shared.activateFileViewerSelecting([url])
                    }
                }
            }
        }
        .padding(compact ? 6 : 8)
        .background(RoundedRectangle(cornerRadius: compact ? 6 : 8).fill(Color.primary.opacity(0.05)))
    }
}
