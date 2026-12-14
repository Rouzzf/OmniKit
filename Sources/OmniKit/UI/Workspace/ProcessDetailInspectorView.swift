import AppKit
import OmniKitCore
import SwiftUI

struct ProcessDetailInspectorSheet: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.omniOpenTool) private var omniOpenTool
    let appState: AppState
    let pid: Int32
    let onClose: () -> Void
    @State private var activePID: Int32
    @State private var pendingKillForce: Bool?

    init(appState: AppState, pid: Int32, onClose: @escaping () -> Void) {
        self.appState = appState
        self.pid = pid
        self.onClose = onClose
        _activePID = State(initialValue: pid)
    }

    private var resourceSample: ProcessResourceSample? {
        appState.processCatalog.first(where: { $0.pid == activePID })
            ?? appState.topCPUProcesses.first(where: { $0.pid == activePID })
            ?? appState.topMemoryProcesses.first(where: { $0.pid == activePID })
    }

    private var trafficSample: ProcessTrafficInfo? {
        appState.trafficService.processes.first(where: { $0.pid == activePID })
    }

    private var processPorts: [PortEntry] {
        var map: [String: PortEntry] = [:]
        for p in appState.trafficService.discoveredPorts where p.pid == activePID {
            map[p.id] = p
        }
        for p in appState.listeningPorts where p.pid == activePID {
            map[p.id] = p
        }
        return map.values.sorted {
            if $0.port != $1.port { return $0.port < $1.port }
            return $0.protocolName < $1.protocolName
        }
    }

    private var processConnections: [NetworkConnectionEntry] {
        appState.trafficService.connections
            .filter { $0.pid == activePID }
            .sorted { a, b in
                let aPublic = a.routeKind == .publicNet
                let bPublic = b.routeKind == .publicNet
                if aPublic != bPublic { return aPublic }
                if a.state != b.state { return a.state == "ESTABLISHED" }
                return a.remoteEndpoint < b.remoteEndpoint
            }
    }

    private var resolvedName: String {
        if let name = resourceSample?.name, !name.isEmpty { return name }
        if let name = trafficSample?.processName, !name.isEmpty { return name }
        if let name = processPorts.first?.processName, !name.isEmpty { return name }
        if let name = processConnections.first?.processName, !name.isEmpty { return name }
        return "PID \(activePID)"
    }

    private var uniqueRemoteDestinations: [(ip: String, label: String)] {
        var result: [(String, String)] = []
        var seen = Set<String>()
        for conn in processConnections {
            let ip = NetworkDiagnosticsEngine.stripBracketsAndScope(conn.remoteAddress)
            guard !ip.isEmpty, seen.insert(ip).inserted else { continue }
            let label = appState.trafficService.localizedGeoLabel(for: ip, lang: appState.appLanguage)
                ?? conn.localizedRouteBadge(lang: appState.appLanguage)
            result.append((ip, label))
        }
        return result
    }

    var body: some View {
        VStack(spacing: 0) {
            // Top Header
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    ProcessIconView(pid: activePID, size: 40)

                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) {
                            Text(resolvedName)
                                .font(.system(size: 16.5, weight: .bold))
                                .lineLimit(1)

                            if activePID != pid {
                                Button {
                                    activePID = pid
                                } label: {
                                    Label(OmniL10n.locf("返回 PID %@", "\(pid)"), systemImage: "chevron.left")
                                        .font(.system(size: 11, weight: .semibold))
                                        .padding(.horizontal, 7)
                                        .padding(.vertical, 2)
                                        .background(Capsule().fill(Color.accentColor.opacity(0.16)))
                                }
                                .buttonStyle(.plain)
                            }
                            OmniBadge(text: "PID \(activePID)", color: .blue)
                            if let ppid = resourceSample?.ppid, ppid > 0 {
                                Button {
                                    activePID = ppid
                                } label: {
                                    OmniBadge(text: "PPID \(ppid) ↗", color: .secondary)
                                }
                                .buttonStyle(.plain)
                                .help(OmniL10n.locf("点击跳转到父进程 PID %@", "\(ppid)"))
                            }
                            if let user = resourceSample?.user, !user.isEmpty {
                                OmniBadge(text: user, color: .teal)
                            }
                            if let arch = resourceSample?.architecture, !arch.isEmpty {
                                OmniBadge(text: arch, color: arch == "Rosetta 2" ? .orange : .purple)
                            }
                        }

                        if let path = resourceSample?.executablePath, !path.isEmpty {
                            HStack(spacing: 8) {
                                Text(path)
                                    .font(OmniFont.monoSmall)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                    .textSelection(.enabled)

                                CopyActionButton(title: OmniL10n.loc("路径"), valueToCopy: path, toastMessage: OmniL10n.loc("已复制可执行文件路径"))
                            }
                        }
                    }

                    Spacer()

                    HStack(spacing: 8) {
                        if appState.isAIReady {
                            OmniActionButton(title: OmniL10n.loc("AI 解释"), systemImage: "sparkles", role: .secondary) {
                                let pathStr = resourceSample?.executablePath ?? "-"
                                let cpuStr = resourceSample.map { String(format: "%.1f%%", $0.cpuPercent) } ?? "-"
                                let memStr = resourceSample.map { SystemMetricsFormatter.formatBytes($0.memoryBytes) } ?? "-"
                                let portsStr = processPorts.map { ":\($0.port)" }.joined(separator: ", ")
                                let prompt = OmniL10n.locf("请解释以下 macOS 进程的作用、安全性以及结束它可能带来的影响：\n进程：%@ (PID %@)\n路径：%@\nCPU：%@ · 内存：%@ · 监听端口：%@", resolvedName, "\(activePID)", pathStr, cpuStr, memStr, portsStr.isEmpty ? "-" : portsStr)
                                appState.openAIAssistant(action: .ask, initialInput: prompt, autoRun: true)
                            }
                        }
                        if let path = resourceSample?.executablePath, !path.isEmpty {
                            if path.contains(".app/") {
                                OmniActionButton(title: OmniL10n.loc("卸载应用"), systemImage: "trash.square", role: .secondary) {
                                    onClose()
                                    omniOpenTool?(.appUninstaller, nil)
                                }
                            }
                            OmniActionButton(title: OmniL10n.loc("在访达定位"), systemImage: "folder", role: .secondary) {
                                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
                            }
                        }

                        if activePID != ProcessInfo.processInfo.processIdentifier {
                            OmniActionButton(title: OmniL10n.loc("退出"), systemImage: "xmark.circle", role: .destructive) {
                                pendingKillForce = false
                            }
                            OmniActionButton(title: OmniL10n.loc("强杀"), systemImage: "bolt.slash.fill", role: .destructive) {
                                pendingKillForce = true
                            }
                        }

                        OmniActionButton(title: OmniL10n.loc("关闭"), role: .secondary, action: onClose)
                    }
                }
            }
            .padding(16)

            Divider().opacity(0.5)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    // 6 Metric Cards
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                        metricCard(
                            title: OmniL10n.loc("CPU 负载"),
                            value: String(format: "%.1f%%", resourceSample?.cpuPercent ?? 0),
                            sub: String(format: "GPU %.1f%% · %@", resourceSample?.gpuPercent ?? 0, resourceSample?.architecture ?? "Native"),
                            icon: "cpu",
                            color: .blue
                        )
                        metricCard(
                            title: OmniL10n.loc("物理内存 (RSS)"),
                            value: SystemMetricsFormatter.formatBytes(resourceSample?.memoryBytes ?? 0),
                            sub: OmniL10n.loc("常驻物理内存"),
                            icon: "memorychip",
                            color: .purple
                        )
                        metricCard(
                            title: OmniL10n.loc("活跃线程数"),
                            value: "\(resourceSample?.threadCount ?? 0)",
                            sub: OmniL10n.locf("%@ 监听端口 · %@ 连接", "\(processPorts.count)", "\(processConnections.count)"),
                            icon: "point.3.connected.trianglepath.dotted",
                            color: .cyan
                        )
                        metricCard(
                            title: OmniL10n.loc("磁盘 I/O 读写"),
                            value: "R \(SystemMetricsFormatter.formatCompactRate(resourceSample?.diskReadBps ?? 0)) · W \(SystemMetricsFormatter.formatCompactRate(resourceSample?.diskWriteBps ?? 0))",
                            sub: OmniL10n.locf("累计 R %@ · W %@", "\(SystemMetricsFormatter.formatBytes(resourceSample?.diskReadBytes ?? 0))", "\(SystemMetricsFormatter.formatBytes(resourceSample?.diskWriteBytes ?? 0))"),
                            icon: "internaldrive",
                            color: .teal
                        )
                        metricCard(
                            title: OmniL10n.loc("实时网络速率"),
                            value: "↓ \(SystemMetricsFormatter.formatCompactRate(trafficSample?.downloadBps ?? 0)) · ↑ \(SystemMetricsFormatter.formatCompactRate(trafficSample?.uploadBps ?? 0))",
                            sub: trafficSample?.protocols.isEmpty == false ? OmniL10n.locf("协议：%@", "\(trafficSample!.protocols.joined(separator: " / "))") : OmniL10n.loc("暂无瞬时速率"),
                            icon: "arrow.up.arrow.down.circle",
                            color: .green
                        )
                        metricCard(
                            title: OmniL10n.loc("进程累计流量"),
                            value: OmniL10n.locf("收 %@", "\(SystemMetricsFormatter.formatBytes(trafficSample?.totalBytesIn ?? 0))"),
                            sub: OmniL10n.locf("发 %@", "\(SystemMetricsFormatter.formatBytes(trafficSample?.totalBytesOut ?? 0))"),
                            icon: "network",
                            color: .orange
                        )
                    }

                    // Unique Remote Exit IP Summary Chips
                    if !uniqueRemoteDestinations.isEmpty {
                        OmniCard(padding: 12) {
                            VStack(alignment: .leading, spacing: 8) {
                                Text(OmniL10n.locf("远端出口目标汇总 (%@)", "\(uniqueRemoteDestinations.count)"))
                                    .font(OmniFont.secondaryMedium)
                                    .foregroundStyle(.secondary)

                                FlowLayout(spacing: 6) {
                                    ForEach(uniqueRemoteDestinations, id: \.ip) { dest in
                                        HStack(spacing: 6) {
                                            Button {
                                                appState.clipboardService.copyPlainText(dest.ip, toastMessage: OmniL10n.locf("已复制目标 IP %@", "\(dest.ip)"))
                                            } label: {
                                                HStack(spacing: 6) {
                                                    Text(dest.ip)
                                                        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                                    Text(dest.label)
                                                        .font(.system(size: 11))
                                                        .foregroundStyle(.secondary)
                                                }
                                            }
                                            .buttonStyle(.plain)
                                            .help(OmniL10n.locf("点击复制 IP %@", "\(dest.ip)"))

                                            Button {
                                                onClose()
                                                omniOpenTool?(.trafficMonitor, dest.ip)
                                            } label: {
                                                Image(systemName: "bolt.horizontal.fill")
                                                    .font(.system(size: 10))
                                                    .foregroundStyle(.green)
                                            }
                                            .buttonStyle(.plain)
                                            .help(OmniL10n.locf("对 %@ 进行 Ping / GeoIP 诊断", "\(dest.ip)"))
                                        }
                                        .padding(.horizontal, 9)
                                        .padding(.vertical, 5)
                                        .background(Capsule().fill(OmniPalette.subtleSurface(colorScheme)))
                                        .overlay(Capsule().strokeBorder(OmniPalette.borderColor(colorScheme), lineWidth: 0.75))
                                    }
                                }
                            }
                        }
                    }

                    // Listening Ports Section
                    OmniCard(padding: 14) {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Label(OmniL10n.locf("监听端口 (TCP / UDP) · %@", "\(processPorts.count)"), systemImage: "door.left.hand.open")
                                    .font(OmniFont.cardTitle)
                                    .foregroundStyle(.cyan)
                                Spacer()
                            }

                            if processPorts.isEmpty {
                                Text(OmniL10n.loc("该进程当前未监听任何本地 TCP/UDP 端口"))
                                    .font(OmniFont.secondary)
                                    .foregroundStyle(.tertiary)
                                    .padding(.vertical, 6)
                            } else {
                                ForEach(processPorts) { port in
                                    HStack(spacing: 10) {
                                        OmniBadge(text: port.protocolName, color: port.protocolName == "TCP" ? .blue : .orange)
                                        OmniBadge(text: port.ipVersion, color: .secondary)

                                        let hostPortText = (port.ipVersion == "IPv6" || port.address.contains(":"))
                                            ? "[\(port.address)]:\(port.port)"
                                            : "\(port.address):\(port.port)"
                                        Text(hostPortText)
                                            .font(.system(size: 12.5, weight: .bold, design: .monospaced))
                                            .textSelection(.enabled)

                                        Spacer()

                                        if port.protocolName == "TCP" {
                                            OmniActionButton(title: OmniL10n.loc("浏览器打开"), systemImage: "safari", role: .secondary, height: 24) {
                                                if let url = URL(string: port.localURLString) {
                                                    NSWorkspace.shared.open(url)
                                                }
                                            }
                                        }

                                        CopyActionButton(title: ":\(port.port)", valueToCopy: "\(port.port)", toastMessage: OmniL10n.locf("已复制端口 %@", "\(port.port)"))
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 7)
                                    .background(RoundedRectangle(cornerRadius: 8).fill(OmniPalette.subtleSurface(colorScheme)))
                                }
                            }
                        }
                    }

                    // Active Connections & Remote Exit GeoIP Section
                    OmniCard(padding: 14) {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Label(OmniL10n.locf("活跃网络连接与出口 IP 归属地 · %@", "\(processConnections.count)"), systemImage: "point.topleft.down.to.point.bottomright.curvepath")
                                    .font(OmniFont.cardTitle)
                                    .foregroundStyle(.green)
                                Spacer()
                            }

                            if processConnections.isEmpty {
                                Text(OmniL10n.loc("该进程当前无活跃 TCP/UDP Socket 连接"))
                                    .font(OmniFont.secondary)
                                    .foregroundStyle(.tertiary)
                                    .padding(.vertical, 6)
                            } else {
                                ForEach(processConnections.prefix(60)) { conn in
                                    let cleanRemoteIP = NetworkDiagnosticsEngine.stripBracketsAndScope(conn.remoteAddress)
                                    let geoOrRoute = appState.trafficService.localizedGeoLabel(for: cleanRemoteIP, lang: appState.appLanguage)
                                        ?? conn.localizedRouteBadge(lang: appState.appLanguage)

                                    HStack(spacing: 10) {
                                        OmniBadge(text: conn.protocolName, color: conn.protocolName == "TCP" ? .blue : .orange)

                                        VStack(alignment: .leading, spacing: 2) {
                                            HStack(spacing: 6) {
                                                Text(conn.localEndpoint)
                                                    .font(OmniFont.monoSmall)
                                                    .foregroundStyle(.secondary)
                                                    .lineLimit(1)
                                                Image(systemName: "arrow.right")
                                                    .font(.system(size: 9.5))
                                                    .foregroundStyle(.tertiary)
                                                Text(conn.remoteEndpoint)
                                                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                                    .lineLimit(1)
                                                    .textSelection(.enabled)
                                            }

                                            HStack(spacing: 6) {
                                                Text(geoOrRoute)
                                                    .font(.system(size: 11, weight: .medium))
                                                    .foregroundStyle(conn.routeKind == .proxied ? .purple : .secondary)
                                                Text("· \(conn.serviceHint)")
                                                    .font(.system(size: 10.5))
                                                    .foregroundStyle(.tertiary)
                                                Text("· \(conn.ipVersion)")
                                                    .font(.system(size: 10.5))
                                                    .foregroundStyle(.tertiary)
                                            }
                                        }

                                        Spacer()

                                        OmniBadge(
                                            text: conn.state,
                                            color: conn.state == "ESTABLISHED" ? .green : (conn.state == "SYN_SENT" ? .orange : .secondary)
                                        )

                                        CopyActionButton(
                                            title: OmniL10n.loc("复制 IP"),
                                            valueToCopy: cleanRemoteIP.isEmpty ? conn.remoteEndpoint : cleanRemoteIP,
                                            toastMessage: OmniL10n.locf("已复制 %@", "\(cleanRemoteIP.isEmpty ? conn.remoteEndpoint : cleanRemoteIP)")
                                        )
                                    }
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 7)
                                    .background(RoundedRectangle(cornerRadius: 8).fill(OmniPalette.subtleSurface(colorScheme)))
                                }
                                if processConnections.count > 60 {
                                    Text(OmniL10n.locf("仅展示前 60 条活跃连接（共 %@ 条）", "\(processConnections.count)"))
                                        .font(OmniFont.caption)
                                        .foregroundStyle(.tertiary)
                                        .padding(.top, 2)
                                }
                            }
                        }
                    }
                }
                .padding(16)
            }
        }
        .frame(width: 780, height: 560)
        .background(OmniPalette.windowBackground(colorScheme))
        .alert(
            pendingKillForce == true ? OmniL10n.loc("确认强制终止进程？") : OmniL10n.loc("确认优雅退出进程？"),
            isPresented: Binding(
                get: { pendingKillForce != nil },
                set: { if !$0 { pendingKillForce = nil } }
            )
        ) {
            Button(OmniL10n.loc("取消"), role: .cancel) { pendingKillForce = nil }
            Button(pendingKillForce == true ? OmniL10n.loc("强制终止") : OmniL10n.loc("确认退出"), role: .destructive) {
                let force = pendingKillForce ?? false
                pendingKillForce = nil
                appState.killAnyProcess(pid: activePID, name: resolvedName, force: force)
                appState.refreshProcessTopLists()
                Task {
                    try? await Task.sleep(for: .milliseconds(250))
                    await appState.trafficService.refreshProcessesAndConnections()
                    await appState.refreshPorts()
                }
                onClose()
            }
        } message: {
            Text(
                pendingKillForce == true
                    ? OmniL10n.locf("SIGKILL 强杀进程「%@」(PID %@)。", "\(resolvedName)", "\(activePID)")
                    : OmniL10n.locf("SIGTERM 优雅终止进程「%@」(PID %@)。", "\(resolvedName)", "\(activePID)")
            )
        }
    }

    private func metricCard(title: String, value: String, sub: String, icon: String, color: Color) -> some View {
        OmniCard(padding: 12) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Image(systemName: icon)
                        .font(.system(size: 12))
                        .foregroundStyle(color)
                    Text(title)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                Text(value)
                    .font(.system(size: 15.5, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                Text(sub)
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .monospacedDigit()
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let maxWidth = proposal.width ?? .infinity
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0

        for sub in subviews {
            let size = sub.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > maxWidth {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return CGSize(width: maxWidth.isFinite ? maxWidth : x, height: y + rowHeight)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0

        for sub in subviews {
            let size = sub.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            sub.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
