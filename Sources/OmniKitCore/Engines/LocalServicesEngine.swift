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
            "/Applications/Docker.app/Contents/Resources/bin/docker"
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

    public static func controlService(_ service: LocalManagedService, action: String) -> (ok: Bool, message: String) {
        switch service.provider {
        case .homebrew:
            guard let brew = discoverBrewExecutable() else {
                return (false, OmniL10n.loc("未找到 brew 可执行文件"))
            }
            let res = runCommand(executable: brew, arguments: ["services", action, service.name])
            return (res.exitCode == 0, res.output.isEmpty ? "brew services \(action) \(service.name)" : res.output)
        case .docker:
            guard let docker = discoverDockerExecutable() else {
                return (false, OmniL10n.loc("未找到 docker 可执行文件"))
            }
            let res = runCommand(executable: docker, arguments: [action, service.name])
            return (res.exitCode == 0, res.output.isEmpty ? "docker \(action) \(service.name)" : res.output)
        }
    }

    private static func runCommand(executable: String, arguments: [String]) -> (exitCode: Int32, output: String) {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: executable)
        proc.arguments = arguments
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:\(env["PATH"] ?? "")"
        proc.environment = env

        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = pipe
        do {
            try proc.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            return (proc.terminationStatus, String(data: data, encoding: .utf8) ?? "")
        } catch {
            return (-1, error.localizedDescription)
        }
    }
}
