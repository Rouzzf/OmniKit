import AVFoundation
import AVKit
import AppKit
import OmniKitCore
import SwiftUI

struct ScreenRecorderView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.omniOpenTool) private var omniOpenTool
    let appState: AppState
    @State private var trimTarget: ScreenRecordingRecord?
    @State private var studioTarget: ScreenRecordingRecord?
    @State private var pendingTrashRecord: ScreenRecordingRecord?

    private var recorder: ScreenRecorderService {
        appState.screenRecorderService
    }

    var body: some View {
        @Bindable var bindableRecorder = appState.screenRecorderService

        VStack(spacing: 0) {
            // Top Controls
            HStack(spacing: 10) {
                if recorder.isRecording {
                    OmniBadge(
                        text: recorder.isPaused
                            ? appState.t("已暂停", "Paused")
                            : appState.t(String(format: OmniL10n.loc("录制中 %.1fs · %d 帧"), recorder.elapsedSeconds, recorder.capturedFrameCount),
                                         String(format: "REC %.1fs · %d frames", recorder.elapsedSeconds, recorder.capturedFrameCount)),
                        color: recorder.isPaused ? .orange : .red,
                        showDot: !recorder.isPaused
                    )
                    OmniActionButton(
                        title: recorder.isPaused ? appState.t("继续", "Resume") : appState.t("暂停", "Pause"),
                        systemImage: recorder.isPaused ? "play.fill" : "pause.fill",
                        role: .secondary
                    ) {
                        recorder.togglePause()
                    }
                    OmniActionButton(title: appState.t("放弃", "Discard"), systemImage: "xmark", role: .secondary) {
                        recorder.cancelRecording()
                    }
                    OmniActionButton(title: appState.t("停止并导出", "Stop & Export"), systemImage: "stop.circle.fill", role: .destructive) {
                        recorder.stopRecording()
                    }
                } else if recorder.isExporting {
                    OmniBadge(text: appState.t("正在编码导出文件…", "Encoding recording…"), color: .orange, showDot: true)
                } else {
                    OmniActionButton(title: appState.t("框选区域录制", "Record Region"), systemImage: "viewfinder", role: .primary) {
                        recorder.startRegionRecording(permissionManager: appState.permissionManager)
                    }
                    OmniActionButton(title: appState.t("录制当前屏幕", "Record Display"), systemImage: "record.circle", role: .secondary) {
                        recorder.startFullScreenRecording(permissionManager: appState.permissionManager)
                    }
                }

                Spacer()

                OmniSegmentedControl(
                    options: ScreenRecordingFormat.allCases.map { ($0, OmniL10n.recordingFormatTitle($0, lang: appState.appLanguage)) },
                    selection: $bindableRecorder.config.format
                )
                .disabled(recorder.isRecording || recorder.isExporting)
            }
            .padding(14)
            .background(OmniPalette.subtleSurface(colorScheme))

            Divider().opacity(0.5)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if !appState.permissionManager.hasScreenRecording {
                        OmniCard(padding: 12, highlightBorder: .orange.opacity(0.45)) {
                            HStack(spacing: 10) {
                                Image(systemName: "video.badge.checkmark")
                                    .font(.title3)
                                    .foregroundStyle(.orange)
                                Text(OmniL10n.loc("录屏需要「屏幕录制」权限才能捕获画面，请先授权"))
                                    .font(.system(size: 12.5, weight: .medium))
                                Spacer()
                                OmniActionButton(title: OmniL10n.loc("前往授权"), systemImage: "shield", role: .primary, height: 26) {
                                    appState.permissionManager.request(.screenRecording)
                                }
                            }
                        }
                    }

                    if recorder.config.format == .mp4 && recorder.config.recordMicrophone && !appState.permissionManager.hasMicrophone {
                        OmniCard(padding: 12, highlightBorder: .yellow.opacity(0.45)) {
                            HStack(spacing: 10) {
                                Image(systemName: "mic.badge.plus")
                                    .font(.title3)
                                    .foregroundStyle(.orange)
                                Text(OmniL10n.loc("录制麦克风人声需要授予「麦克风」权限"))
                                    .font(.system(size: 12.5))
                                Spacer()
                                OmniActionButton(title: OmniL10n.loc("请求麦克风权限"), role: .secondary, height: 26) {
                                    appState.permissionManager.request(.microphone)
                                }
                            }
                        }
                    }

                    if let err = recorder.lastError {
                        OmniBadge(text: err, color: .red)
                    }

                    OmniCard(padding: 14) {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(appState.t("录制参数与体验增强", "Capture Settings"))
                                .font(.system(size: 13.5, weight: .semibold))

                            HStack(spacing: 16) {
                                HStack(spacing: 6) {
                                    Text(appState.t("帧率 (FPS)", "FPS"))
                                        .font(.system(size: 12))
                                        .foregroundStyle(.secondary)
                                    OmniSegmentedControl(
                                        options: recorder.config.format == .gif
                                            ? [(10, "10"), (15, "15"), (24, "24"), (30, "30")]
                                            : [(10, "10"), (15, "15"), (24, "24"), (30, "30"), (60, "60")],
                                        selection: $bindableRecorder.config.fps
                                    )
                                }

                                if recorder.config.format == .gif {
                                    Text(OmniL10n.loc("GIF 上限 450 帧（约 15 秒）"))
                                        .font(.system(size: 11))
                                        .foregroundStyle(.orange)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(Capsule().fill(Color.orange.opacity(0.12)))
                                }

                                HStack(spacing: 6) {
                                    Text(appState.t("最大宽度", "Max Width"))
                                        .font(.system(size: 12))
                                        .foregroundStyle(.secondary)
                                    OmniSegmentedControl(
                                        options: [(720, "720px"), (1280, "1280px"), (1920, "1920px"), (0, appState.t("原画", "Original"))],
                                        selection: $bindableRecorder.config.maxWidth
                                    )
                                }

                                HStack(spacing: 6) {
                                    Text(appState.t("倒计时", "Countdown"))
                                        .font(.system(size: 12))
                                        .foregroundStyle(.secondary)
                                    OmniSegmentedControl(
                                        options: [(0, appState.t("立即", "None")), (3, appState.t("3 秒", "3s"))],
                                        selection: $bindableRecorder.config.countdownSeconds
                                    )
                                }
                            }
                            .disabled(recorder.isRecording || recorder.isExporting)

                            Divider().opacity(0.4)

                            Toggle(appState.t("录制时自动开启屏幕按键回显 (KeyCastr 快捷键浮层)", "Show KeyCastr keystroke overlay during recording"), isOn: $bindableRecorder.config.showKeystrokes)
                                .font(.system(size: 12.5))

                            Toggle(appState.t("录制系统内部声音（MP4 模式自动启用，无需虚拟声卡）", "Capture system internal audio (MP4, no virtual driver needed)"), isOn: $bindableRecorder.config.recordSystemAudio)
                                .font(.system(size: 12.5))
                                .disabled(recorder.config.format == .gif || recorder.isRecording)

                            Toggle(appState.t("同时叠加麦克风解说人声（MP4 / macOS 15+）", "Mix microphone narration track (MP4 / macOS 15+)"), isOn: $bindableRecorder.config.recordMicrophone)
                                .font(.system(size: 12.5))
                                .disabled({
                                    let unsupportedOS: Bool
                                    if #available(macOS 15.0, *) { unsupportedOS = false } else { unsupportedOS = true }
                                    return unsupportedOS || recorder.config.format == .gif || recorder.isRecording
                                }())

                            Toggle(appState.t("导出完成后自动将文件复制到剪贴板（可直接粘贴到 GitHub / 聊天窗）", "Copy exported file URL to clipboard on finish"), isOn: $bindableRecorder.config.copyToClipboardOnFinish)
                                .font(.system(size: 12.5))

                            Toggle(appState.t("录制时显示摄像头画中画气泡（右下角悬浮，可拖动并写入视频）", "Show camera PiP bubble while recording (draggable, recorded into video)"), isOn: $bindableRecorder.config.showCameraOverlay)
                                .font(.system(size: 12.5))
                                .disabled(recorder.isRecording)

                            Divider().opacity(0.4)

                            HStack(spacing: 8) {
                                Text(OmniL10n.loc("保存目录"))
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                                Text(recorder.resolvedSaveDirectory.path)
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                    .foregroundStyle(.primary)
                                Spacer()
                                if !recorder.customSaveDirectoryPath.isEmpty {
                                    Button(OmniL10n.loc("恢复桌面")) {
                                        recorder.customSaveDirectoryPath = ""
                                    }
                                    .buttonStyle(.plain)
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.secondary)
                                }
                                OmniActionButton(title: OmniL10n.loc("更改目录…"), role: .secondary, height: 24) {
                                    let panel = NSOpenPanel()
                                    panel.canChooseDirectories = true
                                    panel.canChooseFiles = false
                                    panel.canCreateDirectories = true
                                    panel.directoryURL = recorder.resolvedSaveDirectory
                                    if panel.runModal() == .OK, let url = panel.url {
                                        recorder.customSaveDirectoryPath = url.path
                                    }
                                }
                            }
                            .disabled(recorder.isRecording || recorder.isExporting)
                        }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(OmniL10n.locf("最近录屏导出（%@ · 共 %@ 条）", "\(recorder.resolvedSaveDirectory.lastPathComponent)", "\(recorder.history.count)"))
                                .font(.system(size: 13, weight: .semibold))
                            Spacer()
                            if !recorder.history.isEmpty {
                                OmniActionButton(title: OmniL10n.loc("清空列表"), role: .secondary, height: 24) {
                                    recorder.clearHistory()
                                }
                            }
                        }

                        if recorder.history.isEmpty {
                            OmniEmptyState(
                                icon: "video.badge.waveform",
                                title: appState.t("暂无录屏导出记录", "No Recordings Yet"),
                                subtitle: appState.t("点击上方「框选区域录制」或使用快捷键，录制完成后可一键导出 GIF 动图 / MP4 视频",
                                                     "Click \"Record Region\" or use the global shortcut to capture MP4 video or GIF")
                            )
                        } else {
                            ForEach(recorder.history) { rec in
                                OmniCard(padding: 10) {
                                    HStack(spacing: 10) {
                                        OmniBadge(text: rec.format.rawValue.uppercased(), color: rec.format == .gif ? .pink : .blue)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(rec.url.lastPathComponent)
                                                .font(.system(size: 13, weight: .medium))
                                                .lineLimit(1)
                                                .truncationMode(.middle)
                                            Text(OmniL10n.locf("%.1fs · %d 帧 · %@", rec.durationSeconds, rec.frameCount, SystemMetricsFormatter.formatBytes(UInt64(max(0, rec.fileSizeBytes)))))
                                                .font(OmniFont.caption)
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                        }
                                        Spacer(minLength: 6)
                                        OmniActionButton(title: OmniL10n.loc("播放"), systemImage: "play.fill", role: .secondary, height: 24) {
                                            NSWorkspace.shared.open(rec.url)
                                        }
                                        if rec.format == .mp4 {
                                            OmniActionButton(title: OmniL10n.loc("运镜美化"), systemImage: "wand.and.stars", role: .secondary, height: 24) {
                                                studioTarget = rec
                                            }
                                            OmniActionButton(title: OmniL10n.loc("裁剪"), systemImage: "scissors", role: .secondary, height: 24) {
                                                trimTarget = rec
                                            }
                                        }
                                        Menu {
                                            Button {
                                                appState.lanShareService.addSharedFiles([rec.url])
                                                omniOpenTool?(.lanShare, nil)
                                            } label: {
                                                Label(OmniL10n.loc("快传"), systemImage: "wifi.router")
                                            }
                                            Button {
                                                let pb = NSPasteboard.general
                                                pb.clearContents()
                                                pb.writeObjects([rec.url as NSURL])
                                                ToastHUDController.shared.show(message: OmniL10n.locf("已复制 %@", "\(rec.url.lastPathComponent)"), symbol: "doc.on.doc", accent: .green)
                                            } label: {
                                                Label(appState.t("复制文件", "Copy File"), systemImage: "doc.on.doc")
                                            }
                                            Button {
                                                NSWorkspace.shared.activateFileViewerSelecting([rec.url])
                                            } label: {
                                                Label(appState.t("访达定位", "Reveal"), systemImage: "folder")
                                            }
                                            Divider()
                                            Button(role: .destructive) {
                                                pendingTrashRecord = rec
                                            } label: {
                                                Label(OmniL10n.loc("删除录制文件"), systemImage: "trash")
                                            }
                                        } label: {
                                            Image(systemName: "ellipsis.circle")
                                                .font(.system(size: 14))
                                                .foregroundStyle(.secondary)
                                                .frame(width: 24, height: 24)
                                                .contentShape(Rectangle())
                                        }
                                        .menuStyle(.borderlessButton)
                                        .menuIndicator(.hidden)
                                        .fixedSize()
                                        .help(OmniL10n.loc("更多操作"))
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(16)
            }
        }
        .alert(
            OmniL10n.loc("确认删除此录制文件？"),
            isPresented: Binding(
                get: { pendingTrashRecord != nil },
                set: { if !$0 { pendingTrashRecord = nil } }
            ),
            presenting: pendingTrashRecord
        ) { rec in
            Button(OmniL10n.loc("移除录屏记录并移至废纸篓"), role: .destructive) {
                recorder.removeRecord(id: rec.id, deleteFile: true)
                ToastHUDController.shared.show(message: OmniL10n.loc("已移至废纸篓"), symbol: "trash", accent: .orange)
                pendingTrashRecord = nil
            }
            Button(OmniL10n.loc("取消"), role: .cancel) {
                pendingTrashRecord = nil
            }
        } message: { rec in
            Text(String(format: OmniL10n.loc("将把 %@ 移至废纸篓。"), rec.url.lastPathComponent))
        }
        .sheet(item: $trimTarget) { rec in
            RecordingTrimSheet(record: rec) { start, end in
                let _ = await recorder.trimRecord(rec, startSeconds: start, endSeconds: end)
                trimTarget = nil
            } onCancel: {
                trimTarget = nil
            }
        }
        .sheet(item: $studioTarget) { rec in
            RecordingStudioExportSheet(record: rec) { config in
                let _ = await recorder.exportStudioRecord(rec, config: config)
                studioTarget = nil
            } onCancel: {
                studioTarget = nil
            }
        }
    }
}

