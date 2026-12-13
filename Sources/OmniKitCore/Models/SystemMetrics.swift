import Foundation

public struct SystemMetricsSnapshot: Sendable, Equatable {
    public let timestamp: Date
    public let cpuUser: Double
    public let cpuSystem: Double
    public let cpuTotal: Double
    public let perCoreLoads: [Double]

    // Hardware & Host
    public let cpuBrand: String
    public let modelIdentifier: String
    public let performanceCores: Int
    public let efficiencyCores: Int
    public let loadAverage1m: Double
    public let loadAverage5m: Double
    public let loadAverage15m: Double
    public let uptimeSeconds: TimeInterval
    public let thermalStateLabel: String

    // GPU
    public let gpuUtilizationPercent: Double
    public let gpuRendererPercent: Double
    public let gpuTilerPercent: Double

    // Memory
    public let memoryUsedBytes: UInt64
    public let memoryTotalBytes: UInt64
    public let memoryActiveBytes: UInt64
    public let memoryWiredBytes: UInt64
    public let memoryCompressedBytes: UInt64
    public let swapUsedBytes: UInt64

    // Network
    public let netDownloadBps: Double
    public let netUploadBps: Double
    public var localIPAddress: String
    public var primaryInterface: String
    public var vpnInterface: String?
    public var vpnIPAddress: String?
    public let localIPv6Address: String?

    // Disk Capacity & I/O
    public let diskUsedBytes: UInt64
    public let diskTotalBytes: UInt64
    public let diskReadBps: Double
    public let diskWriteBps: Double
    public let diskReadIOPS: Double
    public let diskWriteIOPS: Double
    public let diskSessionReadBytes: UInt64
    public let diskSessionWriteBytes: UInt64

    // Battery & Power
    public let batteryPercent: Double
    public let isCharging: Bool
    public let isPluggedIn: Bool
    public let hasBattery: Bool
    public let batteryCycleCount: Int?
    public let batteryHealthPercent: Double?
    public let batteryTemperatureC: Double?
    public let batteryPowerWatts: Double?
    /// Total system power draw in Watts (from SMC/PowerTelemetryData when plugged in or battery load). Nil when unavailable.
    public let systemPowerWatts: Double?
    /// Connected USB-C PD / MagSafe adapter rated wattage (e.g., 67, 96, 140). Nil when on battery.
    public let adapterWatts: Int?
    /// Apple Silicon Energy Model subsystem wattage breakdown (best effort via IOReport).
    public let socCPUPowerWatts: Double?
    public let socGPUPowerWatts: Double?
    public let socANEPowerWatts: Double?
    /// Best-effort die temperatures from HID temperature sensors (Apple Silicon). Nil when unavailable.
    public let cpuTemperatureC: Double?
    public let gpuTemperatureC: Double?

