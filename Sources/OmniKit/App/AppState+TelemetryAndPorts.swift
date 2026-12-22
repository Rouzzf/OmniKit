import AppKit
import Foundation
import OmniKitCore

@MainActor
extension AppState {
    // MARK: - Telemetry Sampling

    func startMonitorTimer() {
        guard monitorTimer == nil else { return }
        metricsSamplerBox.sampler.startGPUSubSampling()
        sampleOnce()
        // Immediate 0.35s follow-up tick populates delta-based CPU% & per-process CPU right at launch
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            self?.sampleOnce()
            self?.refreshProcessTopLists()
        }
        monitorTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.sampleOnce()
            }
        }
    }

    func stopMonitorTimer() {
        monitorTimer?.invalidate()
        monitorTimer = nil
        metricsSamplerBox.sampler.stopGPUSubSampling()
    }

    func sampleOnce(sync: Bool = false) {
        if sync {
            let snap = metricsSampleQueue.sync {
                metricsSamplerBox.sampler.sample()
            }
            applySampledMetrics(snap)
            return
        }
        guard !isSamplingMetrics else { return }
        isSamplingMetrics = true
        let samplerBox = metricsSamplerBox
        metricsSampleQueue.async { [weak self] in
            let snap = samplerBox.sampler.sample()
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isSamplingMetrics = false
                self.applySampledMetrics(snap)
            }
        }
    }

    func applySampledMetrics(_ snap: SystemMetricsSnapshot) {
        metrics = snap
        let point = MetricPoint(
            timestamp: snap.timestamp,
            cpuPercent: snap.cpuTotal * 100.0,
            gpuPercent: snap.gpuUtilizationPercent,
            memoryPercent: snap.memoryPressureRatio * 100.0,
            downloadBps: snap.netDownloadBps,
            uploadBps: snap.netUploadBps,
            diskReadBps: snap.diskReadBps,
            diskWriteBps: snap.diskWriteBps
        )
        metricHistory.append(point)
        if metricHistory.count > 60 {
            metricHistory.removeFirst(metricHistory.count - 60)
        }

        monitorTickCount += 1
        if monitorTickCount == 1 || monitorTickCount % 2 == 0 {
            refreshProcessTopLists()
        }

        if snap.hasBattery {
            automationService.handlePowerSample(
                percent: Int(snap.batteryPercent.rounded()),
                isCharging: snap.isCharging,
                onAC: snap.isPluggedIn
            )
        }

        if keepAwake.isActive && keepAwake.autoDisableOnLowBattery,
           snap.hasBattery && !snap.isPluggedIn && snap.batteryPercent > 0 && snap.batteryPercent < 20 {
            keepAwake.deactivate(showToast: false)
            ToastHUDController.shared.show(
                message: OmniL10n.loc("电量低于 20%，已自动暂停防休眠以节省电量"),
                symbol: "battery.25",
                accent: .orange
            )
        }

        if batteryChargeAlertEnabled && snap.hasBattery {
            if !snap.isPluggedIn || snap.batteryPercent < 75 {
                didAlertBattery80 = false
            } else if snap.isPluggedIn && snap.isCharging && snap.batteryPercent >= 80 && !didAlertBattery80 {
                didAlertBattery80 = true
                ToastHUDController.shared.show(
                    message: OmniL10n.locf("电池已充至 %.0f%%，建议拔除电源以延长寿命", snap.batteryPercent),
                    symbol: "battery.75",
                    accent: .green
                )
            }
        }
    }

    func applySanitizedPreviewNetwork(
        localIP: String = "192.168.1.100",
        primaryInterface: String = "en0",
        vpnInterface: String? = "utun0",
        vpnIP: String? = "198.18.0.1"
    ) {
        metrics.localIPAddress = localIP
        metrics.primaryInterface = primaryInterface
        metrics.vpnInterface = vpnInterface
        metrics.vpnIPAddress = vpnIP
    }

    func refreshProcessTopLists() {
        guard !isSamplingProcesses else { return }
        isSamplingProcesses = true
        let samplerBox = processSamplerBox
        processSampleQueue.async { [weak self] in
            let snap = samplerBox.sampler.sampleSnapshots(topLimit: 10, catalogLimit: 400)
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.topCPUProcesses = snap.byCPU
                self.topMemoryProcesses = snap.byMemory
                self.processCatalog = snap.catalog
                self.isSamplingProcesses = false
            }
        }
    }

    func openProcessInspector(pid: Int32) {
        inspectedProcessPID = pid
        systemMonitorTab = 1
        refreshProcessTopLists()
        Task {
            await trafficService.refreshProcessesAndConnections()
            await refreshPorts()
        }
        openStandaloneTool(.systemMonitor)
    }

    func killAnyProcess(pid: Int32, name: String, force: Bool = false) {
        let ok = PortScanner.killProcess(pid: pid, force: force)
        if ok {
            ToastHUDController.shared.show(
                message: OmniL10n.locf("已终止进程 %@ (PID %@)", "\(name)", "\(pid)"),
                symbol: "xmark.circle.fill",
                accent: .red
            )
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                self?.refreshProcessTopLists()
            }
        } else {
            ToastHUDController.shared.show(
                message: OmniL10n.loc("终止失败，可能需要更高权限"),
                symbol: "exclamationmark.triangle.fill",
                accent: .orange
            )
        }
    }

    // MARK: - Ports

    func refreshPorts() async {
        guard !isScanningPorts else { return }
        isScanningPorts = true
        defer { isScanningPorts = false }
        listeningPorts = await PortScanner.scanListeningPorts()
    }

    func killPortProcess(_ entry: PortEntry, force: Bool = false) async {
        let ok = PortScanner.killProcess(pid: entry.pid, force: force)
        if ok {
            ToastHUDController.shared.show(
                message: OmniL10n.locf("已终止 %@ (PID %@)", "\(entry.processName)", "\(entry.pid)"),
                symbol: "xmark.circle.fill",
                accent: .red
            )
            try? await Task.sleep(for: .milliseconds(250))
            await refreshPorts()
        } else {
            ToastHUDController.shared.show(
                message: OmniL10n.loc("终止失败，可能需要更高权限"),
                symbol: "exclamationmark.triangle.fill",
                accent: .orange
            )
        }
    }
}