private struct RecordingStudioExportSheet: View {
    let record: ScreenRecordingRecord
    let onExport: (RecordingStudioConfig) async -> Void
    let onCancel: () -> Void

    @State private var zoomScale: Double = 1.5
    @State private var backdrop: RecordingStudioBackdrop = .midnight
    @State private var roundedCorners = true
    @State private var isExporting = false

    private var clickCount: Int {
        record.clickEvents?.count ?? 0
    }

    private var hasEffectiveChanges: Bool {
        backdrop != .none || (clickCount > 0 && zoomScale > 1.01)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label(OmniL10n.loc("运镜与背景美化导出"), systemImage: "wand.and.stars")
                    .font(.system(size: 15, weight: .semibold))
                Spacer()
                OmniBadge(text: OmniL10n.locf("%@ 个点击关键帧", "\(clickCount)"), color: clickCount > 0 ? .purple : .secondary)
            }

            if clickCount == 0 {
                Text(OmniL10n.loc("该录制未记录鼠标点击轨迹，将仅应用背景与圆角美化。"))
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text(OmniL10n.loc("点击自动缩放倍率"))
                    .font(.system(size: 12, weight: .medium))
                OmniSegmentedControl(
                    options: [
                        (1.0, OmniL10n.loc("不缩放")),
                        (1.5, "1.5×"),
                        (1.8, "1.8×")
                    ],
                    selection: $zoomScale
                )
                .disabled(clickCount == 0 || isExporting)
                .opacity(clickCount == 0 ? 0.5 : 1.0)
            }

