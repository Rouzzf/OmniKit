import Darwin
import Foundation
import IOKit
import IOKit.ps

public final class SystemMetricsSampler {
    public struct GPUSample: Sendable, Equatable {
        public let device: Double
        public let renderer: Double
        public let tiler: Double

        public init(device: Double, renderer: Double, tiler: Double) {
            self.device = device
            self.renderer = renderer
            self.tiler = tiler
        }
    }

    private struct CPUTicks {
        var user: UInt32 = 0
        var system: UInt32 = 0
        var idle: UInt32 = 0
        var nice: UInt32 = 0
    }

    private struct DiskIOCounters {
        var readBytes: UInt64 = 0
        var writeBytes: UInt64 = 0
        var readOps: UInt64 = 0
        var writeOps: UInt64 = 0
        var time: Date = Date()
    }

    private let hostPort: mach_port_t
    private let cachedCPUBrand: String
    private let cachedModelIdentifier: String
    private let cachedPerfCores: Int
    private let cachedEffCores: Int

    private var previousPerCoreTicks: [CPUTicks] = []
    private var previousCPUTime: Date?
    private var lastCPUResult: (user: Double, system: Double, total: Double, perCore: [Double]) = (0, 0, 0, [])
    private var previousNetInterfaces: [String: (inBytes: UInt32, outBytes: UInt32)] = [:]
    private var previousNetTime: Date?
    private var lastNetRates: (downBps: Double, upBps: Double) = (0, 0)
    private var baselineDiskBytes: (read: UInt64, write: UInt64)?
    private var previousDiskIO: DiskIOCounters?
    private var lastDiskRates: (readBps: Double, writeBps: Double, readIOPS: Double, writeIOPS: Double) = (0, 0, 0, 0)

    private let sampleLock = NSLock()
    private let gpuLock = NSLock()
    private var gpuSampleBuffer: [GPUSample] = []
    private var lastSmoothedGPU: GPUSample?
    private var previousClientGPUTime: [UInt64: UInt64] = [:]
    private var previousGPUTimeDate: Date?
    private var gpuSubTimer: DispatchSourceTimer?
    private let gpuSubQueue = DispatchQueue(label: "com.omnikit.gpusubsampler", qos: .utility)

    public init() {
        self.hostPort = mach_host_self()
        self.cachedCPUBrand = Self.readSysctlString("machdep.cpu.brand_string") ?? "Apple Silicon"
        self.cachedModelIdentifier = Self.readSysctlString("hw.model") ?? "Mac"
        self.cachedPerfCores = Self.readSysctlInt("hw.perflevel0.physicalcpu") ?? ProcessInfo.processInfo.processorCount
        self.cachedEffCores = Self.readSysctlInt("hw.perflevel1.physicalcpu") ?? 0
    }

    deinit {
        stopGPUSubSampling()
        mach_port_deallocate(mach_task_self_, hostPort)
    }

    private var temperatureSampleCounter = 0
    private var temperatureCache: (cpu: Double?, gpu: Double?) = (nil, nil)
    private var socPowerSampleCounter = 0
    private var socPowerCache: (cpu: Double?, gpu: Double?, ane: Double?) = (nil, nil, nil)
    private let ioReportReader = IOReportPowerReader()

    /// Chip temperatures change slowly and HID enumeration is comparatively
    /// expensive, so they are refreshed only on every 4th sample (about every
    /// 6 s at the monitor's 1.5 s cadence) and reused from cache in between.
    private func cachedTemperatures() -> (cpu: Double?, gpu: Double?) {
        temperatureSampleCounter += 1
        if temperatureSampleCounter == 1 || temperatureSampleCounter % 4 == 0 {
            temperatureCache = HIDTemperatureReader.readTemperatures()
        }
        return temperatureCache
    }

    private func cachedSoCPowerWatts(now: Date) -> (cpu: Double?, gpu: Double?, ane: Double?) {
        socPowerSampleCounter += 1
        if socPowerSampleCounter == 1 || socPowerSampleCounter % 2 == 0 {
            let reading = ioReportReader.sample(now: now)
            if reading.cpu != nil || reading.gpu != nil || reading.ane != nil {
                socPowerCache = reading
            }
        }
        return socPowerCache
    }

    public func sample() -> SystemMetricsSnapshot {
        sampleLock.lock()
        defer { sampleLock.unlock() }
        let now = Date()
        let cpu = sampleCPU(now: now)
        let load = sampleLoadAverage()
        let gpu = sampleGPU()
        let mem = sampleMemory()
        let net = sampleNetwork(now: now)
        let diskCap = sampleDiskCapacity()
        let diskIO = sampleDiskIO(now: now)
        let battery = sampleBattery()
        let temps = cachedTemperatures()
        let socPower = cachedSoCPowerWatts(now: now)
        let totalSystemWatts = battery.systemWatts ?? (!battery.isPluggedIn ? battery.watts : nil)

        return SystemMetricsSnapshot(
            timestamp: now,
            cpuUser: cpu.user,
            cpuSystem: cpu.system,
            cpuTotal: cpu.total,
            perCoreLoads: cpu.perCore,
            cpuBrand: cachedCPUBrand,
            modelIdentifier: cachedModelIdentifier,
            performanceCores: cachedPerfCores,
            efficiencyCores: cachedEffCores,
            loadAverage1m: load.0,
            loadAverage5m: load.1,
            loadAverage15m: load.2,
            uptimeSeconds: ProcessInfo.processInfo.systemUptime,
            thermalStateLabel: Self.thermalLabel(ProcessInfo.processInfo.thermalState),
            gpuUtilizationPercent: gpu.device,
            gpuRendererPercent: gpu.renderer,
            gpuTilerPercent: gpu.tiler,
            memoryUsedBytes: mem.used,
            memoryTotalBytes: mem.total,
            memoryActiveBytes: mem.active,
            memoryWiredBytes: mem.wired,
            memoryCompressedBytes: mem.compressed,
            swapUsedBytes: mem.swapUsed,
            netDownloadBps: net.downBps,
            netUploadBps: net.upBps,
            localIPAddress: net.localIP,
            primaryInterface: net.primaryInterface,
            vpnInterface: net.vpnInterface,
            vpnIPAddress: net.vpnIPAddress,
            localIPv6Address: net.localIPv6,
            diskUsedBytes: diskCap.used,
            diskTotalBytes: diskCap.total,
            diskReadBps: diskIO.readBps,
            diskWriteBps: diskIO.writeBps,
            diskReadIOPS: diskIO.readIOPS,
            diskWriteIOPS: diskIO.writeIOPS,
            diskSessionReadBytes: diskIO.sessionRead,
            diskSessionWriteBytes: diskIO.sessionWrite,
            batteryPercent: battery.percent,
            isCharging: battery.isCharging,
            isPluggedIn: battery.isPluggedIn,
            hasBattery: battery.hasBattery,
            batteryCycleCount: battery.cycleCount,
            batteryHealthPercent: battery.healthPercent,
            batteryTemperatureC: battery.temperatureC,
            batteryPowerWatts: battery.watts,
            systemPowerWatts: totalSystemWatts,
            adapterWatts: battery.adapterWatts,
            socCPUPowerWatts: socPower.cpu,
            socGPUPowerWatts: socPower.gpu,
            socANEPowerWatts: socPower.ane,
            cpuTemperatureC: temps.cpu,
            gpuTemperatureC: temps.gpu
        )
    }

