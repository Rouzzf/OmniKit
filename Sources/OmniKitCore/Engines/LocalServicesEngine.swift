import Foundation

public enum LocalServiceProvider: String, CaseIterable, Codable, Sendable {
    case homebrew = "Homebrew"
    case docker = "Docker"
}

public struct LocalManagedService: Identifiable, Codable, Sendable, Equatable {
    public let id: String
    public let name: String
    public let provider: LocalServiceProvider
    public let status: String
    public let isRunning: Bool
    public let detail: String
    public let ports: String

    public init(
        id: String,
        name: String,
        provider: LocalServiceProvider,
        status: String,
        isRunning: Bool,
        detail: String,
        ports: String
    ) {
        self.id = id
        self.name = name
        self.provider = provider
        self.status = status
        self.isRunning = isRunning
        self.detail = detail
        self.ports = ports
    }
}

/// Discovers and controls local Homebrew services (`brew services`) and Docker containers (`docker ps -a`).
public enum LocalServicesEngine {
    public static func discoverBrewExecutable() -> String? {
        ["/opt/homebrew/bin/brew", "/usr/local/bin/brew"].first {
            FileManager.default.isExecutableFile(atPath: $0)
        }
    }

    public static func discoverDockerExecutable() -> String? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let candidates = [
            "/usr/local/bin/docker",
            "/opt/homebrew/bin/docker",
            "\(home)/.orbstack/bin/docker",
            "\(home)/.rd/bin/docker",
            "/Applications/Docker.app/Contents/Resources/bin/docker",
            "/opt/homebrew/bin/podman",
            "/usr/local/bin/podman"
        ]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    public static func parseBrewServicesList(_ output: String) -> [LocalManagedService] {
        var services: [LocalManagedService] = []
        let lines = output.components(separatedBy: .newlines)
        for line in lines.dropFirst() { // skip header line
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let cols = trimmed.split(whereSeparator: \.isWhitespace).map(String.init)
            guard cols.count >= 2 else { continue }
            let name = cols[0]
            let status = cols[1].lowercased()
            let user = cols.count >= 3 ? cols[2] : ""
            let plist = cols.count >= 4 ? cols.dropFirst(3).joined(separator: " ") : ""
            let running = (status == "started" || status == "running")
            services.append(LocalManagedService(
                id: "brew:\(name)",
                name: name,
                provider: .homebrew,
                status: cols[1],
                isRunning: running,
                detail: [user, plist].filter { !$0.isEmpty }.joined(separator: " · "),
                ports: ""
            ))
        }
        return services
    }