            VStack(alignment: .leading, spacing: 8) {
                Text(OmniL10n.loc("渐变背景风格"))
                    .font(.system(size: 12, weight: .medium))
                OmniSegmentedControl(
                    options: RecordingStudioBackdrop.allCases.map { ($0, $0.title) },
                    selection: $backdrop
                )
                .disabled(isExporting)
            }

            Toggle(OmniL10n.loc("启用视频圆角与留白边框"), isOn: $roundedCorners)
                .font(.system(size: 12.5))
                .disabled(backdrop == .none || isExporting)

            HStack {
                if isExporting {
                    ProgressView().controlSize(.small)
                    Text(OmniL10n.loc("正在导出…"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                } else if !hasEffectiveChanges {
                    Text(OmniL10n.loc("请至少选择背景或启用点击缩放"))
                        .font(.system(size: 11.5))
                        .foregroundStyle(.orange)
                }
                Spacer()
                OmniActionButton(title: OmniL10n.loc("取消"), role: .secondary, action: onCancel)
                    .disabled(isExporting)
                OmniActionButton(
                    title: isExporting ? OmniL10n.loc("正在导出…") : OmniL10n.loc("导出美化 MP4"),
                    systemImage: "sparkles",
                    role: .primary
                ) {
                    isExporting = true
                    let cfg = RecordingStudioConfig(
                        zoomScale: clickCount > 0 ? zoomScale : 1.0,
                        backdrop: backdrop,
                        paddingRatio: (backdrop != .none && roundedCorners) ? 0.06 : 0.0,
                        cornerRadius: (backdrop != .none && roundedCorners) ? 18 : 0
                    )
                    Task {
                        await onExport(cfg)
                        isExporting = false
                    }
                }
                .disabled(isExporting || !hasEffectiveChanges)
            }
        }
        .padding(20)
        .frame(width: 480)
    }
}

