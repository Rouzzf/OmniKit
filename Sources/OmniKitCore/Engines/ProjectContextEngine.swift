import Foundation

public enum ProjectCommandKind: String, Codable, Sendable, Equatable {
    case npm
    case make
    case dockerCompose
    case swift
    case cargo
    case python
}

public struct ProjectQuickCommand: Identifiable, Codable, Sendable, Equatable {
    public let id: String
    public let projectName: String
    public let projectPath: String
    public let title: String
    public let shellCommand: String
    public let kind: ProjectCommandKind
    public let sfSymbol: String

    public init(
        id: String,
        projectName: String,
        projectPath: String,
        title: String,
        shellCommand: String,
        kind: ProjectCommandKind,
        sfSymbol: String
    ) {
        self.id = id
        self.projectName = projectName
        self.projectPath = projectPath
        self.title = title
        self.shellCommand = shellCommand
        self.kind = kind
        self.sfSymbol = sfSymbol
    }
}

/// Discovers runnable scripts and tasks inside local developer project folders without running subprocesses.
public enum ProjectContextEngine {
    public static func containsControlCharacters(_ str: String) -> Bool {
        str.unicodeScalars.contains { $0.value < 0x20 || $0.value == 0x7F }
    }

    private static func pathHash(_ path: String) -> String {
        var hash: UInt64 = 14695981039346656037
        for byte in path.utf8 {
            hash ^= UInt64(byte)
            hash &*= 1099511628211
        }
        return String(hash, radix: 16)
    }

    public static func discoverCommands(in projectDir: URL, maxPerProject: Int = 12) -> [ProjectQuickCommand] {
        let fm = FileManager.default
        let projectName = projectDir.lastPathComponent
        let path = projectDir.path
        let idPrefix = pathHash(path)
        var results: [ProjectQuickCommand] = []

        func appendCmd(key: String, title: String, cmd: String, kind: ProjectCommandKind, symbol: String) {
            guard results.count < maxPerProject else { return }
            results.append(ProjectQuickCommand(
                id: "\(idPrefix).\(kind.rawValue).\(key)",
                projectName: projectName,
                projectPath: path,
                title: title,
                shellCommand: cmd,
                kind: kind,
                sfSymbol: symbol
            ))
        }

        // 1. package.json scripts
        let pkgURL = projectDir.appendingPathComponent("package.json")
        if let data = try? Data(contentsOf: pkgURL),
           let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let scripts = obj["scripts"] as? [String: String] {
            let runner: String
            if fm.fileExists(atPath: projectDir.appendingPathComponent("pnpm-lock.yaml").path) {
                runner = "pnpm run"
            } else if fm.fileExists(atPath: projectDir.appendingPathComponent("yarn.lock").path) {
                runner = "yarn run"
            } else if fm.fileExists(atPath: projectDir.appendingPathComponent("bun.lockb").path)
                        || fm.fileExists(atPath: projectDir.appendingPathComponent("bun.lock").path) {
                runner = "bun run"
            } else {
                runner = "npm run"
            }
            for scriptName in scripts.keys.sorted() {
                let trimmed = scriptName.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty,
                      scriptName.count <= 128,
                      !containsControlCharacters(scriptName) else {
                    continue
                }
                appendCmd(
                    key: scriptName,
                    title: "\(runner) \(scriptName)",
                    cmd: "\(runner) -- \(shellQuoted(scriptName))",
                    kind: .npm,
                    symbol: "shippingbox.fill"
                )
            }
        }

        // 2. Makefile targets
        for makeFile in ["Makefile", "makefile"] {
            let makeURL = projectDir.appendingPathComponent(makeFile)
            guard let text = try? String(contentsOf: makeURL, encoding: .utf8) else { continue }
            var targets: [String] = []
            for rawLine in text.components(separatedBy: .newlines) {
                guard !rawLine.hasPrefix(" "), !rawLine.hasPrefix("\t"), !rawLine.hasPrefix("#") else { continue }
                let line = rawLine.trimmingCharacters(in: .whitespaces)
                guard let colon = line.firstIndex(of: ":"), !line.contains("=") else { continue }
                let target = String(line[..<colon]).trimmingCharacters(in: .whitespaces)
                guard !target.isEmpty,
                      !target.hasPrefix("."),
                      !target.hasPrefix("-"),
                      !target.contains("%"),
                      !target.contains(" "),
                      target.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" || $0 == "-" || $0 == "." }) else {
                    continue
                }
                if !targets.contains(target) {
                    targets.append(target)
                }
            }
            for target in targets.prefix(6) {
                appendCmd(
                    key: target,
                    title: "make \(target)",
                    cmd: "make -- \(shellQuoted(target))",
                    kind: .make,
                    symbol: "hammer.fill"
                )
            }
            break
        }

        // 3. Docker Compose
        let composeCandidates = ["docker-compose.yml", "docker-compose.yaml", "compose.yml", "compose.yaml"]
        if composeCandidates.contains(where: { fm.fileExists(atPath: projectDir.appendingPathComponent($0).path) }) {
            appendCmd(key: "up", title: "docker compose up -d", cmd: "docker compose up -d", kind: .dockerCompose, symbol: "cube.box.fill")
            appendCmd(key: "down", title: "docker compose down", cmd: "docker compose down", kind: .dockerCompose, symbol: "cube.box")
            appendCmd(key: "ps", title: "docker compose ps", cmd: "docker compose ps", kind: .dockerCompose, symbol: "list.bullet.rectangle")
        }

        // 4. Swift Package
        if fm.fileExists(atPath: projectDir.appendingPathComponent("Package.swift").path) {
            appendCmd(key: "build", title: "swift build", cmd: "swift build", kind: .swift, symbol: "swift")
            appendCmd(key: "test", title: "swift test", cmd: "swift test", kind: .swift, symbol: "checkmark.seal")
        }

        // 5. Rust Cargo
        if fm.fileExists(atPath: projectDir.appendingPathComponent("Cargo.toml").path) {
            appendCmd(key: "build", title: "cargo build", cmd: "cargo build", kind: .cargo, symbol: "gearshape.2.fill")
            appendCmd(key: "test", title: "cargo test", cmd: "cargo test", kind: .cargo, symbol: "checkmark.seal")
        }

        // 6. Python pyproject.toml
        if fm.fileExists(atPath: projectDir.appendingPathComponent("pyproject.toml").path) {
            appendCmd(key: "pytest", title: "pytest", cmd: "pytest", kind: .python, symbol: "terminal.fill")
        }

        return results
    }

    public static func shellQuoted(_ str: String) -> String {
        "'\(str.replacingOccurrences(of: "'", with: "'\\''"))'"
    }
}
