import AppKit
import OmniKitCore
import SwiftUI

struct LANShareView: View {
    @Environment(\.colorScheme) private var colorScheme
    let appState: AppState

    @State private var portText = "18900"

    private var share: LANShareService { appState.lanShareService }

    var body: some View {
        @Bindable var bindableShare = appState.lanShareService

        VStack(spacing: 0) {
            // Top bar
            HStack(spacing: 10) {
                OmniActionButton(
                    title: share.isRunning ? appState.t("停止局域网服务", "Stop LAN Server") : appState.t("开启扫码快传服务", "Start QR Share Server"),
                    systemImage: share.isRunning ? "stop.circle.fill" : "antenna.radiowaves.left.and.right",
                    role: share.isRunning ? .destructive : .primary
                ) {
                    if !share.isRunning, let p = UInt16(portText), p >= 1024 {
                        share.port = p
                    }
                    share.toggle()
                }

                HStack(spacing: 5) {
                    Text(appState.t("端口", "Port"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                    TextField("18900", text: $portText)
                        .textFieldStyle(.roundedBorder)
                        .font(.system(size: 12, design: .monospaced))
                        .frame(width: 68)
                        .disabled(share.isRunning)
                }

                Toggle(appState.t("允许手机传回 Mac", "Allow Mobile Upload"), isOn: $bindableShare.allowUpload)
                    .font(.system(size: 12))

                Toggle(appState.t("4 位 PIN 码保护", "4-Digit PIN"), isOn: $bindableShare.requirePIN)
                    .font(.system(size: 12))

                if share.requirePIN {
                    OmniBadge(text: "PIN: \(share.pinCode)", color: .orange, showDot: true)
                    OmniActionButton(title: "换 PIN", role: .secondary, height: 24) {
                        share.regeneratePIN()
                    }
                }

                Spacer()

                OmniActionButton(title: "打开接收文件夹", systemImage: "folder", role: .secondary, height: 26) {
                    try? FileManager.default.createDirectory(at: share.downloadDirectory, withIntermediateDirectories: true)
                    NSWorkspace.shared.activateFileViewerSelecting([share.downloadDirectory])
                }
            }
            .padding(14)
            .background(OmniPalette.subtleSurface(colorScheme))

            if let err = share.lastError {
                HStack {
                    OmniBadge(text: err, color: .red)
                    Spacer()
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
            }

            Divider().opacity(0.5)

            HStack(alignment: .top, spacing: 14) {
                // Left QR + Quick Text Share
                VStack(spacing: 12) {
                    OmniCard(padding: 16) {
                        VStack(spacing: 10) {
                            HStack {
                                Text("手机同一 Wi-Fi 扫码访问")
                                    .font(.system(size: 13, weight: .semibold))
                                Spacer()
                                OmniBadge(
                                    text: share.isRunning ? "服务运行中" : "未启动",
                                    color: share.isRunning ? .green : .secondary,
                                    showDot: true
                                )
                            }

                            if let qr = generateQRCode(share.shareURL) {
                                Image(nsImage: qr)
                                    .interpolation(.none)
                                    .resizable()
                                    .frame(width: 170, height: 170)
                                    .padding(10)
                                    .background(RoundedRectangle(cornerRadius: 12).fill(Color.white))
                            }

                            Text(share.shareURL)
                                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                .textSelection(.enabled)

                            HStack(spacing: 8) {
                                CopyActionButton(title: "复制链接", valueToCopy: share.shareURL)
                                OmniActionButton(title: "刷新内网 IP", role: .secondary, height: 26) {
                                    share.refreshLocalIP()
                                }
                            }
                        }
                    }

                    OmniCodeEditor(
                        title: "共享文本 / 链接",
                        text: $bindableShare.sharedText,
                        language: .plain,
                        placeholder: "粘贴一段指令、测试账号或网址，手机扫码立即可见…"
                    )
                }
                .frame(width: 310)

                // Right Shared Files + Incoming Transfer Log
                VStack(spacing: 12) {
                    OmniCard(padding: 12) {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text("待分享给手机的文件 (\(share.sharedFiles.count))")
                                    .font(.system(size: 13, weight: .semibold))
                                Spacer()
                                OmniActionButton(title: "添加文件…", systemImage: "plus", role: .secondary, height: 24) {
                                    let panel = NSOpenPanel()
                                    panel.canChooseFiles = true
                                    panel.allowsMultipleSelection = true
                                    if panel.runModal() == .OK {
                                        share.addSharedFiles(panel.urls)
                                    }
                                }
                            }

                            if share.sharedFiles.isEmpty {
                                Text("将需要传给手机/平板的文件拖入此处，或点击右上角添加")
                                    .font(.system(size: 12))
                                    .foregroundStyle(.tertiary)
                                    .frame(maxWidth: .infinity, minHeight: 88)
                            } else {
                                ScrollView {
                                    VStack(spacing: 6) {
                                        ForEach(share.sharedFiles, id: \.path) { url in
                                            HStack(spacing: 8) {
                                                Image(systemName: "doc.fill").foregroundStyle(.cyan)
                                                Text(url.lastPathComponent)
                                                    .font(.system(size: 12.5))
                                                    .lineLimit(1)
                                                Spacer()
                                                Button {
                                                    share.removeSharedFile(url)
                                                } label: {
                                                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                                                }
                                                .buttonStyle(.plain)
                                            }
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 5)
                                            .background(RoundedRectangle(cornerRadius: 6).fill(OmniPalette.subtleSurface(colorScheme)))
                                        }
                                    }
                                }
                                .frame(height: 110)
                            }
                        }
                    }
                    .onDrop(of: [.fileURL], isTargeted: nil) { providers in
                        for provider in providers {
                            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                                guard let url else { return }
                                Task { @MainActor in
                                    share.addSharedFiles([url])
                                }
                            }
                        }
                        return true
                    }

                    OmniCard(padding: 12) {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("实时互传动态 (\(share.receivedLogs.count))")
                                .font(.system(size: 13, weight: .semibold))

                            if share.receivedLogs.isEmpty {
                                Text("手机端上传图片/文件或提交文本后，会在此实时记录并弹出提醒")
                                    .font(.system(size: 12))
                                    .foregroundStyle(.tertiary)
                                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                            } else {
                                ScrollView {
                                    VStack(spacing: 6) {
                                        ForEach(share.receivedLogs) { log in
                                            HStack(spacing: 8) {
                                                OmniBadge(text: log.kind, color: log.kind.contains("收到") ? .green : .blue)
                                                Text(log.summary)
                                                    .font(.system(size: 12))
                                                    .lineLimit(1)
                                                Spacer()
                                                if let url = log.fileURL {
                                                    Button("定位") {
                                                        NSWorkspace.shared.activateFileViewerSelecting([url])
                                                    }
                                                    .font(.system(size: 11))
                                                } else {
                                                    CopyActionButton(title: "复制", valueToCopy: log.summary, compact: true)
                                                }
                                            }
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 5)
                                            .background(RoundedRectangle(cornerRadius: 6).fill(OmniPalette.subtleSurface(colorScheme)))
                                        }
                                    }
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    }
                }
            }
            .padding(14)
        }
        .onAppear {
            share.refreshLocalIP()
            portText = String(share.port)
        }
    }

    private func generateQRCode(_ string: String) -> NSImage? {
        guard let cg = DevToolsExtrasEngine.generateQRCode(text: string, pixelSize: 340) else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
    }
}
