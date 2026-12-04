import AppKit
import OmniKitCore
import SwiftUI
import UniformTypeIdentifiers

struct PDFToolsView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.omniOpenTool) private var omniOpenTool
    let appState: AppState

    @State private var mode = 0 // 0: 合并 PDF, 1: 拆分提取, 2: 图片 ↔ PDF
    @State private var mergeList: [PDFDocumentInfo] = []
    @State private var splitDoc: PDFDocumentInfo?
    @State private var pageRangeText = "1-3"
    @State private var imageURLs: [URL] = []
    @State private var exportScale: CGFloat = 2.0
    @State private var statusMessage: String?
    @State private var lastOutputURL: URL?
    @State private var isProcessing = false
    @State private var isExtractingAI = false
    @State private var isDropTargeted = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                OmniSegmentedControl(
                    options: [
                        (0, appState.t("合并多个 PDF", "Merge PDFs")),
                        (1, appState.t("拆分 / 提取页码", "Split / Extract")),
                        (2, appState.t("图片 → PDF", "Images → PDF"))
                    ],
                    selection: $mode
                )
                if isProcessing || isExtractingAI {
                    ProgressView().controlSize(.small)
                }
                Spacer()
                if let lastOutputURL {
                    OmniActionButton(title: appState.t("中转站", "Drop Shelf"), systemImage: "tray.and.arrow.down", role: .secondary, height: 28) {
                        appState.addDropShelfURLs([lastOutputURL])
                        ToastHUDController.shared.show(message: OmniL10n.loc("已加入文件中转站"), symbol: "tray.and.arrow.down.fill", accent: .cyan)
                    }
                    OmniActionButton(title: appState.t("局域网快传", "LAN Share"), systemImage: "wifi.router", role: .secondary, height: 28) {
                        appState.lanShareService.addSharedFiles([lastOutputURL])
                        appState.openStandaloneTool(.lanShare)
                    }
                    OmniActionButton(title: appState.t("在访达中显示结果", "Reveal Result"), systemImage: "folder", role: .secondary, height: 28) {
                        NSWorkspace.shared.activateFileViewerSelecting([lastOutputURL])
                    }
                }
            }
            .padding(14)
            .background(OmniPalette.subtleSurface(colorScheme))

            Divider().opacity(0.5)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let statusMessage {
                        OmniBadge(text: statusMessage, color: .green, showDot: true)
                    }

                    switch mode {
                    case 0: mergePane
                    case 1: splitPane
                    default: imagesToPDFPane
                    }
                }
                .padding(16)
            }
        }
        .onAppear {
            consumePendingURLs()
        }
        .onChange(of: appState.pendingPDFToolURLs.count) { _, _ in
            consumePendingURLs()
        }
    }

    // MARK: - 1. Merge PDFs

    private var mergePane: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                OmniActionButton(title: OmniL10n.loc("添加 PDF 文件…"), systemImage: "plus", role: .secondary) {
                    pickPDFs(allowsMultiple: true) { urls in
                        for u in urls {
                            if !mergeList.contains(where: { $0.url == u }), let info = PDFToolsEngine.inspectPDF(url: u) {
                                mergeList.append(info)
                            }
                        }
                    }
                }
                if !mergeList.isEmpty {
                    OmniActionButton(title: OmniL10n.loc("清空列表"), role: .destructive) {
                        mergeList.removeAll()
                    }
                }
                Spacer()
                let totalPages = mergeList.reduce(0) { $0 + $1.pageCount }
                OmniBadge(text: OmniL10n.locf("%@ 个文件 · 共 %@ 页", "\(mergeList.count)", "\(totalPages)"), color: .cyan)
                OmniActionButton(title: OmniL10n.loc("合并并导出 PDF"), systemImage: "doc.on.doc", role: .primary) {
                    runMerge()
                }
                .disabled(mergeList.count < 2)
            }

            if mergeList.isEmpty {
                dropHintCard(title: OmniL10n.loc("拖入或添加多个 PDF 文件"), subtitle: OmniL10n.loc("支持调整上下顺序，一键合并为单个高质量 PDF"))
            } else {
                VStack(spacing: 8) {
                    ForEach(Array(mergeList.enumerated()), id: \.element.id) { idx, item in
                        OmniCard(padding: 10) {
                            HStack(spacing: 10) {
                                OmniBadge(text: "#\(idx + 1)", color: .accentColor)
                                Image(systemName: "doc.richtext.fill")
                                    .foregroundStyle(.red)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.fileName)
                                        .font(.system(size: 13, weight: .semibold))
                                    Text(OmniL10n.locf("%@ 页 · %@", "\(item.pageCount)", "\(SystemMetricsFormatter.formatBytes(UInt64(item.fileSizeBytes)))"))
                                        .font(OmniFont.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button {
                                    if idx > 0 { mergeList.swapAt(idx, idx - 1) }
                                } label: { Image(systemName: "arrow.up") }
                                .buttonStyle(.plain)
                                .disabled(idx == 0)

                                Button {
                                    if idx + 1 < mergeList.count { mergeList.swapAt(idx, idx + 1) }
                                } label: { Image(systemName: "arrow.down") }
                                .buttonStyle(.plain)
                                .disabled(idx + 1 >= mergeList.count)

                                Button {
                                    mergeList.remove(at: idx)
                                } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            handleFileDrop(providers) { url in
                guard url.pathExtension.lowercased() == "pdf" else {
                    ToastHUDController.shared.show(message: OmniL10n.locf("请拖入 PDF 文件：%@", url.lastPathComponent), symbol: "exclamationmark.triangle", accent: .orange)
                    return
                }
                if !mergeList.contains(where: { $0.url == url }) {
                    if let info = PDFToolsEngine.inspectPDF(url: url) {
                        mergeList.append(info)
                    } else {
                        ToastHUDController.shared.show(message: OmniL10n.locf("无法读取 PDF（可能已加密或损坏）：%@", url.lastPathComponent), symbol: "exclamationmark.triangle", accent: .red)
                    }
                }
            }
            return true
        }
    }

    // MARK: - 2. Split / Extract / Export PNG

    private var splitPane: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                OmniActionButton(title: splitDoc == nil ? OmniL10n.loc("选择源 PDF 文件…") : OmniL10n.loc("更换 PDF…"), systemImage: "doc.badge.plus", role: .secondary) {
                    pickPDFs(allowsMultiple: false) { urls in
                        if let first = urls.first {
                            loadSplitDoc(url: first)
                        }
                    }
                }
                if let doc = splitDoc {
                    OmniBadge(text: OmniL10n.locf("%@ · %@ 页", "\(doc.fileName)", "\(doc.pageCount)"), color: .blue, showDot: true)
                }
                Spacer()
            }

            if let doc = splitDoc {
                OmniCard(padding: 14) {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(OmniL10n.locf("页码范围（支持 1-3, 5, 8-10；留空表示全部 %@ 页）", "\(doc.pageCount)"))
                            .font(.system(size: 12.5, weight: .semibold))
                        OmniTextField(placeholder: OmniL10n.loc("例如: 1-3, 5"), text: $pageRangeText)

                        HStack(spacing: 10) {
                            OmniActionButton(title: OmniL10n.loc("提取生成新 PDF"), systemImage: "scissors", role: .primary) {
                                runExtractPDF(doc: doc)
                            }
                            .disabled(isProcessing)

                            Picker(OmniL10n.loc("PNG 分辨率"), selection: $exportScale) {
                                Text(OmniL10n.loc("1x 标准")).tag(CGFloat(1.0))
                                Text(OmniL10n.loc("2x 高清")).tag(CGFloat(2.0))
                                Text(OmniL10n.loc("3x 超清")).tag(CGFloat(3.0))
                            }
                            .frame(width: 150)

                            OmniActionButton(title: OmniL10n.loc("逐页导出为 PNG 图片"), systemImage: "photo.on.rectangle", role: .secondary) {
                                runExportPNG(doc: doc)
                            }
                            .disabled(isProcessing)

                            OmniActionButton(title: OmniL10n.loc("提取纯文本"), systemImage: "doc.plaintext", role: .secondary) {
                                runExtractText(doc: doc)
                            }
                            .disabled(isProcessing)

                            if appState.isAIReady {
                                OmniActionButton(title: OmniL10n.loc("AI 总结页码内容"), systemImage: "sparkles", role: .secondary) {
                                    runAISummary(doc: doc)
                                }
                                .disabled(isExtractingAI || isProcessing)
                            }
                        }
                    }
                }
            } else {
                dropHintCard(title: OmniL10n.loc("拖入或选择一个 PDF 文件"), subtitle: OmniL10n.loc("按页码范围拆分成新 PDF、提取纯文本，或渲染导出为高清 PNG 图片"))
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            handleFileDrop(providers) { url in
                guard url.pathExtension.lowercased() == "pdf" else {
                    ToastHUDController.shared.show(message: OmniL10n.locf("请拖入 PDF 文件：%@", url.lastPathComponent), symbol: "exclamationmark.triangle", accent: .orange)
                    return
                }
                loadSplitDoc(url: url)
            }
            return true
        }
    }

    // MARK: - 3. Images -> PDF

    private var imagesToPDFPane: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                OmniActionButton(title: OmniL10n.loc("选择图片 (PNG / JPG / HEIC)…"), systemImage: "photo.badge.plus", role: .secondary) {
                    let panel = NSOpenPanel()
                    panel.canChooseFiles = true
                    panel.canChooseDirectories = false
                    panel.allowsMultipleSelection = true
                    panel.allowedContentTypes = [.image]
                    if panel.runModal() == .OK {
                        for u in panel.urls where !imageURLs.contains(u) {
                            imageURLs.append(u)
                        }
                    }
                }
                if !imageURLs.isEmpty {
                    OmniActionButton(title: OmniL10n.loc("清空"), role: .destructive) { imageURLs.removeAll() }
                }
                Spacer()
                OmniBadge(text: OmniL10n.locf("已选 %@ 张图片", "\(imageURLs.count)"), color: .cyan)
                OmniActionButton(title: OmniL10n.loc("合成 PDF 文档"), systemImage: "doc.fill.badge.plus", role: .primary) {
                    runImagesToPDF()
                }
                .disabled(imageURLs.isEmpty || isProcessing)
            }

            if imageURLs.isEmpty {
                dropHintCard(title: OmniL10n.loc("拖入多张图片合成 PDF"), subtitle: OmniL10n.loc("每张图片自动作为一页，支持调整顺序，适合报销单据/扫描件/设计稿合集打包"))
            } else {
                LazyVStack(spacing: 6) {
                    ForEach(Array(imageURLs.enumerated()), id: \.element) { idx, url in
                        OmniCard(padding: 9) {
                            HStack(spacing: 10) {
                                OmniBadge(text: "#\(idx + 1)", color: .accentColor)
                                if let thumb = NSImage(contentsOf: url) {
                                    Image(nsImage: thumb)
                                        .resizable()
                                        .aspectRatio(contentMode: .fill)
                                        .frame(width: 28, height: 28)
                                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                                } else {
                                    Image(systemName: "photo")
                                        .foregroundStyle(.cyan)
                                        .frame(width: 28, height: 28)
                                }
                                Text(url.lastPathComponent)
                                    .font(.system(size: 12.5))
                                    .lineLimit(1)
                                Spacer()
                                Button {
                                    if idx > 0 { imageURLs.swapAt(idx, idx - 1) }
                                } label: { Image(systemName: "arrow.up") }
                                .buttonStyle(.plain)
                                .disabled(idx == 0)

                                Button {
                                    if idx + 1 < imageURLs.count { imageURLs.swapAt(idx, idx + 1) }
                                } label: { Image(systemName: "arrow.down") }
                                .buttonStyle(.plain)
                                .disabled(idx + 1 >= imageURLs.count)

                                Button {
                                    imageURLs.removeAll { $0 == url }
                                } label: {
                                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            let imageExts: Set<String> = ["png", "jpg", "jpeg", "heic", "tiff", "bmp", "webp"]
            handleFileDrop(providers) { url in
                guard imageExts.contains(url.pathExtension.lowercased()) else {
                    ToastHUDController.shared.show(message: OmniL10n.locf("不支持的图片格式：%@", url.lastPathComponent), symbol: "exclamationmark.triangle", accent: .orange)
                    return
                }
                if !imageURLs.contains(url) {
                    imageURLs.append(url)
                }
            }
            return true
        }
    }

    // MARK: - Actions & Helpers

    private func consumePendingURLs() {
        guard !appState.pendingPDFToolURLs.isEmpty else { return }
        let urls = appState.pendingPDFToolURLs
        appState.pendingPDFToolURLs.removeAll()
        let imageExts: Set<String> = ["png", "jpg", "jpeg", "heic", "tiff", "bmp", "webp"]
        var pdfAdded = false
        var imgAdded = false
        for url in urls {
            let ext = url.pathExtension.lowercased()
            if ext == "pdf", let info = PDFToolsEngine.inspectPDF(url: url) {
                if !mergeList.contains(where: { $0.url == url }) {
                    mergeList.append(info)
                }
                if splitDoc == nil {
                    splitDoc = info
                    pageRangeText = info.pageCount > 1 ? "1-\(min(3, info.pageCount))" : "1"
                }
                pdfAdded = true
            } else if imageExts.contains(ext), !imageURLs.contains(url) {
                imageURLs.append(url)
                imgAdded = true
            }
        }
        if imgAdded && !pdfAdded {
            mode = 2
        } else if mergeList.count == 1 && splitDoc != nil && mode == 0 {
            mode = 1
        }
    }

    private func loadSplitDoc(url: URL) {
        if let info = PDFToolsEngine.inspectPDF(url: url) {
            splitDoc = info
            pageRangeText = info.pageCount > 1 ? "1-\(min(3, info.pageCount))" : "1"
        } else {
            ToastHUDController.shared.show(message: OmniL10n.locf("无法读取 PDF（可能已加密或损坏）：%@", url.lastPathComponent), symbol: "exclamationmark.triangle", accent: .red)
        }
    }

    private func runMerge() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = "Merged_OmniKit.pdf"
        guard panel.runModal() == .OK, let outURL = panel.url else { return }
        let urls = mergeList.map(\.url)
        let fileCount = mergeList.count
        isProcessing = true
        Task.detached(priority: .userInitiated) {
            do {
                let pages = try PDFToolsEngine.mergePDFs(urls: urls, outputURL: outURL)
                await MainActor.run {
                    self.isProcessing = false
                    self.lastOutputURL = outURL
                    self.statusMessage = OmniL10n.locf("已成功合并 %@ 个文件（共 %@ 页）→ %@", "\(fileCount)", "\(pages)", "\(outURL.lastPathComponent)")
                }
            } catch {
                await MainActor.run {
                    self.isProcessing = false
                    ToastHUDController.shared.show(message: error.localizedDescription, symbol: "exclamationmark.triangle", accent: .red)
                }
            }
        }
    }

    private func runExtractPDF(doc: PDFDocumentInfo) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = "\(doc.url.deletingPathExtension().lastPathComponent)_extracted.pdf"
        guard panel.runModal() == .OK, let outURL = panel.url else { return }
        let spec = pageRangeText
        isProcessing = true
        Task.detached(priority: .userInitiated) {
            do {
                let count = try PDFToolsEngine.extractPages(from: doc.url, pageRange: spec, outputURL: outURL)
                await MainActor.run {
                    self.isProcessing = false
                    self.lastOutputURL = outURL
                    self.statusMessage = OmniL10n.locf("已成功提取 %@ 页 → %@", "\(count)", "\(outURL.lastPathComponent)")
                }
            } catch {
                await MainActor.run {
                    self.isProcessing = false
                    ToastHUDController.shared.show(message: error.localizedDescription, symbol: "exclamationmark.triangle", accent: .red)
                }
            }
        }
    }

    private func runExportPNG(doc: PDFDocumentInfo) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = OmniL10n.loc("选择 PNG 导出目录")
        guard panel.runModal() == .OK, let dirURL = panel.url else { return }
        let spec = pageRangeText
        let scale = exportScale
        isProcessing = true
        Task.detached(priority: .userInitiated) {
            do {
                let files = try PDFToolsEngine.exportPagesAsPNG(
                    from: doc.url,
                    pageRange: spec,
                    outputDirectory: dirURL,
                    scale: scale
                )
                await MainActor.run {
                    self.isProcessing = false
                    self.lastOutputURL = files.first ?? dirURL
                    self.statusMessage = OmniL10n.locf("已导出 %@ 张高清 PNG 图片到 %@", "\(files.count)", "\(dirURL.lastPathComponent)")
                }
            } catch {
                await MainActor.run {
                    self.isProcessing = false
                    ToastHUDController.shared.show(message: error.localizedDescription, symbol: "exclamationmark.triangle", accent: .red)
                }
            }
        }
    }

    private func runImagesToPDF() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = "Images_OmniKit.pdf"
        guard panel.runModal() == .OK, let outURL = panel.url else { return }
        let urls = imageURLs
        isProcessing = true
        Task.detached(priority: .userInitiated) {
            do {
                let pages = try PDFToolsEngine.imagesToPDF(imageURLs: urls, outputURL: outURL)
                await MainActor.run {
                    self.isProcessing = false
                    self.lastOutputURL = outURL
                    self.statusMessage = OmniL10n.locf("已将 %@ 张图片合成为 %@", "\(pages)", "\(outURL.lastPathComponent)")
                }
            } catch {
                await MainActor.run {
                    self.isProcessing = false
                    ToastHUDController.shared.show(message: error.localizedDescription, symbol: "exclamationmark.triangle", accent: .red)
                }
            }
        }
    }

    private func runExtractText(doc: PDFDocumentInfo) {
        let spec = pageRangeText
        isProcessing = true
        Task.detached(priority: .userInitiated) {
            do {
                let extracted = try PDFToolsEngine.extractText(from: doc.url, pageRangeSpec: spec, maxCharacters: 40_000)
                await MainActor.run {
                    self.isProcessing = false
                    appState.clipboardService.copyPlainText(extracted, toastMessage: OmniL10n.locf("已提取并复制 %@ 字文本", "\(extracted.count)"))
                    omniOpenTool?(.scratchpad, "# \(doc.fileName)\n\n\(extracted)")
                }
            } catch {
                await MainActor.run {
                    self.isProcessing = false
                    ToastHUDController.shared.show(message: error.localizedDescription, symbol: "exclamationmark.triangle", accent: .red)
                }
            }
        }
    }

    private func runAISummary(doc: PDFDocumentInfo) {
        guard appState.isAIReady, !isExtractingAI else { return }
        let spec = pageRangeText
        isExtractingAI = true
        Task.detached(priority: .userInitiated) {
            do {
                let text = try PDFToolsEngine.extractText(from: doc.url, pageRangeSpec: spec, maxCharacters: 12_000)
                await MainActor.run {
                    self.isExtractingAI = false
                    appState.openAIAssistant(
                        action: .summarize,
                        initialInput: "PDF: \(doc.fileName)\n\n\(text)",
                        autoRun: true
                    )
                }
            } catch {
                await MainActor.run {
                    self.isExtractingAI = false
                    ToastHUDController.shared.show(message: error.localizedDescription, symbol: "exclamationmark.triangle", accent: .red)
                }
            }
        }
    }

    private func pickPDFs(allowsMultiple: Bool, completion: ([URL]) -> Void) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = allowsMultiple
        panel.allowedContentTypes = [.pdf]
        if panel.runModal() == .OK {
            completion(panel.urls)
        }
    }

    private func handleFileDrop(_ providers: [NSItemProvider], onURL: @escaping @MainActor (URL) -> Void) {
        for provider in providers {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url else { return }
                Task { @MainActor in
                    onURL(url)
                }
            }
        }
    }

    private func dropHintCard(title: String, subtitle: String) -> some View {
        OmniCard(padding: 36) {
            VStack(spacing: 10) {
                Image(systemName: "doc.richtext")
                    .font(.system(size: 32))
                    .foregroundStyle(isDropTargeted ? Color.accentColor : Color.secondary)
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, minHeight: 180)
        }
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(
                    isDropTargeted ? Color.accentColor : Color.clear,
                    style: StrokeStyle(lineWidth: 2, dash: [6, 4])
                )
        )
    }
}
