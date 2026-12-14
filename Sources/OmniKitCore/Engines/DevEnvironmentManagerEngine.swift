import Foundation

public enum PathAuditIssueKind: String, Codable, Sendable, Equatable {
    case duplicate
    case missing
    case shadowed

    public var title: String {
        switch self {
        case .duplicate: return OmniL10n.loc("重复路径")
        case .missing: return OmniL10n.loc("目录不存在")
        case .shadowed: return OmniL10n.loc("命令被覆盖")
        }
    }
}

public struct PathAuditIssue: Identifiable, Codable, Sendable, Equatable {
    public let id: String
    public let kind: PathAuditIssueKind
    public let entry: String
    public let detail: String

    public init(id: String, kind: PathAuditIssueKind, entry: String, detail: String) {
        self.id = id
        self.kind = kind
        self.entry = entry
        self.detail = detail
    }
}

public struct DevToolchainInfo: Identifiable, Sendable, Equatable {
    public let id: String
    public let ecosystem: DevEcosystem
    public let managerName: String
    public let activeVersion: String?
    public let installedVersions: [String]
    public let binaryPath: String?
    public let canSwitchDefault: Bool
    public let switchHint: String?

    public init(
        id: String,
        ecosystem: DevEcosystem,
        managerName: String,
        activeVersion: String?,
        installedVersions: [String],
        binaryPath: String?,
        canSwitchDefault: Bool,
        switchHint: String? = nil
    ) {
        self.id = id
        self.ecosystem = ecosystem
        self.managerName = managerName
        self.activeVersion = activeVersion
        self.installedVersions = installedVersions
        self.binaryPath = binaryPath
        self.canSwitchDefault = canSwitchDefault
        self.switchHint = switchHint
    }
}

public struct GitIdentityProfile: Identifiable, Codable, Sendable, Equatable {
    public let id: UUID
    public var name: String
    public var userName: String
    public var userEmail: String
    public var signingKey: String?

    public init(
        id: UUID = UUID(),
        name: String,
        userName: String,
        userEmail: String,
        signingKey: String? = nil
    ) {
        self.id = id
        self.name = name
        self.userName = userName
        self.userEmail = userEmail
        self.signingKey = signingKey
    }
}

public struct DevEnvironmentSnapshot: Sendable, Equatable {
    public let toolchains: [DevToolchainInfo]
    public let pathEntries: [String]
    public let pathIssues: [PathAuditIssue]
    public let activeGitName: String
    public let activeGitEmail: String
    public let sshHosts: [String]

    public init(
        toolchains: [DevToolchainInfo],
        pathEntries: [String],
        pathIssues: [PathAuditIssue],
        activeGitName: String,
        activeGitEmail: String,
        sshHosts: [String]
    ) {
        self.toolchains = toolchains
        self.pathEntries = pathEntries
        self.pathIssues = pathIssues
        self.activeGitName = activeGitName
        self.activeGitEmail = activeGitEmail
        self.sshHosts = sshHosts
    }
}

public final class GitIdentityStore {
    public private(set) var profiles: [GitIdentityProfile] = []
    private let fileURL: URL?

    public init(storageDirectory: URL?) {
        if let storageDirectory {
            try? FileManager.default.createDirectory(at: storageDirectory, withIntermediateDirectories: true)
            self.fileURL = storageDirectory.appendingPathComponent("git_profiles.json")
        } else {
            self.fileURL = nil
        }
        load()
    }

