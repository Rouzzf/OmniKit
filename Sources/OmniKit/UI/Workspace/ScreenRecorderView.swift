import AppKit
import OmniKitCore
import SwiftUI

struct ScreenRecorderView: View {
    @Environment(\.colorScheme) private var colorScheme
    let appState: AppState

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
                        text: appState.t(String(format: "录制中 %.1fs · %d 帧", recorder.elapsedSeconds, recorder.capturedFrameCount),
                                         String(format: "REC %.1fs · %d frames", recorder.elapsedSeconds, recorder.capturedFrameCount)),
                        color: .red,
                        showDot: true
                    )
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
            }
            .padding(14)
            .background(OmniPalette.subtleSurface(colorScheme))

            Divider().opacity(0.5)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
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
                                        options: [(8, "8"), (10, "10"), (15, "15"), (24, "24")],
                                        selection: $bindableRecorder.config.fps
                                    )
                                }

                                HStack(spacing: 6) {
                                    Text(appState.t("最大宽度", "Max Width"))
                                        .font(.system(size: 12))
                                        .foregroundStyle(.secondary)
                                    OmniSegmentedControl(
                                        options: [(720, "720p"), (960, "960p"), (1280, "1280p")],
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

                            Divider().opacity(0.4)

                            Toggle(appState.t("录制时自动开启屏幕按键回显 (KeyCastr 快捷键浮层)", "Show KeyCastr keystroke overlay during recording"), isOn: $bindableRecorder.config.showKeystrokes)
                                .font(.system(size: 12.5))

                            Toggle(appState.t("录制系统内部声音（MP4 模式自动启用，无需虚拟声卡）", "Capture system internal audio (MP4, no virtual driver needed)"), isOn: $bindableRecorder.config.recordSystemAudio)
                                .font(.system(size: 12.5))
                                .disabled(recorder.config.format == .gif)

                            Toggle(appState.t("同时叠加麦克风解说人声（MP4 / macOS 15+）", "Mix microphone narration track (MP4 / macOS 15+)"), isOn: $bindableRecorder.config.recordMicrophone)
                                .font(.system(size: 12.5))
                                .disabled(recorder.config.format == .gif)

                            Toggle(appState.t("导出完成后自动将文件复制到剪贴板（可直接粘贴到 GitHub / 聊天窗）", "Copy exported file URL to clipboard on finish"), isOn: $bindableRecorder.config.copyToClipboardOnFinish)
                                .font(.system(size: 12.5))
                        }
                    }

                    VStack(alignment: .leading, spacing: 8) {
                        Text(appState.t("最近录屏导出（保存在桌面，共 \(recorder.history.count) 条）",
                                        "Recent Exports (Saved to Desktop · \(recorder.history.count))"))
                            .font(.system(size: 13, weight: .semibold))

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
                                        OmniActionButton(title: appState.t("复制文件", "Copy File"), role: .secondary, height: 24) {
                                            let pb = NSPasteboard.general
                                            pb.clearContents()
                                            pb.writeObjects([rec.url as NSURL])
                                            ToastHUDController.shared.show(message: appState.t("已复制 \(rec.url.lastPathComponent)", "Copied \(rec.url.lastPathComponent)"), symbol: "doc.on.doc", accent: .green)
                                        }
                                        OmniActionButton(title: appState.t("访达定位", "Reveal"), systemImage: "folder", role: .secondary, height: 24) {
                                            NSWorkspace.shared.activateFileViewerSelecting([rec.url])
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(16)
            }
        }
    }
}
