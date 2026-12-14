import Foundation
import Observation
import OmniKitCore

struct TrafficPoint: Identifiable, Equatable {
    let id = UUID()
    let timestamp: Date
    let downloadBps: Double
    let uploadBps: Double
}

@Observable
@MainActor
final class NetworkTrafficService {
    private let sampler = NetworkTrafficSampler()
    private var timer: Timer?
    private var isScanningProcesses = false
    private var tickCount = 0

    private(set) var interfaces: [InterfaceTrafficInfo] = []
    private(set) var processes: [ProcessTrafficInfo] = []
    private(set) var connections: [NetworkConnectionEntry] = []
    private(set) var discoveredPorts: [PortEntry] = []
    private(set) var history: [TrafficPoint] = []

    private(set) var currentDownloadBps: Double = 0
    private(set) var currentUploadBps: Double = 0
    private(set) var peakDownloadBps: Double = 0
    private(set) var peakUploadBps: Double = 0
    private(set) var sessionDownloadBytes: UInt64 = 0
    private(set) var sessionUploadBytes: UInt64 = 0

    private(set) var publicIPInfo: PublicIPInfo?
    private(set) var domesticIPInfo: PublicIPInfo?
    private(set) var isFetchingPublicIP: Bool = false
    private(set) var gatewayIP: String?
    private(set) var dnsServers: [String] = []
    private(set) var remoteGeoLabels: [String: String] = [:]
    private var resolvingIPs: Set<String> = []
    private var geoLabelOrder: [String] = []

    private var detailObserverCount = 0

    var isDetailActive: Bool = false {
        didSet {
            if isDetailActive && !oldValue {
                Task { await refreshProcessesAndConnections() }
                if publicIPInfo == nil {
                    Task { await refreshPublicIP() }
                }
            }
        }
    }

    func beginDetailObservation() {
        detailObserverCount += 1
        isDetailActive = detailObserverCount > 0
    }

    func endDetailObservation() {
        detailObserverCount = max(0, detailObserverCount - 1)
        isDetailActive = detailObserverCount > 0
    }

    init() {
        sampleInterfacesNow()
        refreshLocalTopology()
    }