    @discardableResult
    public func addOrUpdate(name: String, userName: String, userEmail: String, signingKey: String? = nil) -> GitIdentityProfile? {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanUser = userName.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanEmail = userEmail.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty, !cleanUser.isEmpty, !cleanEmail.isEmpty else { return nil }
        let cleanKey = signingKey?.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedKey = (cleanKey?.isEmpty == false) ? cleanKey : nil

        if let idx = profiles.firstIndex(where: { $0.name.lowercased() == cleanName.lowercased() }) {
            profiles[idx].name = cleanName
            profiles[idx].userName = cleanUser
            profiles[idx].userEmail = cleanEmail
            profiles[idx].signingKey = resolvedKey
            save()
            return profiles[idx]
        }

        let item = GitIdentityProfile(
            name: cleanName,
            userName: cleanUser,
            userEmail: cleanEmail,
            signingKey: resolvedKey
        )
        profiles.insert(item, at: 0)
        save()
        return item
    }

    public func remove(id: UUID) {
        profiles.removeAll { $0.id == id }
        save()
    }

    private func load() {
        guard let fileURL,
              let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([GitIdentityProfile].self, from: data) else {
            return
        }
        profiles = decoded
    }

    private func save() {
        guard let fileURL, let data = try? JSONEncoder().encode(profiles) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}

/// Manages local developer toolchains, version switching, PATH health, Git identities, and SSH host helpers.
public enum DevEnvironmentManagerEngine {
    public static func isValidVersionToken(_ version: String) -> Bool {
        guard !version.isEmpty,
              !version.hasPrefix("-"),
              !version.contains(".."),
              !version.contains("/") else {
            return false
        }
        return version.unicodeScalars.allSatisfy { s in
            (s.value >= 48 && s.value <= 57) // 0-9
                || (s.value >= 65 && s.value <= 90) // A-Z
                || (s.value >= 97 && s.value <= 122) // a-z
                || s == "." || s == "_" || s == "+" || s == "-"
        }
    }

