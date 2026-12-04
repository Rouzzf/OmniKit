import AppKit
import OmniKitCore
import SwiftUI
import UniformTypeIdentifiers

struct PDFToolsView: View {
    @Environment(\.colorScheme) private var colorScheme
    let appState: AppState

    @State private var mode = 0 // 0: 合并 PDF, 1: 拆分提取, 2: 图片 ↔ PDF
    @State private var mergeList: [PDFDocumentInfo] = []
    @State private var splitDoc: PDFDocumentInfo?
    @State private var pageRangeText = "1-3"
    @State private var imageURLs: [URL] = []
    @State private var exportScale: CGFloat = 2.0
    @State private var statusMessage: String?
    @State private var lastOutputURL: URL?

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
                Spacer()
                if let lastOutputURL {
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
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
            handleFileDrop(providers) { url in
                if url.pathExtension.lowercased() == "pdf",
                   !mergeList.contains(where: { $0.url == url }),
                   let info = PDFToolsEngine.inspectPDF(url: url) {
                    mergeList.append(info)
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
                            splitDoc = PDFToolsEngine.inspectPDF(url: first)
                            if let info = splitDoc {
                                pageRangeText = info.pageCount > 1 ? "1-\(min(3, info.pageCount))" : "1"
                            }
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

                            Picker(OmniL10n.loc("PNG 分辨率"), selection: $exportScale) {
                                Text(OmniL10n.loc("1x 标准")).tag(CGFloat(1.0))
                                Text(OmniL10n.loc("2x 高清")).tag(CGFloat(2.0))
                                Text(OmniL10n.loc("3x 超清")).tag(CGFloat(3.0))
                            }
                            .frame(width: 150)

                            OmniActionButton(title: OmniL10n.loc("逐页导出为 PNG 图片"), systemImage: "photo.on.rectangle", role: .secondary) {
                                runExportPNG(doc: doc)
                            }
                        }
                    }
                }
            } else {
                dropHintCard(title: OmniL10n.loc("拖入或选择一个 PDF 文件"), subtitle: OmniL10n.loc("按页码范围拆分成新 PDF，或渲染导出为高清 PNG 图片"))
            }
        }
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
            handleFileDrop(providers) { url in
                if url.pathExtension.lowercased() == "pdf",
                   let info = PDFToolsEngine.inspectPDF(url: url) {
                    splitDoc = info
                    pageRangeText = info.pageCount > 1 ? "1-\(min(3, info.pageCount))" : "1"
                }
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
                .disabled(imageURLs.isEmpty)
            }

            if imageURLs.isEmpty {
                dropHintCard(title: OmniL10n.loc("拖入多张图片合成 PDF"), subtitle: OmniL10n.loc("每张图片自动作为一页，适合报销单据/扫描件/设计稿合集打包"))
            } else {
                VStack(spacing: 6) {
                    ForEach(Array(imageURLs.enumerated()), id: \.element.path) { idx, url in
                        OmniCard(padding: 9) {
                            HStack(spacing: 10) {
                                OmniBadge(text: "#\(idx + 1)", color: .accentColor)
                                Image(systemName: "photo")
                                    .foregroundStyle(.cyan)
                                Text(url.lastPathComponent)
                                    .font(.system(size: 12.5))
                                Spacer()
                                Button {
                                    imageURLs.remove(at: idx)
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
        .onDrop(of: [.fileURL], isTargeted: nil) { providers in
            let imageExts: Set<String> = ["png", "jpg", "jpeg", "heic", "tiff", "bmp", "webp"]
            handleFileDrop(providers) { url in
                if imageExts.contains(url.pathExtension.lowercased()), !imageURLs.contains(url) {
                    imageURLs.append(url)
                }
            }
            return true
        }
    }

    // MARK: - Actions & Helpers

    private func runMerge() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = "Merged_OmniKit.pdf"
        guard panel.runModal() == .OK, let outURL = panel.url else { return }
        do {
            let pages = try PDFToolsEngine.mergePDFs(urls: mergeList.map(\.url), outputURL: outURL)
            lastOutputURL = outURL
            statusMessage = OmniL10n.locf("已成功合并 %@ 个文件（共 %@ 页）→ %@", "\(mergeList.count)", "\(pages)", "\(outURL.lastPathComponent)")
        } catch {
            ToastHUDController.shared.show(message: error.localizedDescription, symbol: "exclamationmark.triangle", accent: .red)
        }
    }

    private func runExtractPDF(doc: PDFDocumentInfo) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = "\(doc.url.deletingPathExtension().lastPathComponent)_extracted.pdf"
        guard panel.runModal() == .OK, let outURL = panel.url else { return }
        do {
            let count = try PDFToolsEngine.extractPages(from: doc.url, pageRange: pageRangeText, outputURL: outURL)
            lastOutputURL = outURL
            statusMessage = OmniL10n.locf("已成功提取 %@ 页 → %@", "\(count)", "\(outURL.lastPathComponent)")
        } catch {
            ToastHUDController.shared.show(message: error.localizedDescription, symbol: "exclamationmark.triangle", accent: .red)
        }
    }

    private func runExportPNG(doc: PDFDocumentInfo) {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = OmniL10n.loc("选择 PNG 导出目录")
        guard panel.runModal() == .OK, let dirURL = panel.url else { return }
        do {
            let files = try PDFToolsEngine.exportPagesAsPNG(
                from: doc.url,
                pageRange: pageRangeText,
                outputDirectory: dirURL,
                scale: exportScale
            )
            lastOutputURL = files.first ?? dirURL
            statusMessage = OmniL10n.locf("已导出 %@ 张高清 PNG 图片到 %@", "\(files.count)", "\(dirURL.lastPathComponent)")
        } catch {
            ToastHUDController.shared.show(message: error.localizedDescription, symbol: "exclamationmark.triangle", accent: .red)
        }
    }

    private func runImagesToPDF() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        panel.nameFieldStringValue = "Images_OmniKit.pdf"
        guard panel.runModal() == .OK, let outURL = panel.url else { return }
        do {
            let pages = try PDFToolsEngine.imagesToPDF(imageURLs: imageURLs, outputURL: outURL)
            lastOutputURL = outURL
            statusMessage = OmniL10n.locf("已将 %@ 张图片合成为 %@", "\(pages)", "\(outURL.lastPathComponent)")
        } catch {
            ToastHUDController.shared.show(message: error.localizedDescription, symbol: "exclamationmark.triangle", accent: .red)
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
        OmniCard(padding: 28) {
            VStack(spacing: 8) {
                Image(systemName: "doc.richtext")
                    .font(.system(size: 30))
                    .foregroundStyle(.secondary)
                Text(title)
                    .font(.system(size: 14, weight: .semibold))
                Text(subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
        }
    }
}
