import Foundation
import Observation
import OmniKitCore

enum TunnelRuntimeStatus: Equatable {
    case stopped
    case connecting
    case running
    case error(String)

    var label: String {
        switch self {
        case .stopped: return OmniL10n.loc("未连接")
        case .connecting: return OmniL10n.loc("连接中…")
        case .running: return OmniL10n.loc("运行中")
        case .error(let msg): return OmniL10n.locf("异常：%@", "\(msg)")
        }
    }
}

private final class TunnelProcessBag {
    var processes: [UUID: Process] = [:]
    var reconnectTasks: [UUID: Task<Void, Never>] = [:]

    deinit {
        for task in reconnectTasks.values {
            task.cancel()
        }
        for p in processes.values where p.isRunning {
            p.terminate()
        }
    }
}

@Observable
@MainActor
final class TunnelManagerService {
    @ObservationIgnored private let bag = TunnelProcessBag()
    private let storageURL: URL
    private var manuallyStopped: Set<UUID> = []

    private(set) var profiles: [TunnelProfile] = []
    private(set) var statusByID: [UUID: TunnelRuntimeStatus] = [:]
    private(set) var logsByID: [UUID: String] = [:]
    private(set) var cloudflareURLByID: [UUID: String] = [:]
    private(set) var startedAtByID: [UUID: Date] = [:]

    var activeTunnelCount: Int {
        statusByID.values.filter {
            if case .running = $0 { return true }
            return false
        }.count
    }

    var hasActiveOrConnectingTunnels: Bool {
        statusByID.values.contains {
            switch $0 {
            case .running, .connecting: return true
            default: return false
            }
        } || !bag.reconnectTasks.isEmpty
    }

    init(storageDirectory: URL) {
        self.storageURL = storageDirectory.appendingPathComponent("tunnels.json")
        load()
    }

    func status(for id: UUID) -> TunnelRuntimeStatus {
        statusByID[id] ?? .stopped
    }

    func isRunning(_ id: UUID) -> Bool {
        if case .running = status(for: id) { return true }
        if case .connecting = status(for: id) { return true }
        return false
    }

    func addProfile(_ profile: TunnelProfile) {
        profiles.append(profile)
        save()
    }

    func updateProfile(_ profile: TunnelProfile) {
        guard let idx = profiles.firstIndex(where: { $0.id == profile.id }) else { return }
        profiles[idx] = profile
        save()
    }

    func deleteProfile(id: UUID) {
        stop(id: id)
        profiles.removeAll { $0.id == id }
        statusByID.removeValue(forKey: id)
        logsByID.removeValue(forKey: id)
        cloudflareURLByID.removeValue(forKey: id)
        startedAtByID.removeValue(forKey: id)
        manuallyStopped.remove(id)
        save()
    }

    func importFromSSHConfig() -> Int {
        let hosts = TunnelEngine.defaultSSHConfigHosts()
        var added = 0
        for host in hosts {
            let exists = profiles.contains { $0.sshHost.caseInsensitiveCompare(host) == .orderedSame }
            if !exists {
                profiles.append(TunnelProfile(
                    name: OmniL10n.locf("SSH 穿透 · %@", "\(host)"),
                    mode: .remoteForward,
                    sshHost: host,
                    sshUser: "",
                    localPort: 3000,
                    remotePort: 8080
                ))
                added += 1
            }
        }
        if added > 0 { save() }
        return added
    }

    func toggle(id: UUID) {
        if isRunning(id) {
            stop(id: id)
        } else {
            start(id: id)
        }
    }

    func start(id: UUID) {
        guard let profile = profiles.first(where: { $0.id == id }) else { return }
        stop(id: id, clearManualFlag: false)
        manuallyStopped.remove(id)
        bag.reconnectTasks[id]?.cancel()
        bag.reconnectTasks.removeValue(forKey: id)

        let executablePath: String
        let arguments: [String]
        if profile.mode == .cloudflareQuick {
            guard let cfPath = TunnelEngine.detectCloudflaredPath() else {
                statusByID[id] = .error(OmniL10n.loc("未检测到 cloudflared"))
                appendLog(OmniL10n.locf("[%@] 未找到 cloudflared，可通过 brew install cloudflared 安装。", "\(timestampString())"), for: id)
                ToastHUDController.shared.show(message: OmniL10n.loc("未安装 cloudflared（请运行 brew install cloudflared）"), symbol: "exclamationmark.triangle.fill", accent: .orange)
                return
            }
            executablePath = cfPath
            arguments = profile.buildCloudflaredArguments()
        } else {
            guard !profile.sshHost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                statusByID[id] = .error(OmniL10n.loc("请填写公网 SSH 主机"))
                return
            }
            executablePath = "/usr/bin/ssh"
            arguments = profile.buildSSHArguments()
        }

        guard !arguments.isEmpty else {
            statusByID[id] = .error(OmniL10n.loc("请填写公网 SSH 主机"))
            return
        }

