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
                                        options: [(10, "10"), (15, "15"), (24, "24"), (30, "30"), (60, "60")],
                                        selection: $bindableRecorder.config.fps
                                    )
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
                        }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(OmniL10n.locf("最近录屏导出（保存在桌面，共 %@ 条）", "\(recorder.history.count)"))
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
                                            Text(String(format: "%.1fs · %d frames · %@", rec.durationSeconds, rec.frameCount, SystemMetricsFormatter.formatBytes(UInt64(max(0, rec.fileSizeBytes)))))
                                                .font(OmniFont.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        OmniActionButton(title: OmniL10n.loc("播放"), systemImage: "play.fill", role: .secondary, height: 24) {
                                            NSWorkspace.shared.open(rec.url)
                                        }
                                        if rec.format == .mp4 {
                                            OmniActionButton(title: OmniL10n.loc("裁剪"), systemImage: "scissors", role: .secondary, height: 24) {
                                                trimTarget = rec
                                            }
                                        }
                                        OmniActionButton(title: OmniL10n.loc("快传"), systemImage: "wifi.router", role: .secondary, height: 24) {
                                            appState.lanShareService.addSharedFiles([rec.url])
                                            omniOpenTool?(.lanShare, nil)
                                        }
                                        OmniActionButton(title: appState.t("复制文件", "Copy File"), role: .secondary, height: 24) {
                                            let pb = NSPasteboard.general
                                            pb.clearContents()
                                            pb.writeObjects([rec.url as NSURL])
                                            ToastHUDController.shared.show(message: OmniL10n.locf("已复制 %@", "\(rec.url.lastPathComponent)"), symbol: "doc.on.doc", accent: .green)
                                        }
                                        OmniActionButton(title: appState.t("访达定位", "Reveal"), systemImage: "folder", role: .secondary, height: 24) {
                                            NSWorkspace.shared.activateFileViewerSelecting([rec.url])
                                        }
                                        Button {
                                            recorder.removeRecord(id: rec.id, deleteFile: true)
                                            ToastHUDController.shared.show(message: OmniL10n.loc("已移至废纸篓"), symbol: "trash", accent: .orange)
                                        } label: {
                                            Image(systemName: "trash")
                                                .foregroundStyle(.red)
                                        }
                                        .buttonStyle(.plain)
                                        .help(OmniL10n.loc("删除录制文件"))
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(16)
            }
        }
        .sheet(item: $trimTarget) { rec in
            RecordingTrimSheet(record: rec) { start, end in
                recorder.trimRecord(rec, startSeconds: start, endSeconds: end)
                trimTarget = nil
            } onCancel: {
                trimTarget = nil
            }
        }
    }
}

private struct RecordingTrimSheet: View {
    let record: ScreenRecordingRecord
    let onExport: (Double, Double) -> Void
    let onCancel: () -> Void

    @State private var startSeconds: Double = 0
    @State private var endSeconds: Double = 0
    @State private var player: AVPlayer?

    private var maxDuration: Double {
        max(0.2, record.durationSeconds)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(OmniL10n.locf("裁剪 %@", "\(record.url.lastPathComponent)"))
                .font(.system(size: 14, weight: .semibold))
            Text(String(format: OmniL10n.loc("总时长 %.1f 秒，拖动滑杆选择保留区间，将另存为新文件（原文件不变）"), record.durationSeconds))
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

            HStack {
                Text(OmniL10n.loc("开始"))
                    .font(.system(size: 12))
                    .frame(width: 36, alignment: .leading)
                Slider(value: $startSeconds, in: 0...max(0.1, maxDuration - 0.1), step: 0.1)
                    .onChange(of: startSeconds) { _, next in
                        if next > endSeconds - 0.1 {
                            endSeconds = min(maxDuration, next + 0.1)
                        }
                        seekPreview(to: next)
                    }
                Text(String(format: "%.1fs", startSeconds))
                    .font(.system(size: 12, design: .monospaced))
                    .frame(width: 52, alignment: .trailing)
            }
            HStack {
                Text(OmniL10n.loc("结束"))
                    .font(.system(size: 12))
                    .frame(width: 36, alignment: .leading)
                Slider(value: $endSeconds, in: 0.1...maxDuration, step: 0.1)
                    .onChange(of: endSeconds) { _, next in
                        if next < startSeconds + 0.1 {
                            startSeconds = max(0, next - 0.1)
                        }
                        seekPreview(to: next)
                    }
                Text(String(format: "%.1fs", endSeconds))
                    .font(.system(size: 12, design: .monospaced))
                    .frame(width: 52, alignment: .trailing)
            }
            Text(String(format: OmniL10n.loc("保留时长：%.1f 秒"), max(0, endSeconds - startSeconds)))
                .font(.system(size: 12, weight: .medium))

            HStack {
                Spacer()
                OmniActionButton(title: OmniL10n.loc("取消"), role: .secondary, height: 28) { onCancel() }
                OmniActionButton(title: OmniL10n.loc("导出裁剪"), systemImage: "scissors", role: .primary, height: 28) {
                    onExport(min(startSeconds, endSeconds - 0.1), endSeconds)
                }
                .disabled(endSeconds - startSeconds < 0.2)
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
            player?.pause()
            player = nil
        }
    }

    private func seekPreview(to seconds: Double) {
        let time = CMTime(seconds: seconds, preferredTimescale: 600)
        player?.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero)
    }
}
