import Darwin
import Foundation

public final class NetworkTrafficSampler {
    public struct RawNettopSample: Sendable, Equatable {
        public let pid: Int32
        public let processName: String
        public let bytesIn: UInt64
        public let bytesOut: UInt64

        public init(pid: Int32, processName: String, bytesIn: UInt64, bytesOut: UInt64) {
            self.pid = pid
            self.processName = processName
            self.bytesIn = bytesIn
            self.bytesOut = bytesOut
        }
    }

    private struct InterfaceCounters {
        var inBytes: UInt32 = 0
        var outBytes: UInt32 = 0
        var ipv4: String?
        var ipv6: String?
        var isUp: Bool = false
    }

    private struct InterfaceSessionTracker {
        var lastRawIn: UInt32
        var lastRawOut: UInt32
        var cumulativeIn: UInt64
        var cumulativeOut: UInt64
        var lastSampleTime: Date
        var lastDownBps: Double
        var lastUpBps: Double
    }

    private let sampleLock = NSLock()
    private var interfaceTrackers: [String: InterfaceSessionTracker] = [:]
    private var previousProcessTotals: [Int32: (bytesIn: UInt64, bytesOut: UInt64, time: Date)] = [:]

    public init() {}

    public func resetSession() {
        sampleLock.lock()
        defer { sampleLock.unlock() }
        interfaceTrackers.removeAll()
        previousProcessTotals.removeAll()
    }

    public static func classifyInterface(_ name: String) -> InterfaceKind {
        if name == "lo0" { return .loopback }
        if name == "en0" { return .wifi }
        if name.hasPrefix("en") { return .ethernet }
        if name.hasPrefix("utun") || name.hasPrefix("ipsec") || name.hasPrefix("ppp") { return .vpn }
        return .other
    }

    public func sampleInterfaces(now: Date = Date()) -> [InterfaceTrafficInfo] {
        sampleLock.lock()
        defer { sampleLock.unlock() }
        var ifaddrPointer: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddrPointer) == 0, let firstAddr = ifaddrPointer else {
            return []
        }
        defer { freeifaddrs(firstAddr) }

        var map: [String: InterfaceCounters] = [:]
        var cursor: UnsafeMutablePointer<ifaddrs>? = firstAddr

