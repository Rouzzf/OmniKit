import ImageIO
import OmniKitCore
import SwiftUI

struct ScreenshotHubView: View {
    let appState: AppState
    @State private var showClearHistoryConfirm = false
    @State private var pendingDeleteHistoryEntry: ScreenshotHistoryEntry? = nil
    @State private var historyThumbnails: [UUID: NSImage] = [:]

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
                                if let shortcut = appState.hotkeyManager.activeDisplayLabel(for: .screenshotInteractive) {
                                    ShortcutBadge(text: shortcut)
                                }
                            }
                            Text(appState.t("区域截图与标注", "Area Capture & Annotate"))
                                .font(.headline)
                            Text(appState.t("框选屏幕区域后，支持 8 种标注工具与粗细调节、直接复制 (↩)、保存为 PNG (⌘S)、桌面贴图置顶 (P)、长截图 (L) 或触发 OCR (O)。", "Capture a region with 8 annotation tools, Copy (↩), Save PNG (⌘S), Pin (P), Long Capture (L), or OCR (O)."))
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
                                if let shortcut = appState.hotkeyManager.activeDisplayLabel(for: .screenshotOCR) {
                                    ShortcutBadge(text: shortcut)
                                }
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
                        HStack {
                            Text(OmniL10n.loc("贴图交互说明 (Snipaste 风格)"))
                                .font(.system(size: 13.5, weight: .semibold))
                            Spacer()
                            if appState.screenshotService.hasClickThroughPins {
                                OmniActionButton(title: OmniL10n.loc("恢复所有穿透贴图"), systemImage: "cursorarrow", role: .primary, height: 24) {
                                    appState.screenshotService.disableAllPinClickThrough()
                                }
                            }
                        }
                        VStack(alignment: .leading, spacing: 6) {
                            Text(OmniL10n.loc("• 在悬浮贴图任意位置按住鼠标左键即可顺滑拖拽移动"))
                            Text(OmniL10n.loc("• 鼠标滚轮直接缩放贴图尺寸 (25%~300%)，右键菜单可调透明度、水平翻转与保存 PNG"))
                            Text(OmniL10n.loc("• 支持开启「鼠标穿透 (叠图对比)」，穿透期间点击右上角恢复浮条即可还原"))
                            Text(OmniL10n.loc("• 双击贴图切换 100% 原始大小，按 Esc 或 ⌘W 即可快速销毁"))
                        }
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                    }
                }

                // Lossless Screenshot History Card
                OmniCard {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text(OmniL10n.loc("最近截图历史 (无损二次编辑)"))
                                .font(.system(size: 13.5, weight: .semibold))
                            OmniBadge(text: "\(appState.screenshotService.historyEntries.count)/20", color: .pink)
                            Spacer()
                            if !appState.screenshotService.historyEntries.isEmpty {
                                OmniActionButton(title: OmniL10n.loc("清空"), systemImage: "trash", role: .destructive, height: 24) {
                                    showClearHistoryConfirm = true
                                }
                            }
                        }
                        if appState.screenshotService.historyEntries.isEmpty {
                            Text(OmniL10n.loc("暂无历史截图。完成区域截图或长截图后将自动保留原图，方便随时重开美化、贴图或识字。"))
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                                .padding(.vertical, 6)
                        } else {
                            LazyVStack(spacing: 8) {
                                ForEach(appState.screenshotService.historyEntries) { entry in
                                    HStack(spacing: 10) {
                                        Group {
                                            if let thumb = historyThumbnails[entry.id] {
                                                Image(nsImage: thumb)
                                                    .resizable()
                                                    .aspectRatio(contentMode: .fill)
                                            } else {
                                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                    .fill(Color.primary.opacity(0.06))
                                                    .overlay(
                                                        Image(systemName: "photo")
                                                            .font(.system(size: 14))
                                                            .foregroundStyle(.tertiary)
                                                    )
                                            }
                                        }
                                        .frame(width: 64, height: 42)
                                        .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                                        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5))
                                        .task(id: entry.id) {
                                            if historyThumbnails[entry.id] != nil { return }
                                            guard let url = appState.screenshotService.historyStore.imageURL(for: entry) else { return }
                                            let img = await Task.detached(priority: .utility) { () -> CGImage? in
                                                guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
                                                let opts: [CFString: Any] = [
                                                    kCGImageSourceCreateThumbnailFromImageAlways: true,
                                                    kCGImageSourceThumbnailMaxPixelSize: 128,
                                                    kCGImageSourceCreateThumbnailWithTransform: true
                                                ]
                                                return CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary)
                                            }.value
                                            if let img {
                                                historyThumbnails[entry.id] = NSImage(cgImage: img, size: NSSize(width: img.width, height: img.height))
                                            }
                                        }
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(entry.label)
                                                .font(.system(size: 12.5, weight: .semibold))
                                                .lineLimit(1)
                                            HStack(spacing: 6) {
                                                Text("\(entry.width) × \(entry.height) px")
                                                    .font(.system(size: 10.5, design: .monospaced))
                                                    .foregroundStyle(.secondary)
                                                Text(entry.createdAt, style: .relative)
                                                    .font(.system(size: 10.5))
                                                    .foregroundStyle(.tertiary)
                                            }
                                        }
                                        Spacer()
                                        OmniActionButton(title: OmniL10n.loc("美化"), systemImage: "photo.artframe", role: .secondary, height: 24) {
                                            appState.screenshotService.reopenHistoryEntryForBeautify(entry)
                                        }
                                        OmniActionButton(title: OmniL10n.loc("贴图"), systemImage: "pin.fill", role: .secondary, height: 24) {
                                            appState.screenshotService.pinHistoryEntry(entry)
                                        }
                                        OmniActionButton(title: "OCR", systemImage: "text.viewfinder", role: .secondary, height: 24) {
                                            appState.screenshotService.ocrHistoryEntry(entry)
                                        }
                                        OmniActionButton(title: OmniL10n.loc("复制"), systemImage: "doc.on.doc", role: .secondary, height: 24) {
                                            appState.screenshotService.copyHistoryEntry(entry)
                                        }
                                        Button {
                                            pendingDeleteHistoryEntry = entry
                                        } label: {
                                            Image(systemName: "trash")
                                                .font(.system(size: 11))
                                                .foregroundStyle(.secondary)
                                                .frame(width: 24, height: 24)
                                                .contentShape(Rectangle())
                                        }
                                        .buttonStyle(.plain)
                                        .help(OmniL10n.loc("删除"))
                                    }
                                    .padding(8)
                                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.035)))
                                }
                            }
                        }
                    }
                }
            }
            .padding(16)
        }
        .alert(OmniL10n.loc("确认清空截图历史？"), isPresented: $showClearHistoryConfirm) {
            Button(OmniL10n.loc("取消"), role: .cancel) {}
            Button(OmniL10n.loc("清空"), role: .destructive) {
                historyThumbnails.removeAll()
                appState.screenshotService.clearHistory()
            }
        } message: {
            Text(OmniL10n.loc("将永久删除本地保留的最多 20 张原图快照。"))
        }
        .alert(
            OmniL10n.loc("确认删除此截图？"),
            isPresented: Binding(
                get: { pendingDeleteHistoryEntry != nil },
                set: { if !$0 { pendingDeleteHistoryEntry = nil } }
            ),
            presenting: pendingDeleteHistoryEntry
        ) { entry in
            Button(OmniL10n.loc("取消"), role: .cancel) { pendingDeleteHistoryEntry = nil }
            Button(OmniL10n.loc("删除"), role: .destructive) {
                historyThumbnails.removeValue(forKey: entry.id)
                appState.screenshotService.deleteHistoryEntry(id: entry.id)
                pendingDeleteHistoryEntry = nil
            }
        } message: { entry in
            Text(entry.label)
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
                HStack {
                    OmniSegmentedControl(
                        options: ColorCopyFormat.allCases.map { ($0, $0.rawValue) },
                        selection: Bindable(appState.colorPickerService).preferredFormat
                    )
                    Spacer()

                    let colorBtnTitle = appState.hotkeyManager.activeDisplayLabel(for: .colorPicker).map {
                        OmniL10n.locf("取色 (%@)", "\($0)")
                    } ?? OmniL10n.loc("取色")
                    OmniActionButton(title: colorBtnTitle, systemImage: "eyedropper.halffull", role: .primary, tint: .purple) {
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
                            if let shortcut = appState.hotkeyManager.activeDisplayLabel(for: .colorPicker) {
                                Text(OmniL10n.locf("点击右上角按钮或按下 %@ 从屏幕任意位置拾取颜色", "\(shortcut)"))
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(.secondary)
                            } else {
                                Text(OmniL10n.loc("点击右上角按钮从屏幕任意位置拾取颜色"))
                                    .font(.system(size: 12.5))
                                    .foregroundStyle(.secondary)
                            }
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
