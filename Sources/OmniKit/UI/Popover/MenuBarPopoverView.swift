import AppKit
import Charts
import OmniKitCore
import SwiftUI
import UniformTypeIdentifiers

struct MenuBarPopoverView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Namespace private var drawerTabNS
    let appState: AppState
    @State private var drawerTab = 0 // 0: CPU, 1: 内存, 2: 流量, 3: 端口, 4: 剪贴板

    private var availableDrawerTabs: [Int] {
        var tabs: [Int] = []
        if appState.isEnabled(.systemMonitor) {
            tabs.append(0)
            tabs.append(1)
        }
        if appState.isEnabled(.trafficMonitor) {
            tabs.append(2)
        }
        if appState.isEnabled(.portManager) {
            tabs.append(3)
        }
        if appState.isEnabled(.clipboard) {
            tabs.append(4)
        }
        return tabs
    }

    var body: some View {
        VStack(spacing: 9) {
            headerBar

            if hasActiveLiveStatus {
                liveActivityStrip
            }

            spotlightTriggerBar

            ViewThatFits(in: .vertical) {
                middlePopoverContent
                ScrollView(.vertical, showsIndicators: false) {
                    middlePopoverContent
                }
                .frame(maxHeight: 500)
            }

            footerBar
        }
        .padding(14)
        .frame(width: 428)
        .fixedSize(horizontal: false, vertical: true)
        .background(
            reduceTransparency
                ? OmniPalette.windowBackground(colorScheme)
                : OmniPalette.windowBackground(colorScheme).opacity(colorScheme == .dark ? 0.84 : 0.88)
        )
        .preferredColorScheme(appState.appearanceMode.colorScheme)
        .environment(\.omniLanguage, appState.appLanguage)
        .onAppear {
            if let first = availableDrawerTabs.first, !availableDrawerTabs.contains(drawerTab) {
                drawerTab = first
            }
        }
        .onChange(of: availableDrawerTabs) { _, nextTabs in
            if let first = nextTabs.first, !nextTabs.contains(drawerTab) {
                drawerTab = first
            }
        }
    }

    @ViewBuilder
    private var middlePopoverContent: some View {
        VStack(spacing: 9) {
            if appState.isEnabled(.trafficMonitor) || appState.isEnabled(.systemMonitor) {
                networkIdentityCard
            }

            if appState.isEnabled(.systemMonitor) {
                heroTelemetryCard
            }

            quickActionsGrid

            if !availableDrawerTabs.isEmpty {
                bottomDrawerCard
            }
        }
    }

    private var hasActiveLiveStatus: Bool {
        appState.screenRecorderService.isRecording
            || appState.regionWatchTranslateService.isActive
            || appState.packetCaptureService.isRunning
            || appState.tunnelService.activeTunnelCount > 0
            || appState.focusModeService.isActive
            || (appState.isEnabled(.privacyGuard) && (appState.privacyGuardService.isMicActive || appState.privacyGuardService.isCameraActive))
            || (appState.isEnabled(.focusTimer) && (appState.focusTimerService.isRunning || appState.focusTimerService.isPaused))
    }

    private var liveActivityStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                if appState.screenRecorderService.isRecording {
                    Button {
                        appState.screenRecorderService.stopRecording()
                    } label: {
                        HStack(spacing: 4) {
                            Circle().fill(Color.red).frame(width: 6, height: 6)
                            Text(appState.t("停止录屏", "Stop Rec"))
                                .font(.system(size: 11, weight: .semibold))
                        }
                        .padding(.horizontal, 8)
                        .frame(height: 22)
                        .background(Capsule().fill(Color.red.opacity(0.20)))
                        .foregroundStyle(.red)
                    }
                    .buttonStyle(.plain)
                }
                if appState.regionWatchTranslateService.isActive {
                    Button {
                        appState.regionWatchTranslateService.stop()
                    } label: {
                        OmniBadge(text: OmniL10n.loc("停止区域翻译"), color: .green, showDot: true)
                    }
                    .buttonStyle(.plain)
                }
                if appState.packetCaptureService.isRunning {
                    Button { appState.openStandaloneTool(.packetCapture) } label: {
                        OmniBadge(text: OmniL10n.loc("抓包中"), color: .green, showDot: true)
                    }
                    .buttonStyle(.plain)
                }
                if appState.tunnelService.activeTunnelCount > 0 {
                    Button { appState.openStandaloneTool(.tunnelManager) } label: {
                        OmniBadge(text: OmniL10n.locf("穿透 %@", "\(appState.tunnelService.activeTunnelCount)"), color: .cyan, showDot: true)
                    }
                    .buttonStyle(.plain)
                }
                if appState.focusModeService.isActive {
                    Button {
                        appState.toggleFocusMode()
                    } label: {
                        OmniBadge(text: OmniL10n.loc("退出专注模式"), color: .indigo, showDot: true)
                    }
                    .buttonStyle(.plain)
                }
                if appState.isEnabled(.privacyGuard),
                   (appState.privacyGuardService.isMicActive || appState.privacyGuardService.isCameraActive) {
                    Button { appState.openStandaloneTool(.privacyGuard) } label: {
                        OmniBadge(
                            text: appState.privacyGuardService.isCameraActive ? OmniL10n.loc("摄像头调用中") : OmniL10n.loc("麦克风调用中"),
                            color: appState.privacyGuardService.isCameraActive ? .red : .orange,
                            showDot: true
                        )
                    }
                    .buttonStyle(.plain)
                }
                if appState.isEnabled(.focusTimer),
                   (appState.focusTimerService.isRunning || appState.focusTimerService.isPaused) {
                    let isBreak = appState.focusTimerService.preset.isBreak
                    Button { appState.openStandaloneTool(.focusTimer) } label: {
                        OmniBadge(text: appState.focusTimerService.menuBarLabel, color: isBreak ? .green : Color(hex: "#F43F5E"), showDot: appState.focusTimerService.isRunning)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var headerBar: some View {
        HStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                    .fill(LinearGradient(colors: [Color(hex: "#3B82F6"), Color(hex: "#6366F1")], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 26, height: 26)
                Image(systemName: "square.grid.2x2.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.white)
            }

            VStack(alignment: .leading, spacing: 1) {
                Text("OmniKit")
                    .font(.system(size: 14, weight: .semibold))
                Text(OmniL10n.tr("macOS 开发者效率套件", "macOS Native Power Suite", lang: appState.appLanguage))
                    .font(OmniFont.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if appState.isEnabled(.aiAssistant) {
                Button {
                    appState.openAIAssistant(openSetup: !appState.isAIReady)
                } label: {
                    ZStack(alignment: .topTrailing) {
                        HStack(spacing: 4) {
                            Image(systemName: "sparkles")
                                .font(.system(size: 11.5, weight: .semibold))
                            Text("AI")
                                .font(.system(size: 11.5, weight: .semibold))
                        }
                        .padding(.horizontal, 8)
                        .frame(height: 26)
                        .background(Capsule().fill(Color.purple.opacity(appState.isAIReady ? 0.18 : 0.12)))
                        .foregroundStyle(.purple)

                        if !appState.isAIReady {
                            Circle()
                                .fill(Color.orange)
                                .frame(width: 6.5, height: 6.5)
                                .offset(x: 1, y: -1)
                        }
                    }
                }
                .buttonStyle(OmniInteractiveButtonStyle())
                .help(appState.isAIReady
                    ? (appState.hotkeyManager.activeDisplayLabel(for: .aiAssistant).map { "\(OmniL10n.loc("打开 AI 工作台")) (\($0))" } ?? OmniL10n.loc("打开 AI 工作台"))
                    : OmniL10n.loc("点击 30 秒配置 AI 智能助手"))
            }

            if appState.isEnabled(.keepAwake) {
                Button {
                    appState.keepAwake.toggle(preset: .hour1)
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: appState.keepAwake.isActive ? "cup.and.saucer.fill" : "cup.and.saucer")
                            .font(.system(size: 11))
                        if let rem = appState.keepAwake.remainingSeconds {
                            Text(SystemMetricsFormatter.formatCountdown(rem))
                                .font(.system(size: 11, weight: .semibold))
                                .monospacedDigit()
                        } else if appState.keepAwake.isActive {
                            Text(OmniL10n.loc("防休眠"))
                                .font(.system(size: 11, weight: .semibold))
                        }
                    }
                    .padding(.horizontal, 8.5)
                    .frame(height: 26)
                    .background(
                        Capsule()
                            .fill(appState.keepAwake.isActive ? Color.orange.opacity(0.20) : Color.primary.opacity(0.06))
                    )
                    .foregroundStyle(appState.keepAwake.isActive ? .orange : .secondary)
                }
                .buttonStyle(OmniInteractiveButtonStyle())
                .help(OmniL10n.loc("点击开启/关闭防休眠"))
            }

            Button {
                appState.toggleFocusMode()
            } label: {
                Image(systemName: appState.focusModeService.isActive ? "moon.stars.fill" : "moon.stars")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(appState.focusModeService.isActive ? Color.indigo : Color.secondary)
                    .frame(width: 26, height: 26)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(appState.focusModeService.isActive ? Color.indigo.opacity(0.18) : Color.primary.opacity(0.06))
                    )
            }
            .buttonStyle(OmniInteractiveButtonStyle())
            .help(appState.focusModeService.isActive ? OmniL10n.loc("退出专注模式") : OmniL10n.loc("进入专注模式"))

            Button {
                appState.openSettings(tab: 0)
            } label: {
                Image(systemName: "gearshape.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .frame(width: 26, height: 26)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.primary.opacity(0.06)))
            }
            .buttonStyle(OmniInteractiveButtonStyle())
            .help(OmniL10n.loc("设置 (⌘,)"))

            Button {
                confirmQuitIfNeeded()
            } label: {
                Image(systemName: "power")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 26, height: 26)
                    .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.primary.opacity(0.06)))
            }
            .buttonStyle(OmniInteractiveButtonStyle())
            .help(OmniL10n.loc("退出 OmniKit (⌘Q)"))
        }
    }

    private func confirmQuitIfNeeded() {
        let hasLiveTask = appState.screenRecorderService.isRecording
            || appState.packetCaptureService.isRunning
            || appState.tunnelService.activeTunnelCount > 0
            || appState.lanShareService.isRunning
            || appState.regionWatchTranslateService.isActive
        guard hasLiveTask else {
            NSApp.terminate(nil)
            return
        }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = OmniL10n.loc("当前有进行中的录屏、抓包、穿透或快传任务，确定退出 OmniKit？")
        alert.addButton(withTitle: OmniL10n.loc("退出"))
        alert.addButton(withTitle: OmniL10n.loc("取消"))
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn {
            NSApp.terminate(nil)
        }
    }

    private var spotlightTriggerBar: some View {
        Button {
            appState.onToggleCommandPalette?()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.secondary)
                Text(OmniL10n.tr("搜索应用 / 文件 / 工具 / :端口 / ? 问 AI…", "Search apps, files, :port, ? Ask AI…", lang: appState.appLanguage))
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer()
                if let shortcut = appState.hotkeyManager.activeDisplayLabel(for: .commandPalette) {
                    ShortcutBadge(text: shortcut)
                }
            }
            .padding(.horizontal, 10)
            .frame(height: 32)
            .background(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(Color.primary.opacity(colorScheme == .dark ? 0.065 : 0.045))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.75)
            )
        }
        .buttonStyle(OmniInteractiveButtonStyle())
    }

    private var networkIdentityCard: some View {
        PopoverSectionCard(padding: 9) {
            VStack(alignment: .leading, spacing: 5.5) {
                // Row 1: Intranet / Tunnel / Gateway
                HStack(spacing: 6) {
                    OmniBadge(text: appState.t("内网", "LAN"), color: .cyan)

                    Button {
                        appState.clipboardService.copyPlainText(
                            appState.metrics.localIPAddress,
                            toastMessage: OmniL10n.locf("已复制内网 IP %@", "\(appState.metrics.localIPAddress)")
                        )
                    } label: {
                        let ifaceSuffix = appState.metrics.primaryInterface != "—" ? " (\(appState.metrics.primaryInterface))" : ""
                        Text("\(appState.metrics.localIPAddress)\(ifaceSuffix)")
                            .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)
                    }
                    .buttonStyle(.plain)
                    .help(OmniL10n.loc("点击复制本机内网 IP"))

                    Spacer(minLength: 4)

                    if appState.metrics.vpnIPAddress == nil, let gw = appState.trafficService.gatewayIP, !gw.isEmpty {
                        Button {
                            appState.clipboardService.copyPlainText(gw, toastMessage: OmniL10n.locf("已复制默认网关 %@", "\(gw)"))
                        } label: {
                            Text(OmniL10n.locf("网关 %@", "\(gw)"))
                                .font(.system(size: 10.5, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                        .buttonStyle(.plain)
                        .help(OmniL10n.loc("点击复制默认网关"))
                    }
                }

                if let vpnIP = appState.metrics.vpnIPAddress {
                    HStack(spacing: 6) {
                        Button {
                            appState.clipboardService.copyPlainText(vpnIP, toastMessage: OmniL10n.locf("已复制隧道 IP %@", "\(vpnIP)"))
                        } label: {
                            Text("TUN \(vpnIP)")
                                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1.5)
                                .background(Capsule().fill(Color.purple.opacity(0.16)))
                                .foregroundStyle(.purple)
                                .lineLimit(1)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                        .buttonStyle(.plain)
                        .help(OmniL10n.locf("点击复制虚拟隧道 IP (%@)", "\(appState.metrics.vpnInterface ?? "utun")"))

                        Spacer(minLength: 6)

                        if let gw = appState.trafficService.gatewayIP, !gw.isEmpty {
                            Button {
                                appState.clipboardService.copyPlainText(gw, toastMessage: OmniL10n.locf("已复制默认网关 %@", "\(gw)"))
                            } label: {
                                Text(OmniL10n.locf("网关 %@", "\(gw)"))
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                            }
                            .buttonStyle(.plain)
                            .help(OmniL10n.loc("点击复制默认网关"))
                        }
                    }
                }

                Divider().opacity(0.35)

                // Row 2: Public Exit IP + Full Chinese Geo + Refresh
                HStack(spacing: 6) {
                    OmniBadge(text: appState.t("出口", "Exit"), color: .green)

                    if let ip = appState.trafficService.publicIPInfo {
                        Button {
                            appState.clipboardService.copyPlainText(ip.ip, toastMessage: OmniL10n.locf("已复制公网 IP %@", "\(ip.ip)"))
                        } label: {
                            HStack(spacing: 5) {
                                Text("\(ip.flagEmoji) \(ip.ip)")
                                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                Text(ip.compactGeoSummary)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                            }
                        }
                        .buttonStyle(.plain)
                        .help(OmniL10n.locf("点击复制公网 IP %@（%@）", "\(ip.ip)", "\(ip.compactGeoSummary)"))

                        Spacer(minLength: 4)

                        if ip.latencyMs > 0 {
                            Text("\(ip.latencyMs)ms")
                                .font(.system(size: 10, weight: .medium, design: .monospaced))
                                .foregroundStyle(ip.latencyMs < 180 ? .green : .orange)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                    } else {
                        Button {
                            Task { await appState.trafficService.refreshPublicIP() }
                        } label: {
                            Text(appState.trafficService.isFetchingPublicIP ? OmniL10n.loc("正在定位公网出口 IP 与归属地…") : OmniL10n.loc("点击查询公网 IP 与归属地"))
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        Spacer()
                    }

                    Button {
                        Task { await appState.trafficService.refreshPublicIP() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help(OmniL10n.loc("刷新公网与内网地址"))
                }

                // Row 3: Domestic Direct Exit IP + Geo (when distinct from proxy/global exit)
                if let dom = appState.trafficService.domesticIPInfo, dom.ip != appState.trafficService.publicIPInfo?.ip {
                    Divider().opacity(0.35)

                    HStack(spacing: 6) {
                        OmniBadge(text: appState.t("直连", "Direct"), color: .blue)

                        Button {
                            appState.clipboardService.copyPlainText(dom.ip, toastMessage: OmniL10n.locf("已复制直连 IP %@", "\(dom.ip)"))
                        } label: {
                            HStack(spacing: 5) {
                                Text("\(dom.flagEmoji) \(dom.ip)")
                                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                    .foregroundStyle(.primary)
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                                Text(dom.compactGeoSummary)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                            }
                        }
                        .buttonStyle(.plain)
                        .help(OmniL10n.locf("点击复制直连出口 IP %@（%@）", "\(dom.ip)", "\(dom.compactGeoSummary)"))

                        Spacer(minLength: 4)

                        if dom.latencyMs > 0 {
                            Text("\(dom.latencyMs)ms")
                                .font(.system(size: 10, weight: .medium, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: true, vertical: false)
                        }
                    }
                }
            }
        }
    }

    private var sparklinePoints: [MetricPoint] {
        if appState.metricHistory.count >= 2 {
            return appState.metricHistory
        }
        if let only = appState.metricHistory.first {
            let prior = MetricPoint(
                timestamp: only.timestamp.addingTimeInterval(-1.5),
                cpuPercent: only.cpuPercent,
                gpuPercent: only.gpuPercent,
                memoryPercent: only.memoryPercent,
                downloadBps: only.downloadBps,
                uploadBps: only.uploadBps,
                diskReadBps: only.diskReadBps,
                diskWriteBps: only.diskWriteBps
            )
            return [prior, only]
        }
        let now = Date()
        return [
            MetricPoint(timestamp: now.addingTimeInterval(-1.5), cpuPercent: 0, gpuPercent: 0, memoryPercent: 0, downloadBps: 0, uploadBps: 0, diskReadBps: 0, diskWriteBps: 0),
            MetricPoint(timestamp: now, cpuPercent: 0, gpuPercent: 0, memoryPercent: 0, downloadBps: 0, uploadBps: 0, diskReadBps: 0, diskWriteBps: 0)
        ]
    }

    private var heroTelemetryCard: some View {
        Button {
            appState.openStandaloneTool(.systemMonitor)
        } label: {
            PopoverSectionCard(padding: 11) {
                VStack(spacing: 8) {
                    HStack(spacing: 10) {
                        miniRingMetric(
                            title: "CPU",
                            progress: appState.metrics.cpuTotal,
                            value: SystemMetricsFormatter.formatPercent(appState.metrics.cpuTotal),
                            sub: String(format: "GPU %.0f%%", appState.metrics.gpuUtilizationPercent),
                            tint: .blue
                        )

                        Divider().frame(height: 32)

                        miniRingMetric(
                            title: appState.t("内存", "RAM"),
                            progress: appState.metrics.memoryPressureRatio,
                            value: SystemMetricsFormatter.formatPercent(appState.metrics.memoryPressureRatio),
                            sub: SystemMetricsFormatter.formatBytes(appState.metrics.memoryUsedBytes),
                            tint: .purple
                        )

                        Divider().frame(height: 32)

                        VStack(alignment: .leading, spacing: 2.5) {
                            Text("↓ \(SystemMetricsFormatter.formatCompactRate(appState.metrics.netDownloadBps))  ↑ \(SystemMetricsFormatter.formatCompactRate(appState.metrics.netUploadBps))")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(.green)
                                .monospacedDigit()
                            Text("\(appState.t("磁盘", "Disk")) R \(SystemMetricsFormatter.formatCompactRate(appState.metrics.diskReadBps)) · W \(SystemMetricsFormatter.formatCompactRate(appState.metrics.diskWriteBps))")
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    Chart(sparklinePoints) { pt in
                        AreaMark(
                            x: .value("T", pt.timestamp),
                            y: .value("CPU", pt.cpuPercent)
                        )
                        .foregroundStyle(LinearGradient(colors: [Color.blue.opacity(0.24), Color.blue.opacity(0.01)], startPoint: .top, endPoint: .bottom))

                        LineMark(
                            x: .value("T", pt.timestamp),
                            y: .value("CPU", pt.cpuPercent)
                        )
                        .foregroundStyle(Color.blue)
                        .lineStyle(StrokeStyle(lineWidth: 1.4))
                    }
                    .chartXAxis(.hidden)
                    .chartYAxis(.hidden)
                    .chartYScale(domain: 0...100)
                    .frame(height: 20)
                }
            }
        }
        .buttonStyle(OmniInteractiveButtonStyle())
    }

    private func miniRingMetric(title: String, progress: Double, value: String, sub: String, tint: Color) -> some View {
        HStack(spacing: 7) {
            ZStack {
                Circle()
                    .stroke(Color.primary.opacity(0.08), lineWidth: 4)
                Circle()
                    .trim(from: 0, to: max(0, min(1, progress)))
                    .stroke(tint, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(OmniMotion.animation(OmniMotion.defaultSpring, reducedMotion: reduceMotion), value: progress)
            }
            .frame(width: 26, height: 26)

            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Text(title)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                    Text(value)
                        .font(.system(size: 12, weight: .bold))
                        .monospacedDigit()
                }
                Text(sub)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .lineLimit(1)
            }
        }
        .frame(width: 98, alignment: .leading)
    }

    private var quickActionsGrid: some View {
        let tiles = appState.popoverTileIDs
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
            ForEach(tiles) { tile in
                let isLive: Bool = {
                    switch tile {
                    case .packetCapture: return appState.packetCaptureService.isRunning
                    case .tunnelManager: return appState.tunnelService.activeTunnelCount > 0
                    default: return false
                    }
                }()
                PopoverBentoTile(
                    title: OmniL10n.tileTitle(tile, lang: appState.appLanguage),
                    icon: tile.sfSymbol,
                    shortcut: appState.shortcutLabel(for: tile),
                    color: Color(hex: tile.accentHex),
                    enabled: appState.isEnabled(tile.requiredModule),
                    isLive: isLive,
                    action: {
                        if !appState.isEnabled(tile.requiredModule) {
                            appState.setModule(tile.requiredModule, enabled: true)
                        }
                        appState.triggerPopoverTile(tile)
                    }
                )
            }
        }
    }

    private var bottomDrawerCard: some View {
        PopoverSectionCard(padding: 10) {
            VStack(spacing: 8) {
                HStack(spacing: 3) {
                    if appState.isEnabled(.systemMonitor) {
                        drawerTabPill("CPU", index: 0)
                        drawerTabPill(appState.t("内存", "RAM"), index: 1)
                    }
                    if appState.isEnabled(.trafficMonitor) {
                        drawerTabPill(appState.t("流量", "Traffic"), index: 2)
                    }
                    if appState.isEnabled(.portManager) {
                        drawerTabPill(appState.t("端口", "Ports"), index: 3)
                    }
                    if appState.isEnabled(.clipboard) {
                        drawerTabPill(appState.t("剪贴板", "Clips"), index: 4)
                    }
                    Spacer()
                    Button {
                        switch drawerTab {
                        case 0, 1: appState.openStandaloneTool(.systemMonitor)
                        case 2: appState.openStandaloneTool(.trafficMonitor)
                        case 3: appState.openStandaloneTool(.portManager)
                        default: appState.openStandaloneTool(.clipboard)
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Text(appState.t("详情", "Details"))
                            Image(systemName: "chevron.right")
                                .font(.system(size: 9, weight: .bold))
                        }
                        .font(.system(size: 11, weight: .semibold))
                        .padding(.horizontal, 8)
                        .frame(height: 22)
                        .background(
                            Capsule()
                                .fill(Color.primary.opacity(colorScheme == .dark ? 0.09 : 0.06))
                        )
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(colorScheme == .dark ? Color(hex: "#60A5FA") : Color(hex: "#2563EB"))
                }

                Divider().opacity(0.45)

                Group {
                    switch drawerTab {
                    case 0: topCPUList
                    case 1: topMemoryList
                    case 2: topTrafficList
                    case 3: portsDrawerList
                    default: clipboardDrawerList
                    }
                }
                .frame(height: 112)
            }
        }
    }

    private func drawerTabPill(_ title: String, index: Int) -> some View {
        let selected = drawerTab == index
        return Button {
            withAnimation(OmniMotion.animation(OmniMotion.snappy, reducedMotion: reduceMotion)) {
                drawerTab = index
            }
            OmniHaptics.alignment()
            if index == 2 {
                Task { await appState.trafficService.refreshProcessesAndConnections() }
            }
        } label: {
            Text(title)
                .font(.system(size: 11.5, weight: selected ? .semibold : .medium))
                .lineLimit(1)
                .minimumScaleFactor(0.80)
                .padding(.horizontal, 7)
                .frame(height: 24)
                .background {
                    if selected {
                        Capsule()
                            .fill(Color.accentColor)
                            .matchedGeometryEffect(id: "popoverDrawerPill", in: drawerTabNS)
                    }
                }
                .foregroundStyle(selected ? Color.white : Color.primary.opacity(0.74))
        }
        .buttonStyle(OmniInteractiveButtonStyle())
    }

    @ViewBuilder
    private var topCPUList: some View {
        if appState.topCPUProcesses.isEmpty {
            Text(OmniL10n.loc("正在采样进程 CPU…"))
                .font(.system(size: 12))
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            let trafficByPID = Dictionary(appState.trafficService.processes.map { ($0.pid, $0) }, uniquingKeysWith: { first, _ in first })
            VStack(spacing: 4) {
                ForEach(appState.topCPUProcesses.prefix(4)) { proc in
                    let trafficInfo = trafficByPID[proc.pid]
                    let netSub: String = {
                        if let t = trafficInfo, (t.downloadBps + t.uploadBps) > 10 {
                            return "PID \(proc.pid) · ↓\(SystemMetricsFormatter.formatCompactRate(t.downloadBps))"
                        } else if let t = trafficInfo, t.connectionCount > 0 {
                            return "PID \(proc.pid) · \(OmniL10n.locf("%@连接", "\(t.connectionCount)"))"
                        }
                        return "PID \(proc.pid) · \(OmniL10n.locf("%@线程", "\(proc.threadCount)"))"
                    }()
                    PopoverProcessRow(
                        pid: proc.pid,
                        name: proc.name,
                        subInfo: netSub,
                        metric: String(format: "%.1f%%", proc.cpuPercent),
                        metricColor: proc.cpuPercent > 50 ? Color(hex: "#F87171") : (colorScheme == .dark ? Color(hex: "#60A5FA") : Color(hex: "#2563EB")),
                        onInspect: { appState.openProcessInspector(pid: proc.pid) },
                        onKill: { appState.killAnyProcess(pid: proc.pid, name: proc.name, force: false) }
                    )
                }
                Spacer(minLength: 0)
            }
        }
    }

    @ViewBuilder
    private var topMemoryList: some View {
        if appState.topMemoryProcesses.isEmpty {
            Text(appState.t("正在采样进程内存…", "Sampling process memory…"))
                .font(.system(size: 12))
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(spacing: 4) {
                ForEach(appState.topMemoryProcesses.prefix(4)) { proc in
                    PopoverProcessRow(
                        pid: proc.pid,
                        name: proc.name,
                        subInfo: "PID \(proc.pid) · \(OmniL10n.locf("%@线程", "\(proc.threadCount)")) · \(proc.architecture == "Rosetta 2" ? "Rosetta" : appState.t("物理内存", "RAM"))",
                        metric: SystemMetricsFormatter.formatBytes(proc.memoryBytes),
                        metricColor: .purple,
                        onInspect: { appState.openProcessInspector(pid: proc.pid) },
                        onKill: { appState.killAnyProcess(pid: proc.pid, name: proc.name, force: false) }
                    )
                }
                Spacer(minLength: 0)
            }
        }
    }

    @ViewBuilder
    private var topTrafficList: some View {
        if appState.trafficService.processes.isEmpty {
            VStack(spacing: 6) {
                Text(OmniL10n.loc("正在获取进程流量…"))
                    .font(.system(size: 12))
                    .foregroundStyle(.tertiary)
                OmniActionButton(title: OmniL10n.loc("立即扫描"), role: .secondary, height: 26) {
                    Task { await appState.trafficService.refreshProcessesAndConnections() }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(spacing: 4) {
                ForEach(appState.trafficService.processes.prefix(4)) { proc in
                    let portTag = proc.listeningPorts.first.map { ":\($0)" }
                    let sub = [portTag, proc.remoteEndpointsPreview.first].compactMap { $0 }.joined(separator: " ")
                    PopoverProcessRow(
                        pid: proc.pid,
                        name: proc.processName,
                        subInfo: sub.isEmpty ? "PID \(proc.pid)" : sub,
                        metric: "↓\(SystemMetricsFormatter.formatCompactRate(proc.downloadBps)) ↑\(SystemMetricsFormatter.formatCompactRate(proc.uploadBps))",
                        metricColor: .green,
                        onInspect: { appState.openProcessInspector(pid: proc.pid) },
                        onKill: { appState.killAnyProcess(pid: proc.pid, name: proc.processName, force: false) }
                    )
                }
                Spacer(minLength: 0)
            }
        }
    }

    @ViewBuilder
    private var portsDrawerList: some View {
        if appState.listeningPorts.isEmpty {
            Text(OmniL10n.loc("当前未扫描到监听端口"))
                .font(.system(size: 12))
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(spacing: 4) {
                ForEach(appState.listeningPorts.prefix(4)) { entry in
                    PopoverPortRow(entry: entry) {
                        Task { await appState.killPortProcess(entry, force: false) }
                    }
                }
                Spacer(minLength: 0)
            }
        }
    }

    @ViewBuilder
    private var clipboardDrawerList: some View {
        if appState.clipboardService.items.isEmpty {
            Text(OmniL10n.loc("暂无剪贴记录，复制内容后自动出现在这里"))
                .font(.system(size: 12))
                .foregroundStyle(.tertiary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(spacing: 4) {
                ForEach(appState.clipboardService.items.prefix(4)) { item in
                    Button {
                        let targetApp = appState.windowManager.lastExternalApplication
                        appState.onClosePopover?()
                        appState.clipboardService.copyToPasteboard(item, autoPaste: true, targetApp: targetApp)
                    } label: {
                        HStack(spacing: 8) {
                            if item.kind == .color, let hex = item.hexColor {
                                RoundedRectangle(cornerRadius: 3.5)
                                    .fill(Color(hex: hex))
                                    .frame(width: 14, height: 14)
                            } else {
                                Image(systemName: item.kind.sfSymbol)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 14)
                            }
                            Text(item.previewTitle)
                                .font(.system(size: 12))
                                .lineLimit(1)
                            Spacer()
                            if let app = item.sourceApp {
                                Text(app)
                                    .font(.system(size: 11))
                                    .foregroundStyle(.tertiary)
                            }
                        }
                        .padding(.horizontal, 8)
                        .frame(height: 26)
                        .background(RoundedRectangle(cornerRadius: 6.5).fill(Color.primary.opacity(0.04)))
                    }
                    .buttonStyle(.plain)
                }
                Spacer(minLength: 0)
            }
        }
    }

    private var footerBar: some View {
        HStack(spacing: 6) {
            if appState.isEnabled(.dropShelf) {
                Button {
                    appState.onToggleDropShelf?()
                } label: {
                    Label(appState.t("文件中转", "Drop Shelf"), systemImage: "tray.and.arrow.down")
                        .font(.system(size: 11, weight: .medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)
                        .padding(.horizontal, 8)
                        .frame(height: 28)
                        .background(
                            RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                                .fill(Color.primary.opacity(colorScheme == .dark ? 0.075 : 0.055))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.75)
                        )
                }
                .buttonStyle(.plain)
                .layoutPriority(1)
            }

            Menu {
                if appState.isEnabled(.aiAssistant) {
                    Button {
                        appState.openAIAssistant(openSetup: !appState.isAIReady)
                    } label: {
                        Label(appState.isAIReady ? OmniL10n.loc("AI 智能助手") : OmniL10n.loc("配置 AI 智能助手…"), systemImage: "sparkles")
                    }
                    Divider()
                }
                if appState.isEnabled(.appUninstaller) {
                    Button {
                        appState.openStandaloneTool(.appUninstaller)
                    } label: {
                        Label(appState.t("软件彻底卸载", "Deep Uninstaller"), systemImage: "trash.square.fill")
                    }
                }
                if appState.isEnabled(.systemCleaner) {
                    Button {
                        appState.openStandaloneTool(.systemCleaner)
                    } label: {
                        Label(appState.t("系统缓存清理", "System Cleaner"), systemImage: "paintbrush.pointed.fill")
                    }
                }
                Divider()
                if appState.isEnabled(.tunnelManager) {
                    Button {
                        appState.openStandaloneTool(.tunnelManager)
                    } label: {
                        Label(appState.t("内网穿透与 SSH 隧道", "SSH & Tunnels"), systemImage: "point.3.filled.connected.trianglepath.dotted")
                    }
                }
                if appState.isEnabled(.translator) {
                    Button {
                        appState.openStandaloneTool(.translator)
                    } label: {
                        Label(appState.t("划词与截图翻译", "Quick Translator"), systemImage: "character.book.closed.fill")
                    }
                }
                if appState.isEnabled(.rightClickHelper) {
                    Button {
                        appState.openStandaloneTool(.rightClickHelper)
                    } label: {
                        Label(appState.t("访达右键助手", "Finder Action Menu"), systemImage: "cursorarrow.click.2")
                    }
                }
                Divider()
                if appState.isEnabled(.focusTimer) {
                    Button {
                        appState.openStandaloneTool(.focusTimer)
                    } label: {
                        Label(appState.t("番茄专注 & 计时器", "Focus Timer"), systemImage: "timer")
                    }
                }
                if appState.isEnabled(.scratchpad) {
                    Button {
                        appState.openStandaloneTool(.scratchpad)
                    } label: {
                        Label(appState.t("悬浮灵感便签", "Scratchpad"), systemImage: "note.text")
                    }
                }
                if appState.isEnabled(.appUpdater) {
                    Button {
                        appState.openStandaloneTool(.appUpdater)
                    } label: {
                        Label(appState.t("应用与 Brew 更新", "App & Brew Updater"), systemImage: "arrow.down.app.fill")
                    }
                }
                if appState.isEnabled(.trafficMonitor) {
                    Divider()
                    Button {
                        appState.openStandaloneTool(.trafficMonitor)
                    } label: {
                        Label(appState.t("流量监控与公网诊断", "Traffic & Diagnostics"), systemImage: "waveform.path.ecg.rectangle")
                    }
                }
            } label: {
                Label(appState.t("工具 / 清理", "Tools / Clean"), systemImage: "wrench.and.screwdriver")
                    .font(.system(size: 11.5, weight: .medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)
                    .padding(.horizontal, 8)
                    .frame(height: 28)
                    .background(
                        RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                            .fill(Color.primary.opacity(colorScheme == .dark ? 0.075 : 0.055))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 7.5, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.09), lineWidth: 0.75)
                    )
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            Spacer(minLength: 4)

            OmniActionButton(title: OmniL10n.tr("全部工具", "All Tools", lang: appState.appLanguage), systemImage: "square.grid.2x2", role: .primary, height: 28) {
                appState.openWorkspace(destination: .dashboard)
            }
            .layoutPriority(1)
        }
    }
}

private struct PopoverSectionCard<Content: View>: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    var padding: CGFloat = 12
    @ViewBuilder let content: Content

    var body: some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(
                        reduceTransparency
                            ? OmniPalette.cardFill(colorScheme)
                            : (colorScheme == .dark ? Color.white.opacity(0.06) : Color.white.opacity(0.75))
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(
                        contrast == .increased
                            ? OmniPalette.borderColor(colorScheme, increasedContrast: true)
                            : (colorScheme == .dark ? Color.white.opacity(0.10) : Color.black.opacity(0.07)),
                        lineWidth: contrast == .increased ? 1.15 : 0.8
                    )
            )
    }
}

private struct PopoverProcessRow: View {
    let pid: Int32
    let name: String
    var subInfo: String? = nil
    let metric: String
    let metricColor: Color
    let onInspect: () -> Void
    let onKill: () -> Void

    @State private var isHovered = false
    @State private var confirmKill = false

    var body: some View {
        HStack(spacing: 7) {
            ProcessIconView(pid: pid, size: 16)

            Text(name)
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)

            Spacer()

            if isHovered && pid != ProcessInfo.processInfo.processIdentifier {
                OmniActionButton(
                    title: confirmKill ? OmniL10n.loc("确认?") : OmniL10n.loc("结束"),
                    role: .destructive,
                    height: 20
                ) {
                    if confirmKill {
                        confirmKill = false
                        onKill()
                    } else {
                        confirmKill = true
                        Task {
                            try? await Task.sleep(for: .seconds(3))
                            confirmKill = false
                        }
                    }
                }
            } else {
                Text(subInfo ?? "PID \(pid)")
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(Color.primary.opacity(0.45))
                    .lineLimit(1)
            }

            Text(metric)
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(metricColor)
                .monospacedDigit()
                .frame(minWidth: 54, alignment: .trailing)
        }
        .padding(.horizontal, 8)
        .frame(height: 25)
        .background(RoundedRectangle(cornerRadius: 6.5).fill(isHovered ? Color.primary.opacity(0.08) : Color.primary.opacity(0.04)))
        .contentShape(Rectangle())
        .onTapGesture(perform: onInspect)
        .onHover { hovering in
            isHovered = hovering
            if !hovering { confirmKill = false }
        }
        .help(OmniL10n.locf("点击查看 PID %@ 全维资源与网络详情", "\(pid)"))
    }
}

private struct PopoverPortRow: View {
    let entry: PortEntry
    let onKill: () -> Void
    @State private var isHovered = false
    @State private var confirmKill = false

    var body: some View {
        HStack(spacing: 7) {
            Text(":\(entry.port)")
                .font(.system(size: 11.5, weight: .bold, design: .monospaced))
                .foregroundStyle(.cyan)
                .frame(width: 52, alignment: .leading)
            Text(entry.processName)
                .font(.system(size: 12, weight: .medium))
                .lineLimit(1)
            Spacer()
            if isHovered && entry.pid != ProcessInfo.processInfo.processIdentifier {
                OmniActionButton(
                    title: confirmKill ? OmniL10n.loc("确认?") : OmniL10n.loc("结束"),
                    role: .destructive,
                    height: 20
                ) {
                    if confirmKill {
                        confirmKill = false
                        onKill()
                    } else {
                        confirmKill = true
                        Task {
                            try? await Task.sleep(for: .seconds(3))
                            confirmKill = false
                        }
                    }
                }
            } else {
                Text("PID \(entry.pid)")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Color.primary.opacity(0.45))
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 26)
        .background(RoundedRectangle(cornerRadius: 6.5).fill(isHovered ? Color.primary.opacity(0.08) : Color.primary.opacity(0.04)))
        .onHover { hovering in
            isHovered = hovering
            if !hovering { confirmKill = false }
        }
    }
}

private struct PopoverBentoTile: View {
    @Environment(\.colorScheme) private var colorScheme
    let title: String
    let icon: String
    let shortcut: String?
    let color: Color
    let enabled: Bool
    let isLive: Bool
    let action: () -> Void

    @State private var isHovered = false

    private var tileFillColor: Color {
        if isHovered {
            return colorScheme == .dark ? Color.white.opacity(0.10) : Color.white.opacity(0.95)
        }
        return colorScheme == .dark ? Color.white.opacity(0.055) : Color.white.opacity(0.72)
    }

    private var tileBorderColor: Color {
        if isHovered {
            return color.opacity(0.50)
        }
        return colorScheme == .dark ? Color.white.opacity(0.09) : Color.black.opacity(0.07)
    }

    private var tileBodyContent: some View {
        ZStack(alignment: .topTrailing) {
            VStack(spacing: 4.5) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(color.opacity(isHovered ? 0.22 : 0.14))
                        .frame(width: 28, height: 28)
                    Image(systemName: icon)
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(color)
                }

                Text(title)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.76)
                    .padding(.horizontal, 4)

                Text(shortcut ?? OmniL10n.loc("打开"))
                    .font(.system(size: 10.5))
                    .foregroundStyle(Color.primary.opacity(0.52))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)

            if isLive {
                Circle()
                    .fill(Color.green)
                    .frame(width: 6, height: 6)
                    .padding(6)
            }
        }
    }

    var body: some View {
        Button(action: action) {
            tileBodyContent
                .background(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(tileFillColor)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .strokeBorder(tileBorderColor, lineWidth: 0.8)
                )
                .opacity(enabled ? 1.0 : 0.45)
        }
        .buttonStyle(OmniInteractiveButtonStyle())
        .onHover { hovering in
            isHovered = hovering
        }
    }
}
