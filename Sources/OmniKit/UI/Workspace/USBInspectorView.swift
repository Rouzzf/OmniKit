import OmniKitCore
import SwiftUI

struct USBInspectorView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.omniAskAI) private var omniAskAI
    let appState: AppState

    @State private var snapshot: HardwareConnectivitySnapshot?
    @State private var isScanning = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                if let snap = snapshot {
                    if snap.powerAdapter.isConnected {
                        let wattsLabel = snap.powerAdapter.watts.map { OmniL10n.locf("USB-C PD %@W 供电中", "\($0)") } ?? OmniL10n.loc("外接电源已连接")
                        OmniBadge(text: wattsLabel, color: .green, showDot: true)
                    } else {
                        OmniBadge(text: OmniL10n.loc("电池供电中"), color: .secondary)
                    }
                    OmniBadge(text: OmniL10n.locf("USB 设备 %@ · 雷电 %@", "\(snap.usbDevices.count)", "\(snap.thunderboltDevices.count)"), color: .cyan)
                }

                Spacer()

                if appState.isAIReady, let snap = snapshot {
                    OmniActionButton(title: OmniL10n.loc("AI 链路诊断"), systemImage: "sparkles", role: .secondary) {
                        let summary = (snap.thunderboltDevices + snap.usbDevices).map {
                            "- \($0.name) [\($0.busType)] | \($0.speedTierLabel) | \($0.manufacturer)" + ($0.currentMa.map { " | \($0)mA" } ?? "")
                        }.joined(separator: "\n")
                        let power = snap.powerAdapter.isConnected ? "PD \(snap.powerAdapter.watts ?? 0)W" : "Battery"
                        omniAskAI?(.ask, OmniL10n.locf("请诊断以下 macOS USB/Thunderbolt 硬件拓扑与协商速率（识别是否存在劣质线缆降速、供电不足或拓展坞瓶颈）：\n供电：%@\n设备列表：\n%@", power, summary.isEmpty ? "None" : summary))
                    }
                }

                OmniActionButton(
                    title: isScanning ? appState.t("探测总线中…", "Probing Bus…") : appState.t("重新扫描硬件链路", "Rescan Devices"),
                    systemImage: "cable.connector",
                    role: .primary
                ) {
                    rescan()
                }
                .disabled(isScanning)
            }
            .padding(14)
            .background(OmniPalette.subtleSurface(colorScheme))

            Divider().opacity(0.5)

            if let snap = snapshot {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if !snap.thunderboltDevices.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                Text(OmniL10n.loc("Thunderbolt / USB4 总线与高速设备"))
                                    .font(.system(size: 13.5, weight: .semibold))
                                ForEach(snap.thunderboltDevices) { dev in
                                    deviceCard(dev)
                                }
                            }
                        }

                        VStack(alignment: .leading, spacing: 8) {
                            Text(OmniL10n.loc("USB 外设与线缆实际协商速率 (WhatCable 洞察)"))
                                .font(.system(size: 13.5, weight: .semibold))
                            if snap.usbDevices.isEmpty {
                                OmniEmptyState(
                                    icon: "cable.connector.slash",
                                    title: OmniL10n.loc("当前未挂载外部 USB 设备"),
                                    subtitle: OmniL10n.loc("插入移动硬盘、拓展坞、采集卡或手机数据线后点击扫描，即可看清实际跑在 USB 2.0 还是 USB 3.2/USB4")
                                )
                            } else {
                                ForEach(snap.usbDevices) { dev in
                                    deviceCard(dev)
                                }
                            }
                        }
                    }
                    .padding(16)
                }
            } else {
                OmniEmptyState(
                    icon: "cable.connector",
                    title: OmniL10n.loc("点击「重新扫描硬件链路」读取真实协商速率"),
                    subtitle: OmniL10n.loc("一眼揪出降速成 480Mbps USB 2.0 的假高速线材")
                )
            }
        }
        .onAppear {
            if snapshot == nil { rescan() }
        }
    }

    private func deviceCard(_ dev: USBDeviceRecord) -> some View {
        OmniCard(padding: 12) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8)
                        .fill(Color(hex: dev.speedColorHex).opacity(0.15))
                        .frame(width: 34, height: 34)
                    Image(systemName: "cable.connector")
                        .foregroundStyle(Color(hex: dev.speedColorHex))
                }

                VStack(alignment: .leading, spacing: 3) {
                    Text(dev.name)
                        .font(.system(size: 13.5, weight: .semibold))
                    HStack(spacing: 8) {
                        Text(dev.manufacturer)
                        Text("·")
                        Text(dev.busType)
                        if let mA = dev.currentMa {
                            Text(OmniL10n.locf("· 电流 %@ mA", "\(mA)"))
                        }
                    }
                    .font(OmniFont.caption)
                    .foregroundStyle(.secondary)
                }

                Spacer()

                OmniBadge(text: dev.speedTierLabel, color: Color(hex: dev.speedColorHex), showDot: true)
            }
        }
    }

    private func rescan() {
        isScanning = true
        DispatchQueue.global(qos: .userInitiated).async {
            let result = USBInspectorEngine.scanLiveHardware()
            Task { @MainActor in
                self.snapshot = result
                self.isScanning = false
            }
        }
    }
}

