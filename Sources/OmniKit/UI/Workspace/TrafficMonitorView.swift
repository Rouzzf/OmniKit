import AppKit
import Charts
import OmniKitCore
import SwiftUI
import UniformTypeIdentifiers

struct TrafficMonitorView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.omniAskAI) private var omniAskAI
    @Environment(\.omniOpenTool) private var omniOpenTool
    let appState: AppState
    @State private var tab = 0 // 0: 进程全维流量, 1: 活跃连接与出口归属地, 2: 网络诊断与 IP 查询
    @State private var searchQuery = ""
    @State private var connectionFilter: ConnectionFilter = .all
    @State private var processSortMode: ProcessTrafficSortMode = .rate
    @State private var processSortAscending = false
    @State private var connectionSortMode: ConnectionSortMode = .process
    @State private var connectionSortAscending = true

    enum ProcessTrafficSortMode: String, CaseIterable, Identifiable {
        case rate = "实时网速"
        case download = "下行"
        case upload = "上行"
        case total = "累计流量"
        case connections = "连接数"
        case name = "进程名"

        var id: String { rawValue }
        var localizedTitle: String { OmniL10n.loc(rawValue) }
        var defaultAscending: Bool { self == .name }
    }

    enum ConnectionSortMode: String, CaseIterable, Identifiable {
        case process = "进程"
        case protocolName = "协议"
        case remote = "远端出口"
        case state = "状态"

        var id: String { rawValue }
        var localizedTitle: String { OmniL10n.loc(rawValue) }
    }

    // Network diagnostics state
    @State private var diagHost = "github.com"
    @State private var diagPortText = "443"
    @State private var testedHost = ""
    @State private var testedPort: UInt16 = 443
    @State private var pingSummary: (reachableCount: Int, minMs: Int, avgMs: Int, maxMs: Int, lastError: String?)?
    @State private var dnsResult: DNSLookupResult?
    @State private var resolvedGeoResult: PublicIPInfo?
    @State private var isDiagnosing = false
    @State private var diagTask: Task<Void, Never>?
    @State private var inspectedPID: Int32?
    @State private var pendingKill: (pid: Int32, name: String)?
    @State private var lastConsumedInboxRev = 0
    @State private var didBeginDetail = false

    enum ConnectionFilter: String, CaseIterable, Identifiable {
        case all = "全部"
        case publicNet = "公网外连"
        case proxied = "经代理"
        case tunnel = "TUN 隧道"
        case lan = "局域网"
        case tcp = "TCP"
        case udp = "UDP"

        var id: String { rawValue }
        var localizedTitle: String { OmniL10n.loc(rawValue) }
    }

    private struct InspectedPIDWrapper: Identifiable {
        let id: Int32
    }

    private var inspectedBinding: Binding<InspectedPIDWrapper?> {
        Binding(
            get: { inspectedPID.map { InspectedPIDWrapper(id: $0) } },
            set: { inspectedPID = $0?.id }
        )
    }

    private func consumeSharedInspectedPID() {
        if let pid = appState.inspectedProcessPID {
            inspectedPID = pid
            appState.inspectedProcessPID = nil
        }
    }

    private var traffic: NetworkTrafficService {
        appState.trafficService
    }

    private var filteredProcesses: [ProcessTrafficInfo] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let base: [ProcessTrafficInfo]
        if q.isEmpty {
            base = traffic.processes
        } else {
            base = traffic.processes.filter { proc in
                proc.processName.lowercased().contains(q)
                    || String(proc.pid).contains(q)
                    || proc.listeningPorts.contains(where: { String($0).contains(q) })
                    || proc.remoteEndpointsPreview.contains(where: { $0.lowercased().contains(q) })
            }
        }

        let asc = processSortAscending
        return base.sorted { a, b in
            switch processSortMode {
            case .rate:
                let ar = a.downloadBps + a.uploadBps
                let br = b.downloadBps + b.uploadBps
                if ar != br { return asc ? ar < br : ar > br }
            case .download:
                if a.downloadBps != b.downloadBps { return asc ? a.downloadBps < b.downloadBps : a.downloadBps > b.downloadBps }
            case .upload:
                if a.uploadBps != b.uploadBps { return asc ? a.uploadBps < b.uploadBps : a.uploadBps > b.uploadBps }
            case .total:
                if a.totalCombinedBytes != b.totalCombinedBytes {
                    return asc ? a.totalCombinedBytes < b.totalCombinedBytes : a.totalCombinedBytes > b.totalCombinedBytes
                }
            case .connections:
                if a.connectionCount != b.connectionCount {
                    return asc ? a.connectionCount < b.connectionCount : a.connectionCount > b.connectionCount
                }
            case .name:
                let cmp = a.processName.localizedCaseInsensitiveCompare(b.processName)
                if cmp != .orderedSame {
                    return asc ? (cmp == .orderedAscending) : (cmp == .orderedDescending)
                }
            }
            if a.totalCombinedBytes != b.totalCombinedBytes { return a.totalCombinedBytes > b.totalCombinedBytes }
            return a.pid < b.pid
        }
    }

    private var filteredConnections: [NetworkConnectionEntry] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let base = traffic.connections.filter { conn in
            switch connectionFilter {
            case .all: break
            case .publicNet: if conn.routeKind != .publicNet { return false }
            case .proxied: if conn.routeKind != .proxied { return false }
            case .tunnel: if conn.routeKind != .tunnel { return false }
            case .lan: if !(conn.routeKind == .lan || conn.routeKind == .loopback) { return false }
            case .tcp: if conn.protocolName != "TCP" { return false }
            case .udp: if conn.protocolName != "UDP" { return false }
            }

            guard !q.isEmpty else { return true }
            return conn.processName.lowercased().contains(q)
                || String(conn.pid).contains(q)
                || conn.remoteEndpoint.lowercased().contains(q)
                || conn.localEndpoint.lowercased().contains(q)
                || conn.routeBadge.lowercased().contains(q)
                || conn.localizedRouteBadge(lang: appState.appLanguage).lowercased().contains(q)
        }

        let asc = connectionSortAscending
        return base.sorted { a, b in
            let cmp: ComparisonResult
            switch connectionSortMode {
            case .process:
                cmp = a.processName.localizedCaseInsensitiveCompare(b.processName)
            case .protocolName:
                cmp = a.protocolName.localizedCaseInsensitiveCompare(b.protocolName)
            case .remote:
                cmp = a.remoteEndpoint.localizedCaseInsensitiveCompare(b.remoteEndpoint)
            case .state:
                cmp = a.state.localizedCaseInsensitiveCompare(b.state)
            }
            if cmp != .orderedSame {
                return asc ? (cmp == .orderedAscending) : (cmp == .orderedDescending)
            }
            return a.id < b.id
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    OmniBadge(text: appState.t("实时网速监控 · 1.5s 刷新", "Live Traffic · 1.5s"), color: .green, showDot: true)
                    Spacer()

                    OmniActionButton(title: appState.t("刷新进程与端口", "Refresh"), systemImage: "arrow.clockwise", role: .secondary, height: 28) {
                        appState.refreshProcessTopLists()
                        Task { await traffic.refreshProcessesAndConnections() }
                    }
                    .keyboardShortcut("r", modifiers: .command)

                    OmniActionButton(title: appState.t("重置统计", "Reset Stats"), systemImage: "gobackward", role: .secondary, height: 28) {
                        traffic.resetSession()
                    }
                }

                // Public IP + Geolocation + Intranet Topology Hero Card
                OmniCard(padding: 15) {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 16) {
                            ZStack {
                                RoundedRectangle(cornerRadius: 11, style: .continuous)
                                    .fill(Color.green.opacity(0.15))
                                    .frame(width: 46, height: 46)
                                if let info = traffic.publicIPInfo {
                                    Text(info.flagEmoji)
                                        .font(.system(size: 26))
                                } else {
                                    Image(systemName: "globe.asia.australia.fill")
                                        .font(.system(size: 20))
                                        .foregroundStyle(.green)
                                }
                            }

                            if let info = traffic.publicIPInfo {
                                VStack(alignment: .leading, spacing: 3.5) {
                                    HStack(spacing: 8) {
                                        Text(info.ip)
                                            .font(.system(size: 17, weight: .bold, design: .monospaced))
                                            .textSelection(.enabled)
                                        CopyActionButton(title: OmniL10n.loc("复制 IP"), valueToCopy: info.ip)
                                        if info.latencyMs > 0 {
                                            OmniBadge(text: "\(info.latencyMs) ms", color: info.latencyMs < 150 ? .green : .orange)
                                        }
                                        if !info.asn.isEmpty {
                                            OmniBadge(text: info.asn, color: .secondary)
                                        }
                                    }
                                    let ispPart = info.isp.isEmpty ? "" : OmniL10n.locf(" · 运营商 %@", "\(info.isp)")
                                    let tzPart = info.timezone.isEmpty ? "" : " · \(info.timezone)"
                                    Text("\(info.locationDisplay)\(ispPart)\(tzPart)")
                                        .font(.system(size: 12))
                                        .foregroundStyle(.secondary)
                                }
                            } else {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(traffic.isFetchingPublicIP ? OmniL10n.loc("正在并发探测公网出口与归属地…") : OmniL10n.loc("尚未获取公网 IP 信息"))
                                        .font(.system(size: 14, weight: .semibold))
                                    Text(OmniL10n.loc("支持自动回退多路 GeoIP 源与中文区域解析"))
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(.secondary)
                                }
                            }

                            Spacer()

                            if let dom = traffic.domesticIPInfo, dom.ip != traffic.publicIPInfo?.ip {
                                VStack(alignment: .trailing, spacing: 2.5) {
                                    HStack(spacing: 5) {
                                        OmniBadge(text: OmniL10n.loc("直连出口"), color: .blue)
                                        Text("\(dom.flagEmoji) \(dom.ip)")
                                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                                            .textSelection(.enabled)
                                    }
                                    Text(dom.compactGeoSummary)
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)
                                }
                            }

                            OmniActionButton(
                                title: traffic.isFetchingPublicIP ? OmniL10n.loc("查询中…") : OmniL10n.loc("刷新地址"),
                                systemImage: "arrow.triangle.2.circlepath",
                                role: .secondary,
                                height: 28
                            ) {
                                Task { await traffic.refreshPublicIP() }
                            }
                            .disabled(traffic.isFetchingPublicIP)
                        }

                        Divider().opacity(0.45)

                        // Intranet / Tunnel / Gateway / DNS bar
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 8) {
                                topologyBadge(
                                    label: OmniL10n.locf("内网 %@", "\(appState.metrics.primaryInterface)"),
                                    value: appState.metrics.localIPAddress,
                                    color: .cyan
                                )

                                if let vpnIP = appState.metrics.vpnIPAddress {
                                    topologyBadge(
                                        label: OmniL10n.locf("隧道 %@", "\(appState.metrics.vpnInterface ?? "utun")"),
                                        value: vpnIP,
                                        color: .purple
                                    )
                                }

                                if let gw = traffic.gatewayIP, !gw.isEmpty {
                                    topologyBadge(
                                        label: OmniL10n.loc("网关"),
                                        value: gw,
                                        color: .secondary
                                    )
                                }

                                if !traffic.dnsServers.isEmpty {
                                    topologyBadge(
                                        label: "DNS",
                                        value: traffic.dnsServers.prefix(2).joined(separator: ", "),
                                        color: .blue
                                    )
                                }

                                if let ip6 = appState.metrics.localIPv6Address {
                                    topologyBadge(
                                        label: "IPv6",
                                        value: ip6,
                                        color: .teal
                                    )
                                }
                            }
                        }
                    }
                }

                // 4 Summary Cards
                HStack(spacing: 12) {
                    summaryCard(
                        title: OmniL10n.loc("实时下行"),
                        value: SystemMetricsFormatter.formatRate(traffic.currentDownloadBps),
                        sub: OmniL10n.locf("峰值 %@", "\(SystemMetricsFormatter.formatRate(traffic.peakDownloadBps))"),
                        icon: "arrow.down.circle.fill",
                        color: .green
                    )
                    summaryCard(
                        title: OmniL10n.loc("实时上行"),
                        value: SystemMetricsFormatter.formatRate(traffic.currentUploadBps),
                        sub: OmniL10n.locf("峰值 %@", "\(SystemMetricsFormatter.formatRate(traffic.peakUploadBps))"),
                        icon: "arrow.up.circle.fill",
                        color: .orange
                    )
                    summaryCard(
                        title: OmniL10n.loc("会话累计下载"),
                        value: SystemMetricsFormatter.formatBytes(traffic.sessionDownloadBytes),
                        sub: OmniL10n.locf("%@ 个本地监听端口", "\(traffic.discoveredPorts.count)"),
                        icon: "tray.and.arrow.down.fill",
                        color: .blue
                    )
                    summaryCard(
                        title: OmniL10n.loc("会话累计上传"),
                        value: SystemMetricsFormatter.formatBytes(traffic.sessionUploadBytes),
                        sub: OmniL10n.locf("%@ 个活跃 TCP/UDP 连接", "\(traffic.connections.count)"),
                        icon: "tray.and.arrow.up.fill",
                        color: .purple
                    )
                }

                // Live Dual Chart
                OmniCard {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Label(OmniL10n.loc("上下行实时吞吐趋势 (KB/s)"), systemImage: "waveform.path.ecg")
                                .font(.system(size: 13.5, weight: .semibold))
                            Spacer()
                            HStack(spacing: 12) {
                                HStack(spacing: 4) {
                                    Circle().fill(.green).frame(width: 7, height: 7)
                                    Text(OmniL10n.loc("下行")).font(.system(size: 11)).foregroundStyle(.secondary)
                                }
                                HStack(spacing: 4) {
                                    Circle().fill(.orange).frame(width: 7, height: 7)
                                    Text(OmniL10n.loc("上行")).font(.system(size: 11)).foregroundStyle(.secondary)
                                }
                            }
                        }

                        Chart(traffic.history) { pt in
                            AreaMark(
                                x: .value("Time", pt.timestamp),
                                y: .value("Down", pt.downloadBps / 1024.0)
                            )
                            .interpolationMethod(.catmullRom)
                            .foregroundStyle(LinearGradient(colors: [.green.opacity(0.28), .green.opacity(0.01)], startPoint: .top, endPoint: .bottom))

                            LineMark(
                                x: .value("Time", pt.timestamp),
                                y: .value("Down", pt.downloadBps / 1024.0)
                            )
                            .interpolationMethod(.catmullRom)
                            .foregroundStyle(.green)
                            .lineStyle(StrokeStyle(lineWidth: 2))

                            LineMark(
                                x: .value("Time", pt.timestamp),
                                y: .value("Up", pt.uploadBps / 1024.0)
                            )
                            .interpolationMethod(.catmullRom)
                            .foregroundStyle(.orange)
                            .lineStyle(StrokeStyle(lineWidth: 1.8))
                        }
                        .chartXAxis(.hidden)
                        .frame(height: 130)
                    }
                }

                // Active Network Interfaces
                if !traffic.interfaces.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(OmniL10n.locf("活跃网络接口 (%@)", "\(traffic.interfaces.count)"))
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundStyle(.secondary)

                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 250, maximum: 360), spacing: 12)], spacing: 12) {
                            ForEach(traffic.interfaces) { iface in
                                OmniCard(padding: 13) {
                                    VStack(alignment: .leading, spacing: 8) {
                                        HStack {
                                            Image(systemName: iface.kind.sfSymbol)
                                                .foregroundStyle(.green)
                                            Text(iface.name)
                                                .font(.system(size: 14, weight: .bold, design: .monospaced))
                                            OmniBadge(text: iface.kind.label, color: .secondary)
                                            Spacer()
                                            if let ip = iface.ipv4 {
                                                Button {
                                                    appState.clipboardService.copyPlainText(ip, toastMessage: OmniL10n.locf("已复制 IP %@", "\(ip)"))
                                                } label: {
                                                    Text(ip)
                                                        .font(.system(size: 11, design: .monospaced))
                                                        .foregroundStyle(Color.accentColor)
                                                }
                                                .buttonStyle(.plain)
                                            }
                                        }

                                        HStack {
                                            Text("↓ \(SystemMetricsFormatter.formatRate(iface.downloadBps))")
                                                .font(.system(size: 13, weight: .semibold))
                                                .foregroundStyle(.green)
                                                .monospacedDigit()
                                            Spacer()
                                            Text("↑ \(SystemMetricsFormatter.formatRate(iface.uploadBps))")
                                                .font(.system(size: 13, weight: .semibold))
                                                .foregroundStyle(.orange)
                                                .monospacedDigit()
                                        }

                                        HStack {
                                            Text(OmniL10n.locf("本次会话：收 %@ · 发 %@", "\(SystemMetricsFormatter.formatBytes(iface.sessionReceivedBytes))", "\(SystemMetricsFormatter.formatBytes(iface.sessionSentBytes))"))
                                                .font(.system(size: 11))
                                                .foregroundStyle(.secondary)
                                                .monospacedDigit()
                                            Spacer()
                                            if let ip6 = iface.ipv6 {
                                                Text(ip6)
                                                    .font(.system(size: 9.5, design: .monospaced))
                                                    .foregroundStyle(.tertiary)
                                                    .lineLimit(1)
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // Processes / Connections / Diagnostics Section
                OmniCard(padding: 14) {
                    VStack(alignment: .leading, spacing: 12) {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: 12) {
                                OmniSegmentedControl(
                                    options: [
                                        (0, OmniL10n.locf("进程全维流量 (%@)", "\(traffic.processes.count)")),
                                        (1, OmniL10n.locf("活跃连接与出口 (%@)", "\(traffic.connections.count)")),
                                        (2, OmniL10n.loc("网络诊断与 IP 查询"))
                                    ],
                                    selection: $tab
                                )

                                Spacer(minLength: 8)

                                if tab != 2 {
                                    OmniSearchField(placeholder: OmniL10n.loc("过滤进程名、PID、端口或出口 IP…"), text: $searchQuery)
                                        .frame(width: 220)
                                }
                            }

                            VStack(alignment: .leading, spacing: 8) {
                                OmniSegmentedControl(
                                    options: [
                                        (0, OmniL10n.locf("进程全维流量 (%@)", "\(traffic.processes.count)")),
                                        (1, OmniL10n.locf("活跃连接与出口 (%@)", "\(traffic.connections.count)")),
                                        (2, OmniL10n.loc("网络诊断与 IP 查询"))
                                    ],
                                    selection: $tab
                                )
                                if tab != 2 {
                                    OmniSearchField(placeholder: OmniL10n.loc("过滤进程名、PID、端口或出口 IP…"), text: $searchQuery)
                                }
                            }
                        }

                        if tab == 0 {
                            HStack(spacing: 6) {
                                Text(OmniL10n.loc("排序:"))
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(.secondary)
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 5) {
                                        ForEach(ProcessTrafficSortMode.allCases) { item in
                                            let selected = processSortMode == item
                                            Button {
                                                if processSortMode == item {
                                                    processSortAscending.toggle()
                                                } else {
                                                    processSortMode = item
                                                    processSortAscending = item.defaultAscending
                                                }
                                            } label: {
                                                HStack(spacing: 3) {
                                                    Text(item.localizedTitle)
                                                    if selected {
                                                        Image(systemName: processSortAscending ? "chevron.up" : "chevron.down")
                                                            .font(.system(size: 8.5, weight: .bold))
                                                    }
                                                }
                                                .font(.system(size: 11, weight: selected ? .semibold : .medium))
                                                .padding(.horizontal, 9)
                                                .frame(height: 24)
                                                .background(Capsule().fill(selected ? Color.accentColor : OmniPalette.subtleSurface(colorScheme)))
                                                .foregroundStyle(selected ? .white : .primary)
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                }
                                Spacer()
                            }
                        }

                        if tab == 1 {
                            HStack(spacing: 8) {
                                ScrollView(.horizontal, showsIndicators: false) {
                                    HStack(spacing: 6) {
                                        ForEach(ConnectionFilter.allCases) { item in
                                            let selected = connectionFilter == item
                                            Button {
                                                connectionFilter = item
                                            } label: {
                                                Text(item.localizedTitle)
                                                    .font(.system(size: 11.5, weight: selected ? .semibold : .medium))
                                                    .padding(.horizontal, 10)
                                                    .frame(height: 26)
                                                    .background(Capsule().fill(selected ? Color.accentColor : OmniPalette.subtleSurface(colorScheme)))
                                                    .foregroundStyle(selected ? .white : .primary)
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                }

                                Menu {
                                    ForEach(ConnectionSortMode.allCases) { mode in
                                        Button {
                                            if connectionSortMode == mode {
                                                connectionSortAscending.toggle()
                                            } else {
                                                connectionSortMode = mode
                                                connectionSortAscending = true
                                            }
                                        } label: {
                                            HStack {
                                                Text(mode.localizedTitle)
                                                if connectionSortMode == mode {
                                                    Image(systemName: connectionSortAscending ? "chevron.up" : "chevron.down")
                                                }
                                            }
                                        }
                                    }
                                } label: {
                                    HStack(spacing: 4) {
                                        Text(OmniL10n.locf("按 %@ 排序", connectionSortMode.localizedTitle))
                                        Image(systemName: connectionSortAscending ? "chevron.up" : "chevron.down")
                                            .font(.system(size: 8.5, weight: .bold))
                                    }
                                    .font(.system(size: 11, weight: .medium))
                                    .padding(.horizontal, 9)
                                    .frame(height: 26)
                                    .background(RoundedRectangle(cornerRadius: 7).fill(OmniPalette.subtleSurface(colorScheme)))
                                }
                                .menuStyle(.borderlessButton)
                                .fixedSize()
                            }
                        }

                        Divider().opacity(0.5)

                        switch tab {
                        case 0: processesList
                        case 1: connectionsList
                        default: diagnosticsPane
                        }
                    }
                }
            }
            .padding(16)
        }
        .onAppear {
            if !didBeginDetail {
                didBeginDetail = true
                traffic.beginDetailObservation()
            }
            consumeSharedInspectedPID()
            consumeInbox()
        }
        .onChange(of: appState.toolInboxRevision(for: .trafficMonitor)) { _, _ in
            consumeInbox()
        }
        .onChange(of: appState.inspectedProcessPID) { _, _ in
            consumeSharedInspectedPID()
        }
        .task {
            appState.refreshProcessTopLists()
            await traffic.refreshProcessesAndConnections()
            if traffic.publicIPInfo == nil {
                await traffic.refreshPublicIP()
            }
        }
        .onDisappear {
            diagTask?.cancel()
            diagTask = nil
            if didBeginDetail {
                didBeginDetail = false
                traffic.endDetailObservation()
            }
        }
        .sheet(item: inspectedBinding) { wrapper in
            ProcessDetailInspectorSheet(appState: appState, pid: wrapper.id) {
                inspectedPID = nil
            }
        }
        .alert(
            OmniL10n.loc("确认结束联网进程？"),
            isPresented: Binding(
                get: { pendingKill != nil },
                set: { if !$0 { pendingKill = nil } }
            )
        ) {
            Button(OmniL10n.loc("取消"), role: .cancel) { pendingKill = nil }
            Button(OmniL10n.loc("结束进程"), role: .destructive) {
                if let target = pendingKill {
                    pendingKill = nil
                    appState.killAnyProcess(pid: target.pid, name: target.name, force: false)
                }
            }
            Button(OmniL10n.loc("强制结束 (SIGKILL)"), role: .destructive) {
                if let target = pendingKill {
                    pendingKill = nil
                    appState.killAnyProcess(pid: target.pid, name: target.name, force: true)
                }
            }
        } message: {
            if let target = pendingKill {
                Text(OmniL10n.locf("将终止进程「%@」(PID %@)。", "\(target.name)", "\(target.pid)"))
            }
        }
    }

    private func topologyBadge(label: String, value: String, color: Color) -> some View {
        Button {
            appState.clipboardService.copyPlainText(value, toastMessage: OmniL10n.locf("已复制 %@", "\(value)"))
        } label: {
            HStack(spacing: 6) {
                OmniBadge(text: label, color: color)
                Text(value)
                    .font(.system(size: 11, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 7).fill(OmniPalette.subtleSurface(colorScheme)))
        }
        .buttonStyle(.plain)
        .help(OmniL10n.locf("点击复制 %@", "\(value)"))
    }

    private func summaryCard(title: String, value: String, sub: String, icon: String, color: Color) -> some View {
        OmniCard(padding: 13) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: icon)
                        .foregroundStyle(color)
                    Text(title)
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                Text(value)
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .monospacedDigit()
                Text(sub)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
                    .monospacedDigit()
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private var processesList: some View {
        if filteredProcesses.isEmpty {
            OmniEmptyState(
                icon: "waveform.path.ecg",
                title: OmniL10n.loc("暂无匹配的进程流量数据"),
                subtitle: OmniL10n.loc("可调整筛选条件或点击右上角「刷新进程与端口」重新采集")
            )
        } else {
            let maxBytes = max(1, filteredProcesses.map(\.totalCombinedBytes).max() ?? 1)
            let resourceByPID = Dictionary(appState.processCatalog.map { ($0.pid, $0) }, uniquingKeysWith: { first, _ in first })

            LazyVStack(spacing: 6) {
                ForEach(filteredProcesses.prefix(50)) { proc in
                    let res = resourceByPID[proc.pid]
                    HStack(spacing: 12) {
                        ProcessIconView(pid: proc.pid, size: 22)

                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Text(proc.processName)
                                    .font(.system(size: 13, weight: .semibold))
                                Text("PID \(proc.pid)")
                                    .font(.system(size: 10.5, design: .monospaced))
                                    .foregroundStyle(.tertiary)

                                if let res {
                                    OmniBadge(
                                        text: String(format: "CPU %.1f%% · %@", res.cpuPercent, SystemMetricsFormatter.formatBytes(res.memoryBytes)),
                                        color: .blue
                                    )
                                }
                                if !proc.protocols.isEmpty {
                                    OmniBadge(text: proc.protocols.joined(separator: "/"), color: .secondary)
                                }
                                if !proc.listeningPorts.isEmpty {
                                    OmniBadge(
                                        text: proc.listeningPorts.prefix(3).map { ":\($0)" }.joined(separator: " "),
                                        color: .cyan
                                    )
                                }
                                if proc.connectionCount > 0 {
                                    OmniBadge(text: OmniL10n.locf("%@ 连接", "\(proc.connectionCount)"), color: .green)
                                }
                            }

                            HStack(spacing: 10) {
                                if proc.totalCombinedBytes > 0 {
                                    ProgressView(value: Double(proc.totalCombinedBytes) / Double(maxBytes))
                                        .tint(.green)
                                        .frame(width: 160)
                                }
                                if !proc.remoteEndpointsPreview.isEmpty {
                                    Text(OmniL10n.locf("出口: %@", "\(proc.remoteEndpointsPreview.prefix(2).joined(separator: ", "))"))
                                        .font(.system(size: 10.5, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                        }

                        Spacer()

                        VStack(alignment: .trailing, spacing: 2) {
                            HStack(spacing: 12) {
                                Text("↓ \(SystemMetricsFormatter.formatRate(proc.downloadBps))")
                                    .foregroundStyle(.green)
                                Text("↑ \(SystemMetricsFormatter.formatRate(proc.uploadBps))")
                                    .foregroundStyle(.orange)
                            }
                            .font(.system(size: 12, weight: .semibold))
                            .monospacedDigit()

                            if proc.totalCombinedBytes > 0 {
                                Text(OmniL10n.locf("累计收 %@ · 发 %@", "\(SystemMetricsFormatter.formatBytes(proc.totalBytesIn))", "\(SystemMetricsFormatter.formatBytes(proc.totalBytesOut))"))
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                        }

                        if proc.pid != ProcessInfo.processInfo.processIdentifier {
                            OmniActionButton(title: OmniL10n.loc("结束"), role: .destructive, height: 22) {
                                pendingKill = (proc.pid, proc.processName)
                            }
                        }
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.035)))
                    .contentShape(Rectangle())
                    .onTapGesture {
                        inspectedPID = proc.pid
                    }
                    .help(OmniL10n.loc("点击查看进程全部端口、连接与出口 IP 归属地"))
                }
            }
        }
    }

    @ViewBuilder
    private var connectionsList: some View {
        if filteredConnections.isEmpty {
            OmniEmptyState(
                icon: "network.slash",
                title: OmniL10n.loc("当前未检测到匹配的 TCP/UDP Socket 连接"),
                subtitle: OmniL10n.loc("可切换路由过滤标签或清除搜索词后重试")
            )
        } else {
            LazyVStack(spacing: 5) {
                ForEach(filteredConnections.prefix(80)) { conn in
                    let cleanIP = NetworkDiagnosticsEngine.stripBracketsAndScope(conn.remoteAddress)
                    let geoLabel = traffic.localizedGeoLabel(for: cleanIP, lang: appState.appLanguage)
                        ?? conn.localizedRouteBadge(lang: appState.appLanguage)

                    HStack(spacing: 10) {
                        ProcessIconView(pid: conn.pid, size: 18)

                        VStack(alignment: .leading, spacing: 1) {
                            Text(conn.processName)
                                .font(.system(size: 12.5, weight: .semibold))
                                .lineLimit(1)
                            Text("PID \(conn.pid)")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(.tertiary)
                        }
                        .frame(width: 125, alignment: .leading)
                        .contentShape(Rectangle())
                        .onTapGesture {
                            inspectedPID = conn.pid
                        }

                        OmniBadge(text: conn.protocolName, color: conn.protocolName == "TCP" ? .blue : .orange)

                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 5) {
                                Text(conn.localEndpoint)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                Image(systemName: "arrow.right")
                                    .font(.system(size: 9.5))
                                    .foregroundStyle(.tertiary)
                                Text(conn.remoteEndpoint)
                                    .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
                                    .lineLimit(1)
                                OmniBadge(text: conn.serviceHint, color: .secondary)
                            }
                            HStack(spacing: 6) {
                                Text(geoLabel)
                                    .font(.system(size: 10.5, weight: .medium))
                                    .foregroundStyle(conn.routeKind == .proxied ? .purple : .secondary)
                                Text("· \(conn.ipVersion)")
                                    .font(.system(size: 10))
                                    .foregroundStyle(.tertiary)
                            }
                        }

                        Spacer()

                        OmniBadge(
                            text: conn.state,
                            color: conn.state == "ESTABLISHED" ? .green : (conn.state == "SYN_SENT" ? .orange : .secondary)
                        )

                        CopyActionButton(
                            title: "IP",
                            valueToCopy: cleanIP.isEmpty ? conn.remoteEndpoint : cleanIP,
                            toastMessage: OmniL10n.locf("已复制 %@", "\(cleanIP.isEmpty ? conn.remoteEndpoint : cleanIP)")
                        )
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 7).fill(Color.primary.opacity(0.035)))
                }
            }
        }
    }

    private var diagnosticsPane: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                OmniTextField(placeholder: OmniL10n.loc("主机域名或 IP（如 github.com / 203.0.113.42）"), text: $diagHost)
                    .onSubmit { runDiagnostics() }

                Text(OmniL10n.loc("TCP 端口"))
                    .font(OmniFont.secondary)
                    .foregroundStyle(.secondary)
                OmniTextField(placeholder: "443", text: $diagPortText)
                    .frame(width: 72)
                    .onSubmit { runDiagnostics() }

                OmniActionButton(title: isDiagnosing ? OmniL10n.loc("检测中…") : OmniL10n.loc("全面诊断"), systemImage: "bolt.horizontal.fill", role: .primary) {
                    runDiagnostics()
                }
                .disabled(isDiagnosing || diagHost.trimmingCharacters(in: .whitespaces).isEmpty)

                if appState.isAIReady && (pingSummary != nil || dnsResult != nil) {
                    OmniActionButton(title: OmniL10n.loc("AI 网络诊断"), systemImage: "sparkles", role: .secondary) {
                        triggerAINetworkDiagnosis()
                    }
                }
            }

            HStack(alignment: .top, spacing: 12) {
                if let ping = pingSummary {
                    OmniCard(padding: 12) {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(OmniL10n.loc("连续 4 次 TCP Ping"))
                                    .font(.system(size: 12.5, weight: .semibold))
                                Spacer()
                                OmniBadge(
                                    text: ping.reachableCount > 0 ? OmniL10n.locf("%@/4 成功 · %@ms", "\(ping.reachableCount)", "\(ping.avgMs)") : OmniL10n.loc("不可达"),
                                    color: ping.reachableCount > 0 ? .green : .red,
                                    showDot: true
                                )
                            }
                            Text("\(testedHost):\(testedPort)")
                                .font(.system(size: 12, design: .monospaced))
                                .foregroundStyle(.secondary)
                            if ping.reachableCount > 0 {
                                Text(OmniL10n.locf("最小 %@ms · 平均 %@ms · 最大 %@ms", "\(ping.minMs)", "\(ping.avgMs)", "\(ping.maxMs)"))
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .foregroundStyle(.primary)
                            } else if let err = ping.lastError {
                                Text(err).font(.caption).foregroundStyle(.red)
                            }
                        }
                    }
                }

                if let dns = dnsResult {
                    OmniCard(padding: 12) {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(OmniL10n.loc("DNS 解析结果"))
                                    .font(.system(size: 12.5, weight: .semibold))
                                Spacer()
                                OmniBadge(text: "\(dns.latencyMs) ms", color: .blue)
                            }
                            if let err = dns.errorMessage {
                                Text(err).font(.caption).foregroundStyle(.red)
                            } else {
                                if !dns.ipv4Addresses.isEmpty {
                                    Text("A (IPv4): " + dns.ipv4Addresses.joined(separator: ", "))
                                        .font(.system(size: 11.5, design: .monospaced))
                                        .textSelection(.enabled)
                                }
                                if !dns.ipv6Addresses.isEmpty {
                                    Text("AAAA (IPv6): " + dns.ipv6Addresses.joined(separator: ", "))
                                        .font(.system(size: 11.5, design: .monospaced))
                                        .textSelection(.enabled)
                                }
                            }
                        }
                    }
                }

                if let geo = resolvedGeoResult {
                    OmniCard(padding: 12) {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(OmniL10n.loc("目标 IP 归属地详情"))
                                    .font(.system(size: 12.5, weight: .semibold))
                                Spacer()
                                OmniBadge(text: geo.asn.isEmpty ? geo.countryCode : geo.asn, color: .teal)
                            }
                            Text("\(geo.flagEmoji) \(geo.ip)")
                                .font(.system(size: 13, weight: .bold, design: .monospaced))
                                .textSelection(.enabled)
                            Text(OmniL10n.locf("位置：%@", "\(geo.compactGeoSummary)"))
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                            if !geo.timezone.isEmpty {
                                Text(OmniL10n.locf("时区：%@", "\(geo.timezone)"))
                                    .font(.system(size: 11))
                                    .foregroundStyle(.tertiary)
                            }
                        }
                    }
                }
            }
        }
    }

    private func consumeInbox() {
        let rev = appState.toolInboxRevision(for: .trafficMonitor)
        guard rev != lastConsumedInboxRev else { return }
        lastConsumedInboxRev = rev
        guard let host = appState.latestToolInput(for: .trafficMonitor)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
            !host.isEmpty else { return }
        diagHost = host
        tab = 2
        runDiagnostics()
    }

    private func triggerAINetworkDiagnosis() {
        let pingDesc = pingSummary.map {
            "TCP \($0.reachableCount)/4 ok (min \($0.minMs)ms, avg \($0.avgMs)ms, max \($0.maxMs)ms, err: \($0.lastError ?? "none"))"
        } ?? "none"
        let dnsDesc = dnsResult.map {
            "DNS A=[\($0.ipv4Addresses.joined(separator: ","))], AAAA=[\($0.ipv6Addresses.joined(separator: ","))], err=\($0.errorMessage ?? "none")"
        } ?? "none"
        let geoDesc = resolvedGeoResult.map { "\($0.ip) (\($0.compactGeoSummary), ASN \($0.asn))" } ?? "none"
        let report = """
        Target: \(testedHost):\(testedPort)
        Local Interface: \(appState.metrics.localIPAddress) (\(appState.metrics.primaryInterface)) | Gateway: \(traffic.gatewayIP ?? "-") | DNS: \(traffic.dnsServers.joined(separator: ", "))
        Public Egress: \(traffic.publicIPInfo?.ip ?? "-") (\(traffic.publicIPInfo?.compactGeoSummary ?? "-"))
        \(pingDesc)
        \(dnsDesc)
        Resolved Target Geo: \(geoDesc)
        """
        omniAskAI?(.explainError, OmniL10n.locf("请根据以下网络连通性遥测数据诊断延迟来源、DNS 或代理异常，并给出排查建议：\n%@", report))
    }

    private func runDiagnostics() {
        let host = diagHost.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !host.isEmpty else { return }
        let portTrimmed = diagPortText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let parsedPort = Int(portTrimmed), (1...65535).contains(parsedPort) else {
            ToastHUDController.shared.show(message: OmniL10n.loc("请输入有效的 TCP 端口 (1-65535)"), symbol: "exclamationmark.triangle.fill", accent: .orange)
            return
        }
        diagTask?.cancel()
        let port = UInt16(parsedPort)
        testedHost = host
        testedPort = port
        pingSummary = nil
        dnsResult = nil
        resolvedGeoResult = nil
        isDiagnosing = true

        diagTask = Task {
            async let ping = NetworkDiagnosticsEngine.multiTCPPing(host: host, port: port, count: 4)
            async let dns = NetworkDiagnosticsEngine.dnsLookup(host: host)
            let (p, d) = await (ping, dns)
            guard !Task.isCancelled else { return }
            pingSummary = p
            dnsResult = d
            let targetIP = d.ipv4Addresses.first ?? d.ipv6Addresses.first ?? host
            let geo = await NetworkDiagnosticsEngine.lookupIPGeolocation(ip: targetIP)
            guard !Task.isCancelled else { return }
            resolvedGeoResult = geo
            isDiagnosing = false
        }
    }
}