        statusByID[id] = .connecting
        cloudflareURLByID.removeValue(forKey: id)
        startedAtByID[id] = Date()
        appendLog(OmniL10n.locf("[%@] 启动命令: %@ %@", "\(timestampString())", "\(executablePath)", "\(arguments.joined(separator: " "))"), for: id)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: executablePath)
        process.arguments = arguments

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        let handleChunk: @Sendable (Data) -> Void = { [weak self] data in
            let str = String(decoding: data, as: UTF8.self)
            guard !str.isEmpty else { return }
            Task { @MainActor [weak self] in
                guard let self, self.profiles.contains(where: { $0.id == id }) else { return }
                self.appendLog(str.trimmingCharacters(in: .newlines), for: id)
                if let cfURL = TunnelEngine.extractCloudflareURL(from: str) {
                    self.cloudflareURLByID[id] = cfURL
                    self.statusByID[id] = .running
                    ToastHUDController.shared.show(message: OmniL10n.locf("Cloudflare 穿透已就绪：%@", "\(cfURL)"), symbol: "cloud.bolt.fill", accent: .green)
                }
            }
        }

        stdoutPipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            handleChunk(data)
        }
        stderrPipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            handleChunk(data)
        }

        process.terminationHandler = { [weak self] proc in
            stdoutPipe.fileHandleForReading.readabilityHandler = nil
            stderrPipe.fileHandleForReading.readabilityHandler = nil
            let code = proc.terminationStatus
            Task { @MainActor [weak self] in
                guard let self,
                      self.bag.processes[id] === proc,
                      self.profiles.contains(where: { $0.id == id }) else {
                    return
                }
                self.bag.processes.removeValue(forKey: id)
                if self.manuallyStopped.contains(id) {
                    self.statusByID[id] = .stopped
                    self.appendLog(OmniL10n.locf("[%@] 隧道已手动停止", "\(self.timestampString())"), for: id)
                } else {
                    self.statusByID[id] = .error(OmniL10n.locf("退出码 %@", "\(code)"))
                    self.appendLog(OmniL10n.locf("[%@] 连接已断开（退出码 %@）", "\(self.timestampString())", "\(code)"), for: id)
                    if let currentProfile = self.profiles.first(where: { $0.id == id }), currentProfile.autoReconnect {
                        self.appendLog(OmniL10n.locf("[%@] 将在 3 秒后自动重连…", "\(self.timestampString())"), for: id)
                        self.bag.reconnectTasks[id] = Task { @MainActor [weak self] in
                            try? await Task.sleep(for: .seconds(3))
                            guard !Task.isCancelled else { return }
                            self?.start(id: id)
                        }
                    }
                }
            }
        }

        do {
            try process.run()
            bag.processes[id] = process
            // For SSH tunnels, promote from connecting to running if still alive after 1.6s
            if profile.mode != .cloudflareQuick {
                Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .milliseconds(1600))
                    guard let self, let proc = self.bag.processes[id], proc === process, proc.isRunning else { return }
                    if case .connecting = self.status(for: id) {
                        self.statusByID[id] = .running
                        let endpointDesc = profile.publicAccessURL ?? profile.commandPreview
                        self.appendLog(OmniL10n.locf("[%@] 隧道通道已建立：%@", "\(self.timestampString())", "\(endpointDesc)"), for: id)
                    }
                }
            }
        } catch {
            stdoutPipe.fileHandleForReading.readabilityHandler = nil
            stderrPipe.fileHandleForReading.readabilityHandler = nil
            statusByID[id] = .error(error.localizedDescription)
            appendLog(OmniL10n.locf("[%@] 启动失败: %@", "\(timestampString())", "\(error.localizedDescription)"), for: id)
        }
    }

    func stop(id: UUID, clearManualFlag: Bool = false) {
        if !clearManualFlag {
            manuallyStopped.insert(id)
        }
        bag.reconnectTasks[id]?.cancel()
        bag.reconnectTasks.removeValue(forKey: id)
        if let proc = bag.processes[id], proc.isRunning {
            proc.terminate()
        }
        bag.processes.removeValue(forKey: id)
        statusByID[id] = .stopped
    }

    func stopAll(waitForTermination: Bool = false) {
        let runningProcs = Array(bag.processes.values)
        for id in Array(bag.processes.keys) {
            stop(id: id)
        }
        for id in Array(bag.reconnectTasks.keys) {
            bag.reconnectTasks[id]?.cancel()
        }
        bag.reconnectTasks.removeAll()

        if waitForTermination && !runningProcs.isEmpty {
            let deadline = Date().addingTimeInterval(0.4)
            while Date() < deadline && runningProcs.contains(where: { $0.isRunning }) {
                Thread.sleep(forTimeInterval: 0.02)
            }
            for proc in runningProcs where proc.isRunning {
                Darwin.kill(proc.processIdentifier, SIGKILL)
            }
        }
    }

    func clearLogs(for id: UUID) {
        logsByID[id] = ""
    }

    private func appendLog(_ line: String, for id: UUID) {
        guard !line.isEmpty else { return }
        var current = logsByID[id] ?? ""
        if !current.isEmpty { current += "\n" }
        current += line
        let lines = current.components(separatedBy: .newlines)
        if lines.count > 120 {
            current = lines.suffix(120).joined(separator: "\n")
        }
        logsByID[id] = current
    }

    private func timestampString() -> String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f.string(from: Date())
    }

    private func load() {
        if let data = try? Data(contentsOf: storageURL),
           let decoded = try? JSONDecoder().decode([TunnelProfile].self, from: data),
           !decoded.isEmpty {
            profiles = decoded
        } else {
            profiles = TunnelEngine.sampleProfiles
            save()
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(profiles) {
            try? data.write(to: storageURL, options: .atomic)
        }
    }
}