        while let current = cursor {
            let interface = current.pointee
            let flags = Int32(interface.ifa_flags)
            let isUp = (flags & IFF_UP) != 0

            if let namePtr = interface.ifa_name, let addrPtr = interface.ifa_addr {
                let name = String(cString: namePtr)
                let family = addrPtr.pointee.sa_family
                var record = map[name] ?? InterfaceCounters()
                record.isUp = record.isUp || isUp

                if family == UInt8(AF_LINK),
                   let dataPtr = interface.ifa_data?.assumingMemoryBound(to: if_data.self) {
                    record.inBytes = dataPtr.pointee.ifi_ibytes
                    record.outBytes = dataPtr.pointee.ifi_obytes
                } else if family == UInt8(AF_INET) {
                    var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    if getnameinfo(addrPtr, socklen_t(addrPtr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                        record.ipv4 = String(cString: host)
                    }
                } else if family == UInt8(AF_INET6) {
                    var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                    if getnameinfo(addrPtr, socklen_t(addrPtr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                        let ip6 = String(cString: host)
                        if !ip6.hasPrefix("fe80:") && record.ipv6 == nil {
                            record.ipv6 = ip6
                        }
                    }
                }
                map[name] = record
            }
            cursor = interface.ifa_next
        }

        var results: [InterfaceTrafficInfo] = []
        for (name, counter) in map {
            let kind = Self.classifyInterface(name)
            guard kind != .loopback else { continue }
            guard counter.isUp && (counter.ipv4 != nil || counter.inBytes > 0 || counter.outBytes > 0) else {
                continue
            }

            let sessionIn: UInt64
            let sessionOut: UInt64
            var downBps: Double = 0
            var upBps: Double = 0

            if var tracker = interfaceTrackers[name] {
                let elapsed = now.timeIntervalSince(tracker.lastSampleTime)
                let deltaIn = UInt64(counter.inBytes &- tracker.lastRawIn)
                let deltaOut = UInt64(counter.outBytes &- tracker.lastRawOut)
                if elapsed > 0.05 {
                    tracker.cumulativeIn &+= deltaIn
                    tracker.cumulativeOut &+= deltaOut
                    tracker.lastRawIn = counter.inBytes
                    tracker.lastRawOut = counter.outBytes
                    downBps = Double(deltaIn) / elapsed
                    upBps = Double(deltaOut) / elapsed
                    tracker.lastDownBps = downBps
                    tracker.lastUpBps = upBps
                    tracker.lastSampleTime = now
                    interfaceTrackers[name] = tracker
                } else {
                    downBps = tracker.lastDownBps
                    upBps = tracker.lastUpBps
                }
                sessionIn = tracker.cumulativeIn
                sessionOut = tracker.cumulativeOut
            } else {
                interfaceTrackers[name] = InterfaceSessionTracker(
                    lastRawIn: counter.inBytes,
                    lastRawOut: counter.outBytes,
                    cumulativeIn: 0,
                    cumulativeOut: 0,
                    lastSampleTime: now,
                    lastDownBps: 0,
                    lastUpBps: 0
                )
                sessionIn = 0
                sessionOut = 0
            }

            results.append(InterfaceTrafficInfo(
                name: name,
                kind: kind,
                ipv4: counter.ipv4,
                ipv6: counter.ipv6,
                downloadBps: downBps,
                uploadBps: upBps,
                sessionReceivedBytes: sessionIn,
                sessionSentBytes: sessionOut,
                isUp: counter.isUp
            ))
        }

        return results.sorted {
            let aScore = ($0.ipv4 != nil ? 1 : 0, $0.downloadBps + $0.uploadBps, $0.sessionReceivedBytes + $0.sessionSentBytes)
            let bScore = ($1.ipv4 != nil ? 1 : 0, $1.downloadBps + $1.uploadBps, $1.sessionReceivedBytes + $1.sessionSentBytes)
            if aScore.0 != bScore.0 { return aScore.0 > bScore.0 }
            if aScore.1 != bScore.1 { return aScore.1 > bScore.1 }
            if aScore.2 != bScore.2 { return aScore.2 > bScore.2 }
            return $0.name < $1.name
        }
    }

    // MARK: - Parsers

    /// Parses `nettop -P -L 1 -x -J bytes_in,bytes_out` CSV lines (`time,process.pid,bytes_in,bytes_out,`).
    public static func parseNettopOutput(_ output: String) -> [RawNettopSample] {
        var samples: [RawNettopSample] = []
        let lines = output.components(separatedBy: .newlines)

        for line in lines.dropFirst() {
            var trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            if trimmed.hasSuffix(",") {
                trimmed.removeLast()
            }
            let cols = trimmed.split(separator: ",", omittingEmptySubsequences: false).map {
                String($0).trimmingCharacters(in: .whitespaces)
            }
            guard cols.count >= 4 else { continue }

            let bytesOutStr = cols[cols.count - 1]
            let bytesInStr = cols[cols.count - 2]
            let namePidToken = cols[1..<(cols.count - 2)].joined(separator: ",")
            guard let dotIdx = namePidToken.lastIndex(of: "."),
                  let pid = Int32(namePidToken[namePidToken.index(after: dotIdx)...]) else {
                continue
            }
            let procName = String(namePidToken[..<dotIdx])
            let bytesIn = UInt64(bytesInStr) ?? 0
            let bytesOut = UInt64(bytesOutStr) ?? 0
            samples.append(RawNettopSample(pid: pid, processName: procName, bytesIn: bytesIn, bytesOut: bytesOut))
        }

        return samples
    }

    /// Parses `lsof -i -n -P` socket output into listening TCP/UDP ports and active TCP/UDP connections.
    public static func parseAllLsofSockets(_ output: String) -> (ports: [PortEntry], connections: [NetworkConnectionEntry]) {
        var ports: [PortEntry] = []
        var seenPorts = Set<String>()
        var rawConnections: [(pid: Int32, procName: String, proto: String, ipVer: String, local: String, remote: String, state: String)] = []
        var seenConns = Set<String>()

        for line in output.components(separatedBy: .newlines).dropFirst() {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }
            let cols = trimmed.split(whereSeparator: { $0.isWhitespace }).map(String.init)
            guard cols.count >= 8 else { continue }

            let procName = cols[0].replacingOccurrences(of: "\\x20", with: " ")
            guard let pid = Int32(cols[1]) else { continue }
            let user = cols[2]

            guard let protoIdx = cols.lastIndex(where: { $0 == "TCP" || $0 == "UDP" }),
                  protoIdx + 1 < cols.count else {
                continue
            }
            let proto = cols[protoIdx]
            let ipVersion = cols.contains("IPv6") ? "IPv6" : "IPv4"
            let flow = cols[protoIdx + 1]
            let stateToken = (protoIdx + 2 < cols.count)
                ? cols[protoIdx + 2].trimmingCharacters(in: CharacterSet(charactersIn: "()"))
                : ""

            if flow.contains("->") {
                let parts = flow.components(separatedBy: "->")
                guard parts.count == 2 else { continue }
                let resolvedState = stateToken.isEmpty ? (proto == "UDP" ? "UDP" : "ACTIVE") : stateToken
                let key = "\(pid)-\(proto)-\(parts[0])-\(parts[1])-\(resolvedState)"
                if seenConns.insert(key).inserted {
                    rawConnections.append((pid, procName, proto, ipVersion, parts[0], parts[1], resolvedState))
                }
            } else if proto == "TCP" && stateToken == "LISTEN" {
                let parsed = NetworkConnectionEntry.splitEndpoint(flow)
                guard parsed.port > 0 else { continue }
                let address = parsed.address.isEmpty ? "*" : parsed.address
                let entry = PortEntry(
                    pid: pid,
                    processName: procName,
                    user: user,
                    port: parsed.port,
                    address: address,
                    protocolName: "TCP",
                    ipVersion: ipVersion
                )
                if seenPorts.insert(entry.id).inserted {
                    ports.append(entry)
                }
            } else if proto == "UDP" && flow != "*:*" {
                let parsed = NetworkConnectionEntry.splitEndpoint(flow)
                guard parsed.port > 0 else { continue }
                let address = parsed.address.isEmpty ? "*" : parsed.address
                let entry = PortEntry(
                    pid: pid,
                    processName: procName,
                    user: user,
                    port: parsed.port,
                    address: address,
                    protocolName: "UDP",
                    ipVersion: ipVersion
                )
                if seenPorts.insert(entry.id).inserted {
                    ports.append(entry)
                }
            }
        }

        // Map local proxy/service listening ports so outbound loopback connections reveal their real owner
        var listeningByProtoPort: [String: PortEntry] = [:]
        for port in ports where port.address == "127.0.0.1" || port.address == "::1" || port.address == "*" || port.address == "localhost" {
            let key = "\(port.protocolName):\(port.port)"
            if listeningByProtoPort[key] == nil {
                listeningByProtoPort[key] = port
            }
        }

        let wellKnownLocalProxyPorts: Set<Int> = [7890, 7891, 7897, 6152, 6153, 1080, 1086, 1087, 8888, 9090, 10808, 10809]
        let proxyKeywords = ["clash", "mihomo", "surge", "v2ray", "xray", "sing-box", "shadowsocks", "ss-local", "privoxy", "omnikit", "trojan", "hysteria", "stash", "loon", "quantumult", "nekoray"]
        let connections: [NetworkConnectionEntry] = rawConnections.map { item in
            let parsedRemote = NetworkConnectionEntry.splitEndpoint(item.remote)
            let remoteCleanIP = NetworkDiagnosticsEngine.stripBracketsAndScope(parsedRemote.address)
            let isLoopback = remoteCleanIP == "127.0.0.1" || remoteCleanIP == "::1" || remoteCleanIP == "localhost"

            let routeBadge: String
            let portKey = "\(item.proto):\(parsedRemote.port)"
            if isLoopback, let owner = listeningByProtoPort[portKey], owner.pid != item.pid {
                let lowerOwner = owner.processName.lowercased()
                let isProxyOwner = wellKnownLocalProxyPorts.contains(parsedRemote.port)
                    || proxyKeywords.contains(where: { lowerOwner.contains($0) })
                routeBadge = isProxyOwner
                    ? "代理 -> \(owner.processName):\(parsedRemote.port)"
                    : "本地服务 -> \(owner.processName):\(parsedRemote.port)"
            } else if isLoopback, wellKnownLocalProxyPorts.contains(parsedRemote.port) {
                routeBadge = "🛡️ 本地代理 (:\(parsedRemote.port))"
            } else if let classified = NetworkDiagnosticsEngine.classifyIP(remoteCleanIP) {
                routeBadge = classified
            } else {
                routeBadge = "🌐 公网外连"
            }

            return NetworkConnectionEntry(
                pid: item.pid,
                processName: item.procName,
                protocolName: item.proto,
                ipVersion: item.ipVer,
                localEndpoint: item.local,
                remoteEndpoint: item.remote,
                state: item.state,
                routeBadge: routeBadge
            )
        }

        let sortedPorts = ports.sorted {
            if $0.port != $1.port { return $0.port < $1.port }
            if $0.protocolName != $1.protocolName { return $0.protocolName < $1.protocolName }
            return $0.pid < $1.pid
        }

        return (sortedPorts, connections)
    }

