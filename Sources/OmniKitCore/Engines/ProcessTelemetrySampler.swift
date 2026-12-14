import Darwin
import Foundation
import IOKit

public struct ProcessResourceSample: Identifiable, Sendable, Equatable {
    public let id: Int32
    public let pid: Int32
    public let name: String
    public let cpuPercent: Double
    public let gpuPercent: Double
    public let memoryBytes: UInt64
    public let threadCount: Int32
    public let ppid: Int32
    public let user: String
    public let executablePath: String
    public let architecture: String
    public let diskReadBytes: UInt64
    public let diskWriteBytes: UInt64
    public let diskReadBps: Double
    public let diskWriteBps: Double

    public init(
        pid: Int32,
        name: String,
        cpuPercent: Double,
        memoryBytes: UInt64,
        threadCount: Int32,
        ppid: Int32 = 0,
        user: String = "",
        executablePath: String = "",
        architecture: String = "Apple Silicon",
        diskReadBytes: UInt64 = 0,
        diskWriteBytes: UInt64 = 0,
        diskReadBps: Double = 0,
        diskWriteBps: Double = 0,
        gpuPercent: Double = 0
    ) {
        self.id = pid
        self.pid = pid
        self.name = name
        self.cpuPercent = cpuPercent
        self.gpuPercent = gpuPercent
        self.memoryBytes = memoryBytes
        self.threadCount = threadCount
        self.ppid = ppid
        self.user = user
        self.executablePath = executablePath
        self.architecture = architecture
        self.diskReadBytes = diskReadBytes
        self.diskWriteBytes = diskWriteBytes
        self.diskReadBps = diskReadBps
        self.diskWriteBps = diskWriteBps
    }
}

public final class ProcessTelemetrySampler {
    private struct PreviousSample {
        let totalTimeNs: UInt64
        let diskReadBytes: UInt64
        let diskWriteBytes: UInt64
        let sampleDate: Date
    }

    private struct CachedPIDMeta {
        let name: String
        let executablePath: String
        let ppid: Int32
        let user: String
        let architecture: String
    }

    private let sampleLock = NSRecursiveLock()
    private var previousSamples: [Int32: PreviousSample] = [:]
    private var previousGPUClientNs: [UInt64: UInt64] = [:]
    private var previousGPUSampleDate: Date?
    private var metaCache: [Int32: CachedPIDMeta] = [:]
    private var uidToUserCache: [uid_t: String] = [:]
    private let timebaseNumer: UInt64
    private let timebaseDenom: UInt64

    public init() {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        self.timebaseNumer = UInt64(max(1, info.numer))
        self.timebaseDenom = UInt64(max(1, info.denom))
    }

    public static func parseCreatorPID(_ creator: String) -> Int32? {
        let trimmed = creator.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.lowercased().hasPrefix("pid ") else { return nil }
        let after = trimmed.dropFirst(4).trimmingCharacters(in: .whitespaces)
        var digits = ""
        for ch in after {
            if ch.isASCII && ch.isNumber {
                digits.append(ch)
            } else {
                break
            }
        }
        guard !digits.isEmpty, let pid = Int32(digits), pid > 0 else { return nil }
        return pid
    }