    func startPolling() {
        guard timer == nil else { return }
        sampleInterfacesNow()
        refreshLocalTopology()
        if publicIPInfo == nil {
            Task { await refreshPublicIP() }
        }
        Task { await refreshProcessesAndConnections() }
        timer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.sampleInterfacesNow()
                self.tickCount += 1
                if self.isDetailActive && self.tickCount % 2 == 0 {
                    await self.refreshProcessesAndConnections()
                }
            }
        }
    }

    func stopPolling() {
        timer?.invalidate()
        timer = nil
    }

    func refreshLocalTopology() {
        Task { [weak self] in
            let topo = await Task.detached(priority: .utility) {
                NetworkDiagnosticsEngine.readLocalNetworkTopology()
            }.value
            self?.gatewayIP = topo.gateway
            self?.dnsServers = topo.dnsServers
        }
    }

    func sampleInterfacesNow() {
        let now = Date()
        let sampled = sampler.sampleInterfaces(now: now)
        interfaces = sampled

        // Exclude VPN utun from aggregate totals when physical interfaces (Wi-Fi/Ethernet) are present to avoid 2x counting
        let physical = sampled.filter { $0.kind == .wifi || $0.kind == .ethernet }
        let countingSet = physical.isEmpty ? sampled : physical

        let down = countingSet.reduce(0.0) { $0 + $1.downloadBps }
        let up = countingSet.reduce(0.0) { $0 + $1.uploadBps }
        currentDownloadBps = down
        currentUploadBps = up
        peakDownloadBps = max(peakDownloadBps, down)
        peakUploadBps = max(peakUploadBps, up)
        sessionDownloadBytes = countingSet.reduce(0) { $0 + $1.sessionReceivedBytes }
        sessionUploadBytes = countingSet.reduce(0) { $0 + $1.sessionSentBytes }

        history.append(TrafficPoint(timestamp: now, downloadBps: down, uploadBps: up))
        if history.count > 60 {
            history.removeFirst(history.count - 60)
        }
    }

    func refreshProcessesAndConnections() async {
        guard !isScanningProcesses else { return }
        isScanningProcesses = true
        defer { isScanningProcesses = false }

        let result = await NetworkTrafficSampler.scanNettopAndConnections()
        discoveredPorts = result.ports
        connections = result.connections
        processes = sampler.mergeProcessTraffic(
            nettopSamples: result.nettop,
            connections: result.connections,
            ports: result.ports,
            now: Date()
        )
        resolveRemoteGeoLabels(for: result.connections)
    }

    private func resolveRemoteGeoLabels(for entries: [NetworkConnectionEntry]) {
        var uniquePublicIPs: [String] = []
        for entry in entries {
            let ip = NetworkDiagnosticsEngine.stripBracketsAndScope(entry.remoteAddress)
            guard !ip.isEmpty else { continue }
            if NetworkDiagnosticsEngine.classifyIP(ip) != nil { continue }
            if remoteGeoLabels[ip] != nil || resolvingIPs.contains(ip) { continue }
            if !uniquePublicIPs.contains(ip) {
                uniquePublicIPs.append(ip)
                if uniquePublicIPs.count >= 15 { break }
            }
        }
        guard !uniquePublicIPs.isEmpty else { return }
        resolvingIPs.formUnion(uniquePublicIPs)

        Task { [weak self] in
            for ip in uniquePublicIPs {
                let label = await GeoIPCache.shared.resolveLabel(for: ip)
                await MainActor.run {
                    guard let self else { return }
                    self.resolvingIPs.remove(ip)
                    if label != "🌐 公网外连" {
                        if self.remoteGeoLabels[ip] == nil {
                            self.geoLabelOrder.append(ip)
                            if self.geoLabelOrder.count > 500, let oldest = self.geoLabelOrder.first {
                                self.geoLabelOrder.removeFirst()
                                self.remoteGeoLabels.removeValue(forKey: oldest)
                            }
                        }
                        self.remoteGeoLabels[ip] = label
                    }
                }
            }
        }
    }

    func refreshPublicIP() async {
        guard !isFetchingPublicIP else { return }
        isFetchingPublicIP = true
        defer { isFetchingPublicIP = false }

        refreshLocalTopology()

        async let globalFetch = NetworkDiagnosticsEngine.fetchPublicIP()
        async let domesticFetch = NetworkDiagnosticsEngine.fetchDomesticDirectIP()
        let (globalInfo, domesticInfo) = await (globalFetch, domesticFetch)

        if let globalInfo {
            publicIPInfo = globalInfo
        }
        if let domesticInfo {
            domesticIPInfo = domesticInfo
        }
    }

    func resetSession() {
        sampler.resetSession()
        peakDownloadBps = 0
        peakUploadBps = 0
        sessionDownloadBytes = 0
        sessionUploadBytes = 0
        history.removeAll()
        sampleInterfacesNow()
    }

    func applyPreviewData(
        publicIP: PublicIPInfo?,
        domesticIP: PublicIPInfo?,
        gateway: String?,
        dns: [String],
        processes: [ProcessTrafficInfo],
        connections: [NetworkConnectionEntry],
        ports: [PortEntry],
        geoLabels: [String: String]
    ) {
        self.publicIPInfo = publicIP
        self.domesticIPInfo = domesticIP
        self.gatewayIP = gateway
        self.dnsServers = dns
        self.processes = processes
        self.connections = connections
        self.discoveredPorts = ports
        for (k, v) in geoLabels {
            self.remoteGeoLabels[k] = v
        }
    }

    func localizedGeoLabel(for cleanIP: String, lang: AppLanguage? = nil) -> String? {
        remoteGeoLabels[cleanIP].map { NetworkConnectionEntry.localizeRouteLabel($0, lang: lang) }
    }
}