    // MARK: - Sysctl & Host

    private static func readSysctlString(_ key: String) -> String? {
        var size = 0
        guard sysctlbyname(key, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buf = [CChar](repeating: 0, count: size)
        guard sysctlbyname(key, &buf, &size, nil, 0) == 0 else { return nil }
        let str = String(cString: buf).trimmingCharacters(in: .whitespacesAndNewlines)
        return str.isEmpty ? nil : str
    }

    private static func readSysctlInt(_ key: String) -> Int? {
        var value: Int32 = 0
        var size = MemoryLayout<Int32>.stride
        guard sysctlbyname(key, &value, &size, nil, 0) == 0 else { return nil }
        return Int(value)
    }

    private func sampleLoadAverage() -> (Double, Double, Double) {
        var loads = [Double](repeating: 0, count: 3)
        if getloadavg(&loads, 3) == 3 {
            return (loads[0], loads[1], loads[2])
        }
        return (0, 0, 0)
    }

    private static func thermalLabel(_ state: ProcessInfo.ThermalState) -> String {
        switch state {
        case .nominal: return OmniL10n.loc("温度正常")
        case .fair: return OmniL10n.loc("轻度升温")
        case .serious: return OmniL10n.loc("负载较热")
        case .critical: return OmniL10n.loc("严重过热")
        @unknown default: return OmniL10n.loc("正常")
        }
    }

    // MARK: - CPU

    private func sampleCPU(now: Date) -> (user: Double, system: Double, total: Double, perCore: [Double]) {
        var numCPUs: natural_t = 0
        var cpuInfo: processor_info_array_t?
        var numCPUInfo: mach_msg_type_number_t = 0

        let result = host_processor_info(
            hostPort,
            PROCESSOR_CPU_LOAD_INFO,
            &numCPUs,
            &cpuInfo,
            &numCPUInfo
        )

        guard result == KERN_SUCCESS, let info = cpuInfo else {
            return (0, 0, 0, [])
        }

        defer {
            let size = vm_size_t(numCPUInfo) * vm_size_t(MemoryLayout<integer_t>.stride)
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), size)
        }

        var currentTicks: [CPUTicks] = []
        currentTicks.reserveCapacity(Int(numCPUs))

        for core in 0..<Int(numCPUs) {
            let base = core * Int(CPU_STATE_MAX)
            let user = UInt32(bitPattern: info[base + Int(CPU_STATE_USER)])
            let system = UInt32(bitPattern: info[base + Int(CPU_STATE_SYSTEM)])
            let idle = UInt32(bitPattern: info[base + Int(CPU_STATE_IDLE)])
            let nice = UInt32(bitPattern: info[base + Int(CPU_STATE_NICE)])
            currentTicks.append(CPUTicks(user: user, system: system, idle: idle, nice: nice))
        }

        guard previousPerCoreTicks.count == currentTicks.count, let prevTime = previousCPUTime else {
            previousPerCoreTicks = currentTicks
            previousCPUTime = now
            let zero = (0.0, 0.0, 0.0, Array(repeating: 0.0, count: currentTicks.count))
            lastCPUResult = zero
            return zero
        }

        // Guard against back-to-back calls within <80ms producing huge 1-tick spikes (e.g. cold launch / previews)
        guard now.timeIntervalSince(prevTime) >= 0.08 else {
            return lastCPUResult
        }

        var totalUserDelta: UInt64 = 0
        var totalSystemDelta: UInt64 = 0
        var totalNiceDelta: UInt64 = 0
        var totalAllDelta: UInt64 = 0
        var perCore: [Double] = []
        perCore.reserveCapacity(currentTicks.count)

        for index in 0..<currentTicks.count {
            let cur = currentTicks[index]
            let prev = previousPerCoreTicks[index]

            let uDelta = UInt64(cur.user &- prev.user)
            let sDelta = UInt64(cur.system &- prev.system)
            let iDelta = UInt64(cur.idle &- prev.idle)
            let nDelta = UInt64(cur.nice &- prev.nice)
            let allDelta = uDelta + sDelta + iDelta + nDelta

            totalUserDelta += uDelta
            totalSystemDelta += sDelta
            totalNiceDelta += nDelta
            totalAllDelta += allDelta

            if allDelta > 0 {
                let activeDelta = uDelta + sDelta + nDelta
                perCore.append(min(1.0, Double(activeDelta) / Double(allDelta)))
            } else {
                perCore.append(0)
            }
        }

        guard totalAllDelta >= 16 else {
            return lastCPUResult
        }

        previousPerCoreTicks = currentTicks
        previousCPUTime = now