    private func samplePerProcessGPUPercents(now: Date) -> [Int32: Double] {
        guard let matching = IOServiceMatching("IOAccelerator") else { return [:] }
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else {
            return [:]
        }
        defer { IOObjectRelease(iterator) }

        var nextClientNs: [UInt64: UInt64] = [:]
        var clientPIDs: [UInt64: Int32] = [:]

        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            var childIt: io_iterator_t = 0
            guard IORegistryEntryGetChildIterator(service, kIOServicePlane, &childIt) == KERN_SUCCESS else {
                continue
            }
            defer { IOObjectRelease(childIt) }

            while case let child = IOIteratorNext(childIt), child != 0 {
                defer { IOObjectRelease(child) }
                var entryID: UInt64 = 0
                guard IORegistryEntryGetRegistryEntryID(child, &entryID) == KERN_SUCCESS,
                      let creator = IORegistryEntryCreateCFProperty(child, "IOUserClientCreator" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String,
                      let pid = Self.parseCreatorPID(creator),
                      let appUsage = IORegistryEntryCreateCFProperty(child, "AppUsage" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? [[String: Any]] else {
                    continue
                }
                var sumNs: UInt64 = 0
                for entry in appUsage {
                    if let ns = (entry["accumulatedGPUTime"] as? NSNumber)?.uint64Value {
                        sumNs &+= ns
                    }
                }
                nextClientNs[entryID] = sumNs
                clientPIDs[entryID] = pid
            }
        }

        var result: [Int32: Double] = [:]
        if let prevDate = previousGPUSampleDate {
            let elapsedSec = now.timeIntervalSince(prevDate)
            let elapsedNs = elapsedSec * 1_000_000_000.0
            if elapsedNs > 50_000_000 {
                var pidDeltaNs: [Int32: UInt64] = [:]
                for (entryID, curNs) in nextClientNs {
                    if let oldNs = previousGPUClientNs[entryID],
                       curNs >= oldNs,
                       let pid = clientPIDs[entryID] {
                        pidDeltaNs[pid, default: 0] &+= (curNs - oldNs)
                    }
                }
                for (pid, dNs) in pidDeltaNs {
                    let pct = (Double(dNs) / elapsedNs) * 100.0
                    if pct.isFinite {
                        result[pid] = min(100.0, max(0.0, pct))
                    }
                }
            }
        }

        previousGPUClientNs = nextClientNs
        previousGPUSampleDate = now
        return result
    }

    public func sampleProcesses(now: Date = Date()) -> [ProcessResourceSample] {
        sampleLock.lock()
        defer { sampleLock.unlock() }
        let gpuByPID = samplePerProcessGPUPercents(now: now)
        let estimatedCount = proc_listallpids(nil, 0)
        guard estimatedCount > 0 else { return [] }

        let capacity = Int(estimatedCount) + 64
        var pids = [pid_t](repeating: 0, count: capacity)
        let bufferSize = Int32(capacity * MemoryLayout<pid_t>.stride)
        let actualCount = proc_listallpids(&pids, bufferSize)
        guard actualCount > 0 else { return [] }

        let count = min(Int(actualCount), capacity)
        var seenPIDs = Set<Int32>()
        seenPIDs.reserveCapacity(count)
        var nextSamples: [Int32: PreviousSample] = [:]
        nextSamples.reserveCapacity(count)
        var nextMetaCache: [Int32: CachedPIDMeta] = [:]
        nextMetaCache.reserveCapacity(count)

        var results: [ProcessResourceSample] = []
        results.reserveCapacity(count)

        let taskInfoSize = Int32(MemoryLayout<proc_taskinfo>.stride)
        let processorCount = Double(ProcessInfo.processInfo.processorCount)

        for i in 0..<count {
            let pid = pids[i]
            guard pid > 0, seenPIDs.insert(pid).inserted else { continue }

            var taskInfo = proc_taskinfo()
            let got = proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &taskInfo, taskInfoSize)
            guard got == taskInfoSize else { continue }

            let meta = resolveMetadata(pid: pid)
            guard !meta.name.isEmpty else { continue }
            nextMetaCache[pid] = meta

            let rawTicks = taskInfo.pti_total_user &+ taskInfo.pti_total_system
            let scaledNs = (Double(rawTicks) * Double(timebaseNumer) / Double(timebaseDenom)).rounded()
            let totalNs: UInt64 = scaledNs.isFinite && scaledNs >= 0
                ? (scaledNs >= Double(UInt64.max) ? UInt64.max : UInt64(scaledNs))
                : 0

            var diskReadBytes: UInt64 = 0
            var diskWriteBytes: UInt64 = 0
            var physicalMemoryBytes: UInt64 = taskInfo.pti_resident_size
            var usage = rusage_info_v4()
            let rusageResult = withUnsafeMutablePointer(to: &usage) { ptr in
                ptr.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { rPtr in
                    proc_pid_rusage(pid, RUSAGE_INFO_V4, rPtr)
                }
            }
            if rusageResult == 0 {
                diskReadBytes = usage.ri_diskio_bytesread
                diskWriteBytes = usage.ri_diskio_byteswritten
                if usage.ri_phys_footprint > 0 {
                    physicalMemoryBytes = usage.ri_phys_footprint
                }
            }

            var cpuPercent: Double = 0
            var diskReadBps: Double = 0
            var diskWriteBps: Double = 0
            if let prev = previousSamples[pid] {
                let elapsedSec = now.timeIntervalSince(prev.sampleDate)
                let elapsedNs = elapsedSec * 1_000_000_000.0
                if elapsedNs > 10_000_000 {
                    if totalNs >= prev.totalTimeNs {
                        let deltaNs = Double(totalNs - prev.totalTimeNs)
                        cpuPercent = min(processorCount * 100.0, (deltaNs / elapsedNs) * 100.0)
                    }
                    if diskReadBytes >= prev.diskReadBytes {
                        diskReadBps = Double(diskReadBytes - prev.diskReadBytes) / elapsedSec
                    }
                    if diskWriteBytes >= prev.diskWriteBytes {
                        diskWriteBps = Double(diskWriteBytes - prev.diskWriteBytes) / elapsedSec
                    }
                }
            }

            nextSamples[pid] = PreviousSample(
                totalTimeNs: totalNs,
                diskReadBytes: diskReadBytes,
                diskWriteBytes: diskWriteBytes,
                sampleDate: now
            )

            results.append(ProcessResourceSample(
                pid: pid,
                name: meta.name,
                cpuPercent: cpuPercent,
                memoryBytes: physicalMemoryBytes,
                threadCount: taskInfo.pti_threadnum,
                ppid: meta.ppid,
                user: meta.user,
                executablePath: meta.executablePath,
                architecture: meta.architecture,
                diskReadBytes: diskReadBytes,
                diskWriteBytes: diskWriteBytes,
                diskReadBps: diskReadBps,
                diskWriteBps: diskWriteBps,
                gpuPercent: gpuByPID[pid] ?? 0
            ))
        }

        previousSamples = nextSamples
        metaCache = nextMetaCache
        return results
    }