struct PrivacyGuardView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.omniOpenTool) private var omniOpenTool
    let appState: AppState

    private static let eventTimeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    private var guardSvc: PrivacyGuardService {
        appState.privacyGuardService
    }

    var body: some View {
        @Bindable var bindableGuard = appState.privacyGuardService

        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Toggle(OmniL10n.loc("开启摄像头 / 麦克风后台占用实时提醒 (OverSight)"), isOn: $bindableGuard.isEnabled)
                    .font(.system(size: 13.5, weight: .semibold))
                Spacer()
                OmniActionButton(title: OmniL10n.loc("查看进程明细"), systemImage: "cpu", role: .secondary, height: 26) {
                    appState.systemMonitorTab = 1
                    omniOpenTool?(.systemMonitor, nil)
                }
                OmniActionButton(title: OmniL10n.loc("立即检测"), systemImage: "shield.lefthalf.filled", role: .secondary, height: 26) {
                    guardSvc.sampleNow()
                }
            }
            .padding(14)
            .background(OmniPalette.subtleSurface(colorScheme))

            Divider().opacity(0.5)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack(spacing: 12) {
                        OmniCard(padding: 14) {
                            HStack(spacing: 10) {
                                Image(systemName: guardSvc.isMicActive ? "mic.fill" : "mic.slash")
                                    .font(.title2)
                                    .foregroundStyle(guardSvc.isMicActive ? .orange : .green)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(OmniL10n.loc("麦克风状态"))
                                        .font(.system(size: 13, weight: .semibold))
                                    Text(
                                        guardSvc.isMicActive
                                            ? OmniL10n.locf("正在使用（%@）", "\(guardSvc.activeMicName ?? OmniL10n.loc("音频输入"))")
                                            : OmniL10n.loc("空闲，未被任何应用调用")
                                    )
                                        .font(OmniFont.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                OmniBadge(text: guardSvc.isMicActive ? OmniL10n.loc("占用中") : OmniL10n.loc("安全"), color: guardSvc.isMicActive ? .orange : .green, showDot: true)
                            }
                        }

                        OmniCard(padding: 14) {
                            HStack(spacing: 10) {
                                Image(systemName: guardSvc.isCameraActive ? "video.fill" : "video.slash")
                                    .font(.title2)
                                    .foregroundStyle(guardSvc.isCameraActive ? .red : .green)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(OmniL10n.loc("摄像头状态"))
                                        .font(.system(size: 13, weight: .semibold))
                                    Text(
                                        guardSvc.isCameraActive
                                            ? OmniL10n.locf("已激活（%@）", "\(guardSvc.activeCameraName ?? OmniL10n.loc("摄像头"))")
                                            : OmniL10n.loc("空闲，未被任何应用开启")
                                    )
                                        .font(OmniFont.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                OmniBadge(text: guardSvc.isCameraActive ? OmniL10n.loc("开启中") : OmniL10n.loc("安全"), color: guardSvc.isCameraActive ? .red : .green, showDot: true)
                            }
                        }
                    }

                    Text(OmniL10n.locf("近期传感器激活日志 (%@)", "\(guardSvc.events.count)"))
                        .font(.system(size: 13, weight: .semibold))

                    if guardSvc.events.isEmpty {
                        OmniEmptyState(
                            icon: "eye.slash.circle",
                            title: OmniL10n.loc("暂无摄像头或麦克风异常激活记录"),
                            subtitle: OmniL10n.loc("开启监控后，一旦系统麦克风或摄像头被任意软件唤醒，将在右上角/顶部即时弹窗提醒")
                        )
                    } else {
                        VStack(spacing: 6) {
                            ForEach(guardSvc.events) { ev in
                                OmniCard(padding: 9) {
                                    HStack(spacing: 10) {
                                        OmniBadge(text: OmniL10n.loc(ev.hardwareKind), color: ev.hardwareKind == "摄像头" ? .red : .orange)
                                        Text(ev.becameActive ? OmniL10n.locf("开始调用：%@", "\(ev.deviceName)") : OmniL10n.locf("已释放：%@", "\(ev.deviceName)"))
                                            .font(.system(size: 12.5))
                                        Spacer()
                                        Text(Self.eventTimeFormatter.string(from: ev.timestamp))
                                            .font(.system(size: 11, design: .monospaced))
                                            .foregroundStyle(.tertiary)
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
