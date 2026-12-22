import AppKit
import OmniKitCore
import SwiftUI
import UniformTypeIdentifiers

struct DropShelfWorkspaceView: View {
    let appState: AppState
    @State private var activeTab = 0 // 0: Drop Shelf, 1: Archive Peek
    @State private var isDropTargeted = false

    init(appState: AppState, initialTab: Int = 0) {
        self.appState = appState
        self._activeTab = State(initialValue: initialTab)
    }

    // Archive Peek state
    @State private var archiveURL: URL? = nil
    @State private var archiveEntries: [ArchiveEntry] = []
    @State private var archiveError: String? = nil
    @State private var archiveQuery = ""
    @State private var isLoadingArchive = false
    @State private var selectedPreviewEntry: ArchiveEntry? = nil
    @State private var entryPreviewText = ""
    @State private var isLoadingEntryPreview = false
    @State private var isArchiveDropTargeted = false
    @State private var extractingEntryID: String? = nil
    @State private var archiveLoadGen = 0
    @State private var previewLoadGen = 0

    private var filteredArchiveEntries: [ArchiveEntry] {
        let q = archiveQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return archiveEntries }
        return archiveEntries.filter { $0.path.lowercased().contains(q) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack {
                    SectionTitleHeader(
                        title: activeTab == 0 ? appState.t("文件拖拽中转站", "Drop Shelf") : OmniL10n.loc("压缩包速览 (Archive Peek)"),
                        subtitle: activeTab == 0
                            ? (appState.hotkeyManager.activeDisplayLabel(for: .dropShelf).map {
                                OmniL10n.locf("随时按 %@ 呼出迷你悬浮窗，跨应用拖拽暂存与批量导出路径", "\($0)")
                            } ?? OmniL10n.loc("随时呼出迷你悬浮窗，跨应用拖拽暂存与批量导出路径"))
                            : OmniL10n.loc("不解压直接浏览 .zip / .tar.gz / .omnikitext 目录树，支持文本预览与单文件提取")
                    )
                    Spacer()
                    OmniSegmentedControl(
                        options: [
                            (0, OmniL10n.loc("文件中转站")),
                            (1, OmniL10n.loc("压缩包速览"))
                        ],
                        selection: $activeTab
                    )
                    if activeTab == 0 {
                        let shelfBtnTitle = appState.hotkeyManager.activeDisplayLabel(for: .dropShelf).map {
                            OmniL10n.locf("呼出悬浮中转窗 (%@)", "\($0)")
                        } ?? OmniL10n.loc("呼出悬浮中转窗")
                        OmniActionButton(title: shelfBtnTitle, systemImage: "tray.and.arrow.down.fill", role: .primary) {
                            appState.onToggleDropShelf?()
                        }
                    }
                }

                if activeTab == 0 {
                    OmniCard(highlightBorder: isDropTargeted ? Color.accentColor : nil) {
                        VStack(spacing: 12) {
                            Image(systemName: "tray.and.arrow.down.fill")
                                .font(.system(size: 32))
                                .foregroundStyle(.pink)
                            Text(OmniL10n.locf("当前暂存文件：%@ 个（支持直接拖入此处）", "\(appState.dropShelfURLs.count)"))
                                .font(.headline)

                            HStack(spacing: 10) {
                                OmniActionButton(title: appState.t("选择文件加入", "Add Files"), systemImage: "plus", role: .secondary) {
                                    pickFiles()
                                }

                                if !appState.dropShelfURLs.isEmpty {
                                    OmniActionButton(title: OmniL10n.loc("复制全部路径"), systemImage: "doc.on.doc", role: .secondary) {
                                        let paths = appState.dropShelfURLs.map(\.path).joined(separator: "\n")
                                        appState.clipboardService.copyPlainText(paths, toastMessage: OmniL10n.locf("已复制 %@ 个路径", "\(appState.dropShelfURLs.count)"))
                                    }
                                    OmniActionButton(title: appState.t("清空列表", "Clear All"), systemImage: "trash", role: .destructive) {
                                        appState.clearDropShelf()
                                    }
                                }
                            }

                            if !appState.dropShelfURLs.isEmpty {
                                Divider().opacity(0.5)
                                ForEach(appState.dropShelfURLs, id: \.self) { url in
                                    HStack {
                                        Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                                            .resizable()
                                            .frame(width: 20, height: 20)
                                        Text(url.lastPathComponent)
                                            .font(.system(size: 13))
                                        Spacer()
                                        CopyActionButton(title: OmniL10n.loc("复制路径"), valueToCopy: url.path)
                                        OmniActionButton(title: OmniL10n.loc("移除"), systemImage: "trash", role: .destructive, height: 26) {
                                            appState.removeDropShelfURL(url)
                                        }
                                    }
                                }
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                    }
                    .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
                        handleDroppedFileProviders(providers) { urls in
                            appState.addDropShelfURLs(urls)
                        }
                    }
                } else {
                    archivePeekBody
                }
            }
            .padding(16)
        }
        .onAppear {
            if let req = appState.requestedDropShelfTab {
                activeTab = req
                appState.requestedDropShelfTab = nil
            }
        }
        .onChange(of: appState.requestedDropShelfTab) { _, req in
            if let req {
                activeTab = req
                appState.requestedDropShelfTab = nil
            }
        }
    }

    private var archivePeekBody: some View {
        VStack(alignment: .leading, spacing: 14) {
            OmniCard(highlightBorder: isArchiveDropTargeted ? Color.indigo : nil) {
                HStack(spacing: 12) {
                    Image(systemName: "doc.zipper")
                        .font(.system(size: 28))
                        .foregroundStyle(.indigo)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(archiveURL?.lastPathComponent ?? OmniL10n.loc("拖入压缩包到此处，或点击选择 .zip / .tar.gz / .omnikitext"))
                            .font(.system(size: 13.5, weight: .semibold))
                        if let archiveURL {
                            Text(archiveURL.path)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }
                    Spacer()
                    OmniActionButton(title: OmniL10n.loc("选择压缩包…"), systemImage: "folder", role: .primary) {
                        pickArchiveFile()
                    }
                }
            }

            if isLoadingArchive {
                ProgressView(OmniL10n.loc("正在读取压缩包索引…"))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 32)
            } else if let archiveError {
                OmniEmptyState(
                    icon: "exclamationmark.triangle",
                    title: OmniL10n.loc("读取压缩包失败"),
                    subtitle: archiveError
                )
            } else if archiveURL == nil {
                OmniEmptyState(
                    icon: "doc.zipper",
                    title: OmniL10n.loc("拖入压缩包或点击右上角选择"),
                    subtitle: OmniL10n.loc("无需全量解压，即可快速检索文件内容与单独提取任意文件")
                )
            } else {
                HStack(spacing: 10) {
                    OmniSearchField(placeholder: OmniL10n.loc("筛选归档内文件路径…"), text: $archiveQuery)
                        .frame(maxWidth: 320)
                    Spacer()
                    OmniBadge(
                        text: archiveQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            ? OmniL10n.locf("共 %@ 项", "\(archiveEntries.count)")
                            : "\(filteredArchiveEntries.count) / \(archiveEntries.count)",
                        color: .indigo
                    )
                }

                if archiveEntries.isEmpty {
                    OmniEmptyState(
                        icon: "tray",
                        title: OmniL10n.loc("压缩包内暂无条目"),
                        subtitle: OmniL10n.loc("该归档文件为空")
                    )
                } else if filteredArchiveEntries.isEmpty {
                    OmniEmptyState(
                        icon: "magnifyingglass",
                        title: OmniL10n.loc("无匹配归档条目"),
                        subtitle: OmniL10n.loc("尝试调整筛选关键词或清空搜索栏")
                    )
                } else {
                    HStack(alignment: .top, spacing: 12) {
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 8) {
                                ForEach(filteredArchiveEntries) { entry in
                                    OmniCard(padding: 9, cornerRadius: 9, highlightBorder: selectedPreviewEntry?.id == entry.id ? Color.indigo : nil) {
                                        HStack(spacing: 10) {
                                            Image(systemName: entry.isDirectory ? "folder.fill" : (entry.isSymbolicLink ? "link" : "doc.text"))
                                                .foregroundStyle(entry.isDirectory ? .blue : (entry.isSymbolicLink ? .orange : .secondary))
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(entry.path)
                                                    .font(.system(size: 12, design: .monospaced))
                                                    .lineLimit(1)
                                                    .truncationMode(.middle)
                                                Text("\(SystemMetricsFormatter.formatBytes(entry.sizeBytes)) · \(entry.modifiedText)")
                                                    .font(.system(size: 10.5))
                                                    .foregroundStyle(.secondary)
                                            }
                                            Spacer()
                                            if entry.isSymbolicLink {
                                                OmniBadge(text: "Symlink", color: .orange)
                                            } else if !entry.isDirectory {
                                                OmniActionButton(title: OmniL10n.loc("预览"), systemImage: "eye", role: .secondary, height: 24) {
                                                    previewArchiveEntry(entry)
                                                }
                                                OmniActionButton(
                                                    title: extractingEntryID == entry.id ? OmniL10n.loc("提取中…") : OmniL10n.loc("提取…"),
                                                    systemImage: "square.and.arrow.down",
                                                    role: .primary,
                                                    height: 24
                                                ) {
                                                    extractArchiveEntry(entry)
                                                }
                                                .disabled(extractingEntryID == entry.id)
                                            }
                                        }
                                        .contentShape(Rectangle())
                                        .onTapGesture {
                                            if !entry.isDirectory && !entry.isSymbolicLink {
                                                previewArchiveEntry(entry)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                        .frame(minHeight: 340, maxHeight: 440)

                        if let selectedPreviewEntry {
                            OmniCard(padding: 12) {
                                VStack(alignment: .leading, spacing: 8) {
                                    HStack {
                                        Text(selectedPreviewEntry.path)
                                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                        Spacer()
                                        Button {
                                            previewLoadGen &+= 1
                                            self.selectedPreviewEntry = nil
                                            entryPreviewText = ""
                                            isLoadingEntryPreview = false
                                        } label: {
                                            Image(systemName: "xmark.circle.fill")
                                                .foregroundStyle(.secondary)
                                        }
                                        .buttonStyle(.plain)
                                    }
                                    if isLoadingEntryPreview {
                                        ProgressView()
                                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                                    } else {
                                        OmniCodeViewer(title: selectedPreviewEntry.fileName, text: entryPreviewText, language: .plain)
                                            .frame(minHeight: 290, maxHeight: 390)
                                    }
                                }
                            }
                            .frame(minWidth: 320, maxWidth: 420)
                        }
                    }
                }
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $isArchiveDropTargeted) { providers in
            handleDroppedFileProviders(providers) { urls in
                if let first = urls.first {
                    inspectArchive(at: first)
                }
            }
        }
    }

    private func handleDroppedFileProviders(_ providers: [NSItemProvider], onResolved: @escaping @MainActor ([URL]) -> Void) -> Bool {
        var accepted = false
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            accepted = true
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                var resolved: URL?
                if let data = item as? Data,
                   let str = String(data: data, encoding: .utf8),
                   let rawURL = URL(string: str) {
                    resolved = (rawURL as NSURL).filePathURL ?? rawURL
                } else if let url = item as? URL {
                    resolved = (url as NSURL).filePathURL ?? url
                } else if let str = item as? String,
                          let rawURL = URL(string: str) {
                    resolved = (rawURL as NSURL).filePathURL ?? rawURL
                }
                guard let finalURL = resolved else { return }
                Task { @MainActor in
                    onResolved([finalURL])
                }
            }
        }
        return accepted
    }

    private func inspectArchive(at url: URL) {
        archiveLoadGen &+= 1
        previewLoadGen &+= 1
        let gen = archiveLoadGen
        archiveURL = url
        archiveQuery = ""
        archiveError = nil
        selectedPreviewEntry = nil
        entryPreviewText = ""
        isLoadingEntryPreview = false
        isLoadingArchive = true
        DispatchQueue.global(qos: .userInitiated).async {
            let res = ArchivePeekEngine.listEntries(archiveURL: url)
            Task { @MainActor in
                guard self.archiveLoadGen == gen else { return }
                self.isLoadingArchive = false
                switch res {
                case .success(let items):
                    self.archiveEntries = items
                case .failure(let err):
                    self.archiveEntries = []
                    self.archiveError = err.localizedDescription
                }
            }
        }
    }

    private func previewArchiveEntry(_ entry: ArchiveEntry) {
        guard let archiveURL, !entry.isSymbolicLink else { return }
        previewLoadGen &+= 1
        let gen = previewLoadGen
        selectedPreviewEntry = entry
        isLoadingEntryPreview = true
        entryPreviewText = ""
        DispatchQueue.global(qos: .userInitiated).async {
            let res = ArchivePeekEngine.readEntryData(archiveURL: archiveURL, entryPath: entry.path, maxBytes: 1_048_576)
            Task { @MainActor in
                guard self.previewLoadGen == gen else { return }
                self.isLoadingEntryPreview = false
                switch res {
                case .success(let data):
                    if let str = String(data: data, encoding: .utf8) {
                        self.entryPreviewText = str
                    } else {
                        self.entryPreviewText = OmniL10n.locf("[二进制文件 · %@ · 仅支持提取导出]", SystemMetricsFormatter.formatBytes(UInt64(data.count)))
                    }
                case .failure(let err):
                    self.entryPreviewText = err.localizedDescription
                }
            }
        }
    }

    private func extractArchiveEntry(_ entry: ArchiveEntry) {
        guard let archiveURL else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = entry.fileName
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let destURL = panel.url else { return }
        extractingEntryID = entry.id
        DispatchQueue.global(qos: .userInitiated).async {
            let res = ArchivePeekEngine.extractSingleEntry(archiveURL: archiveURL, entryPath: entry.path, to: destURL)
            Task { @MainActor in
                if self.extractingEntryID == entry.id {
                    self.extractingEntryID = nil
                }
                switch res {
                case .success(let outURL):
                    ToastHUDController.shared.show(
                        message: OmniL10n.locf("已提取至 %@", outURL.lastPathComponent),
                        symbol: "checkmark.circle.fill",
                        accent: .green
                    )
                case .failure(let err):
                    ToastHUDController.shared.show(
                        message: err.localizedDescription,
                        symbol: "exclamationmark.triangle.fill",
                        accent: .red
                    )
                }
            }
        }
    }

    private func pickArchiveFile() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        var types: [UTType] = [.zip, .gzip, .bz2]
        for ext in ["omnikitext", "tar", "tgz", "xz"] {
            if let ut = UTType(filenameExtension: ext) {
                types.append(ut)
            }
        }
        panel.allowedContentTypes = types
        if panel.runModal() == .OK, let url = panel.url {
            inspectArchive(at: url)
        }
    }

    private func pickFiles() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        if panel.runModal() == .OK {
            appState.addDropShelfURLs(panel.urls)
        }
    }
}