    public init(
        timestamp: Date = Date(),
        cpuUser: Double = 0,
        cpuSystem: Double = 0,
        cpuTotal: Double = 0,
        perCoreLoads: [Double] = [],
        cpuBrand: String = "Apple Silicon",
        modelIdentifier: String = "Mac",
        performanceCores: Int = 0,
        efficiencyCores: Int = 0,
        loadAverage1m: Double = 0,
        loadAverage5m: Double = 0,
        loadAverage15m: Double = 0,
        uptimeSeconds: TimeInterval = 0,
        thermalStateLabel: String = OmniL10n.loc("正常"),
        gpuUtilizationPercent: Double = 0,
        gpuRendererPercent: Double = 0,
        gpuTilerPercent: Double = 0,
        memoryUsedBytes: UInt64 = 0,
        memoryTotalBytes: UInt64 = 0,
        memoryActiveBytes: UInt64 = 0,
        memoryWiredBytes: UInt64 = 0,
        memoryCompressedBytes: UInt64 = 0,
        swapUsedBytes: UInt64 = 0,
        netDownloadBps: Double = 0,
        netUploadBps: Double = 0,
        localIPAddress: String = "—",
        primaryInterface: String = "—",
        vpnInterface: String? = nil,
        vpnIPAddress: String? = nil,
        localIPv6Address: String? = nil,
        diskUsedBytes: UInt64 = 0,
        diskTotalBytes: UInt64 = 0,
        diskReadBps: Double = 0,
        diskWriteBps: Double = 0,
        diskReadIOPS: Double = 0,
        diskWriteIOPS: Double = 0,
        diskSessionReadBytes: UInt64 = 0,
        diskSessionWriteBytes: UInt64 = 0,
        batteryPercent: Double = 100,
        isCharging: Bool = false,
        isPluggedIn: Bool = true,
        hasBattery: Bool = false,
        batteryCycleCount: Int? = nil,
        batteryHealthPercent: Double? = nil,
        batteryTemperatureC: Double? = nil,
        batteryPowerWatts: Double? = nil,
        systemPowerWatts: Double? = nil,
        adapterWatts: Int? = nil,
        socCPUPowerWatts: Double? = nil,
        socGPUPowerWatts: Double? = nil,
        socANEPowerWatts: Double? = nil,
        cpuTemperatureC: Double? = nil,
        gpuTemperatureC: Double? = nil
    ) {
        self.timestamp = timestamp
        self.cpuUser = cpuUser
        self.cpuSystem = cpuSystem
        self.cpuTotal = cpuTotal
        self.perCoreLoads = perCoreLoads
        self.cpuBrand = cpuBrand
        self.modelIdentifier = modelIdentifier
        self.performanceCores = performanceCores
        self.efficiencyCores = efficiencyCores
        self.loadAverage1m = loadAverage1m
        self.loadAverage5m = loadAverage5m
        self.loadAverage15m = loadAverage15m
        self.uptimeSeconds = uptimeSeconds
        self.thermalStateLabel = thermalStateLabel
        self.gpuUtilizationPercent = gpuUtilizationPercent
        self.gpuRendererPercent = gpuRendererPercent
        self.gpuTilerPercent = gpuTilerPercent
        self.memoryUsedBytes = memoryUsedBytes
        self.memoryTotalBytes = memoryTotalBytes
        self.memoryActiveBytes = memoryActiveBytes
        self.memoryWiredBytes = memoryWiredBytes
        self.memoryCompressedBytes = memoryCompressedBytes
        self.swapUsedBytes = swapUsedBytes
        self.netDownloadBps = netDownloadBps
        self.netUploadBps = netUploadBps
        self.localIPAddress = localIPAddress
        self.primaryInterface = primaryInterface
        self.vpnInterface = vpnInterface
        self.vpnIPAddress = vpnIPAddress
        self.localIPv6Address = localIPv6Address
        self.diskUsedBytes = diskUsedBytes
        self.diskTotalBytes = diskTotalBytes
        self.diskReadBps = diskReadBps
        self.diskWriteBps = diskWriteBps
        self.diskReadIOPS = diskReadIOPS
        self.diskWriteIOPS = diskWriteIOPS
        self.diskSessionReadBytes = diskSessionReadBytes
        self.diskSessionWriteBytes = diskSessionWriteBytes
        self.batteryPercent = batteryPercent
        self.isCharging = isCharging
        self.isPluggedIn = isPluggedIn
        self.hasBattery = hasBattery
        self.batteryCycleCount = batteryCycleCount
        self.batteryHealthPercent = batteryHealthPercent
        self.batteryTemperatureC = batteryTemperatureC
        self.batteryPowerWatts = batteryPowerWatts
        self.systemPowerWatts = systemPowerWatts
        self.adapterWatts = adapterWatts
        self.socCPUPowerWatts = socCPUPowerWatts
        self.socGPUPowerWatts = socGPUPowerWatts
        self.socANEPowerWatts = socANEPowerWatts
        self.cpuTemperatureC = cpuTemperatureC
        self.gpuTemperatureC = gpuTemperatureC
    }