private struct RecordingTrimSheet: View {
    let record: ScreenRecordingRecord
    let onExport: (Double, Double) async -> Void
    let onCancel: () -> Void

    @State private var startSeconds: Double = 0
    @State private var endSeconds: Double = 0
    @State private var player: AVPlayer?
    @State private var isExporting = false
    @State private var isLoopingSelection = false
    @State private var loopObserver: Any?

    private var maxDuration: Double {
        max(0.2, record.durationSeconds)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(OmniL10n.locf("裁剪 %@", "\(record.url.lastPathComponent)"))
                .font(.system(size: 14, weight: .semibold))
            Text(String(format: OmniL10n.loc("总时长 %.1f 秒，拖动选区滑杆预览，将另存为新文件（原文件不变）"), record.durationSeconds))
                .font(.system(size: 12))
                .foregroundStyle(.secondary)

            if let player {
                VideoPlayer(player: player)
                    .frame(width: 520, height: 270)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.8)
                    )
            }

            TrimRangeScrubberBar(
                startSeconds: $startSeconds,
                endSeconds: $endSeconds,
                maxDuration: maxDuration,
                onScrub: { sec in seekPreview(to: sec) }
            )

            HStack {
                Text(String(format: OmniL10n.loc("选区：%.1fs – %.1fs（保留 %.1f 秒）"), startSeconds, endSeconds, max(0, endSeconds - startSeconds)))
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                Spacer()
                Button {
                    toggleLoopSelection()
                } label: {
                    Label(
                        isLoopingSelection ? OmniL10n.loc("停止循环") : OmniL10n.loc("播选区"),
                        systemImage: isLoopingSelection ? "stop.fill" : "play.fill"
                    )
                    .font(.system(size: 11.5, weight: .medium))
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(isLoopingSelection ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.08)))
                }
                .buttonStyle(.plain)
                .disabled(isExporting)
            }

            HStack {
                if isExporting {
                    ProgressView()
                        .controlSize(.small)
                    Text(OmniL10n.loc("正在重编码精确导出…"))
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                OmniActionButton(title: OmniL10n.loc("取消"), role: .secondary, height: 28) { onCancel() }
                    .disabled(isExporting)
                OmniActionButton(title: OmniL10n.loc("导出裁剪"), systemImage: "scissors", role: .primary, height: 28) {
                    guard !isExporting else { return }
                    isExporting = true
                    stopLooping()
                    let s = min(startSeconds, endSeconds - 0.1)
                    let e = endSeconds
                    Task { @MainActor in
                        await onExport(s, e)
                        isExporting = false
                    }
                }
                .disabled(isExporting || endSeconds - startSeconds < 0.2)
            }
        }
        .padding(18)
        .frame(width: 556)
        .onAppear {
            startSeconds = 0
            endSeconds = maxDuration
            player = AVPlayer(url: record.url)
        }
        .onDisappear {
            stopLooping()
            player?.pause()
            player = nil
        }
    }

    private func toggleLoopSelection() {
        guard let player else { return }
        if isLoopingSelection {
            stopLooping()
            return
        }
        isLoopingSelection = true
        seekPreview(to: startSeconds)
        player.play()
        let interval = CMTime(seconds: 0.08, preferredTimescale: 600)
        loopObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { time in
            Task { @MainActor in
                if time.seconds >= endSeconds {
                    player.seek(
                        to: CMTime(seconds: startSeconds, preferredTimescale: 600),
                        toleranceBefore: .zero,
                        toleranceAfter: .zero
                    )
                }
            }
        }
    }

    private func stopLooping() {
        isLoopingSelection = false
        if let loopObserver, let player {
            player.removeTimeObserver(loopObserver)
        }
        loopObserver = nil
        player?.pause()
    }

    private func seekPreview(to seconds: Double) {
        let time = CMTime(seconds: seconds, preferredTimescale: 600)
        player?.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero)
    }
}

