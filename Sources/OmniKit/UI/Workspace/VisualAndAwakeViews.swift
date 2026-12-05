import OmniKitCore
import SwiftUI

struct ScreenshotHubView: View {
    let appState: AppState

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if !appState.permissionManager.hasScreenRecording {
                    OmniCard(highlightBorder: .orange.opacity(0.5)) {
                        HStack {
                            Image(systemName: "video.badge.checkmark")
                                .font(.title2)
                                .foregroundStyle(.orange)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(appState.t("需要「屏幕录制」权限", "Screen Recording Permission Required"))
                                    .font(.system(size: 13, weight: .semibold))
                                Text(appState.t("用于通过 ScreenCaptureKit 捕获高分辨率桌面图像", "Needed for ScreenCaptureKit high-DPI capture"))
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            OmniActionButton(title: appState.t("前往授权", "Grant"), systemImage: "shield", role: .primary) {
                                appState.permissionManager.request(.screenRecording)
                            }
                        }
                    }
                }

                HStack(spacing: 14) {
                    OmniCard {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Image(systemName: "camera.viewfinder")
                                    .font(.system(size: 24))
                                    .foregroundStyle(.pink)
                                Spacer()
                                ShortcutBadge(text: appState.hotkeyManager.displayLabel(for: .screenshotInteractive))
                            }
                            Text(appState.t("区域截图与标注", "Area Capture & Annotate"))
                                .font(.headline)
                            Text(appState.t("框选屏幕区域后，支持 8 种标注工具与粗细调节、直接复制 (↩)、保存为 PNG (⌘S)、桌面贴图置顶 (P) 或触发 OCR (O)。", "Capture a region with 8 annotation tools, Copy (↩), Save PNG (⌘S), Pin (P), or OCR (O)."))
                                .font(.system(size: 12.5))
                                .foregroundStyle(.secondary)
                            HStack(spacing: 8) {
                                OmniActionButton(title: appState.t("立即截图", "Capture"), systemImage: "camera", role: .primary) {
                                    appState.triggerScreenshot(mode: .interactive)
                                }

                                OmniActionButton(title: appState.t("延时 3 秒", "3s Delay"), role: .secondary) {
                                    appState.triggerScreenshot(mode: .interactive, delaySeconds: 3)
                                }

                                OmniActionButton(title: appState.t("5 秒", "5s"), role: .secondary) {
                                    appState.triggerScreenshot(mode: .interactive, delaySeconds: 5)
                                }

                                OmniActionButton(title: appState.t("长截图", "Long Capture"), systemImage: "rectangle.expand.vertical", role: .secondary) {
                                    appState.triggerScrollingScreenshot()
                                }
                            }
                        }
                    }

                    OmniCard {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Image(systemName: "text.viewfinder")
                                    .font(.system(size: 24))
                                    .foregroundStyle(.blue)
                                Spacer()
                                ShortcutBadge(text: appState.hotkeyManager.displayLabel(for: .screenshotOCR))
                            }
                            Text(appState.t("极速 OCR 识字", "Instant OCR"))
                                .font(.headline)
                            Text(appState.t("框选后立即调用 Apple Vision 本地引擎识别简体中文、繁体中文与英文，自动复制并弹出可编辑文本窗。", "Recognize Chinese & English locally via Apple Vision, auto-copy, and open an editable popup."))
                                .font(.system(size: 12.5))
                                .foregroundStyle(.secondary)
                            OmniActionButton(title: appState.t("框选并识字", "Capture & OCR"), systemImage: "doc.text.viewfinder", role: .primary) {
                                appState.triggerScreenshot(mode: .ocrOnly)
                            }
                        }
                    }
                }

                OmniCard {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(OmniL10n.loc("贴图交互说明 (Snipaste 风格)"))
                            .font(.system(size: 13.5, weight: .semibold))
                        VStack(alignment: .leading, spacing: 6) {
                            Text(OmniL10n.loc("• 在悬浮贴图任意位置按住鼠标左键即可顺滑拖拽移动"))
                            Text(OmniL10n.loc("• 鼠标滚轮直接缩放贴图尺寸 (25%~300%)，右键菜单可调 100%/75%/50% 透明度与保存 PNG"))
                            Text(OmniL10n.loc("• 双击贴图、按 Esc 或 ⌘W 即可快速销毁"))
                        }
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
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

struct ColorPickerView: View {
    @Bindable var appState: AppState
    @State private var selectedRecordID: UUID? = nil
    @State private var showClearHistoryConfirm = false

    private var activeRecord: PickedColorRecord? {
        appState.colorPickerService.history.first(where: { $0.id == selectedRecordID }) ?? appState.colorPickerService.history.first
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if !appState.permissionManager.hasScreenRecording {
                    OmniCard(padding: 12, highlightBorder: .orange.opacity(0.45)) {
                        HStack(spacing: 10) {
                            Image(systemName: "eyedropper.halffull")
                                .font(.title3)
                                .foregroundStyle(.orange)
                            Text(OmniL10n.loc("屏幕取色放大镜需要「屏幕录制」权限以读取桌面像素"))
                                .font(.system(size: 12.5, weight: .medium))
                            Spacer()
                            OmniActionButton(title: OmniL10n.loc("前往授权"), systemImage: "shield", role: .primary, height: 26) {
                                appState.permissionManager.request(.screenRecording)
                            }
                        }
                    }
                }

                HStack {
                    OmniSegmentedControl(
                        options: ColorCopyFormat.allCases.map { ($0, $0.rawValue) },
                        selection: Bindable(appState.colorPickerService).preferredFormat
                    )
                    Spacer()

                    OmniActionButton(title: OmniL10n.locf("取色 (%@)", "\(appState.hotkeyManager.displayLabel(for: .colorPicker))"), systemImage: "eyedropper.halffull", role: .primary, tint: .purple) {
                        appState.triggerColorPicker()
                    }
                }

                if appState.colorPickerService.history.isEmpty {
                    OmniCard {
                        VStack(spacing: 10) {
                            Image(systemName: "eyedropper")
                                .font(.system(size: 32))
                                .foregroundStyle(.secondary)
                            Text(OmniL10n.loc("还没有取色记录"))
                                .font(.headline)
                            Text(OmniL10n.locf("点击右上角按钮或按下 %@ 从屏幕任意位置拾取颜色", "\(appState.hotkeyManager.displayLabel(for: .colorPicker))"))
                                .font(.system(size: 12.5))
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 28)
                    }
                } else {
                    if let latest = activeRecord {
                        OmniCard {
                            HStack(spacing: 16) {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(Color(nsColor: latest.nsColor))
                                    .frame(width: 96, height: 96)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 12)
                                            .strokeBorder(Color.primary.opacity(0.15), lineWidth: 1)
                                    )

                                VStack(alignment: .leading, spacing: 8) {
                                    Text(OmniL10n.locf("当前选中 %@", "\(latest.hexString)"))
                                        .font(.system(size: 16, weight: .semibold, design: .monospaced))

                                    FlowLayout(spacing: 8) {
                                        CopyActionButton(title: latest.hexString, valueToCopy: latest.hexString)
                                        CopyActionButton(title: latest.rgbString, valueToCopy: latest.rgbString)
                                        CopyActionButton(title: latest.hslString, valueToCopy: latest.hslString)
                                        CopyActionButton(title: "SwiftUI", valueToCopy: latest.swiftUIString)
                                        OmniActionButton(title: OmniL10n.loc("打开色阶实验室"), systemImage: "swatchpalette", role: .secondary, height: 26) {
                                            appState.openStandaloneTool(.devColorLab, initialInput: latest.hexString)
                                        }
                                    }

                                    HStack(spacing: 14) {
                                        Text(String(format: OmniL10n.loc("白底对比度: %.2f:1"), latest.contrastAgainstWhite))
                                        Text(String(format: OmniL10n.loc("黑底对比度: %.2f:1"), latest.contrastAgainstBlack))
                                    }
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                                }
                                Spacer()
                            }
                        }
                    }

                    HStack {
                        Text(OmniL10n.locf("历史色板 (%@)", "\(appState.colorPickerService.history.count)"))
                            .font(.system(size: 13.5, weight: .semibold))
                        Spacer()
                        Button(OmniL10n.loc("清空历史"), role: .destructive) {
                            showClearHistoryConfirm = true
                        }
                        .buttonStyle(.plain)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                    }

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 150, maximum: 190), spacing: 10)], spacing: 10) {
                        ForEach(appState.colorPickerService.history) { record in
                            let isSelected = activeRecord?.id == record.id
                            OmniCard(padding: 10, highlightBorder: isSelected ? Color.accentColor : nil) {
                                VStack(alignment: .leading, spacing: 8) {
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(Color(nsColor: record.nsColor))
                                        .frame(height: 54)
                                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.primary.opacity(0.1), lineWidth: 1))

                                    HStack(spacing: 6) {
                                        Text(record.hexString)
                                            .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                                        Spacer()
                                        Button {
                                            appState.openStandaloneTool(.devColorLab, initialInput: record.hexString)
                                        } label: {
                                            Image(systemName: "swatchpalette")
                                                .font(.system(size: 11.5))
                                                .foregroundStyle(.secondary)
                                        }
                                        .buttonStyle(.plain)
                                        .help(OmniL10n.loc("打开色阶实验室"))
                                        Button {
                                            let val = appState.colorPickerService.formattedString(for: record, format: appState.colorPickerService.preferredFormat)
                                            appState.clipboardService.copyPlainText(val, toastMessage: OmniL10n.locf("已复制 %@", "\(val)"))
                                        } label: {
                                            Image(systemName: "doc.on.doc")
                                                .font(.system(size: 12))
                                        }
                                        .buttonStyle(.plain)
                                    }
                                }
                                .contentShape(Rectangle())
                                .onTapGesture {
                                    selectedRecordID = record.id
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
        .alert(OmniL10n.loc("确认清空所有取色历史？"), isPresented: $showClearHistoryConfirm) {
            Button(OmniL10n.loc("取消"), role: .cancel) {}
            Button(OmniL10n.loc("清空历史"), role: .destructive) {
                appState.colorPickerService.clearHistory()
            }
        } message: {
            Text(OmniL10n.loc("历史采样色卡将全部清除。"))
        }
    }
}