    public var memoryPressureRatio: Double {
        guard memoryTotalBytes > 0 else { return 0 }
        return min(1.0, Double(memoryUsedBytes) / Double(memoryTotalBytes))
    }

    public var diskUsageRatio: Double {
        guard diskTotalBytes > 0 else { return 0 }
        return min(1.0, Double(diskUsedBytes) / Double(diskTotalBytes))
    }

    public static let empty = SystemMetricsSnapshot()
}

public enum SystemMetricsFormatter {
    public static func formatBytes(_ bytes: UInt64) -> String {
        let kb: Double = 1024
        let mb = kb * 1024
        let gb = mb * 1024
        let tb = gb * 1024
        let value = Double(bytes)
        if value >= tb {
            return String(format: "%.2f TB", value / tb)
        } else if value >= gb {
            return String(format: "%.1f GB", value / gb)
        } else if value >= mb {
            return String(format: "%.0f MB", value / mb)
        } else if value >= kb {
            return String(format: "%.0f KB", value / kb)
        } else {
            return "\(bytes) B"
        }
    }

    public static func formatRate(_ bytesPerSecond: Double) -> String {
        let clamped = max(0, bytesPerSecond)
        let kb: Double = 1024
        let mb = kb * 1024
        let gb = mb * 1024
        if clamped >= gb {
            return String(format: "%.1f GB/s", clamped / gb)
        } else if clamped >= mb {
            return String(format: "%.1f MB/s", clamped / mb)
        } else if clamped >= kb {
            return String(format: "%.0f KB/s", clamped / kb)
        } else {
            return String(format: "%.0f B/s", clamped)
        }
    }

    public static func formatCompactRate(_ bytesPerSecond: Double) -> String {
        let clamped = bytesPerSecond.isFinite ? max(0, bytesPerSecond) : 0
        let kb: Double = 1024
        let mb = kb * 1024
        let gb = mb * 1024
        if clamped >= gb {
            return String(format: "%.1fG", clamped / gb)
        } else if clamped >= mb {
            return String(format: "%.1fM", clamped / mb)
        } else if clamped >= kb {
            return String(format: "%.0fK", clamped / kb)
        } else {
            return String(format: "%.0fB", clamped)
        }
    }

    public static func formatPercent(_ ratio: Double) -> String {
        let clamped = ratio.isFinite ? max(0, min(1, ratio)) : 0
        return String(format: "%.0f%%", clamped * 100)
    }

    public static func formatCountdown(_ remainingSeconds: TimeInterval) -> String {
        let safeSeconds: Double = (remainingSeconds.isFinite && remainingSeconds > 0)
            ? min(remainingSeconds, Double(Int.max / 2))
            : 0
        let total = max(0, Int(safeSeconds.rounded(.down)))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        } else {
            return String(format: "%02d:%02d", minutes, seconds)
        }
    }

    public static func formatUptime(_ seconds: TimeInterval, lang: AppLanguage = .zhHans) -> String {
        let safeSeconds: Double = (seconds.isFinite && seconds > 0)
            ? min(seconds, Double(Int.max / 2))
            : 0
        let totalMinutes = max(0, Int(safeSeconds) / 60)
        let days = totalMinutes / (24 * 60)
        let hours = (totalMinutes % (24 * 60)) / 60
        let minutes = totalMinutes % 60
        if days > 0 {
            return OmniL10n.locf("%@天 %@小时 %@分", lang: lang, "\(days)", "\(hours)", "\(minutes)")
        } else if hours > 0 {
            return OmniL10n.locf("%@小时 %@分", lang: lang, "\(hours)", "\(minutes)")
        } else {
            return OmniL10n.locf("%@分钟", lang: lang, "\(minutes)")
        }
    }
}