private struct TrimRangeScrubberBar: View {
    @Binding var startSeconds: Double
    @Binding var endSeconds: Double
    let maxDuration: Double
    let onScrub: (Double) -> Void

    @State private var dragBaseStart: Double?
    @State private var dragBaseEnd: Double?

    var body: some View {
        GeometryReader { geo in
            let w = max(40, geo.size.width)
            let startFrac = max(0, min(1, startSeconds / maxDuration))
            let endFrac = max(startFrac, min(1, endSeconds / maxDuration))
            let leftX = startFrac * w
            let rightX = endFrac * w

            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.primary.opacity(0.08))

                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(Color.accentColor.opacity(0.24))
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(Color.accentColor, lineWidth: 1.5)
                    )
                    .frame(width: max(18, rightX - leftX))
                    .offset(x: leftX)

                handleView(isLeft: true)
                    .offset(x: max(0, leftX - 7))
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                let base = dragBaseStart ?? startSeconds
                                if dragBaseStart == nil { dragBaseStart = base }
                                let deltaSec = Double(value.translation.width / w) * maxDuration
                                let next = max(0, min(endSeconds - 0.2, base + deltaSec))
                                startSeconds = (next * 10).rounded() / 10
                                onScrub(startSeconds)
                            }
                            .onEnded { _ in dragBaseStart = nil }
                    )

                handleView(isLeft: false)
                    .offset(x: min(w - 14, max(14, rightX - 7)))
                    .gesture(
                        DragGesture(minimumDistance: 0)
                            .onChanged { value in
                                let base = dragBaseEnd ?? endSeconds
                                if dragBaseEnd == nil { dragBaseEnd = base }
                                let deltaSec = Double(value.translation.width / w) * maxDuration
                                let next = min(maxDuration, max(startSeconds + 0.2, base + deltaSec))
                                endSeconds = (next * 10).rounded() / 10
                                onScrub(endSeconds)
                            }
                            .onEnded { _ in dragBaseEnd = nil }
                    )
            }
        }
        .frame(height: 30)
    }

    private func handleView(isLeft: Bool) -> some View {
        RoundedRectangle(cornerRadius: 4, style: .continuous)
            .fill(Color.accentColor)
            .frame(width: 14, height: 30)
            .overlay(
                Capsule()
                    .fill(Color.white.opacity(0.9))
                    .frame(width: 2.5, height: 14)
            )
            .contentShape(Rectangle().inset(by: -4))
    }
}