    public static func scanToolchains(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        env: [String: String] = ProcessInfo.processInfo.environment
    ) -> [DevToolchainInfo] {
        let fm = FileManager.default
        var results: [DevToolchainInfo] = []

        // 1. Node.js (nvm / fnm)
        let nvmDir = homeDirectory.appendingPathComponent(".nvm", isDirectory: true)
        let nvmVersionsDir = nvmDir.appendingPathComponent("versions/node", isDirectory: true)
        let nvmInstalled = childDirectoryNames(at: nvmVersionsDir)
        if !nvmInstalled.isEmpty {
            let aliasRaw = (try? String(contentsOf: nvmDir.appendingPathComponent("alias/default"), encoding: .utf8))?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let active = nvmInstalled.first { v in
                guard let aliasRaw, !aliasRaw.isEmpty else { return false }
                return v == aliasRaw || v == "v\(aliasRaw)" || v.hasPrefix(aliasRaw)
            } ?? aliasRaw
            let bin = active.map { nvmVersionsDir.appendingPathComponent("\($0)/bin/node").path }
            results.append(DevToolchainInfo(
                id: "node:nvm",
                ecosystem: .node,
                managerName: "nvm",
                activeVersion: active,
                installedVersions: nvmInstalled,
                binaryPath: bin.flatMap { fm.fileExists(atPath: $0) ? $0 : nil },
                canSwitchDefault: true,
                switchHint: "~/.nvm/alias/default"
            ))
        }

        let fnmVersionsDir = homeDirectory.appendingPathComponent(".fnm/node-versions", isDirectory: true)
        let fnmInstalled = childDirectoryNames(at: fnmVersionsDir)
        if !fnmInstalled.isEmpty {
            results.append(DevToolchainInfo(
                id: "node:fnm",
                ecosystem: .node,
                managerName: "fnm",
                activeVersion: fnmInstalled.first,
                installedVersions: fnmInstalled,
                binaryPath: nil,
                canSwitchDefault: false,
                switchHint: "fnm default <version>"
            ))
        }

        // 2. Python (pyenv)
        let pyenvDir = homeDirectory.appendingPathComponent(".pyenv", isDirectory: true)
        let pyenvInstalled = childDirectoryNames(at: pyenvDir.appendingPathComponent("versions", isDirectory: true))
        if !pyenvInstalled.isEmpty {
            let active = (try? String(contentsOf: pyenvDir.appendingPathComponent("version"), encoding: .utf8))?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let bin = active.map { pyenvDir.appendingPathComponent("versions/\($0)/bin/python").path }
            results.append(DevToolchainInfo(
                id: "python:pyenv",
                ecosystem: .python,
                managerName: "pyenv",
                activeVersion: active,
                installedVersions: pyenvInstalled,
                binaryPath: bin.flatMap { fm.fileExists(atPath: $0) ? $0 : nil },
                canSwitchDefault: true,
                switchHint: "~/.pyenv/version"
            ))
        }

        // 3. Rust (rustup)
        let rustupDir = homeDirectory.appendingPathComponent(".rustup", isDirectory: true)
        let rustInstalled = childDirectoryNames(at: rustupDir.appendingPathComponent("toolchains", isDirectory: true))
        if !rustInstalled.isEmpty {
            let active = parseRustupDefaultToolchain(settingsURL: rustupDir.appendingPathComponent("settings.toml"))
            let rustcBin = active.map { rustupDir.appendingPathComponent("toolchains/\($0)/bin/rustc").path }
            results.append(DevToolchainInfo(
                id: "rust:rustup",
                ecosystem: .rust,
                managerName: "rustup",
                activeVersion: active,
                installedVersions: rustInstalled,
                binaryPath: rustcBin.flatMap { fm.fileExists(atPath: $0) ? $0 : nil },
                canSwitchDefault: true,
                switchHint: "rustup default"
            ))
        }

        // 4. Ruby (rbenv)
        let rbenvDir = homeDirectory.appendingPathComponent(".rbenv", isDirectory: true)
        let rbInstalled = childDirectoryNames(at: rbenvDir.appendingPathComponent("versions", isDirectory: true))
        if !rbInstalled.isEmpty {
            let active = (try? String(contentsOf: rbenvDir.appendingPathComponent("version"), encoding: .utf8))?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let rubyBin = active.map { rbenvDir.appendingPathComponent("versions/\($0)/bin/ruby").path }
            results.append(DevToolchainInfo(
                id: "ruby:rbenv",
                ecosystem: .ruby,
                managerName: "rbenv",
                activeVersion: active,
                installedVersions: rbInstalled,
                binaryPath: rubyBin.flatMap { fm.fileExists(atPath: $0) ? $0 : nil },
                canSwitchDefault: true,
                switchHint: "~/.rbenv/version"
            ))
        }

        // 5. Java (JVM installations)
        var jvmEntries: [(version: String, homePath: String)] = []
        for base in [
            URL(fileURLWithPath: "/Library/Java/JavaVirtualMachines", isDirectory: true),
            homeDirectory.appendingPathComponent("Library/Java/JavaVirtualMachines", isDirectory: true)
        ] {
            for name in childDirectoryNames(at: base) {
                let home = base.appendingPathComponent("\(name)/Contents/Home", isDirectory: true).path
                if fm.fileExists(atPath: home) {
                    jvmEntries.append((name, home))
                }
            }
        }
        if !jvmEntries.isEmpty {
            let envJavaHome = env["JAVA_HOME"]
            let activeJVM = jvmEntries.first(where: { $0.homePath == envJavaHome }) ?? jvmEntries.first
            results.append(DevToolchainInfo(
                id: "java:jdk",
                ecosystem: .java,
                managerName: "JDK",
                activeVersion: activeJVM?.version,
                installedVersions: jvmEntries.map(\.version),
                binaryPath: activeJVM?.homePath,
                canSwitchDefault: false,
                switchHint: activeJVM?.homePath
            ))
        }

        // 6. Go
        var goVersions: [String] = []
        var goBinary: String?
        for candidate in ["/opt/homebrew/opt/go/bin/go", "/usr/local/go/bin/go"] where fm.isExecutableFile(atPath: candidate) {
            goBinary = candidate
            goVersions.append("system")
            break
        }
        let goSDKDir = homeDirectory.appendingPathComponent("sdk", isDirectory: true)
        for name in childDirectoryNames(at: goSDKDir) where name.hasPrefix("go") {
            goVersions.append(name)
        }
        if !goVersions.isEmpty {
            results.append(DevToolchainInfo(
                id: "go:sdk",
                ecosystem: .go,
                managerName: "Go",
                activeVersion: goVersions.first,
                installedVersions: goVersions,
                binaryPath: goBinary,
                canSwitchDefault: false,
                switchHint: goBinary
            ))
        }

        return results
    }