    public func topProcesses(limit: Int = 10) -> (byCPU: [ProcessResourceSample], byMemory: [ProcessResourceSample]) {
        let snap = sampleSnapshots(topLimit: limit, catalogLimit: limit)
        return (snap.byCPU, snap.byMemory)
    }

    public func sampleSnapshots(
        topLimit: Int = 10,
        catalogLimit: Int = 400
    ) -> (byCPU: [ProcessResourceSample], byMemory: [ProcessResourceSample], catalog: [ProcessResourceSample]) {
        let all = sampleProcesses()
        let byCPU = Array(all.sorted {
            if $0.cpuPercent != $1.cpuPercent { return $0.cpuPercent > $1.cpuPercent }
            return $0.memoryBytes > $1.memoryBytes
        }.prefix(topLimit))

        let byMemory = Array(all.sorted {
            $0.memoryBytes > $1.memoryBytes
        }.prefix(topLimit))

        let catalog = Array(all.sorted {
            if $0.cpuPercent != $1.cpuPercent { return $0.cpuPercent > $1.cpuPercent }
            let aIO = $0.diskReadBps + $0.diskWriteBps
            let bIO = $1.diskReadBps + $1.diskWriteBps
            if aIO != bIO { return aIO > bIO }
            return $0.memoryBytes > $1.memoryBytes
        }.prefix(catalogLimit))

        return (byCPU, byMemory, catalog)
    }

    public static func resolveExecutableName(pid: Int32) -> String? {
        var pathBuf = [CChar](repeating: 0, count: 4096)
        let pathLen = proc_pidpath(pid, &pathBuf, UInt32(pathBuf.count))
        if pathLen > 0 {
            let fullPath = String(cString: pathBuf)
            let base = URL(fileURLWithPath: fullPath).lastPathComponent
            if !base.isEmpty { return base }
        }
        return nil
    }

    private func resolveMetadata(pid: Int32) -> CachedPIDMeta {
        if let cached = metaCache[pid] {
            return cached
        }

        var pathBuf = [CChar](repeating: 0, count: 4096)
        var execPath = ""
        var name = ""
        if proc_pidpath(pid, &pathBuf, UInt32(pathBuf.count)) > 0 {
            execPath = String(cString: pathBuf)
            name = URL(fileURLWithPath: execPath).lastPathComponent
        }
        if name.isEmpty {
            var nameBuf = [CChar](repeating: 0, count: 256)
            if proc_name(pid, &nameBuf, UInt32(nameBuf.count)) > 0 {
                name = String(cString: nameBuf)
            }
        }

        var kinfo = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        var ppid: Int32 = 0
        var user = ""
        #if arch(arm64)
        var architecture = "Apple Silicon"
        #else
        var architecture = "Intel x86_64"
        #endif

        if sysctl(&mib, 4, &kinfo, &size, nil, 0) == 0 {
            ppid = kinfo.kp_eproc.e_ppid
            let uid = kinfo.kp_eproc.e_ucred.cr_uid
            user = resolveUserName(uid: uid)
            if (kinfo.kp_proc.p_flag & P_TRANSLATED) != 0 {
                architecture = "Rosetta 2"
            }
        }

        return CachedPIDMeta(
            name: name,
            executablePath: execPath,
            ppid: ppid,
            user: user,
            architecture: architecture
        )
    }

    private func resolveUserName(uid: uid_t) -> String {
        if let cached = uidToUserCache[uid] {
            return cached
        }
        var pwd = passwd()
        var resultPtr: UnsafeMutablePointer<passwd>?
        var buf = [CChar](repeating: 0, count: 1024)
        let status = getpwuid_r(uid, &pwd, &buf, buf.count, &resultPtr)
        let name: String
        if status == 0, let pw = resultPtr, let namePtr = pw.pointee.pw_name {
            name = String(cString: namePtr)
        } else {
            name = "\(uid)"
        }
        uidToUserCache[uid] = name
        return name
    }
}