        let userRatio = min(1.0, Double(totalUserDelta + totalNiceDelta) / Double(totalAllDelta))
        let systemRatio = min(1.0, Double(totalSystemDelta) / Double(totalAllDelta))
        let totalRatio = min(1.0, userRatio + systemRatio)
        let computed = (userRatio, systemRatio, totalRatio, perCore)
        lastCPUResult = computed
        return computed
    }

    // MARK: - GPU (IOAccelerator + Trimmed-Mean Window Stabilization)

    public func startGPUSubSampling() {
        gpuLock.lock()
        if gpuSubTimer != nil {
            gpuLock.unlock()
            return
        }
        let timer = DispatchSource.makeTimerSource(queue: gpuSubQueue)
        timer.schedule(deadline: .now(), repeating: .milliseconds(250), leeway: .milliseconds(25))
        timer.setEventHandler { [weak self] in
            self?.recordRawGPUSample()
        }
        gpuSubTimer = timer
        gpuLock.unlock()
        timer.resume()
    }

    public func stopGPUSubSampling() {
        gpuLock.lock()
        let timer = gpuSubTimer
        gpuSubTimer = nil
        gpuLock.unlock()
        timer?.cancel()
    }

    public static func computeStabilizedGPU(samples: [GPUSample], previousSmoothed: GPUSample?) -> GPUSample {
        guard !samples.isEmpty else {
            return previousSmoothed ?? GPUSample(device: 0, renderer: 0, tiler: 0)
        }

        func trimmedMean(_ values: [Double]) -> Double {
            let clamped = values.map { max(0, min(100, $0.isFinite ? $0 : 0)) }.sorted()
            guard !clamped.isEmpty else { return 0 }
            let slice: ArraySlice<Double>
            if clamped.count >= 5 {
                slice = clamped.dropFirst().dropLast()
            } else {
                slice = clamped[...]
            }
            return slice.reduce(0, +) / Double(slice.count)
        }

        let devMean = trimmedMean(samples.map(\.device))
        let renMean = trimmedMean(samples.map(\.renderer))
        let tilMean = trimmedMean(samples.map(\.tiler))

        guard let prev = previousSmoothed else {
            return GPUSample(device: devMean, renderer: renMean, tiler: tilMean)
        }

        func blend(_ current: Double, _ previous: Double) -> Double {
            max(0, min(100, 0.65 * current + 0.35 * previous))
        }

        return GPUSample(
            device: blend(devMean, prev.device),
            renderer: blend(renMean, prev.renderer),
            tiler: blend(tilMean, prev.tiler)
        )
    }

    public static func computeAccumulatedGPUTimePercent(deltaNs: UInt64, elapsedSeconds: TimeInterval) -> Double {
        guard elapsedSeconds.isFinite, elapsedSeconds > 0.05 else { return 0 }
        let pct = (Double(deltaNs) / (elapsedSeconds * 1_000_000_000.0)) * 100.0
        return pct.isFinite ? min(100.0, max(0.0, pct)) : 0
    }

    private func recordRawGPUSample() {
        let sample = readInstantGPUStats(now: Date())
        gpuLock.lock()
        gpuSampleBuffer.append(sample)
        if gpuSampleBuffer.count > 10 {
            gpuSampleBuffer.removeFirst(gpuSampleBuffer.count - 10)
        }
        gpuLock.unlock()
    }

    private func readInstantGPUStats(now: Date) -> GPUSample {
        guard let matching = IOServiceMatching("IOAccelerator") else {
            return GPUSample(device: 0, renderer: 0, tiler: 0)
        }
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else {
            return GPUSample(device: 0, renderer: 0, tiler: 0)
        }
        defer { IOObjectRelease(iterator) }

        var maxDevice = 0.0
        var maxRenderer = 0.0
        var maxTiler = 0.0
        var foundDeviceMetric = false
        var currentClientNs: [UInt64: UInt64] = [:]

        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            if let prop = IORegistryEntryCreateCFProperty(service, "PerformanceStatistics" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? [String: Any] {
                if let dev = (prop["Device Utilization %"] as? NSNumber)?.doubleValue
                    ?? (prop["GPU Activity(%)"] as? NSNumber)?.doubleValue {
                    maxDevice = max(maxDevice, max(0, min(100, dev)))
                    foundDeviceMetric = true
                }
                if let ren = (prop["Renderer Utilization %"] as? NSNumber)?.doubleValue {
                    maxRenderer = max(maxRenderer, max(0, min(100, ren)))
                }
                if let til = (prop["Tiler Utilization %"] as? NSNumber)?.doubleValue {
                    maxTiler = max(maxTiler, max(0, min(100, til)))
                }
            }

            if !foundDeviceMetric {
                var childIt: io_iterator_t = 0
                if IORegistryEntryGetChildIterator(service, kIOServicePlane, &childIt) == KERN_SUCCESS {
                    defer { IOObjectRelease(childIt) }
                    while case let child = IOIteratorNext(childIt), child != 0 {
                        defer { IOObjectRelease(child) }
                        var entryID: UInt64 = 0
                        guard IORegistryEntryGetRegistryEntryID(child, &entryID) == KERN_SUCCESS,
                              let appUsage = IORegistryEntryCreateCFProperty(child, "AppUsage" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? [[String: Any]] else {
                            continue
                        }
                        var totalClientNs: UInt64 = 0
                        for entry in appUsage {
                            if let ns = (entry["accumulatedGPUTime"] as? NSNumber)?.uint64Value {
                                totalClientNs &+= ns
                            }
                        }
                        if totalClientNs > 0 {
                            currentClientNs[entryID] = totalClientNs
                        }
                    }
                }
            }
        }

        if !foundDeviceMetric {
            gpuLock.lock()
            let prevClients = previousClientGPUTime
            let prevDate = previousGPUTimeDate
            previousClientGPUTime = currentClientNs
            previousGPUTimeDate = now
            gpuLock.unlock()

            if let prevDate {
                let elapsed = now.timeIntervalSince(prevDate)
                var deltaNs: UInt64 = 0
                for (entryID, curNs) in currentClientNs {
                    if let oldNs = prevClients[entryID], curNs >= oldNs {
                        deltaNs &+= (curNs - oldNs)
                    }
                }
                maxDevice = Self.computeAccumulatedGPUTimePercent(deltaNs: deltaNs, elapsedSeconds: elapsed)
            }
        }

        return GPUSample(device: maxDevice, renderer: maxRenderer, tiler: maxTiler)
    }

    private func sampleGPU() -> (device: Double, renderer: Double, tiler: Double) {
        gpuLock.lock()
        let bufferEmpty = gpuSampleBuffer.isEmpty
        gpuLock.unlock()

        if bufferEmpty {
            recordRawGPUSample()
        }

        gpuLock.lock()
        let samples = gpuSampleBuffer
        let prev = lastSmoothedGPU
        let stabilized = Self.computeStabilizedGPU(samples: samples, previousSmoothed: prev)
        lastSmoothedGPU = stabilized
        gpuLock.unlock()

        return (stabilized.device, stabilized.renderer, stabilized.tiler)
    }

    // MARK: - Memory

    private func sampleMemory() -> (
        used: UInt64,
        total: UInt64,
        active: UInt64,
        wired: UInt64,
        compressed: UInt64,
        swapUsed: UInt64
    ) {
        let totalPhysical = ProcessInfo.processInfo.physicalMemory
        var vmStats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)

        let kr = withUnsafeMutablePointer(to: &vmStats) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                host_statistics64(hostPort, HOST_VM_INFO64, intPtr, &count)
            }
        }

        var pageSize: vm_size_t = 4096
        host_page_size(hostPort, &pageSize)
        let page = UInt64(pageSize)

        var swapUsed: UInt64 = 0
        var xsw = xsw_usage()
        var xswSize = MemoryLayout<xsw_usage>.stride
        if sysctlbyname("vm.swapusage", &xsw, &xswSize, nil, 0) == 0 {
            swapUsed = UInt64(xsw.xsu_used)
        }

        guard kr == KERN_SUCCESS else {
            return (0, totalPhysical, 0, 0, 0, swapUsed)
        }

        let internalPages = UInt64(vmStats.internal_page_count) * page
        let active = UInt64(vmStats.active_count) * page
        let wired = UInt64(vmStats.wire_count) * page
        let compressed = UInt64(vmStats.compressor_page_count) * page
        let purgeable = UInt64(vmStats.purgeable_count) * page

        let appMemory = internalPages > purgeable
            ? (internalPages - purgeable)
            : (active > purgeable ? (active - purgeable) : active)
        let used = min(totalPhysical, appMemory + wired + compressed)

        return (used, totalPhysical, appMemory, wired, compressed, swapUsed)
    }

    // MARK: - Network

    private func sampleNetwork(now: Date) -> (
        downBps: Double,
        upBps: Double,
        localIP: String,
        primaryInterface: String,
        vpnInterface: String?,
        vpnIPAddress: String?,
        localIPv6: String?
    ) {
        var ifaddrPointer: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddrPointer) == 0, let firstAddr = ifaddrPointer else {
            return (0, 0, "—", "—", nil, nil, nil)
        }
        defer { freeifaddrs(firstAddr) }

        var currentIfaces: [String: (inBytes: UInt32, outBytes: UInt32)] = [:]
        var hasPhysicalCounters = false
        var en0IP: String?
        var fallbackEnIP: (iface: String, ip: String)?
        var vpnIface: String?
        var vpnIP: String?
        var localIPv6: String?

        var cursor: UnsafeMutablePointer<ifaddrs>? = firstAddr
        while let current = cursor {
            let interface = current.pointee
            let flags = Int32(interface.ifa_flags)
            let isUp = (flags & IFF_UP) != 0
            let isLoopback = (flags & IFF_LOOPBACK) != 0

            if isUp && !isLoopback, let namePtr = interface.ifa_name, let addrPtr = interface.ifa_addr {
                let name = String(cString: namePtr)
                let family = addrPtr.pointee.sa_family

                if family == UInt8(AF_LINK),
                   let dataPtr = interface.ifa_data?.assumingMemoryBound(to: if_data.self) {
                    if name.hasPrefix("en") || name.hasPrefix("pdp_ip") || name.hasPrefix("utun") {
                        let in32 = dataPtr.pointee.ifi_ibytes
                        let out32 = dataPtr.pointee.ifi_obytes
                        currentIfaces[name] = (in32, out32)
                        if (name.hasPrefix("en") || name.hasPrefix("pdp_ip")) && (in32 > 0 || out32 > 0) {
                            hasPhysicalCounters = true
                        }
                    }
                } else if family == UInt8(AF_INET) {
                    var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    let result = getnameinfo(
                        addrPtr,
                        socklen_t(addrPtr.pointee.sa_len),
                        &hostname,
                        socklen_t(hostname.count),
                        nil,
                        0,
                        NI_NUMERICHOST
                    )
                    if result == 0 {
                        let ip = String(cString: hostname)
                        if name == "en0" && en0IP == nil {
                            en0IP = ip
                        } else if (name.hasPrefix("en") || name.hasPrefix("bridge")) && fallbackEnIP == nil {
                            fallbackEnIP = (name, ip)
                        } else if (name.hasPrefix("utun") || name.hasPrefix("ipsec") || name.hasPrefix("ppp")) && vpnIP == nil {
                            vpnIface = name
                            vpnIP = ip
                        }
                    }
                } else if family == UInt8(AF_INET6) && localIPv6 == nil && name.hasPrefix("en") {
                    var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    let result = getnameinfo(
                        addrPtr,
                        socklen_t(addrPtr.pointee.sa_len),
                        &hostname,
                        socklen_t(hostname.count),
                        nil,
                        0,
                        NI_NUMERICHOST
                    )
                    if result == 0 {
                        let ip6 = String(cString: hostname)
                        if !ip6.hasPrefix("fe80:") {
                            localIPv6 = ip6
                        }
                    }
                }
            }

            cursor = interface.ifa_next
        }

        let localIP: String
        let primaryIface: String
        if let en0IP {
            localIP = en0IP
            primaryIface = "en0"
        } else if let fallbackEnIP {
            localIP = fallbackEnIP.ip
            primaryIface = fallbackEnIP.iface
        } else if let vpnIP {
            localIP = vpnIP
            primaryIface = vpnIface ?? "utun"
        } else {
            localIP = "—"
            primaryIface = "—"
        }

        guard let prevTime = previousNetTime else {
            previousNetInterfaces = currentIfaces
            previousNetTime = now
            lastNetRates = (0, 0)
            return (0, 0, localIP, primaryIface, vpnIface, vpnIP, localIPv6)
        }

        let elapsed = now.timeIntervalSince(prevTime)
        guard elapsed > 0.05 else {
            return (lastNetRates.downBps, lastNetRates.upBps, localIP, primaryIface, vpnIface, vpnIP, localIPv6)
        }

        var physicalInDelta: UInt64 = 0
        var physicalOutDelta: UInt64 = 0
        var utunInDelta: UInt64 = 0
        var utunOutDelta: UInt64 = 0

        for (name, cur) in currentIfaces {
            guard let prev = previousNetInterfaces[name] else { continue }
            let dIn = UInt64(cur.inBytes &- prev.inBytes)
            let dOut = UInt64(cur.outBytes &- prev.outBytes)
            if name.hasPrefix("en") || name.hasPrefix("pdp_ip") {
                physicalInDelta += dIn
                physicalOutDelta += dOut
            } else if name.hasPrefix("utun") {
                utunInDelta += dIn
                utunOutDelta += dOut
            }
        }

        previousNetInterfaces = currentIfaces
        previousNetTime = now

        let inDelta = hasPhysicalCounters ? physicalInDelta : utunInDelta
        let outDelta = hasPhysicalCounters ? physicalOutDelta : utunOutDelta
        let downBps = Double(inDelta) / elapsed
        let upBps = Double(outDelta) / elapsed
        lastNetRates = (downBps, upBps)

        return (downBps, upBps, localIP, primaryIface, vpnIface, vpnIP, localIPv6)
    }

    // MARK: - Disk Capacity & I/O

    public static func computeDiskCapacity(
        total: Int64?,
        importantAvailable: Int64?,
        opportunisticAvailable: Int64?,
        standardAvailable: Int64?
    ) -> (used: UInt64, total: UInt64) {
        let totalBytes = UInt64(max(0, total ?? 0))
        guard totalBytes > 0 else { return (0, 0) }

        let chosenAvail: Int64
        if let imp = importantAvailable, imp > 0 {
            chosenAvail = imp
        } else if let opp = opportunisticAvailable, opp > 0 {
            chosenAvail = opp
        } else if let std = standardAvailable, std > 0 {
            chosenAvail = std
        } else {
            chosenAvail = 0
        }

        let availBytes = min(totalBytes, UInt64(max(0, chosenAvail)))
        let usedBytes = totalBytes - availBytes
        return (usedBytes, totalBytes)
    }

    private func sampleDiskCapacity() -> (used: UInt64, total: UInt64) {
        let dataURL = URL(fileURLWithPath: "/System/Volumes/Data")
        let targetURL = FileManager.default.fileExists(atPath: dataURL.path) ? dataURL : URL(fileURLWithPath: "/")
        let keys: Set<URLResourceKey> = [
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey,
            .volumeAvailableCapacityForOpportunisticUsageKey,
            .volumeAvailableCapacityKey
        ]
        guard let values = try? targetURL.resourceValues(forKeys: keys) else {
            return (0, 0)
        }

        return Self.computeDiskCapacity(
            total: values.volumeTotalCapacity.map { Int64($0) },
            importantAvailable: values.volumeAvailableCapacityForImportantUsage,
            opportunisticAvailable: values.volumeAvailableCapacityForOpportunisticUsage,
            standardAvailable: values.volumeAvailableCapacity.map { Int64($0) }
        )
    }

    private func sampleDiskIO(now: Date) -> (
        readBps: Double,
        writeBps: Double,
        readIOPS: Double,
        writeIOPS: Double,
        sessionRead: UInt64,
        sessionWrite: UInt64
    ) {
        guard let matching = IOServiceMatching("IOBlockStorageDriver") else {
            return (0, 0, 0, 0, 0, 0)
        }
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else {
            return (0, 0, 0, 0, 0, 0)
        }
        defer { IOObjectRelease(iterator) }

        var totalReadBytes: UInt64 = 0
        var totalWriteBytes: UInt64 = 0
        var totalReadOps: UInt64 = 0
        var totalWriteOps: UInt64 = 0

        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            if let stats = IORegistryEntryCreateCFProperty(service, "Statistics" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? [String: Any] {
                totalReadBytes += (stats["Bytes (Read)"] as? NSNumber)?.uint64Value ?? 0
                totalWriteBytes += (stats["Bytes (Write)"] as? NSNumber)?.uint64Value ?? 0
                totalReadOps += (stats["Operations (Read)"] as? NSNumber)?.uint64Value ?? 0
                totalWriteOps += (stats["Operations (Write)"] as? NSNumber)?.uint64Value ?? 0
            }
        }

        if baselineDiskBytes == nil {
            baselineDiskBytes = (totalReadBytes, totalWriteBytes)
        }
        let base = baselineDiskBytes!
        let sessionRead = totalReadBytes >= base.read ? totalReadBytes - base.read : 0
        let sessionWrite = totalWriteBytes >= base.write ? totalWriteBytes - base.write : 0

        let current = DiskIOCounters(
            readBytes: totalReadBytes,
            writeBytes: totalWriteBytes,
            readOps: totalReadOps,
            writeOps: totalWriteOps,
            time: now
        )
        guard let prev = previousDiskIO else {
            previousDiskIO = current
            lastDiskRates = (0, 0, 0, 0)
            return (0, 0, 0, 0, sessionRead, sessionWrite)
        }
        let elapsed = now.timeIntervalSince(prev.time)
        guard elapsed > 0.05 else {
            return (lastDiskRates.readBps, lastDiskRates.writeBps, lastDiskRates.readIOPS, lastDiskRates.writeIOPS, sessionRead, sessionWrite)
        }
        previousDiskIO = current

        let rBytes = totalReadBytes >= prev.readBytes ? totalReadBytes - prev.readBytes : 0
        let wBytes = totalWriteBytes >= prev.writeBytes ? totalWriteBytes - prev.writeBytes : 0
        let rOps = totalReadOps >= prev.readOps ? totalReadOps - prev.readOps : 0
        let wOps = totalWriteOps >= prev.writeOps ? totalWriteOps - prev.writeOps : 0

        let rates = (
            Double(rBytes) / elapsed,
            Double(wBytes) / elapsed,
            Double(rOps) / elapsed,
            Double(wOps) / elapsed
        )
        lastDiskRates = rates

        return (
            rates.0,
            rates.1,
            rates.2,
            rates.3,
            sessionRead,
            sessionWrite
        )
    }

    // MARK: - Battery & Health

    private func sampleBattery() -> (
        percent: Double,
        isCharging: Bool,
        isPluggedIn: Bool,
        hasBattery: Bool,
        cycleCount: Int?,
        healthPercent: Double?,
        temperatureC: Double?,
        watts: Double?,
        systemWatts: Double?,
        adapterWatts: Int?
    ) {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef],
              !list.isEmpty else {
            // Desktop Macs without internal battery may still report PowerTelemetryData
            let systemWatts = readDesktopSystemPowerWatts()
            return (100, false, true, false, nil, nil, nil, nil, systemWatts, nil)
        }

        var basicFound: (percent: Double, isCharging: Bool, isPluggedIn: Bool)?
        for ps in list {
            guard let desc = IOPSGetPowerSourceDescription(blob, ps)?.takeUnretainedValue() as? [String: Any] else {
                continue
            }
            let type = desc[kIOPSTypeKey as String] as? String
            if type == (kIOPSInternalBatteryType as String) || desc[kIOPSCurrentCapacityKey as String] != nil {
                let current = desc[kIOPSCurrentCapacityKey as String] as? Double ?? 0
                let maxCap = desc[kIOPSMaxCapacityKey as String] as? Double ?? 100
                let percent = maxCap > 0 ? min(100, max(0, (current / maxCap) * 100)) : 0
                let isCharging = desc[kIOPSIsChargingKey as String] as? Bool ?? false
                let powerSourceState = desc[kIOPSPowerSourceStateKey as String] as? String
                let isPluggedIn = powerSourceState == (kIOPSACPowerValue as String)
                basicFound = (percent, isCharging, isPluggedIn)
                break
            }
        }

        guard let basic = basicFound else {
            return (100, false, true, false, nil, nil, nil, nil, readDesktopSystemPowerWatts(), nil)
        }

        // Read deep hardware battery diagnostics from AppleSmartBattery
        var cycleCount: Int?
        var healthPercent: Double?
        var tempC: Double?
        var watts: Double?
        var systemWatts: Double?
        var adapterWatts: Int?

        if let matching = IOServiceMatching("AppleSmartBattery") {
            let service = IOServiceGetMatchingService(kIOMainPortDefault, matching)
            if service != 0 {
                defer { IOObjectRelease(service) }
                if let cycles = IORegistryEntryCreateCFProperty(service, "CycleCount" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? NSNumber {
                    cycleCount = cycles.intValue
                }
                let designCap = (IORegistryEntryCreateCFProperty(service, "DesignCapacity" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? NSNumber)?.doubleValue
                let rawMaxCap = (IORegistryEntryCreateCFProperty(service, "AppleRawMaxCapacity" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? NSNumber)?.doubleValue
                    ?? (IORegistryEntryCreateCFProperty(service, "NominalChargeCapacity" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? NSNumber)?.doubleValue
                if let d = designCap, let m = rawMaxCap, d > 0 {
                    healthPercent = min(100, max(0, (m / d) * 100))
                }
                if let rawTemp = (IORegistryEntryCreateCFProperty(service, "Temperature" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? NSNumber)?.doubleValue {
                    let c = rawTemp > 10000 ? (rawTemp / 100.0 - 273.15) : (rawTemp / 10.0 - 273.15)
                    if c > -20 && c < 95 {
                        tempC = c
                    }
                }
                if let voltageNum = IORegistryEntryCreateCFProperty(service, "Voltage" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? NSNumber,
                   let ampNum = IORegistryEntryCreateCFProperty(service, "InstantAmperage" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? NSNumber {
                    let voltageMv = voltageNum.doubleValue
                    let amperageMa = Double(Int64(bitPattern: ampNum.uint64Value))
                    let computed = abs((voltageMv / 1000.0) * (amperageMa / 1000.0))
                    if computed.isFinite && computed < 300 {
                        watts = computed
                    }
                }
                if let adapter = IORegistryEntryCreateCFProperty(service, "AdapterDetails" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? [String: Any],
                   let rated = (adapter["Watts"] as? NSNumber)?.intValue, rated > 0 {
                    adapterWatts = rated
                }
                if let telemetry = IORegistryEntryCreateCFProperty(service, "PowerTelemetryData" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? [String: Any] {
                    if let sysInMw = (telemetry["SystemPowerIn"] as? NSNumber)?.doubleValue, sysInMw > 0 {
                        let w = sysInMw / 1000.0
                        if w.isFinite && w < 400 {
                            systemWatts = w
                        }
                    } else if let loadMw = (telemetry["SystemLoad"] as? NSNumber)?.doubleValue, loadMw > 0 {
                        let w = loadMw / 1000.0
                        if w.isFinite && w < 400 {
                            systemWatts = w
                        }
                    }
                }
            }
        }

        return (
            basic.percent,
            basic.isCharging,
            basic.isPluggedIn,
            true,
            cycleCount,
            healthPercent,
            tempC,
            watts,
            systemWatts,
            adapterWatts
        )
    }

    private func readDesktopSystemPowerWatts() -> Double? {
        guard let matching = IOServiceMatching("AppleSmartBattery") else { return nil }
        let service = IOServiceGetMatchingService(kIOMainPortDefault, matching)
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        guard let telemetry = IORegistryEntryCreateCFProperty(service, "PowerTelemetryData" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? [String: Any] else {
            return nil
        }
        if let sysInMw = (telemetry["SystemPowerIn"] as? NSNumber)?.doubleValue, sysInMw > 0 {
            let w = sysInMw / 1000.0
            return (w.isFinite && w < 400) ? w : nil
        }
        if let loadMw = (telemetry["SystemLoad"] as? NSNumber)?.doubleValue, loadMw > 0 {
            let w = loadMw / 1000.0
            return (w.isFinite && w < 400) ? w : nil
        }
        return nil
    }
}

// MARK: - HID temperature sensors (best effort, dynamically resolved)

/// Reads die temperatures exposed through the HID event system (vendor usage page 0xFF00, usage 5).
/// The IOHID event-client symbols are resolved with dlsym so any failure degrades to nil —
/// the monitor then simply omits chip temperatures instead of guessing.
enum HIDTemperatureReader {
    /// The IOKit handle is resolved once and kept for the process lifetime —
    /// dlopen/dlclose churn on every sample is wasteful.
    private static let ioKitHandle: UnsafeMutableRawPointer? = dlopen("/System/Library/Frameworks/IOKit.framework/Versions/A/IOKit", RTLD_NOW)

    private typealias ClientCreateFn = @convention(c) (UnsafeMutableRawPointer?) -> UnsafeMutableRawPointer?
    private typealias SetMatchingFn = @convention(c) (UnsafeMutableRawPointer, UnsafeMutableRawPointer) -> Void
    private typealias CopyServicesFn = @convention(c) (UnsafeMutableRawPointer) -> UnsafeMutableRawPointer?
    private typealias ServiceCopyEventFn = @convention(c) (UnsafeMutableRawPointer, Int64, Int32, Int64) -> UnsafeMutableRawPointer?
    private typealias EventGetFloatFn = @convention(c) (UnsafeMutableRawPointer, Int32) -> Double
    private typealias ServiceCopyPropertyFn = @convention(c) (UnsafeMutableRawPointer, UnsafeMutableRawPointer) -> UnsafeMutableRawPointer?

    private static let temperatureEventType: Int32 = 15 // kIOHIDEventTypeTemperature
    private static let temperatureField: Int32 = 15 << 16 // kIOHIDEventFieldTemperatureLevel

    static func readTemperatures() -> (cpu: Double?, gpu: Double?) {
        guard let handle = Self.ioKitHandle else {
            return (nil, nil)
        }

        func symbol<T>(_ name: String, as type: T.Type) -> T? {
            guard let ptr = dlsym(handle, name) else { return nil }
            return unsafeBitCast(ptr, to: T.self)
        }
        guard let create = symbol("IOHIDEventSystemClientCreate", as: ClientCreateFn.self),
              let setMatching = symbol("IOHIDEventSystemClientSetMatching", as: SetMatchingFn.self),
              let copyServices = symbol("IOHIDEventSystemClientCopyServices", as: CopyServicesFn.self),
              let copyEvent = symbol("IOHIDServiceClientCopyEvent", as: ServiceCopyEventFn.self),
              let getFloat = symbol("IOHIDEventGetFloatValue", as: EventGetFloatFn.self),
              let copyProperty = symbol("IOHIDServiceClientCopyProperty", as: ServiceCopyPropertyFn.self)
        else { return (nil, nil) }

        guard let client = create(nil) else { return (nil, nil) }
        defer { Unmanaged<CFTypeRef>.fromOpaque(client).release() }

        let matching: [String: Any] = ["PrimaryUsagePage": 0xFF00, "PrimaryUsage": 5]
        let matchingDict = matching as CFDictionary
        withExtendedLifetime(matchingDict) {
            setMatching(client, Unmanaged.passUnretained(matchingDict).toOpaque())
        }

        guard let servicesPtr = copyServices(client) else { return (nil, nil) }
        let services = Unmanaged<CFArray>.fromOpaque(servicesPtr).takeRetainedValue()
        let count = CFArrayGetCount(services)

        var cpuValues: [Double] = []
        var gpuValues: [Double] = []
        var allValues: [Double] = []

        for index in 0..<count {
            guard let raw = CFArrayGetValueAtIndex(services, index) else { continue }
            let service = UnsafeMutableRawPointer(mutating: raw)
            guard let eventPtr = copyEvent(service, Int64(temperatureEventType), 0, 0) else { continue }
            let value = getFloat(eventPtr, temperatureField)
            Unmanaged<CFTypeRef>.fromOpaque(eventPtr).release()
            guard value > 5, value < 125 else { continue }
            allValues.append(value)

            var name = ""
            let productKey = "Product" as CFString
            if let propPtr = copyProperty(service, Unmanaged.passUnretained(productKey).toOpaque()) {
                let prop = Unmanaged<CFTypeRef>.fromOpaque(propPtr).takeRetainedValue()
                if let s = prop as? String { name = s.lowercased() }
            }
            if name.contains("gpu") {
                gpuValues.append(value)
            } else if name.contains("cpu") || name.contains("tdie") || name.contains("die") {
                cpuValues.append(value)
            }
        }

        func average(_ values: [Double]) -> Double? {
            guard !values.isEmpty else { return nil }
            return values.reduce(0, +) / Double(values.count)
        }
        // Fall back to the overall sensor average for CPU when no sensor name matches.
        return (cpu: average(cpuValues) ?? average(allValues), gpu: average(gpuValues))
    }
}

// MARK: - Apple Silicon IOReport Energy Model Power Reader (Best-Effort, Zero Sudo)

/// Samples `Energy Model` deltas via `/usr/lib/libIOReport.dylib` to estimate CPU / GPU / ANE power draw in Watts.
/// Degrades gracefully to `(nil, nil, nil)` on Intel Macs or restricted environments.
final class IOReportPowerReader {
    private static let ioReportHandle: UnsafeMutableRawPointer? = dlopen("/usr/lib/libIOReport.dylib", RTLD_NOW)

    private typealias CopyGroupFn = @convention(c) (CFString?, CFString?, UInt64, UInt64, UInt64) -> Unmanaged<CFMutableDictionary>?
    private typealias CreateSubFn = @convention(c) (UnsafeMutableRawPointer?, CFMutableDictionary, UnsafeMutablePointer<Unmanaged<CFMutableDictionary>?>?, UInt64, CFTypeRef?) -> UnsafeMutableRawPointer?
    private typealias CreateSamplesFn = @convention(c) (UnsafeMutableRawPointer, CFMutableDictionary, CFTypeRef?) -> Unmanaged<CFDictionary>?
    private typealias DeltaFn = @convention(c) (CFDictionary, CFDictionary, CFTypeRef?) -> Unmanaged<CFDictionary>?
    private typealias GetNameFn = @convention(c) (CFDictionary) -> Unmanaged<CFString>?
    private typealias GetUnitFn = @convention(c) (CFDictionary) -> Unmanaged<CFString>?
    private typealias GetIntFn = @convention(c) (CFDictionary, Int32) -> Int64

    private let createSamples: CreateSamplesFn?
    private let deltaFn: DeltaFn?
    private let getName: GetNameFn?
    private let getUnit: GetUnitFn?
    private let getInt: GetIntFn?

    private let ioLock = NSLock()
    private var subscription: UnsafeMutableRawPointer?
    private var subbedChannels: CFMutableDictionary?
    private var lastSample: CFDictionary?
    private var lastSampleDate: Date?

    init() {
        guard let handle = Self.ioReportHandle else {
            self.createSamples = nil
            self.deltaFn = nil
            self.getName = nil
            self.getUnit = nil
            self.getInt = nil
            return
        }
        func sym<T>(_ name: String, as type: T.Type) -> T? {
            guard let ptr = dlsym(handle, name) else { return nil }
            return unsafeBitCast(ptr, to: T.self)
        }
        let cSamples = sym("IOReportCreateSamples", as: CreateSamplesFn.self)
        let dFn = sym("IOReportCreateSamplesDelta", as: DeltaFn.self)
        let gName = sym("IOReportChannelGetChannelName", as: GetNameFn.self)
        let gUnit = sym("IOReportChannelGetUnitLabel", as: GetUnitFn.self)
        let gInt = sym("IOReportSimpleGetIntegerValue", as: GetIntFn.self)

        self.createSamples = cSamples
        self.deltaFn = dFn
        self.getName = gName
        self.getUnit = gUnit
        self.getInt = gInt

        guard cSamples != nil, dFn != nil, gName != nil, gUnit != nil, gInt != nil else {
            return
        }

        if let copyGroup = sym("IOReportCopyChannelsInGroup", as: CopyGroupFn.self),
           let createSub = sym("IOReportCreateSubscription", as: CreateSubFn.self),
           let channels = copyGroup("Energy Model" as CFString, nil, 0, 0, 0)?.takeRetainedValue() {
            var subbedUnmanaged: Unmanaged<CFMutableDictionary>?
            let sub = createSub(nil, channels, &subbedUnmanaged, 0, nil)
            let dict = subbedUnmanaged?.takeRetainedValue()
            if let sub, let dict {
                self.subscription = sub
                self.subbedChannels = dict
            } else if let sub {
                Unmanaged<CFTypeRef>.fromOpaque(sub).release()
            }
        }
    }

    deinit {
        if let subscription {
            Unmanaged<CFTypeRef>.fromOpaque(subscription).release()
        }
    }

    func sample(now: Date) -> (cpu: Double?, gpu: Double?, ane: Double?) {
        ioLock.lock()
        defer { ioLock.unlock() }
        guard let subscription,
              let subbedChannels,
              let createSamples,
              let deltaFn,
              let getName,
              let getUnit,
              let getInt else {
            return (nil, nil, nil)
        }
        if let prevDate = lastSampleDate, now.timeIntervalSince(prevDate) < 0.4 {
            return (nil, nil, nil)
        }
        guard let current = createSamples(subscription, subbedChannels, nil)?.takeRetainedValue() else {
            return (nil, nil, nil)
        }
        guard let prev = lastSample, let prevDate = lastSampleDate else {
            lastSample = current
            lastSampleDate = now
            return (nil, nil, nil)
        }
        let dt = now.timeIntervalSince(prevDate)
        lastSample = current
        lastSampleDate = now
        guard dt >= 0.4 else {
            return (nil, nil, nil)
        }
        guard let delta = deltaFn(prev, current, nil)?.takeRetainedValue() as? [String: Any],
              let channels = delta["IOReportChannels"] as? [CFDictionary] else {
            return (nil, nil, nil)
        }

        var cpuJoules: Double?
        var gpuJoules: Double?
        var aneJoules: Double?

        for ch in channels {
            guard let name = getName(ch)?.takeUnretainedValue() as String? else { continue }
            let isCPU = (name == "CPU Energy" || name.hasSuffix("CPU Energy"))
            let isGPU = (name == "GPU Energy" || name.hasSuffix("GPU Energy"))
            let isANE = (name.hasPrefix("ANE") && !name.contains("SRAM"))
            guard isCPU || isGPU || isANE else { continue }

            let unit = (getUnit(ch)?.takeUnretainedValue() as String? ?? "mJ").trimmingCharacters(in: .whitespacesAndNewlines)
            let scale: Double
            switch unit {
            case "nJ": scale = 1e-9
            case "uJ", "\u{00B5}J", "\u{03BC}J": scale = 1e-6
            case "mJ": scale = 1e-3
            case "J": scale = 1.0
            default: continue
            }
            let rawVal = Double(getInt(ch, 0))
            guard rawVal >= 0, rawVal.isFinite else { continue }
            let joules = rawVal * scale
            if isCPU {
                cpuJoules = (cpuJoules ?? 0) + joules
            } else if isGPU {
                gpuJoules = (gpuJoules ?? 0) + joules
            } else if isANE {
                aneJoules = (aneJoules ?? 0) + joules
            }
        }

        func toWatts(_ joules: Double?) -> Double? {
            guard let joules else { return nil }
            let w = joules / dt
            return (w.isFinite && w >= 0 && w < 300) ? w : nil
        }

        return (toWatts(cpuJoules), toWatts(gpuJoules), toWatts(aneJoules))
    }
}