struct ImageOptimizerView: View {
    @Bindable var appState: AppState
    @State private var inputURLs: [URL] = []
    @State private var format: ImageOutputFormat = .jpeg
    @State private var quality: Double = 0.82
    @State private var limitResolution = false
    @State private var maxDimension = 1920
    @State private var results: [ImageOptimizationResult] = []
    @State private var isDropTargeted = false
    @State private var isOptimizing = false

    private static let supportedImageExtensions: Set<String> = [
        "png", "jpg", "jpeg", "heic", "heif", "webp", "tiff", "tif", "bmp", "gif"
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                OmniCard {
                    VStack(spacing: 14) {
                        HStack(spacing: 12) {
                            OmniSegmentedControl(
                                options: ImageOutputFormat.allCases.map { ($0, $0.title) },
                                selection: $format
                            )

                            if format != .png {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(OmniL10n.locf("压缩质量：%@%%", "\(Int((quality * 100).rounded()))"))
                                        .font(OmniFont.secondary)
                                        .monospacedDigit()
                                    Slider(value: $quality, in: 0.2...1.0, step: 0.02)
                                }
                                .frame(width: 200)
                            } else {
                                OmniBadge(text: OmniL10n.loc("PNG 无损压缩"), color: .green)
                            }

                            OmniPillToggle(title: OmniL10n.loc("限制最大边长"), isOn: $limitResolution)
                            if limitResolution {
                                TextField("px", value: $maxDimension, format: .number)
                                    .textFieldStyle(.plain)
                                    .font(OmniFont.mono)
                                    .padding(.horizontal, 8)
                                    .frame(width: 72, height: 30)
                                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.06)))
                            }
                        }

                        Divider().opacity(0.5)

                        VStack(spacing: 10) {
                            Image(systemName: "photo.on.rectangle.angled")
                                .font(.system(size: 30))
                                .foregroundStyle(isDropTargeted ? .blue : .secondary)
                            Text(OmniL10n.loc("拖拽图片到此处，或点击选择图片文件"))
                                .font(.system(size: 13.5, weight: .medium))

                            HStack(spacing: 10) {
                                OmniActionButton(title: OmniL10n.loc("选择图片…"), systemImage: "photo", role: .secondary) { selectImages() }

                                OmniActionButton(
                                    title: isOptimizing ? OmniL10n.loc("处理中…") : OmniL10n.locf("开始批量优化 (%@)", "\(inputURLs.count)"),
                                    systemImage: "photo.stack.fill",
                                    role: .primary
                                ) { runOptimization() }
                                .disabled(inputURLs.isEmpty || isOptimizing)

                                if !inputURLs.isEmpty {
                                    OmniActionButton(title: OmniL10n.loc("清空队列"), role: .secondary) {
                                        inputURLs.removeAll()
                                        results.removeAll()
                                    }
                                    .disabled(isOptimizing)
                                }
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 20)
                        .background(
                            RoundedRectangle(cornerRadius: 11)
                                .strokeBorder(
                                    isDropTargeted ? Color.accentColor : Color.primary.opacity(0.16),
                                    style: StrokeStyle(lineWidth: 1.5, dash: [6, 4])
                                )
                        )
                        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
                            for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                                provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                                    let rawURL: URL?
                                    if let data = item as? Data {
                                        rawURL = URL(dataRepresentation: data, relativeTo: nil)
                                    } else if let direct = item as? URL {
                                        rawURL = direct
                                    } else {
                                        rawURL = nil
                                    }
                                    if let rawURL {
                                        let normalized = (rawURL as NSURL).filePathURL ?? rawURL.standardizedFileURL
                                        if Self.supportedImageExtensions.contains(normalized.pathExtension.lowercased()) {
                                            Task { @MainActor in
                                                if !inputURLs.contains(normalized) {
                                                    inputURLs.append(normalized)
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                            return true
                        }

                        if !inputURLs.isEmpty {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(OmniL10n.locf("待处理队列 (%@)", "\(inputURLs.count)"))
                                    .font(OmniFont.secondaryMedium)
                                    .foregroundStyle(.secondary)
                                ForEach(inputURLs, id: \.self) { url in
                                    HStack(spacing: 8) {
                                        Image(systemName: "photo")
                                            .font(.system(size: 11.5))
                                            .foregroundStyle(.secondary)
                                        Text(url.lastPathComponent)
                                            .font(.system(size: 12, weight: .medium))
                                            .lineLimit(1)
                                        Text(url.deletingLastPathComponent().path)
                                            .font(.system(size: 10.5, design: .monospaced))
                                            .foregroundStyle(.tertiary)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                        Spacer()
                                        Button {
                                            inputURLs.removeAll { $0 == url }
                                        } label: {
                                            Image(systemName: "xmark.circle.fill")
                                                .font(.system(size: 12))
                                                .foregroundStyle(.secondary)
                                        }
                                        .buttonStyle(.plain)
                                        .disabled(isOptimizing)
                                    }
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 5)
                                    .background(RoundedRectangle(cornerRadius: 7).fill(Color.primary.opacity(0.045)))
                                }
                            }
                        }
                    }
                }

                if !results.isEmpty {
                    OmniCard {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(OmniL10n.locf("处理完成 (%@ 张)", "\(results.count)"))
                                .font(.headline)
                            ForEach(results) { res in
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(res.outputURL.lastPathComponent)
                                            .font(.system(size: 13, weight: .semibold))
                                        Text("\(res.width)×\(res.height) · \(SystemMetricsFormatter.formatBytes(UInt64(max(0, res.originalSize)))) → \(SystemMetricsFormatter.formatBytes(UInt64(max(0, res.optimizedSize))))")
                                            .font(.system(size: 11.5))
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    OmniBadge(
                                        text: res.savedPercent >= 0
                                            ? String(format: OmniL10n.loc("节省 %.1f%%"), res.savedPercent)
                                            : String(format: OmniL10n.loc("增大 %.1f%%"), abs(res.savedPercent)),
                                        color: res.savedPercent > 0 ? .green : (res.savedPercent < 0 ? .orange : .secondary)
                                    )
                                    OmniActionButton(title: OmniL10n.loc("在访达显示"), systemImage: "folder", role: .secondary, height: 26) {
                                        NSWorkspace.shared.activateFileViewerSelecting([res.outputURL])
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
            consumePendingURLs()
        }
        .onChange(of: appState.pendingImageOptimizerURLs) { _, _ in
            consumePendingURLs()
        }
    }

    private func consumePendingURLs() {
        guard !appState.pendingImageOptimizerURLs.isEmpty else { return }
        for url in appState.pendingImageOptimizerURLs {
            let normalized = (url as NSURL).filePathURL ?? url.standardizedFileURL
            if Self.supportedImageExtensions.contains(normalized.pathExtension.lowercased()),
               !inputURLs.contains(normalized) {
                inputURLs.append(normalized)
            }
        }
        appState.pendingImageOptimizerURLs.removeAll()
    }

    private func selectImages() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [.image]
        if panel.runModal() == .OK {
            for url in panel.urls where !inputURLs.contains(url) {
                inputURLs.append(url)
            }
            results.removeAll()
        }
    }

    private func runOptimization() {
        guard !isOptimizing, !inputURLs.isEmpty else { return }
        let urls = inputURLs
        let targetFormat = format
        let targetQuality = quality
        let targetMaxDim: Int? = limitResolution ? max(16, maxDimension) : nil
        isOptimizing = true

        Task {
            let outcome = await Task.detached(priority: .userInitiated) { () -> (results: [ImageOptimizationResult], failed: Int) in
                var list: [ImageOptimizationResult] = []
                var failCount = 0
                for url in urls {
                    if let res = try? ImageOptimizerEngine.optimize(
                        inputURL: url,
                        format: targetFormat,
                        quality: targetQuality,
                        maxDimension: targetMaxDim
                    ) {
                        list.append(res)
                    } else {
                        failCount += 1
                    }
                }
                return (list, failCount)
            }.value

            isOptimizing = false
            results = outcome.results
            if outcome.failed == 0 {
                ToastHUDController.shared.show(message: OmniL10n.locf("已优化 %@ 张图片", "\(outcome.results.count)"), symbol: "photo.stack.fill", accent: .green)
            } else {
                ToastHUDController.shared.show(
                    message: OmniL10n.locf("成功 %@ 张，%@ 张处理失败", "\(outcome.results.count)", "\(outcome.failed)"),
                    symbol: "exclamationmark.triangle.fill",
                    accent: outcome.results.isEmpty ? .red : .orange
                )
            }
        }
    }
}