    public static func switchDefaultVersion(
        managerName: String,
        version: String,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> (ok: Bool, message: String) {
        let trimmed = version.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isValidVersionToken(trimmed) else {
            return (false, OmniL10n.loc("无效的版本标识符"))
        }
        let fm = FileManager.default

        switch managerName.lowercased() {
        case "nvm":
            let versionsRoot = homeDirectory.appendingPathComponent(".nvm/versions/node", isDirectory: true)
            let installed = Set(childDirectoryNames(at: versionsRoot))
            guard installed.contains(trimmed) else {
                return (false, OmniL10n.locf("未安装版本：%@", trimmed))
            }
            let aliasFile = homeDirectory.appendingPathComponent(".nvm/alias/default")
            do {
                try fm.createDirectory(at: aliasFile.deletingLastPathComponent(), withIntermediateDirectories: true)
                try (trimmed + "\n").write(to: aliasFile, atomically: true, encoding: .utf8)
                return (true, OmniL10n.locf("已将 %@ 默认版本切换为 %@", "nvm", trimmed))
            } catch {
                return (false, error.localizedDescription)
            }

        case "pyenv":
            let versionsRoot = homeDirectory.appendingPathComponent(".pyenv/versions", isDirectory: true)
            let installed = Set(childDirectoryNames(at: versionsRoot))
            guard installed.contains(trimmed) else {
                return (false, OmniL10n.locf("未安装版本：%@", trimmed))
            }
            let versionFile = homeDirectory.appendingPathComponent(".pyenv/version")
            do {
                try fm.createDirectory(at: versionFile.deletingLastPathComponent(), withIntermediateDirectories: true)
                try (trimmed + "\n").write(to: versionFile, atomically: true, encoding: .utf8)
                return (true, OmniL10n.locf("已将 %@ 默认版本切换为 %@", "pyenv", trimmed))
            } catch {
                return (false, error.localizedDescription)
            }

        case "rbenv":
            let versionsRoot = homeDirectory.appendingPathComponent(".rbenv/versions", isDirectory: true)
            let installed = Set(childDirectoryNames(at: versionsRoot))
            guard installed.contains(trimmed) else {
                return (false, OmniL10n.locf("未安装版本：%@", trimmed))
            }
            let versionFile = homeDirectory.appendingPathComponent(".rbenv/version")
            do {
                try fm.createDirectory(at: versionFile.deletingLastPathComponent(), withIntermediateDirectories: true)
                try (trimmed + "\n").write(to: versionFile, atomically: true, encoding: .utf8)
                return (true, OmniL10n.locf("已将 %@ 默认版本切换为 %@", "rbenv", trimmed))
            } catch {
                return (false, error.localizedDescription)
            }

        case "rustup":
            let versionsRoot = homeDirectory.appendingPathComponent(".rustup/toolchains", isDirectory: true)
            let installed = Set(childDirectoryNames(at: versionsRoot))
            guard installed.contains(trimmed) else {
                return (false, OmniL10n.locf("未安装版本：%@", trimmed))
            }
            let candidates = [
                homeDirectory.appendingPathComponent(".cargo/bin/rustup").path,
                "/opt/homebrew/bin/rustup",
                "/usr/local/bin/rustup"
            ]
            guard let rustupPath = candidates.first(where: { fm.isExecutableFile(atPath: $0) }) else {
                return (false, OmniL10n.loc("未找到 rustup 可执行文件"))
            }
            let res = runCommand(executable: rustupPath, arguments: ["default", "--", trimmed])
            if res.exitCode == 0 {
                return (true, OmniL10n.locf("已将 %@ 默认版本切换为 %@", "rustup", trimmed))
            }
            return (false, res.stderr.isEmpty ? res.stdout : res.stderr)

        default:
            return (false, OmniL10n.loc("当前工具链不支持直接切换默认版本"))
        }
    }

    public static func auditPATH(
        _ rawPath: String,
        directoryExists: ((String) -> Bool)? = nil,
        executableExists: ((String) -> Bool)? = nil
    ) -> (entries: [String], issues: [PathAuditIssue]) {
        let fm = FileManager.default
        let checkDir: (String) -> Bool = directoryExists ?? { path in
            var isDir: ObjCBool = false
            return fm.fileExists(atPath: path, isDirectory: &isDir) && isDir.boolValue
        }
        let checkExec: (String) -> Bool = executableExists ?? { path in
            fm.isExecutableFile(atPath: path)
        }

        let rawEntries = rawPath
            .split(separator: ":")
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        var issues: [PathAuditIssue] = []
        var seenDirs: Set<String> = []
        var uniqueEntries: [String] = []

        for entry in rawEntries {
            if seenDirs.contains(entry) {
                issues.append(PathAuditIssue(
                    id: "dup:\(entry):\(issues.count)",
                    kind: .duplicate,
                    entry: entry,
                    detail: OmniL10n.loc("PATH 中存在重复条目，建议精简")
                ))
            } else {
                seenDirs.insert(entry)
                uniqueEntries.append(entry)
                if !checkDir(entry) {
                    issues.append(PathAuditIssue(
                        id: "missing:\(entry)",
                        kind: .missing,
                        entry: entry,
                        detail: OmniL10n.loc("目录已不存在，属于无效残留路径")
                    ))
                }
            }
        }

        let watchedBins = ["node", "python3", "git", "ruby", "go", "java", "brew", "docker"]
        for bin in watchedBins {
            var hits: [String] = []
            for dir in uniqueEntries {
                let full = (dir as NSString).appendingPathComponent(bin)
                if checkExec(full) {
                    hits.append(full)
                }
            }
            if hits.count > 1 {
                issues.append(PathAuditIssue(
                    id: "shadow:\(bin)",
                    kind: .shadowed,
                    entry: bin,
                    detail: "\(hits[0]) → \(hits.dropFirst().joined(separator: ", "))"
                ))
            }
        }

        return (rawEntries, issues)
    }

    public static func readGlobalGitIdentity() -> (name: String, email: String) {
        let gitPath = ["/opt/homebrew/bin/git", "/usr/bin/git", "/usr/local/bin/git"]
            .first(where: { FileManager.default.isExecutableFile(atPath: $0) })
        guard let gitPath else { return ("", "") }
        let nameRes = runCommand(executable: gitPath, arguments: ["config", "--global", "--get", "user.name"])
        let emailRes = runCommand(executable: gitPath, arguments: ["config", "--global", "--get", "user.email"])
        return (
            nameRes.exitCode == 0 ? nameRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines) : "",
            emailRes.exitCode == 0 ? emailRes.stdout.trimmingCharacters(in: .whitespacesAndNewlines) : ""
        )
    }