    /// Parses `lsof -iTCP -sTCP:ESTABLISHED -n -P` output into `[NetworkConnectionEntry]`.
    public static func parseEstablishedConnections(_ output: String) -> [NetworkConnectionEntry] {
        parseAllLsofSockets(output).connections.filter { $0.state == "ESTABLISHED" }
    }

    public func mergeProcessTraffic(
        nettopSamples: [RawNettopSample],
        connections: [NetworkConnectionEntry],
        ports: [PortEntry] = [],
        now: Date = Date()
    ) -> [ProcessTrafficInfo] {
        var connectionCountByPID: [Int32: Int] = [:]
        var protocolsByPID: [Int32: Set<String>] = [:]
        var remotesByPID: [Int32: [String]] = [:]
        var nameByPID: [Int32: String] = [:]

        for conn in connections {
            connectionCountByPID[conn.pid, default: 0] += 1
            protocolsByPID[conn.pid, default: []].insert(conn.protocolName)
            var remotes = remotesByPID[conn.pid] ?? []
            let remoteLabel = conn.remoteAddress.isEmpty ? conn.remoteEndpoint : "\(conn.remoteAddress):\(conn.remotePort)"
            if !remotes.contains(remoteLabel) && remotes.count < 4 {
                remotes.append(remoteLabel)
                remotesByPID[conn.pid] = remotes
            }
            if nameByPID[conn.pid] == nil {
                nameByPID[conn.pid] = conn.processName
            }
        }

        var portsByPID: [Int32: Set<Int>] = [:]
        for port in ports {
            portsByPID[port.pid, default: []].insert(port.port)
            protocolsByPID[port.pid, default: []].insert(port.protocolName)
            if nameByPID[port.pid] == nil {
                nameByPID[port.pid] = port.processName
            }
        }

        var deduplicatedSamples: [Int32: RawNettopSample] = [:]
        var sampleOrder: [Int32] = []
        for sample in nettopSamples {
            if let existing = deduplicatedSamples[sample.pid] {
                let mergedName = existing.processName.isEmpty ? sample.processName : existing.processName
                deduplicatedSamples[sample.pid] = RawNettopSample(
                    pid: sample.pid,
                    processName: mergedName,
                    bytesIn: max(existing.bytesIn, sample.bytesIn),
                    bytesOut: max(existing.bytesOut, sample.bytesOut)
                )
            } else {
                deduplicatedSamples[sample.pid] = sample
                sampleOrder.append(sample.pid)
            }
        }

        var items: [ProcessTrafficInfo] = []
        var seenPIDs = Set<Int32>()

        for pid in sampleOrder {
            guard let sample = deduplicatedSamples[pid] else { continue }
            seenPIDs.insert(sample.pid)
            var downBps: Double = 0
            var upBps: Double = 0
            if let prev = previousProcessTotals[sample.pid] {
                let elapsed = now.timeIntervalSince(prev.time)
                if elapsed > 0.05 {
                    let inDelta = sample.bytesIn >= prev.bytesIn ? sample.bytesIn - prev.bytesIn : 0
                    let outDelta = sample.bytesOut >= prev.bytesOut ? sample.bytesOut - prev.bytesOut : 0
                    downBps = Double(inDelta) / elapsed
                    upBps = Double(outDelta) / elapsed
                }
            }
            previousProcessTotals[sample.pid] = (sample.bytesIn, sample.bytesOut, now)

            let sortedPorts = Array(portsByPID[sample.pid] ?? []).sorted()
            let sortedProtos = Array(protocolsByPID[sample.pid] ?? []).sorted()
            items.append(ProcessTrafficInfo(
                pid: sample.pid,
                processName: sample.processName,
                downloadBps: downBps,
                uploadBps: upBps,
                totalBytesIn: sample.bytesIn,
                totalBytesOut: sample.bytesOut,
                connectionCount: connectionCountByPID[sample.pid] ?? 0,
                listeningPorts: sortedPorts,
                protocols: sortedProtos,
                remoteEndpointsPreview: remotesByPID[sample.pid] ?? []
            ))
        }

        let remainingPIDs = Set(connectionCountByPID.keys).union(portsByPID.keys)
        for pid in remainingPIDs where !seenPIDs.contains(pid) {
            let sortedPorts = Array(portsByPID[pid] ?? []).sorted()
            let sortedProtos = Array(protocolsByPID[pid] ?? []).sorted()
            items.append(ProcessTrafficInfo(
                pid: pid,
                processName: nameByPID[pid] ?? "PID \(pid)",
                downloadBps: 0,
                uploadBps: 0,
                totalBytesIn: 0,
                totalBytesOut: 0,
                connectionCount: connectionCountByPID[pid] ?? 0,
                listeningPorts: sortedPorts,
                protocols: sortedProtos,
                remoteEndpointsPreview: remotesByPID[pid] ?? []
            ))
        }

        previousProcessTotals = previousProcessTotals.filter { seenPIDs.contains($0.key) }

        return items.sorted {
            let aRate = $0.downloadBps + $0.uploadBps
            let bRate = $1.downloadBps + $1.uploadBps
            if aRate != bRate { return aRate > bRate }
            if $0.totalCombinedBytes != $1.totalCombinedBytes { return $0.totalCombinedBytes > $1.totalCombinedBytes }
            if $0.connectionCount != $1.connectionCount { return $0.connectionCount > $1.connectionCount }
            return $0.listeningPorts.count > $1.listeningPorts.count
        }
    }