struct SnippetsView: View {
    @Environment(\.omniAskAI) private var omniAskAI
    let appState: AppState
    @State private var query = ""
    @State private var selectedCategory: String? = nil
    @State private var showAddSheet = false
    @State private var editingSnippet: SnippetItem? = nil
    @State private var newTitle = ""
    @State private var newKeyword = ""
    @State private var newCategory = "Shell"
    @State private var newContent = ""
    @State private var pendingDeleteSnippet: SnippetItem?
    @State private var previewClipboardSample = "clipboard"
    @State private var previewSampleUUID = UUID().uuidString.lowercased()

    private var availableCategories: [String] {
        Array(Set(appState.snippets.map(\.category))).sorted()
    }

    private var filtered: [SnippetItem] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return appState.snippets.filter { item in
            if let selectedCategory, item.category != selectedCategory {
                return false
            }
            guard !q.isEmpty else { return true }
            return item.title.localizedCaseInsensitiveContains(q)
                || item.keyword.localizedCaseInsensitiveContains(q)
                || item.category.localizedCaseInsensitiveContains(q)
                || item.content.localizedCaseInsensitiveContains(q)
        }
    }

    private var canSaveNewSnippet: Bool {
        !newTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !newContent.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    OmniSearchField(placeholder: OmniL10n.loc("搜索标题、关键词或命令内容…"), text: $query)
                    OmniBadge(text: OmniL10n.loc("命令面板输入关键词直接触达"), color: .secondary)
                    OmniBadge(text: OmniL10n.locf("%@ 条片段", "\(filtered.count)"), color: .yellow)
                    if appState.isAIReady {
                        OmniActionButton(title: OmniL10n.loc("AI 生成"), systemImage: "sparkles", role: .secondary) {
                            let hint = query.trimmingCharacters(in: .whitespacesAndNewlines)
                            omniAskAI?(
                                .generateCommand,
                                hint.isEmpty
                                    ? OmniL10n.loc("请帮我生成一条实用的 macOS / DevOps 命令行或脚本模板：")
                                    : OmniL10n.locf("请为我生成一个可直接复用的 CLI 命令/代码片段：%@", hint)
                            )
                        }
                    }
                    OmniActionButton(title: OmniL10n.loc("新建片段"), systemImage: "plus", role: .primary) {
                        editingSnippet = nil
                        newTitle = ""
                        newKeyword = ""
                        newCategory = selectedCategory ?? "Shell"
                        newContent = ""
                        showAddSheet = true
                    }
                }

                if availableCategories.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            Button {
                                selectedCategory = nil
                            } label: {
                                OmniBadge(text: OmniL10n.loc("全部"), color: selectedCategory == nil ? .accentColor : .secondary)
                            }
                            .buttonStyle(.plain)

                            ForEach(availableCategories, id: \.self) { cat in
                                Button {
                                    selectedCategory = cat
                                } label: {
                                    OmniBadge(text: cat, color: selectedCategory == cat ? .accentColor : .secondary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                // Global Text Expander Control Strip
                HStack(spacing: 10) {
                    Toggle(
                        OmniL10n.loc("全局文本片段自动展开"),
                        isOn: Bindable(appState.inputPeripheralsService).snippetExpansionEnabled
                    )
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .font(.system(size: 12, weight: .medium))

                    if appState.inputPeripheralsService.snippetExpansionEnabled {
                        if appState.permissionManager.hasAccessibility {
                            OmniBadge(text: OmniL10n.loc("已就绪"), color: .green, showDot: true)
                        } else {
                            Button {
                                appState.openSettings(tab: 5)
                            } label: {
                                OmniBadge(text: OmniL10n.loc("需辅助功能权限"), color: .orange, showDot: true)
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    Spacer()

                    Text(OmniL10n.loc("默认前缀"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    OmniSegmentedControl(
                        options: TextExpanderEngine.supportedPrefixes.map { ($0, $0) },
                        selection: Bindable(appState.inputPeripheralsService).snippetTriggerPrefix
                    )
                    .fixedSize()
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.04)))
            }
            .padding(16)

            Divider().opacity(0.5)

            if filtered.isEmpty {
                OmniEmptyState(
                    icon: "text.badge.star",
                    title: OmniL10n.loc("没有匹配的代码片段"),
                    subtitle: OmniL10n.loc("点击右上角「新建片段」添加常用的 CLI 命令或脚本模板")
                )
            } else {
                ScrollView {
                    LazyVStack(spacing: 10) {
                        ForEach(filtered) { item in
                            OmniCard(padding: 14) {
                                VStack(alignment: .leading, spacing: 8) {
                                    HStack {
                                        Text(item.title)
                                            .font(.system(size: 14, weight: .semibold))
                                        OmniBadge(text: item.category, color: .accentColor)
                                        if let trigger = TextExpanderEngine.effectiveTrigger(
                                            for: item.keyword,
                                            defaultPrefix: appState.inputPeripheralsService.snippetTriggerPrefix
                                        ) {
                                            ShortcutBadge(text: trigger)
                                        } else {
                                            ShortcutBadge(text: item.keyword)
                                        }
                                        Spacer()
                                        if appState.isAIReady {
                                            OmniActionButton(title: OmniL10n.loc("AI 解释"), systemImage: "sparkles", role: .secondary, height: 26) {
                                                omniAskAI?(.ask, OmniL10n.locf("请逐行解释以下命令行/脚本代码片段的作用、参数含义与潜在风险：\n%@", item.content))
                                            }
                                        }
                                        OmniActionButton(title: OmniL10n.loc("编辑"), systemImage: "pencil", role: .secondary, height: 26) {
                                            editingSnippet = item
                                            newTitle = item.title
                                            newKeyword = item.keyword
                                            newCategory = item.category
                                            newContent = item.content
                                            showAddSheet = true
                                        }
                                        CopyActionButton(title: OmniL10n.loc("复制"), valueToCopy: item.content)
                                        OmniActionButton(title: OmniL10n.loc("删除"), systemImage: "trash", role: .destructive, height: 26) {
                                            pendingDeleteSnippet = item
                                        }
                                    }

                                    Text(item.content)
                                        .font(.system(size: 12, design: .monospaced))
                                        .padding(10)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.045)))
                                        .textSelection(.enabled)
                                }
                            }
                        }
                    }
                    .padding(16)
                }
            }
        }
        .sheet(isPresented: $showAddSheet) {
            VStack(alignment: .leading, spacing: 12) {
                Text(editingSnippet == nil ? OmniL10n.loc("新建代码片段") : OmniL10n.loc("编辑代码片段"))
                    .font(.system(size: 15, weight: .semibold))
                OmniTextField(placeholder: OmniL10n.loc("标题（如：查看占用端口）"), text: $newTitle, monospaced: false)
                HStack(spacing: 8) {
                    OmniTextField(placeholder: OmniL10n.loc("快捷关键词（如：lsof-port）"), text: $newKeyword)
                    OmniTextField(placeholder: OmniL10n.loc("分类（如：Shell / Git）"), text: $newCategory, monospaced: false)
                }
                OmniCodeEditor(title: OmniL10n.loc("命令 / 代码内容"), text: $newContent, showPasteClear: true, showLineNumbers: false)
                    .frame(height: 150)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(TextExpanderEngine.supportedVariables, id: \.token) { variable in
                            Button {
                                newContent.append(variable.token)
                            } label: {
                                Text("\(variable.label) \(variable.token)")
                                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                    .padding(.horizontal, 7)
                                    .padding(.vertical, 3)
                                    .background(Capsule().fill(Color.accentColor.opacity(0.12)))
                                    .foregroundStyle(Color.accentColor)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if newContent.contains("{{") {
                    let preview = TextExpanderEngine.expandTemplate(
                        newContent,
                        clipboardText: previewClipboardSample,
                        uuidString: previewSampleUUID
                    )
                    let displayPreview: String = {
                        guard let offset = preview.cursorOffsetFromEnd,
                              offset <= preview.text.count else {
                            return preview.text
                        }
                        let idx = preview.text.index(preview.text.endIndex, offsetBy: -offset)
                        return String(preview.text[..<idx]) + "│" + String(preview.text[idx...])
                    }()
                    Text(OmniL10n.locf("展开预览：%@", displayPreview))
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .padding(7)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.04)))
                }

                HStack {
                    Spacer()
                    OmniActionButton(title: OmniL10n.loc("取消"), role: .secondary) { showAddSheet = false }
                    OmniActionButton(title: OmniL10n.loc("保存"), role: .primary) {
                        let trimmedTitle = newTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                        let trimmedContent = newContent.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !trimmedTitle.isEmpty, !trimmedContent.isEmpty else { return }
                        let trimmedKeyword = newKeyword.trimmingCharacters(in: .whitespacesAndNewlines)
                        let trimmedCat = newCategory.trimmingCharacters(in: .whitespacesAndNewlines)
                        if var existing = editingSnippet {
                            existing.title = trimmedTitle
                            existing.keyword = trimmedKeyword.isEmpty ? "snippet" : trimmedKeyword
                            existing.category = trimmedCat.isEmpty ? OmniL10n.loc("通用") : trimmedCat
                            existing.content = trimmedContent
                            appState.updateSnippet(existing)
                        } else {
                            appState.addSnippet(
                                title: trimmedTitle,
                                keyword: trimmedKeyword.isEmpty ? "snippet" : trimmedKeyword,
                                category: trimmedCat.isEmpty ? OmniL10n.loc("通用") : trimmedCat,
                                content: trimmedContent
                            )
                        }
                        editingSnippet = nil
                        showAddSheet = false
                    }
                    .disabled(!canSaveNewSnippet)
                }
            }
            .padding(20)
            .frame(width: 480)
        }
        .alert(OmniL10n.loc("确认删除代码片段？"), isPresented: Binding(
            get: { pendingDeleteSnippet != nil },
            set: { if !$0 { pendingDeleteSnippet = nil } }
        ), presenting: pendingDeleteSnippet) { item in
            Button(OmniL10n.loc("取消"), role: .cancel) { pendingDeleteSnippet = nil }
            Button(OmniL10n.loc("删除"), role: .destructive) {
                appState.deleteSnippet(id: item.id)
                pendingDeleteSnippet = nil
            }
        } message: { item in
            Text(OmniL10n.locf("将永久删除片段「%@」。", "\(item.title)"))
        }
        .onAppear {
            appState.permissionManager.refresh()
            appState.inputPeripheralsService.refreshMonitorsForCurrentPermissions()
            previewClipboardSample = NSPasteboard.general.string(forType: .string) ?? "clipboard"
            previewSampleUUID = UUID().uuidString.lowercased()
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            appState.permissionManager.refresh()
            appState.inputPeripheralsService.refreshMonitorsForCurrentPermissions()
        }
    }
}