struct KeepAwakeView: View {
    let appState: AppState

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                OmniCard(padding: 18) {
                    HStack(spacing: 20) {
                        ZStack {
                            Circle()
                                .fill(appState.keepAwake.isActive ? Color.orange.opacity(0.18) : Color.primary.opacity(0.06))
                                .frame(width: 72, height: 72)
                            Image(systemName: appState.keepAwake.isActive ? "cup.and.saucer.fill" : "moon.zzz")
                                .font(.system(size: 30))
                                .foregroundStyle(appState.keepAwake.isActive ? .orange : .secondary)
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Text(appState.keepAwake.isActive ? OmniL10n.loc("系统防休眠运行中") : OmniL10n.loc("防休眠当前未开启"))
                                .font(.system(size: 18, weight: .semibold))
                            if appState.keepAwake.isActive {
                                if let rem = appState.keepAwake.remainingSeconds {
                                    Text(OmniL10n.locf("剩余倒计时：%@", "\(SystemMetricsFormatter.formatCountdown(rem))"))
                                        .font(.system(size: 14, weight: .medium))
                                        .foregroundStyle(.orange)
                                        .monospacedDigit()
                                } else {
                                    Text(OmniL10n.loc("模式：一直开启，直到手动关闭或退出 OmniKit"))
                                        .font(.system(size: 13))
                                        .foregroundStyle(.secondary)
                                }
                            } else {
                                Text(OmniL10n.loc("点击下方任意预设时长即可立即唤醒保持"))
                                    .font(.system(size: 13))
                                    .foregroundStyle(.secondary)
                            }
                        }

                        Spacer()

                        if appState.keepAwake.isActive {
                            OmniActionButton(title: OmniL10n.loc("停止防休眠"), systemImage: "stop.circle", role: .destructive) {
                                appState.keepAwake.deactivate(showToast: true)
                            }
                        }
                    }
                }

                OmniCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(OmniL10n.loc("选择持续时长"))
                            .font(.system(size: 13.5, weight: .semibold))
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 130, maximum: 180), spacing: 10)], spacing: 10) {
                            ForEach(KeepAwakeService.DurationPreset.allCases) { preset in
                                let isCurrent = appState.keepAwake.isActive && appState.keepAwake.activePreset == preset
                                Button {
                                    appState.keepAwake.activate(preset: preset, showToast: true)
                                } label: {
                                    HStack {
                                        Image(systemName: preset == .indefinite ? "infinity" : "timer")
                                        Text(preset.title)
                                            .font(.system(size: 13, weight: .medium))
                                    }
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                                    .background(
                                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                                            .fill(isCurrent ? Color.orange.opacity(0.22) : Color.primary.opacity(0.05))
                                    )
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                                            .strokeBorder(isCurrent ? Color.orange : Color.clear, lineWidth: 1.2)
                                    )
                                }
                                .buttonStyle(.plain)
                            }
                        }

                        if appState.metrics.hasBattery {
                            Divider().opacity(0.4)
                            Toggle(
                                OmniL10n.loc("低电量保护：未插电且电量低于 20% 时自动关闭防休眠"),
                                isOn: Bindable(appState.keepAwake).autoDisableOnLowBattery
                            )
                            .font(.system(size: 12.5))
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
