import Darwin
import Foundation

public enum PortScanner {
    /// Parses `lsof` socket output into deduplicated sorted `PortEntry` values (TCP LISTEN + bound UDP).
    public static func parseLsofOutput(_ output: String) -> [PortEntry] {
        NetworkTrafficSampler.parseAllLsofSockets(output).ports
    }

    public static func scanListeningPorts() async -> [PortEntry] {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let text = NetworkTrafficSampler.runCommand("/usr/sbin/lsof", arguments: ["-i", "-n", "-P"])
                let parsed = NetworkTrafficSampler.parseAllLsofSockets(text).ports
                let enriched = parsed.map { entry in
                    let fullName = ProcessTelemetrySampler.resolveExecutableName(pid: entry.pid) ?? entry.processName
                    return PortEntry(
                        pid: entry.pid,
                        processName: fullName,
                        user: entry.user,
                        port: entry.port,
                        address: entry.address,
                        protocolName: entry.protocolName,
                        ipVersion: entry.ipVersion
                    )
                }
                continuation.resume(returning: enriched)
            }
        }
    }

    @discardableResult
    public static func killProcess(pid: Int32, force: Bool = false) -> Bool {
        guard pid > 1, pid != getpid() else { return false }
        let signal = force ? SIGKILL : SIGTERM
        return Darwin.kill(pid, signal) == 0
    }
}