    public static func applyGitIdentity(name: String, email: String, signingKey: String? = nil) -> (ok: Bool, message: String) {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty,
              !cleanEmail.isEmpty,
              !cleanName.contains("\n"), !cleanName.contains("\r"), !cleanName.contains("\0"),
              !cleanEmail.contains("\n"), !cleanEmail.contains("\r"), !cleanEmail.contains("\0") else {
            return (false, OmniL10n.loc("Git 用户名与邮箱不能为空"))
        }
        guard let gitPath = ["/opt/homebrew/bin/git", "/usr/bin/git", "/usr/local/bin/git"]
            .first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
            return (false, OmniL10n.loc("未找到 git 可执行文件"))
        }

        let r1 = runCommand(executable: gitPath, arguments: ["config", "--global", "--", "user.name", cleanName])
        let r2 = runCommand(executable: gitPath, arguments: ["config", "--global", "--", "user.email", cleanEmail])
        guard r1.exitCode == 0 && r2.exitCode == 0 else {
            let err = [r1.stderr, r2.stderr].filter { !$0.isEmpty }.joined(separator: "\n")
            return (false, err.isEmpty ? OmniL10n.loc("切换 Git 身份失败") : err)
        }

        if let key = signingKey?.trimmingCharacters(in: .whitespacesAndNewlines),
           !key.isEmpty, !key.contains("\n"), !key.contains("\0") {
            _ = runCommand(executable: gitPath, arguments: ["config", "--global", "--", "user.signingkey", key])
        }
        return (true, OmniL10n.locf("已切换全局 Git 身份：%@ <%@>", cleanName, cleanEmail))
    }