    public static func parseDockerPSOutput(_ output: String) -> [LocalManagedService] {
        var services: [LocalManagedService] = []
        for rawLine in output.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }
            let cols = line.components(separatedBy: "\t")
            guard cols.count >= 4 else { continue }
            let cid = cols[0]
            let name = cols[1]
            let image = cols[2]
            let status = cols[3]
            let ports = cols.count >= 5 ? cols[4] : ""
            let running = status.lowercased().hasPrefix("up")
            services.append(LocalManagedService(
                id: "docker:\(cid)",
                name: name,
                provider: .docker,
                status: status,
                isRunning: running,
                detail: "\(image) (\(String(cid.prefix(12))))",
                ports: ports
            ))
        }
        return services
    }

    public static func refreshAllServices() -> (services: [LocalManagedService], hasBrew: Bool, hasDocker: Bool) {
        var combined: [LocalManagedService] = []
        let brewPath = discoverBrewExecutable()
        let dockerPath = discoverDockerExecutable()

        if let brewPath {
            let res = runCommand(executable: brewPath, arguments: ["services", "list"])
            if res.exitCode == 0 {
                combined.append(contentsOf: parseBrewServicesList(res.output))
            }
        }

        if let dockerPath {
            let res = runCommand(
                executable: dockerPath,
                arguments: ["ps", "-a", "--format", "{{.ID}}\t{{.Names}}\t{{.Image}}\t{{.Status}}\t{{.Ports}}"]
            )
            if res.exitCode == 0 {
                combined.append(contentsOf: parseDockerPSOutput(res.output))
            }
        }

        return (combined, brewPath != nil, dockerPath != nil)
    }

    private static let allowedServiceActions: Set<String> = ["start", "stop", "restart"]

    public static func isValidServiceName(_ name: String) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              trimmed != ".",
              trimmed != "..",
              !trimmed.hasPrefix("-"),
              !trimmed.contains("/"),
              !trimmed.contains("\\"),
              !trimmed.contains(".."),
              !trimmed.contains("\0") else {
            return false
        }
        return !trimmed.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) })
    }

    public static func controlService(_ service: LocalManagedService, action: String) -> (ok: Bool, message: String) {
        let cleanAction = action.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard allowedServiceActions.contains(cleanAction) else {
            return (false, OmniL10n.locf("不允许的服务操作：%@", action))
        }
        guard isValidServiceName(service.name) else {
            return (false, OmniL10n.locf("非法服务名称：%@", service.name))
        }
        switch service.provider {
        case .homebrew:
            guard let brew = discoverBrewExecutable() else {
                return (false, OmniL10n.loc("未找到 brew 可执行文件"))
            }
            let res = runCommand(executable: brew, arguments: ["services", cleanAction, service.name], timeoutSeconds: 30)
            return (res.exitCode == 0, res.output.isEmpty ? "brew services \(cleanAction) \(service.name)" : res.output)
        case .docker:
            guard let docker = discoverDockerExecutable() else {
                return (false, OmniL10n.loc("未找到 docker 可执行文件"))
            }
            let res = runCommand(executable: docker, arguments: [cleanAction, service.name], timeoutSeconds: 30)
            return (res.exitCode == 0, res.output.isEmpty ? "docker \(cleanAction) \(service.name)" : res.output)
        }
    }

    public static func fetchServiceLogs(_ service: LocalManagedService, tailLines: Int = 120) -> String {
        guard isValidServiceName(service.name) else {
            return OmniL10n.locf("非法服务名称：%@", service.name)
        }
        let clampedLines = max(10, min(500, tailLines))
        switch service.provider {
        case .docker:
            guard let docker = discoverDockerExecutable() else {
                return OmniL10n.loc("未找到 docker 可执行文件")
            }
            let res = runCommand(executable: docker, arguments: ["logs", "--tail", "\(clampedLines)", "--", service.name], timeoutSeconds: 15)
            return res.output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? OmniL10n.loc("暂无容器日志输出")
                : res.output
        case .homebrew:
            let candidateDirs = ["/opt/homebrew/var/log", "/usr/local/var/log"]
            var collected: [String] = []
            for dir in candidateDirs {
                let rootURL = URL(fileURLWithPath: dir, isDirectory: true).standardizedFileURL.resolvingSymlinksInPath()
                let rootPrefix = rootURL.path + "/"
                let exactURL = URL(fileURLWithPath: dir).appendingPathComponent("\(service.name).log")
                let resolvedExact = exactURL.standardizedFileURL.resolvingSymlinksInPath().path
                if resolvedExact.hasPrefix(rootPrefix), let text = tailFile(path: exactURL.path, maxLines: clampedLines) {
                    collected.append("==> \(exactURL.path)\n\(text)")
                }
                let subDirURL = URL(fileURLWithPath: dir).appendingPathComponent(service.name, isDirectory: true)
                let resolvedSubDir = subDirURL.standardizedFileURL.resolvingSymlinksInPath().path
                if resolvedSubDir.hasPrefix(rootPrefix),
                   let entries = try? FileManager.default.contentsOfDirectory(atPath: subDirURL.path) {
                    for file in entries.sorted() where file.hasSuffix(".log") {
                        let p = subDirURL.appendingPathComponent(file)
                        let resolvedFile = p.standardizedFileURL.resolvingSymlinksInPath().path
                        if resolvedFile.hasPrefix(resolvedSubDir + "/"), let text = tailFile(path: p.path, maxLines: clampedLines) {
                            collected.append("==> \(p.path)\n\(text)")
                        }
                    }
                }
            }
            if !collected.isEmpty {
                return collected.joined(separator: "\n\n")
            }
            if let brew = discoverBrewExecutable() {
                let info = runCommand(executable: brew, arguments: ["services", "info", service.name], timeoutSeconds: 15)
                if !info.output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return info.output
                }
            }
            return OmniL10n.loc("未找到 Homebrew 服务日志文件")
        }
    }

    public static func tailFile(path: String, maxLines: Int) -> String? {
        guard FileManager.default.fileExists(atPath: path),
              let handle = try? FileHandle(forReadingFrom: URL(fileURLWithPath: path)) else {
            return nil
        }
        defer { try? handle.close() }
        let fileSize = (try? handle.seekToEnd()) ?? 0
        let windowBytes: UInt64 = 256 * 1024
        let startOffset = fileSize > windowBytes ? fileSize - windowBytes : 0
        try? handle.seek(toOffset: startOffset)
        let data = handle.readDataToEndOfFile()
        var text = String(decoding: data, as: UTF8.self)
        if startOffset > 0, let firstNewline = text.firstIndex(of: "\n") {
            text = String(text[text.index(after: firstNewline)...])
        }
        let lines = text.components(separatedBy: .newlines)
        let tail = lines.suffix(maxLines).joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        return tail.isEmpty ? nil : tail
    }

    private static func runCommand(executable: String, arguments: [String], timeoutSeconds: TimeInterval = 20) -> (exitCode: Int32, output: String) {
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:\(env["PATH"] ?? "")"
        let res = SafeProcessRunner.run(
            executable: executable,
            arguments: arguments,
            environment: env,
            timeoutSeconds: timeoutSeconds,
            maxOutputBytes: 4 * 1024 * 1024
        )
        if res.timedOut {
            return (-1, OmniL10n.loc("命令执行超时"))
        }
        let stdoutText = res.stdoutString
        if res.exitCode != 0 && stdoutText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return (res.exitCode, res.stderrString)
        }
        return (res.exitCode, stdoutText)
    }

    // MARK: - Docker Stats, Images, Volumes & Shell Helpers

    public struct DockerContainerStat: Sendable, Equatable {
        public let containerID: String
        public let cpuPercent: String
        public let memUsage: String

        public init(containerID: String, cpuPercent: String, memUsage: String) {
            self.containerID = containerID
            self.cpuPercent = cpuPercent
            self.memUsage = memUsage
        }
    }

    public struct DockerImageItem: Identifiable, Sendable, Equatable {
        public let id: String
        public let imageID: String
        public let repository: String
        public let tag: String
        public let size: String
        public let createdSince: String
        public let isDangling: Bool

        public var removalTarget: String {
            isDangling ? imageID : "\(repository):\(tag)"
        }

        public init(
            id: String,
            imageID: String = "",
            repository: String,
            tag: String,
            size: String,
            createdSince: String,
            isDangling: Bool
        ) {
            self.id = id
            self.imageID = imageID.isEmpty ? id : imageID
            self.repository = repository
            self.tag = tag
            self.size = size
            self.createdSince = createdSince
            self.isDangling = isDangling
        }
    }

    public struct DockerVolumeItem: Identifiable, Sendable, Equatable {
        public let id: String
        public let name: String
        public let driver: String

        public init(id: String, name: String, driver: String) {
            self.id = id
            self.name = name
            self.driver = driver
        }
    }

    public static func parseDockerStatsOutput(_ output: String) -> [String: DockerContainerStat] {
        var map: [String: DockerContainerStat] = [:]
        for rawLine in output.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }
            let cols = line.components(separatedBy: "\t")
            guard cols.count >= 3 else { continue }
            let cid = cols[0].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cid.isEmpty else { continue }
            let stat = DockerContainerStat(
                containerID: cid,
                cpuPercent: cols[1].trimmingCharacters(in: .whitespacesAndNewlines),
                memUsage: cols[2].trimmingCharacters(in: .whitespacesAndNewlines)
            )
            map[cid] = stat
            if cid.count > 12 {
                map[String(cid.prefix(12))] = stat
            }
        }
        return map
    }

    public static func parseDockerImagesOutput(_ output: String) -> [DockerImageItem] {
        var seen = Set<String>()
        var items: [DockerImageItem] = []
        for rawLine in output.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }
            let cols = line.components(separatedBy: "\t")
            guard cols.count >= 5 else { continue }
            let id = cols[0].trimmingCharacters(in: .whitespacesAndNewlines)
            let repo = cols[1].trimmingCharacters(in: .whitespacesAndNewlines)
            let tag = cols[2].trimmingCharacters(in: .whitespacesAndNewlines)
            let size = cols[3].trimmingCharacters(in: .whitespacesAndNewlines)
            let created = cols[4].trimmingCharacters(in: .whitespacesAndNewlines)
            let key = "\(id)|\(repo)|\(tag)"
            guard !id.isEmpty, seen.insert(key).inserted else { continue }
            items.append(DockerImageItem(
                id: key,
                imageID: id,
                repository: repo,
                tag: tag,
                size: size,
                createdSince: created,
                isDangling: repo == "<none>" || tag == "<none>"
            ))
        }
        return items
    }

    public static func parseDockerVolumesOutput(_ output: String) -> [DockerVolumeItem] {
        var items: [DockerVolumeItem] = []
        for rawLine in output.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }
            let cols = line.components(separatedBy: "\t")
            guard cols.count >= 2 else { continue }
            let name = cols[0].trimmingCharacters(in: .whitespacesAndNewlines)
            let driver = cols[1].trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty else { continue }
            items.append(DockerVolumeItem(id: name, name: name, driver: driver))
        }
        return items
    }

    public static func fetchDockerStats() -> [String: DockerContainerStat] {
        guard let docker = discoverDockerExecutable() else { return [:] }
        let res = runCommand(executable: docker, arguments: ["stats", "--no-stream", "--format", "{{.ID}}\t{{.CPUPerc}}\t{{.MemUsage}}"])
        guard res.exitCode == 0 else { return [:] }
        return parseDockerStatsOutput(res.output)
    }

    public static func fetchDockerImages() -> [DockerImageItem] {
        guard let docker = discoverDockerExecutable() else { return [] }
        let res = runCommand(executable: docker, arguments: ["images", "--format", "{{.ID}}\t{{.Repository}}\t{{.Tag}}\t{{.Size}}\t{{.CreatedSince}}"])
        guard res.exitCode == 0 else { return [] }
        return parseDockerImagesOutput(res.output)
    }

    public static func fetchDockerVolumes() -> [DockerVolumeItem] {
        guard let docker = discoverDockerExecutable() else { return [] }
        let res = runCommand(executable: docker, arguments: ["volume", "ls", "--format", "{{.Name}}\t{{.Driver}}"])
        guard res.exitCode == 0 else { return [] }
        return parseDockerVolumesOutput(res.output)
    }

    private static func isSafeDockerArg(_ value: String) -> Bool {
        !value.isEmpty
            && !value.hasPrefix("-")
            && value.unicodeScalars.allSatisfy { !CharacterSet.whitespacesAndNewlines.contains($0) && $0.value != 0 }
    }

    public static func removeDockerImage(imageRefOrID: String) -> (ok: Bool, message: String) {
        let target = imageRefOrID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isSafeDockerArg(target) else {
            return (false, OmniL10n.loc("无效的 Docker 镜像标识"))
        }
        guard let docker = discoverDockerExecutable() else {
            return (false, OmniL10n.loc("未找到 docker 可执行文件"))
        }
        let res = runCommand(executable: docker, arguments: ["rmi", target])
        return (res.exitCode == 0, res.output.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    public static func removeDockerVolume(name: String) -> (ok: Bool, message: String) {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isSafeDockerArg(trimmed) else {
            return (false, OmniL10n.loc("无效的 Docker 卷名称"))
        }
        guard let docker = discoverDockerExecutable() else {
            return (false, OmniL10n.loc("未找到 docker 可执行文件"))
        }
        let res = runCommand(executable: docker, arguments: ["volume", "rm", trimmed])
        return (res.exitCode == 0, res.output.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    public static func pruneDockerSystem() -> (ok: Bool, message: String) {
        guard let docker = discoverDockerExecutable() else {
            return (false, OmniL10n.loc("未找到 docker 可执行文件"))
        }
        let res = runCommand(executable: docker, arguments: ["system", "prune", "-f"])
        return (res.exitCode == 0, res.output.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    /// Validates container ID/name against safe ASCII Docker characters before constructing an interactive Terminal exec command.
    public static func shellCommand(forContainerName name: String) -> String? {
        guard let docker = discoverDockerExecutable() else { return nil }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let first = trimmed.unicodeScalars.first,
              (first.value >= 48 && first.value <= 57)
                || (first.value >= 65 && first.value <= 90)
                || (first.value >= 97 && first.value <= 122),
              trimmed.unicodeScalars.allSatisfy({
                  ($0.value >= 48 && $0.value <= 57)
                      || ($0.value >= 65 && $0.value <= 90)
                      || ($0.value >= 97 && $0.value <= 122)
                      || $0 == "_" || $0 == "-" || $0 == "."
              }) else {
            return nil
        }
        let quotedDocker = "'\(docker.replacingOccurrences(of: "'", with: "'\\''"))'"
        return "\(quotedDocker) exec -it \(trimmed) /bin/sh -c 'command -v bash >/dev/null && exec bash || exec sh'"
    }
}
