import AppKit
import Charts
import OmniKitCore
import SwiftUI
import UniformTypeIdentifiers

struct SystemMonitorView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.omniAskAI) private var omniAskAI
    @Environment(\.omniOpenTool) private var omniOpenTool
    let appState: AppState

    @State private var processQuery = ""
    @State private var sortMode: ProcessSortMode = .cpu
    @State private var sortAscending = false
    @State private var filterNetworkOnly = false
    @State private var filterPortsOnly = false
    @State private var isListPaused = false
    @State private var isHoveringProcessTable = false
    @State private var frozenRows: [UnifiedProcessRowData] = []
    @State private var pendingKill: (pid: Int32, name: String, user: String)?
    @State private var inspectedPID: Int32?
    @State private var didBeginDetail = false

    enum ProcessSortMode: String, CaseIterable, Identifiable {
        case cpu = "CPU"
        case gpu = "GPU"
        case memory = "内存"
        case network = "流量"
        case disk = "磁盘"
        case ports = "端口"
        case connections = "连接数"
        case name = "进程名"
        case pid = "PID"

        var id: String { rawValue }
        var localizedTitle: String { OmniL10n.loc(rawValue) }
        var defaultAscending: Bool { self == .name || self == .pid }
    }

    private func toggleSort(_ mode: ProcessSortMode) {
        if sortMode == mode {
            sortAscending.toggle()
        } else {
            sortMode = mode
            sortAscending = mode.defaultAscending
        }
    }

    private struct InspectedPIDWrapper: Identifiable {
        let id: Int32
    }

    private var traffic: NetworkTrafficService {
        appState.trafficService
    }

    private var tabBinding: Binding<Int> {
        Binding(
            get: { appState.systemMonitorTab },
            set: { appState.systemMonitorTab = $0 }
        )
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

    private struct UnifiedProcessRowData: Identifiable {
        let id: Int32
        let resource: ProcessResourceSample
        let traffic: ProcessTrafficInfo?
        let ports: [PortEntry]
        let connections: [NetworkConnectionEntry]
        let protocols: [String]
        let primaryRemoteLabel: String?
        let primaryRemoteGeo: String?
    }

    private var liveMergedProcesses: [UnifiedProcessRowData] {
        let trafficByPID = Dictionary(traffic.processes.map { ($0.pid, $0) }, uniquingKeysWith: { first, _ in first })

        var portsMap: [String: PortEntry] = [:]
        for p in traffic.discoveredPorts { portsMap[p.id] = p }
        for p in appState.listeningPorts { portsMap[p.id] = p }
        let portsByPID = Dictionary(grouping: portsMap.values, by: \.pid)
        let connsByPID = Dictionary(grouping: traffic.connections, by: \.pid)

        var merged: [UnifiedProcessRowData] = []
        let catalogPIDs = Set(appState.processCatalog.map(\.pid))

        for sample in appState.processCatalog {
            let t = trafficByPID[sample.pid]
            let pList = (portsByPID[sample.pid] ?? []).sorted { $0.port < $1.port }
            let cList = connsByPID[sample.pid] ?? []
            var protoSet = Set(t?.protocols ?? [])
            for p in pList { protoSet.insert(p.protocolName) }
            for c in cList { protoSet.insert(c.protocolName) }

            let bestConn = cList.first(where: { $0.routeKind == .publicNet }) ?? cList.first
            let remoteLabel = bestConn.map { c in
                c.remoteAddress.isEmpty ? c.remoteEndpoint : "\(c.remoteAddress):\(c.remotePort)"
            }
            let remoteGeo: String? = bestConn.map { c in
                let ip = NetworkDiagnosticsEngine.stripBracketsAndScope(c.remoteAddress)
                return traffic.localizedGeoLabel(for: ip, lang: appState.appLanguage) ?? c.localizedRouteBadge(lang: appState.appLanguage)
            }

            merged.append(UnifiedProcessRowData(
                id: sample.pid,
                resource: sample,
                traffic: t,
                ports: pList,
                connections: cList,
                protocols: Array(protoSet).sorted(),
                primaryRemoteLabel: remoteLabel,
                primaryRemoteGeo: remoteGeo
            ))
        }

        // Include any active network/port PIDs not in catalog
        for t in traffic.processes where !catalogPIDs.contains(t.pid) {
            let pList = (portsByPID[t.pid] ?? []).sorted { $0.port < $1.port }
            let cList = connsByPID[t.pid] ?? []
            var protoSet = Set(t.protocols)
            for p in pList { protoSet.insert(p.protocolName) }
            for c in cList { protoSet.insert(c.protocolName) }
            let bestConn = cList.first(where: { $0.routeKind == .publicNet }) ?? cList.first
            let remoteLabel = bestConn.map { $0.remoteAddress.isEmpty ? $0.remoteEndpoint : "\($0.remoteAddress):\($0.remotePort)" }
            let remoteGeo: String? = bestConn.map {
                let ip = NetworkDiagnosticsEngine.stripBracketsAndScope($0.remoteAddress)
                return traffic.localizedGeoLabel(for: ip, lang: appState.appLanguage) ?? $0.localizedRouteBadge(lang: appState.appLanguage)
            }
            merged.append(UnifiedProcessRowData(
                id: t.pid,
                resource: ProcessResourceSample(pid: t.pid, name: t.processName, cpuPercent: 0, memoryBytes: 0, threadCount: 0),
                traffic: t,
                ports: pList,
                connections: cList,
                protocols: Array(protoSet).sorted(),
                primaryRemoteLabel: remoteLabel,
                primaryRemoteGeo: remoteGeo
            ))
        }

        return merged
    }

    private var displayedProcesses: [UnifiedProcessRowData] {
        let baseRows = (isListPaused || isHoveringProcessTable) && !frozenRows.isEmpty ? frozenRows : liveMergedProcesses
        let q = processQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = baseRows.filter { item in
            if filterNetworkOnly && item.connections.isEmpty && (item.traffic?.downloadBps ?? 0) + (item.traffic?.uploadBps ?? 0) <= 0 {
                return false
            }
            if filterPortsOnly && item.ports.isEmpty {
                return false
            }
            guard !q.isEmpty else { return true }
            if item.resource.name.lowercased().contains(q)
                || String(item.id).contains(q)
                || item.resource.executablePath.lowercased().contains(q)
                || item.ports.contains(where: { String($0.port).contains(q) })
                || item.connections.contains(where: { $0.remoteEndpoint.lowercased().contains(q) }) {
                return true
            }
            return false
        }

        return filtered.sorted { a, b in
            let asc = sortAscending
            func compareOrdered<T: Comparable>(_ lhs: T, _ rhs: T) -> Bool? {
                guard lhs != rhs else { return nil }
                return asc ? (lhs < rhs) : (lhs > rhs)
            }

            switch sortMode {
            case .name:
                let cmp = a.resource.name.localizedCaseInsensitiveCompare(b.resource.name)
                if cmp != .orderedSame {
                    return asc ? (cmp == .orderedAscending) : (cmp == .orderedDescending)
                }
            case .pid:
                if let r = compareOrdered(a.id, b.id) { return r }
            case .cpu:
                if let r = compareOrdered(a.resource.cpuPercent, b.resource.cpuPercent) { return r }
            case .gpu:
                if let r = compareOrdered(a.resource.gpuPercent, b.resource.gpuPercent) { return r }
            case .memory:
                if let r = compareOrdered(a.resource.memoryBytes, b.resource.memoryBytes) { return r }
            case .disk:
                let aDisk = a.resource.diskReadBps + a.resource.diskWriteBps
                let bDisk = b.resource.diskReadBps + b.resource.diskWriteBps
                if let r = compareOrdered(aDisk, bDisk) { return r }
                let aCum = a.resource.diskReadBytes + a.resource.diskWriteBytes
                let bCum = b.resource.diskReadBytes + b.resource.diskWriteBytes
                if let r = compareOrdered(aCum, bCum) { return r }
            case .network:
                let aNet = (a.traffic?.downloadBps ?? 0) + (a.traffic?.uploadBps ?? 0)
                let bNet = (b.traffic?.downloadBps ?? 0) + (b.traffic?.uploadBps ?? 0)
                if let r = compareOrdered(aNet, bNet) { return r }
                if let r = compareOrdered(a.traffic?.totalCombinedBytes ?? 0, b.traffic?.totalCombinedBytes ?? 0) { return r }
            case .ports:
                let aCount = a.ports.count
                let bCount = b.ports.count
                if let r = compareOrdered(aCount, bCount) { return r }
                let aFirst = a.ports.first?.port ?? (asc ? Int.max : 0)
                let bFirst = b.ports.first?.port ?? (asc ? Int.max : 0)
                if let r = compareOrdered(aFirst, bFirst) { return r }
            case .connections:
                let aCount = a.connections.count
                let bCount = b.connections.count
                if let r = compareOrdered(aCount, bCount) { return r }
            }

            if a.resource.cpuPercent != b.resource.cpuPercent {
                return a.resource.cpuPercent > b.resource.cpuPercent
            }
            if a.resource.memoryBytes != b.resource.memoryBytes {
                return a.resource.memoryBytes > b.resource.memoryBytes
            }
            return a.id < b.id
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Top Controls Bar
            HStack(spacing: 12) {
                OmniSegmentedControl(
                    options: [
                        (0, appState.t("系统概览", "Overview")),
                        (1, OmniL10n.locf("全维进程监控 (%@)", "\(appState.processCatalog.count)"))
                    ],
                    selection: tabBinding
                )

                if appState.systemMonitorTab == 1 && isListPaused {
                    OmniBadge(text: OmniL10n.loc("进程列表已暂停"), color: .orange, showDot: true)
                } else {
                    OmniBadge(text: appState.t("实时遥测 · 1.5s 采样", "Live Telemetry · 1.5s"), color: .blue, showDot: true)
                }

                Spacer()

                if appState.isAIReady {
                    OmniActionButton(title: OmniL10n.loc("AI 系统体检"), systemImage: "sparkles", role: .secondary, height: 28) {
                        triggerAIHealthCheck()
                    }
                }

                OmniActionButton(title: OmniL10n.loc("立即采样"), systemImage: "arrow.clockwise", role: .secondary, height: 28) {
                    appState.sampleOnce()
                    appState.refreshProcessTopLists()
                    Task {
                        await traffic.refreshProcessesAndConnections()
                        await appState.refreshPorts()
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)

            Divider().opacity(0.5)

            if appState.systemMonitorTab == 0 {
                overviewScrollView
            } else {
                unifiedProcessWorkbench
            }
        }
        .onAppear {
            if !didBeginDetail {
                didBeginDetail = true
                traffic.beginDetailObservation()
            }
            consumeSharedInspectedPID()
            appState.refreshProcessTopLists()
            Task {
                await traffic.refreshProcessesAndConnections()
                await appState.refreshPorts()
            }
        }
        .onChange(of: appState.inspectedProcessPID) { _, _ in
            consumeSharedInspectedPID()
        }
        .onDisappear {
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
            OmniL10n.loc("确认结束进程？"),
            isPresented: Binding(
                get: { pendingKill != nil },
                set: { if !$0 { pendingKill = nil } }
            )
        ) {
            Button(OmniL10n.loc("取消"), role: .cancel) { pendingKill = nil }
            Button(OmniL10n.loc("结束进程"), role: .destructive) {
                if let target = pendingKill {
                    pendingKill = nil
                    frozenRows.removeAll { $0.id == target.pid }
                    appState.killAnyProcess(pid: target.pid, name: target.name, force: false)
                }
            }
            Button(OmniL10n.loc("强制结束 (SIGKILL)"), role: .destructive) {
                if let target = pendingKill {
                    pendingKill = nil
                    frozenRows.removeAll { $0.id == target.pid }
                    appState.killAnyProcess(pid: target.pid, name: target.name, force: true)
                }
            }
        } message: {
            if let target = pendingKill {
                let isCritical = target.pid < 100 || target.user == "root"
                Text(isCritical
                    ? OmniL10n.locf("⚠️ 「%@」(PID %@ / %@) 为系统关键或 root 进程，强行终止可能导致系统或桌面异常！", "\(target.name)", "\(target.pid)", target.user)
                    : OmniL10n.locf("将终止进程「%@」(PID %@)。若常规退出无效可选择 SIGKILL。", "\(target.name)", "\(target.pid)"))
            }
        }
    }

    // MARK: - Overview Tab

    private var overviewScrollView: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                // Hardware & Network Topology Strip
                OmniCard(padding: 13) {
                    VStack(spacing: 10) {
                        HStack(spacing: 18) {
                            HStack(spacing: 10) {
                                ZStack {
                                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                                        .fill(Color.blue.opacity(0.16))
                                        .frame(width: 36, height: 36)
                                    Image(systemName: "laptopcomputer")
                                        .font(.system(size: 16, weight: .semibold))
                                        .foregroundStyle(.blue)
                                }
                                VStack(alignment: .leading, spacing: 1.5) {
                                    Text("\(appState.metrics.cpuBrand) · \(appState.metrics.modelIdentifier)")
                                        .font(.system(size: 13.5, weight: .semibold))
                                        .lineLimit(1)
                                    Text(OmniL10n.locf("%@P + %@E 核心 · 已运行 %@", lang: appState.appLanguage, "\(appState.metrics.performanceCores)", "\(appState.metrics.efficiencyCores)", SystemMetricsFormatter.formatUptime(appState.metrics.uptimeSeconds, lang: appState.appLanguage)))
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)
                                        .monospacedDigit()
                                        .lineLimit(1)
                                }
                            }

                            Spacer(minLength: 8)

                            HStack(spacing: 8) {
                                Text(String(format: "Load Avg: %.2f  %.2f  %.2f", appState.metrics.loadAverage1m, appState.metrics.loadAverage5m, appState.metrics.loadAverage15m))
                                    .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.85)
                                OmniBadge(
                                    text: appState.metrics.thermalStateLabel,
                                    color: ProcessInfo.processInfo.thermalState == .nominal ? .green : .orange,
                                    showDot: true
                                )
                            }
                            .layoutPriority(1)
                        }

                        Divider().opacity(0.4)

                        // Intranet + Tunnel + Public GeoIP Strip
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 8) {
                                ipChip(
                                    badge: OmniL10n.loc("内网"),
                                    badgeColor: .cyan,
                                    value: "\(appState.metrics.localIPAddress)\(appState.metrics.primaryInterface != "—" ? " (\(appState.metrics.primaryInterface))" : "")",
                                    copyValue: appState.metrics.localIPAddress
                                )

                                if let vpnIP = appState.metrics.vpnIPAddress {
                                    ipChip(
                                        badge: appState.metrics.vpnInterface ?? "TUN",
                                        badgeColor: .purple,
                                        value: vpnIP,
                                        copyValue: vpnIP
                                    )
                                }

                                if let gw = traffic.gatewayIP, !gw.isEmpty {
                                    ipChip(
                                        badge: OmniL10n.loc("网关"),
                                        badgeColor: .secondary,
                                        value: gw,
                                        copyValue: gw
                                    )
                                }

                                Spacer(minLength: 0)
                            }

                            if traffic.publicIPInfo != nil || (traffic.domesticIPInfo != nil && traffic.domesticIPInfo?.ip != traffic.publicIPInfo?.ip) {
                                HStack(spacing: 8) {
                                    if let ip = traffic.publicIPInfo {
                                        ipChip(
                                            badge: OmniL10n.loc("出口"),
                                            badgeColor: .green,
                                            value: "\(ip.flagEmoji) \(ip.ip) · \(ip.compactGeoSummary)",
                                            copyValue: ip.ip
                                        )
                                    }

                                    if let dom = traffic.domesticIPInfo, dom.ip != traffic.publicIPInfo?.ip {
                                        ipChip(
                                            badge: OmniL10n.loc("直连"),
                                            badgeColor: .blue,
                                            value: "\(dom.flagEmoji) \(dom.ip) · \(dom.compactGeoSummary)",
                                            copyValue: dom.ip
                                        )
                                    }

                                    Spacer(minLength: 0)
                                }
                            }
                        }
                    }
                }

                // 5 Ring Gauges (CPU, GPU, Memory, Disk, Battery)
                HStack(spacing: 12) {
                    OmniCard {
                        OmniRingGauge(
                            progress: appState.metrics.cpuTotal,
                            valueText: SystemMetricsFormatter.formatPercent(appState.metrics.cpuTotal),
                            label: OmniL10n.loc("CPU 负载"),
                            sublabel: String(format: OmniL10n.loc("用户 %.0f%% · 系统 %.0f%%"), appState.metrics.cpuUser * 100, appState.metrics.cpuSystem * 100),
                            tint: .blue
                        )
                        .frame(maxWidth: .infinity)
                    }

                    OmniCard {
                        OmniRingGauge(
                            progress: appState.metrics.gpuUtilizationPercent / 100.0,
                            valueText: String(format: "%.0f%%", appState.metrics.gpuUtilizationPercent),
                            label: OmniL10n.loc("GPU 占用"),
                            sublabel: String(format: OmniL10n.loc("渲染 %.0f%% · Tiler %.0f%%"), appState.metrics.gpuRendererPercent, appState.metrics.gpuTilerPercent),
                            tint: .cyan
                        )
                        .frame(maxWidth: .infinity)
                    }

                    OmniCard {
                        OmniRingGauge(
                            progress: appState.metrics.memoryPressureRatio,
                            valueText: SystemMetricsFormatter.formatPercent(appState.metrics.memoryPressureRatio),
                            label: OmniL10n.loc("内存占用"),
                            sublabel: "\(SystemMetricsFormatter.formatBytes(appState.metrics.memoryUsedBytes)) / \(SystemMetricsFormatter.formatBytes(appState.metrics.memoryTotalBytes))",
                            tint: .purple
                        )
                        .frame(maxWidth: .infinity)
                    }

                    OmniCard {
                        OmniRingGauge(
                            progress: appState.metrics.diskUsageRatio,
                            valueText: SystemMetricsFormatter.formatPercent(appState.metrics.diskUsageRatio),
                            label: OmniL10n.loc("磁盘空间"),
                            sublabel: "\(SystemMetricsFormatter.formatBytes(appState.metrics.diskUsedBytes)) / \(SystemMetricsFormatter.formatBytes(appState.metrics.diskTotalBytes))",
                            tint: .teal
                        )
                        .frame(maxWidth: .infinity)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture {
                        omniOpenTool?(.diskLens, nil)
                    }
                    .help(OmniL10n.loc("点击打开磁盘空间透视"))

                    OmniCard {
                        if appState.metrics.hasBattery {
                            let healthStr = appState.metrics.batteryHealthPercent.map { String(format: OmniL10n.loc("健康 %.0f%%"), $0) } ?? OmniL10n.loc("电池")
                            let cycleStr = appState.metrics.batteryCycleCount.map { OmniL10n.locf("%@ 次循环", "\($0)") } ?? ""
                            OmniRingGauge(
                                progress: appState.metrics.batteryPercent / 100.0,
                                valueText: String(format: "%.0f%%", appState.metrics.batteryPercent),
                                label: appState.metrics.isCharging ? OmniL10n.loc("正在充电") : (appState.metrics.isPluggedIn ? OmniL10n.loc("电源供电") : OmniL10n.loc("使用电池")),
                                sublabel: [healthStr, cycleStr].filter { !$0.isEmpty }.joined(separator: " · "),
                                tint: appState.metrics.batteryPercent < 20 ? .red : .green
                            )
                            .frame(maxWidth: .infinity)
                        } else {
                            OmniRingGauge(
                                progress: 1.0,
                                valueText: "AC",
                                label: OmniL10n.loc("桌面电源"),
                                sublabel: OmniL10n.loc("交流供电"),
                                tint: .green
                            )
                            .frame(maxWidth: .infinity)
                        }
                    }
                }

                // Battery, Power & Thermal Telemetry Strip (all Macs show system/chip power & temperatures when available)
                if appState.metrics.hasBattery
                    || appState.metrics.cpuTemperatureC != nil
                    || appState.metrics.gpuTemperatureC != nil
                    || appState.metrics.systemPowerWatts != nil
                    || appState.metrics.socCPUPowerWatts != nil {
                    OmniCard(padding: 12) {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 18) {
                                if appState.metrics.hasBattery {
                                    Label(OmniL10n.loc("电池与功耗遥测"), systemImage: "battery.100.bolt")
                                        .font(.system(size: 12.5, weight: .semibold))
                                        .foregroundStyle(.green)
                                    if let cycles = appState.metrics.batteryCycleCount {
                                        Text(OmniL10n.locf("循环次数：%@", "\(cycles)"))
                                            .font(.system(size: 12))
                                            .monospacedDigit()
                                    }
                                    if let health = appState.metrics.batteryHealthPercent {
                                        Text(String(format: OmniL10n.loc("最大容量健康度：%.1f%%"), health))
                                            .font(.system(size: 12))
                                            .monospacedDigit()
                                    }
                                    if let temp = appState.metrics.batteryTemperatureC {
                                        Text(String(format: OmniL10n.loc("电池温度：%.1f°C"), temp))
                                            .font(.system(size: 12))
                                            .monospacedDigit()
                                    }
                                } else {
                                    Label(OmniL10n.loc("芯片功耗与温度"), systemImage: "bolt.fill")
                                        .font(.system(size: 12.5, weight: .semibold))
                                        .foregroundStyle(.orange)
                                }
                                if let sysWatts = appState.metrics.systemPowerWatts ?? appState.metrics.batteryPowerWatts {
                                    Text(String(format: OmniL10n.loc("整机功耗：%.1f W"), sysWatts))
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundStyle(sysWatts >= 35 ? .orange : .primary)
                                        .monospacedDigit()
                                        .contentTransition(.numericText())
                                }
                                if let adapterW = appState.metrics.adapterWatts {
                                    Text(OmniL10n.locf("电源适配器：%@ W", "\(adapterW)"))
                                        .font(.system(size: 12))
                                        .foregroundStyle(.secondary)
                                        .monospacedDigit()
                                }
                                if let cpuW = appState.metrics.socCPUPowerWatts {
                                    Text(String(format: "CPU %.1fW", cpuW))
                                        .font(.system(size: 12))
                                        .monospacedDigit()
                                        .contentTransition(.numericText())
                                }
                                if let gpuW = appState.metrics.socGPUPowerWatts {
                                    Text(String(format: "GPU %.1fW", gpuW))
                                        .font(.system(size: 12))
                                        .monospacedDigit()
                                        .contentTransition(.numericText())
                                }
                                if let aneW = appState.metrics.socANEPowerWatts, aneW > 0.05 {
                                    Text(String(format: "ANE %.1fW", aneW))
                                        .font(.system(size: 12))
                                        .monospacedDigit()
                                        .contentTransition(.numericText())
                                }
                                if let cpuTemp = appState.metrics.cpuTemperatureC {
                                    Text(String(format: OmniL10n.loc("CPU 温度：%.1f°C"), cpuTemp))
                                        .font(.system(size: 12))
                                        .monospacedDigit()
                                }
                                if let gpuTemp = appState.metrics.gpuTemperatureC {
                                    Text(String(format: OmniL10n.loc("GPU 温度：%.1f°C"), gpuTemp))
                                        .font(.system(size: 12))
                                        .monospacedDigit()
                                }
                                if appState.metrics.hasBattery {
                                    Toggle(OmniL10n.loc("80% 充电提醒"), isOn: Bindable(appState).batteryChargeAlertEnabled)
                                        .toggleStyle(.checkbox)
                                        .font(.system(size: 11.5))
                                }
                            }
                        }
                    }
                }

                // CPU/GPU Chart + Disk I/O Chart
                HStack(spacing: 14) {
                    OmniCard {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Label(OmniL10n.loc("CPU / GPU 负载趋势"), systemImage: "cpu")
                                    .font(.system(size: 13, weight: .semibold))
                                Spacer()
                                HStack(spacing: 10) {
                                    HStack(spacing: 4) { Circle().fill(.blue).frame(width: 6, height: 6); Text("CPU").font(.system(size: 10.5)).foregroundStyle(.secondary) }
                                    HStack(spacing: 4) { Circle().fill(.cyan).frame(width: 6, height: 6); Text("GPU").font(.system(size: 10.5)).foregroundStyle(.secondary) }
                                }
                            }

                            Chart(appState.metricHistory) { pt in
                                AreaMark(
                                    x: .value("Time", pt.timestamp),
                                    y: .value("CPU", pt.cpuPercent)
                                )
                                .interpolationMethod(.catmullRom)
                                .foregroundStyle(LinearGradient(colors: [.blue.opacity(0.28), .blue.opacity(0.01)], startPoint: .top, endPoint: .bottom))

                                LineMark(
                                    x: .value("Time", pt.timestamp),
                                    y: .value("CPU", pt.cpuPercent)
                                )
                                .interpolationMethod(.catmullRom)
                                .foregroundStyle(.blue)
                                .lineStyle(StrokeStyle(lineWidth: 2))

                                LineMark(
                                    x: .value("Time", pt.timestamp),
                                    y: .value("GPU", pt.gpuPercent)
                                )
                                .interpolationMethod(.catmullRom)
                                .foregroundStyle(.cyan)
                                .lineStyle(StrokeStyle(lineWidth: 1.5))
                            }
                            .chartYScale(domain: 0...100)
                            .chartXAxis(.hidden)
                            .frame(height: 115)
                        }
                    }

                    OmniCard {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Label(OmniL10n.loc("磁盘 I/O 读写 (KB/s)"), systemImage: "internaldrive")
                                    .font(.system(size: 13, weight: .semibold))
                                Spacer()
                                Text(String(format: "IOPS R %.0f · W %.0f", appState.metrics.diskReadIOPS, appState.metrics.diskWriteIOPS))
                                    .font(.system(size: 11))
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }

                            HStack(spacing: 18) {
                                HStack(spacing: 5) {
                                    Circle().fill(.teal).frame(width: 7, height: 7)
                                    Text(OmniL10n.locf("读 %@", "\(SystemMetricsFormatter.formatRate(appState.metrics.diskReadBps))"))
                                        .font(.system(size: 12.5, weight: .bold))
                                        .monospacedDigit()
                                }
                                HStack(spacing: 5) {
                                    Circle().fill(.orange).frame(width: 7, height: 7)
                                    Text(OmniL10n.locf("写 %@", "\(SystemMetricsFormatter.formatRate(appState.metrics.diskWriteBps))"))
                                        .font(.system(size: 12.5, weight: .bold))
                                        .monospacedDigit()
                                }
                                Spacer()
                                Text(OmniL10n.locf("会话 R %@ · W %@", "\(SystemMetricsFormatter.formatBytes(appState.metrics.diskSessionReadBytes))", "\(SystemMetricsFormatter.formatBytes(appState.metrics.diskSessionWriteBytes))"))
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.tertiary)
                                    .monospacedDigit()
                            }

                            Chart(appState.metricHistory) { pt in
                                LineMark(
                                    x: .value("Time", pt.timestamp),
                                    y: .value("Read", pt.diskReadBps / 1024.0)
                                )
                                .interpolationMethod(.catmullRom)
                                .foregroundStyle(.teal)
                                .lineStyle(StrokeStyle(lineWidth: 2))

                                LineMark(
                                    x: .value("Time", pt.timestamp),
                                    y: .value("Write", pt.diskWriteBps / 1024.0)
                                )
                                .interpolationMethod(.catmullRom)
                                .foregroundStyle(.orange)
                                .lineStyle(StrokeStyle(lineWidth: 1.8))
                            }
                            .chartXAxis(.hidden)
                            .frame(height: 92)
                        }
                    }
                }

                // Memory Stacked Bar
                OmniCard {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Label(OmniL10n.loc("内存组成明细"), systemImage: "memorychip")
                                .font(.system(size: 13.5, weight: .semibold))
                            Spacer()
                            Text("\(SystemMetricsFormatter.formatBytes(appState.metrics.memoryUsedBytes)) / \(SystemMetricsFormatter.formatBytes(appState.metrics.memoryTotalBytes))")
                                .font(.system(size: 12.5, weight: .semibold))
                                .monospacedDigit()
                        }

                        let freeBytes = appState.metrics.memoryTotalBytes > appState.metrics.memoryUsedBytes
                            ? appState.metrics.memoryTotalBytes - appState.metrics.memoryUsedBytes
                            : 0
                        OmniStackedBar(segments: [
                            OmniStackedSegment(label: OmniL10n.loc("活跃"), value: Double(appState.metrics.memoryActiveBytes), color: .blue),
                            OmniStackedSegment(label: OmniL10n.loc("联动"), value: Double(appState.metrics.memoryWiredBytes), color: .orange),
                            OmniStackedSegment(label: OmniL10n.loc("压缩"), value: Double(appState.metrics.memoryCompressedBytes), color: .purple),
                            OmniStackedSegment(label: OmniL10n.loc("可用"), value: Double(freeBytes), color: Color.primary.opacity(0.08))
                        ], height: 12)

                        HStack {
                            memPill(OmniL10n.loc("活跃内存"), appState.metrics.memoryActiveBytes, .blue)
                            memPill(OmniL10n.loc("联动内存"), appState.metrics.memoryWiredBytes, .orange)
                            memPill(OmniL10n.loc("已压缩"), appState.metrics.memoryCompressedBytes, .purple)
                            memPill(OmniL10n.loc("交换空间 (Swap)"), appState.metrics.swapUsedBytes, .pink)
                        }
                    }
                }

                // Top 10 CPU & Top 10 Memory Processes (with network/port preview & Inspector drilldown)
                let trafficByPID = Dictionary(traffic.processes.map { ($0.pid, $0) }, uniquingKeysWith: { first, _ in first })
                HStack(alignment: .top, spacing: 14) {
                    OmniCard {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Label(OmniL10n.loc("CPU 消耗 Top 10 进程"), systemImage: "flame.fill")
                                    .font(.system(size: 13.5, weight: .semibold))
                                    .foregroundStyle(.orange)
                                Spacer()
                                Button(OmniL10n.loc("进入全维进程表 →")) {
                                    appState.systemMonitorTab = 1
                                }
                                .buttonStyle(.plain)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(Color.accentColor)
                            }
                            Divider().opacity(0.45)

                            ForEach(appState.topCPUProcesses) { proc in
                                ProcessMonitorRow(
                                    process: proc,
                                    traffic: trafficByPID[proc.pid],
                                    metricText: String(format: "%.1f%%", proc.cpuPercent),
                                    subDetail: OmniL10n.locf("%@ 线程", "\(proc.threadCount)"),
                                    accent: proc.cpuPercent > 50 ? .red : .blue,
                                    onInspect: { inspectedPID = proc.pid },
                                    onKill: { pendingKill = (proc.pid, proc.name, proc.user) }
                                )
                            }
                        }
                    }

                    OmniCard {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Label(OmniL10n.loc("内存占用 Top 10 进程"), systemImage: "memorychip.fill")
                                    .font(.system(size: 13.5, weight: .semibold))
                                    .foregroundStyle(.purple)
                                Spacer()
                                Text(OmniL10n.loc("点击行查看端口/出口/流量"))
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.tertiary)
                            }
                            Divider().opacity(0.45)

                            ForEach(appState.topMemoryProcesses) { proc in
                                ProcessMonitorRow(
                                    process: proc,
                                    traffic: trafficByPID[proc.pid],
                                    metricText: SystemMetricsFormatter.formatBytes(proc.memoryBytes),
                                    subDetail: OmniL10n.locf("%@ 线程 · %@", "\(proc.threadCount)", "\(proc.user)"),
                                    accent: .purple,
                                    onInspect: { inspectedPID = proc.pid },
                                    onKill: { pendingKill = (proc.pid, proc.name, proc.user) }
                                )
                            }
                        }
                    }
                }

                // Per-Core CPU Grid
                if !appState.metrics.perCoreLoads.isEmpty {
                    OmniCard {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(OmniL10n.locf("逻辑核心实时负载 (%@ 核)", "\(appState.metrics.perCoreLoads.count)"))
                                .font(.system(size: 13.5, weight: .semibold))

                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 95, maximum: 140), spacing: 10)], spacing: 10) {
                                ForEach(Array(appState.metrics.perCoreLoads.enumerated()), id: \.offset) { idx, load in
                                    VStack(alignment: .leading, spacing: 5) {
                                        HStack {
                                            Text("Core \(idx + 1)")
                                                .font(.system(size: 10.5, weight: .medium))
                                                .foregroundStyle(.secondary)
                                            Spacer()
                                            Text(SystemMetricsFormatter.formatPercent(load))
                                                .font(.system(size: 11, weight: .bold))
                                                .monospacedDigit()
                                        }
                                        ProgressView(value: load)
                                            .tint(load > 0.8 ? .red : (load > 0.5 ? .orange : .blue))
                                    }
                                    .padding(9)
                                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.045)))
                                }
                            }
                        }
                    }
                }
            }
            .padding(16)
        }
    }

    // MARK: - Unified Deep Process Workbench Tab

    private var unifiedProcessWorkbench: some View {
        let rows = displayedProcesses

        return VStack(spacing: 0) {
            VStack(spacing: 8) {
                HStack(spacing: 10) {
                    OmniSearchField(placeholder: OmniL10n.loc("搜索进程名、PID、可执行路径、端口 (如 3000) 或出口 IP…"), text: $processQuery)

                    OmniPillToggle(title: OmniL10n.loc("仅看联网"), isOn: $filterNetworkOnly, systemImage: "network")
                    OmniPillToggle(title: OmniL10n.loc("监听端口"), isOn: $filterPortsOnly, systemImage: "door.left.hand.open")

                    Button {
                        if isListPaused {
                            isListPaused = false
                            frozenRows.removeAll()
                        } else {
                            frozenRows = liveMergedProcesses
                            isListPaused = true
                        }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: isListPaused ? "play.fill" : "pause.fill")
                                .font(.system(size: 10.5))
                            Text(isListPaused ? OmniL10n.loc("恢复刷新") : OmniL10n.loc("暂停刷新"))
                                .font(.system(size: 11.5, weight: .medium))
                        }
                        .padding(.horizontal, 10)
                        .frame(height: 28)
                        .background(
                            Capsule().fill(isListPaused ? Color.orange.opacity(0.18) : OmniPalette.subtleSurface(colorScheme))
                        )
                        .overlay(
                            Capsule().strokeBorder(isListPaused ? Color.orange.opacity(0.45) : OmniPalette.borderColor(colorScheme), lineWidth: 0.75)
                        )
                        .foregroundStyle(isListPaused ? .orange : .primary)
                    }
                    .buttonStyle(.plain)
                    .help(isListPaused ? OmniL10n.loc("恢复 1.5s 实时刷新列表") : OmniL10n.loc("冻结当前列表便于查找和排序"))
                    Button {
                        sortAscending.toggle()
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: sortAscending ? "arrow.up" : "arrow.down")
                                .font(.system(size: 10, weight: .semibold))
                            Text(sortAscending ? OmniL10n.loc("升序") : OmniL10n.loc("降序"))
                                .font(.system(size: 11, weight: .medium))
                        }
                        .padding(.horizontal, 8)
                        .frame(height: 28)
                        .background(RoundedRectangle(cornerRadius: 6).fill(OmniPalette.subtleSurface(colorScheme)))
                        .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)

                    OmniBadge(
                        text: isHoveringProcessTable && !isListPaused
                            ? OmniL10n.locf("共 %@ 项 · 悬停稳态中", "\(rows.count)")
                            : OmniL10n.locf("共 %@ 个进程", "\(rows.count)"),
                        color: isHoveringProcessTable && !isListPaused ? .orange : .secondary
                    )
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)

            // Scrollable Process Table
            if rows.isEmpty {
                OmniEmptyState(
                    icon: "cpu",
                    title: OmniL10n.loc("没有匹配的进程"),
                    subtitle: OmniL10n.loc("调整搜索词或取消过滤条件即可恢复显示")
                )
            } else {
                ScrollView(.horizontal, showsIndicators: true) {
                    VStack(spacing: 0) {
                        // Clickable Sortable Column Headers
                        HStack(spacing: 10) {
                            sortableHeader(title: OmniL10n.loc("进程 / 架构 / PID"), mode: .name, alignment: .leading, minWidth: 195)
                            sortableHeader(title: "CPU", mode: .cpu, alignment: .trailing, width: 56)
                            sortableHeader(title: "GPU", mode: .gpu, alignment: .trailing, width: 52)
                            sortableHeader(title: OmniL10n.loc("内存"), mode: .memory, alignment: .trailing, width: 64)
                            sortableHeader(title: OmniL10n.loc("磁盘 R / W"), mode: .disk, alignment: .trailing, width: 88)
                            sortableHeader(title: OmniL10n.loc("实时流量 ↓ / ↑"), mode: .network, alignment: .trailing, width: 94)
                                .padding(.trailing, 6)
                            sortableHeader(title: OmniL10n.loc("监听端口 / 协议"), mode: .ports, alignment: .leading, width: 118)
                            sortableHeader(title: OmniL10n.loc("活跃出口 IP 与归属地"), mode: .connections, alignment: .leading, width: 175)
                            Text(OmniL10n.loc("操作"))
                                .frame(width: 50, alignment: .trailing)
                        }
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 24)
                        .padding(.vertical, 6)
                        .background(OmniPalette.subtleSurface(colorScheme))

                        Divider().opacity(0.5)

                        ScrollView {
                            LazyVStack(spacing: 5) {
                                ForEach(rows) { item in
                                    UnifiedProcessTableRow(
                                        item: item,
                                        onInspect: { inspectedPID = item.id },
                                        onKill: { pendingKill = (item.id, item.resource.name, item.resource.user) }
                                    )
                                }
                            }
                            .padding(16)
                        }
                        .onHover { hovering in
                            if hovering {
                                if !isListPaused && frozenRows.isEmpty {
                                    frozenRows = liveMergedProcesses
                                }
                                isHoveringProcessTable = true
                            } else {
                                isHoveringProcessTable = false
                                if !isListPaused {
                                    frozenRows.removeAll()
                                }
                            }
                        }
                    }
                    .frame(minWidth: 970)
                }
            }
        }
    }

    private func triggerAIHealthCheck() {
        let m = appState.metrics
        let topCPU = appState.topCPUProcesses.prefix(5).map { "\($0.name)(\(String(format: "%.1f", $0.cpuPercent))%)" }.joined(separator: ", ")
        let topMem = appState.topMemoryProcesses.prefix(5).map { "\($0.name)(\(SystemMetricsFormatter.formatBytes($0.memoryBytes)))" }.joined(separator: ", ")
        let report = """
        CPU: \(SystemMetricsFormatter.formatPercent(m.cpuTotal)) (Load Avg: \(String(format: "%.2f %.2f %.2f", m.loadAverage1m, m.loadAverage5m, m.loadAverage15m)))
        GPU: \(String(format: "%.0f%%", m.gpuUtilizationPercent))
        RAM: \(SystemMetricsFormatter.formatBytes(m.memoryUsedBytes)) / \(SystemMetricsFormatter.formatBytes(m.memoryTotalBytes)) (Swap: \(SystemMetricsFormatter.formatBytes(m.swapUsedBytes)))
        Disk: \(SystemMetricsFormatter.formatBytes(m.diskUsedBytes)) / \(SystemMetricsFormatter.formatBytes(m.diskTotalBytes)) (\(SystemMetricsFormatter.formatPercent(m.diskUsageRatio)))
        Thermal: \(m.thermalStateLabel)
        Top CPU: \(topCPU)
        Top Memory: \(topMem)
        """
        omniAskAI?(.summarize, OmniL10n.locf("请对以下当前 macOS 系统性能与负载快照做一次专业健康体检，指出瓶颈、异常占用与优化建议：\n%@", report))
    }

    private func sortableHeader(
        title: String,
        mode: ProcessSortMode,
        alignment: Alignment,
        width: CGFloat? = nil,
        minWidth: CGFloat? = nil
    ) -> some View {
        let active = sortMode == mode
        return Button {
            toggleSort(mode)
        } label: {
            HStack(spacing: 3) {
                if alignment == .trailing { Spacer(minLength: 0) }
                Text(title)
                    .lineLimit(1)
                if active {
                    Image(systemName: sortAscending ? "chevron.up" : "chevron.down")
                        .font(.system(size: 8.5, weight: .bold))
                }
                if alignment == .leading { Spacer(minLength: 0) }
            }
            .foregroundStyle(active ? Color.accentColor : .secondary)
            .padding(.vertical, 2)
            .padding(.horizontal, 3)
            .background(
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(active ? Color.accentColor.opacity(0.10) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(
            minWidth: minWidth,
            maxWidth: minWidth != nil ? .infinity : width,
            alignment: alignment
        )
        .frame(width: minWidth == nil ? width : nil, alignment: alignment)
        .help(OmniL10n.locf("点击按「%@」排序 / 切换升降序", mode.localizedTitle))
    }

    private func ipChip(badge: String, badgeColor: Color, value: String, copyValue: String) -> some View {
        Button {
            appState.clipboardService.copyPlainText(copyValue, toastMessage: OmniL10n.locf("已复制 %@", "\(copyValue)"))
        } label: {
            HStack(spacing: 5) {
                OmniBadge(text: badge, color: badgeColor)
                Text(value)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 3.5)
            .background(RoundedRectangle(cornerRadius: 7).fill(OmniPalette.subtleSurface(colorScheme)))
        }
        .buttonStyle(.plain)
        .help(OmniL10n.locf("点击复制 %@", "\(copyValue)"))
    }

    private func memPill(_ title: String, _ bytes: UInt64, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 5) {
                Circle().fill(color).frame(width: 7, height: 7)
                Text(title)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Text(SystemMetricsFormatter.formatBytes(bytes))
                .font(.system(size: 13, weight: .semibold))
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private struct UnifiedProcessTableRow: View {
        let item: UnifiedProcessRowData
        let onInspect: () -> Void
        let onKill: () -> Void
        @State private var isHovered = false

        var body: some View {
            HStack(spacing: 10) {
                // Process icon + name + PID + arch
                HStack(spacing: 8) {
                    ProcessIconView(pid: item.id, size: 22)
                    VStack(alignment: .leading, spacing: 1.5) {
                        Text(item.resource.name)
                            .font(.system(size: 12.5, weight: .semibold))
                            .lineLimit(1)
                        Text("PID \(item.id) · \(item.resource.threadCount)T · \(item.resource.architecture)")
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                }
                .frame(minWidth: 195, maxWidth: .infinity, alignment: .leading)

                // CPU%
                Text(String(format: "%.1f%%", item.resource.cpuPercent))
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(item.resource.cpuPercent > 50 ? .red : .blue)
                    .monospacedDigit()
                    .frame(width: 56, alignment: .trailing)

                // GPU%
                Text(String(format: "%.1f%%", item.resource.gpuPercent))
                    .font(.system(size: 11.5, weight: item.resource.gpuPercent >= 0.5 ? .semibold : .regular))
                    .foregroundStyle(item.resource.gpuPercent >= 0.5 ? Color.cyan : Color.secondary)
                    .monospacedDigit()
                    .frame(width: 52, alignment: .trailing)

                // RAM
                Text(SystemMetricsFormatter.formatBytes(item.resource.memoryBytes))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(.purple)
                    .monospacedDigit()
                    .frame(width: 64, alignment: .trailing)

                // Disk R/W
                VStack(alignment: .trailing, spacing: 1) {
                    Text("R \(SystemMetricsFormatter.formatCompactRate(item.resource.diskReadBps))")
                        .foregroundStyle(.teal)
                    Text("W \(SystemMetricsFormatter.formatCompactRate(item.resource.diskWriteBps))")
                        .foregroundStyle(.orange)
                }
                .font(.system(size: 10.5, weight: .medium))
                .monospacedDigit()
                .frame(width: 88, alignment: .trailing)

                // Net ↓/↑
                VStack(alignment: .trailing, spacing: 1) {
                    Text("↓ \(SystemMetricsFormatter.formatCompactRate(item.traffic?.downloadBps ?? 0))")
                        .foregroundStyle(.green)
                    Text("↑ \(SystemMetricsFormatter.formatCompactRate(item.traffic?.uploadBps ?? 0))")
                        .foregroundStyle(.orange)
                }
                .font(.system(size: 10.5, weight: .semibold))
                .monospacedDigit()
                .frame(width: 94, alignment: .trailing)
                .padding(.trailing, 6)

                // Listening ports + Protocols
                VStack(alignment: .leading, spacing: 2) {
                    if item.ports.isEmpty {
                        Text("—")
                            .font(.system(size: 11))
                            .foregroundStyle(.quaternary)
                    } else {
                        let portText = item.ports.prefix(2).map { "\($0.protocolName) :\($0.port)" }.joined(separator: " ")
                        Text(portText)
                            .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.cyan)
                            .lineLimit(1)
                    }
                    if !item.protocols.isEmpty {
                        Text(item.protocols.joined(separator: "/"))
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(width: 118, alignment: .leading)

                // Remote exit IP & Geo/Route
                VStack(alignment: .leading, spacing: 1.5) {
                    if let remote = item.primaryRemoteLabel {
                        Text(remote)
                            .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                            .lineLimit(1)
                        let geoBase = item.primaryRemoteGeo.map { OmniL10n.loc($0) } ?? OmniL10n.loc("公网")
                        let countSuffix = item.connections.count > 1 ? OmniL10n.locf(" (共%@条)", "\(item.connections.count)") : ""
                        Text("\(geoBase)\(countSuffix)")
                            .font(.system(size: 10))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    } else {
                        Text(OmniL10n.loc("无活跃外连"))
                            .font(.system(size: 10.5))
                            .foregroundStyle(.quaternary)
                    }
                }
                .frame(width: 175, alignment: .leading)

                // Actions
                HStack(spacing: 4) {
                    if isHovered && item.id != ProcessInfo.processInfo.processIdentifier {
                        OmniActionButton(title: OmniL10n.loc("结束"), role: .destructive, height: 22, action: onKill)
                    } else {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.tertiary)
                    }
                }
                .frame(width: 50, alignment: .trailing)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 8).fill(isHovered ? Color.primary.opacity(0.06) : Color.primary.opacity(0.03)))
            .contentShape(Rectangle())
            .onTapGesture(perform: onInspect)
            .onHover { isHovered = $0 }
        }
    }
}

private struct ProcessMonitorRow: View {
    let process: ProcessResourceSample
    let traffic: ProcessTrafficInfo?
    let metricText: String
    let subDetail: String
    let accent: Color
    let onInspect: () -> Void
    let onKill: () -> Void

    @State private var isHovered = false

    var body: some View {
        HStack(spacing: 9) {
            ProcessIconView(pid: process.pid, size: 20)

            VStack(alignment: .leading, spacing: 1.5) {
                Text(process.name)
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
                let netSuffix: String = {
                    if let t = traffic, (t.downloadBps + t.uploadBps) > 10 {
                        return " · ↓\(SystemMetricsFormatter.formatCompactRate(t.downloadBps))"
                    } else if let t = traffic, t.connectionCount > 0 {
                        return OmniL10n.locf(" · %@连接", "\(t.connectionCount)")
                    }
                    return ""
                }()
                Text("PID \(process.pid) · \(subDetail)\(netSuffix)")
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }

            Spacer()

            Text(metricText)
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .foregroundStyle(accent)
                .monospacedDigit()

            if isHovered && process.pid != ProcessInfo.processInfo.processIdentifier {
                OmniActionButton(title: OmniL10n.loc("结束"), role: .destructive, height: 22, action: onKill)
            } else {
                Image(systemName: "info.circle")
                    .font(.system(size: 11))
                    .foregroundStyle(.quaternary)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 7).fill(isHovered ? Color.primary.opacity(0.06) : Color.primary.opacity(0.03)))
        .contentShape(Rectangle())
        .onTapGesture(perform: onInspect)
        .onHover { isHovered = $0 }
        .help(OmniL10n.loc("点击查看进程全维详情（资源、端口、协议、出口 IP）"))
    }
}