    public static func scanNettopAndConnections() async -> (
        nettop: [RawNettopSample],
        ports: [PortEntry],
        connections: [NetworkConnectionEntry]
    ) {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let nettopOutput = runCommand("/usr/bin/nettop", arguments: ["-P", "-L", "1", "-x", "-J", "bytes_in,bytes_out"])
                let lsofOutput = runCommand("/usr/sbin/lsof", arguments: ["-i", "-n", "-P"])
                let rawSamples = parseNettopOutput(nettopOutput)
                let parsedSockets = parseAllLsofSockets(lsofOutput)

                // Enrich truncated lsof/nettop process names with real executable basenames when available
                var nameCache: [Int32: String] = [:]
                func fullName(for pid: Int32, fallback: String) -> String {
                    if let cached = nameCache[pid] { return cached }
                    let resolved = ProcessTelemetrySampler.resolveExecutableName(pid: pid) ?? fallback
                    nameCache[pid] = resolved
                    return resolved
                }

                let enrichedSamples = rawSamples.map {
                    RawNettopSample(pid: $0.pid, processName: fullName(for: $0.pid, fallback: $0.processName), bytesIn: $0.bytesIn, bytesOut: $0.bytesOut)
                }
                let enrichedPorts = parsedSockets.ports.map {
                    PortEntry(pid: $0.pid, processName: fullName(for: $0.pid, fallback: $0.processName), user: $0.user, port: $0.port, address: $0.address, protocolName: $0.protocolName, ipVersion: $0.ipVersion)
                }
                let enrichedConns = parsedSockets.connections.map { conn in
                    var badge = conn.routeBadge
                    let isLoopbackBadgePrefix = badge.hasPrefix("代理 -> ") ? "代理 -> " : (badge.hasPrefix("本地服务 -> ") ? "本地服务 -> " : nil)
                    if let prefix = isLoopbackBadgePrefix {
                        let portOwner = enrichedPorts.first { (p: PortEntry) -> Bool in
                            guard p.protocolName == conn.protocolName,
                                  p.port == conn.remotePort,
                                  p.pid != conn.pid else {
                                return false
                            }
                            return p.address == "127.0.0.1"
                                || p.address == "::1"
                                || p.address == "*"
                                || p.address == "localhost"
                        }
                        if let portOwner {
                            badge = "\(prefix)\(portOwner.processName):\(conn.remotePort)"
                        }
                    }
                    return NetworkConnectionEntry(
                        pid: conn.pid,
                        processName: fullName(for: conn.pid, fallback: conn.processName),
                        protocolName: conn.protocolName,
                        ipVersion: conn.ipVersion,
                        localEndpoint: conn.localEndpoint,
                        remoteEndpoint: conn.remoteEndpoint,
                        localAddress: conn.localAddress,
                        localPort: conn.localPort,
                        remoteAddress: conn.remoteAddress,
                        remotePort: conn.remotePort,
                        state: conn.state,
                        serviceHint: conn.serviceHint,
                        routeBadge: badge
                    )
                }

                continuation.resume(returning: (enrichedSamples, enrichedPorts, enrichedConns))
            }
        }
    }

    public static func runCommand(_ path: String, arguments: [String], timeoutSeconds: TimeInterval = 8.0) -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        let stdout = Pipe()
        process.standardOutput = stdout
        process.standardError = FileHandle.nullDevice

        let timeoutItem = DispatchWorkItem { [weak process] in
            guard let process, process.isRunning else { return }
            process.terminate()
        }

        do {
            try process.run()
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + timeoutSeconds, execute: timeoutItem)
            let data = stdout.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            timeoutItem.cancel()
            return String(decoding: data, as: UTF8.self)
        } catch {
            timeoutItem.cancel()
            return ""
        }
    }
}