    public static func sshTerminalCommand(forAlias alias: String) -> String? {
        let trimmed = alias.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              !trimmed.hasPrefix("-"),
              trimmed.unicodeScalars.allSatisfy({ s in
                  (s.value >= 48 && s.value <= 57)
                      || (s.value >= 65 && s.value <= 90)
                      || (s.value >= 97 && s.value <= 122)
                      || s == "." || s == "_" || s == "@" || s == "-"
              }) else {
            return nil
        }
        return "ssh -- '\(trimmed)'"
    }

    public static func captureSnapshot(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser,
        env: [String: String] = ProcessInfo.processInfo.environment
    ) -> DevEnvironmentSnapshot {
        let toolchains = scanToolchains(homeDirectory: homeDirectory, env: env)
        let pathAudit = auditPATH(env["PATH"] ?? "")
        let gitID = readGlobalGitIdentity()
        let sshHosts = TunnelEngine.defaultSSHConfigHosts(homeDirectory: homeDirectory)
        return DevEnvironmentSnapshot(
            toolchains: toolchains,
            pathEntries: pathAudit.entries,
            pathIssues: pathAudit.issues,
            activeGitName: gitID.name,
            activeGitEmail: gitID.email,
            sshHosts: sshHosts
        )
    }

    private static func childDirectoryNames(at root: URL) -> [String] {
        let fm = FileManager.default
        guard let children = try? fm.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }
        return children
            .filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
            .map(\.lastPathComponent)
            .sorted { $0.localizedStandardCompare($1) == .orderedDescending }
    }

    private static func parseRustupDefaultToolchain(settingsURL: URL) -> String? {
        guard let text = try? String(contentsOf: settingsURL, encoding: .utf8) else { return nil }
        for line in text.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.hasPrefix("default_toolchain"),
               let eq = trimmed.firstIndex(of: "=") {
                let raw = trimmed[trimmed.index(after: eq)...]
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
                return raw.isEmpty ? nil : raw
            }
        }
        return nil
    }

    private static func runCommand(executable: String, arguments: [String]) -> (exitCode: Int32, stdout: String, stderr: String) {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: executable)
        proc.arguments = arguments
        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        proc.standardOutput = stdoutPipe
        proc.standardError = stderrPipe
        guard (try? proc.run()) != nil else {
            return (-1, "", OmniL10n.loc("进程启动失败"))
        }
        var stderrData = Data()
        let group = DispatchGroup()
        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            stderrData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }
        let stdoutData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
        group.wait()
        proc.waitUntilExit()
        return (
            proc.terminationStatus,
            String(data: stdoutData, encoding: .utf8) ?? "",
            String(data: stderrData, encoding: .utf8) ?? ""
        )
    }
}
