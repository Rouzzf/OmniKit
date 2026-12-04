import AppKit
import SwiftUI
import UniformTypeIdentifiers
import OmniKitCore

struct DropShelfView: View {
    let appState: AppState
    let onClose: () -> Void

    @State private var isDropTargeted = false

    private var imageURLs: [URL] {
        let exts: Set<String> = ["png", "jpg", "jpeg", "heic", "webp", "tiff", "bmp", "gif"]
        return appState.dropShelfURLs.filter { exts.contains($0.pathExtension.lowercased()) }
    }

    private var pdfURLs: [URL] {
        appState.dropShelfURLs.filter { $0.pathExtension.lowercased() == "pdf" }
    }

    private var totalSizeBytes: UInt64 {
        appState.dropShelfURLs.reduce(0) { acc, url in
            let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            return acc + UInt64(max(0, size))
        }
    }

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Label(OmniL10n.loc("文件中转站"), systemImage: "tray.and.arrow.down.fill")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(.primary)
                if !appState.dropShelfURLs.isEmpty {
                    OmniBadge(
                        text: "\(appState.dropShelfURLs.count) · \(SystemMetricsFormatter.formatBytes(totalSizeBytes))",
                        color: .secondary
                    )
                }
                Spacer()
                if !appState.dropShelfURLs.isEmpty {
                    Button(OmniL10n.loc("清空")) {
                        appState.clearDropShelf()
                    }
                    .font(.system(size: 11.5))
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                }
                Button {
                    onClose()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }

            if appState.dropShelfURLs.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "arrow.down.doc")
                        .font(.system(size: 28))
                        .foregroundStyle(isDropTargeted ? Color.accentColor : Color.secondary)
                    Text(OmniL10n.loc("将任意文件拖拽到此处暂存"))
                        .font(.system(size: 12.5, weight: .medium))
                    Text(OmniL10n.loc("拖拽文件左右晃动鼠标也可自动呼出 · 可直接拖出"))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, 12)
                .background(
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(
                            isDropTargeted ? Color.accentColor : Color.primary.opacity(0.18),
                            style: StrokeStyle(lineWidth: 1.5, dash: [6, 4])
                        )
                )
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(appState.dropShelfURLs, id: \.self) { url in
                            DropShelfFileRow(url: url) {
                                appState.removeDropShelfURL(url)
                            }
                            .onDrag {
                                NSItemProvider(object: url as NSURL)
                            }
                        }
                    }
                }
            }

            if !appState.dropShelfURLs.isEmpty {
                VStack(spacing: 6) {
                    if !imageURLs.isEmpty && appState.isEnabled(.imageOptimizer) {
                        OmniActionButton(title: OmniL10n.locf("压缩这 %@ 张图片", "\(imageURLs.count)"), systemImage: "photo.stack.fill", role: .primary, height: 26) {
                            appState.pendingImageOptimizerURLs = imageURLs
                            onClose()
                            appState.openStandaloneTool(.imageOptimizer)
                        }
                    }

                    if !pdfURLs.isEmpty && appState.isEnabled(.pdfTools) {
                        OmniActionButton(title: OmniL10n.locf("PDF 处理 (%@)", "\(pdfURLs.count)"), systemImage: "doc.richtext", role: .secondary, height: 26) {
                            appState.pendingPDFToolURLs = pdfURLs
                            onClose()
                            appState.openStandaloneTool(.pdfTools)
                        }
                    }

                    HStack(spacing: 6) {
                        if appState.dropShelfURLs.count > 1 && appState.isEnabled(.batchRename) {
                            OmniActionButton(title: OmniL10n.loc("批量重命名"), systemImage: "pencil.and.list.clipboard", role: .secondary, height: 25) {
                                appState.pendingBatchRenameURLs = appState.dropShelfURLs
                                onClose()
                                appState.openStandaloneTool(.batchRename)
                            }
                        }
                        if appState.isEnabled(.lanShare) {
                            OmniActionButton(title: OmniL10n.loc("局域网快传"), systemImage: "wifi.router", role: .secondary, height: 25) {
                                appState.lanShareService.addSharedFiles(appState.dropShelfURLs)
                                onClose()
                                appState.openStandaloneTool(.lanShare)
                            }
                        }
                    }

                    HStack(spacing: 8) {
                        OmniActionButton(title: OmniL10n.loc("复制路径"), systemImage: "doc.on.doc", role: .secondary, height: 26) {
                            let paths = appState.dropShelfURLs.map(\.path).joined(separator: "\n")
                            appState.clipboardService.copyPlainText(paths, toastMessage: OmniL10n.locf("已复制 %@ 个路径", "\(appState.dropShelfURLs.count)"))
                        }

                        OmniActionButton(title: OmniL10n.loc("在访达显示"), systemImage: "folder", role: .secondary, height: 26) {
                            NSWorkspace.shared.activateFileViewerSelecting(appState.dropShelfURLs)
                        }
                    }
                }
            }
        }
        .padding(14)
        .frame(width: 296, height: 348)
        .background(VisualEffectView(material: .hudWindow, blendingMode: .behindWindow))
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(isDropTargeted ? Color.accentColor : Color.primary.opacity(0.14), lineWidth: 1.2)
        )
        .preferredColorScheme(appState.appearanceMode.colorScheme)
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            handleDrop(providers: providers)
        }
    }

    private func handleDrop(providers: [NSItemProvider]) -> Bool {
        var accepted = false
        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            accepted = true
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                let resolvedURL: URL?
                if let data = item as? Data {
                    resolvedURL = URL(dataRepresentation: data, relativeTo: nil)
                } else if let url = item as? URL {
                    resolvedURL = url
                } else {
                    resolvedURL = nil
                }
                if let rawURL = resolvedURL {
                    let normalized = (rawURL as NSURL).filePathURL ?? rawURL.standardizedFileURL
                    Task { @MainActor in
                        appState.addDropShelfURLs([normalized])
                    }
                }
            }
        }
        return accepted
    }
}

private struct DropShelfFileRow: View {
    let url: URL
    let onRemove: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                .resizable()
                .frame(width: 24, height: 24)

            VStack(alignment: .leading, spacing: 1) {
                Text(url.lastPathComponent)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                Text(url.deletingLastPathComponent().path)
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            Button(action: onRemove) {
                Image(systemName: "xmark")
                    .font(.system(size: 10))
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(0.06))
        )
    }
}
